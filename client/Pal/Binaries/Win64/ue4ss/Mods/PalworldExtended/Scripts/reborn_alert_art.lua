-- Single fixed, cooked art asset. Same safe reflected async brush mechanism as
-- V6 icons, independent holder and path; no edits to V6, no synchronous fallback.
-- Missing art -> native silhouettes, no load-by-string from the network.
local PATH="/Game/Mods/RebornAtlasAlerts/T_RebornAtlasPlatesV3.T_RebornAtlasPlatesV3"
local M={}
function M.new(P)
 local A={}
 local epoch=P.geracao
 local image,texture,submitted,at,done=nil,nil,false,0,false
 local function reset()
   epoch=P.geracao;image,texture,submitted,at,done=nil,nil,false,0,false
 end
 function A.texture()
   if epoch==P.geracao then return texture end
 end
 function A.tick()
   if epoch~=P.geracao then reset() end
   if done or P.carregando or P.noLaco~=true then return end
   if not (P.ui and P.ui.pronto and P.ui.pronto(true)) then return end
   local ok,err=pcall(function()
     if not submitted then
       local _,actor=P.jogadorIP()
       if not P.valid(actor) then return end
       local w=actor:GetWorld()
       if not P.valid(w) then return end
       local sys=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
       local cls=StaticFindObject("/Script/UMG.Image")
       if not P.valid(sys) or not P.valid(cls) then error("native types unavailable") end
       local pkg,obj=PATH:match("^([/%w_]+)%.([%w_]+)$")
       local ref=sys:Conv_SoftObjPathToSoftObjRef({AssetPath={PackageName=FName(pkg),AssetName=FName(obj)}})
       if not ref or sys:Conv_SoftObjectReferenceToString(ref):ToString()~=PATH then error("soft path not confirmed") end
       image=StaticConstructObject(cls,w)
       if not P.valid(image) then error("image construction") end
       local arr=w.ExtraReferencedObjects
       local n=#arr;arr[n+1]=image
       if #arr~=n+1 or not P.valid(arr[n+1]) or arr[n+1]:GetAddress()~=image:GetAddress() then error("image GC pin not confirmed") end
       submitted=true;at=P.agora()
       image:SetBrushFromSoftTexture(ref,false)
     else
       if not P.valid(image) then error("image holder lifetime") end
       local tex=image.Brush.ResourceObject
       if P.valid(tex) and tex:GetFullName()=="Texture2D "..PATH then
         -- Keep only the GC-pinned ready texture (no nested reflected struct).
         texture=tex;done=true;P.log("hud: Atlas alerts art verified")
       elseif P.agora()-at>=12 then
         done=true;P.log("hud: Atlas alerts art unavailable; native silhouettes")
       end
     end
   end)
   if not ok then done=true;texture=nil;P.log("hud: Atlas alerts art disabled: "..tostring(err)) end
 end
 function A.disable() texture=nil;done=true end
 if P.aoNovoMundo then P.aoNovoMundo(reset) end
 return A
end
return M
