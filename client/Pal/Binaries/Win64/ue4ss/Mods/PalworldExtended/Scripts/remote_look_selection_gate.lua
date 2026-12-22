-- Own current server-selected outfit, not ownership list or a per-click receipt.
local M={}
function M.new()
 local context,serial,entry,hideUntilClear=nil,nil,nil,false
 local seen,chosen,rearmed=nil,nil,false
 local guardUntil
 return function(ctx,pub,key,seq,now,send)
  if type(ctx)~="string" or math.type(pub)~="integer" or pub<256 or pub>0x7fffffff then
   -- Transient UDP/object gaps are not a denial. No call while unavailable.
   -- The original absolute deadline still runs; any changed identity cancels.
   return nil
  end
  if context~=ctx then
   local initial=context==nil
   context=ctx;guardUntil=nil;entry=nil;hideUntilClear=false;seen=nil;chosen=nil;rearmed=false
   if not initial then serial=seq end
  end
  local published=pub%256
  if published==0 then hideUntilClear=false end
  if seq~=serial then
   -- A previous RPC can still occupy PendingLook while the player
   -- selects the currently published outfit again. Watch for its late result.
   local inFlight=(entry and entry.n>0) or (guardUntil and now<guardUntil)
   guardUntil=(inFlight and key and key~=0 and published==key) and now+8 or nil
   serial=seq;entry=nil;chosen=key;rearmed=false
   hideUntilClear=key==0 and published~=0
   if key==0 then
    -- An explicit removal must reach the server even when it is already
    -- publishing zero during its asynchronous restore window.
    entry={key=0,at=now,n=0,base=pub}
   elseif key~=nil and published~=key then entry={key=key,at=now,n=0,limit=2} end
  elseif guardUntil then
   if now>=guardUntil then guardUntil=nil
   elseif published~=chosen then
    guardUntil=nil;rearmed=true
    entry={key=chosen,at=now,n=0,limit=2}
   end
  elseif not entry and not rearmed and chosen and chosen~=0
    and seen and seen%256==chosen and pub~=seen and published==0 then
   -- A new server clear after matching approval may represent respawn/reset
   -- on this same verified component. Allow one revalidation, never local wear.
   rearmed=true;entry={key=chosen,at=now,n=0,limit=1}
  end
  seen=pub
  if entry then
   if entry.key==0 then
    if now<entry.at or now-entry.at>=15 then entry=nil;hideUntilClear=false
    elseif entry.n>0 and published==0 and pub~=entry.base then entry=nil
    elseif entry.n==0 or (entry.n==1 and published~=0 and (pub~=entry.base or now-entry.at>=3)) then
     entry.n=entry.n+1
     if not pcall(send,0) then entry=nil;hideUntilClear=false end
    end
   elseif published==entry.key or now<entry.at or now-entry.at>=8 then entry=nil
   elseif entry.n==0 or (entry.n<entry.limit and now-entry.at>=3) then
    entry.n=entry.n+1
    if not pcall(send,entry.key) then entry=nil end
   end
  end
  return not hideUntilClear and not (entry and entry.key==0) and published~=0 and published or nil
 end
end
return M
