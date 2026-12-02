#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shellapi.h>
#include <commdlg.h>
#include <stdint.h>
#include <cstring>
#include <cwchar>
#include "mautrail.h"

static constexpr UINT TRAY=WM_APP+1;
static constexpr UINT_PTR RENDER_TIMER=1;
static const wchar_t *names[]={L"Comet",L"Neon",L"Stardust",L"Minimal ribbon",L"Rainbow",L"Ink",L"Ghost",L"Lightning"};
static DWORD languageChoice=0;
static bool chineseUI(){
    return languageChoice==1 || (languageChoice==0 && PRIMARYLANGID(GetUserDefaultUILanguage())==LANG_CHINESE);
}
static const wchar_t *tr(const wchar_t *en,const wchar_t *zh){return chineseUI()?zh:en;}
static const wchar_t *namesZh[]={L"彗星拖尾",L"霓虹光带",L"星尘粒子",L"极简丝带",L"彩虹流光",L"墨迹拖尾",L"幽灵残影",L"能量闪电"};
static MtEngine *engine=nullptr;
static MtConfig cfg;
static HWND controller=nullptr,overlay=nullptr;
static bool rendering=false;
static HDC dibDC=nullptr;
static HBITMAP bitmap=nullptr;
static HGDIOBJ previous=nullptr;
static void *bits=nullptr;
static int bw=0,bh=0;
static UINT taskbarCreated=0;
static HICON appIcon=nullptr;
static LARGE_INTEGER frequency{};
static double now(){LARGE_INTEGER x;QueryPerformanceCounter(&x);return (double)x.QuadPart/(double)frequency.QuadPart;}
static void load(){
    cfg=mt_preset(0);MtConfig temp{};DWORD size=sizeof(temp);
    DWORD langSize=sizeof(languageChoice);
    if(RegGetValueW(HKEY_CURRENT_USER,L"Software\\MauTrail",L"Language",RRF_RT_REG_DWORD,nullptr,&languageChoice,&langSize)!=ERROR_SUCCESS||languageChoice>2)languageChoice=0;
    if(RegGetValueW(HKEY_CURRENT_USER,L"Software\\MauTrail",L"ConfigV1",RRF_RT_REG_BINARY,nullptr,&temp,&size)==ERROR_SUCCESS
        &&size==sizeof(temp)&&temp.preset<8&&temp.trigger<3&&temp.duration>=.08f&&temp.duration<=1.2f)cfg=temp;
}
static void save(){
    HKEY key;if(RegCreateKeyExW(HKEY_CURRENT_USER,L"Software\\MauTrail",0,nullptr,0,KEY_SET_VALUE,nullptr,&key,nullptr)==ERROR_SUCCESS){
        RegSetValueExW(key,L"ConfigV1",0,REG_BINARY,reinterpret_cast<const BYTE*>(&cfg),sizeof(cfg));
        RegSetValueExW(key,L"Language",0,REG_DWORD,reinterpret_cast<const BYTE*>(&languageChoice),sizeof(languageChoice));RegCloseKey(key);
    }
}
static void releaseBitmap(){
    if(dibDC&&previous)SelectObject(dibDC,previous);
    if(bitmap)DeleteObject(bitmap);
    if(dibDC)DeleteDC(dibDC);
    dibDC=nullptr;bitmap=nullptr;previous=nullptr;bits=nullptr;bw=bh=0;
}
static void hide(){if(overlay)ShowWindow(overlay,SW_HIDE);}
static void stop(){
    if(rendering){KillTimer(controller,RENDER_TIMER);rendering=false;}hide();
}
static void registerInput(){
    RAWINPUTDEVICE r{};r.usUsagePage=1;r.usUsage=2;
    r.dwFlags=cfg.enabled?RIDEV_INPUTSINK:RIDEV_REMOVE;r.hwndTarget=cfg.enabled?controller:nullptr;
    if(!RegisterRawInputDevices(&r,1,sizeof(r))&&cfg.enabled){
        cfg.enabled=0;mt_configure(engine,cfg);
        MessageBoxW(nullptr,tr(L"Unable to register mouse input. MauTrail is disabled.",L"无法注册鼠标输入，MauTrail 已停用。"),L"MauTrail",MB_OK|MB_ICONWARNING);
    }
}
static void apply(){mt_configure(engine,cfg);stop();registerInput();save();}
static bool ensureBitmap(int w,int h){
    if(w==bw&&h==bh&&bits)return true;
    releaseBitmap();
    BITMAPINFO bi{};bi.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);
    bi.bmiHeader.biWidth=w;bi.bmiHeader.biHeight=-h;
    bi.bmiHeader.biPlanes=1;bi.bmiHeader.biBitCount=32;bi.bmiHeader.biCompression=BI_RGB;
    dibDC=CreateCompatibleDC(nullptr);if(!dibDC)return false;
    bitmap=CreateDIBSection(dibDC,&bi,DIB_RGB_COLORS,&bits,nullptr,0);
    if(!bitmap||!bits){releaseBitmap();return false;}
    previous=SelectObject(dibDC,bitmap);if(!previous||previous==HGDI_ERROR){previous=nullptr;releaseBitmap();return false;}
    bw=w;bh=h;return true;
}
static void render(){
    double t=now();MtFrame f{};
    if(!mt_render(engine,t,&f)){
        hide();if(!mt_alive(engine,t)){stop();releaseBitmap();}return;
    }
    if(!ensureBitmap((int)f.width,(int)f.height)){stop();mt_clear(engine);return;}
    std::memcpy(bits,f.pixels,(size_t)f.width*f.height*4);
    POINT dest{f.x,f.y},src{0,0};SIZE size{(LONG)f.width,(LONG)f.height};
    BLENDFUNCTION blend{AC_SRC_OVER,0,255,AC_SRC_ALPHA};
    if(UpdateLayeredWindow(overlay,nullptr,&dest,&size,dibDC,&src,0,&blend,ULW_ALPHA)){
        if(!IsWindowVisible(overlay))ShowWindow(overlay,SW_SHOWNOACTIVATE);
    }else{hide();}
}
static void tray(DWORD message){
    NOTIFYICONDATAW n{};n.cbSize=sizeof(n);n.hWnd=controller;n.uID=1;n.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP;
    n.uCallbackMessage=TRAY;n.hIcon=appIcon?appIcon:LoadIconW(nullptr,IDI_APPLICATION);lstrcpynW(n.szTip,L"MauTrail",ARRAYSIZE(n.szTip));
    Shell_NotifyIconW(message,&n);
}
static void add(HMENU menu,UINT id,const wchar_t* text,bool checked=false){
    AppendMenuW(menu,MF_STRING|(checked?MF_CHECKED:0),id,text);
}
static void sub(HMENU menu,const wchar_t* title,UINT base,const wchar_t* const *values,int count,int selection=-1){
    HMENU m=CreatePopupMenu();for(int i=0;i<count;i++)add(m,base+i,values[i],i==selection);
    AppendMenuW(menu,MF_POPUP,(UINT_PTR)m,title);
}
static void command(UINT id){
    if(id>=800&&id<803){languageChoice=id-800;save();return;}
    if(id==1){cfg.enabled=!cfg.enabled;}
    else if(id==2){DestroyWindow(controller);return;}
    else if(id==3){cfg.particles=!cfg.particles;if(cfg.emission==0)cfg.emission=30;}
    else if(id==4){
        CHOOSECOLORW cc{};static COLORREF custom[16]{};
        cc.lStructSize=sizeof(cc);cc.hwndOwner=controller;cc.rgbResult=RGB((cfg.rgb>>16)&255,(cfg.rgb>>8)&255,cfg.rgb&255);
        cc.lpCustColors=custom;cc.Flags=CC_RGBINIT|CC_FULLOPEN;
        if(!ChooseColorW(&cc))return;
        cfg.rgb=((uint32_t)GetRValue(cc.rgbResult)<<16)|((uint32_t)GetGValue(cc.rgbResult)<<8)|GetBValue(cc.rgbResult);
    }
    else if(id==5||(id>=100&&id<108)){uint32_t e=cfg.enabled,t=cfg.trigger;cfg=mt_preset(id==5?cfg.preset:id-100);cfg.enabled=e;cfg.trigger=t;}
    else if(id>=200&&id<203){cfg.trigger=id-200;}
    else if(id>=300&&id<306){float v[]={.12f,.18f,.27f,.45f,.7f,1.f};cfg.duration=v[id-300];}
    else if(id>=400&&id<407){float v[]={2,3,5,8,12,18,24};cfg.width=v[id-400];}
    else if(id>=500&&id<505){float v[]={.25f,.5f,.75f,.9f,1.f};cfg.opacity=v[id-500];}
    else if(id>=600&&id<604){float v[]={0,.2f,.5f,.85f};cfg.glow=v[id-600];}
    else if(id>=700&&id<704){float v[]={10,30,60,90};cfg.emission=v[id-700];cfg.particles=1;}
    else return;
    apply();
}
static void menu(){
    HMENU m=CreatePopupMenu();add(m,1,tr(L"Enable MauTrail",L"启用 MauTrail"),cfg.enabled!=0);AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    sub(m,tr(L"Effect",L"拖尾效果"),100,chineseUI()?namesZh:names,8,cfg.preset);
    const wchar_t *triggers[]={tr(L"Always while moving",L"移动时始终显示"),tr(L"Fast motion",L"快速移动"),tr(L"Shake / turn",L"摇晃／转向")};
    const wchar_t *lengths[]={tr(L"120 ms",L"120 毫秒"),tr(L"180 ms",L"180 毫秒"),tr(L"270 ms",L"270 毫秒"),tr(L"450 ms",L"450 毫秒"),tr(L"700 ms",L"700 毫秒"),tr(L"1000 ms",L"1000 毫秒")};
    const wchar_t *widths[]={L"2",L"3",L"5",L"8",L"12",L"18",L"24"};
    const wchar_t *opacity[]={L"25%",L"50%",L"75%",L"90%",L"100%"};
    const wchar_t *glows[]={tr(L"Off",L"关闭"),tr(L"Subtle",L"轻微"),tr(L"Medium",L"中等"),tr(L"Strong",L"强烈")};
    const wchar_t *rates[]={tr(L"10 / sec",L"10 个／秒"),tr(L"30 / sec",L"30 个／秒"),tr(L"60 / sec",L"60 个／秒"),tr(L"90 / sec",L"90 个／秒")};
    wchar_t title[100];sub(m,tr(L"Trigger",L"触发方式"),200,triggers,3,cfg.trigger);
    swprintf_s(title,tr(L"Length (%.0f ms)",L"拖尾时长（%.0f 毫秒）"),cfg.duration*1000);sub(m,title,300,lengths,6);
    swprintf_s(title,tr(L"Width (%.0f)",L"拖尾粗细（%.0f）"),cfg.width);sub(m,title,400,widths,7);
    swprintf_s(title,tr(L"Opacity (%.0f%%)",L"不透明度（%.0f%%）"),cfg.opacity*100);sub(m,title,500,opacity,5);
    sub(m,tr(L"Glow",L"发光强度"),600,glows,4);sub(m,tr(L"Particle rate",L"粒子发射速率"),700,rates,4);
    add(m,3,tr(L"Particles",L"启用粒子"),cfg.particles!=0);add(m,4,tr(L"Choose color...",L"自定义颜色…"));add(m,5,tr(L"Reset current effect",L"重置当前效果"));
    AppendMenuW(m,MF_SEPARATOR,0,nullptr);
    const wchar_t *languages[]={tr(L"Follow system",L"跟随系统"),L"简体中文",L"English"};
    sub(m,tr(L"Language",L"语言"),800,languages,3,languageChoice);
    add(m,2,tr(L"Quit MauTrail",L"退出 MauTrail"));
    POINT p;GetCursorPos(&p);SetForegroundWindow(controller);
    UINT id=TrackPopupMenu(m,TPM_RETURNCMD|TPM_RIGHTBUTTON|TPM_NONOTIFY,p.x,p.y,0,controller,nullptr);
    DestroyMenu(m);PostMessageW(controller,WM_NULL,0,0);if(id)command(id);
}
static LRESULT CALLBACK overlayProc(HWND h,UINT m,WPARAM w,LPARAM l){
    if(m==WM_NCHITTEST)return HTTRANSPARENT;
    if(m==WM_MOUSEACTIVATE)return MA_NOACTIVATE;
    return DefWindowProcW(h,m,w,l);
}
static LRESULT CALLBACK controllerProc(HWND h,UINT m,WPARAM w,LPARAM l){
    if(m==taskbarCreated&&taskbarCreated){tray(NIM_ADD);return 0;}
    switch(m){
    case WM_INPUT:
        if(cfg.enabled){
            POINT p;if(GetCursorPos(&p)){double t=now();mt_move(engine,t,(float)p.x,(float)p.y);
                if(!rendering&&mt_alive(engine,t)){rendering=SetTimer(h,RENDER_TIMER,16,nullptr)!=0;}
            }
        }return DefWindowProcW(h,m,w,l);
    case WM_TIMER:if(w==RENDER_TIMER)render();return 0;
    case TRAY:if(l==WM_RBUTTONUP||l==WM_LBUTTONUP)menu();return 0;
    case WM_DISPLAYCHANGE:mt_clear(engine);stop();releaseBitmap();return 0;
    case WM_DESTROY:stop();tray(NIM_DELETE);PostQuitMessage(0);return 0;
    }return DefWindowProcW(h,m,w,l);
}
int WINAPI wWinMain(HINSTANCE inst,HINSTANCE,LPWSTR,int){
    HANDLE mutex=CreateMutexW(nullptr,FALSE,L"Local\\MauTrail-single-instance");
    if(!mutex)return 1;if(GetLastError()==ERROR_ALREADY_EXISTS){CloseHandle(mutex);return 0;}
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    QueryPerformanceFrequency(&frequency);
    appIcon=LoadIconW(GetModuleHandleW(nullptr),MAKEINTRESOURCEW(1));
    engine=mt_create();load();mt_configure(engine,cfg);
    WNDCLASSW c{};c.hInstance=inst;c.lpfnWndProc=controllerProc;c.lpszClassName=L"MauTrailController";
    WNDCLASSW o{};o.hInstance=inst;o.lpfnWndProc=overlayProc;o.lpszClassName=L"MauTrailOverlay";
    if(!RegisterClassW(&c)||!RegisterClassW(&o)){mt_destroy(engine);CloseHandle(mutex);return 1;}
    controller=CreateWindowExW(WS_EX_TOOLWINDOW,c.lpszClassName,L"MauTrail",WS_POPUP,0,0,1,1,nullptr,nullptr,inst,nullptr);
    overlay=CreateWindowExW(WS_EX_LAYERED|WS_EX_TRANSPARENT|WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW|WS_EX_TOPMOST,
        o.lpszClassName,L"MauTrail overlay",WS_POPUP,0,0,1,1,nullptr,nullptr,inst,nullptr);
    if(!controller||!overlay){mt_destroy(engine);CloseHandle(mutex);return 1;}
    taskbarCreated=RegisterWindowMessageW(L"TaskbarCreated");tray(NIM_ADD);registerInput();
    MSG msg{};while(GetMessageW(&msg,nullptr,0,0)>0){TranslateMessage(&msg);DispatchMessageW(&msg);}
    releaseBitmap();DestroyWindow(overlay);mt_destroy(engine);CloseHandle(mutex);return 0;
}
