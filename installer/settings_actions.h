static float logicalX(RECT r,int x){
    float s=(std::min)(r.right/float(gridW),r.bottom/float(gridH));
    return s>0?(x-(r.right-gridW*s)/2)/s:0;
}
static bool preferenceAction(HWND hwnd,int id){
    if(id==COPY_LOG){
        if(!copyText(hwnd,journalText()))MessageBoxW(hwnd,L"Буфер обмена недоступен.",L"Reborn",MB_ICONWARNING);
        return true;
    }
    if(id==EXPORT_LOG){exportText(hwnd,false);return true;}
    if(dialogPage()!=2)return false;
    if(doing)return true;

    if(id>=OPT0&&id<=OPT4){
        if(dropdown && id-OPT0<optionCount(dropdown)){
            selection(dropdown)=dropdown==PHASE?id-OPT0:values[group(dropdown)][id-OPT0];
            route.focus=dropdown;
        }
        dropdown=0;return true;
    }
    if(id==D_BACK){draft=prefs;return false;}
    if(id>=TAB_MAIN&&id<=TAB_DIAG){
        section=id-TAB_MAIN;route.focus=id;
        if(section==3)inspectGame();
        return true;
    }
    if(id>=MILL_FX&&id<=LIGHTS&&!draft.animate)return true;
    switch(id){
    case RESET_PREFS:{
        if(MessageBoxW(hwnd,L"Вернуть стандартные параметры? Папка игры сохранится. Изменения вступят в силу после сохранения.",L"Palworld Reborn",MB_YESNO|MB_DEFBUTTON2)!=IDYES)return true;
        W path=draft.game;draft=Preferences{};draft.game=path;break;
    }
    case SAVE_PREF:{
        if(!changedPreferences())return true;
        if(!LooksLikeGameDir(draft.game)){feedback=L"Выберите корневую папку Palworld";return true;}
        auto previous=prefs;
        prefs=draft;
        if(!preferenceFile(true)){prefs=previous;feedback=L"Не удалось записать launcher.json";return true;}
        savedUntil=GetTickCount64()+3000;
        rateLimit=prefs.limit;retryCount=prefs.retries;cadence(hwnd);
        if(g_gameDir!=prefs.game){
            home();g_gameDir=prefs.game;g_state=0;StartCheck();
        }else goBack();
        return true;
    }
    case BTN_BROWSE:case AUTO_FIND:{
        W path=id==AUTO_FIND?FindPalworld(L""):BrowseFolder(hwnd,draft.game);
        if(path.empty()&&id==BTN_BROWSE)return true;
        if(!LooksLikeGameDir(path)){feedback=L"Папка Palworld не найдена";return true;}
        draft.game=path;repairAvailable=false;inspectGame();break;
    }
    case STARTUP:draft.startup=!draft.startup;break;
    case CLOSE_GAME:draft.close=!draft.close;break;
    case ANIMATE:draft.animate=!draft.animate;break;
    case MILL_FX:draft.mill=!draft.mill;break;
    case ENERGY_FX:draft.energy=!draft.energy;break;
    case PARTICLES:draft.sparks=!draft.sparks;break;
    case LIGHTS:draft.lights=!draft.lights;break;
    case ECO:draft.eco=!draft.eco;break;
    case PHASE:case FPS:case PARALLEL:case RETRIES:dropdown=id;route.focus=OPT0+optionIndex(id);return true;
    case REPORT:inspectGame();exportText(hwnd,true);return true;
    case CLEAR_TMP:
        if(g_state==1||g_checking.load()||draft.game!=g_gameDir){
            feedback=L"Сначала сохраните папку игры";return true;
        }
        if(MessageBoxW(hwnd,L"Удалить только временные файлы загрузки из манифеста этой сборки?",L"Очистка кеша",MB_YESNO|MB_DEFBUTTON2)!=IDYES)return true;
        [[fallthrough]];
    case VERIFY:
        if(repairAvailable && draft.game==g_gameDir && g_state!=1 && !g_checking &&
           MessageBoxW(hwnd,L"Проверить файлы по актуальному манифесту и восстановить повреждённые файлы сборки?",
                       L"Palworld Reborn",MB_YESNO|MB_DEFBUTTON2)==IDYES){
            repairAvailable=false;
            home();StartWorker(OP_UPDATE,false);return true;
        }
        repairAvailable=false;
        [[fallthrough]];
    case TEST_NET:inspectGame();startUtility(hwnd,id);return true;
    default:return false;
    }
    feedback=L"Есть несохранённые изменения";
    return true;
}
