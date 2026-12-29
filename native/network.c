#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <iphlpapi.h>
#include <stdlib.h>

// Local-only snapshot: no Internet probe, DNS query or destination logging.
// 0 means no active uplink; a failed enumeration is unknown, never offline.
__declspec(dllexport) int uplink_signature(void) {
    ULONG size=16384;
    IP_ADAPTER_ADDRESSES *list=NULL;
    DWORD rc=ERROR_BUFFER_OVERFLOW;
    for(int i=0;i<3 && rc==ERROR_BUFFER_OVERFLOW;i++){
        free(list); list=malloc(size);
        if(!list) return -1;
        rc=GetAdaptersAddresses(AF_UNSPEC,GAA_FLAG_INCLUDE_GATEWAYS |
            GAA_FLAG_SKIP_DNS_SERVER | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_ANYCAST,
            NULL,list,&size);
    }
    if(rc!=NO_ERROR){ free(list); return rc==ERROR_NO_DATA?0:-1; }
    unsigned result=0;
    int local=0,found=0;
    for(IP_ADAPTER_ADDRESSES *p=list;p;p=p->Next){
        if(p->OperStatus!=IfOperStatusUp || p->IfType==IF_TYPE_SOFTWARE_LOOPBACK ||
           p->IfType==IF_TYPE_TUNNEL || !p->FirstUnicastAddress ||
           (p->Description && (wcsstr(p->Description,L"Wintun") || wcsstr(p->Description,L"OpenConnect")))) continue;
        local=1;
        if(!p->FirstGatewayAddress && p->IfType!=IF_TYPE_PPP) continue;
        unsigned signature=p->IfIndex+1;
        for(IP_ADAPTER_UNICAST_ADDRESS *a=p->FirstUnicastAddress;a;a=a->Next) {
            const SOCKADDR *sa=a->Address.lpSockaddr;
            if(sa && sa->sa_family==AF_INET)
                signature^=((const SOCKADDR_IN *)sa)->sin_addr.s_addr;
        }
        found=1;
        result^=signature*2654435761u;
    }
    free(list);
    // Local-only and static-route networks can still host a VPN gateway.
    return found?(int)((result & 0x7ffffffeu)+1):(local?-1:0);
}
