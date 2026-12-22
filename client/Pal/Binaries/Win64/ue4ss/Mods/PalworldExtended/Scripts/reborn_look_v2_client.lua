-- Own-component request; no target, other player's ID, filename or path can be supplied.
return function(P)
 local mod=require("reborn_look_v2_common");local h=mod.make(P);local catalog=mod.catalog
 local mark=h.mark or function()end
 local v=require("f10_published_visual")(P,h);local byId={};for i,id in ipairs(catalog)do byId[id]=i end
 local wish,track=nil,{}
 local lastAt,seen,fail,world=nil,{},{},nil
 local function reset()v.reset();wish=nil;track={};lastAt,seen,fail,world=nil,{},{},nil end
 P.aoNovoMundo(reset)
 return function()
  if not P.servcmd or P.servcmd.autoridade()~=false or P.carregando then if world then reset()end;return end
  local t=P.agora();if lastAt and t>=lastAt and t-lastAt<0.5 then return end;lastAt=t
  local _,me=P.jogadorIP();local pc=P.controle()
  if not P.valid(me) or not P.valid(pc) or not h.eq(pc:K2_GetPawn(),me) or not me:IsLocallyControlled() then if world then reset()end;return end
  local w=me:GetWorld();local wa=h.a(w);if not wa then return end;if world and world~=wa then reset()end;world=wa
  mark("client_owner_ready");local c=h.find(me,false)
  if c and h.live(me) and h.eq(pc.PlayerState,me.PlayerState) and h.eq(me.PlayerState:GetPawn(),me) and P.skinAsa and P.skinAsa.rebornCurrentConfirmedLookV2 then
   local id=P.skinAsa.rebornCurrentConfirmedLookV2(me);local key=(id==false and 0) or byId[id]
   local pv=P.safe(function()return c.PackedAppearance end)
   local ca,pa,co,ps=h.a(c),h.a(me),h.a(pc),h.a(pc.PlayerState)
   if key~=nil and ca and pa and co and ps and math.type(pv)=="integer" and pv>0 and pv<=0x7fffffff then
    local oldKey=pv%256;local valid=oldKey==0 or catalog[oldKey]~=nil
    if valid then
     local new=not wish or wish.key~=key or wish.c~=ca or wish.p~=pa or wish.pc~=co or wish.ps~=ps
     -- A *new confirmed authority clear* starts a fresh server ownership epoch, not a way to rearm denied/uncertain sends.
     if not new and wish.ack and wish.key~=0 and oldKey==0 and wish.ackRev~=pv and not wish.unknown then new=true end
     if new then wish={key=key,c=ca,p=pa,pc=co,ps=ps,n=0} end
     if oldKey==key then
      wish.ack=true;wish.ackRev=pv
     elseif not wish.unknown and (wish.n==0 or (wish.n==1 and not wish.ack and t>=wish.first+3)) then
      -- Reliable graph accepts the first pending intent; a later selection may have arrived while occupied.
      -- Use at most one retry of the SAME current selection; latch before the call even on native error.
      wish.ack=false;wish.n=wish.n+1;if wish.n==1 then wish.first=t end
      mark("request_call");if not pcall(function()c:Server_RequestLook(key)end) then wish.unknown=true;mark("request_call_failed")end
     end
    elseif wish then wish.unknown=true end
   elseif wish then wish.unknown=true end
  elseif wish then
   -- Stop old retries on loss of physical component/liveness. New owner/component/selection gets a fresh token.
   -- New server clear after respawn is observed separately above.
   wish.ack=false;wish.unknown=true
   if c and not h.live(me) then wish=nil end
  end
  local gs=P.safe(function()return StaticFindObject("/Script/Engine.Default__GameplayStatics"):GetGameState(me)end)
  local list=P.valid(gs) and h.eq(gs:GetWorld(),w) and gs.PlayerArray;local n=list and P.safe(function()return #list end)
  if math.type(n)~="integer" or n>64 then v.reset();seen,fail={},{};return end
  local now,keep={},{}
  for i=1,n do
   local ps=P.safe(function()return list[i]:get()end) or P.safe(function()return list[i]end)
   local p=P.safe(function()return ps:GetPawn()end);local a=h.a(p)
   if a and not h.eq(me,p) and h.eq(p.PlayerState,ps) and h.eq(p:GetWorld(),w) and p:IsLocallyControlled()==false then
    local comp=h.find(p,false);local packed=comp and P.safe(function()return comp.PackedAppearance end)
    local ix=math.type(packed)=="integer" and packed>=256 and packed<=0x7fffffff and packed%256 or nil
    -- Neither a dead pawn nor a token belonging to the previous PlayerState is drawn.
    local ca=h.a(comp);local owner=h.a(ps);local live=h.live(p);local old=track[a]
    local fence=old and old.fence
    if old and (old.owner~=owner or old.live~=live) and old.c==ca and old.packed==packed then fence=packed end
    if fence~=nil and (old.c~=ca or packed~=fence) then fence=nil end
    keep[a]={owner=owner,live=live,c=ca,packed=packed,fence=fence}
    if live and not fence and ix and catalog[ix] then
     mark("observer_published_outfit")
     now[a]=p;local f=fail[a]
     if not f or f.packed~=packed or t<f.at or t-f.at>=5 then
      if v.apply(p,catalog[ix]) then mark("observer_applied");fail[a]=nil else mark("observer_not_ready");v.remove(p);fail[a]={packed=packed,at=t} end
     end
    else v.remove(p);fail[a]=nil end
   end
  end
  for a,p in pairs(seen)do if not now[a] then v.remove(p);fail[a]=nil end end
  seen=now;track=keep;v.prune()
 end
end
