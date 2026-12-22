local catalog=require("reborn_look_v2_catalog")
local M={};local path="/Game/Mods/RebornWardrobeLookV2/BP_RebornPublishedLookV2.BP_RebornPublishedLookV2"
function M.make(P)
 local M={}; local cached,retry
 local function addr(x)if P.valid(x)then local a=P.safe(function()return x:GetAddress()end);if a and a~=0 then return a end end end
 local function same(a,b)local x=addr(a);return x~=nil and x==addr(b)end
 function M.class()
  if P.valid(cached)then return cached end
  local t=os.time();if retry and t<retry then return end;retry=t+10
  local cls=P.safe(function()return StaticFindObject(path.."_C")end)
  if not addr(cls) and type(LoadAsset)=="function" then pcall(LoadAsset,path);cls=P.safe(function()return StaticFindObject(path.."_C")end)end
  if addr(cls) and P.safe(function()return cls:GetFullName()end)=="BlueprintGeneratedClass "..path.."_C" then cached=cls;return cls end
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
  local c,n=read();if c or n~=0 or not allowCreate then return c end
  local made=P.safe(function()return p:AddComponentByClass(cls,false,{Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}},false)end)
  if not same(cls,P.safe(function()return made:GetClass()end)) or not same(p,P.safe(function()return made:GetOwner()end)) then return end
  if P.safe(function()return made.bReplicates end)~=true then pcall(function()made:SetIsReplicated(true)end)end
  c=read();if same(c,made) then return c end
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
