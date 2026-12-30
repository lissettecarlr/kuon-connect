#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <wincred.h>
#include <shellapi.h>
#include <shlobj.h>
#include <iphlpapi.h>
#include <stdio.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include "openconnect.h"
#include "credential_target.h"

#define API __declspec(dllexport)
enum Phase { IDLE, CONTACT, PASSWORD, AUTH, TUNNEL, ONLINE, STOPPING,
             NETWORK, CERTIFICATE, UNSUPPORTED, REJECTED, DRIVER, INTERRUPTED,
             TIMEOUT, CONFLICT, STORAGE, PERMISSION, REMOTE_END, EXPIRED };
static volatile LONG phase, stopping, reconnecting;
static int invalidRouteConfig;
static SRWLOCK gate = SRWLOCK_INIT;
static HANDLE answer;
static SOCKET command = INVALID_SOCKET;
static struct openconnect_info *vpn;
static char endpoint[2048], username[512], secret[2048], host[512], address[128];
static WCHAR target[1024];
static int port, remember, attempted, submittedUser, saveFailed;
static enum Phase failure;

API int vpn_phase(void) { return InterlockedCompareExchange(&phase,0,0); }
static void publish(enum Phase p) { InterlockedExchange(&phase,p); }
API int vpn_admin(void) { return IsUserAnAdmin() != FALSE; }
API const char *vpn_address(void) { return address; }
API int vpn_save_failed(void) { return saveFailed; }

// The old credential target encodes the endpoint and username directly.
static int legacy_target(const char *url,const char *user,WCHAR *out) {
    char key[3100];
    int n=snprintf(key,sizeof key,"Kuon.Connect/%zu/%s/%s",strlen(url),url,user);
    if(n<0 || n>=sizeof key) return 0;
    return MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,key,-1,out,1024);
}

static int delete_legacy(const char *url,const char *user) {
    WCHAR key[1024];
    PCREDENTIALW c=NULL;
    if(!legacy_target(url,user,key)) return 1;
    if(!CredReadW(key,CRED_TYPE_GENERIC,0,&c)) return GetLastError()==ERROR_NOT_FOUND;
    int exact=c->TargetName && !wcscmp(c->TargetName,key);
    SecureZeroMemory(c->CredentialBlob,c->CredentialBlobSize);
    CredFree(c);
    return !exact || CredDeleteW(key,CRED_TYPE_GENERIC,0) || GetLastError()==ERROR_NOT_FOUND;
}
API int vpn_forget(const char *url,const char *user) {
    WCHAR key[1024];
    if (!make_target(url,user,key)) return 0;
    if(!CredDeleteW(key,CRED_TYPE_GENERIC,0) && GetLastError()!=ERROR_NOT_FOUND) return 0;
    return delete_legacy(url,user);
}
static int read_password(WCHAR *key, char *dest) {
    PCREDENTIALW c=NULL;
    if (!CredReadW(key,CRED_TYPE_GENERIC,0,&c)) return 0;
    DWORD n=c->CredentialBlobSize;
    int ok=c->TargetName && !wcscmp(c->TargetName,key) &&
        n>0 && n<sizeof secret && !memchr(c->CredentialBlob,0,n);
    if (ok && dest) { memcpy(dest,c->CredentialBlob,n); dest[n]=0; }
    SecureZeroMemory(c->CredentialBlob,n);
    CredFree(c);
    return ok;
}
static int read_saved_password(char *dest) {
    if(read_password(target,dest)) return 1;
    WCHAR old[1024];
    return legacy_target(endpoint,username,old) && read_password(old,dest);
}
API int vpn_saved(void) { return vpn_phase()==PASSWORD && read_saved_password(NULL); }
static int save_password(void) {
    WCHAR user[512];
    if (!MultiByteToWideChar(CP_UTF8,0,username,-1,user,512)) return 0;
    CREDENTIALW c={0};
    c.Type=CRED_TYPE_GENERIC; c.TargetName=target; c.UserName=user;
    c.Persist=CRED_PERSIST_LOCAL_MACHINE;
    c.CredentialBlob=(BYTE *)secret; c.CredentialBlobSize=(DWORD)strlen(secret);
    if(!CredWriteW(&c,0)) return 0;
    return delete_legacy(endpoint,username);
}

static int adapter_active(void) {
    ULONG n=16384;
    IP_ADAPTER_ADDRESSES *list=NULL;
    DWORD status=ERROR_BUFFER_OVERFLOW;
    for(int i=0;i<3 && status==ERROR_BUFFER_OVERFLOW;i++) {
        free(list); list=malloc(n); if(!list) return 1;
        status=GetAdaptersAddresses(AF_UNSPEC,0,NULL,list,&n);
    }
    WCHAR name[512];
    MultiByteToWideChar(CP_UTF8,0,host,-1,name,512);
    int found=0;
    for(IP_ADAPTER_ADDRESSES *p=status==NO_ERROR?list:NULL;p;p=p->Next) {
        if (p->OperStatus==IfOperStatusUp && p->FriendlyName &&
            (!_wcsicmp(name,p->FriendlyName)||!_wcsicmp(L"Kuon Connect",p->FriendlyName))) found=1;
    }
    free(list); return found;
}
API int vpn_conflict(void) { return vpn_phase()==PASSWORD && adapter_active(); }
static int certificate(void *data,const char *reason) { failure=CERTIFICATE; return -1; }
static void progress(void *data,int level,const char *format,...) {
    // Only inspect the fixed library format. Never format or retain its arguments.
    if (format && !strcmp(format,"Script '%s' returned error %ld\n")) {
        va_list args;
        va_start(args,format);
        (void)va_arg(args,const char *);
        if (va_arg(args,long)==87) invalidRouteConfig=1;
        va_end(args);
    }
    if (vpn_phase()==ONLINE && format &&
        (strstr(format,"Attempting to connect to server") ||
         strstr(format,"CSTP Dead Peer Detection detected dead peer") ||
         strstr(format,"Reconnecting to DynDNS")))
        InterlockedExchange(&reconnecting,1);
}
static void restored(void *data) {
    InterlockedExchange(&reconnecting,0);
}
API int vpn_repairing(void) {
    return vpn_phase()==ONLINE && InterlockedCompareExchange(&reconnecting,0,0);
}
API int vpn_refresh(void) {
    int ok=0;
    AcquireSRWLockExclusive(&gate);
    if(vpn_phase()==ONLINE && !stopping && command!=INVALID_SOCKET &&
       InterlockedCompareExchange(&reconnecting,1,0)==0) {
        ok=send(command,"p",1,0)==1;
        if(!ok) restored(NULL);
    }
    ReleaseSRWLockExclusive(&gate);
    return ok;
}
static int form(void *data, struct oc_auth_form *f) {
    if (stopping) return OC_FORM_RESULT_CANCELLED;
    if (!openconnect_get_dnsname(vpn) || _stricmp(host,openconnect_get_dnsname(vpn)) ||
        port!=openconnect_get_port(vpn)) { failure=CERTIFICATE; return -1; }
    if (attempted) { failure=REJECTED; return -1; }
    struct oc_form_opt *user=NULL,*pass=NULL;
    for(struct oc_form_opt *o=f->opts;o;o=o->next) {
        if ((o->flags&OC_FORM_OPT_IGNORE)||o->type==OC_FORM_OPT_HIDDEN) continue;
        if(o->type==OC_FORM_OPT_TEXT && o->name && !_stricmp(o->name,"username") && !user) user=o;
        else if(o->type==OC_FORM_OPT_PASSWORD && o->name && !_stricmp(o->name,"password") && !pass) pass=o;
        else { failure=UNSUPPORTED; return -1; }
    }
    if (user) {
        if (submittedUser && !pass) { failure=REJECTED; return -1; }
        if(openconnect_set_option_value(user,username)) return -1;
        submittedUser=1;
    }
    if (!pass) { if(user) return 0; failure=UNSUPPORTED; return -1; }
    if (stopping) return OC_FORM_RESULT_CANCELLED;
    publish(PASSWORD);
    if (WaitForSingleObject(answer,180000)!=WAIT_OBJECT_0) { failure=TIMEOUT; return -1; }
    if (stopping) return OC_FORM_RESULT_CANCELLED;
    if (!vpn_admin()) { failure=PERMISSION; return -1; }
    if (adapter_active()) { failure=CONFLICT; return -1; }
    attempted=1;
    return openconnect_set_option_value(pass,secret);
}
static int submit_locked(const char *input,int save,int use_saved) {
    if (vpn_phase()!=PASSWORD || stopping || !vpn_admin() || adapter_active()) return 0;
    if (use_saved) {
        if (!read_saved_password(secret)) return 0;
    } else {
        if (!*input || strlen(input)>=sizeof secret) return 0;
        strcpy(secret,input);
    }
    remember=save;
    publish(AUTH); SetEvent(answer);
    return 1;
}
API int vpn_submit(const char *input,int save,int use_saved) {
    AcquireSRWLockExclusive(&gate);
    int ok=submit_locked(input,save,use_saved);
    ReleaseSRWLockExclusive(&gate);
    return ok;
}
API void vpn_stop(void) {
    AcquireSRWLockExclusive(&gate);
    if(vpn_phase()>=CONTACT && vpn_phase()<=STOPPING) {
        InterlockedExchange(&stopping,1); publish(STOPPING);
        if(answer) SetEvent(answer);
        if(command!=INVALID_SOCKET) send(command,"x",1,0);
    }
    ReleaseSRWLockExclusive(&gate);
}
static DWORD WINAPI worker(void *unused) {
    failure=NETWORK;
    vpn=openconnect_vpninfo_new("AnyConnect-compatible OpenConnect VPN Agent",
        certificate,NULL,form,progress,NULL);
    if(!vpn || openconnect_set_protocol(vpn,"anyconnect") || openconnect_parse_url(vpn,endpoint)) goto done;
    openconnect_set_dpd(vpn,20);
    openconnect_set_reconnected_handler(vpn,restored);
    const char *name=openconnect_get_dnsname(vpn);
    if(!name || strlen(name)>=sizeof host) goto done;
    strcpy(host,name); port=openconnect_get_port(vpn);
    AcquireSRWLockExclusive(&gate);
    command=openconnect_setup_cmd_pipe(vpn);
    ReleaseSRWLockExclusive(&gate);
    if(stopping || command==INVALID_SOCKET) goto done;
    int auth_result=openconnect_obtain_cookie(vpn);
    if(auth_result || stopping) {
        // An ambiguous password submission must never be replayed as a network retry.
        if(failure==NETWORK && (attempted || auth_result==-EPERM)) failure=REJECTED;
        goto done;
    }
    if(!attempted || !vpn_admin()) { failure=PERMISSION; goto done; }
    if(!openconnect_get_dnsname(vpn) || _stricmp(host,openconnect_get_dnsname(vpn)) ||
       port!=openconnect_get_port(vpn)) { failure=CERTIFICATE; goto done; }
    if(remember) saveFailed=!save_password();
    SecureZeroMemory(secret,sizeof secret);
    publish(TUNNEL);
    if(adapter_active()) { failure=CONFLICT; goto done; }
    int handshake=openconnect_make_cstp_connection(vpn);
    if(handshake || stopping) {
        if(failure!=CERTIFICATE && (handshake==-EPERM || handshake==-EINVAL))
            failure=REJECTED;
        goto done;
    }
    failure=DRIVER;
    WCHAR path[MAX_PATH]; char script[MAX_PATH*4];
    DWORD pathLen=GetModuleFileNameW(NULL,path,MAX_PATH);
    if(!pathLen || pathLen>=MAX_PATH || !wcsrchr(path,L'\\')) goto done;
    *wcsrchr(path,L'\\')=0;
    if(wcslen(path)+22>=MAX_PATH) goto done;
    wcscat(path,L"\\vpnc-script-win.js");
    if(GetFileAttributesW(path)==INVALID_FILE_ATTRIBUTES ||
        !WideCharToMultiByte(CP_UTF8,0,path,-1,script,sizeof script,NULL,NULL)) goto done;
    invalidRouteConfig=0;
    if(openconnect_setup_tun_device(vpn,script,NULL) || invalidRouteConfig) goto done;
    const struct oc_ip_info *ip=NULL;
    if(!openconnect_get_ip_info(vpn,&ip,NULL,NULL) && ip)
        snprintf(address,sizeof address,"%s",ip->addr?ip->addr:(ip->addr6?ip->addr6:""));
    openconnect_setup_dtls(vpn,60);
    failure=INTERRUPTED;
    restored(NULL);
    if (!stopping) publish(ONLINE);
    // A zero retry budget keeps the library's immediate session repair.
    // The UI owns all subsequent delayed retries. Zero return means PAUSE.
    int result;
    do {
        result=openconnect_mainloop(vpn,0,5);
    } while(result==0);
    if(failure!=CERTIFICATE) {
        if(result==-EPIPE) failure=REMOTE_END;
        else if(result==-EPERM) failure=EXPIRED;
        else if(result==-EINVAL) failure=REJECTED;
    }
done:
    AcquireSRWLockExclusive(&gate);
    command=INVALID_SOCKET;
    if (vpn_phase()==PASSWORD) publish(STOPPING);
    ReleaseSRWLockExclusive(&gate);
    if(vpn) openconnect_vpninfo_free(vpn);
    vpn=NULL;
    AcquireSRWLockExclusive(&gate);
    SecureZeroMemory(secret,sizeof secret);
    CloseHandle(answer); answer=NULL;
    publish(stopping?IDLE:failure);
    ReleaseSRWLockExclusive(&gate);
    return 0;
}
API int vpn_begin(const char *url,const char *user) {
    if ((vpn_phase()>=CONTACT && vpn_phase()<=STOPPING) || strncmp(url,"https://",8) ||
        strlen(url)>=sizeof endpoint || !*user || strlen(user)>=sizeof username ||
        !make_target(url,user,target)) return 0;
    static int initialized;
    if(!initialized) {
        WSADATA ws;
        if(WSAStartup(MAKEWORD(2,2),&ws) || openconnect_init_ssl()) return 0;
        initialized=1;
    }
    strcpy(endpoint,url); strcpy(username,user); address[0]=0;
    stopping=attempted=submittedUser=remember=saveFailed=0;
    answer=CreateEventW(NULL,TRUE,FALSE,NULL);
    if(!answer) return 0;
    publish(CONTACT);
    HANDLE thread=CreateThread(NULL,0,worker,NULL,0,NULL);
    if(!thread) { CloseHandle(answer); answer=NULL; publish(IDLE); return 0; }
    CloseHandle(thread); return 1;
}

