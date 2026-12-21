enum { TAB_MAIN=100,TAB_ART,TAB_NET,TAB_DIAG,AUTO_FIND,STARTUP,CLOSE_GAME,RESET_PREFS,
 ANIMATE,MILL_FX,ENERGY_FX,PARTICLES,LIGHTS,FPS,ECO,LIMIT,PARALLEL,RETRIES,CLEAR_TMP,VERIFY,
 DIAG_REFRESH,TEST_NET,REPORT,COPY_LOG,EXPORT_LOG,SAVE_PREF,PHASE,OPT0,OPT1,OPT2,OPT3,OPT4 };
static int section=0;
static int dropdown=0;
static Preferences draft;
static W diagnosticAt;
static bool repairAvailable=false;
static ULONGLONG savedUntil=0;
static bool changedPreferences(){
    auto baseline=prefs;
    baseline.game=g_gameDir;
    return !(draft==baseline);
}
static int optionCount(int id){return id==PHASE?5:id==FPS?3:4;}
static const wchar_t* phaseNames[]={L"Автоматически",L"Утро",L"День",L"Вечер",L"Ночь"};
static W moduleStatus[3],localBuild;
static bool pathHover=false;
static const int values[3][4]={{15,30,60,0},{1,2,4,8},{0,1,3,5}};
static int group(int id){return id==FPS?0:id==PARALLEL?1:2;}
static int& selection(int id){return id==PHASE?draft.phase:id==FPS?draft.fps:id==PARALLEL?draft.threads:draft.retries;}
static int optionIndex(int id){
    if(id==PHASE)return draft.phase;
    for(int i=0;i<4;i++)if(selection(id)==values[group(id)][i])return i;
    return 0;
}
static W feedback,network=L"нет проверки",buildId,componentLine,folderLine;
static std::thread utility;
static std::atomic<bool> doing{false},finishUtility{false};
static std::atomic<int> processed{0};
static W utilityResult;
static int mismatches=0;
static int utilityKind=0;
static const UINT WM_UTILITY=WM_APP+89;
static W numericVersion(W v){
    return !v.empty()&&v.size()<28&&v.find_first_not_of(L"0123456789.")==W::npos?v:L"—";
}
static std::string logPrefix(const W& file){
    FILE* f=nullptr;
    if(_wfopen_s(&f,file.c_str(),L"rb")||!f)return {};
    std::string data(512*1024,0);data.resize(fread(data.data(),1,data.size(),f));fclose(f);return data;
}
static void inspectGame(){
    diagnosticAt=NowStamp(false);
    W game=draft.game.empty()?g_gameDir:draft.game;
    localBuild=numericVersion(LoadState(game).version);
    W steam=ReadAllTextUtf8(JoinPath(ParentDir(ParentDir(game)),L"appmanifest_1623730.acf"));
    auto i=steam.find(L"\"buildid\"");
    buildId=L"—";
    if(i!=W::npos){
        i=steam.find_first_of(L"0123456789",i+9);
        if(i!=W::npos)buildId=numericVersion(steam.substr(i,steam.find_first_not_of(L"0123456789",i)-i));
    }
    W root=JoinPath(game,LR"(Pal\Binaries\Win64\ue4ss)");
    auto log=logPrefix(JoinPath(root,L"UE4SS.log"));
    auto aurora=logPrefix(JoinPath(root,LR"(Mods\PalworldExtended\bridge\palboxui.log)"));
    auto module=[&](W name,bool ran)->W{
        W path=JoinPath(root,name);
        if(!FileExistsL(path)||FileSizeL(path)<=0)return L"Файл не найден";
        return ran?L"Запуск отмечен в журнале":L"Файл есть, запуск не подтверждён";
    };
    moduleStatus[0]=module(L"UE4SS.dll",log.find("UE4SS - v")!=std::string::npos);
    moduleStatus[1]=module(LR"(Mods\PalSchema\dlls\main.dll)",log.find("[PalSchema] Config loaded")!=std::string::npos);
    moduleStatus[2]=module(LR"(Mods\PalboxUI\dlls\main.dll)",aurora.find("netpump: connected")!=std::string::npos);
    componentLine=L"UE4SS: "+moduleStatus[0]+L"\r\nPalSchema: "+moduleStatus[1]+L"\r\nAurora: "+moduleStatus[2]+L"\r\n";
    folderLine=L"";
    for(W name:{L"Pal\\Binaries\\Win64",L"Pal\\Content\\Paks",L"Pal\\Binaries\\Win64\\ue4ss\\Mods",L"Pal\\Binaries\\Win64\\ue4ss\\Mods\\PalworldExtended\\bridge"})
        if(!DirExistsL(JoinPath(game,name)))folderLine+=name.substr(name.rfind(L'\\')+1)+L" ";
    folderLine=folderLine.empty()?L"Папки игры и модов на месте":L"Нет папок: "+folderLine;
}
static W summary(){
    return L"Palworld Reborn\r\nSteam Build ID: "+numericVersion(buildId)+L"\r\nСборка: "+localBuild+
    L"\r\nЛаунчер: "+numericVersion(kAppVersion)+L"\r\n"+componentLine+L"\r\n"+folderLine+L"\r\nGitHub: "+network+L"\r\n";
}
static W journalText(){
    std::lock_guard<std::mutex> lock(g_logMx);
    W out;for(auto& row:g_logLines)out+=row+L"\r\n";return out;
}
static bool copyText(HWND hwnd,const W& text){
    size_t n=(text.size()+1)*sizeof(wchar_t);
    auto mem=GlobalAlloc(GMEM_MOVEABLE,n);if(!mem)return false;
    auto ptr=GlobalLock(mem);if(!ptr){GlobalFree(mem);return false;}
    memcpy(ptr,text.c_str(),n);GlobalUnlock(mem);
    bool ok=false;
    if(OpenClipboard(hwnd)){ok=EmptyClipboard()&&SetClipboardData(CF_UNICODETEXT,mem);CloseClipboard();}
    if(!ok)GlobalFree(mem);return ok;
}
static void exportText(HWND hwnd,bool diag){
    if(dataRoot.empty())return;
    DirCreate(dataRoot);
    W file=JoinPath(dataRoot,(diag?L"diagnostics-":L"journal-")+NowStamp(true)+L".txt");
    if(WriteAllBytes(file,"\xef\xbb\xbf"+WideToUtf8(diag?summary():journalText())))
        ShellExecuteW(hwnd,L"open",L"explorer.exe",(L"/select,\""+file+L"\"").c_str(),nullptr,SW_SHOWNORMAL);
    else MessageBoxW(hwnd,L"Не удалось сохранить файл.",L"Palworld Reborn",MB_ICONWARNING);
}
static W runUtility(int kind,W game){
    if(kind==TEST_NET){
        std::string raw;W err;
        return HttpGetString(L"https://raw.githubusercontent.com/1lyqich/PalworldExtended/main/manifest.txt",raw,err,5000)&&ParseRemoteManifest(raw).valid?L"доступен":L"нет связи";
    }
    mismatches=0;
    auto local=LoadState(game);
    if(!local.valid)return L"Нет локального манифеста установки";
    int skipped=0,bad=0,removed=0;
    for(auto list:{&local.core,&local.paks})for(auto& e:*list){
        if(finishUtility)return L"Прервано";
        auto key=NormKey(e.path);
        if(key.find(L"..")!=W::npos||key.find(L':')!=W::npos||key.rfind(L"pal/",0)!=0){++skipped;continue;}
        W rel=e.path;std::replace(rel.begin(),rel.end(),L'/',L'\\');
        auto full=InstalledPath(game,rel);
        if(kind==CLEAR_TMP){
            bool link=false;
            for(auto d=ParentDir(full);d.size()>game.size();d=ParentDir(d))
                if(GetFileAttributesW(d.c_str())&FILE_ATTRIBUTE_REPARSE_POINT){link=true;break;}
            if(link)continue;
            for(auto ext:{L".pwe_tmp",L".pwe_tmp.zz"}){
                W path=full+ext;
                if(FileExistsL(path)){
                    if(DeleteFileW(LPth(path).c_str()))++removed;else ++bad;
                }
            }
        }else{
            if(IsUserConfigPath(e.path)||e.sha.empty()){++skipped;continue;}
            std::string hash;
            if(!Sha256File(full,hash)||_stricmp(hash.c_str(),e.sha.c_str())!=0)++bad;
        }
        ++processed;
    }
    if(kind==CLEAR_TMP)return L"Удалено: "+std::to_wstring(removed)+L"   Ошибок: "+std::to_wstring(bad);
    mismatches=bad;
    return L"Проверено: "+std::to_wstring(processed.load())+L"   Расхождений: "+std::to_wstring(bad)+L"   Пропусков: "+std::to_wstring(skipped);
}
static void startUtility(HWND hwnd,int kind){
    if(doing.exchange(true))return;
    utilityKind=kind;processed=0;
    utility=std::thread([hwnd,kind,game=draft.game]{
        try{utilityResult=runUtility(kind,game);}catch(...){utilityResult=L"Ошибка проверки";}
        PostMessageW(hwnd,WM_UTILITY,0,0);
    });
}
static float illumination(int id,bool active){
    struct Fade{ULONGLONG last=0;float amount=0;};
    static Fade all[256];
    auto& f=all[id];auto now=GetTickCount64();
    float step=f.last?float(now-f.last)/160:0;f.last=now;
    f.amount=std::clamp(f.amount+(active?step:-step),0.f,1.f);return f.amount;
}
static void persist(HWND hwnd){
    rateLimit=prefs.limit;retryCount=prefs.retries;cadence(hwnd);
    if(!preferenceFile(true))MessageBoxW(hwnd,L"Не удалось сохранить launcher.json",L"Palworld Reborn",MB_ICONWARNING);
}
