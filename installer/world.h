static SceneImage worldArt[14];
static std::unique_ptr<Bitmap> sky, oldSky;
static int shownPhase=Night, oldPhase=Night, attemptedPhase=Automatic;
static int autoPhase=Night;
static ULONGLONG nextClock=0, transitionStart=0, worldNoticeUntil=0;
static bool worldLoadError=false;
static int phaseAtHour(int hour){
    return hour<5||hour>=21?Night:hour<10?Dawn:hour<17?Day:Dusk;
}
static int requestedPhase(){
    auto now=GetTickCount64();
    if(now>=nextClock){
        SYSTEMTIME local{};
        GetLocalTime(&local);
        autoPhase=phaseAtHour(local.wHour);
        nextClock=now+(60-local.wSecond)*1000-local.wMilliseconds;
    }
    return prefs.phase==Automatic?autoPhase:prefs.phase;
}
static std::unique_ptr<Bitmap> decodePhase(int phase){
    SceneImage encoded;
    encoded.load(280+phase-Dawn);
    std::unique_ptr<Bitmap> decoded;
    if(encoded.image && encoded.image->GetWidth()==gridW && encoded.image->GetHeight()==gridH)
        decoded.reset(encoded.image->Clone(0,0,gridW,gridH,PixelFormat32bppPARGB));
    encoded.release();
    if(decoded && decoded->GetLastStatus()!=Ok)decoded.reset();
    return decoded;
}
static void worldSprite(Graphics& g,int id,RectF rect,float alpha=1){
    auto image=worldArt[id].image;
    if(!image)return;
    if(alpha>=1){g.DrawImage(image,rect);return;}
    if(alpha<=0)return;
    ColorMatrix matrix={};
    matrix.m[0][0]=matrix.m[1][1]=matrix.m[2][2]=matrix.m[4][4]=1;
    matrix.m[3][3]=alpha;
    ImageAttributes attr;
    attr.SetColorMatrix(&matrix);
    g.DrawImage(image,rect,0.f,0.f,float(image->GetWidth()),float(image->GetHeight()),UnitPixel,&attr);
}

// Lighting and positions supplied in modes.json.
static constexpr float worldglow[] = {0.12f, 0.05f, 0.19f, 0.25f};
static constexpr float worldrotorBrightness[] = {1.00f, 1.08f, 0.84f, 0.55f};
static constexpr float worldenergy[] = {0.27f, 0.18f, 0.32f, 0.46f};
static const RectF worldGlowRect{639, 305, 394, 394};
static const RectF worldHaloRect{655, 432, 360, 100};
static const RectF worldToastRect{566, 818, 540, 84};
static const PointF fireflies[] = {{116, 721}, {289, 846}, {484, 786}, {533, 523}, {1010, 563}, {1128, 828}, {1492, 755}, {1546, 621}, {648, 660}, {933, 736}};
