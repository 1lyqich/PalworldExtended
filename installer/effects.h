static int pressedAction=-1;
static float hotLevel=0;
static ULONGLONG hotTick=0;
static void updateHeat(bool hot,ULONGLONG now){
    float step=hotTick?float(now-hotTick)/180.f:0;
    hotTick=now;
    hotLevel=std::clamp(hotLevel+(hot?step:-step),0.f,1.f);
}
static void risingLights(Graphics& g,float t){
    for(int i=0;i<24;i++){
        float phase=fmodf(t*(.35f+.04f*(i%6))+i*.618034f,1.f);
        float x=834+85*sinf(i*12.96f)*(1-.4f*phase)+10*sinf(t*2+i);
        float y=512-phase*134;
        float radius=1.6f+.45f*(i%5);
        float fade=sinf(phase*3.14159f);
        SolidBrush halo(Color(int(48*fade),18,255,233)),core(Color(int(252*fade),131,255,250));
        g.FillEllipse(&halo,x-radius*2,y-radius*2,radius*4,radius*4);
        g.FillEllipse(&core,x-radius,y-radius,2*radius,2*radius);
    }
}
static void drawGoldGlow(Graphics& g,RectF r,float heat){
    GraphicsPath p;
    p.AddEllipse(r.X-82,r.Y-61,r.Width+164,r.Height+122);
    PathGradientBrush b(&p);
    Color edge(0,255,166,22);
    int n=1;
    b.SetSurroundColors(&edge,&n);
    b.SetCenterColor(Color(int(155+95*heat),255,199,53));
    g.FillPath(&b,&p);
    for(int i=1;i<=14;i++){
        float pad=i*(1.4f+heat*.8f);
        RectF q=r;q.Inflate(pad,pad);
        SolidBrush glow(Color(int((12+heat*10)*(15-i)/14),255,188,35));
        FillRound(g,q,38+pad,&glow);
    }
}
// Cache only a settled glow, at the exact screen scale and subpixel offset.
static void goldGlow(Graphics& g,RectF r,float heat){
    if(heat!=0 && heat!=1){drawGoldGlow(g,r,heat);return;}
    Matrix transform;
    g.GetTransform(&transform);
    REAL m[6];transform.GetElements(m);
    const float s=m[0];
    int x=int(floorf(m[4]+(r.X-84)*s)),y=int(floorf(m[5]+(r.Y-63)*s));
    int w=int(ceilf((r.Width+168)*s))+2,h=int(ceilf((r.Height+126)*s))+2;
    float tx=m[4]-x,ty=m[5]-y;
    static float lastScale=0,lastX=0,lastY=0,lastHeat=-1;
    if(!glowCache || lastScale!=s || lastX!=tx || lastY!=ty || lastHeat!=heat){
        auto next=std::make_unique<Bitmap>(w,h,PixelFormat32bppPARGB);
        if(next->GetLastStatus()!=Ok){drawGoldGlow(g,r,heat);return;}
        {
            Graphics layer(next.get());
            layer.Clear(Color(0,0,0,0));
            layer.SetSmoothingMode(g.GetSmoothingMode());
            layer.SetPixelOffsetMode(g.GetPixelOffsetMode());
            layer.TranslateTransform(tx,ty);
            layer.ScaleTransform(s,s);
            drawGoldGlow(layer,r,heat);
        }
        glowCache=std::move(next);
        lastScale=s;lastX=tx;lastY=ty;lastHeat=heat;
    }
    auto state=g.Save();
    g.ResetTransform();
    g.SetInterpolationMode(InterpolationModeNearestNeighbor);
    g.DrawImage(glowCache.get(),x,y,w,h);
    g.Restore(state);
}
static void mainLabel(Graphics& g,RectF r,bool down){
    if(down)r.Y+=3;
    SolidBrush ink(Color(60,34,9));
    PointF triangle[]={{742,r.Y+34},{742,r.Y+66},{769,r.Y+50}};
    g.FillPolygon(&ink,triangle,3);
    Font font(L"Arial",35,FontStyleBold,UnitPixel);
    DrawTextLeft(g,L"ИГРАТЬ",font,ink,781,r.Y,160,r.Height,StringAlignmentNear);
}
