enum { D_BACK=60,D_LOG,D_SETTINGS,D_REMOVE,D_CLEAN,D_ACCEPT,D_CHECK,D_STOP,D_ABORT,D_HOME,D_APPLY,D_RETRY,D_PATH };
#include "controls.h"
struct DialogRoute { int page,focus; };
static DialogRoute route{-1,-1};
#include "settings_view.h"
static std::vector<DialogRoute> history;
static int scrollLine=0,scrollMax=0,pressedPage=-1;
static bool showResult=false,stopClose=false;
static void navigate(int page,int focus=-1){
    dropdown=false;feedback.clear();if(page==2){section=0;}
    route={page,focus};scrollLine=scrollMax=0;g_hover=pressedAction=-1;
}
static void home(){history.clear();navigate(-1);}
static void pushPage(int page,int focus=-1){
    if(page==2){repairAvailable=false;draft=prefs;draft.game=g_gameDir;inspectGame();}
    history.push_back(route);navigate(page,focus);
}
static void goBack(){
    if(history.empty()){home();return;}
    auto r=history.back();history.pop_back();int savedTab=section;navigate(r.page,r.focus);if(r.page==2)section=savedTab;
}
static int dialogPage(){
    if(route.page==13)return 13;
    if(g_state==1)return RunPaused()?7:6;
    if(route.page>=0)return route.page;
    if(g_gameDir.empty())return 11;
    if(g_checking.load()||!g_upd.done)return 8;
    if((g_upd.error&&!g_upd.installed)||g_state==3)return 9;
    return -1;
}
struct Choice{int id;const wchar_t* label;int col,row;Art style;int icon=-1;};
static std::vector<Choice> choices(int p){
    using V=std::vector<Choice>;
    Choice back{D_BACK,L"Назад",2,636,D_GOLD};
    switch(p){
    case 0:return {{D_LOG,L"Журнал",0,482,D_NORMAL,0},{D_SETTINGS,L"Настройки",1,482,D_NORMAL,1},
        {BTN_OPEN,L"Папка игры",2,482,D_NORMAL,2},{D_REMOVE,L"Удалить сборку",0,636,D_DANGER,3},
        {D_CLEAN,L"Очистить игру",1,636,D_DANGER,4},{D_HOME,L"На базу",2,636,D_GOLD}};
    case 1:return {{BTN_OPENLOG,L"Открыть файл",0,636,D_NORMAL},{COPY_LOG,L"Копировать",1,636,D_NORMAL},{EXPORT_LOG,L"Экспорт",2,636,D_NORMAL},{D_BACK,L"Назад",2,503,D_GOLD}};
    case 2:{V v;for(int id:settingsIds())v.push_back({id,L"",0,0,D_NORMAL});return v;}
    case 3:case 4:return {{D_ACCEPT,p==3?L"Удалить сборку":L"Удалить все моды",0,636,D_DANGER},{D_BACK,L"Отмена",2,636,D_GOLD}};
    case 5:return {{D_CHECK,L"Проверить файлы",0,636,D_NORMAL},{D_APPLY,PrimaryBtnId()==BTN_INSTALL?L"Установить":L"Обновить",2,636,D_GOLD}};
    case 6:case 7:
        if(!CanControlRun()||g_runMode.load()==2)return {};
        return {{D_STOP,L"Остановить",0,636,D_NORMAL},{BTN_PAUSE,p==7?L"Продолжить":L"Пауза",2,636,D_GOLD}};
    case 8:if(checkStop.load())return {};return {{D_STOP,L"Остановить",2,636,D_NORMAL}};
    case 9:if(g_upd.installed && g_state!=3)return {{D_LOG,L"Журнал",0,636,D_NORMAL},{D_HOME,L"На базу",1,636,D_NORMAL},{D_RETRY,L"Повторить",2,636,D_GOLD}};
    return {{D_LOG,L"Журнал",0,636,D_NORMAL},{D_RETRY,L"Повторить",2,636,D_GOLD}};
    case 10:return {{D_HOME,L"На базу",0,636,D_NORMAL},{BTN_PLAY,L"Играть",2,636,D_GOLD}};
    case 11:if(g_checking.load())return {};return {{BTN_BROWSE,L"Выбрать папку",2,636,D_GOLD}};
    case 13:return {{D_ABORT,L"Остановить",0,636,D_DANGER},{D_BACK,L"Вернуться",2,636,D_GOLD}};
    }
    return {};
}
static int paintDialog(Graphics* g,int p,float x,float y,int hit){
    if(p==2)return paintSettings(g,x,y,hit);
    float shiftY=p==1||p==6||p==7?-68.f:p==13?78.f:p==10||p==11?47.f:p==9||p==8?32.f:0.f;
    y-=shiftY;
    auto rowY=[&](int row){return float(row)-(row>=503?2*shiftY:0);};
    using S=std::wstring;
    const Color white(244,249,253),gold(255,215,133),mint(124,231,216),red(255,167,161);
    bool path=(p==0||p==2||p==3||p==4);
    if(path&&RectF(392,354,888,105).Contains(x,y))hit=D_PATH;
    auto options=choices(p);
    for(auto c:options)if(RectF(float(392+304*c.col),rowY(c.row),280,72).Contains(x,y))hit=c.id;
    if(!g)return hit;
    auto label=[&](S str,float px,float py,float w,float h,float size,Color color,bool bold=false,bool center=false){
        Font f(L"Segoe UI",size,bold?FontStyleBold:FontStyleRegular,UnitPixel);
        SolidBrush b(color);
        DrawTextLeft(*g,str,f,b,px,py,w,h,center?StringAlignmentCenter:StringAlignmentNear);
    };
    g->TranslateTransform(0,shiftY);
    // Preserve the frame corners and header. Stretch only the empty body.
    auto strip=[&](float src,float h,float dst,float height){
        g->DrawImage(art[D_FRAME].image,RectF(336,dst,1000,height),0.f,src,1000.f,h,UnitPixel);
    };
    strip(0,170,170,170);
    strip(170,245,339,247-2*shiftY);
    strip(415,185,585-2*shiftY,185);
    const wchar_t* titles[]={L"Управление сборкой",L"Журнал операций",L"Настройки",L"Удалить сборку?",L"Удалить все моды?",L"Доступно обновление",L"Загрузка обновления",L"Загрузка на паузе",L"Проверка файлов",L"Ошибка операции",L"Сборка готова",L"Первый запуск",L"",L"Остановить операцию?"};
    const wchar_t* sections[]={L"БАЗА",L"ДИАГНОСТИКА",L"КУЗНИЦА",L"УДАЛЕНИЕ",L"ПОЛНАЯ ОЧИСТКА",L"МЕЛЬНИЦА",L"МЕЛЬНИЦА",L"МЕЛЬНИЦА",L"ПАЛБОКС",L"ДИАГНОСТИКА",L"ПАЛБОКС",L"ПАЛБОКС",L"",L"ПАЛБОКС"};
    const wchar_t* symbols[]={L"◆",L"≡",L"⚒",L"!",L"!",L"↓",L"↓",L"Ⅱ",L"◇",L"!",L"✓",L"+",L"",L"!"};
    S title=titles[p];
    if(p==5&&PrimaryBtnId()==BTN_INSTALL)title=L"Установка сборки";
    if(p==5&&g_upd.installed&&!g_upd.launcherAvailable&&g_upd.localVersion==g_upd.version)title=L"Обновление файлов";
    if(p==6)title=g_lastOp==OP_CLEAN?L"Очистка игры":g_lastOp==OP_UNINSTALL?L"Удаление сборки":g_lastOp==OP_INSTALL||g_lastOp==OP_ONLINE?L"Установка сборки":title;
    if(p==9&&g_upd.error)title=L"Проверка не завершена";
    SolidBrush dark(Color(8,26,42)); Pen rim(gold,1.5f);
    FillRound(*g,{394,221,72,72},16,&dark,&rim);
    Font symbol(L"Segoe UI Symbol",36,FontStyleRegular,UnitPixel);SolidBrush glyph(gold);
    DrawTextLeft(*g,symbols[p],symbol,glyph,394,221,72,72,StringAlignmentCenter);
    label(title,488,211,800,64,43,white,true);
    label(S(L"REBORN     /     ")+sections[p],491,272,780,31,17,mint,true);
    float top=355,bottom=p==0?472:p==1?626:590-2*shiftY;
    std::vector<std::pair<S,Color>> lines;
    auto add=[&](S str,Color c){
        Font f(L"Segoe UI",25,FontStyleRegular,UnitPixel);
        for(size_t i=0;i<str.size();){
            size_t end=str.find(L'\n',i); if(end==S::npos)end=str.size();
            size_t n=(std::min)(end-i,size_t(100));
            RectF box;
            while(n>1){g->MeasureString(str.c_str()+i,int(n),&f,PointF(),&box);if(box.Width<855)break;--n;}
            if(i+n<end){auto sp=str.rfind(L' ',i+n);if(sp!=S::npos&&sp>i+n/2)n=sp-i+1;}
            lines.push_back({str.substr(i,n),c});i+=n;if(i==end)i++;
        }
    };
    if(path){
        label(L"ПАПКА ИГРЫ",392,350,860,30,17,mint,true);top=384;
        S dir=g_gameDir;
        if(p<3&&g_hover!=D_PATH&&dir.size()>54)dir=dir.substr(0,24)+L"…"+dir.substr(dir.size()-27);
        add(dir,white);
        if(p==2)add(g_upd.installed?L"Установленная сборка  "+g_upd.localVersion:L"Сборка не обнаружена",mint);
        if(p==3)add(L"Файлы сборки будут удалены. Настройки игрока сохранятся.\nПроверьте путь перед подтверждением.",white);
        if(p==4){add(L"Будут удалены и сторонние моды.",red);add(L"Сначала сохраните копии нужных файлов.",white);}
    }else if(p==1){
        std::lock_guard<std::mutex> lock(g_logMx);
        for(auto it=g_logLines.rbegin();it!=g_logLines.rend()&&int(lines.size())<scrollLine+12;++it){
            auto lower=*it;CharLowerBuffW(lower.data(),DWORD(lower.size()));
            bool err=lower.find(L"ошиб")!=S::npos||lower.find(L"error")!=S::npos||lower.find(L"не удалось")!=S::npos;
            bool warn=lower.find(L"предуп")!=S::npos||lower.find(L"warn")!=S::npos||lower.find(L"повтор")!=S::npos;
            add(*it,err?red:warn?gold:white);
        }
        if(lines.empty())add(L"В журнале пока нет записей.",white);
    }else if(p==5){
        bool launcher=PrimaryBtnId()==BTN_UPDATE_LAUNCHER;
        if(!launcher && g_upd.installed && g_upd.localVersion==g_upd.version){

            add(L"Версия "+g_upd.version+L"    •    К загрузке файлов: "+std::to_wstring(g_upd.modFiles),white);
        }else add((launcher?S(L"Лаунчер  ")+kAppVersion:L"Сборка  "+g_upd.localVersion)+L"  →  "+(launcher?g_upd.launcherVersion:g_upd.version),white);
        add(L"Размер загрузки   "+FmtSize(launcher?g_upd.launcherSize:g_upd.modBytes),gold);
        if(launcher)add(g_upd.modAvailable?L"После перезапуска лаунчер продолжит обновление сборки.":L"Лаунчер будет перезапущен.",white);
        if(g_upd.localVersion!=g_upd.version&&!g_upd.notes.empty())add(g_upd.notes,white);
    }else if(p==6||p==7||p==8){
        Transfer tr;
        {std::lock_guard<std::mutex> guard(meterLock);tr=transfer;}
        bool measured=p!=8&&tr.total>0;
        bool known=p!=8&&(g_total>0||measured);
        float t=measured?std::clamp(float(tr.bytes)/tr.total,0.f,1.f):known?std::clamp(float(g_done)/g_total,0.f,1.f):0;
        label(p==8?L"Проверяем версию и файлы сборки":g_status,392,356,755,45,25,white);
        if(known)label(std::to_wstring(int(t*100))+L" %",1150,356,130,45,25,gold,true,true);
        SolidBrush track(Color(48,73,91)),fill(p==7?gold:mint);
        g->FillRectangle(&track,392,426,888,13);
        float offset=known?0:354*(1+sinf(float(GetTickCount64()%60000)*.003f));
        g->FillRectangle(&fill,392.f+offset,426.f,known?888*t:180.f,13.f);
        top=456;
        if(measured){
            double speed=sampleRate();
            auto eta=speed>0&&tr.total>tr.bytes?std::to_wstring((long long)ceil((tr.total-tr.bytes)/speed))+L" с":L"—";
            add(L"Загружено     "+FmtSize(tr.bytes)+L" / "+FmtSize(tr.total),white);
            add(L"Скорость       "+(speed>0?FmtSize((long long)speed)+L"/с":S(L"—"))+L"          Осталось    "+eta,white);
            add(L"Файлы            "+std::to_wstring(tr.files)+L" / "+std::to_wstring(tr.count),white);
            add(RunPaused()?L"Загрузка приостановлена":tr.stage,mint);
        }else add(p==8?(checkStop.load()?L"Останавливаем проверку…":L"Получаем манифест и сверяем установку."):p==7?L"Загрузка приостановлена.":g_progInfo,white);
    }else if(p==9){add(g_state==3?g_lastMsg:g_upd.err,white);add(L"Подробности в install_log.txt",gold);}
    else if(p==10)add(L"Установлена версия "+g_upd.localVersion+L".\nПроверка завершена. Можно запускать игру.",white);
    else if(p==11)add(L"Выберите папку Palworld. Проверим, установлена ли сборка Extended.",white);
    else if(p==13)add(stopClose?L"Остановить операцию и закрыть лаунчер?":L"После остановки потребуется повторная проверка файлов.",white);
    int count=int((bottom-top)/37);
    scrollMax=(std::max)(0,int(lines.size())-count);
    scrollLine=std::clamp(scrollLine,0,scrollMax);
    for(int i=0;i<count&&i+scrollLine<int(lines.size());i++){
        auto& row=lines[i+scrollLine];label(row.first,392,top+i*37,868,37,25,row.second);
    }
    if(scrollMax)label(scrollLine==0?L"↓":scrollLine==scrollMax?L"↑":L"↕",1254,top,32,40,23,mint);
    for(auto c:options){
        RectF r(float(392+304*c.col),rowY(c.row),280,72);
        bool hot=g_hover==c.id||route.focus==c.id,down=pressedAction==c.id&&g_hover==c.id;
        float heat=illumination(c.id,hot);sprite(*g,c.style,r,1,down?.8f:1.f+.28f*heat);
        if(heat>0){
            Pen edge(Color(int(255*heat),255,255,255),2);
            PointF pts[]={{r.X+16,r.Y+3},{r.X+264,r.Y+3},{r.X+277,r.Y+36},{r.X+264,r.Y+69},{r.X+16,r.Y+69},{r.X+3,r.Y+36}};
            g->DrawPolygon(&edge,pts,6);
        }
        float shift=c.icon>=0?44.f:0;
        if(shift)sprite(*g,Art(D_ICON0+c.icon),{r.X+18,r.Y+20,32,32});
        label(c.label,r.X+shift,r.Y+(down?1:0),280-shift,72,24,c.style==D_GOLD?Color(54,33,11):c.style==D_DANGER?Color(255,210,201):white,true,true);
    }
    return hit;
}
