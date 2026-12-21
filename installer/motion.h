#include "layers.h"
static SceneImage art[ART_COUNT];
static Bitmap *scenery=nullptr,*bladeShade=nullptr;
static ULONGLONG motionStart;
static std::unique_ptr<Bitmap> glowCache;
// The supplied frame includes sample controls. Reconstruct only the occupied
// bands from the untouched gradient above and below, preserving both rules.
static bool prepareDialogFrame(){
    auto bmp=art[D_FRAME].image;
    if(bmp->GetWidth()!=1000||bmp->GetHeight()!=600)return false;
    Rect rect(0,0,1000,600);BitmapData pixels{};
    if(bmp->LockBits(&rect,ImageLockModeRead|ImageLockModeWrite,PixelFormat32bppARGB,&pixels)!=Ok)return false;
    auto band=[&](int top,int bottom){
        auto row=[&](int y){return static_cast<BYTE*>(pixels.Scan0)+y*pixels.Stride;};
        for(int y=top+1;y<bottom;y++)
            for(int i=42*4;i<957*4;i++)
                row(y)[i]=BYTE((row(top)[i]*(bottom-y)+row(bottom)[i]*(y-top))/(bottom-top));
    };
    band(42,143);band(193,274);band(305,393);band(458,550);
    bmp->UnlockBits(&pixels);
    return true;
}
// The supplied 280x72 crops have opaque corners. Mask once before scaling
// so all states use the same antialiased outline, including the hover tint.
static bool maskDialogButton(Bitmap* bmp){
    if(bmp->GetWidth()!=280 || bmp->GetHeight()!=72)return false;
    Rect rect(0,0,280,72);
    BitmapData data{};
    if(bmp->LockBits(&rect,ImageLockModeRead|ImageLockModeWrite,PixelFormat32bppARGB,&data)!=Ok)return false;
    for(int y=0;y<72;y++){
        auto row=static_cast<BYTE*>(data.Scan0)+y*data.Stride;
        float inset=15.f*fabsf(y+0.5f-36.f)/36.f;
        for(int x=0;x<16;x++){
            float coverage=std::clamp(x+1.f-inset,0.f,1.f);
            for(int col:{x,279-x}){
                auto& alpha=row[4*col+3];
                alpha=BYTE(alpha*coverage+0.5f);
            }
        }
    }
    bmp->UnlockBits(&data);
    return true;
}
#include "world.h"
static bool skyAnimating=false;
static bool loadScene(){
    motionStart=GetTickCount64();
    for(int i=0;i<ART_COUNT;i++){
        art[i].load(201+i);
        auto bmp=art[i].image;
        if(!bmp || bmp->GetLastStatus()!=Ok || !bmp->GetWidth())return false;
    }
    for(auto id:{D_NORMAL,D_DANGER,D_GOLD,CENTER_GOLD,CENTER_NORMAL})
        if(!maskDialogButton(art[id].image))return false;
    if(!prepareDialogFrame())return false;
    // Low resolution alpha mask softens the rotor shadow at scene scale.
    bladeShade=new Bitmap(54,54,PixelFormat32bppPARGB);
    Graphics mask(bladeShade);
    mask.SetInterpolationMode(InterpolationModeHighQualityBicubic);
    mask.DrawImage(art[ART_ROTOR].image,0,0,54,54);
    // Decode and premultiply once, including PNGs with transparent edges.
    for(auto& asset:art){
        auto old=asset.image;
        auto cached=old->Clone(0,0,int(old->GetWidth()),int(old->GetHeight()),PixelFormat32bppPARGB);
        if(cached && cached->GetLastStatus()==Ok){asset.image=cached;delete old;}
        else delete cached;
    }
    for(int i=0;i<14;++i)worldArt[i].load(284+i);
    return true;
}
static void releaseScene(){
    glowCache.reset();
    delete bladeShade; delete scenery;
    sky.reset();oldSky.reset();
    for(auto& image:worldArt)image.release();
    for(auto& item:art)item.release();
}
static void sprite(Graphics& g,Art id,RectF r,float alpha=1,float gain=1){
    if(alpha<=0)return;
    Bitmap* img=art[id].image;
    if(alpha>=1 && gain==1){g.DrawImage(img,r);return;}
    ColorMatrix m={};
    m.m[0][0]=m.m[1][1]=m.m[2][2]=gain;
    m.m[3][3]=std::clamp(alpha,0.f,1.f);m.m[4][4]=1;
    ImageAttributes attributes;
    attributes.SetColorMatrix(&m);
    g.DrawImage(img,r,0.f,0.f,float(img->GetWidth()),float(img->GetHeight()),UnitPixel,&attributes);
}
static RectF bounds(const Layer& l){return RectF(float(l.x),float(l.y),float(l.w),float(l.h));}
static void drawWorld(Graphics& g,float s,float dx,float dy,bool ready){
    int w=int(gridW*s+.5f),h=int(gridH*s+.5f);
    auto now=GetTickCount64();
    int requested=requestedPhase();
    bool changed=false;
    if(requested!=attemptedPhase){
        attemptedPhase=requested;
        oldSky.reset();
        auto next=decodePhase(requested);
        worldLoadError=!next;
        if(next){
            oldSky=std::move(sky);
            oldPhase=shownPhase;
            sky=std::move(next);
            shownPhase=requested;
            transitionStart=now;
            changed=true;
        }
        if(worldLoadError||(oldSky && prefs.phase==Automatic))worldNoticeUntil=now+3000;
    }
    float mix=oldSky&&moving()?std::clamp(float(now-transitionStart)/650.f,0.f,1.f):1.f;
    bool refresh=skyAnimating||mix<1.f;
    skyAnimating=mix<1.f;
    if(!skyAnimating)oldSky.reset();
    auto current=sky?sky.get():art[ART_BASE].image;
    if(changed || refresh || !scenery || scenery->GetWidth()!=UINT(w)||scenery->GetHeight()!=UINT(h)){
        if(!scenery || scenery->GetWidth()!=UINT(w)||scenery->GetHeight()!=UINT(h)){
            delete scenery;scenery=new Bitmap(w,h,PixelFormat32bppPARGB);
        }
        Graphics bg(scenery);
        bg.SetInterpolationMode(InterpolationModeHighQualityBicubic);
        Rect destination(0,0,w,h);
        if(skyAnimating){
            bg.DrawImage(oldSky.get(),destination);
            ColorMatrix opacity={};
            opacity.m[0][0]=opacity.m[1][1]=opacity.m[2][2]=opacity.m[4][4]=1.f;
            opacity.m[3][3]=mix;
            ImageAttributes attributes;
            attributes.SetColorMatrix(&opacity);
            bg.DrawImage(current,destination,0,0,gridW,gridH,UnitPixel,&attributes);
        }else bg.DrawImage(current,destination);
    }
    auto state=g.Save();
    g.ResetTransform();
    g.SetCompositingMode(CompositingModeSourceCopy);
    g.SetInterpolationMode(InterpolationModeNearestNeighbor);
    g.DrawImage(scenery,int(dx+.5f),int(dy+.5f),w,h);
    g.Restore(state);
    double elapsed=(GetTickCount64()-motionStart)/1000.;
    if(!moving())elapsed=0;
    float t=float(fmod(elapsed,3600.));
    int before=oldPhase-Dawn, after=shownPhase-Dawn;
    auto blend=[&](const float* values){return values[before]+(values[after]-values[before])*mix;};
    float night=(shownPhase==Night?mix:0.f)+(oldPhase==Night?1.f-mix:0.f);
    if(moving()&&prefs.lights){
        worldSprite(g,before,worldGlowRect,worldglow[before]*(1.f-mix));
        worldSprite(g,after,worldGlowRect,worldglow[after]*mix);
        worldSprite(g,4,worldHaloRect,.7f*night);
    }
    if(moving()&&prefs.sparks&&night>0.f){
        int i=0;
        for(auto point:fireflies){
            float phase=t*.8f+i++*1.7f;
            worldSprite(g,5,{point.X-10+9*sinf(phase),point.Y-10+6*cosf(phase*.7f),20,20},
                        night*(.6f+.4f*sinf(phase)));
        }
    }
    for(const auto& l:layers){
        auto r=bounds(l);
        float a=l.alpha;
        switch(l.art){
        case ART_BASE:continue;
        case ART_LOGO:return;
        case ART_ROTOR:{
            auto saved=g.Save();
            GraphicsPath tower;
            PointF silhouette[]={{1434,268},{1504,164},{1564,266},{1548,268},{1562,410},{1424,410},{1444,266}};
            tower.AddPolygon(silhouette,7);
            g.SetClip(&tower,CombineModeIntersect);
            g.TranslateTransform(pivotX+13,pivotY+16);
            g.RotateTransform(l.angle+float(fmod(prefs.mill?elapsed*8.:0.,360.)));
            ColorMatrix shade={};shade.m[3][3]=.24f;shade.m[4][4]=1;
            ImageAttributes attr;attr.SetColorMatrix(&shade);
            g.DrawImage(bladeShade,RectF(-180,-180,360,360),0.f,0.f,54.f,54.f,UnitPixel,&attr);
            g.Restore(saved);
            saved=g.Save();
            g.TranslateTransform(pivotX,pivotY);
            g.RotateTransform(l.angle+float(fmod(prefs.mill?elapsed*8.:0.,360.)));
            r.X-=pivotX;r.Y-=pivotY;
            sprite(g,l.art,r,1.f,blend(worldrotorBrightness));
            g.Restore(saved);
            continue;
        }
        case ART_ENERGY:if(!prefs.energy)continue;a=blend(worldenergy)*(ready?1.f+.25f*sinf(t*2.1f):1.f);break;
        case ART_LIGHT:if(!prefs.lights)continue;
            if(l.w>100)a+=.13f*sinf(t*8)+.09f*sinf(t*13.4f)+.06f*sinf(t*23);
            else a+=.21f*sinf(t*2.3f+l.x*.027f)+.08f*sinf(t*5+l.y);
            break;
        case ART_SMOKE:r.Y-=9*sinf(.9f*t);r.X+=6*sinf(t);a+=.11f*sinf(t);break;
        case ART_SPRAY:a+=.15f*sinf(t*6);r.Y+=2*sinf(t*4);break;
        case ART_SPARK:{if(!moving()||!prefs.sparks)continue;
            float phase=fmodf(t*.46f+l.x*.137f,1.f);
            r.Y-=phase*52;r.X+=5*sinf(t*3+l.x);a*=sinf(phase*3.14159f);break;
        }
        default:continue;
        }
        sprite(g,l.art,r,a);
    }
}
