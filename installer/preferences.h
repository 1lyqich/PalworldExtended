#include <tuple>
#include <winrt/Windows.Foundation.Collections.h>
#pragma once
#include <winrt/Windows.Data.Json.h>
#pragma comment(lib,"windowsapp.lib")
using W=std::wstring;
using Json=winrt::Windows::Data::Json::JsonObject;
using Value=winrt::Windows::Data::Json::JsonValue;
enum DayPhase { Automatic,Dawn,Day,Dusk,Night };
struct Preferences {
    W game;
    bool startup=true,close=false,animate=true,mill=true,energy=true,sparks=true,lights=true,eco=false;
    int fps=30,limit=0,threads=8,retries=3;
    int phase=Automatic;
    bool operator==(const Preferences& other) const {
        auto fields=[](const Preferences& p){
            return std::tie(p.game,p.startup,p.close,p.animate,p.mill,p.energy,p.sparks,p.lights,
                            p.eco,p.fps,p.limit,p.threads,p.retries,p.phase);
        };
        return fields(*this)==fields(other);
    }
};
static Preferences prefs;
static W storeDir(){
    wchar_t path[MAX_PATH]{};
    if(FAILED(SHGetFolderPathW(nullptr,CSIDL_LOCAL_APPDATA,nullptr,SHGFP_TYPE_CURRENT,path)))return {};
    return JoinPath(path,L"PalworldReborn");
}
static W dataRoot;
static bool preferenceFile(bool save){
    if(dataRoot.empty())return false;
    W file=JoinPath(dataRoot,L"launcher.json");
    try{
        Json obj;
        if(!save){
            if(!FileExistsL(file))return true;
            obj=Json::Parse(ReadAllTextUtf8(file));
        }
        Preferences p=save?prefs:Preferences{};
        auto flag=[&](const wchar_t* key,bool& v){
            if(save)obj.Insert(key,Value::CreateBooleanValue(v));else v=obj.GetNamedBoolean(key,v);
        };
        auto number=[&](const wchar_t* key,int& v,int lo,int hi){
            if(save)obj.Insert(key,Value::CreateNumberValue(v));
            else v=int(std::clamp(obj.GetNamedNumber(key,v),double(lo),double(hi)));
        };
        number(L"dayPhase",p.phase,0,4);
        flag(L"checkOnStartup",p.startup);flag(L"closeOnPlay",p.close);
        flag(L"animations",p.animate);flag(L"windmill",p.mill);flag(L"palbox",p.energy);
        flag(L"particles",p.sparks);flag(L"lighting",p.lights);flag(L"eco",p.eco);
        number(L"fps",p.fps,15,60);number(L"limitMiBs",p.limit,0,100);
        number(L"parallel",p.threads,1,24);number(L"retries",p.retries,0,8);
        if(!save){
            p.game=obj.GetNamedString(L"game",L"").c_str();
            if(p.fps!=15&&p.fps!=60)p.fps=30;
            p.threads=p.threads>=8?8:p.threads>=4?4:p.threads>=2?2:1;
            p.retries=p.retries>=5?5:p.retries>=2?3:p.retries;
            prefs=p;return true;
        }
        obj.Insert(L"game",Value::CreateStringValue(p.game));
        DirCreate(dataRoot);
        W tmp=file+L"."+std::to_wstring(GetCurrentProcessId())+L".tmp";
        if(!WriteAllBytes(tmp,WideToUtf8(obj.Stringify().c_str())))return false;
        return MoveFileExW(tmp.c_str(),file.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)!=0;
    }catch(...){return false;}
}
static bool backupPreferences(const W& game={}){
    if(dataRoot.empty())return false;
    W backup=JoinPath(dataRoot,L"before-update-"+NowStamp(true)+L"-"+
                      std::to_wstring(GetCurrentProcessId())+L"-"+
                      std::to_wstring(GetTickCount64()));
    if(!DirCreate(backup))return false;
    W source=JoinPath(dataRoot,L"launcher.json");
    if(FileExistsL(source)&&!CopyFileW(source.c_str(),JoinPath(backup,L"launcher.json").c_str(),TRUE))return false;
    if(!game.empty()){
        for(auto name:{L"PWE_config.lua",L"PWE_settings.lua"}){
            auto file=JoinPath(JoinPath(game,LR"(Pal\Binaries\Win64\ue4ss\Mods)"),name);
            if(FileExistsL(file)&&!CopyFileW(file.c_str(),JoinPath(backup,name).c_str(),TRUE))return false;
        }
    }
    return true;
}
static bool moving(){return prefs.animate;}
// Only use the waitable clock in the main UI loop. Keep the message timer
// for idle scenes, low-power mode, test windows and older Windows builds.
static HANDLE frameClock=nullptr;
static bool timedFrames=false;
static void stopFrames(HWND hwnd){
    KillTimer(hwnd,7);
    if(timedFrames)CancelWaitableTimer(frameClock);
    timedFrames=false;
}
static void cadence(HWND hwnd){
    stopFrames(hwnd);
    if(IsIconic(hwnd))return;
    const int interval=prefs.eco?67:(999+prefs.fps)/prefs.fps;
    if(frameClock && moving() && !prefs.eco && prefs.fps>=30 &&
       (prefs.mill||prefs.energy||prefs.sparks||prefs.lights)){
        LARGE_INTEGER due{};
        due.QuadPart=-10000LL*interval;
        timedFrames=SetWaitableTimer(frameClock,&due,interval,nullptr,nullptr,FALSE)!=FALSE;
    }
    if(!timedFrames)SetTimer(hwnd,7,interval,nullptr);
}
// Wait for input and frames on the UI thread. A late frame consumes one tick,
// never a queue of missed frames. No changes to system timer resolution.
static bool nextMessage(HWND hwnd,MSG& msg){
    for(;;){
        if(!timedFrames)return GetMessageW(&msg,nullptr,0,0)>0;
        if(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE))return msg.message!=WM_QUIT;
        if(!timedFrames)continue;
        DWORD result=MsgWaitForMultipleObjectsEx(1,&frameClock,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
        if(result==WAIT_OBJECT_0){
            if(!IsIconic(hwnd)){
                InvalidateRect(hwnd,nullptr,FALSE);
                UpdateWindow(hwnd);
            }
        }else if(result==WAIT_FAILED){
            stopFrames(hwnd);
            SetTimer(hwnd,7,(999+prefs.fps)/prefs.fps,nullptr);
        }
    }
}
static std::atomic<long long> transferred{0};
static std::atomic<int> rateLimit{0},retryCount{3};
static std::mutex pacing;
static double deadline=0;
static bool pace(size_t size){
    int cap=rateLimit.load();
    if(!cap)return true;
    double due;
    {
        std::lock_guard<std::mutex> lock(pacing);
        deadline=(std::max)(deadline,double(GetTickCount64()))+size*1000./(cap*1048576.);
        due=deadline;
    }
    while(due>GetTickCount64()){
        if(!WaitWhilePaused())return false;
        Sleep(DWORD(std::clamp(due-GetTickCount64(),1.,25.)));
    }
    return WaitWhilePaused();
}
struct Transfer {
    long long bytes=0,total=0;
    int files=0,count=0;
    W stage;
};
static std::mutex meterLock;
static Transfer transfer;
static void measure(long long got,long long total,int files,int count,const W& stage){
    std::lock_guard<std::mutex> lock(meterLock);
    transfer={total>0?std::clamp(got,0LL,total):got,total,files,count,stage};
}
static ULONGLONG sampleAt=0;
static long long sampleBytes=0;
static double average=0;
static ULONGLONG lastData=0;
static void resetRate(){sampleAt=GetTickCount64();sampleBytes=transferred.load();average=0;}
static double sampleRate(){
    auto now=GetTickCount64(),dt=now-sampleAt;
    if(RunPaused()){resetRate();return 0;}
    if(dt>=450){
        auto n=transferred.load();
        double recent=(n-sampleBytes)*1000./dt;
        average=!average?recent:average*.6+recent*.4;
        if(recent>0)lastData=now;else if(now-lastData>2000)average=0;
        sampleAt=now;sampleBytes=n;
    }
    return average;
}

