-- Only called on a brand new F10 local world overlay, from existing game-thread wearVisual.
-- No retained UObject, native appearance update, DB write or edits to shared materials.
local map = require("f10_native_material_map")
local M = {}
function M.apply(P,id,pawn,overlay,mesh)
    local spec=map[id]
    if not spec then return "not_target" end
    local function addr(x) return P.valid(x) and x:GetAddress() or nil end
    local function eq(x,y) local a=addr(x);return a and a~=0 and a==addr(y) end
    local function clsname(x) return x:GetClass():GetFName():ToString() end
    local function exact(x,cls,path)
        return P.valid(x) and clsname(x)==cls and x:GetFullName()==cls.." "..path
    end
    local function named(path,cls)
        -- All inputs are baked-in exact object paths from the verified slot map.
        -- UE4SS 30afe5ff forwards this FString verbatim to GetAssetByObjectPath,
        -- not GetAssetsByPackageName; retain both package AND exported asset name.
        local pkg,obj=path:match("^(/Game/[^%.]+)%.([%w_]+)$")
        if not pkg or pkg:match("/([^/]+)$")~=obj then return nil end
        local x=StaticFindObject(path)
        if exact(x,cls,path) then return x end
        if type(LoadAsset)=="function" then
            local ok,loaded,found,didLoad=pcall(LoadAsset,path)
            if ok and found==true and didLoad==true and exact(loaded,cls,path) then return loaded end
            x=StaticFindObject(path)
            if exact(x,cls,path) then return x end
        end
    end
    local pending,attempted={},{}
    local function scoped()
        local _,owner=P.jogadorIP()
        return eq(owner,pawn) and eq(overlay:GetOwner(),pawn) and not eq(pawn.Mesh,overlay)
            and eq(overlay:GetSkeletalMeshAsset(),mesh) and exact(mesh,"SkeletalMesh",spec.mesh)
    end
    -- A verified authored asset needs no dynamic override. Check the actual live
    -- binding (not a name lookup) for every slot before allowing this fast path.
    local bakedOK,baked=pcall(function()
        if not scoped() then return false end
        for _,s in ipairs(spec.slots) do
            if overlay:GetMaterialIndex(FName(s.slot))~=s.i then return false end
            local before=overlay:GetMaterial(s.i)
            if not exact(before,"MaterialInstanceConstant",s.original)
             or not exact(before.Parent,"MaterialInstanceConstant",s.parent) then return false end
        end
        return scoped()
    end)
    if bakedOK and baked then return "baked:"..#spec.slots end
    local stage="scope";local ok=pcall(function()
        assert(scoped())
        stage="library"
        local lib=StaticFindObject("/Script/Engine.Default__KismetMaterialLibrary")
        assert(P.valid(lib))
        for _,s in ipairs(spec.slots) do
            stage="slot:"..s.i
            assert(overlay:GetMaterialIndex(FName(s.slot))==s.i)
            local before=overlay:GetMaterial(s.i)
            -- Even if the renderer uses its fallback shader, a valid original MI must be bound.
            -- Never overwrite a missing material, a foreign/change-in-progress override, or an eye slot.
            assert(exact(before,"MaterialInstanceConstant",s.original))
            stage="parent:"..s.i
            local parent=assert(named(s.parent,"MaterialInstanceConstant"))
            stage="base:"..s.i
            local base=assert(named(s.base,"Texture2D"))
            stage="mask:"..s.i
            local mask=assert(named(s.mask,"Texture2D"))
            stage="build:"..s.i
            local mid=lib:CreateDynamicMaterialInstance(overlay,parent,FName("None"),0)
            assert(P.valid(mid) and clsname(mid)=="MaterialInstanceDynamic" and eq(mid.Parent,parent))
            local bp,mp=FName("Base Texture"),FName("MetallicRoughnessOcclusionSpecularTexture")
            mid:SetTextureParameterValue(bp,base)
            assert(eq(mid:K2_GetTextureParameterValue(bp),base))
            mid:SetTextureParameterValue(mp,mask)
            assert(eq(mid:K2_GetTextureParameterValue(mp),mask))
            pending[#pending+1]={i=s.i,prev=before,mid=mid}
        end
        stage="before_commit";assert(scoped())
        for _,x in ipairs(pending) do assert(eq(overlay:GetMaterial(x.i),x.prev)) end
        for _,x in ipairs(pending) do
            stage="commit:"..x.i;attempted[#attempted+1]=x
            overlay:SetMaterial(x.i,x.mid)
            assert(eq(overlay:GetMaterial(x.i),x.mid))
        end
    end)
    if ok then return "applied:"..#pending end
    local incomplete=false
    for j=#attempted,1,-1 do
        local x=attempted[j]
        local restored=pcall(function()
            assert(scoped());local current=overlay:GetMaterial(x.i)
            if eq(current,x.mid) then
                overlay:SetMaterial(x.i,x.prev);assert(eq(overlay:GetMaterial(x.i),x.prev))
            else assert(eq(current,x.prev)) end
        end)
        if not restored then incomplete=true end
    end
    if incomplete then return "discard_new_overlay" end
    return "unchanged:"..stage
end
return M
