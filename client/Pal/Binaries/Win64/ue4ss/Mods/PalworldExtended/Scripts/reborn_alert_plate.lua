-- Atlas Plates V3; cosmetic renderer. Returns nil to request native fallback.
-- Does not subscribe to gameplay events, classify untrusted strings or change timers.
local uv=require("reborn_alert_plate_uv")
local head={
 siege={warning={"ОСАДА","ПРИБЛИЖАЕТСЯ"},_={"ОСАДА"}},
 quest={success={"ЗАДАНИЕ","ВЫПОЛНЕНО"},ready={"ГОТОВО К СДАЧЕ"},_={"ЗАДАНИЕ"}},
 mastery={success={"НОВЫЙ УРОВЕНЬ","МАСТЕРСТВА"},_={"МАСТЕРСТВО"}},
 revive={_={"ВОСКРЕШЕНИЕ"}},loot={success={"РЕДКАЯ НАХОДКА"},_={"ДОБЫЧА"}},
 collector={success={"КОЛЛЕКЦИОНЕР","УЛУЧШЕН"},_={"КОЛЛЕКЦИОНЕР"}},
 wardrobe={_={"ГАРДЕРОБ"}},awakening={_={"ПРОБУЖДЕНИЕ"}},arena={_={"АРЕНА"}},base={_={"БАЗА"}},
 lab={_={"ЛАБОРАТОРИЯ"}},effigy={_={"ИЗВАЯНИЕ"}},settings={_={"МИР"}},system={_={"СИСТЕМА"}}
}
return function(D)
 local caches={}
 local function drawUV(hud,tex,r,x,y,w,h,tint)
   return pcall(hud.DrawTexture,hud,tex,x,y,w,h,(r[1]+.5)/2048,(r[2]+.5)/2048,(r[3]-1)/2048,(r[4]-1)/2048,tint,2,1.0,false,0,D.pivot)
 end
 local function ln(hud,text,x,y,px,f,tint)
   -- The same game font and baseline as the original dynamic body; never baked values.
   hud:DrawText(text,tint,math.floor(x+.5),math.floor(y+.5),f,px/14,false)
 end
 return function(hud,f,m,t,b,e,timer,a,channel,override,permit,portion)
   -- Untyped legacy text uses a deliberately neutral system plate; it does not
   -- acquire a semantic event classification, queue priority, or reward claim.
   local untyped=not m or not m.kind or not head[m.kind]
   if untyped then m={kind="system",phase="result"} end
   local tex=D.art and D.art.texture()
   if not tex then return nil end
   local VW,VH=D.view();if not VW or not VH then return nil end
   local P=D.P; local ru=P.i18n and P.i18n.carregado=="ru"
   local scale=VH/1080*math.max(.86,math.min(1.48,(P.cfg.escala or 1)^.64))
   local s=math.max(.735,scale)
   local family,phase=m.kind,m.phase or "result"
   local heads=ru and (head[family][phase] or head[family]._) or nil
   local primary=permit and (m.art or (family~="siege" and phase~="error" and phase~="request" and phase~="warning"))
   -- A request/refusal must not visually announce a completed purchase, win,
   -- or reward. Retain the family's crest; use the neutral compass for these.
   local artFamily=family
   if (phase=="error" or phase=="request") and family~="settings" then artFamily="system" end
   if (family=="collector" or family=="arena") and phase~="success" then artFamily="system" end
   primary=primary and artFamily==family
   local key=table.concat({family,phase,t or "",b or "",e or "",timer or "",tostring(primary),tostring(s),tostring(ru),tostring(VW)},'\31')
   local C=caches[channel]
   if not C or C.key~=key then
     local wide=math.min(512*s,VW*.46)
     local ink=heads and heads or {t or ""};local body={}
     if heads and t and #t>0 then body[#body+1]=t end
     local note={}
     if ru and family=="siege" and phase=="warning" and t then
       local digits=t:match("^Приближается осада%s*—%s*(%d+:%d%d)$")
       if digits then body[1]="До атаки: "..digits end
     end
     for _,z in ipairs({b or "",e or ""}) do
       if #z>0 then
         if family=="siege" and primary then note[#note+1]=z else body[#body+1]=z end
       end
     end
     if timer and #timer>0 then body[#body+1]=timer end
     -- Remove repeated decorative title only on literal, prefix-free equality.
     -- No loss of a number, custom suffix, warning or countdown.
     if heads and body[1] then
       local function norm(z)
         local v=z:gsub("[%p%s]+",""):gsub("ё","е")
         local mapped={};for _,c in utf8.codes(v) do
           if c>=0x430 and c<=0x44f then c=c-32 elseif c==0x451 then c=0x415 end
           mapped[#mapped+1]=utf8.char(c)
         end
         return table.concat(mapped):upper()
       end
       if norm(body[1])==norm(table.concat(heads," ")) then table.remove(body,1) end
     end
     local hp=math.max(14.1,22*s);local bp=math.max(11.9,16.3*s)
     local function layout(isWide,smallArt)
       local w=isWide and wide or math.min(500*s,VW*.46)
       local gap=math.max(2,3*s)
       local left=isWide and w*.190 or 78*s
       local artW=isWide and 0 or math.min((smallArt and 98 or 146)*s,w*(smallArt and .22 or .29))
       local avail=isWide and w*.403 or w-left-artW-12*s
       local lines={};local hh=0
       local function add(text,kind,pix,height,rowgap,spr)
         lines[#lines+1]={text=text,kind=kind,px=pix,h=height,dy=hh,r=spr};hh=hh+height+rowgap
       end
       for _,z in ipairs(ink) do
         if z~="" then
           local spr=heads and uv.labels[z]
           if spr then
             local fct=math.min(hp/spr[5],avail/spr[3])
             add(z,'titleSp',fct,spr[4]*fct,gap,spr)
           else
             for _,l in ipairs(D.wrap(z,hp,avail)) do add(l,'title',hp,hp*1.12,gap) end
           end
         end
       end
       if #body>0 and #lines>0 then hh=hh+2.6*s end
       for index,z in ipairs(body) do
         local num=timer and index==#body
         for _,l in ipairs(D.wrap(z,bp,avail)) do add(l,num and 'timer' or 'body',bp,bp*1.12,1.0*s) end
       end
       if #lines==0 then return end
       local hfinal=isWide and w*214/850 or math.max(72*s,(hh+13*s)/.86)
       local noteRows={};local nb=math.max(11.9,14*s)
       for _,z in ipairs(note) do for _,l in ipairs(D.wrap(z,nb,w-25*s)) do noteRows[#noteRows+1]=l end end
       local nh=#noteRows>0 and (10*s+#noteRows*nb*1.22) or 0
       return {w=w,h=hfinal,ink=hh,left=left,lines=lines,primary=isWide,artW=artW,noteRows=noteRows,nh=nh,nb=nb}
     end
     C=layout(primary and true or false)
     if not C then return nil end
     -- Reading wins: long payloads keep all rows and native typography, not a
     -- compressed illustration or an ellipsis which could hide the timer.
     if C.primary and C.ink>C.h-17*s then C=layout(false) end
     if C and not C.primary and C.h>VH*.27 then C=layout(false,true) end
     if not C or C.h+C.nh>VH*.39 then return nil end
     C.key=key;caches[channel]=C
   end
   local w,h=C.w,C.h
   local x,y=(VW-w)/2,override or VH*.105
   -- One notification lane below the compass, never over the party list
   -- (left) or mission tracker/minimap (right).
   if channel=="siege" then x,y=(VW-w)/2,VH*.105 end
   if x<0 or y<0 or x+w>VW or y+h+C.nh>VH then return nil end
   local rgb=D.rgb;local tint=rgb(255,255,255,a)
   local rect=uv.plates[family]
   if C.primary then
     if not drawUV(hud,tex,rect,x,y,w,h,tint) then return nil end
   else
     -- Illustrated three-slice rail: keep the actual left and right ornate
     -- corners, with an independent text field. Sample only the right vignette
     -- of the same cooked atlas; no new texture, loading, or gameplay hooks.
     local cps=math.min(73*s,w*.22);local aw=C.artW
     local r={rect[1],rect[2],math.floor(rect[3]*.181),rect[4]}
     if not drawUV(hud,tex,r,x,y,cps,h,tint) then return nil end
     r={rect[1]+math.floor(rect[3]*.22),rect[2],7,rect[4]}
     if not drawUV(hud,tex,r,x+cps-.25,y,w-cps-aw+.5,h,tint) then return nil end
     local right=uv.plates[artFamily] or rect
     local sw=math.floor(math.max(right[3]*.39,math.min(right[3]*.47,aw*right[4]/h)))
     r={right[1]+right[3]-sw,right[2],sw,right[4]}
     if not drawUV(hud,tex,r,x+w-aw-.1,y,aw+.1,h,tint) then return nil end
     -- Soft edge joins the artwork and navy field without obscuring its rim.
     local join=math.min(22*s,aw*.17)
     for i=0,5 do
       hud:DrawRect(rgb(8,21,32,a*(.85-i*.14)),x+w-aw+i*join/6,y+math.max(4*s,h*.055),join/6+.2,h-2*math.max(4*s,h*.055))
     end
   end
   local tx=x+C.left;local top=y+(h-C.ink)*.5
   for _,r in ipairs(C.lines) do
     local yy=top+r.dy
     if r.kind=='titleSp' then
       local col=phase=='error' and rgb(255,184,157,a) or rgb(255,244,221,a)
       if not drawUV(hud,tex,r.r,tx,yy,r.r[3]*r.px,r.r[4]*r.px,col) then ln(hud,r.text,tx,yy,math.max(13,20*s),f,col) end
     elseif r.kind=='title' then
       ln(hud,r.text,tx,yy,r.px,f,rgb(255,244,221,a))
     else
       ln(hud,r.text,tx,yy-.6*s,r.px,f,r.kind=='timer' and rgb(255,205,116,a) or rgb(226,235,239,a))
     end
   end
   -- Transient lifetime: do not resemble a second heavy outer border; siege
   -- remains persistent independently. Same source duration and fade preserved.
   if portion and portion>0 then
     local fw=math.min(w*.24,112*s);local xx=tx;local yy=y+h-7*s
     hud:DrawRect(rgb(72,73,71,.52*a),xx,yy,fw,math.max(.8,s))
     hud:DrawRect(rgb(229,190,115,.76*a),xx,yy,fw*math.min(1,portion),math.max(.8,s))
   end
   if C.nh>0 then
     hud:DrawRect(rgb(9,24,36,.94*a),x+6*s,y+h,w-12*s,C.nh)
     hud:DrawRect(rgb(222,157,92,.94*a),x+6*s,y+h,math.max(1.6,s),C.nh)
     for i,z in ipairs(C.noteRows) do ln(hud,z,x+14*s,y+h+3*s+(i-1)*C.nb*1.22,C.nb,f,rgb(227,235,237,a)) end
   end
   return x,y,w,h+C.nh,s
 end
end
