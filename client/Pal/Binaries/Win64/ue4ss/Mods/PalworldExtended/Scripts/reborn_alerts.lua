-- Presentation-only event queue. Backward compatible with old P.toast.
-- No gameplay, native object references, file I/O, or player IDs.
return function(P)
 local A={}
 local kinds={
  siege={warning=1,active=1,success=1,error=1,request=2},
  quest={issued=2,progress=2,ready=2,success=1,error=1,warning=1,result=2},
  revive={success=1,error=1,progress=2,recharge=2,result=2},
  mastery={success=1},loot={success=1,result=2},
  wardrobe={success=1,request=2,result=2},
  awakening={success=1,error=1,progress=2,result=2},
  arena={success=1,error=1,warning=1,progress=2},
  base={request=2,result=2,error=1,success=2},
  collector={request=2,success=1,error=1,result=2},
  lab={request=2,result=2,error=1,warning=1},
  effigy={request=2,result=2,error=1},
  settings={result=2,request=2,error=1},
  system={load=2,warning=1,error=1,result=2,request=2}
 }
 local arts={siege={warning=true},quest={success=true},mastery={success=true},
             revive={success=true},loot={success=true},collector={success=true}}
 local queue,epoch={},P.geracao; local empty={}; local status
 local function validStr(x,limit)
   -- Do not truncate in the middle of UTF-8. Overlong optional fields fall back.
   if type(x)=="string" and #x>0 and #x<=limit and not x:find("[%z\1-\31]") then return x end
 end
 function A.clean(m)
   if type(m)~="table" then return nil end
   local k,p=m.kind,m.phase
   local pri=type(k)=="string" and kinds[k] and type(p)=="string" and kinds[k][p]
   if not pri then return nil end
   local r={kind=k,phase=p,priority=pri}
   if validStr(m.key,100) then r.key=m.key end
   if validStr(m.title,1400) then r.title=m.title end
   if validStr(m.body,1400) then r.body=m.body end
   if validStr(m.timer,24) then r.timer=m.timer end
   if arts[k] and arts[k][p] then r.art=k end
   return r
 end
 local function sync()
   if epoch~=P.geracao then queue={};status=nil;epoch=P.geracao;P.toast=nil end
 end
 local function trim(now)
   for i=#queue,1,-1 do if queue[i].ate<=now then table.remove(queue,i) end end
 end
 local function newestFirst(a,b)
   local pa=a.meta and a.meta.priority or 2
   local pb=b.meta and b.meta.priority or 2
   if pa~=pb then return pa<pb end
   if a.ini~=b.ini then return (a.ini or 0)>(b.ini or 0) end
   return (a.serial or 0)>(b.serial or 0)
 end
 local serial=0
 function A.push(text,seconds,same,metadata)
   sync()
   local dur=tonumber(seconds) or 6
   if dur~=dur or dur<0 then dur=6 end
   -- Keep the sender's previous lifetime, including quest 10/12 s messages.
   dur=math.min(dur,60)
   local now=P.agora()
   trim(now)
   local m=A.clean(metadata);local old=P.toast
   if m and m.key then
     for i=#queue,1,-1 do local e=queue[i]
       if e.meta.kind==m.kind and e.meta.key==m.key then
         -- A late request/progress may not replace its verified result/refusal.
         if e.meta.priority<m.priority then return e end
         if same and e.meta.phase==m.phase then
           e.t=tostring(text);e.meta=m;e.ate=now+dur;e.dur=math.max(e.ate-e.ini,dur)
           P.toast=e;return e
         end
         table.remove(queue,i)
       end
     end
   elseif not m and same and type(old)=="table" and not old.meta and now<(old.ate or 0) then
     old.t=tostring(text);old.ate=now+dur;old.dur=math.max(old.ate-(old.ini or now),dur);return old
   end
   serial=serial+1
   local e={t=tostring(text),ate=now+dur,ini=now,dur=dur,meta=m,serial=serial}
   P.toast=e
   if m then
     queue[#queue+1]=e
     table.sort(queue,newestFirst)
     while #queue>4 do table.remove(queue) end
   end
   return e
 end
 function A.snapshot()
   sync()
   local now=P.agora()
   trim(now)
   if #queue==0 and not (P.toast and not P.toast.meta and (P.toast.ate or 0)>now) then return empty end
   local result={}
   for _,e in ipairs(queue) do result[#result+1]=e end
   local t=P.toast
   -- Older modules (arena, tower, old server qstate) still write P.toast directly.
   -- Keep them neutral and never duplicate their event.
   if t and not t.meta and (t.ate or 0)>now then result[#result+1]=t end
   table.sort(result,newestFirst)
   while #result>2 do table.remove(result) end
   return result
 end
 function A.setStatus(text,duration,meta)
   sync();local now=P.agora();local m=A.clean(meta)
   if not m or m.kind~="arena" then return end
   local d=tonumber(duration) or 1.2;d=math.max(.2,math.min(4,d))
   if status and status.ate>now and status.meta.key==m.key then
       status.t=tostring(text);status.ate=now+d;status.meta=m;return
   end
   status={t=tostring(text),ate=now+d,ini=now,dur=d,meta=m}
 end
 function A.getStatus()
    sync();if status and status.ate>P.agora() then return status end
    status=nil
 end
 function A.has()
   sync();trim(P.agora())
   return #queue>0 or A.getStatus()~=nil or (P.toast and (P.toast.ate or 0)>P.agora()) or false
 end
 if P.aoNovoMundo then P.aoNovoMundo(function() sync() end) end
 return A
end
