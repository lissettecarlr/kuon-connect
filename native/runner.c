#define UNICODE
#define _UNICODE

#include <stdbool.h>
#include <wchar.h>
#include <windows.h>
#include <shellapi.h>
#include <flutter_windows.h>

__declspec(dllimport) int vpn_phase(void);
__declspec(dllimport) void vpn_stop(void);
static FlutterDesktopViewControllerRef view;
static HWND child,window;
static NOTIFYICONDATAW tray;
int option_read(unsigned index);
static volatile LONG events;
static int currentStatus=-1;
static UINT explorerReady;
static void show(void);
__declspec(dllexport) int take_events(void) {
    return InterlockedExchange(&events,0);
}
// Same ordering as TrayState. Only fixed, non-sensitive text reaches Explorer.
__declspec(dllexport) void set_tray_state(int status) {
    static const wchar_t *names[]={L"未连接",L"正在连接",L"已连接",L"等待网络恢复",L"正在重连",L"连接失败",L"需要登录",L"正在断开",L"等待重试"};
    static const int icons[]={102,101,103,104,104,105,101,102,104};
    if(status<0 || status>=ARRAYSIZE(names) || status==currentStatus) return;
    currentStatus=status;
    if(!tray.hWnd) return;
    tray.hIcon=LoadIconW(GetModuleHandleW(NULL),MAKEINTRESOURCE(icons[status]));
    swprintf(tray.szTip,ARRAYSIZE(tray.szTip),L"Kuon Connect · %ls",names[status]);
    Shell_NotifyIconW(NIM_MODIFY,&tray);
    if ((status==5 || status==6) && !IsWindowVisible(window)) show();
}
#define WM_TRAY (WM_APP+1)

__declspec(dllexport) int restart_elevated(int automatic) {
    WCHAR path[MAX_PATH];
    DWORD n=GetModuleFileNameW(NULL,path,MAX_PATH);
    if (!n || n>=MAX_PATH) return 0;
    if ((INT_PTR)ShellExecuteW(window,L"runas",path,automatic?L"--auto-resume":L"--resume",NULL,SW_SHOW)<=32) return 0;
    PostMessageW(window,WM_COMMAND,2,0);
    return 1;
}
__declspec(dllexport) int open_project_homepage(void) {
    WCHAR explorer[MAX_PATH];
    UINT n=GetWindowsDirectoryW(explorer,ARRAYSIZE(explorer));
    if(!n || n+13>=ARRAYSIZE(explorer)) return 0;
    wcscat(explorer,L"\\explorer.exe");
    // Delegate the fixed HTTPS address to Explorer's normal desktop shell.
    return (INT_PTR)ShellExecuteW(window,L"open",explorer,
        L"https://github.com/lissettecarlr/kuon-connect",NULL,SW_SHOWNORMAL)>32;
}
static void show(void) {
    ShowWindow(window,SW_RESTORE); SetForegroundWindow(window); SetFocus(child);
}
static LRESULT CALLBACK handler(HWND hwnd,UINT msg,WPARAM wp,LPARAM lp) {
    LRESULT result=0;
    if(view && FlutterDesktopViewControllerHandleTopLevelWindowProc(view,hwnd,msg,wp,lp,&result)) return result;
    if(explorerReady && msg==explorerReady && tray.hWnd){
        if(!Shell_NotifyIconW(NIM_ADD,&tray)) show();
        return 0;
    }
    switch(msg) {
        case WM_POWERBROADCAST:
            if(wp==PBT_APMRESUMEAUTOMATIC || wp==PBT_APMRESUMESUSPEND)
                InterlockedOr(&events,1);
            return TRUE;
        case WM_SIZE:
            if(child && wp!=SIZE_MINIMIZED) MoveWindow(child,0,0,LOWORD(lp),HIWORD(lp),TRUE);
            return 0;
        case WM_DPICHANGED: {
            RECT *r=(RECT*)lp;
            SetWindowPos(hwnd,NULL,r->left,r->top,r->right-r->left,r->bottom-r->top,SWP_NOZORDER|SWP_NOACTIVATE);
            return 0;
        }
        case WM_SETFOCUS: if(child) SetFocus(child); return 0;
        case WM_TRAY:
            if(lp==WM_LBUTTONUP) show();
            if(lp==WM_RBUTTONUP) {
                POINT p; GetCursorPos(&p); SetForegroundWindow(hwnd);
                HMENU menu=CreatePopupMenu();
                AppendMenuW(menu,MF_STRING,1,L"打开 Kuon Connect");
                if(currentStatus==2) AppendMenuW(menu,MF_STRING,3,L"断开连接");
                else if(currentStatus==1 || currentStatus==3 || currentStatus==4 || currentStatus==6 || currentStatus==8)
                    AppendMenuW(menu,MF_STRING,3,L"取消连接");
                AppendMenuW(menu,MF_STRING,2,L"退出");
                TrackPopupMenu(menu,TPM_RIGHTBUTTON,p.x,p.y,0,hwnd,NULL); DestroyMenu(menu);
            }
            return 0;
        case WM_COMMAND:
            if(LOWORD(wp)==1) { show();return 0; }
            if(LOWORD(wp)==3) { InterlockedOr(&events,2);vpn_stop();return 0; }
            if(LOWORD(wp)!=2) break;
            // Explicit exit waits for the client's own tunnel to clean up.
            InterlockedOr(&events,4); vpn_stop(); SetTimer(hwnd,1,100,NULL); return 0;
        case WM_TIMER:
            if(wp==1 && (vpn_phase()==0 || vpn_phase()>6)) DestroyWindow(hwnd);
            return 0;
        case WM_CLOSE:
            if(option_read(0) && tray.hWnd) { ShowWindow(hwnd,SW_HIDE); return 0; }
            SendMessage(hwnd,WM_COMMAND,2,0); return 0;
        case WM_DESTROY:
            Shell_NotifyIconW(NIM_DELETE,&tray);
            PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(hwnd,msg,wp,lp);
}
int WINAPI WinMain(HINSTANCE inst,HINSTANCE prev,LPSTR args,int cmd) {
    // Resolve packaged assets from the EXE directory regardless of launch context.
    WCHAR ownPath[MAX_PATH];
    DWORD pathLength=GetModuleFileNameW(NULL,ownPath,ARRAYSIZE(ownPath));
    if(!pathLength || pathLength>=ARRAYSIZE(ownPath) || !wcsrchr(ownPath,L'\\')) return 5;
    *wcsrchr(ownPath,L'\\')=0;
    if(!SetCurrentDirectoryW(ownPath)) return 5;
    if(!SetDefaultDllDirectories(LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32)) return 5;
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    CoInitializeEx(NULL,COINIT_APARTMENTTHREADED);
    WNDCLASSW wc={0};
    wc.hInstance=inst; wc.lpfnWndProc=handler; wc.lpszClassName=L"KuonConnectWindow";
    wc.hCursor=LoadCursorW(NULL,IDC_ARROW); wc.hIcon=LoadIconW(inst,MAKEINTRESOURCE(101));
    wc.hbrBackground=(HBRUSH)(COLOR_WINDOW+1);
    if(!RegisterClassW(&wc)) return 1;
    int dpi=GetDpiForSystem();
    RECT box={0,0,MulDiv(432,dpi,96),MulDiv(368,dpi,96)};
    DWORD style=WS_OVERLAPPED|WS_CAPTION|WS_SYSMENU|WS_MINIMIZEBOX;
    AdjustWindowRectExForDpi(&box,style,FALSE,0,dpi);
    int w=box.right-box.left,h=box.bottom-box.top;
    window=CreateWindowW(wc.lpszClassName,L"Kuon Connect",style,
        (GetSystemMetrics(SM_CXSCREEN)-w)/2,(GetSystemMetrics(SM_CYSCREEN)-h)/2,
        w,h,NULL,NULL,inst,NULL);
    if(!window) return 2;
    FlutterDesktopEngineProperties props={0};
    props.assets_path=L"data\\flutter_assets"; props.icu_data_path=L"data\\icudtl.dat";
    props.aot_library_path=L"data\\app.so";
    const char *resume="resume";
    const char *autoResume="auto-resume";
    const char *startup="startup";
    const char *check="check";
    if(!strcmp(args,"--auto-resume")) { props.dart_entrypoint_argc=1; props.dart_entrypoint_argv=&autoResume; }
    if(!strcmp(args,"--startup")) { props.dart_entrypoint_argc=1; props.dart_entrypoint_argv=&startup; }
    if(!strcmp(args,"--check-gateway")) { props.dart_entrypoint_argc=1; props.dart_entrypoint_argv=&check; }
    if(!strcmp(args,"--resume")) { props.dart_entrypoint_argc=1; props.dart_entrypoint_argv=&resume; }
    FlutterDesktopEngineRef engine=FlutterDesktopEngineCreate(&props);
    if(!engine) return 3;
    GetClientRect(window,&box);
    view=FlutterDesktopViewControllerCreate(box.right,box.bottom,engine);
    if(!view) return 4;
    child=FlutterDesktopViewGetHWND(FlutterDesktopViewControllerGetView(view));
    SetParent(child,window);
    MoveWindow(child,0,0,box.right,box.bottom,TRUE);
    explorerReady=RegisterWindowMessageW(L"TaskbarCreated");
    tray.cbSize=sizeof tray; tray.hWnd=window; tray.uID=1;
    tray.uFlags=NIF_ICON|NIF_MESSAGE|NIF_TIP;
    tray.uCallbackMessage=WM_TRAY; tray.hIcon=wc.hIcon;
    wcscpy(tray.szTip,L"Kuon Connect");
    if(!Shell_NotifyIconW(NIM_ADD,&tray)) tray.hWnd=NULL;
    FlutterDesktopViewControllerForceRedraw(view);
    set_tray_state(0);
    if(strcmp(args,"--check-gateway") && (!tray.hWnd || !option_read(1) ||
       !strcmp(args,"--resume"))) { ShowWindow(window,SW_SHOW); SetFocus(child); }
    MSG msg;
    while(GetMessageW(&msg,NULL,0,0)>0) { TranslateMessage(&msg); DispatchMessageW(&msg); }
    FlutterDesktopViewControllerDestroy(view); CoUninitialize();
    return 0;
}


