-- Local preview only. Inert until a verified inventory widget/capture resolver
-- supplies the exact UI-owned preview mesh and capture membership operations.
local M={}
local function try(f,...)
 local ok,v=pcall(f,...);if ok then return v end
end
function M.make(P,A)
 if type(A)~="table" or A.verifiedInventoryPreview~=true
  or type(A.resolve)~="function" or type(A.addToExactCapture)~="function"
  or type(A.removeFromExactCapture)~="function" or type(A.resolveAsset)~="function"
  or type(A.ownsSelection)~="function" then return end
 local current
 local function valid(o)return try(P.valid,o)==true end
 local function addr(o)
  if valid(o) then local n=try(function()return o:GetAddress()end); if type(n)=="number" and n~=0 then return n end end
 end
 local function same(a,b)local n=addr(a);return n and n==addr(b) end
 local function refresh(o)
  -- Do not redraw other views or continuously updating captures. Target/owner must still match.
  try(function()if valid(o.capture) and valid(o.texture) and same(o.capture.TextureTarget,o.texture)
    and valid(o.renderer) and same(o.capture:GetOwner(),o.renderer) and valid(o.widget) and o.widget:IsVisible() and valid(o.actor) and same(o.base:GetOwner(),o.actor) and o.capture.bCaptureEveryFrame==false then
    o.capture:CaptureScene()
   end end)
 end
 local function clear()
  local s=current;if not s then return true end
  local good=true
  if valid(s.component) then
   if s.captureAdded and try(A.removeFromExactCapture,s.scope,s.component)~=true then good=false
   else s.captureAdded=false end
  else s.captureAdded=false end
  for i=#s.hidden,1,-1 do
   local c=s.hidden[i]
   if not valid(c) or try(function()c:SetVisibility(true,false);return c:IsVisible()==true end) then
    table.remove(s.hidden,i)
   else good=false end
  end
  if valid(s.component) then
   if not try(function()s.component:SetVisibility(false,false);s.component:K2_DestroyComponent(s.component);return true end) then good=false end
  end
  if good then current=nil;refresh(s.scope) end
  return good
 end
 local function coherent(o)
  if type(o)~="table" or try(A.sameOpenPreview,o)~=true or not valid(o.widget) or not valid(o.actor)
    or not valid(o.base) or type(o.originals)~="table" or #o.originals<1 or #o.originals>12 then return false end
  local _,pawn=P.jogadorIP()
  local pc=P.controle()
  if not valid(pawn) or not valid(pc) or same(o.actor,pawn) or not same(o.widget:GetOwningPlayer(),pc)
      or not same(o.base:GetOwner(),o.actor) then return false end
  local seen,base={},false
  for _,c in ipairs(o.originals) do
   local ad=addr(c)
   if not ad or seen[ad] or not same(c:GetOwner(),o.actor) or type(c:IsVisible())~="boolean" then return false end
   seen[ad]=true;base=base or same(c,o.base)==true
  end
  return base
 end
 local function render(id)
  if not id or try(A.ownsSelection,id)~=true then return clear() end
  local o=try(A.resolve)
  if try(coherent,o)~=true then return clear() end
  if current and current.id==id and same(current.scope.actor,o.actor) and same(current.scope.base,o.base)
      and same(current.scope.widget,o.widget) and valid(current.component) and try(A.sameOriginalSet,current.scope,o)==true then return true end
  if not clear() then return false end
  local cls=StaticFindObject("/Script/Engine.SkeletalMeshComponent")
  local asset=try(A.resolveAsset,id)
  if not valid(cls) or not valid(asset) or try(coherent,o)~=true then return false end
  local s={scope=o,id=id,hidden={}};current=s
  local ok=pcall(function()
   s.component=o.actor:AddComponentByClass(cls,true,{Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},
     Scale3D={X=1,Y=1,Z=1}},false)
   assert(addr(s.component) and same(s.component:GetOwner(),o.actor))
   s.component:SetVisibility(false,false)
   s.component:SetCollisionEnabled(0)
   s.component:SetGenerateOverlapEvents(false)
   assert(s.component:K2_AttachToComponent(o.base,FName("None"),0,0,0,false)~=false)
   s.component:SetSkeletalMeshAsset(asset)
   assert(same(s.component:GetSkeletalMeshAsset(),asset))
   if A.initEyes then pcall(A.initEyes,s.component) end
   s.component:SetLeaderPoseComponent(o.base,true,false)
   assert(try(coherent,o)==true)
   -- The adapter must be exact and undo-safe even on rejected partial add.
   s.captureAdded=true
   assert(A.addToExactCapture(o,s.component)==true)
   s.component:SetVisibility(true,false)
   assert(s.component:IsVisible())
   for _,c in ipairs(o.originals) do
    if c:IsVisible()==true then
     s.hidden[#s.hidden+1]=c
     c:SetVisibility(false,false)
     assert(c:IsVisible()==false)
    end
   end
  end)
  if not ok then clear();return false end
  refresh(o)
  return true
 end
 return {update=function(id)
   local ok,result=pcall(render,id)
   if not ok then clear();return false end
   return result
  end,close=clear}
end
return M
