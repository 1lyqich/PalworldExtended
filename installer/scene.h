

#pragma comment(lib,"shlwapi.lib")
#include <shlwapi.h>
struct SceneImage {
    IStream* stream = nullptr;
    Bitmap* image = nullptr;
    void load(int id) {
        auto r = FindResourceW(nullptr, MAKEINTRESOURCEW(id), RT_RCDATA);
        if (!r) return;
        auto p = LockResource(LoadResource(nullptr,r));
        if (p) stream = SHCreateMemStream((BYTE*)p,SizeofResource(nullptr,r));
        if (stream) image = Bitmap::FromStream(stream);
    }
    void release() { delete image; if(stream) stream->Release(); }
};

#include "motion.h"
#include "effects.h"
static bool live=true;
enum { FORGE=30, MILL, BACK_BASE, ADVANCED };
#include "dialogs.h"
static int Scene(Graphics* g, POINT pt,int w,int h) {
    if(w<=0||h<=0)return -1;
    float s=(std::min)(float(w)/gridW,float(h)/gridH),dx=(w-gridW*s)/2,dy=(h-gridH*s)/2;
    float x=(pt.x-dx)/s,y=(pt.y-dy)/s;
    int hit=-1;
    int page=dialogPage();
    bool panel=page>=0;
    if(g){
        updateHeat(!panel && g_hover>=0 && g_hover==PrimaryBtnId(),GetTickCount64());
        g->SetInterpolationMode(InterpolationModeBilinear);
        if(dx>=.5f||dy>=.5f)g->Clear(Color(0,0,0,0));
        g->TranslateTransform(dx,dy); g->ScaleTransform(s,s);
        drawWorld(*g,s,dx,dy,!panel && PrimaryBtnId()==BTN_PLAY);
        if(panel){
            SolidBrush veil(Color(166,3,19,39));
            g->FillRectangle(&veil,0,0,gridW,gridH);
        }
        if(page==1||page==2||page==6||page==7)sprite(*g,ART_LOGO,{36,18,277,89});
        else sprite(*g,ART_LOGO,bounds(layers[23]));
    }
    auto text=[&](RectF r,std::wstring str,float size,Color c,bool center=false){
        if(!g)return;
        Font f(L"Arial",size,FontStyleBold,UnitPixel);
        SolidBrush b(c);
        DrawTextLeft(*g,str,f,b,r.X,r.Y,r.Width,r.Height,center?StringAlignmentCenter:StringAlignmentNear);
    };
    auto zone=[&](RectF r,int id){if(r.Contains(x,y))hit=id;};
    auto button=[&](RectF r,int id,std::wstring str,bool primary=false){
        zone(r,id);
        if(!g)return;
        LinearGradientBrush b(r,primary?Color(255,233,147):Color(24,57,74),primary?Color(255,185,56):Color(9,24,40),90.f);
        Pen edge(g_hover==id?Color(109,255,238):Color(150,195,217,224),g_hover==id?3.f:1.f);
        FillRound(*g,r,11,&b,&edge);
        text(r,str,26,primary?Color(52,33,12):Color(242,250,255),true);
    };
    button({1502,26,63,55},BTN_MIN,L"–");
    button({1573,26,63,55},BTN_CLOSE,L"×");
    Color white(246,251,255),mint(125,239,225);
    auto layerButton=[&](int index,int id){
        auto& l=layers[index];auto r=bounds(l);
        zone(r,id);
        if(!g)return;
        bool hot=id>=0 && g_hover==id,down=hot && pressedAction==id;
        if(l.art==ART_PLAY){
            if(id<0){sprite(*g,ART_PLAY,r,.9f,.54f);return;}
            float heat=hotLevel*hotLevel*(3-2*hotLevel);
            goldGlow(*g,r,down?0.f:heat);
            sprite(*g,ART_PLAY,r,1,down?.78f:1.f);
            if(heat>0 && !down)sprite(*g,ART_PLAY_HOT,r,heat);
        }else sprite(*g,l.art,r,1,down?.73f:1.f+.75f*illumination(id,hot));
    };
    auto manageButton=[&](){
        layerButton(29,ADVANCED);
        text(bounds(layers[29]),L"Управление сборкой",22,white,true);
    };
    if(!panel){
        int id=PrimaryBtnId();
        zone({214,234,332,348},FORGE);
        zone(bounds(layers[1]),MILL);
        zone(bounds(layers[2]),id);
        if(g && moving() && prefs.sparks && id>=0)risingLights(*g,float((GetTickCount64()-motionStart)%3600000)/1000.f);
        layerButton(24,id);
        if(id==BTN_PLAY){
            if(g)mainLabel(*g,bounds(layers[24]),pressedAction==id && g_hover==id);
        }else text(bounds(layers[24]),id<0?L"Недоступно":id==BTN_UPDATE_LAUNCHER?L"Обновить лаунчер":id==BTN_UPDATE?L"Обновить сборку":L"Установить",30,id<0?white:Color(54,34,18),true);
        auto building=[&](int index,int action,const wchar_t* name,const wchar_t* label){
            layerButton(index,action);
            if(!g)return;
            auto icon=layers[index+1];
            sprite(*g,icon.art,bounds(icon));
            auto r=bounds(layers[index]);
            text({r.X+60,r.Y+13,207,25},name,15,Color(255,220,140),true);
            text({r.X+60,r.Y+37,207,40},label,27,white,true);
        };
        building(25,FORGE,L"К У З Н И Ц А",L"Настройки");
        building(27,MILL,L"М Е Л Ь Н И Ц А",L"Обновления");
        manageButton();
        if(g){
            auto r=bounds(layers[30]);
            sprite(*g,ART_SMALL,r);
            text(r,g_upd.error?L"Без проверки  "+g_upd.localVersion:L"Сборка  "+g_upd.version,g_upd.error?18:22,white,true);
        }
    }else hit=paintDialog(g,page,x,y,hit);
    auto now=GetTickCount64();
    bool saved=savedUntil>now;
    bool notice=worldNoticeUntil>now;
    if(g&&(saved||notice)){
        worldSprite(*g,notice&&worldLoadError?13:saved?11:12,worldToastRect);
        text({worldToastRect.X+64,worldToastRect.Y,worldToastRect.Width-90,worldToastRect.Height},
             notice&&worldLoadError?L"Не удалось загрузить фон":saved?L"Настройки сохранены":L"Время суток изменилось",
             23,Color(241,249,253));
    }
    return hit;
}
