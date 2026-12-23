-- Only for freshly created, hidden world/observer presentation components on the game thread.
-- V4.1: only the owned local source may lease its visibility tick policy; never enable a disabled component tick.
local M={}
local PKG="/Game/Mods/RebornEyePose/ABP_RebornEyePose"
local CLS=PKG..".ABP_RebornEyePose_C"
local SK="Skeleton /Game/Pal/Model/Character/Skeleton/Human/SK_PalHuman_Skeleton.SK_PalHuman_Skeleton"
-- V4.2 canonical package.object keys are complete UE FNames, case-insensitive, never suffix/SKU.
-- Source: verified raw skeletal mesh header/export pairs, parent-head space, no current-pose vectors.
local profiles={
 {{X=5.960132122039795,Y=8.144819259643555,Z=-4.095213890075684},{X=5.9598612785339355,Y=8.14481258392334,Z=4.0951762199401855}},
 {{X=6.927000045776367,Y=7.795874118804932,Z=-3.9131858348846436},{X=6.926945209503174,Y=7.795872211456299,Z=3.913144111633301}},
 {{X=5.3959503173828125,Y=6.165761470794678,Z=-3.9326400756835938},{X=5.3959574699401855,Y=6.165724277496338,Z=3.932563543319702}},
 {{X=4.928672790527344,Y=6.220473289489746,Z=-3.569769859313965},{X=4.928692817687988,Y=6.220452308654785,Z=3.569666624069214}},
 {{X=5.671314239501953,Y=5.123539447784424,Z=-4.050142765045166},{X=5.671303749084473,Y=5.12354040145874,Z=4.050111293792725}},
 {{X=5.830708026885986,Y=8.578425407409668,Z=-4.374398708343506},{X=5.8307318687438965,Y=8.578426361083984,Z=4.374271869659424}},
 {{X=5.899259567260742,Y=5.599283695220947,Z=-3.246544122695923},{X=5.89967679977417,Y=5.5992937088012695,Z=3.2465157508850098}},
 {{X=4.498598098754883,Y=5.065356254577637,Z=-3.226151466369629},{X=4.498215675354004,Y=5.065347671508789,Z=3.226128578186035}},
}
local byAsset={
 ["skeletalmesh /game/pal/model/character/npc/boss/desertboss/sk_npc_desertboss001.sk_npc_desertboss001"]={1,39,48,49},
 ["skeletalmesh /game/pal/model/character/npc/boss/desertboss/sk_npc_desertgold001.sk_npc_desertgold001"]={1,39,48,49},
 ["skeletalmesh /game/pal/model/character/npc/boss/desertboss/sk_npc_desertsilv001.sk_npc_desertsilv001"]={1,39,48,49},
 ["skeletalmesh /game/pal/model/character/npc/boss/desertboss/sk_npc_desertvara001.sk_npc_desertvara001"]={1,39,48,49},
 ["skeletalmesh /game/pal/model/character/npc/boss/desertboss/sk_npc_desertvarb001.sk_npc_desertvarb001"]={1,39,48,49},
 ["skeletalmesh /game/pal/model/character/npc/boss/electricboss/sk_npc_electricboss001.sk_npc_electricboss001"]={2,28,37,38},
 ["skeletalmesh /game/pal/model/character/npc/boss/electricboss/sk_npc_electricgold001.sk_npc_electricgold001"]={2,28,37,38},
 ["skeletalmesh /game/pal/model/character/npc/boss/electricboss/sk_npc_electricsilv001.sk_npc_electricsilv001"]={2,28,37,38},
 ["skeletalmesh /game/pal/model/character/npc/boss/electricboss/sk_npc_electricvara001.sk_npc_electricvara001"]={2,28,37,38},
 ["skeletalmesh /game/pal/model/character/npc/boss/electricboss/sk_npc_electricvarb001.sk_npc_electricvarb001"]={2,28,37,38},
 ["skeletalmesh /game/pal/model/character/npc/boss/forestboss/sk_npc_forestboss001.sk_npc_forestboss001"]={3,6,22,21},
 ["skeletalmesh /game/pal/model/character/npc/boss/forestboss/sk_npc_forestgold001.sk_npc_forestgold001"]={3,6,22,21},
 ["skeletalmesh /game/pal/model/character/npc/boss/forestboss/sk_npc_forestsilv001.sk_npc_forestsilv001"]={3,6,22,21},
 ["skeletalmesh /game/pal/model/character/npc/boss/forestboss/sk_npc_forestvara001.sk_npc_forestvara001"]={3,6,22,21},
 ["skeletalmesh /game/pal/model/character/npc/boss/forestboss/sk_npc_forestvarb001.sk_npc_forestvarb001"]={3,6,22,21},
 ["skeletalmesh /game/pal/model/character/npc/boss/grassboss/sk_npc_outfit_grassboss001/sk_npc_outfit_grassboss001_all.sk_npc_outfit_grassboss001_all"]={4,83,84,85},
 ["skeletalmesh /game/pal/model/character/npc/boss/grassboss/sk_npc_outfit_grassgold001/sk_npc_outfit_grassgold001_all.sk_npc_outfit_grassgold001_all"]={4,83,84,85},
 ["skeletalmesh /game/pal/model/character/npc/boss/grassboss/sk_npc_outfit_grasssilv001/sk_npc_outfit_grasssilv001_all.sk_npc_outfit_grasssilv001_all"]={4,83,84,85},
 ["skeletalmesh /game/pal/model/character/npc/boss/grassboss/sk_npc_outfit_grassvara001/sk_npc_outfit_grassvara001_all.sk_npc_outfit_grassvara001_all"]={4,83,84,85},
 ["skeletalmesh /game/pal/model/character/npc/boss/grassboss/sk_npc_outfit_grassvarb001/sk_npc_outfit_grassvarb001_all.sk_npc_outfit_grassvarb001_all"]={4,83,84,85},
 ["skeletalmesh /game/pal/model/character/npc/boss/sakurajimaboss/sk_npc_sakurajimaboss001.sk_npc_sakurajimaboss001"]={5,124,125,126},
 ["skeletalmesh /game/pal/model/character/npc/boss/sakurajimaboss/sk_npc_sakurajimagold001.sk_npc_sakurajimagold001"]={5,124,125,126},
 ["skeletalmesh /game/pal/model/character/npc/boss/sakurajimaboss/sk_npc_sakurajimasilv001.sk_npc_sakurajimasilv001"]={5,124,125,126},
 ["skeletalmesh /game/pal/model/character/npc/boss/sakurajimaboss/sk_npc_sakurajimavara001.sk_npc_sakurajimavara001"]={5,124,125,126},
 ["skeletalmesh /game/pal/model/character/npc/boss/sakurajimaboss/sk_npc_sakurajimavarb001.sk_npc_sakurajimavarb001"]={5,124,125,126},
 ["skeletalmesh /game/pal/model/character/npc/boss/snowboss/sk_npc_snowboss001.sk_npc_snowboss001"]={6,28,29,30},
 ["skeletalmesh /game/pal/model/character/npc/boss/snowboss/sk_npc_snowgold001.sk_npc_snowgold001"]={6,28,29,30},
 ["skeletalmesh /game/pal/model/character/npc/boss/snowboss/sk_npc_snowsilv001.sk_npc_snowsilv001"]={6,28,29,30},
 ["skeletalmesh /game/pal/model/character/npc/boss/snowboss/sk_npc_snowvara001.sk_npc_snowvara001"]={6,28,29,30},
 ["skeletalmesh /game/pal/model/character/npc/boss/snowboss/sk_npc_snowvarb001.sk_npc_snowvarb001"]={6,28,29,30},
 ["skeletalmesh /game/pal/model/character/npc/boss/sorajimaboss/sk_npc_sorajimaboss001.sk_npc_sorajimaboss001"]={7,6,7,8},
 ["skeletalmesh /game/pal/model/character/npc/boss/sorajimaboss/sk_npc_sorajimagold001.sk_npc_sorajimagold001"]={7,6,7,8},
 ["skeletalmesh /game/pal/model/character/npc/boss/sorajimaboss/sk_npc_sorajimasilv001.sk_npc_sorajimasilv001"]={7,6,7,8},
 ["skeletalmesh /game/pal/model/character/npc/boss/sorajimaboss/sk_npc_sorajimavara001.sk_npc_sorajimavara001"]={7,6,7,8},
 ["skeletalmesh /game/pal/model/character/npc/boss/sorajimaboss/sk_npc_sorajimavarb001.sk_npc_sorajimavarb001"]={7,6,7,8},
 ["skeletalmesh /game/pal/model/character/npc/boss/worldtreeboss/sk_npc_worldtreeboss001.sk_npc_worldtreeboss001"]={8,53,79,80},
 ["skeletalmesh /game/pal/model/character/npc/boss/worldtreeboss/sk_npc_worldtreegold001.sk_npc_worldtreegold001"]={8,53,79,80},
 ["skeletalmesh /game/pal/model/character/npc/boss/worldtreeboss/sk_npc_worldtreesilv001.sk_npc_worldtreesilv001"]={8,53,79,80},
 ["skeletalmesh /game/pal/model/character/npc/boss/worldtreeboss/sk_npc_worldtreevara001.sk_npc_worldtreevara001"]={8,53,79,80},
 ["skeletalmesh /game/pal/model/character/npc/boss/worldtreeboss/sk_npc_worldtreevarb001.sk_npc_worldtreevarb001"]={8,53,79,80},
}
local coldWorld
local function addr(P,o)
 if not P.valid(o) then return nil end
 local a=o:GetAddress(); return type(a)=="number" and a~=0 and a or nil
end
-- The original local channel remains exclusive. Observer channels below are separate and bounded.
-- Weak lifetime is determined by the live source's owner + full names + world; never use an address alone.
local hotSafe
local function coldUpdatesOnly()
 if hotSafe~=nil then return hotSafe end
 hotSafe=false
 local f=io.open("ue4ss/UE4SS-settings.ini","rb");if not f then return false end
 local text=f:read(262144) or "";f:close()
 local seen,section={},nil
 for line in (text.."\n"):gmatch("([^\n]*)\n") do
  local h=line:match("^%s*%[([^%]]+)%]%s*$")
  if h then section=h end
  if section=="Hooks" then local mv=line:match("^%s*HookLoadMap%s*=%s*(%d+)%s*$"); if mv then if seen.map~=nil then return false end;seen.map=mv end end
  if section=="General" then
   local k,v=line:match("^%s*([%w_]+)%s*=%s*(%d+)%s*$")
   if k=="EnableHotReloadSystem" or k=="EnableAutoReloadingLuaMods" then
    if seen[k]~=nil then return false end;seen[k]=v
   end
  end
 end
 hotSafe=seen.EnableHotReloadSystem=="0" and seen.EnableAutoReloadingLuaMods=="0" and seen.map=="1";return hotSafe
end
local function policy(b)
 local ok,n=pcall(function()return b.VisibilityBasedAnimTickOption end)
 if not ok then return nil,"policy-read-error" end
 if type(n)~="number" or n~=math.floor(n) or n<0 or n>3 then return nil,"policy-unsupported:"..type(n) end
 return n
end
local function note(P,s)if type(P.log)=="function" then pcall(P.log,"F10 EyePoseV41 "..s)end end
local function sig(P,p,b)
 if not addr(P,p) or not addr(P,b) or addr(P,b:GetOwner())~=addr(P,p) then return nil end
 local w=p:GetWorld();if not addr(P,w) or addr(P,b:GetWorld())~=addr(P,w) then return nil end
 local names={p:GetFullName(),b:GetFullName(),w:GetFullName()}
 for _,n in ipairs(names) do if type(n)~="string" or n=="" then return nil end end
 return table.concat({addr(P,w),addr(P,p),addr(P,b),names[1],names[2],names[3]},"|")
end
local function own(P,p,b)
 local ok,val=pcall(function()
  local _,me=P.jogadorIP()
  return addr(P,me)==addr(P,p) and addr(P,p.Mesh)==addr(P,b) and p:IsLocallyControlled()==true
 end)
 return ok and val
end
-- Restoration uses compare-and-set: never replay old policy over the game's new value.
-- No ownership/pose data is written to the actor. On failure keep the one-lease lock.
local function weakSource(P,b)
 -- MakeHitResult is a pure stock STRUCT constructor, not a trace or hit dispatch.
 -- Its Component is TWeakObjectPtr<UPrimitiveComponent>; UE4SS copies its serial-bearing
 -- value into Lua. Get() must return the same live component before we write anything.
 local k=StaticFindObject("/Script/Engine.Default__GameplayStatics")
 if not P.valid(k) then return nil end
 local z={X=0,Y=0,Z=0};local nn=FName("None")
 local box=k:MakeHitResult(false,false,0,0,z,z,z,z,nil,nil,b,nn,nn,-1,0,-1,z,z)
 local ref=box and box.Component
 if not ref or addr(P,ref:Get())~=addr(P,b) then return nil end
 return ref
end
-- Only on the observer client, for the exact replicated player's source component.
-- Distances are Unreal centimetres. Acquisition at 25m, release at 32m avoids edge churn.
local function nearbyPeer(P,p,b,r)
 local ok,yes=pcall(function()
  if P.carregando or not P.servcmd or P.servcmd.autoridade()~=false then return false end
  local _,me=P.jogadorIP()
  if not addr(P,me) or addr(P,me)==addr(P,p) or me:IsLocallyControlled()~=true or
   p:IsLocallyControlled()~=false or p:GetLocalRole()~=1 or addr(P,p.Mesh)~=addr(P,b) or
   addr(P,b:GetOwner())~=addr(P,p) or not addr(P,p:GetWorld()) or addr(P,me:GetWorld())~=addr(P,p:GetWorld()) then return false end
  local x,y=me:K2_GetActorLocation(),p:K2_GetActorLocation()
  local dx,dy,dz=x.X-y.X,x.Y-y.Y,x.Z-y.Z;local d=dx*dx+dy*dy+dz*dz
  return d>=0 and d<=r*r
 end)
 return ok and yes==true
end
local travelHook,travelSlots,nextChannel=nil,{},0
local function hookTravel(close,id)
 if travelHook==nil then travelHook=type(RegisterLoadMapPreHook)=="function" and pcall(RegisterLoadMapPreHook,function()
  for i=1,nextChannel do local f=travelSlots[i];if f then pcall(f) end end
 end) end
 if travelHook then travelSlots[id]=close end
 return travelHook
end
local function newLeaseChannel(peer)
 nextChannel=nextChannel+1;local channelId=nextChannel
 local held,block
 local function permitted(P,p,b,r)
  if peer then return nearbyPeer(P,p,b,r) end
  return own(P,p,b)
 end
local function finish(h,reason,mayRetry)
 if not h or held~=h then return true end
 local ok,result=pcall(function()
  local P,p,b=h.P,h.p,h.b
  local live=h.weak:Get()
  if not P.valid(live) then return "gone" end
  if addr(P,live)~=h.ba then return "identity-changed" end
  -- The serial-bearing weak ref, not the name/address, identifies this exact instance
  -- across a seamless travel/rename. Do not write to a genuinely reparented object.
  if not P.valid(p) or addr(P,live:GetOwner())~=h.pa then return "owner-changed" end
  b=live
  local now,err=policy(b);if now==nil then return "pending:"..err end
  if now~=0 then if now~=h.old then block=h.sig end;return "preserved:"..now end
  b.VisibilityBasedAnimTickOption=h.old
  local actual=policy(b)
  if actual~=h.old then return "pending:write" end
  return "restored:"..h.old
 end)
 if not ok then result="pending:exception" end
 if result:sub(1,8)=="pending:" then
  note(h.P,"source-restore-unconfirmed "..reason.." "..result)
  if mayRetry and type(ExecuteInGameThreadWithDelay)=="function" then
   pcall(ExecuteInGameThreadWithDelay,150,function()finish(h,"bounded-retry",false)end)
  end
  return false
 end
 held=nil;note(h.P,"source-release "..reason.." "..result);return true
end
local function ensureTravel()return hookTravel(function()if held then finish(held,'map-pre',true) end end,channelId)end
local function take(P,p,b,old)
 if old==0 then return nil,"native" end
 if held then return nil,"source-lease-busy" end
 local key=sig(P,p,b)
 if not key then return nil,"source-identity" end
 if key==block then return nil,"source-policy-controlled-externally" end
 if not permitted(P,p,b,2500) or not coldUpdatesOnly() then return nil,"source-lease-not-permitted" end
 if b:IsComponentTickEnabled()~=true or policy(b)~=old then return nil,"source-changed" end
 if not ensureTravel() then return nil,"source-travel-hook-unavailable" end
 local made,weak=pcall(weakSource,P,b);if not made or not weak then return nil,"source-weak-unavailable" end
 local h={P=P,p=p,b=b,ba=addr(P,b),pa=addr(P,p),weak=weak,old=old,sig=key};held=h
 local ok=pcall(function()b.VisibilityBasedAnimTickOption=0 end)
 if not ok or policy(b)~=0 then finish(h,"acquire-failed",true);return nil,"source-write-unconfirmed" end
 note(P,"source-acquired "..old.."->0")
 function h.release(reason)return finish(h,reason,true)end
 function h.live()
  local ok,good=pcall(function()
   return held==h and addr(P,h.weak:Get())==h.ba and sig(P,p,b)==key and permitted(P,p,b,3200) and b:IsComponentTickEnabled()==true and policy(b)==0
  end)
  if not ok or not good then
   -- Distance/visibility can change normally. Never reacquire over an external policy change.
   if not peer or policy(b)~=0 then block=key end
   return false
  end
  return true
 end
 return h,(peer and "peer-leased:" or "leased:")..old.."->0"
end

return {take=take,free=function()return held==nil end,blocked=function(k)return k==block end}
end
local localChannel=newLeaseChannel(false)
local peerChannels={newLeaseChannel(true),newLeaseChannel(true),newLeaseChannel(true),newLeaseChannel(true)}
local function peerChannel(P,p,b)
 if not nearbyPeer(P,p,b,2500) then return nil end
 local k=sig(P,p,b);if not k then return nil end
 local free
 for _,ch in ipairs(peerChannels)do
  if ch.blocked(k) then return nil end
  if not free and ch.free() then free=ch end
 end
 return free
end
-- Consulted on normal existing observer reconciliation only for a deferred target.
function M.canRetryPeer(P,p,b)
 return b:IsComponentTickEnabled()==true and (policy(b)==0 or peerChannel(P,p,b)~=nil)
end

-- Only this packaged generated anim class may be loaded. No SKU or per-user path.
-- Caller is the existing synchronous world/observer setup on the game thread.
local coldReason
local function clsFor(P,world)
 local function exact(x)
  local ok,valid=pcall(function()return addr(P,x) and x:GetFullName()=="AnimBlueprintGeneratedClass "..CLS end)
  return ok and valid
 end
 local function find(name)local ok,x=pcall(StaticFindObject,name);if ok then return x end end
 local function present(x)local ok,a=pcall(addr,P,x);return ok and a~=nil end
 local resident=find(CLS)
 if present(resident) then
  if exact(resident) then return resident,"resident" end
  return nil,"resident-type-mismatch"
 end
 if coldWorld==world then return nil,"already-attempted:"..(coldReason or "in-progress") end
 coldWorld=world;coldReason="in-progress"
 local function fail(s)coldReason=s;return nil,s end
 local k=find("/Script/Engine.Default__KismetSystemLibrary")
 if not present(k) then return fail("kismet-unavailable") end
 local function run(fn)local ok,v=pcall(fn);if ok then return v end end
 -- Unlike UE4SS registry LoadAsset(package), these stock UFunctions accept a path
 -- to a generated class in a mounted package with no asset-registry entry.
 local sc=run(function()return k:MakeSoftClassPath(CLS)end)
 local sr=sc and run(function()return k:Conv_SoftClassPathToSoftClassRef(sc)end)
 local function result(x,route)
  if present(x) then
   if exact(x) then coldReason=nil;return x,route end
   return fail(route.."-type-mismatch")
  end
  local q=find(CLS)
  if exact(q) then coldReason=nil;return q,route.."-resident" end
  return nil
 end
 local why=not sc and "class-path" or "class-converter"
 if sr then
  local x=run(function()return k:LoadClassAsset_Blocking(sr)end)
  local c,route=result(x,"soft-class");if c or route then return c,route end
  why="class-load"
 end
 -- The typed UObject route addresses the exact same generated UClass, not its
 -- parent package or the uncooked editor Blueprint. No observer/source tick change.
 local op=run(function()return k:MakeSoftObjectPath(CLS)end)
 if not op then return fail(why.."/object-path")end
 local ref=run(function()return k:Conv_SoftObjPathToSoftObjRef(op)end)
 if not ref then ref=run(function()return k:Conv_SoftObjectPathToSoftObjectReference(op)end) end
 if not ref then return fail(why.."/object-converter")end
 local x=run(function()return k:LoadAsset_Blocking(ref)end)
 local c,route=result(x,"soft-object");if c or route then return c,route end
 return fail(why.."/object-load")
end

local function xyz(v)
 if not v then return nil end
 local a,b,c=v.X,v.Y,v.Z
 if type(a)~="number" or type(b)~="number" or type(c)~="number" then return nil end
 local s=a*a+b*b+c*c
 -- Finite, nonzero and conservatively within the validated ranges of the 40 allow-listed meshes.
 if not(s>1 and s<400) then return nil end
 return {X=a,Y=b,Z=c}
end
local function eq(v,p)
 return v and math.abs(v.X-p.X)<0.00001 and math.abs(v.Y-p.Y)<0.00001 and math.abs(v.Z-p.Z)<0.00001
end
-- Only during creation of the hidden cosmetic. No frame polling or UFunction writes here.
local function nameOf(x)
 if type(x)=="string" then return x:lower() end
 if x==nil then return nil end
 local ok,s=pcall(function()return x:ToString()end)
 if ok and type(s)=="string" then return s:lower() end
end
local function readName(f)
 local ok,x=pcall(f);if not ok then return nil end
 return nameOf(x)
end
local function readNative(c,i)
 -- A genuine coordinate which contradicts the baked asset is never treated as missing.
 -- Try the alternate reflected transform only when the direct return is unreadable.
 local function decode(f)
  local ok,x=pcall(f);if not ok or x==nil then return nil end
  local parsed,v=pcall(xyz,x);if parsed and v then return v end
  local numeric,a,b,d=pcall(function()return x.X,x.Y,x.Z end)
  if numeric and type(a)=="number" and type(b)=="number" and type(d)=="number" then return false end
  return nil
 end
 local pos=decode(function()return c:GetRefPosePosition(i)end)
 if pos~=nil then return pos,'pos' end
 local alt=decode(function()return c:GetRefPoseTransform(i).Translation end)
 if alt~=nil then return alt,'transform' end
 return nil,'asset'
end
local function resolve(c,mesh)
 local name=mesh:GetFullName()
 local row=type(name)=="string" and byAsset[name:lower()] or nil
 if not row then return nil,nil,"unknown-mesh-asset:"..(type(name)=="string" and name:sub(1,200) or type(name)) end
 local hf,lf,rf=FName("head"),FName("eyes_l"),FName("eyes_r")
 local function checkIndex(n,expected)
  local ok,i=pcall(function()return c:GetBoneIndex(n)end)
  return ok and type(i)=="number" and i==expected,ok and (type(i)=="number" and tostring(i) or type(i)) or "read-error"
 end
 local ok2,actual2=checkIndex(hf,row[2]);if not ok2 then return nil,nil,"index-head:"..actual2.."/"..row[2] end
 local ok3,actual3=checkIndex(lf,row[3]);if not ok3 then return nil,nil,"index-left:"..actual3.."/"..row[3] end
 local ok4,actual4=checkIndex(rf,row[4]);if not ok4 then return nil,nil,"index-right:"..actual4.."/"..row[4] end
 local topology="parents"
 for j=1,2 do
  local parent=readName(function()return c:GetParentBone(j==1 and lf or rf)end)
  if parent~=nil and parent~="head" then return nil,nil,"wrong-parent:"..j..":"..parent:sub(1,64) end
  if not parent then
   -- Independent reverse-name proof when a live parent read is not exposed;
   -- exact parent relationships already verified in these exact cooked assets.
   local back=readName(function()return c:GetBoneName(row[j+2])end)
   if back~=(j==1 and "eyes_l" or "eyes_r") then return nil,nil,"parent-and-name-unconfirmed:"..j end
   topology="indices+names"
  end
 end
 local function display(v)
  return type(v)=="table" and ("%.4f,%.4f,%.4f"):format(v.X,v.Y,v.Z) or "invalid-vector"
 end
 local p=profiles[row[1]];local l,r=p[1],p[2]
 local lv,lmode=readNative(c,row[3]);local rv,rmode=readNative(c,row[4])
 if lv~=nil and not eq(lv,l) then return nil,nil,"native-ref-mismatch:left:"..lmode..":"..display(lv).."/"..display(l) end
 if rv~=nil and not eq(rv,r) then return nil,nil,"native-ref-mismatch:right:"..rmode..":"..display(rv).."/"..display(r) end
 -- Separate fresh copies for the two AnimInstance properties; no mutable table is shared.
 return {X=l.X,Y=l.Y,Z=l.Z},{X=r.X,Y=r.Y,Z=r.Z},topology..":"..lmode.."/"..rmode
end

-- First return is success. Second signals candidate component may have been modified:
-- discard and recreate just that new hidden component before using stock Leader Pose.
function M.try(P,p,b,c,mesh,localPermit)
 local touched=false
 local h
 local status="native"
 local refStatus,classStatus
 local channel=localChannel
 local why="identity/hidden"
 local ok,ready=pcall(function()
  local bp,cp,pa,ma=addr(P,b),addr(P,c),addr(P,p),addr(P,mesh)
  if not bp or not cp or not pa or not ma or bp==cp or
   addr(P,c:GetOwner())~=pa or addr(P,b:GetOwner())~=pa or
   addr(P,p.Mesh)~=bp or addr(P,c:GetAttachParent())~=bp or
   addr(P,c:GetSkeletalMeshAsset())~=ma or c:IsVisible()~=false then return false end
  why="source-enabled-read-error"
  local readEnabled,enabled=pcall(function()return b:IsComponentTickEnabled()end)
  local source,err=policy(b)
  if not readEnabled or type(enabled)~="boolean" then why="source-enabled-unknown:"..type(enabled)..";policy="..tostring(source or err);return false end
  if not enabled then why="source-disabled;policy="..tostring(source or err);return false end
  if source==nil then why=err..";enabled=true";return false end
  if source~=0 then
   if localPermit=="observer-confirmed" then
    channel=peerChannel(P,p,b)
    if not channel then why="peer-deferred";return false end
   elseif localPermit~=true or not own(P,p,b) then why="source-policy="..source..";read-only";return false end
  end
  if source~=0 and not coldUpdatesOnly() then why="source-policy="..source..";cold-only-unconfirmed";return false end
  why="skeleton/sourceAnim"
  local t=mesh:GetSkeleton();local parentMesh=b:GetSkeletalMeshAsset()
  if not addr(P,t) or t:GetFullName()~=SK or not addr(P,parentMesh) or
   addr(P,parentMesh:GetSkeleton())~=addr(P,t) or not addr(P,b:GetAnimInstance()) then return false end
  why="world"
  local w=addr(P,p:GetWorld());if not w then return false end
  why="v42:mesh-lookup"
  local l,r,sourceEvidence=resolve(c,mesh)
  if not l or not r then why="v42:"..tostring(sourceEvidence);return false end
  refStatus=sourceEvidence
  why="class-unavailable"
  local k,route=clsFor(P,w);if not k then why="class-unavailable;v43:"..tostring(route);return false end
  classStatus=route
  why="anim-init"
  touched=true;c:AddTickPrerequisiteComponent(b);c:SetAnimClass(k)
  local ai=c:GetAnimInstance()
  if not addr(P,ai) or addr(P,ai:GetClass())~=addr(P,k) or addr(P,ai:GetOwningComponent())~=cp then return false end
  why="param-write"
  if ai.RebornEyeWeight~=0 then return false end
  ai.RebornLeftEyeRef=l;ai.RebornRightEyeRef=r
  if not eq(ai.RebornLeftEyeRef,l) or not eq(ai.RebornRightEyeRef,r) then return false end
  if b:IsComponentTickEnabled()~=true or policy(b)~=source then why="source-changed-before-commit";return false end
  if source~=0 then
   why="source-acquire";h,status=channel.take(P,p,b,source)
   if not h then why=status..";policy="..source;return false end
  end
  why="param-enable";ai.RebornEyeWeight=1
  return ai.RebornEyeWeight==1 and addr(P,c:GetAttachParent())==bp
 end)
 if ok and ready then return true,false,"active:"..status..";v42:"..refStatus..";v43:"..classStatus,h end
 if h then finish(h,"init-failed",true) end
 return false,touched,why..(refStatus and (";v42:"..refStatus) or "")..(classStatus and (";v43:"..classStatus) or "")
end
return M
