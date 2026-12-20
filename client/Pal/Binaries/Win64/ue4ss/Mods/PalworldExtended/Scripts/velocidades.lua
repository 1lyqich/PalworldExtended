-- Velocidades e stamina na tela de status do pal (descricao da habilidade de parceiro).
-- Mostra a velocidade BASE da especie e, quando o pal tem passivas de velocidade de movimento, o valor com elas (somadas).
-- Dados: dados_velocidade.lua (gerado pelo launcher). Estoque de textos: so acrescenta uma linha, nunca troca o texto do jogo.
local P = PWE
local okD, D = pcall(require, "dados_velocidade")
if not okD or type(D) ~= "table" then return end
local CLASSE = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/Pal/WBP_MainMenu_Pal_00.WBP_MainMenu_Pal_00_C"
local MARCA_EN = "\r\n\r\n[Speed] "
local MARCAS = { MARCA_EN }          -- marcas ja usadas (uma por idioma): o texto do jogo pode ainda trazer o bloco de outro idioma
local function marca()              -- marca do idioma atual
    local m = "\r\n\r\n" .. P.T("[Speed] ")
    local ja = false
    for _, x in ipairs(MARCAS) do if x == m then ja = true end end
    if not ja then MARCAS[#MARCAS + 1] = m end
    return m
end
local function acharMarca(txt)
    for _, m in ipairs(MARCAS) do local i = txt:find(m, 1, true); if i then return i end end
end
-- "Ride Speed Up:" -> padrao Lua do texto do jogo no idioma atual (para trocar o numero pelo valor real)
local function padrao(chave, opcional)
    local t = P.T(chave):gsub("[:]$", ""):gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "(" .. t .. (opcional and ":?" or ":") .. "%s*[^%d]-)([%d%.]+)(%%)"
end
local telas, invalidas, nNovas, nVistas, nErr = {}, {}, 0, 0, 0
local CLASSE_BOX = "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/PalBox/WBP_IngameMenu_PalBox_PalDetail.WBP_IngameMenu_PalBox_PalDetail_C"
pcall(NotifyOnNewObject, CLASSE, function(w) telas[#telas + 1] = w end)
pcall(NotifyOnNewObject, CLASSE_BOX, function(w) telas[#telas + 1] = w; nNovas = nNovas + 1 end)   -- Palbox e deposito estendido
local buscou, ultimo, nLog = false, 0, 0

local function numero(n) return string.format("%d", math.floor(n + 0.5)) end

local function texto(ip)
    local id = P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
    if type(id) ~= "string" then return nil end
    local k = id:lower()
    local b = D.base[k] or D.base[(k:gsub("^boss_", ""))] or D.base[(k:gsub("^gym_", ""))]
    if not b then return nil end
    local bonus, ride0 = 0, 0
    local arr = P.safe(function() return ip.SaveParameter.PassiveSkillList end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    for i = 1, n do
        local pid = P.safe(function() return arr[i]:ToString() end)
        if pid and D.mover[pid] then bonus = bonus + D.mover[pid] end
        local e = pid and D.movp and D.movp[pid]
        if e and e.c == "ride" and e.all then ride0 = ride0 + e.all end
    end
    -- habilidade de parceiro: ranks 1..5 (condensacao); "ride" so vale montado, "party" vale com o pal na equipe
    local rank = P.num(P.safe(function() return ip.SaveParameter.Rank end)) or 1
    if rank < 1 then rank = 1 end
    local pr = D.parceira and (D.parceira[k] or D.parceira[(k:gsub("^boss_", ""))] or D.parceira[(k:gsub("^gym_", ""))])
    local lista = pr and (pr[math.min(rank, 5)] or pr[rank])
    local ride, party, terr, swimR = ride0, 0, {}, 0
    for _, pid in ipairs(lista or {}) do
        local e = D.movp and D.movp[pid]
        if e then
            if e.c == "ride" then ride = ride + (e.all or 0); swimR = swimR + (e.swim or 0) else party = party + (e.all or 0) end
            for _, t in ipairs({ "grass", "ground", "snow", "water" }) do
                if e[t] then terr[#terr + 1] = string.format("%s %+g%%", P.T(t), e[t]) end
            end
        end
    end
    local f = 1 + (bonus + party) / 100
    local fr = 1 + (bonus + party + ride) / 100
    local fs = f + swimR / 100
    local function v(x, fator) return numero(x * (fator or f)) end
    local notas = {}
    if bonus ~= 0 then notas[#notas + 1] = P.TF("passives %+g%%", bonus) end
    if party ~= 0 then notas[#notas + 1] = P.TF("partner skill %+g%%", party) end
    if ride ~= 0 then notas[#notas + 1] = P.TF("partner skill %+g%% while riding", ride) end
    if swimR ~= 0 then notas[#notas + 1] = P.TF("swim %+g%% while riding", swimR) end
    local sufixo = #notas > 0 and ("  (" .. table.concat(notas, ", ") .. ")") or ("  (" .. P.T("no movement bonuses") .. ")")
    local tr = b[6] and b[6] >= 0 and numero(b[6]) or "-"
    local r = marca() .. P.TF("Walk %s  |  Run %s  |  Ride sprint %s\r\nSwim %s  |  Swim dash %s  |  Transport %s  |  Stamina %s%s",
        v(b[1]), v(b[2]), v(b[3], fr), v(b[4], fs), v(b[5], fs), tr, numero(b[7]), sufixo)
    if #terr > 0 then r = r .. "\r\n" .. P.TF("While riding, partner skill: %s speed on that terrain", table.concat(terr, ", ")) end
    local god = k:sub(-4) == "_god" and 2 or 1
    local T = D.textos or {}
    local fix = { ride = T.ride and T.ride[rank] and T.ride[rank][god], swim = T.swim and T.swim[rank] and T.swim[rank][god] }
    return r, fix
end

local achado = {}          -- nome da propriedade que guarda o pal, por classe da tela
local logCam = 0
local cacheIp, negIp = {}, {}
local function viaHandle(h)
    if h == nil then return nil end
    -- TSoftObjectPtr: GetObjectID() devolve o caminho do objeto; resolvemos pelo nome
    local okP, p = pcall(function() return h:GetObjectID() end)
    if okP and p ~= nil then
        local cands = {}
        local function add(fn) local ok, v = pcall(fn); if ok and v ~= nil then local ok2, st = pcall(function() return type(v) == "string" and v or v:ToString() end); if ok2 and type(st) == "string" and st ~= "" then cands[#cands + 1] = st end end end
        local ok1, base = pcall(function() return p:GetAssetPathName():ToString() end)
        local ok2, sub = pcall(function() return p:GetSubPathString():ToString() end)
        if ok1 and type(base) == "string" and base ~= "" then
            if ok2 and type(sub) == "string" and sub ~= "" then cands[#cands + 1] = base .. ":" .. sub end
            cands[#cands + 1] = base
        end
        add(function() return p.AssetPathName:ToString() .. (p.SubPathString:ToString() ~= "" and (":" .. p.SubPathString:ToString()) or "") end)
        for _, st in ipairs(cands) do
            local c = cacheIp[st]
            if c and P.valid(c) then return c end
            local ng = negIp[st]
            if ng and os.clock() < ng then goto proximo end                 -- StaticFindObject que nao acha custa 30-90 ms: nao repete por 5 s
            local ok, obj = pcall(StaticFindObject, st)
            if not (ok and P.valid(obj)) then negIp[st] = os.clock() + 5 end
            if logCam < 4 then logCam = logCam + 1; P.log("velocidades: soft '" .. st:sub(-100) .. "' -> " .. tostring(ok) .. "/" .. tostring(ok and P.valid(obj))) end
            if ok and P.valid(obj) then
                local ip = P.safe(function() return obj:TryGetIndividualParameter() end)
                if P.valid(ip) then cacheIp[st] = ip; return ip end
            end
            ::proximo::
        end
    end
    for _, obj in ipairs({ h }) do
        if P.valid(obj) then
            local ip = P.safe(function() return obj:TryGetIndividualParameter() end)
            if P.valid(ip) then return ip end
        end
    end
end
local function pegarIp(w)
    local cn = P.safe(function() return w:GetClass():GetFName():ToString() end) or "?"
    local function tenta(n) return viaHandle(P.safe(function() return w[n] end)) end
    local nome = achado[cn]
    if nome then return tenta(nome) end
    for _, n in ipairs({ "CachedIndividualHandle", "bindedHandle", "lastDisplayedHandle" }) do
        local ip = tenta(n)
        if ip then achado[cn] = n; P.log("velocidades: " .. cn .. " usa " .. n); return ip end
    end
    if not achado[cn .. "#"] then
        achado[cn .. "#"] = true
        local d = {}
        local function chaves(o)
            local out = {}
            local okM, mt = pcall(getmetatable, o)
            if okM and type(mt) == "table" then
                for k in pairs(mt) do out[#out + 1] = tostring(k) end
                local ix = rawget(mt, "__index")
                if type(ix) == "table" then for k in pairs(ix) do out[#out + 1] = "i." .. tostring(k) end end
            end
            table.sort(out)
            return table.concat(out, ",")
        end
        local function t(fn) local ok, a2, b2 = pcall(fn); return tostring(ok) .. ":" .. type(a2) .. ":" .. tostring(a2):sub(1, 80) end
        local ok0, h = pcall(function() return w.bindedHandle end)
        local okP, p = pcall(function() return h:GetObjectID() end)
        d[#d + 1] = "p=" .. tostring(p) .. " keys=[" .. chaves(p) .. "]"
        for _, fld in ipairs({ "AssetPathName", "SubPathString", "AssetName", "PackageName", "Path" }) do
            d[#d + 1] = "." .. fld .. "=" .. t(function() local v = p[fld]; return v ~= nil and v:ToString() or v end)
        end
        for _, m in ipairs({ "ToString", "GetAssetPathName", "GetSubPathString", "GetAssetName", "IsValid", "ResolveObject", "TryLoad" }) do
            d[#d + 1] = m .. "()=" .. t(function() return p[m](p) end)
        end
        -- procura no gerenciador de personagens funcoes que devolvem o handle a partir do id
        local cm = P.safe(function() return FindFirstOf("PalCharacterManager") end)
        if P.valid(cm) then
            local nomes = {}
            local cls = P.safe(function() return cm:GetClass() end)
            pcall(function() cls:ForEachFunction(function(fn)
                local nm = fn:GetFName():ToString()
                if nm:find("Handle") or nm:find("Individual") then nomes[#nomes + 1] = nm end
            end) end)
            d[#d + 1] = "CharacterManager fns=" .. table.concat(nomes, ","):sub(1, 700)
        else
            d[#d + 1] = "CharacterManager nao achado"
        end
        P.log("velocidades: " .. cn .. " sem pal: " .. table.concat(d, " | "))
    end
    if not achado[cn .. "!"] then
        achado[cn .. "!"] = true
        P.log("velocidades: " .. cn .. " sem pal (ver linhas soft acima)")
    end
end

local function aplicar(w)
    if P.safe(function() return w:IsVisible() end) ~= true then return end
    local ip = pegarIp(w)
    if not P.valid(ip) then return end
    local extra, fix = texto(ip)
    if not extra then return end
    for _, nome in ipairs({ "RichText_PartnerSkillDesc", "RichText_PartnerSkillDesc_1" }) do
        local rt = P.safe(function() return w[nome] end)
        if P.valid(rt) then
            local atual = P.safe(function() return rt:GetText():ToString() end)
            if type(atual) == "string" then
                local ini = acharMarca(atual)
                local base = ini and atual:sub(1, ini - 1) or atual
                if fix then   -- numeros fixos do texto do jogo (Ride/Swim Speed Up) -> valores reais dos buffs
                    if fix.ride then base = base:gsub(padrao("Ride Speed Up:"), function(a, _, c) return a .. numero(fix.ride) .. c end) end
                    if fix.swim then base = base:gsub(padrao("Swim Speed Up:", true), function(a, _, c) return a .. numero(fix.swim) .. c end) end
                end
                local novo = base .. extra
                if novo ~= atual then
                    pcall(function() rt:SetText(FText(novo)) end)
                    if nLog < 4 then nLog = nLog + 1; P.log("velocidades: " .. (extra:gsub("[\r\n]+", " / "))) end
                end
            end
        end
    end
end

function P.velocidadesTick()
    local agora = os.clock()
    if agora - ultimo < 0.4 then return end
    ultimo = agora
    for i = #telas, 1, -1 do
        local w = telas[i]
        if not P.valid(w) then
            invalidas[w] = (invalidas[w] or 0) + 1          -- o objeto pode ainda nao estar pronto no momento em que e criado
            if invalidas[w] > 8 then table.remove(telas, i); invalidas[w] = nil end
        else
            invalidas[w] = nil
            local okA, eA = pcall(aplicar, w)
            if not okA and nErr < 5 then nErr = nErr + 1; P.log("velocidades: erro " .. tostring(eA)) end
        end
    end
    if nNovas > nVistas then nVistas = nNovas end
end
P.log("velocidades: ligado (" .. tostring(#telas) .. " telas)")
