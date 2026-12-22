local catalog=require("reborn_look_v2_catalog")
local M={};local path="/Game/Mods/RebornWardrobeLookV2/BP_RebornPublishedLookV2.BP_RebornPublishedLookV2"
function M.make(P)
 local M={}; local cached,retry
 local function addr(x)if P.valid(x)then local a=P.safe(function()return x:GetAddress()end);if a and a~=0 then return a end end end
 local function same(a,b)local x=addr(a);return x~=nil and x==addr(b)end
 -- Only a fixed vocabulary from the callsites below. No identity, paths, counts or arbitrary error text.
 local marked,tries={},0
 function M.mark(code)
  if not marked[code] then marked[code]=true;if type(P.log)=="function" then pcall(P.log,"F10 LookV2 "..code)end end
 end
 local expected=path.."_C"
 local function exact(cls)return addr(cls) and P.safe(function()return cls:GetFullName()end)=="BlueprintGeneratedClass "..expected end
 -- Only literal internal allowlisted paths call this routine. UE4SS v4 LuaUObject.cpp:349
 -- takes UFunction returns via GetNonTrivialLocal: the FSoftObjectPath is not a retained borrowed property.
 -- Use the same typed game chain as local skin_asa, and never cache a temporary struct/pointer.
 local function direct(expected)
  local k=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
  if not addr(k) then return end
  -- UE5.1 KismetSystemLibrary.h uses the shortened spelling; use it only if the runtime exposes
  -- that UFunction and not the current project's long spelling. Only one blocking load per attempt.
  local prefix="/Script/Engine.KismetSystemLibrary:"
  if addr(StaticFindObject(prefix.."Conv_SoftObjectPathToSoftObjectReference")) then
   return k:LoadAsset_Blocking(k:Conv_SoftObjectPathToSoftObjectReference(k:MakeSoftObjectPath(expected)))
  elseif addr(StaticFindObject(prefix.."Conv_SoftObjPathToSoftObjRef")) then
   return k:LoadAsset_Blocking(k:Conv_SoftObjPathToSoftObjRef(k:MakeSoftObjectPath(expected)))
  end
  M.mark("soft_converter_missing")
 end
 function M.loadMesh(path)
  if type(path)~="string" or not path:match("^/Game/Pal/Model/Character/NPC/Boss/[%w_/]+%.[%w_]+$") then return end
  local ok,obj=pcall(direct,path)
  if ok and addr(obj) and P.safe(function()return obj:GetFullName()end)=="SkeletalMesh "..path then M.mark("observer_cold_loaded");return obj end
  M.mark("observer_cold_unavailable")
 end
 function M.class()
  if P.valid(cached)then return cached end
  local t=os.time();if retry and t<retry then return end;retry=t+10
  local cls=P.safe(function()return StaticFindObject(expected)end)
  if exact(cls)then cached=cls;M.mark("class_resident");return cls end
  if tries>=2 then return end;tries=tries+1
  local ok,loaded=pcall(direct,expected)
  if ok and exact(loaded)then cached=loaded;M.mark("class_loaded_direct");return loaded end
  M.mark(ok and "class_no_exact_export" or "class_direct_unavailable")
 end
 function M.find(p,allowCreate)
  local cls=M.class();if not addr(cls) then return end
  local function read()
   local l=P.safe(function()return p:K2_GetComponentsByClass(cls)end)
   local n=l and P.safe(function()return #l end)
   if n~=1 then return nil,n end
   local c=P.safe(function()return l[1]:get()end) or P.safe(function()return l[1]end)
   if not same(cls,P.safe(function()return c:GetClass()end)) or not same(p,P.safe(function()return c:GetOwner()end)) or P.safe(function()return c.bReplicates end)~=true then return end
   return c,1
  end
  local c,n=read();if c then M.mark("component_found");return c end;if n~=0 or not allowCreate then if allowCreate then M.mark("component_read_unavailable")end;return end
  local made=P.safe(function()return p:AddComponentByClass(cls,false,{Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}},false)end)
  if not same(cls,P.safe(function()return made:GetClass()end)) or not same(p,P.safe(function()return made:GetOwner()end)) then M.mark("component_create_failed");return end
  if P.safe(function()return made.bReplicates end)~=true then pcall(function()made:SetIsReplicated(true)end)end
  c=read();if same(c,made) then M.mark("component_created");return c end;M.mark("component_not_replicated")
  pcall(function()made:K2_DestroyComponent(made)end)
 end
 function M.live(p,expectedIP)
  local cc=P.safe(function()return p:GetCharacterParameterComponent()end)
  if not addr(cc) or not same(p,P.safe(function()return cc:GetOwner()end)) then return false end
  if expectedIP and not same(expectedIP,P.safe(function()return cc.IndividualParameter end)) then return false end
  return P.safe(function()return cc:IsDead()end)==false and P.safe(function()return cc:IsDying()end)==false
 end
 M.a=addr;M.eq=same
 return M
end
M.catalog=catalog
return M
