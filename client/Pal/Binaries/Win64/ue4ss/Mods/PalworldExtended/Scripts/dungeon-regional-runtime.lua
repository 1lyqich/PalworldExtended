-- Only immutable verified row identities and guarded WeightInSlot setters.
local specs=require("dungeon-regional-rows")
local M={}
local busy=false
local active,activeTable
local function weightEq(a,b) return type(a)=="number" and type(b)=="number" and math.abs(a-b)<=1e-5 end
local function shape(a,b)
    return type(a)=="table" and a.field==b.field and a.grade==b.grade and a.slot==b.slot
        and a.item==b.item and a.min==b.min and a.max==b.max
end
local function matches(a,b) return shape(a,b) and weightEq(a.weight,b.weight) end
local function withWeight(a,w)
    return {field=a.field,grade=a.grade,slot=a.slot,item=a.item,min=a.min,max=a.max,weight=w}
end
-- All rows checked before first write. Each change read back. Roll back only our
-- recognizable substitutions on failure. No UObject kept across operations.
local function read(io,key) local ok,value=pcall(io.read,key); if ok then return value end end
local function apply(io, plan)
    if #plan==0 then return true,"committed" end
    for _,x in ipairs(plan) do if not matches(read(io,x.key),x.before) then return false,"conflict" end end
    local attempted={}
    for _,x in ipairs(plan) do
        if not matches(read(io,x.key),x.before) then break end
        attempted[#attempted+1]=x
        local ok=pcall(io.write,x.key,x.after.weight)
        if not ok or not matches(read(io,x.key),x.after) then break end
        if #attempted==#plan then return true,"committed" end
    end
    local clean=true
    for i=#attempted,1,-1 do
        local x=attempted[i]
        local current=read(io,x.key)
        if matches(current,x.after) then
            local ok=pcall(io.write,x.key,x.before.weight)
            if not ok or not matches(read(io,x.key),x.before) then clean=false end
        elseif not matches(current,x.before) then clean=false end
    end
    return false,clean and "restored" or "unconfirmed"
end
local function reverse(io,plan)
    local rev={}
    -- Disable the optional rows first (plan activation orders legacy first).
    for i=#plan,1,-1 do
        local x=plan[i];local current=read(io,x.key)
        if matches(current,x.after) then rev[#rev+1]={key=x.key,before=x.after,after=x.before}
        elseif not matches(current,x.before) then return nil end
    end
    return rev
end
local function builds(io,T,tier)
    if type(tier)~="number" or tier<1 or tier>5 or tier%1~=0 or type(T)~="table" or type(T.B)~="table" then return end
    local keep, extras={},{}
    for _,g in ipairs(specs) do
        local confirmed,dataOK=pcall(io.gate,g.field)
        if not confirmed or dataOK~=true then return end
        local mass=0
        for i,k in ipairs(g.right) do
            local a,b=T.B[i],T.B[40+i]
            if not(a and b and a[1]==b[1] and a[2]==b[2] and a[3]==b[3] and a[4]==b[4]
                and a[5]==1 and b[5]==2 and type(b[1])=="string" and b[1]:match("^Blueprint_")
                and type(b[4])=="number" and b[4]>0) then return end
            local expected={field=g.field,grade=g.grade,item=b[1],min=b[2],max=b[3],slot=2,weight=b[4]}
            local left={field=g.field,grade=g.grade,item=a[1],min=a[2],max=a[3],slot=1,weight=a[4]}
            if not matches(read(io,g.left[i]),left) or not matches(read(io,k),expected) then return end
            keep[#keep+1]={key=k,before=expected,after=withWeight(expected,b[4]*0.75)}
            mass=mass+b[4]
        end
        for _,ex in ipairs(g.extras) do
            local expected={field=g.field,grade=g.grade,item=ex[2],min=ex[3],max=ex[4],slot=2,weight=0}
            if not matches(read(io,ex[1]),expected) then return end
            extras[#extras+1]={key=ex[1],before=expected,after=withWeight(expected,mass*0.25*ex[5]/100)}
        end
    end
    if #keep~=800 or #extras~=60 then return end
    for _,x in ipairs(extras) do keep[#keep+1]=x end
    return keep
end
-- A Lua reload can reset module state while the native DataTable survives.
-- Zero only the registered exact placeholder shape. Old peers have none.
local function clearOrphans(io)
    local zero={}
    for _,g in ipairs(specs) do
        for _,ex in ipairs(g.extras) do
            local x=read(io,ex[1])
            if x and type(x.weight)=="number" and x.weight~=0 then
                local safe={field=g.field,grade=g.grade,item=ex[2],min=ex[3],max=ex[4],slot=2}
                if not shape(x,safe) or x.weight<0 or x.weight>100 then return false,"conflict" end
                zero[#zero+1]={key=ex[1],before=x,after=withWeight(x,0)}
            end
        end
    end
    return apply(io,zero)
end
-- A new native table may already contain the raw tier rather than our previous shape.
-- Discard the old journal only on a different native table AND 60 exact zero reserve rows.
local function isFreshTable(io)
    if not activeTable or not io.tableKey or activeTable==io.tableKey then return false end
    local count=0
    for _,g in ipairs(specs) do
        for _,ex in ipairs(g.extras) do
            local raw={field=g.field,grade=g.grade,item=ex[2],min=ex[3],max=ex[4],slot=2,weight=0}
            local x=read(io,ex[1])
            if not matches(x,raw) or x.weight~=0 then return false end
            count=count+1
        end
    end
    return count==60
end
function M.run(io,T,tier,stock)
    if busy then return false,"busy" end
    busy=true
    local ok,result,status=pcall(function()
        if active then
            local undo=isFreshTable(io) and {} or reverse(io,active)
            if not undo then return false,"prior_conflict" end
            local reverted,why=apply(io,undo)
            if not reverted then return false,"prior_"..why end
            active,activeTable=nil,nil
        else
            local clear,why=clearOrphans(io)
            if not clear then return false,"orphan_"..why end
        end
        if stock()~=true then return false,"legacy_failed" end
        if tier<1 or tier>5 then return true,"legacy_tier" end
        local plan=builds(io,T,tier)
        if not plan then return true,"legacy_no_proof" end
        local yes,why=apply(io,plan)
        if yes then active,activeTable=plan,io.tableKey;return true,"regional_applied" end
        if why=="unconfirmed" then
            -- Do not continue tier transitions without enough evidence that
            -- the private draft's mutations can be safely reversed.
            active,activeTable=plan,io.tableKey
            return false,"regional_unconfirmed"
        end
        return true,"legacy_"..why
    end)
    busy=false
    if not ok then return false,"read_error" end
    return result,status
end
return M


