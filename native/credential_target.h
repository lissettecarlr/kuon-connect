#ifndef KUON_CREDENTIAL_TARGET_H
#define KUON_CREDENTIAL_TARGET_H
#include <windows.h>
#include <bcrypt.h>
#include <string.h>
#include <wchar.h>

// Windows credential names are case-insensitive. Hash the exact input bytes
// with a separator (NUL cannot occur in either C string).
static int make_target(const char *url,const char *user,WCHAR *out) {
    BCRYPT_ALG_HANDLE algorithm=NULL;
    BCRYPT_HASH_HANDLE hash=NULL;
    unsigned char digest[32];
    int ok=BCryptOpenAlgorithmProvider(&algorithm,BCRYPT_SHA256_ALGORITHM,NULL,0)==0 &&
        BCryptCreateHash(algorithm,&hash,NULL,0,NULL,0,0)==0 &&
        BCryptHashData(hash,(PUCHAR)url,(ULONG)strlen(url)+1,0)==0 &&
        BCryptHashData(hash,(PUCHAR)user,(ULONG)strlen(user),0)==0 &&
        BCryptFinishHash(hash,digest,sizeof digest,0)==0;
    if(hash) BCryptDestroyHash(hash);
    if(algorithm) BCryptCloseAlgorithmProvider(algorithm,0);
    if(!ok) return 0;
    static const WCHAR hex[]=L"0123456789abcdef";
    wcscpy(out,L"Kuon.Connect/v2/");
    size_t n=wcslen(out);
    for(size_t i=0;i<sizeof digest;i++) {
        out[n++]=hex[digest[i]>>4]; out[n++]=hex[digest[i]&15];
    }
    out[n]=0;
    return 1;
}
#endif
