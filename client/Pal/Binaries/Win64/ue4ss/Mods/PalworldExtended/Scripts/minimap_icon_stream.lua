-- V6: world-scoped, bounded streaming of nearby original 2D icon assets. No Lua
-- worker touches Unreal objects: submit and poll only on main.lua's game-thread tick.
local S = {}
local TAG={}
local CAP, LANES, TIMEOUT, NEG = 128, 2, 12, 64
local EGG="/Game/Others/InventoryItemIcon/Texture/T_itemicon_Material_PalEgg.T_itemicon_Material_PalEgg"
function S.target(path)
    return path==EGG or (type(path)=="string" and
      (path:find("^/Game/Pal/Texture/PalIcon/Normal/T_[%w_]+%.T_[%w_]+$")~=nil or
       path:find("^/Game/Pal/Texture/PalIcon/NPC/T_[%w_]+%.T_[%w_]+$")~=nil))
end
function S.unwrap(t)
    if type(t)=="table" and t.tag==TAG then if t.context.geracao==t.epoch then return t.value end;return nil end
    return t
end

function S.new(P)
    local A={}
    local slots,by,neg,active,negN,epoch,mode,k,imgclass,retired
    local stats,lastReport,dirty,misses
    function A.reset()
        if slots then for _,s in ipairs(slots) do if s.token then s.token.value=nil end end end
        slots,by,neg,active,negN,epoch,mode={}, {}, {}, 0,0,P.geracao,"cold"
        k,imgclass=nil,nil
        stats={submitted=0,ready=0,expired=0,evicted=0,peak=0,nativeMaxMs=0}
        lastReport,dirty,misses,retired=P.agora(),false,0,0
    end
    A.reset()
    local function disable(why)
        if mode~="v5" then
            mode="v5"
            P.log("StartupV6 icons -> V5 fallback ("..why.."); no verified async optimisation in this mode")
            for _,s in ipairs(slots) do if s.token then s.token.value=nil end end
            by,active={},0
        end
    end
    function A.supported() return P.overlayGameClock==true and mode~="v5" and epoch==P.geracao end
    -- Cheap Lua lookup, also on the render-list path. Do not query UObjects here.
    function A.rejected(path) return neg[path] and neg[path]>P.agora() end
    function A.lookup(path)
        if not A.supported() then return nil,false end
        local s=by[path]
        if s then s.used=P.agora(); return s.token.value and s.token or nil,true end
        local n=neg[path]
        if n and n>P.agora() then return nil,true end
        if n then neg[path]=nil;negN=negN-1 end
        return nil,false
    end
    -- Do not let a queued icon block the region texture or other V5 categories.
    function A.canStart()
        if not A.supported() or active+retired>=LANES or P.carregando then return false end
        if not (P.ui and P.ui.pronto and P.ui.pronto(true)) then return false end
        if #slots<CAP then return true end
        local cutoff=P.agora()-3
        for _,s in ipairs(slots) do if not s.retired and not s.wait and (not s.path or s.used<cutoff) then return true end end
        return false
    end
    local function forget(s)
        if s.path then by[s.path]=nil end
        if s.token then s.token.value=nil end
        s.path,s.token,s.wait=nil,nil,false
    end
    local function suppress(path)
        if not neg[path] and negN>=NEG then
            local old,at
            for key,ts in pairs(neg) do if not at or ts<at then old,at=key,ts end end
            neg[old]=nil;negN=negN-1
        end
        if not neg[path] then negN=negN+1 end
        neg[path]=P.agora()+60
    end
    local function holder()
        -- Prefer unassigned/expired holders before allocating. Never reassign
        -- a token while it is still visible; its value is cleared before reuse.
        local old
        for _,s in ipairs(slots) do
            if not s.retired and not s.path then return s end
            if not s.retired and not s.wait and (not old or s.used<old.used) then old=s end
        end
        if #slots>=CAP then
            if not old or old.used>=P.agora()-3 then return end
            forget(old);stats.evicted=stats.evicted+1;return old
        end
        local _,actor=P.jogadorIP()
        if not P.valid(actor) then return end
        local w=actor:GetWorld()
        if not P.valid(w) then return end
        local img=StaticConstructObject(imgclass,w)
        if not P.valid(img) then error("image construction") end
        -- Outer is NOT a GC pin. Strong world -> image -> brush -> Texture2D.
        -- One entry per holder; never append per visit/path/eviction.
        local arr=w.ExtraReferencedObjects
        local n=#arr;arr[n+1]=img
        if #arr~=n+1 or not P.valid(arr[n+1]) or arr[n+1]:GetAddress()~=img:GetAddress() then
            error("image GC pin not confirmed")
        end
        local s={image=img};slots[#slots+1]=s;return s
    end
    -- Submit at most one candidate per scheduler pass. No static lookup by asset
    -- path, blocking load, async delegate crossing into Lua, or ad-hoc thread.
    function A.start(path)
        if P.noLaco~=true or not S.target(path) or not A.canStart() then return false end
        if by[path] then return true end
        local t0=os.clock()
        local ok,err=pcall(function()
            if mode=="cold" then
                k=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
                imgclass=StaticFindObject("/Script/UMG.Image")
                if not P.valid(k) or not P.valid(imgclass) then error("native types unavailable") end
                mode="probe"
            end
            local pkg,obj=path:match("^([/%w_]+)%.([%w_]+)$")
            if not pkg or pkg:match("([^/]+)$")~=obj then suppress(path);return end
            -- All argument storage is owned, not a UFunction-return UScriptStruct.
            -- Immutable UE5.1 FSoftObjectPath fields (NoExportTypes.h). No subobject.
            local ref=k:Conv_SoftObjPathToSoftObjRef({AssetPath={PackageName=FName(pkg),AssetName=FName(obj)}})
            if not ref or k:Conv_SoftObjectReferenceToString(ref):ToString()~=path then
                error("soft path round-trip")
            end
            local s=holder();if not s then return end
            if not P.valid(s.image) then error("image lifetime") end
            s.path,s.token,s.used,s.at,s.wait=path,{tag=TAG,epoch=epoch,context=P},P.agora(),P.agora(),true
            by[path]=s
            s.image:SetBrushFromSoftTexture(ref,false)
            active=active+1;stats.submitted=stats.submitted+1
            stats.peak=math.max(stats.peak,active)
            dirty=true
        end)
        stats.nativeMaxMs=math.max(stats.nativeMaxMs,(os.clock()-t0)*1000)
        if not ok then disable(tostring(err));return false end
        return by[path]~=nil or neg[path]~=nil
    end
    function A.poll()
        if P.noLaco~=true or not A.supported() or P.carregando then return end
        local now=P.agora()
        if active>0 then
            local t0=os.clock()
            local ok,err=pcall(function()
                for _,s in ipairs(slots) do if s.wait then
                    if not P.valid(s.image) then error("invalid GC-pinned image") end
                    -- Brush is a property of a strongly held live owner. Read
                    -- immediately; never retain the nested struct or a delegate.
                    local t=s.image.Brush.ResourceObject
                    if P.valid(t) and t:GetFullName()=="Texture2D "..s.path then
                        s.token.value=t;s.wait=false;active=active-1
                        stats.ready=stats.ready+1;misses=0
                        if mode=="probe" then mode="native";P.log("StartupV6 original icon verified: "..s.path) end
                        dirty=true
                    elseif now-s.at>=TIMEOUT then
                        -- Never publish the old brush while a replacement streams.
                        -- Completion is unknown. Quarantine this holder until world
                        -- teardown: a late native callback can never overwrite a
                        -- recycled brush or outlive the two-request concurrency cap.
                        suppress(s.path);forget(s);s.retired=true;retired=retired+1;active=active-1
                        stats.expired=stats.expired+1;misses=misses+1;dirty=true
                        if retired>=LANES then disable("both native lanes quarantined");return end
                    end
                end end
            end)
            stats.nativeMaxMs=math.max(stats.nativeMaxMs,(os.clock()-t0)*1000)
            if not ok then disable(tostring(err));return end
        end
        if dirty and now-lastReport>=15 then
            P.log(string.format("StartupV6 icons %s submitted=%d exact=%d timeouts=%d evictions=%d holders=%d inflightPeak=%d nativeCpuMaxMs=%.1f",mode,stats.submitted,stats.ready,stats.expired,stats.evicted,#slots,stats.peak,stats.nativeMaxMs))
            lastReport,dirty=now,false
        end
    end
    return A
end
return S
