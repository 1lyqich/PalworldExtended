-- Observer-side only. No transport hooks or activation. Call on game thread.
-- Inputs must originate in ONE authoritative replicated outfit component on this pawn incarnation.
local allow={
    PWE_ZoeGold="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassGold001/SK_NPC_Outfit_GrassGold001_ALL.SK_NPC_Outfit_GrassGold001_ALL",
    PWE_ZoePearlGold="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassVarA001/SK_NPC_Outfit_GrassVarA001_ALL.SK_NPC_Outfit_GrassVarA001_ALL",
    PWE_ZoeObsidianGold="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassVarB001/SK_NPC_Outfit_GrassVarB001_ALL.SK_NPC_Outfit_GrassVarB001_ALL",
    PWE_LilySilver="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestSilv001.SK_NPC_ForestSilv001",
    PWE_LilyGold="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestGold001.SK_NPC_ForestGold001",
    PWE_LilyPearlGold="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarA001.SK_NPC_ForestVarA001",
    PWE_LilyVioletSilver="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarB001.SK_NPC_ForestVarB001",
    PWE_MarcusSilver="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertSilv001.SK_NPC_DesertSilv001",
    PWE_MarcusGold="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertGold001.SK_NPC_DesertGold001",
    PWE_MarcusIvoryObsidian="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarA001.SK_NPC_DesertVarA001",
    PWE_MarcusCrimsonObsidian="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarB001.SK_NPC_DesertVarB001",
    PWE_AxelSilver="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricSilv001.SK_NPC_ElectricSilv001",
    PWE_AxelGold="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricGold001.SK_NPC_ElectricGold001",
    PWE_AxelPearlGold="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarA001.SK_NPC_ElectricVarA001",
    PWE_AxelObsidianGold="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarB001.SK_NPC_ElectricVarB001",
    PWE_VictorSilver="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowSilv001.SK_NPC_SnowSilv001",
    PWE_VictorGold="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowGold001.SK_NPC_SnowGold001",
    PWE_VictorPearlGold="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarA001.SK_NPC_SnowVarA001",
    PWE_VictorGlacier="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarB001.SK_NPC_SnowVarB001",
    PWE_SayaSilver="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaSilv001.SK_NPC_SakurajimaSilv001",
    PWE_SayaGold="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaGold001.SK_NPC_SakurajimaGold001",
    PWE_SayaPearlGold="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaVarA001.SK_NPC_SakurajimaVarA001",
    PWE_SayaObsidianGold="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaVarB001.SK_NPC_SakurajimaVarB001",
    PWE_AuriSilver="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaSilv001.SK_NPC_SorajimaSilv001",
    PWE_AuriGold="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaGold001.SK_NPC_SorajimaGold001",
    PWE_AuriPearlGold="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaVarA001.SK_NPC_SorajimaVarA001",
    PWE_AuriObsidianGold="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaVarB001.SK_NPC_SorajimaVarB001",
    PWE_ZenaraSilver="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeSilv001.SK_NPC_WorldTreeSilv001",
    PWE_ZenaraGold="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeGold001.SK_NPC_WorldTreeGold001",
    PWE_ZenaraPearlGold="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeVarA001.SK_NPC_WorldTreeVarA001",
    PWE_ZenaraObsidianGold="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeVarB001.SK_NPC_WorldTreeVarB001",
    PWE_ZoeSilver="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassSilv001/SK_NPC_Outfit_GrassSilv001_ALL.SK_NPC_Outfit_GrassSilv001_ALL",
}
allow["GYM_Head_Grass"]="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassBoss001/SK_NPC_Outfit_GrassBoss001_ALL.SK_NPC_Outfit_GrassBoss001_ALL"
allow["GYM_Head_Forest"]="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestBoss001.SK_NPC_ForestBoss001"
allow["GYM_Head_Desert"]="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertBoss001.SK_NPC_DesertBoss001"
allow["GYM_Head_Electric"]="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricBoss001.SK_NPC_ElectricBoss001"
allow["GYM_Head_Snow"]="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowBoss001.SK_NPC_SnowBoss001"
allow["GYM_Head_Sakurajima"]="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaBoss001.SK_NPC_SakurajimaBoss001"
allow["HeadEquip048"]="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaBoss001.SK_NPC_SorajimaBoss001"
allow["HeadEquip049"]="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeBoss001.SK_NPC_WorldTreeBoss001"
local EQ='/Game/Pal/DataTable/CharacteCreation/DT_CharacterCreationMeshPresetTable_Equipments.DT_CharacterCreationMeshPresetTable_Equipments'
return function(P,h)
 local states,world={},nil
 local function addr(o)
  if not P.valid(o) then return nil end
  local a=P.safe(function()return o:GetAddress() end)
  return (a and a~=0) and a or nil
 end
 local function owner(c) return P.safe(function()return addr(c:GetOwner())end) end
 local function dropPose(s)
  if s.eyeLease then pcall(s.eyeLease.release,"observer-remove");s.eyeLease=nil end
 end
 local function free(s)
  dropPose(s)
  -- Never touch a stale/recycled or now reparented component.
  for _,c in pairs(s.hidden) do
   if addr(c) and owner(c)==s.pa then pcall(function()c:SetRenderInMainPass(true)end) end
  end
  s.hidden={}
  if addr(s.c) and owner(s.c)==s.pa then
   pcall(function()s.c:SetVisibility(false,false)end)
   pcall(function()s.c:K2_DestroyComponent(s.c)end)
  end
 end
 local function hide(s,p,b,cls)
  local function one(c)
   local a=addr(c)
   if not a or a==addr(s.c) or owner(c)~=s.pa or s.hidden[a] then return end
   if a~=s.ba then
    local path=P.safe(function()return c:GetSkeletalMeshAsset():GetFullName()end)
    if type(path)~='string' or not path:find('/Character/Player/',1,true) then return end
   end
   if P.safe(function()return c.bRenderInMainPass end)~=true then return end
   if pcall(function()c:SetRenderInMainPass(false)end) then s.hidden[a]=c end
  end
  one(b)
  local list=P.safe(function()return p:K2_GetComponentsByClass(cls)end)
  local n=list and P.safe(function()return #list end) or 0
  for i=1,math.min(128,n or 0) do local x=list[i];one(P.safe(function()return x:get()end) or x) end
 end
 -- Render path is hot-only. One queued *SKU* for everyone, no UObject kept by preload.
 local gen,queued,attempted,pending,nextAt=0,{},{},false,0
 local function queueCold(id)
  if attempted[id] or type(ExecuteInGameThreadWithDelay)~="function" then return end
  queued[id]=P.agora()
  if pending then return end;pending=true
  local epoch=gen
  local wait=math.max(100,math.ceil((nextAt-P.agora())*1000))
  local ok=pcall(ExecuteInGameThreadWithDelay,wait,function()
   if epoch~=gen then return end;pending=false
   local now=P.agora();local choose,oldest=nil,nil
   for k,t in pairs(queued) do
    if now<t or now-t>7 then queued[k]=nil
    elseif not oldest or t<oldest or (t==oldest and k<choose)then choose,oldest=k,t end
   end
   if not choose or P.carregando or not P.servcmd or P.servcmd.autoridade()~=false then return end
   local _,me=P.jogadorIP();if not addr(me) or addr(P.safe(function()return me:GetWorld()end))~=world then return end
   queued[choose]=nil;attempted[choose]=true;nextAt=now+3
   -- A single established full object path, outside per-pawn render and no retry on failed cold load.
   local mesh=P.safe(function()return StaticFindObject(allow[choose])end)
   if not addr(mesh) and h and h.loadMesh then pcall(h.loadMesh,allow[choose]) end
   local prep=P.skinAsa and P.skinAsa.rebornRemotePreloadEyesV46
   if prep then pcall(prep,choose) end
  end)
  if not ok then pending=false end
 end
 local function asset(id)
  local path=allow[id];if not path then return end
  local obj=P.safe(function()return StaticFindObject(path)end)
  if addr(obj) and P.safe(function()return obj:GetFullName():lower()end)==("SkeletalMesh "..path):lower() then return obj end
  queueCold(id)
 end
 local M={}
 -- Called before changing worlds / releasing a receiver; never restore objects in a different world.
 function M.reset()
  gen=gen+1;queued={};attempted={};pending=false;nextAt=0
  for a,s in pairs(states) do
   if addr(s.p)==a and P.safe(function()return addr(s.p:GetWorld())end)==world then free(s) else dropPose(s) end
  end
  states={};world=nil
 end
 function M.remove(p)
  local a=addr(p);local s=a and states[a]
  if not s then return end
  if addr(s.p)==a and P.safe(function()return addr(p:GetWorld())end)==world then free(s) else dropPose(s) end
  states[a]=nil
 end
 function M.prune()
  for a,s in pairs(states) do
   if addr(s.p)~=a or P.safe(function()return addr(s.p:GetWorld())end)~=world then dropPose(s);states[a]=nil end
  end
 end
local function createOutfitBody(pawn,generic,transform)
    -- Same component class as the working inventory display. Use the
    -- generic class for enumeration so ordinary attachments are still hidden.
    local native=P.safe(function()return StaticFindObject("/Script/Pal.PalSkeletalMeshComponent")end)
    local pal=P.valid(native)
    local body=pawn:AddComponentByClass(pal and native or generic,true,transform,false)
    if pal and not P.valid(body) then
        pal=false
        body=pawn:AddComponentByClass(generic,true,transform,false)
    end
    if P.valid(body) then pcall(P.log,"F10 EyesV3 component "..(pal and "Pal" or "Engine")) end
    return body
end
 function M.apply(p,id)
  -- No local entitlement gate on a spectator: only the authority validates the wearer's purchase.
  -- Each call rechecks actor and actual local pawn; labels, nicknames and untrusted actor refs are insufficient.
  local _,me=P.jogadorIP()
  local a,m=addr(p),addr(me)
  if not a or not m then return false end; if a==m then M.remove(p);return false end
  local w=P.safe(function()return addr(me:GetWorld())end)
  if not w or P.safe(function()return addr(p:GetWorld())end)~=w then return false end
  if world and world~=w then M.reset() end;world=w
  if P.safe(function()return p:IsA(StaticFindObject('/Script/Pal.PalPlayerCharacter'))end)~=true
    or P.safe(function()return p:IsLocallyControlled()end)~=false
    or P.safe(function()return p:GetLocalRole()end)~=1 then M.remove(p);return false end
  if id==false then M.remove(p);return true end
  if type(id)~='string' or not allow[id] then return false end
  local b=P.safe(function()return p.Mesh end);local ba=addr(b)
  if not ba or owner(b)~=a then M.remove(p);return false end
  local cls=StaticFindObject('/Script/Engine.SkeletalMeshComponent')
  if not addr(cls) then return false end
  local old=states[a]
  local rebuild=false
  if old and old.eyeLease then
   local ok,ret=pcall(old.eyeLease.live);rebuild=not ok or not ret
  elseif old and old.retryPeer then
   rebuild=P.safe(function()return require("f10_world_eye_pose").canRetryPeer(P,p,b)end)==true
  end
  if not rebuild and old and addr(old.p)==a and old.id==id and old.ba==ba and addr(old.c) and owner(old.c)==a then
   if old.eyePending then
    if not attempted[id] then queueCold(id)
    else
     -- A fresh, server-confirmed selection for this exact actor/mesh has reached
     -- M.apply again. No stale UObject from the delayed load is ever used.
     old.eyePending=false
     local mesh=P.safe(function()return old.c:GetSkeletalMeshAsset()end)
     if addr(mesh)~=old.ma then M.remove(p);return false end
     local fn=P.skinAsa and P.skinAsa.rebornRemoteLookMaterialsV2
     if fn then
      local ran,ok=pcall(fn,p,b,old.c,cls,id,mesh)
      if not ran or not ok then M.remove(p);return false end
     end
    end
   end
   hide(old,p,b,cls);return true
  end
  M.remove(p)
  local obj=asset(id);if not addr(obj) then return false end
  local s={p=p,pa=a,ba=ba,ma=addr(obj),id=id,hidden={}}
  local ok=pcall(function()
   local c
   local function makeHiddenBody()
    c=createOutfitBody(p,cls,{Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}})
    s.c=c;assert(addr(c) and owner(c)==a)
    c:SetVisibility(false,false);c:SetCollisionEnabled(0);c:SetGenerateOverlapEvents(false)
    assert(c:K2_AttachToComponent(b,FName('None'),0,0,0,false)~=false)
    c:SetSkeletalMeshAsset(obj);assert(addr(c:GetSkeletalMeshAsset())==addr(obj))
   end
   makeHiddenBody()
   local use,dirty,why=false,false,"helper-unavailable"
   local loaded,pose=pcall(require,"f10_world_eye_pose")
   if loaded and type(pose)=="table" and type(pose.try)=="function" then
    use,dirty,why,s.eyeLease=pose.try(P,p,b,c,obj,"observer-confirmed")
    s.retryPeer=(not use and why=="peer-deferred")
   end
   if not use then
    if dirty then
     -- Only this new hidden presentation body; never destroy the original source or owner.
     assert(addr(c) and addr(c)~=ba and owner(c)==a)
     c:K2_DestroyComponent(p);assert(not P.valid(c) or c:IsBeingDestroyed());c=nil
     s.c=nil
     makeHiddenBody()
    end
    if not pcall(function()c:SetLeaderPoseComponent(b,true,false)end) then c:SetMasterPoseComponent(b,true) end
   end
   if P.skinAsa and P.skinAsa.rebornRemoteLookMaterialsV2 then
    local ready,miss=P.skinAsa.rebornRemoteLookMaterialsV2(p,b,c,cls,id,obj);assert(ready)
    if miss and not attempted[id] then s.eyePending=true;queueCold(id) end
   end
   c:SetVisibility(true,false);assert(c:IsVisible())
   pcall(P.log,"F10 EyePoseV4 observer "..id.." "..(use and ("active:"..tostring(why)) or ("leader:"..tostring(why))))
  end)
  if not ok then free(s);return false end
  states[a]=s;hide(s,p,b,cls);return true
 end
 return M
end


