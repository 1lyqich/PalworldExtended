static std::vector<int> settingsIds(){
    if(doing)return {};
    if(dropdown){std::vector<int> options;for(int i=0;i<optionCount(dropdown);++i)options.push_back(OPT0+i);return options;}
    std::vector<int> ids={TAB_MAIN,TAB_ART,TAB_NET,TAB_DIAG};
    static const std::vector<int> content[]={
        {BTN_BROWSE,AUTO_FIND,STARTUP,CLOSE_GAME,RESET_PREFS},
        {ANIMATE,MILL_FX,ENERGY_FX,PARTICLES,LIGHTS,FPS,ECO,PHASE},
        {LIMIT,PARALLEL,RETRIES,CLEAR_TMP,VERIFY},
        {TEST_NET,D_LOG,REPORT}};
    for(int id:content[section])if(draft.animate||id<MILL_FX||id>LIGHTS)ids.push_back(id);
    ids.push_back(D_BACK);if(changedPreferences())ids.push_back(SAVE_PREF);return ids;
}
static void slideValue(int,float x){draft.limit=int(round(100*std::clamp((x-935)/256.f,0.f,1.f)));}
static int paintSettings(Graphics* g,float x,float y,int hit){
    const Color white(241,249,253),gold(255,214,125),mint(113,233,218),muted(166,193,209);
    auto text=[&](float px,float py,float w,float h,W value,float size=24,bool bold=false,Color ink=Color(241,249,253),StringAlignment align=StringAlignmentNear){
        if(!g)return;
        Font font(L"Segoe UI",size,bold?FontStyleBold:FontStyleRegular,UnitPixel);
        SolidBrush b(ink);DrawTextLeft(*g,value,font,b,px,py,w,h,align);
    };
    auto zone=[&](RectF r,int id){
        if((id==SAVE_PREF&&!changedPreferences())||doing||(dropdown&&id<OPT0))return 0.f;
        if(r.Contains(x,y))hit=id;
        bool hot=g_hover==id||route.focus==id;
        return g?illumination(id,hot):0.f;
    };
    auto outline=[&](RectF r,float v,bool cut=false){
        if(!g||v<=0)return;
        Pen p(Color(int(245*v),222,255,251),2.4f);
        if(cut){
            float a=r.X,b=r.Y,w=r.Width,h=r.Height,d=w*.056f;
            PointF pts[]={{a+d,b+1},{a+w-d,b+1},{a+w-1,b+h/2},{a+w-d,b+h-1},{a+d,b+h-1},{a+1,b+h/2}};
            g->DrawPolygon(&p,pts,6);
        }else{GraphicsPath path;RoundRectPath(path,r,9);g->DrawPath(&p,&path);}
    };
    auto btn=[&](int id,float px,float py,W label,bool footer=false){
        bool save=id==SAVE_PREF;
        RectF r(px,py,footer?280.f:222.f,footer?66.f:54.f);
        float v=zone(r,id);
        if(g)sprite(*g,save?CENTER_GOLD:CENTER_NORMAL,r,(doing||(save&&!changedPreferences()))?.45f:1.f,pressedAction==id?.8f:1+.35f*v);
        outline(r,v,true);
        text(px,py+(pressedAction==id),r.Width,r.Height,label,footer?25:22,true,save?Color(57,33,9):white,StringAlignmentCenter);
    };
    auto line=[&](float py){if(g){Pen pen(Color(58,118,155,173));g->DrawLine(&pen,636.f,py,1402.f,py);}};
    const float rowHeight=section==1?55.f:63.f;
    float menuAnchor=0,menuWidth=196;
    auto toggle=[&](int id,int row,W label,bool value){
        float py=256.f+rowHeight*row;
        bool enabled=draft.animate||id<MILL_FX||id>LIGHTS;
        text(636,py,680,rowHeight,label,24,false,enabled?white:muted);
        RectF r(1324,py+(rowHeight-40)/2,78,40);
        float v=enabled?zone(r,id):0;
        if(g)sprite(*g,!enabled?CENTER_LOCKED:value?CENTER_ON:CENTER_OFF,r,1,1+.18f*v);
        RectF border=r;border.Inflate(2,2);outline(border,v);line(py+rowHeight);
    };
    auto list=[&](int id,int row,W label){
        float py=256.f+rowHeight*row;
        const float width=id==PHASE?256.f:196.f;
        RectF r(1402-width,py+int((rowHeight-48)/2),width,48);
        if(dropdown==id){menuAnchor=r.Y;menuWidth=width;}
        float v=zone(r,id);
        text(636,py,540,rowHeight,label);
        if(g)sprite(*g,dropdown==id?CENTER_OPEN:CENTER_CLOSED,r);
        if(g&&id==PHASE)worldSprite(*g,6+draft.phase,{r.X+11,r.Y+12,24,24});
        text(id==PHASE?r.X+41:1222,r.Y,id==PHASE?170:160,r.Height,id==PHASE?phaseNames[draft.phase]:std::to_wstring(selection(id)),id==PHASE?18:24,true);
        outline(r,v);if(id!=PHASE)line(py+rowHeight);
    };
    if(g)sprite(*g,CENTER_FRAME,{216,110,1240,720});
    text(270,144,277,66,L"Настройки",42,true);
    text(550,161,530,45,L"P A L W O R L D       /       R E B O R N",17,true,mint);
    const wchar_t* tabs[]={L"Основные",L"Оформление",L"Загрузки",L"Диагностика"};
    for(int i=0;i<4;i++){
        RectF r(258,267.f+90*i,312,77);float v=zone(r,TAB_MAIN+i);
        if(g){
            if(section==i||v>0)sprite(*g,CENTER_TAB,r,section==i?1:v*.5f);
            sprite(*g,Art(CENTER_ICON0+i),{278,r.Y+18,40,40});
        }
        outline(r,v);text(336,r.Y,230,77,tabs[i],24,true);
    }
    text(270,628,300,38,L"◆     КУЗНИЦА",18,true,muted);
    text(270,664,310,34,L"Настройки лаунчера",19,false,muted);
    if(section==0){
        text(636,254,716,38,L"П А П К А   И Г Р Ы",17,true,mint);
        RectF path(636,293,766,61);
        if(!g)pathHover=path.Contains(x,y);
        if(g){
            Font f(L"Segoe UI",23,FontStyleRegular,UnitPixel);
            SolidBrush b(white);
            DrawTextLeft(*g,draft.game,f,b,636,293,766,61,StringAlignmentNear,StringTrimmingEllipsisPath);
        }
        btn(BTN_BROWSE,636,362,L"Изменить путь");btn(AUTO_FIND,1180,362,L"Найти игру");
        text(636,421,675,63,L"Проверять обновления при запуске");
        text(636,484,675,63,L"Закрывать лаунчер после запуска игры");
        for(int i=0;i<2;i++){
            RectF r(1324,432.f+i*63,78,40);float v=zone(r,i?CLOSE_GAME:STARTUP);
            if(g)sprite(*g,(i?draft.close:draft.startup)?CENTER_ON:CENTER_OFF,r);
            outline(r,v);line(r.Y+52);
        }
        text(636,561,764,50,L"Сброс затрагивает только параметры лаунчера.",22,false,muted);
        btn(RESET_PREFS,636,620,L"Сбросить");
        if(g&&pathHover&&draft.game.size()>48){
            SolidBrush bg(Color(255,6,24,39)),fg(white);
            Font f(L"Segoe UI",21,FontStyleRegular,UnitPixel);
            RectF r(621,354,793,302);RectF box;
            g->MeasureString(draft.game.c_str(),-1,&f,r,&box);
            r.Height=box.Height+30;FillRound(*g,r,10,&bg);r.Inflate(-10,-8);
            g->DrawString(draft.game.c_str(),-1,&f,r,nullptr,&fg);
        }
    }else if(section==1){
        toggle(ANIMATE,0,L"Анимации базы",draft.animate);
        toggle(MILL_FX,1,L"Вращение мельницы",draft.mill);
        toggle(ENERGY_FX,2,L"Свечение Палбокса",draft.energy);
        toggle(PARTICLES,3,L"Частицы и искры",draft.sparks);
        toggle(LIGHTS,4,L"Мерцание огней",draft.lights);
        list(FPS,5,L"Частота кадров, FPS");
        toggle(ECO,6,L"Энергосбережение",draft.eco);
        list(PHASE,7,L"Время суток");
    }else if(section==2){
        text(636,256,292,63,L"Лимит скорости");
        float v=zone({935,265,256,44},LIMIT);
        float width=draft.limit*2.56f;
        if(g){
            sprite(*g,CENTER_TRACK,{935,282,256,10});
            if(width>0)sprite(*g,CENTER_FILL,{935,282,width,10});
            sprite(*g,CENTER_THUMB,{921+width,273,28,28});
        }
        outline({919+width,271,32,32},v);
        text(1197,256,205,63,draft.limit?std::to_wstring(draft.limit)+L" МБ/с":L"Без лимита",23,false,gold,StringAlignmentFar);line(319);
        list(PARALLEL,1,L"Одновременные загрузки");list(RETRIES,2,L"Повторные попытки");
        text(636,445,532,63,L"Временные файлы лаунчера");btn(CLEAR_TMP,1180,449,L"Очистить кеш");line(508);
        text(636,508,532,63,L"Целостность сборки");btn(VERIFY,1180,512,repairAvailable?L"Восстановить":L"Проверить");line(571);
        text(636,598,766,74,L"Сдвиньте ползунок влево до нуля, чтобы снять ограничение.",21,false,muted);
    }else{
        text(636,254,740,38,L"С О С Т О Я Н И Е   С Б О Р К И",17,true,mint);
        text(1040,254,362,38,diagnosticAt,18,false,muted,StringAlignmentFar);
        text(636,296,768,51,L"Steam Build ID "+buildId+L"   /   Сборка "+localBuild+L"   /   Лаунчер "+kAppVersion,21,false,muted);
        const wchar_t* labels[]={L"UE4SS",L"PalSchema",L"Aurora",L"Папки сборки",L"GitHub"};
        for(int i=0;i<5;i++){
            float py=358.f+51*i;text(636,py,225,51,labels[i]);
            W status=i<3?moduleStatus[i]:i==3?folderLine:network;
            text(860,py,542,51,status,22,false,(status==L"доступен"||status==L"Запуск отмечен в журнале"||status==L"Папки игры и модов на месте")?mint:(status==L"нет связи"||status==L"Файл не найден"||status.rfind(L"Нет папок:",0)==0)?Color(255,142,135):gold,StringAlignmentFar);line(py+51);
        }
        btn(TEST_NET,636,645,L"Проверить");btn(D_LOG,908,645,L"Журнал");btn(REPORT,1180,645,L"Создать отчёт");
    }
    W note=doing?(utilityKind==TEST_NET?W(L"Проверяем GitHub…"):L"Обработка файлов: "+std::to_wstring(processed.load())):feedback;
    if(note.empty()&&draft.eco)note=L"Энергосбережение • до 15 FPS";
    if(!doing && note==L"Есть несохранённые изменения" && !changedPreferences())note.clear();
    text(270,736,545,66,note,19,false,gold);
    btn(D_BACK,824,736,L"Отменить",true);btn(SAVE_PREF,1126,736,L"Сохранить",true);
    if(dropdown){
        int n=optionCount(dropdown);
        float top=(dropdown==PHASE||dropdown==FPS)?menuAnchor-48.f*n-4:dropdown==PARALLEL?375:438;
        if(g)for(int spread=10;spread>=2;spread-=2){
            SolidBrush shadow(Color(22,0,0,0));
            FillRound(*g,{1405.f-menuWidth-spread,top+6-spread,menuWidth+2*spread,48.f*n+2*spread},10,&shadow);
        }
        for(int i=0;i<n;i++){
            RectF r(1402-menuWidth,top+48*i,menuWidth,48);
            float v=zone(r,OPT0+i);
            if(g)sprite(*g,i==optionIndex(dropdown)?CENTER_SELECTED:CENTER_OPTION,r);
            if(g&&dropdown==PHASE)worldSprite(*g,6+i,{r.X+11,r.Y+11,26,26});
            text(dropdown==PHASE?r.X+44:1222,r.Y,dropdown==PHASE?205:154,48,dropdown==PHASE?phaseNames[i]:std::to_wstring(values[group(dropdown)][i]),dropdown==PHASE?18:24,true);
            outline(r,v);
        }
    }
    if(g&&!dropdown&&!doing){
        const wchar_t* tip=nullptr;
        switch(g_hover){
        case STARTUP:tip=L"Проверяет версии сборки и лаунчера при открытии.";break;
        case CLOSE_GAME:tip=L"Закрывает окно после успешной команды запуска.";break;
        case ANIMATE:tip=L"Останавливает декоративные эффекты базы.";break;
        case MILL_FX:tip=L"Управляет вращением лопастей и тенью.";break;
        case ENERGY_FX:tip=L"Управляет пульсацией Палбокса.";break;
        case PARTICLES:tip=L"Управляет частицами между Палбоксом и кнопкой.";break;
        case LIGHTS:tip=L"Управляет мерцанием огня и гирлянд.";break;
        case FPS:tip=L"Ограничивает частоту фоновой перерисовки.";break;
        case ECO:tip=L"Ограничивает частоту до 15 кадров в секунду.";break;
        case PHASE:tip=L"Автоматический режим использует местное время компьютера.";break;
        case LIMIT:tip=L"Общий лимит скорости для всех потоков.";break;
        case PARALLEL:tip=L"Максимальное число одновременных загрузок.";break;
        case RETRIES:tip=L"Повторы при временных сетевых сбоях.";break;
        case VERIFY:tip=L"Сверяет SHA-256 файлов сборки.";break;
        }
        if(tip){
            SolidBrush bg(Color(250,8,32,48));
            FillRound(*g,{636,210,766,43},8,&bg);
            text(650,210,738,43,tip,19,false,mint);
        }
    }
    return hit;
}
