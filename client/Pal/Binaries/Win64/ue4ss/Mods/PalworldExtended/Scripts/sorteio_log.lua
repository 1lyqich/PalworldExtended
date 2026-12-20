-- Passivas dos pals selvagens comuns.
-- 2) Sorteio por TIERS (13 faixas de 20 niveis do pal): cada pal selvagem tem as passivas refeitas 5 s depois de nascer,
--    com % por rank e minimo de passivas do tier (tabela TIERS). Rare, Mutation, God e Divine ficam como estao.
-- 3) Pool real do sorteio lido da tabela do jogo (1 vez, 25 s apos carregar).
-- 4) Heranca: tira passivas "None" e a 5a passiva escondida dos pals (e dos pais antes do cruzamento).
local P = PWE
local fila, vistos, nVistos = {}, {}, 0
local cont = { comum = {}, alfa = {} }
local tot = { comum = 0, alfa = 0 }
local cobertos = { comum = 0, alfa = 0 }
local pool = nil                      -- { rankDe = {id=rank}, px = {[rank]={ids,pesos,soma}}, chance = {[rank]=0..1} }
local nTrocas, nFalhas = 0, 0
local msTot, msMax, nMs = 0, 0, 0

P.ouvintesNPC[#P.ouvintesNPC + 1] = function(ator)
    fila[#fila + 1] = { ator = ator, ate = P.agora() + 2.5 }
end

local function ehPX(id) return id:find("^PX_") ~= nil end
local function protegida(id)
    return id == "Rare" or id:find("^MutationPal") ~= nil or id:find("^God") ~= nil or id:find("^PX_Div") ~= nil or id:find("_G%d$") ~= nil
end

-- 13 tiers pelo NIVEL DO PAL (faixas de 20): { rank 1+2, rank 3, rank 4, rank 5 } em %, e o minimo de passivas
local TIERS = {
    { 70, 25, 4, 1, 2 }, { 65, 30, 4, 1, 2 }, { 60, 34, 5, 1, 2 }, { 57, 35, 7, 1, 2 },
    { 55, 36, 7, 3, 3 }, { 50, 37, 10, 3, 3 }, { 48, 37, 10, 5, 3 }, { 45, 40, 13, 5, 3 }, { 43, 38, 17, 5, 3 },
    { 40, 35, 25, 5, 4 }, { 35, 35, 28, 7, 4 }, { 30, 30, 30, 10, 4 }, { 25, 25, 25, 25, 4 },
}
local function tierDe(nivel) return math.min(13, math.max(1, (math.floor(((nivel or 1) - 1) / 20)) + 1)) end
local function nivelDe(ip)
    local a = P.num(P.safe(function() return ip.SaveParameter.Level end)) or 0
    local b = P.num(P.safe(function() return ip:GetLevel() end)) or 0
    return math.max(a, b, 1)
end
local function rankSorteado(t)
    local r = math.random() * 100
    if r < t[1] then return (math.random() < 0.5) and 1 or 2 end
    r = r - t[1]
    if r < t[2] then return 3 end
    r = r - t[2]
    if r < t[3] then return 4 end
    return 5
end

local DIV_CHANCE = 0.001           -- 0,1% de qualquer pal selvagem nascer com uma passiva Divine
local function sortear(ip, lista, tipoPal)
    if not pool then return false end
    local nivel = nivelDe(ip)
    local t = TIERS[tierDe(nivel)]
    local alvo = t[5]
    while alvo < 4 and math.random() < 0.5 do alvo = alvo + 1 end
    local mantidas, livres = {}, {}
    for _, p in ipairs(lista) do
        if protegida(p.id) then mantidas[#mantidas + 1] = p else livres[#livres + 1] = p end
    end
    local quer = math.max(0, alvo - #mantidas)
    local tem = {}
    for _, p in ipairs(mantidas) do tem[p.id] = true end
    local novas = {}
    local divina
    if pool.divinas and #pool.divinas > 0 and #mantidas < 4 and math.random() < DIV_CHANCE then
        local ja = false
        for _, p in ipairs(mantidas) do if p.id:find("^PX_Div") then ja = true end end
        if not ja then
            divina = pool.divinas[math.random(#pool.divinas)]
            tem[divina] = true; novas[1] = divina
            quer = math.max(quer, 1)
            P.log("sorteio: passiva DIVINE " .. divina .. " num pal selvagem (0,1%)")
        end
    end
    for _ = (divina and 2 or 1), quer do
        local escolha
        for _ = 1, 12 do
            local rk = rankSorteado(t)
            local c = pool.cand[rk]
            if c and #c > 0 then
                local id = c[math.random(#c)]
                if not tem[id] then escolha = id; break end
            end
        end
        if escolha then tem[escolha] = true; novas[#novas + 1] = escolha end
    end
    local lista_ = P.safe(function() return ip.SaveParameter.PassiveSkillList end)
    local mudou = false
    for j, p in ipairs(livres) do
        if novas[j] then
            if pcall(function() ip:AddPassiveSkill(FName(novas[j]), FName(p.id)) end) then mudou = true; nTrocas = nTrocas + 1 else nFalhas = nFalhas + 1 end
        elseif lista_ then                                  -- sobrou passiva do sorteio do jogo: tira
            if pcall(function() lista_[p.slot] = FName("None") end) then mudou = true end
        end
    end
    for j = #livres + 1, #novas do
        if #mantidas + j > 4 then break end
        if pcall(function() ip:AddPassiveSkill(FName(novas[j]), FName("None")) end) then mudou = true; nTrocas = nTrocas + 1 else nFalhas = nFalhas + 1 end
    end
    return mudou
end

local function ler(it)
    local ator = it.ator
    if not P.valid(ator) then return end
    local k = P.safe(function() return ator:GetAddress() end)
    if not k then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) then return end
    if P.selvagemPal and not P.selvagemPal(ip) then return end
    local id = P.safe(function() return ip:GetCharacterID():ToString() end)
    if type(id) ~= "string" then return end
    local tipo = (id:upper():find("^BOSS_") or id:upper():find("^PREDATOR_")) and "alfa" or "comum"
    if vistos[k] then return end
    nVistos = nVistos + 1
    if nVistos > 3000 then vistos, nVistos = {}, 0 end
    vistos[k] = true
    -- filhote de criacao / pal que ja esta num container (Palbox, equipe, base) nunca e sorteado
    local sl = P.safe(function() return ip.SaveParameter.SlotId.ContainerId.ID end)
    if sl and ((P.num(P.safe(function() return sl.A end)) or 0) ~= 0 or (P.num(P.safe(function() return sl.B end)) or 0) ~= 0
        or (P.num(P.safe(function() return sl.C end)) or 0) ~= 0 or (P.num(P.safe(function() return sl.D end)) or 0) ~= 0) then return end
    local lista = P.passivasDe(ip)
    local nProt = 0
    for _, p in ipairs(lista) do if protegida(p.id) then nProt = nProt + 1 end end
    if nProt >= 2 then return end                      -- 2+ passivas Divine/God: veio de criacao, nao e sorteio de selvagem
    if P.vigiarVida then pcall(P.vigiarVida, ator) end          -- a vida maxima sobe com as passivas novas: o vigia enche a vida
    if sortear(ip, lista, tipo) then lista = P.passivasDe(ip); if P.luzReavaliar then pcall(P.luzReavaliar, ator) end end
    tot[tipo] = tot[tipo] + 1
    if #lista > 0 then cobertos[tipo] = cobertos[tipo] + 1 end
    for _, p in ipairs(lista) do cont[tipo][p.id] = (cont[tipo][p.id] or 0) + 1 end
end

-- foto do pool real + tabelas da troca
local fotoFeita, fotoEm = false, nil
local function foto()
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main.DT_PassiveSkill_Main") end)
    if not P.valid(dt) then P.log("sorteio_log: DT_PassiveSkill_Main nao achada"); return end
    local g, rankDe, cand, divinas = {}, {}, { {}, {}, {}, {}, {} }, {}
    pcall(function()
        dt:ForEachRow(function(nome, row)
            local k = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
            if not k then return end
            local rk = P.num(P.safe(function() return row.Rank end)) or 99
            local w = P.num(P.safe(function() return row.LotteryWeight end)) or 0
            local ap = P.safe(function() return row.AddPal end) == true
            local aw = P.safe(function() return row.AddWorldTreePal end) == true
            local grau = k:find("_G%d$") ~= nil
            local grupo = (ehPX(k) and "Extended" or "Jogo") .. (grau and "(grau)" or "")
            rankDe[k] = rk
            for _, flag in ipairs({ { "AddPal", ap }, { "AddWorldTreePal", aw } }) do
                if flag[2] and w > 0 then
                    local c = flag[1] .. " rank " .. rk .. " " .. grupo
                    g[c] = g[c] or { n = 0, w = 0 }
                    g[c].n, g[c].w = g[c].n + 1, g[c].w + w
                end
            end
            if (k:find("^PX_Div_") or k == "PX_Divine_1") and not grau then divinas[#divinas + 1] = k end
            if (ap or aw) and not grau and rk >= 1 and rk <= 5 and not protegida(k) and not k:find("^Test") then
                local c = cand[rk]; c[#c + 1] = k
            end
        end)
    end)
    pool = { rankDe = rankDe, cand = cand, divinas = divinas }
    local arr = {}
    for c, v in pairs(g) do arr[#arr + 1] = string.format("%-44s %4d passivas, peso total %d", c, v.n, v.w) end
    table.sort(arr)
    local ch = {}
    for rk = 1, 5 do ch[#ch + 1] = string.format("rank %d: %d candidatas", rk, #cand[rk]) end
end


local ovoVisto, ovoProx = {}, 0
local limparIp                                           -- definido abaixo
local function guidOvo(g)
    local function n(f) return tostring(P.num(P.safe(f)) or 0) end
    return n(function() return g.A end) .. "-" .. n(function() return g.B end) .. "-" .. n(function() return g.C end) .. "-" .. n(function() return g.D end)
end
-- pais do cruzamento: limpa antes do jogo sortear a heranca (so quando muda o par; a busca dos pals e cara)
local ovoCache, ovoBusca = nil, 0
pcall(NotifyOnNewObject, "/Script/Pal.PalMapObjectMultiHatchingEggWithBreedModel", function(o)
    pcall(function()
        if P.valid(o) then ovoCache = ovoCache or {}; ovoCache[#ovoCache + 1] = o; ovoProx = 0 end
    end)
end)
local function ovoDiag()
    if P.agora() < ovoProx then return end
    ovoProx = P.agora() + 15      -- a busca custa ~90 ms: so refaz a cada 5 min (maquinas novas entram pelo NotifyOnNewObject); entre buscas usa as guardadas
    local lst
    if ovoCache and #ovoCache > 0 and P.agora() < ovoBusca then
        lst = {}
        for _, m in ipairs(ovoCache) do if P.valid(m) then lst[#lst + 1] = m end end
        if #lst == 0 then ovoBusca = 0; return end
    else
        lst = FindAllOf("PalMapObjectMultiHatchingEggWithBreedModel")
        ovoBusca = P.agora() + 300
        ovoCache = {}
        if lst then for _, m in ipairs(lst) do ovoCache[#ovoCache + 1] = m end end
    end
    if not lst or #lst == 0 then ovoProx = P.agora() + 120; return end      -- sem maquina: nao rebusca a cada 15 s (a nova entra pelo NotifyOnNewObject)
    ovoProx = P.agora() + 3
    for _, m in ipairs(lst) do
        pcall(function()
            if not m:IsValid() then return end
            local ids = m.LastProceedWorkerIndividualIds
            local alvo, chave = {}, {}
            for k = 1, #ids do local g = guidOvo(ids[k].InstanceId); alvo[g] = true; chave[#chave + 1] = g end
            local ch = table.concat(chave, "|")
            if #chave == 0 or ovoVisto[ch] then return end
            ovoVisto[ch] = true
            for _, ip in ipairs(FindAllOf("PalIndividualCharacterParameter") or {}) do
                if ip:IsValid() and alvo[guidOvo(ip.IndividualId.InstanceId)] then limparIp(ip, "pai") end
            end
        end)
    end
end

-- Limpeza: passiva fora das 4 do pal (5a escondida) ou "None" gravado como passiva real entra no sorteio da heranca
-- (ocupa slot do filhote). Varre os pals e tira o excesso.
local limpProx, limpLog, limpFalhou = 30, 0, false
function limparIp(ip, quem)
    if limpFalhou then return false end
    local pa = ip.SaveParameter.PassiveSkillList
    local n = #pa
    if n == 0 then return false end
    local nomes, sujo = {}, false
    for j = 1, n do nomes[j] = pa[j]:ToString(); if nomes[j] == "None" or j > 4 then sujo = true end end
    if not sujo then return false end
    local boas = {}
    for j = 1, n do if nomes[j] ~= "None" and #boas < 4 then boas[#boas + 1] = nomes[j] end end
    local okE = pcall(function() ip.SaveParameter.PassiveSkillList:Empty() end)
    for _, nm in ipairs(boas) do pcall(function() ip:AddPassiveSkill(FName(nm), FName("None")) end) end
    local depois = #ip.SaveParameter.PassiveSkillList
    if not okE or depois ~= #boas then
        limpFalhou = true
        P.log(string.format("limpeza: FALHOU em %s (Empty=%s, esperado %d, ficou %d); era [%s]", ip.SaveParameter.CharacterID:ToString(), tostring(okE), #boas, depois, table.concat(nomes, ",")))
        return false
    end
    if limpLog < 30 then limpLog = limpLog + 1; P.log(string.format("limpeza (%s): %s %d -> %d | era [%s]", quem, ip.SaveParameter.CharacterID:ToString(), n, depois, table.concat(nomes, ","))) end
    return true
end
-- varredura geral: uma vez ~30 s apos carregar e depois a cada 5 min (a busca nos pals custa ~100 ms)
local function limparExtras()
    if P.agora() < limpProx then return end
    limpProx = P.agora() + 300
    local t0, tirados = os.clock(), 0
    local lst = FindAllOf("PalIndividualCharacterParameter") or {}
    for _, ip in ipairs(lst) do
        local ok, r = pcall(function() return ip:IsValid() and limparIp(ip, "geral") end)
        if ok and r then tirados = tirados + 1 end
    end
    P.log(string.format("limpeza: %d pals, %d limpos, %.0f ms", #lst, tirados, (os.clock() - t0) * 1000))
end

function P.sorteioTick()
    pcall(limparExtras)
    pcall(ovoDiag)
    if #fila > 0 then
        local agora, resto = P.agora(), {}
        for _, it in ipairs(fila) do
            if agora >= it.ate then
                local t0 = os.clock(); pcall(ler, it)
                local ms = (os.clock() - t0) * 1000; msTot, nMs, msMax = msTot + ms, nMs + 1, math.max(msMax, ms)
            else resto[#resto + 1] = it end
        end
        fila = resto
        if #fila > 400 then fila = {} end
    end
    if not fotoFeita then
        fotoEm = fotoEm or (P.agora() + 25)
        if P.agora() >= fotoEm then fotoFeita = true; pcall(foto) end
    end
end
