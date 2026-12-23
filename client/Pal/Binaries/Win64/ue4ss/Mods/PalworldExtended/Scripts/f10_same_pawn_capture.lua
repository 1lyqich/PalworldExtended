-- Only post events from the current inventory's *own* renderer can enter apply/restore.
-- No stored UObject, weak arrays, global object enumeration, component creation, profile writes or forced captures.
local M={}
local scene="/Game/Pal/Blueprint/UI/SceneCaptureWidget/"
local inventory="/Game/Pal/Blueprint/UI/UserInterface/MainMenu/InventoryEquipment/"
local function bp(root,n)return root..n.."."..n.."_C" end
local widget=bp(scene,"WBP_PalPlayerInframeRender")
-- Exact authored hair on 32 verified full-skin assets, not native parts.
local HAIR_BY_SKU={
  ["GYM_Head_Grass"]={mesh="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassBoss001/SK_NPC_Outfit_GrassBoss001_ALL.SK_NPC_Outfit_GrassBoss001_ALL",hair="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_GrassBossHair001/MI_NPC_GrassBossHair001.MI_NPC_GrassBossHair001",index=7,slot="MI_NPC_GrassBossHair001"},
  ["GYM_Head_Forest"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestBoss001.SK_NPC_ForestBoss001",hair="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestBossHair001/MI_NPC_ForestBossHair001.MI_NPC_ForestBossHair001",index=5,slot="MI_NPC_ForestBossHair001"},
  ["GYM_Head_Desert"]={mesh="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertBoss001.SK_NPC_DesertBoss001",hair="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertBossHair001/MI_NPC_DesertBossHair001.MI_NPC_DesertBossHair001",index=4,slot="MI_NPC_DesertBossHair001"},
  ["GYM_Head_Electric"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricBoss001.SK_NPC_ElectricBoss001",hair="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricBossHair001/MI_NPC_ElectricBossHair001.MI_NPC_ElectricBossHair001",index=6,slot="MI_NPC_ElectricBossEye001"},
  ["GYM_Head_Snow"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowBoss001.SK_NPC_SnowBoss001",hair="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowBossHair001/MI_NPC_SnowBossHair001.MI_NPC_SnowBossHair001",index=1,slot="T_NPC_SnowBossHair001"},
  ["GYM_Head_Sakurajima"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaBoss001.SK_NPC_SakurajimaBoss001",hair="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/MI_NPC_SakurajimaBossHair001.MI_NPC_SakurajimaBossHair001",index=5,slot="MI_NPC_SakurajimaBossHair001"},
  ["HeadEquip048"]={mesh="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaBoss001.SK_NPC_SorajimaBoss001",hair="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/MI_NPC_SorajimaBossHair001.MI_NPC_SorajimaBossHair001",index=0,slot="MI_NPC_SorajimaBossHair001"},
  ["HeadEquip049"]={mesh="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeBoss001.SK_NPC_WorldTreeBoss001",hair="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/MI_NPC_WorldTreeBossHair001.MI_NPC_WorldTreeBossHair001",index=0,slot="MI_NPC_WorldTreeBossHair001"},
  ["PWE_AuriGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaGold001.SK_NPC_SorajimaGold001",hair="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/MI_NPC_SorajimaGoldHair001.MI_NPC_SorajimaGoldHair001"},
  ["PWE_AuriObsidianGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaVarB001.SK_NPC_SorajimaVarB001",hair="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/MI_NPC_SorajimaVarBHair001.MI_NPC_SorajimaVarBHair001"},
  ["PWE_AuriPearlGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaVarA001.SK_NPC_SorajimaVarA001",hair="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/MI_NPC_SorajimaVarAHair001.MI_NPC_SorajimaVarAHair001"},
  ["PWE_AuriSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaSilv001.SK_NPC_SorajimaSilv001",hair="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/MI_NPC_SorajimaSilvHair001.MI_NPC_SorajimaSilvHair001"},
  ["PWE_AxelGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricGold001.SK_NPC_ElectricGold001",hair="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricGoldHair001/MI_NPC_ElectricGoldHair001.MI_NPC_ElectricGoldHair001"},
  ["PWE_AxelObsidianGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarB001.SK_NPC_ElectricVarB001",hair="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarBHair001/MI_NPC_ElectricVarBHair001.MI_NPC_ElectricVarBHair001"},
  ["PWE_AxelPearlGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarA001.SK_NPC_ElectricVarA001",hair="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarAHair001/MI_NPC_ElectricVarAHair001.MI_NPC_ElectricVarAHair001"},
  ["PWE_AxelSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricSilv001.SK_NPC_ElectricSilv001",hair="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricSilvHair001/MI_NPC_ElectricSilvHair001.MI_NPC_ElectricSilvHair001"},
  ["PWE_LilyGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestGold001.SK_NPC_ForestGold001",hair="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestGoldHair001/MI_NPC_ForestGoldHair001.MI_NPC_ForestGoldHair001"},
  ["PWE_LilyPearlGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarA001.SK_NPC_ForestVarA001",hair="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarAHair001/MI_NPC_ForestVarAHair001.MI_NPC_ForestVarAHair001"},
  ["PWE_LilySilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestSilv001.SK_NPC_ForestSilv001",hair="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestSilvHair001/MI_NPC_ForestSilvHair001.MI_NPC_ForestSilvHair001"},
  ["PWE_LilyVioletSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarB001.SK_NPC_ForestVarB001",hair="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarBHair001/MI_NPC_ForestVarBHair001.MI_NPC_ForestVarBHair001"},
  ["PWE_MarcusCrimsonObsidian"]={mesh="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarB001.SK_NPC_DesertVarB001",hair="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarBHair001/MI_NPC_DesertVarBHair001.MI_NPC_DesertVarBHair001"},
  ["PWE_MarcusGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertGold001.SK_NPC_DesertGold001",hair="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertGoldHair001/MI_NPC_DesertGoldHair001.MI_NPC_DesertGoldHair001"},
  ["PWE_MarcusIvoryObsidian"]={mesh="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarA001.SK_NPC_DesertVarA001",hair="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarAHair001/MI_NPC_DesertVarAHair001.MI_NPC_DesertVarAHair001"},
  ["PWE_MarcusSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertSilv001.SK_NPC_DesertSilv001",hair="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertSilvHair001/MI_NPC_DesertSilvHair001.MI_NPC_DesertSilvHair001"},
  ["PWE_SayaGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaGold001.SK_NPC_SakurajimaGold001",hair="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/MI_NPC_SakurajimaGoldHair001.MI_NPC_SakurajimaGoldHair001"},
  ["PWE_SayaObsidianGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaVarB001.SK_NPC_SakurajimaVarB001",hair="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/MI_NPC_SakurajimaVarBHair001.MI_NPC_SakurajimaVarBHair001"},
  ["PWE_SayaPearlGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaVarA001.SK_NPC_SakurajimaVarA001",hair="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/MI_NPC_SakurajimaVarAHair001.MI_NPC_SakurajimaVarAHair001"},
  ["PWE_SayaSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaSilv001.SK_NPC_SakurajimaSilv001",hair="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/MI_NPC_SakurajimaSilvHair001.MI_NPC_SakurajimaSilvHair001"},
  ["PWE_VictorGlacier"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarB001.SK_NPC_SnowVarB001",hair="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarBHair001/MI_NPC_SnowVarBHair001.MI_NPC_SnowVarBHair001"},
  ["PWE_VictorGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowGold001.SK_NPC_SnowGold001",hair="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowGoldHair001/MI_NPC_SnowGoldHair001.MI_NPC_SnowGoldHair001"},
  ["PWE_VictorPearlGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarA001.SK_NPC_SnowVarA001",hair="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarAHair001/MI_NPC_SnowVarAHair001.MI_NPC_SnowVarAHair001"},
  ["PWE_VictorSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowSilv001.SK_NPC_SnowSilv001",hair="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowSilvHair001/MI_NPC_SnowSilvHair001.MI_NPC_SnowSilvHair001"},
  ["PWE_ZenaraGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeGold001.SK_NPC_WorldTreeGold001",hair="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/MI_NPC_WorldTreeGoldHair001.MI_NPC_WorldTreeGoldHair001"},
  ["PWE_ZenaraObsidianGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeVarB001.SK_NPC_WorldTreeVarB001",hair="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/MI_NPC_WorldTreeVarBHair001.MI_NPC_WorldTreeVarBHair001"},
  ["PWE_ZenaraPearlGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeVarA001.SK_NPC_WorldTreeVarA001",hair="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/MI_NPC_WorldTreeVarAHair001.MI_NPC_WorldTreeVarAHair001"},
  ["PWE_ZenaraSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeSilv001.SK_NPC_WorldTreeSilv001",hair="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/MI_NPC_WorldTreeSilvHair001.MI_NPC_WorldTreeSilvHair001"},
  ["PWE_ZoeGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassGold001/SK_NPC_Outfit_GrassGold001_ALL.SK_NPC_Outfit_GrassGold001_ALL",hair="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_GrassGoldHair001/MI_NPC_GrassGoldHair001.MI_NPC_GrassGoldHair001"},
  ["PWE_ZoeObsidianGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassVarB001/SK_NPC_Outfit_GrassVarB001_ALL.SK_NPC_Outfit_GrassVarB001_ALL",hair="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_GrassVarBHair001/MI_NPC_GrassVarBHair001.MI_NPC_GrassVarBHair001"},
  ["PWE_ZoePearlGold"]={mesh="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassVarA001/SK_NPC_Outfit_GrassVarA001_ALL.SK_NPC_Outfit_GrassVarA001_ALL",hair="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_GrassVarAHair001/MI_NPC_GrassVarAHair001.MI_NPC_GrassVarAHair001"},
  ["PWE_ZoeSilver"]={mesh="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassSilv001/SK_NPC_Outfit_GrassSilv001_ALL.SK_NPC_Outfit_GrassSilv001_ALL",hair="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_GrassSilvHair001/MI_NPC_GrassSilvHair001.MI_NPC_GrassSilvHair001"},
}
local function safe(f,...)local ok,v=pcall(f,...);if ok then return v end end
function M.make(P,source,applyEyes)
 assert(type(source)=="function","live owned F10 source required")
 local enabled=false
 local registry,attemptAt={},0
 local state,blocked,busy
 local function valid(v)return safe(P.valid,v)==true end
 local function ptr(v)local x=valid(v) and v:GetAddress();return type(x)=="number" and x~=0 and x or nil end
 local function same(a,b)local p=ptr(a);return p~=nil and p==ptr(b) end
 local function isa(v,path)local c=StaticFindObject(path);return valid(v) and valid(c) and v:IsA(c)==true end
 local function scope(w)
  if not isa(w,widget) or w:IsVisible()~=true then return end
  local pc=P.controle();local _,pw=P.jogadorIP()
  if not valid(pc) or not valid(pw) or not same(pw:GetController(),pc) or not same(w:GetOwningPlayer(),pc) then return end
  local root=w:GetOuter()
  for i=1,5 do
   if not valid(root) then return end
   if isa(root,bp(inventory,"WBP_InventoryEquipment")) then break end
   if i==5 then return end
   root=root:GetOuter()
  end
  if root:IsVisible()~=true or not same(root:GetOwningPlayer(),pc) or not same(root.WBP_PalPlayerInframeRender,w) then return end
  local set=w.CaptureCamera
  if not isa(set,bp(scene,"BP_PalPlayerCaptureSet_InGame")) or not same(set:GetWorld(),pw:GetWorld()) then return end
  -- Cooked ABI: one non-const out ObjectProperty (Parm|OutParm=0x180), NO return.
  -- UE4SS dispatch writes a freshly constructed UObject wrapper at out.UIDisplayPlayer.
  local out={};set:GetDisplayCharacterActor(out)
  local actor=out.UIDisplayPlayer
  if not isa(actor,bp(scene,"BP_Player_ForUI")) or not isa(actor,"/Script/Pal.PalUIDisplayCharacter")
   or same(actor,pw) or actor.bReplicates~=false or not same(actor:GetParentActor(),set)
   or not same(actor:GetWorld(),pw:GetWorld()) or actor:IsApplyingMakeInfo()~=false then return end
  local body=actor.PalSkeletalMeshComponent
  if not isa(body,"/Script/Pal.PalSkeletalMeshComponent") or not same(body:GetOwner(),actor) then return end
  return w,actor,body,pw
 end
 local function token(w,a,b)return {w=ptr(w),a=ptr(a),b=ptr(b)} end
 local function eq(s,t)return s and t and s.w==t.w and s.a==t.a and s.b==t.b end
 local function stableMaterial(m)
  if not valid(m) or isa(m,"/Script/Engine.MaterialInstanceDynamic") then return false end
  if not (isa(m,"/Script/Engine.Material") or isa(m,"/Script/Engine.MaterialInstanceConstant")) then return false end
  local package=m:GetOuter()
  if not isa(package,"/Script/CoreUObject.Package") then return false end
  local name=package:GetFName():ToString()
  return type(name)=="string" and (name:sub(1,6)=="/Game/" or name:sub(1,8)=="/Engine/")
 end
 local function fullpath(o)
  local n=o:GetFullName();local p=type(n)=="string" and n:match("^%S+ (/.+)$")
  if p and #p<512 then return p end
 end
 -- Only three PalSchema body rows with verified integrated Hair material slots.
 local SAYA_ROOT="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/"
 local SAYA_HAIR_BODY={
  PWE_SayaGold="SK_NPC_SakurajimaGold001",
  PWE_SayaPearlGold="SK_NPC_SakurajimaVarA001",
  PWE_SayaObsidianGold="SK_NPC_SakurajimaVarB001",
 }
 local STOCK_HAIR="/Game/Pal/Model/Character/Player/Hair/"
 local function exactHair(a,b)
  local h=a.Hair
  if not isa(h,"/Script/Engine.SkeletalMeshComponent") or same(h,b)
   or not same(h:GetOwner(),a) or not same(h:GetWorld(),a:GetWorld()) then return end
  local m=h:GetSkeletalMeshAsset()
  local p=valid(m) and fullpath(m)
  if type(p)~="string" or p:sub(1,#STOCK_HAIR)~=STOCK_HAIR then return end
  return h,m
 end
 local function hasExactAuthoredHair(s,b,goal)
  local spec=HAIR_BY_SKU[s.sku]
  if not spec or fullpath(goal)~=spec.mesh then return false end
  -- Current effective binding proof only: no OverrideMaterials reflection,
  -- new MIDs, LoadAsset calls, or material writes added by this patch.
  local n=b:GetNumMaterials()
  if math.type(n)~="integer" or n<1 or n>40 then return false end
  -- A stock slot is proved by cooked index + live exact MIC, not a component name lookup.
  local hits=0
  for i=0,n-1 do
   local m=b:GetMaterial(i)
   if valid(m) and fullpath(m)==spec.hair and isa(m,"/Script/Engine.MaterialInstanceConstant") then
    if spec.index~=nil and i~=spec.index then return false end
    hits=hits+1
    if hits>1 then return false end
   end
  end
  return hits==1
 end
 local function hideSayaHair(s,a,b,goal)
  local mesh=SAYA_HAIR_BODY[s.sku]
  local knownSaya=mesh and fullpath(goal)==SAYA_ROOT..mesh.."."..mesh
  if ptr(b:GetSkeletalMeshAsset())~=s.introduced or
   not (knownSaya or safe(hasExactAuthoredHair,s,b,goal)==true) then return end
  local h,m=exactHair(a,b)
  if not h or h:IsVisible()~=true then return end
  -- Store only exact identity tokens; never retain preview UObjects.
  s.hair,s.hairMesh=ptr(h),ptr(m)
  if s.hair and s.hairMesh then
   s.hairAttempted=true -- dispatch might succeed before throwing; never send a second hide
   pcall(function()h:SetVisibility(false,false)end)
  end
 end
 -- Stock UI hair can be assigned after the costume body is ready. Reuse normal
 -- owned capture posts only. No timer, new hook or delayed UObject reference.
 local hairOffsets={0,0,0.25,0.50,1,2}
 local function checkReadyHair(s,a,b,goal)
  local n=s.hairChecks or 0
  if s.hairAttempted or n>=#hairOffsets then return end
  local now=P.agora()
  if type(now)~="number" then return end
  s.hairStarted=s.hairStarted or now
  local age=now-s.hairStarted
  if age<0 or age>3 then s.hairChecks=#hairOffsets;return end
  if age<hairOffsets[n+1] then return end
  s.hairChecks=n+1
  hideSayaHair(s,a,b,goal)
 end
 local function releaseSayaHair(s,a,b)
  if not s.hair or not s.hairMesh then return end
  local ha,hm=s.hair,s.hairMesh
  s.hair,s.hairMesh=nil,nil -- one inverse only; do not retry an uncertain setter
  local h,m=exactHair(a,b)
  if ptr(h)==ha and ptr(m)==hm and h:IsVisible()==false then
   h:SetVisibility(true,false)
  end
 end
 local function restore(w,a,b,t)
  local s=state
  if not eq(s,t) then return end
  if ptr(b:GetSkeletalMeshAsset())~=s.introduced then
   pcall(releaseSayaHair,s,a,b);state=nil;return
  end
  s.restoring=true
  if s.requested or s.queued then return end
  local path=fullpath(w);if not path then return end
  s.queued=true
  -- Closure captures just path + record of numbers/strings, NEVER game UObjects.
  local function runRefresh()
   if state~=s or not s.restoring then return end
   s.queued=false
   local ok=pcall(function()
    local ww=StaticFindObject(path);if not valid(ww) then return end
    local v,aa,bb=scope(ww)
    if not v or not eq(s,token(v,aa,bb)) then return end
    if ptr(bb:GetSkeletalMeshAsset())~=s.introduced then
     pcall(releaseSayaHair,s,aa,bb);state=nil;return
    end
    -- Outside any post-hook, against freshly re-resolved, still-live preview only.
    -- No manual revert of materials, no false assumption that native apply is synchronous.
    s.requested=true
    -- Exact fresh widget, actor, body, introduced costume, and stock hair.
    pcall(releaseSayaHair,s,aa,bb)
    pcall(function()v:RequestCaptureMyPlayer()end) -- never retry; throw may follow successful dispatch
   end)
  end
  local scheduled=pcall(ExecuteWithDelay,1,function()pcall(ExecuteInGameThread,runRefresh)end)
  if not scheduled then s.requested=true end -- scheduler failure is not safe to retry
 end
 local function bindEyes(s,a,b,goal)
  if not applyEyes or s.eyeFailed or ptr(b:GetSkeletalMeshAsset())~=s.introduced then return end
  if s.eyeSlot and ptr(b:GetMaterial(s.eyeSlot))==s.eyeMID then return end
  if (s.eyeAttempts or 0)>=3 then return end
  s.eyeAttempts=(s.eyeAttempts or 0)+1
  local ok,mid,slot=applyEyes(a,b,goal,s.sku,"preview")
  if ok then s.eyeMID,s.eyeSlot=mid,slot
  elseif mid=="discard_new_overlay" then s.eyeFailed=true;error("preview eyes rollback") end
 end
 local function post(w)
  local v,a,b,pw=scope(w);if not v then return end
  local t=token(v,a,b)
  if state and not eq(state,t) then state=nil end -- disposed/replaced preview: discard numeric state
  if state and state.restoring then restore(v,a,b,t);return end
  local sku,world=source()
  if not enabled or type(sku)~="string" or not valid(world) or not same(world:GetOwner(),pw) then
   restore(v,a,b,t);blocked=nil;return
  end
  local goal=world:GetSkeletalMeshAsset();local old=b:GetSkeletalMeshAsset()
  if not valid(goal) or not valid(old) or type(ExecuteWithDelay)~="function" or type(ExecuteInGameThread)~="function" or not fullpath(v) then return end
  if state then
   if same(old,goal) and state.sku==sku then
    if not pcall(bindEyes,state,a,b,goal) then restore(v,a,b,t);return end
    if not state.hairAttempted and (state.hairChecks or 0)<#hairOffsets then pcall(checkReadyHair,state,a,b,goal) end
    return
   end
   if ptr(old)~=state.introduced then
    -- Keep the newer native body. If the exact stock hair survived, undo our own visibility only.
    pcall(releaseSayaHair,state,a,b)
    -- Native refresh supersedes the earlier attempt, not a later user-selected SKU.
    blocked=t;blocked.sku=state.sku;state=nil;return
   end
   restore(v,a,b,t);return -- let stock asynchronous apply finish before another selection
  end
  if eq(blocked,t) and blocked.sku==sku then return end
  if same(old,goal) or not same(old:GetSkeleton(),goal:GetSkeleton()) then return end
  local n=world:GetNumMaterials();if math.type(n)~="integer" or n<1 or n>40 then return end
  local mats={};for i=0,n-1 do local m=world:GetMaterial(i)
   if safe(stableMaterial,m)==true then mats[i]=m end -- leave native preview material alone for transient world MIDs
  end
  local s=token(v,a,b);s.sku=sku;s.introduced=ptr(goal);state=s
  blocked=t;blocked.sku=sku -- no repeated writes after partial failure
  local ok=pcall(function()
   -- Reuse the registered UI body and its existing pose. Never add, attach or destroy components.
   b:SetSkeletalMeshAsset(goal);assert(same(b:GetSkeletalMeshAsset(),goal))
   -- Identical asset identity guarantees identical slot indices on source and destination.
   for i=0,n-1 do if mats[i] and not same(b:GetMaterial(i),mats[i]) then
    b:SetMaterial(i,mats[i]);assert(same(b:GetMaterial(i),mats[i]))
   end end
   bindEyes(s,a,b,goal)
  end)
  if ok then pcall(checkReadyHair,s,a,b,goal) else restore(v,a,b,t) end
 end
 local function dispatch(ctx)
  if busy or not (registry.Destruct and registry.UpdateDisplayWait and registry.OnTimer_CaptureScene) then return end
  busy=true;pcall(function()local w=ctx:get();if valid(w) then post(w) end end);busy=false
 end
 local function ended(ctx)
  if busy then return end
  local w=safe(function()return ptr(ctx:get())end)
  if w and state and state.w==w then state=nil end
  if w and blocked and blocked.w==w then blocked=nil end
 end
 local function bind()
  if type(RegisterHook)~="function" then return end
  for _,n in ipairs({"Destruct","UpdateDisplayWait","OnTimer_CaptureScene"}) do
   if not registry[n] then
    local path=widget..":"..n
    if valid(StaticFindObject(path)) then
     local ok,pre,postid=pcall(RegisterHook,path,n=="Destruct" and ended or dispatch)
     if ok and (type(pre)=="number" or type(postid)=="number") then registry[n]=true end
    end
   end
  end
 end
 return {update=function()
  enabled=true
  if not (registry.Destruct and registry.UpdateDisplayWait and registry.OnTimer_CaptureScene) then
   local now=P.agora();if now>=attemptAt then attemptAt=now+1;bind() end
  end
  return false
 end,close=function()enabled=false;return true end}
end
return M
