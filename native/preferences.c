#define UNICODE
#include <windows.h>
#include <wchar.h>

// Only change the current user's own launch entry, on explicit opt-in.
static const WCHAR runKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
static const WCHAR runName[] = L"Kuon Connect";
static const WCHAR appKey[] = L"Software\\Kuon Connect";
static const WCHAR autoName[] = L"AutoConnect";

static int startup_command(WCHAR *command) {
    WCHAR path[MAX_PATH];
    DWORD n = GetModuleFileNameW(NULL, path, MAX_PATH);
    if (!n || n >= MAX_PATH) return 0;
    int chars = swprintf(command, MAX_PATH, L"\"%ls\" --startup", path);
    return chars > 0 && chars < MAX_PATH;
}

__declspec(dllexport) int launch_enabled(void) {
    WCHAR expected[MAX_PATH], actual[MAX_PATH];
    DWORD size = sizeof actual;
    return startup_command(expected) &&
        RegGetValueW(HKEY_CURRENT_USER, runKey, runName, RRF_RT_REG_SZ,
                     NULL, actual, &size) == ERROR_SUCCESS &&
        _wcsicmp(expected, actual) == 0;
}

__declspec(dllexport) int set_launch(int enabled) {
    if (!enabled) {
        if (!launch_enabled()) return 1;
        return RegDeleteKeyValueW(HKEY_CURRENT_USER, runKey, runName) == ERROR_SUCCESS;
    }
    WCHAR command[MAX_PATH];
    if (!startup_command(command)) return 0;
    return RegSetKeyValueW(HKEY_CURRENT_USER, runKey, runName, REG_SZ,
                           command, (DWORD)((wcslen(command)+1)*sizeof(WCHAR))) == ERROR_SUCCESS;
}

__declspec(dllexport) int automatic_enabled(void) {
    DWORD value = 0, size = sizeof value;
    return RegGetValueW(HKEY_CURRENT_USER, appKey, autoName, RRF_RT_REG_DWORD,
                        NULL, &value, &size) == ERROR_SUCCESS && value == 1;
}

__declspec(dllexport) int set_automatic(int enabled) {
    DWORD value = enabled ? 1 : 0;
    return RegSetKeyValueW(HKEY_CURRENT_USER, appKey, autoName, REG_DWORD,
                           &value, sizeof value) == ERROR_SUCCESS;
}

// Indices match the Option enum in lib/preferences.dart.
static const struct {const WCHAR *key; int initial;} options[]={
    {L"CloseToTray",1},{L"StartHidden",0},{L"Reconnect",1},
    {L"OnNetworkReturn",1},{L"OnWake",1},{L"RetryLimit",0},{L"RetryCap",60}
};
static int valid_option(unsigned i,int value){
    if(i<5) return value==0 || value==1;
    if(i==5) return value==0 || value==3 || value==5 || value==10;
    return i==6 && (value==15 || value==30 || value==60 || value==120);
}
__declspec(dllexport) int option_read(unsigned i){
    if(i>=ARRAYSIZE(options)) return -1;
    DWORD value=0, size=sizeof value;
    if(RegGetValueW(HKEY_CURRENT_USER,appKey,options[i].key,RRF_RT_REG_DWORD,NULL,&value,&size)==ERROR_SUCCESS &&
       valid_option(i,(int)value)) return (int)value;
    return options[i].initial;
}
__declspec(dllexport) int option_write(unsigned i,int value){
    if(!valid_option(i,value)) return 0;
    return RegSetKeyValueW(HKEY_CURRENT_USER,appKey,options[i].key,REG_DWORD,&value,sizeof value)==ERROR_SUCCESS;
}
