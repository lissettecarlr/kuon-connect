#include <windows.h>
#include <stdio.h>


// The same production functions operate below a disposable, process-specific
// registry root. No test entry is installed in the user's actual Run key.
static HKEY isolated;
static HKEY current_user(void) { return HKEY_CURRENT_USER; }
#undef HKEY_CURRENT_USER
#define HKEY_CURRENT_USER isolated
#include "../native/preferences.c"

int main(void) {
    WCHAR key[128], actual[MAX_PATH], expected[MAX_PATH], path[MAX_PATH];
    swprintf(key,128,L"Software\\Kuon-Preferences-Test-%lu", GetCurrentProcessId());
    DWORD disposition=0;
    if(RegCreateKeyExW(current_user(),key,0,NULL,0,KEY_ALL_ACCESS,NULL,&isolated,&disposition)!=ERROR_SUCCESS) return 3;
    if(disposition!=REG_CREATED_NEW_KEY) return 4;
    int result=1;
    if(launch_enabled() || automatic_enabled()) goto cleanup;
    if(!set_launch(1) || !launch_enabled() || automatic_enabled()) goto cleanup;
    DWORD bytes=sizeof actual;
    if (RegGetValueW(isolated,runKey,runName,RRF_RT_REG_SZ,NULL,actual,&bytes)!=0) goto cleanup;
    GetModuleFileNameW(NULL,path,MAX_PATH);
    swprintf(expected,MAX_PATH,L"\"%ls\" --startup",path);
    if(wcscmp(actual,expected)!=0) goto cleanup;
    if(!set_automatic(1) || !automatic_enabled()) goto cleanup;
    if(!set_launch(0) || launch_enabled() || !automatic_enabled()) goto cleanup;
    if(!set_automatic(0) || automatic_enabled()) goto cleanup;
    if(option_read(0)!=1 || option_read(1)!=0 || option_read(2)!=1 ||
       option_read(5)!=0 || option_read(6)!=60) goto cleanup;
    if(!option_write(5,3) || !option_write(6,30) || option_read(5)!=3 ||
       option_read(6)!=30 || option_write(5,-1) || option_write(6,0) ||
       option_write(7,1) || option_read(7)!=-1) goto cleanup;
    result=0;
cleanup:
    RegCloseKey(isolated);
    if(RegDeleteTreeW(current_user(),key)!=ERROR_SUCCESS) return 2;
    puts(result?"FAILED":"Isolated Windows startup and automatic preferences passed");
    return result;
}

