#include <assert.h>
#include <stdio.h>
#include "../native/credential_target.h"

int main(void) {
    WCHAR original[1024], other[1024], again[1024];
    assert(make_target("https://vpn.example.com/Team","User",original));
    assert(make_target("https://vpn.example.com/Team","User",again));
    assert(!wcscmp(original,again));
    assert(make_target("https://vpn.example.com/Team","user",other));
    assert(_wcsicmp(original,other));
    assert(make_target("https://vpn.example.com/team","User",other));
    assert(_wcsicmp(original,other));
    assert(make_target("https://vpn.example.com/Team","User/extra",other));
    assert(_wcsicmp(original,other));
    assert(!wcsncmp(original,L"Kuon.Connect/v2/",16));
    assert(wcslen(original)==80);
    puts("Case-sensitive credential target checks passed");
    return 0;
}
