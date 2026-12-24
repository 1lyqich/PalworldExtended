-- busca.lua: duas abas do F10 (SurgeryTable e PalBoxSearch). Filtros por HABILIDADE de passiva (efeito), nao por nome de passiva.
--  * SurgeryTable: ordena as passivas da mesa pelas habilidades escolhidas (esconde as que nao tem nenhuma) e aplica pelo lote da Palbox.
--  * PalBoxSearch: varre os pals da Palbox e das bases (mesmo longe) e ordena por habilidades, status brutos, trabalhos e elementos.
local P = PWE
local Q = { habSurg = {}, sel = {}, habBusca = {}, stats = {}, trab = {}, elem = {}, fonte = "palbox", pals = {}, bases = {}, menu = nil,
            sujoS = true, sujoB = true, msg = "", cache = {} }
P.busca = Q

local function milhar(n)
    local s = tostring(math.floor(n or 0))
    local r2 = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r2:gsub("^,", ""))
end
local function redesenhar() if P.ui and P.menu and P.menu.aberto then pcall(P.ui.montar) end end

-- ------------------------------------------------------------------ habilidades = tipos de efeito das passivas (todos os existentes)
-- trabalhos dos pals (nome no jogo, rotulo)
local TRAB = {
    { "Seeding", "Planting" }, { "Watering", "Watering" }, { "Collection", "Gathering" }, { "Deforest", "Lumbering" },
    { "Mining", "Mining" }, { "Handcraft", "Handiwork" }, { "EmitFlame", "Kindling" }, { "GenerateElectricity", "Generating" },
    { "Cool", "Cooling" }, { "Transport", "Transporting" }, { "ProductMedicine", "Medicine" }, { "OilExtraction", "Oil" },
    { "MonsterFarm", "Ranching" },
}
local ELEM = { "Normal", "Fire", "Water", "Leaf", "Electricity", "Ice", "Earth", "Dark", "Dragon" }
local ELEM_ROT = { Normal = "Neutral", Fire = "Fire", Water = "Water", Leaf = "Grass", Electricity = "Electric", Ice = "Ice",
    Earth = "Ground", Dark = "Dark", Dragon = "Dragon" }
local STATS = { { "hp", "HP" }, { "atk", "Attack" }, { "def", "Defense" }, { "work", "Work speed" } }

-- ------------------------------------------------------------------ efeitos das passivas (DT_PassiveSkill_Main, lido uma vez)
local EFC, ENUM = nil, {}
-- A leitura da tabela inteira (8 propriedades por linha) levava segundos de uma vez so. Agora e feita em FATIAS com orcamento de
-- tempo (efeitosFatia): o aquecimento roda aos poucos em segundo plano e, se alguem pedir antes de acabar, termina de uma vez.
local efSlice = nil
local function efeitosFatia(orcMs)
    if EFC then return true end
    local st = efSlice
    if not st then
        st = { EF = {}, n = 0, pos = 0 }
        efSlice = st
        local en = P.safe(function() return StaticFindObject("/Script/Pal.EPalPassiveSkillEffectType") end)
        if P.valid(en) then pcall(function() en:ForEachName(function(nm, val) ENUM[P.num(val)] = (nm:ToString():gsub("^.*::", "")) end) end) end
    end
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main.DT_PassiveSkill_Main") end)
    local parou, idx, t0 = false, 0, nil
    if P.valid(dt) then
        pcall(function() dt:ForEachRow(function(nm, row)
            idx = idx + 1
            if idx <= st.pos or parou then return end
            if t0 and (os.clock() - t0) * 1000 > orcMs then parou = true; return end   -- pular linhas ja vistas nao conta no orcamento
            if not t0 then t0 = os.clock() end
            st.pos = idx
            local id = type(nm) == "string" and nm or P.safe(function() return nm:ToString() end)
            if not id then return end
            local e = {}
            for i = 1, 4 do
                local tp = ENUM[P.num(P.safe(function() return row["EffectType" .. i] end))]
                if tp and tp ~= "no" and tp ~= "None" then                  -- sem tipo: nao le o valor (metade das leituras)
                    local v = P.num(P.safe(function() return row["EffectValue" .. i] end)) or 0
                    if v ~= 0 then e[tp] = (e[tp] or 0) + v end
                end
            end
            if next(e) then st.EF[id] = e; st.n = st.n + 1 end
        end) end)
    end
    if parou then return false end
    efSlice = nil
    if st.n > 0 then EFC = st.EF end
    P.log(string.format("busca: efeitos de %d passivas lidos (enum com %d tipos)", st.n, (function() local c = 0; for _ in pairs(ENUM) do c = c + 1 end; return c end)()))
    return true, st.EF
end
local function efeitos()
    if EFC then return EFC end
    local _, EF = efeitosFatia(1e9)
    return EF or {}
end
-- aquecimento em segundo plano: 7 ms por passo, um passo a cada 220 ms, so com o mundo carregado
local function aquecerEfeitos()
    if EFC then return end
    if P.carregando then ExecuteWithDelay(2000, function() ExecuteInGameThread(aquecerEfeitos) end); return end
    local ok, fim = pcall(efeitosFatia, 12)
    if ok and fim then
        if P._aoAquecerEfeitos then pcall(P._aoAquecerEfeitos) end
        return
    end
    ExecuteWithDelay(130, function() ExecuteInGameThread(aquecerEfeitos) end)
end
ExecuteWithDelay(30000, function() ExecuteInGameThread(aquecerEfeitos) end)
local function valorTipo(tp, id)
    local e = efeitos()[id]
    return e and e[tp] or 0
end
-- rotulo legivel e categoria de cada tipo de efeito
local okD, DESC = pcall(require, "dados_passivas_desc")
local TXT = (okD and type(DESC) == "table" and DESC.tipos) or {}
local function rotTipo(tp)
    local m = TXT[tp]
    if m then
        m = m:gsub("%s*{[^}]*}%s*%%?", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        if m ~= "" then return m end
    end
    local n = tp:gsub("_", " "):gsub("(%l)(%u)", "%1 %2")
    return n
end
local CATS = { "Combat", "Work & base", "Movement", "Drops & economy", "Elements & status", "Survival & carry", "Other" }
local PADROES = {   -- na ordem: o primeiro que casar decide
    { 4, { "Drop", "Gain", "Shop", "Expedition", "Capture", "Exp_", "Money", "Gold", "Sell", "Salvage", "Fishing" } },
    { 2, { "WorkSuitability", "CraftSpeed", "Farm", "Lab", "Oil", "Breed", "Egg", "Hatch", "Collect", "Work", "Mining", "Build", "Repair", "BaseCamp", "Cook", "Product", "Pal_Work" } },
    { 5, { "AdditionalEffect", "Resist", "Element", "Burn", "Freeze", "Poison", "Shock", "Stun", "Wet", "Dark", "Ivy", "Muddy", "Weather", "Heat", "Cold", "Temperature" } },
    { 3, { "MoveSpeed", "Swim", "Climb", "Jump", "Glid", "Dash", "SP_", "Stamina", "Sprint" } },
    { 6, { "Stomatch", "Hunger", "Sanity", "Weight", "Inventory", "Carry", "Regene", "Corruption", "Sleep", "Rest" } },
    { 1, { "Attack", "Defense", "Defence", "MaxHP", "Shot", "Melee", "Damage", "Weak", "Reload", "Bullet", "Explos", "Skill", "CoolTime", "Accuracy", "Aim", "Dodge", "Avoid", "Critical", "Parry", "Armor", "Shield" } },
}
local function catDe(tp)
    for _, pr in ipairs(PADROES) do
        for _, pat in ipairs(pr[2]) do if tp:find(pat, 1, true) then return pr[1] end end
    end
    return 7
end
local TIPOS = nil
local function tipos()
    if TIPOS then return TIPOS end
    local lista = {}
    local seen = {}
    for _, e in pairs(efeitos()) do
        for tp, v in pairs(e) do
            if v > 0 and not seen[tp] then seen[tp] = true; lista[#lista + 1] = { tp = tp, rot = rotTipo(tp), cat = catDe(tp) } end
        end
    end
    table.sort(lista, function(a, b)
        if a.cat ~= b.cat then return a.cat < b.cat end
        return a.rot:lower() < b.rot:lower()
    end)
    P.log("busca: " .. #lista .. " tipos de habilidade classificados")
    if #lista > 0 then TIPOS = lista end
    return lista
end
P._aoAquecerEfeitos = function() if not TIPOS then pcall(tipos) end end
local ROT = {}
local function rotDe(tp) if not ROT[tp] then ROT[tp] = rotTipo(tp) end return ROT[tp] end
local function fmtV(v)
    if math.abs(v - math.floor(v + 0.5)) < 0.05 then return string.format("%+d", math.floor(v + 0.5)) end
    return string.format("%+.1f", v)
end

-- ------------------------------------------------------------------ interface comum
local function grade(D, itens, x0, y, larg, alt, porLinha, rotulo, ligado, clique)
    local gap = 6
    for i, it in ipairs(itens) do
        local cx = x0 + ((i - 1) % porLinha) * (larg + gap)
        local cy = y + math.floor((i - 1) / porLinha) * (alt + gap)
        D.botao(cx, cy, larg, alt, rotulo(it), ligado(it), function() clique(it) end)
    end
    return y + math.ceil(#itens / porLinha) * (alt + gap)
end
local function contar(set) local n = 0; for _ in pairs(set) do n = n + 1 end; return n end
-- menu "Passive skills": categorias + tipos, escolhe quantos quiser (alvo = conjunto que recebe as marcas)
local function menuTipos(D)
    local m = Q.menu
    if not m then return false end
    local t, botao, caixa, U = D.t, D.botao, D.caixa, D.U
    caixa(24, 120, U.W - 48, U.H - 140, "faixa", "ouro")
    t("titulo", 40, 130, 1.0, "Passive skills")
    botao(U.W - 460, 124, 200, 38, "< Back", false, function() Q.voltarMenu() end)
    botao(U.W - 250, 124, 200, 38, "Confirm (Y)", false, function() Q.menu = nil end)
    t("textoSuave", 40, 162, 0.85, string.format("Pick any number (click again to remove). Picked: %d", contar(m.alvo)))
    local cats = {}
    for i, nm in ipairs(CATS) do cats[i] = { i, nm } end
    local xx = 40
    for _, c in ipairs(cats) do
        botao(xx, 190, 134, 34, c[2]:sub(1, 11), m.cat == c[1], function() m.cat = c[1]; m.pag = 1 end)
        xx = xx + 140
    end
    local lista = {}
    for _, it in ipairs(tipos()) do if it.cat == m.cat then lista[#lista + 1] = it end end
    local POR = 36
    local paginas = math.max(1, math.ceil(#lista / POR))
    if m.pag > paginas then m.pag = paginas end
    for k = 1, POR do
        local it = lista[(m.pag - 1) * POR + k]
        if not it then break end
        local col, lin = (k - 1) % 3, math.floor((k - 1) / 3)
        local nm = it.rot
        if #nm > 28 then nm = nm:sub(1, 27) .. "." end
        botao(40 + col * 326, 236 + lin * 38, 318, 34, nm, m.alvo[it.tp] == true, function()
            m.alvo[it.tp] = (not m.alvo[it.tp]) or nil
            if m.surg then Q.sujoS = true else Q.sujoB = true end
        end)
    end
    local by = U.H - 74
    botao(40, by, 60, 44, " <", false, function() m.pag = math.max(1, m.pag - 1) end)
    t("texto", 112, by + 10, 0.95, string.format("%d / %d", m.pag, paginas))
    botao(196, by, 60, 44, " >", false, function() m.pag = math.min(paginas, m.pag + 1) end)
    botao(U.W - 680, by, 200, 44, "Clear", false, function()
        for k in pairs(m.alvo) do m.alvo[k] = nil end
        if m.surg then Q.sujoS = true else Q.sujoB = true end
    end)
    botao(U.W - 460, by, 200, 44, "< Back", false, function() Q.voltarMenu() end)
    botao(U.W - 250, by, 200, 44, "Confirm (Y)", false, function() Q.menu = nil end)
    return true
end
local function abrirMenu(alvo, surg)
    local snap = {}
    for k, v in pairs(alvo) do snap[k] = v end
    Q.menu = { alvo = alvo, surg = surg, cat = 1, pag = 1, snap = snap }
end
function Q.voltarMenu()            -- Back: descarta o que foi marcado desde que abriu o menu
    local m = Q.menu
    if m and m.snap then
        for k in pairs(m.alvo) do m.alvo[k] = nil end
        for k, v in pairs(m.snap) do m.alvo[k] = v end
        if m.surg then Q.sujoS = true else Q.sujoB = true end
    end
    Q.menu = nil
end
local function resumoTipos(set)
    local l = {}
    for tp in pairs(set) do l[#l + 1] = rotDe(tp) end
    table.sort(l)
    local tx = table.concat(l, ", ")
    if #tx > 100 then tx = tx:sub(1, 99) .. "." end
    return tx
end

-- ------------------------------------------------------------------ SURGERYTABLE
local mesaCache = nil
local function calcularSurg()
    Q.sujoS = false
    Q.rankS = {}
    local hs = {}
    for tp in pairs(Q.habSurg) do hs[#hs + 1] = tp end
    table.sort(hs)
    if #hs == 0 then return end
    mesaCache = mesaCache or (P.grausMesaLista and P.grausMesaLista()) or {}
    local itens, max = {}, {}
    for _, id in ipairs(mesaCache) do
        local v, qtd = {}, 0
        for i, tp in ipairs(hs) do
            v[i] = valorTipo(tp, id)
            if v[i] > 0 then qtd = qtd + 1; if v[i] > (max[i] or 0) then max[i] = v[i] end end
        end
        if qtd > 0 then itens[#itens + 1] = { id = id, v = v, qtd = qtd } end   -- sem nenhuma das habilidades: fora da lista
    end
    for _, it in ipairs(itens) do
        local s = 0
        for i = 1, #hs do if it.v[i] > 0 then s = s + it.v[i] / max[i] end end
        it.score = s
    end
    table.sort(itens, function(a, b)
        if a.qtd ~= b.qtd then return a.qtd > b.qtd end            -- quem tem mais das habilidades escolhidas vem antes (nenhuma e ignorada)
        if a.score ~= b.score then return a.score > b.score end
        return (P.grausNome(a.id) or a.id) < (P.grausNome(b.id) or b.id)
    end)
    Q.rankS, Q.hsS = itens, hs
end

-- SurgeryTable: pals do grupo (com as passivas de cada um); escolhe o espaco, depois a passiva nova (lista filtrada por habilidade).
-- Mesmo preco da mesa de cirurgia do jogo (gold), mesma fila de aplicacao da aba Palbox.
Q.cirPag = 1
function Q.aplicarPend()
    local pe = Q.pend
    Q.pend = nil
    if pe and P.grausNovaFila then P.grausNovaFila({ pe.op }, function(m) Q.msgS = m end) end
end
local function listaMesa()
    mesaCache = mesaCache or (P.grausMesaLista and P.grausMesaLista()) or {}
    return mesaCache
end
function P.buscaRanqueada()                    -- ids da mesa que tem as habilidades marcadas (melhores primeiro); usado no seletor da aba Palbox
    if Q.sujoS then calcularSurg() end
    local l = {}
    for _, it in ipairs(Q.rankS or {}) do l[#l + 1] = it.id end
    return l
end
function P.buscaHabSurg() return Q.habSurg end
function P.buscaAbrirSurg() abrirMenu(Q.habSurg, true) end

function P.abaCirurgia(D)
    local t, r, botao, caixa, area, U = D.t, D.r, D.botao, D.caixa, D.area, D.U
    if menuTipos(D) then return end
    if not P.grausPassivas or not P.lotePalsEquipe then t("texto", 40, 140, 1.0, "Surgery table data not loaded"); return end
    local pals = P.lotePalsEquipe() or {}
    t("texto", 40, 126, 0.95, "Party Pals: click the slot to change, then pick the new passive. Same prices as the Surgery Table.")
    local y = 156
    if #pals == 0 then t("textoSuave", 40, y, 0.95, "No Pals in the party.") end
    for pi, p in ipairs(pals) do
        r("faixa", 24, y - 4, U.W - 48, 46)
        t("texto", 36, y + 6, 0.85, (p.nome or "?"):sub(1, 16))
        local atuais = P.grausPassivas(p.ip)
        for i = 1, 4 do
            local id = atuais[i]
            local nm = (id and id ~= "None") and P.grausNome(id) or "(empty)"
            if #nm > 21 then nm = nm:sub(1, 20) .. "." end
            botao(220 + (i - 1) * 200, y, 192, 38, nm, Q.cirPal == pi and Q.cirSlot == i, function() Q.cirPal, Q.cirSlot, Q.pend, Q.cirPag = pi, i, nil, 1 end)
        end
        y = y + 50
    end
    local y0 = 414
    botao(24, y0, 300, 34, string.format("Passive skills (%d)", contar(Q.habSurg)), contar(Q.habSurg) > 0, function() abrirMenu(Q.habSurg, true); Q.cirPag = 1 end)
    if contar(Q.habSurg) > 0 then
        t("textoSuave", 336, y0 + 8, 0.8, resumoTipos(Q.habSurg):sub(1, 60))
        botao(U.W - 174, y0, 150, 34, "Clear", false, function() for k in pairs(Q.habSurg) do Q.habSurg[k] = nil end; Q.sujoS = true; Q.cirPag = 1 end)
    else
        t("textoSuave", 336, y0 + 8, 0.8, "Pick abilities to list only passives that have them (best first)")
    end
    local p = Q.cirPal and pals[Q.cirPal]
    local atuais = p and P.grausPassivas(p.ip) or {}
    local slot = Q.cirSlot
    if not p then
        t("textoSuave", 40, y0 + 46, 0.9, "Click a slot above to choose which passive to replace.")
    else
        local cur = atuais[slot]
        t("texto", 40, y0 + 46, 0.9, string.format("%s - slot %d: %s", (p.nome or "?"):sub(1, 16), slot, (cur and cur ~= "None") and P.grausNome(cur) or P.T("empty")))
    end
    -- confirmacao
    if Q.pend then
        local pe = Q.pend
        caixa(24, y0 + 80, U.W - 48, 150, "cartao", "ouro")
        t("aviso", 40, y0 + 94, 0.95, pe.texto)
        if P.grausPalSolto and p and P.grausPalSolto(p) then t("aviso", 40, y0 + 124, 0.85, "Pal is summoned: put it back in its ball first, then call it out again.") end
        botao(40, y0 + 160, 260, 44, "OK (Y)", false, function() Q.aplicarPend() end)
        botao(320, y0 + 160, 260, 44, "Cancel (B)", false, function() Q.pend = nil end)
        if Q.msgS and Q.msgS ~= "" then t("info", 40, y0 + 212, 0.85, Q.msgS) end
        return
    end
    -- lista de passivas
    local itens
    if next(Q.habSurg) then
        if Q.sujoS then calcularSurg() end
        itens = Q.rankS or {}
    else
        itens = {}
        for _, id in ipairs(listaMesa()) do itens[#itens + 1] = { id = id, v = {} } end
    end
    local POR = 5
    local pags = math.max(1, math.ceil(#itens / POR))
    Q.cirPag = math.min(math.max(1, Q.cirPag), pags)
    botao(U.W - 250, y0 + 38, 50, 34, " <", false, function() Q.cirPag = math.max(1, Q.cirPag - 1) end)
    t("texto", U.W - 190, y0 + 44, 0.9, Q.cirPag .. " / " .. pags)
    botao(U.W - 120, y0 + 38, 50, 34, " >", false, function() Q.cirPag = math.min(pags, Q.cirPag + 1) end)
    do
        local curR = p and atuais[slot]
        if curR and curR ~= "None" then
            local precoR = P.PRECO_APAGAR or 500000
            botao(U.W - 540, y0 + 38, 280, 34, P.TF("Remove passive - %s G", milhar(precoR)), false, function()
                if P.loteNivelJogador and P.loteNivelJogador() < 38 then Q.msgS = string.format("Surgery table unlocks at player level 38 (you are %d).", P.loteNivelJogador()); return end
                local gold = P.safe(function() return P.loteTotalItem("Money") end) or 0
                if gold < precoR then Q.msgS = P.TF("Not enough gold (%s G needed)", milhar(precoR)); return end
                Q.msgS = ""
                Q.pend = { texto = string.format("Pay %s G: remove %s from slot %d of %s ?", milhar(precoR), P.grausNome(curR), slot, p.nome or "?"),
                    op = { p = p, slot = slot, de = curR, para = "None", item = "Money", n = precoR } }
            end)
        end
    end
    local ly = y0 + 80
    for k = 1, POR do
        local it = itens[(Q.cirPag - 1) * POR + k]
        if not it then break end
        local id = it.id
        local on = p and atuais[slot] == id
        caixa(24, ly, U.W - 48, 34, on and "abaOn" or "botao", on and "ouro" or "borda")
        local nm = P.grausNome(id) or id
        if #nm > 30 then nm = nm:sub(1, 29) .. "." end
        t(on and "textoEscuro" or "texto", 36, ly + 6, 0.85, nm)
        local partes = {}
        for j, tp in ipairs(Q.hsS or {}) do
            if next(Q.habSurg) and (it.v[j] or 0) > 0 then partes[#partes + 1] = rotDe(tp) .. " " .. fmtV(it.v[j]) end
        end
        local tx = table.concat(partes, "   ")
        if #tx > 62 then tx = tx:sub(1, 61) .. "." end
        t(on and "textoEscuro" or "textoSuave", 340, ly + 8, 0.8, tx)
        local preco = P.grausMesa and P.grausMesa[id] or 0
        t(on and "textoEscuro" or "info", U.W - 180, ly + 8, 0.8, milhar(preco) .. " G")
        area(24, ly, U.W - 48, 34, function()
            if not p then Q.msgS = "Pick a Pal slot first"; return end
            if P.loteNivelJogador and P.loteNivelJogador() < 38 then Q.msgS = string.format("Surgery table unlocks at player level 38 (you are %d).", P.loteNivelJogador()); return end
            local base = P.grausBase(id)
            for j, x in ipairs(atuais) do
                if j ~= slot and x ~= "None" and P.grausBase(x) == base then Q.msgS = P.TF("%s already has %s", p.nome or P.T("This Pal"), nm); return end
            end
            local gold = P.safe(function() return P.loteTotalItem("Money") end) or 0
            if gold < preco then Q.msgS = P.TF("Not enough gold (%s G needed)", milhar(preco)); return end
            Q.msgS = ""
            Q.pend = { texto = string.format("Pay %s G: slot %d of %s becomes %s ?", milhar(preco), slot, p.nome or "?", P.grausNome(id)),
                op = { p = p, slot = slot, de = atuais[slot] or "None", para = id, item = "Money", n = preco, novo = (atuais[slot] == nil) } }
        end)
        ly = ly + 38
    end
    if Q.msgS and Q.msgS ~= "" then t("info", 40, ly + 2, 0.85, Q.msgS) end
end

-- ------------------------------------------------------------------ PALBOXSEARCH: dados dos pals
local ESP, ENUM_EL = nil, {}
local function especies()
    if ESP then return ESP end
    ESP = {}
    local en = P.safe(function() return StaticFindObject("/Script/Pal.EPalElementType") end)
    if P.valid(en) then pcall(function() en:ForEachName(function(nm, val) ENUM_EL[P.num(val)] = (nm:ToString():gsub("^.*::", "")) end) end) end
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Character/DT_PalMonsterParameter.DT_PalMonsterParameter") end)
    local n = 0
    if P.valid(dt) then
        pcall(function() dt:ForEachRow(function(nm, row)
            local id = type(nm) == "string" and nm or P.safe(function() return nm:ToString() end)
            if not id then return end
            local e = { trab = {}, el = {} }
            for _, w in ipairs(TRAB) do
                e.trab[w[1]] = P.num(P.safe(function() return row["WorkSuitability_" .. w[1]] end)) or 0
            end
            for i = 1, 2 do
                local en1 = ENUM_EL[P.num(P.safe(function() return row["ElementType" .. i] end))]
                if en1 and en1 ~= "None" then e.el[#e.el + 1] = en1 end
            end
            ESP[id:lower()] = e; n = n + 1
        end) end)
    end
    P.log("busca: " .. n .. " especies lidas")
    return ESP
end
local function especieDe(cid)
    local E = especies()
    local k = (cid or ""):lower()
    return E[k] or E[k:gsub("^%a+_", "")] or nil
end

local function guidS(g)
    local function n(c) return P.num(P.safe(function() return g[c] end)) or 0 end
    return string.format("%x-%x-%x-%x", n("A") % 2^32, n("B") % 2^32, n("C") % 2^32, n("D") % 2^32)
end
local ENUM_WS = nil
local function enumTrab()
    if ENUM_WS then return ENUM_WS end
    ENUM_WS = {}
    local en = P.safe(function() return StaticFindObject("/Script/Pal.EPalWorkSuitability") end)
    if P.valid(en) then pcall(function() en:ForEachName(function(nm, val)
        ENUM_WS[(nm:ToString():gsub("^.*::", ""))] = P.num(val)
    end) end) end
    return ENUM_WS
end
local logStat = 0
local function numFn(ip, nm)
    return P.safe(function()
        local x = ip[nm](ip)
        local v = P.num(x)
        if v then return v, false end
        v = P.num(x.Value)
        return v, true
    end)
end
local function lerPal(ip, lugar, extra)
    local sp = P.safe(function() return ip.SaveParameter end)
    local cid = P.safe(function() return sp.CharacterID:ToString() end) or "?"
    local nick = P.safe(function() return sp.NickName:ToString() end)
    local nome = (nick and nick ~= "" and not nick:find("[\128-\255]")) and nick or P.nomePal(cid)
    local nivel = P.num(P.safe(function() return sp.Level end)) or 0
    local pass = {}
    for _, p in ipairs(P.safe(function() return P.passivasDe(ip) end) or {}) do pass[#pass + 1] = p.id end
    local key
    do
        local g = P.safe(function() return ip.IndividualId.InstanceId end)
        if g then key = "v2|" .. guidS(g) .. "|" .. nivel .. "|" .. (P.num(P.safe(function() return sp.Rank end)) or 0) .. "|" .. table.concat(pass, ",") end
    end
    local hit = key and Q.cache[key]
    if hit then                                   -- pal ja lido e sem mudanca (nivel, condensacao, passivas): reaproveita
        local c = {}
        for k, v in pairs(hit) do c[k] = v end
        c.lugar, c.sl, c.base = lugar, nil, nil
        for k, v in pairs(extra or {}) do c[k] = v end
        return c
    end
    local function maior(nm)           -- valor real (com passivas/bonus) quando o jogo calcula; senao o base
        local base, fixo = numFn(ip, nm)
        local buff, fixoB = numFn(ip, nm .. "_withBuff")
        if buff and buff > (base or 0) then return buff, fixoB end
        return base, fixo
    end
    local hp, hpFixo = maior("GetMaxHP")
    local atk = maior("GetShotAttack")
    local def = maior("GetDefense")
    local work = numFn(ip, "GetCraftSpeed") or numFn(ip, "GetWorkSpeed")
    if hp and hpFixo then hp = hp / 1000 end
    local sp2 = especieDe(cid)
    local trab, E = {}, enumTrab()
    for _, w in ipairs(TRAB) do
        local lv = E[w[1]] and P.num(P.safe(function() return ip:GetWorkSuitabilityRank(E[w[1]]) end)) or nil   -- nivel real (com passivas)
        if lv == nil then
            lv = sp2 and sp2.trab[w[1]] or 0
            for _, id in ipairs(pass) do lv = lv + valorTipo("WorkSuitabilityAddRank_" .. w[1], id) end
        end
        if lv > 0 then trab[w[1]] = lv end
    end
    -- Work speed bruto (a conta do proprio jogo: velocidade base x bonus de passivas), nao a aptidao por trabalho
    local base = work
    local buff = P.num(P.safe(function() return ip:GetCraftSpeed_withBuff() end))
    if buff and buff > 0 then work = buff end
    if logStat < 8 then
        local taxa = P.num(P.safe(function() return ip:GetCraftSpeedBuffRate() end))
        local tal = P.num(P.safe(function() return sp.Talent_Work end))
        local rk = P.num(P.safe(function() return sp.Rank_CraftSpeed end))
        P.log(string.format("busca: work %s lv%d base=%s withBuff=%s taxaBuff=%s Talent_Work=%s Rank_CraftSpeed=%s", nome, nivel, tostring(base), tostring(buff), tostring(taxa), tostring(tal), tostring(rk)))
    end
    if logStat < 8 then
        logStat = logStat + 1
        P.log(string.format("busca: amostra %s lv%d hp=%s atk=%s def=%s work=%s passivas=%d", nome, nivel, tostring(hp), tostring(atk), tostring(def), tostring(work), #pass))
    end
    local p = { nome = nome, nivel = nivel, lugar = lugar, pass = pass, hp = hp or 0, atk = atk or 0, def = def or 0, work = work or 0,
        trab = trab, el = sp2 and sp2.el or {} }
    for k, v in pairs(extra or {}) do p[k] = v end
    if key then Q.cache[key] = p end
    return p
end

-- ------------------------------------------------------------------ varredura (em pedacos para nao travar)
local function listarBases()
    local out = {}
    local bs = P.safe(function() return FindAllOf("PalBaseCampModel") end) or {}
    local ids = {}
    for _, camp in ipairs(bs) do
        if P.valid(camp) then ids[#ids + 1] = { camp = camp, id = guidS(P.safe(function() return camp.ID end)) } end
    end
    table.sort(ids, function(a, b) return a.id < b.id end)
    for i, b in ipairs(ids) do
        local nome = P.bases and P.bases.nomeCamp and P.bases.nomeCamp(b.camp, bs)
        if not nome then
            nome = P.safe(function() return b.camp:GetBaseCampName():ToString() end)
            if not (type(nome) == "string" and nome ~= "" and not nome:find("[\128-\255]")) then nome = P.TF("Base %d", i) end
        end
        local cont = P.safe(function() return b.camp.WorkerDirector.CharacterContainer end)
        local pals, total = {}, 0
        if P.valid(cont) then
            pcall(function() cont.SlotArray:ForEach(function(_, e)
                local s = e:get()
                if not P.valid(s) then return end
                total = total + 1
                local h = P.safe(function() return s:GetHandle() end)
                local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
                if P.valid(ip) then pals[#pals + 1] = lerPal(ip, nome, { base = nome }) end
            end) end)
        end
        out[#out + 1] = { nome = nome, total = total, pals = pals, camp = b.camp, id = b.id }
    end
    return out
end

-- impressao digital barata das bases (pals ocupando slots): muda quando um pal entra/sai de uma base
local function huella()
    local partes = {}
    local bs = P.safe(function() return FindAllOf("PalBaseCampModel") end) or {}
    for _, camp in ipairs(bs) do
        if P.valid(camp) then
            local cont = P.safe(function() return camp.WorkerDirector.CharacterContainer end)
            local n = 0
            if P.valid(cont) then
                pcall(function() cont.SlotArray:ForEach(function(_, e)
                    local sl = e:get()
                    if not P.valid(sl) then return end
                    local h = P.safe(function() return sl:GetHandle() end)
                    if P.valid(h) and P.valid(P.safe(function() return h:TryGetIndividualParameter() end)) then n = n + 1 end
                end) end)
            end
            partes[#partes + 1] = n
        end
    end
    table.sort(partes)
    return table.concat(partes, ",")
end

-- apelido de base mudou: atualiza os nomes ja lidos sem varrer de novo
function Q.nomes()
    local B = P.bases
    if not (B and B.nomeCamp) then return end
    local bs = P.safe(function() return FindAllOf("PalBaseCampModel") end) or {}
    for _, b in ipairs(Q.bases) do
        local velho = b.nome
        local novo = P.valid(b.camp) and B.nomeCamp(b.camp, bs) or velho
        if novo ~= velho then
            b.nome = novo
            if Q.fonte == velho then Q.fonte = novo end
            for _, p in ipairs(b.pals) do
                if p.lugar == velho then p.lugar = novo end
                if p.base == velho then p.base = novo end
            end
        end
    end
    Q.sujoB = true
    redesenhar()
end

function Q.escanear(forcar)
    if Q.ocupado then return end
    Q.ocupado = true
    if forcar then Q.cache = {} end               -- botao Scan: le tudo de novo; o auto-refresh reaproveita pals sem mudanca
    Q.msg = "Scanning bases..."
    redesenhar()
    P.noJogo(function()
        especies(); efeitos()
        local novos, novasBases = {}, Q.bases
        local okB, b = pcall(listarBases)
        if okB then novasBases = b else P.log("busca: erro nas bases: " .. tostring(b)) end
        Q.bases = novasBases
        local pg = 0
        local PAGS_POR_PASSO = 4
        local function passo()
            local ate = math.min(32, pg + PAGS_POR_PASSO)
            while pg < ate do
                pg = pg + 1
                local lista = P.lotePalsPagina and P.safe(function() return P.lotePalsPagina(pg) end)
                if lista then
                    for _, p in ipairs(lista) do
                        local ok, e = pcall(function() novos[#novos + 1] = lerPal(p.ip, string.format("Palbox p%d", pg), { sl = p.sl }) end)
                        if not ok then P.log("busca: erro lendo pal: " .. tostring(e)) end
                    end
                end
            end
            if pg >= 32 then
                Q.pals = novos
                Q.ocupado = false
                Q.huella = huella()
                Q.sujoB = true
                Q.msg = string.format("Scanned %d Palbox Pal(s) and %d base(s).", #Q.pals, #Q.bases)
                P.log("busca: " .. Q.msg)
                redesenhar()
                return
            end
            Q.msg = string.format("Scanning Palbox... page %d/32", pg)
            redesenhar()
            ExecuteWithDelay(10, function() ExecuteInGameThread(passo) end)
        end
        passo()
    end)
end

-- ------------------------------------------------------------------ PALBOXSEARCH: filtro e ordem
local function fontePals()
    if Q.fonte == "palbox" then return Q.pals end
    if Q.fonte == "tudo" then
        local t2 = {}
        for _, p in ipairs(Q.pals) do t2[#t2 + 1] = p end
        for _, b in ipairs(Q.bases) do for _, p in ipairs(b.pals) do t2[#t2 + 1] = p end end
        return t2
    end
    for _, b in ipairs(Q.bases) do if b.nome == Q.fonte then return b.pals end end
    return {}
end
local function calcularBusca()
    Q.sujoB = false
    local hs, ss, ts, es = {}, {}, {}, {}
    for tp in pairs(Q.habBusca) do hs[#hs + 1] = tp end
    table.sort(hs)
    for _, s in ipairs(STATS) do if Q.stats[s[1]] then ss[#ss + 1] = s[1] end end
    for _, w in ipairs(TRAB) do if Q.trab[w[1]] then ts[#ts + 1] = w[1] end end
    for _, e in ipairs(ELEM) do if Q.elem[e] then es[#es + 1] = e end end
    local out, max = {}, {}
    for _, p in ipairs(fontePals()) do
        local ok = true
        for _, w in ipairs(ts) do if (p.trab[w] or 0) <= 0 then ok = false; break end end
        if ok and #es > 0 then
            ok = false
            for _, e in ipairs(p.el) do if Q.elem[e] then ok = true; break end end
        end
        local hv, qtd = {}, 0
        if ok and #hs > 0 then
            for i, tp in ipairs(hs) do
                local s = 0
                for _, id in ipairs(p.pass) do s = s + valorTipo(tp, id) end
                hv[i] = s
                if s > 0 then qtd = qtd + 1; if s > (max["h" .. i] or 0) then max["h" .. i] = s end end
            end
            if qtd == 0 then ok = false end                     -- pediu habilidades e o pal nao tem nenhuma
        end
        if ok then
            p.hv, p.qtd = hv, qtd
            for _, s in ipairs(ss) do if (p[s] or 0) > (max[s] or 0) then max[s] = p[s] end end
            for _, w in ipairs(ts) do if (p.trab[w] or 0) > (max["w" .. w] or 0) then max["w" .. w] = p.trab[w] end end
            out[#out + 1] = p
        end
    end
    for _, p in ipairs(out) do
        local sc = 0
        for i = 1, #hs do if (p.hv[i] or 0) > 0 then sc = sc + p.hv[i] / max["h" .. i] end end
        for _, s in ipairs(ss) do if (max[s] or 0) > 0 then sc = sc + (p[s] or 0) / max[s] end end
        for _, w in ipairs(ts) do if (max["w" .. w] or 0) > 0 then sc = sc + (p.trab[w] or 0) / max["w" .. w] end end   -- trabalhos: do maior nivel ao menor
        p.score = sc
    end
    table.sort(out, function(a, b)
        if (a.qtd or 0) ~= (b.qtd or 0) then return (a.qtd or 0) > (b.qtd or 0) end
        if a.score ~= b.score then return a.score > b.score end
        return a.nome < b.nome
    end)
    Q.res, Q.hsB, Q.ssB, Q.tsB = out, hs, ss, ts
end

local function nomeStat(k) for _, s in ipairs(STATS) do if s[1] == k then return P.T(s[2]) end end return k end
local function rotTrab(id) for _, w in ipairs(TRAB) do if w[1] == id then return P.T(w[2]) end end return id end

local corpoBusca
function P.abaBusca(D)
    corpoBusca(D)
    local B = P.bases
    if B and B.digitando and (B.digitando.alvo == "base" or B.digitando.alvo == "gnovo" or B.digitando.alvo == "grupo") and D.U.teclado then D.U.teclado() end
end
corpoBusca = function(D)
    local t, botao, caixa, area, U = D.t, D.botao, D.caixa, D.area, D.U
    local function S() Q.sujoB = true end
    if menuTipos(D) then return end
    local y = 128
    -- fonte
    botao(24, y, 200, 36, Q.ocupado and "Scanning..." or "Scan / refresh", false, function() Q.escanear(true) end)
    t(Q.ocupado and "aviso" or "textoSuave", 240, y + 8, 0.85, Q.msg ~= "" and Q.msg or "Scan once to read the Palbox and every base (works from far away).")
    y = y + 46
    local fontes = { { "palbox", "Palbox" }, { "tudo", "Everything" } }
    for _, b in ipairs(Q.bases) do fontes[#fontes + 1] = { b.nome, b.nome:sub(1, 16) .. string.format(" %d/%d", #b.pals, b.total) } end
    y = grade(D, fontes, 24, y, 242, 34, 4, function(f) return f[2] end, function(f) return Q.fonte == f[1] end,
        function(f) Q.fonte = f[1]; Q.det = nil; S() end)
    y = y + 4
    -- formacoes do time (o bloqueio de expedicao vale para todo pal salvo aqui ou nos perfis de base)
    do
        local PB = P.bases
        if PB and PB.grupos then
            local dg = PB.digitando
            t("texto", 24, y, 0.9, "Party formations (saved Pals are never picked for expeditions)")
            y = y + 26
            local novo = dg and dg.alvo == "gnovo"
            caixa(24, y, 380, 36, novo and "faixa" or "botao", novo and "ouro" or "borda")
            t(novo and "texto" or "textoSuave", 36, y + 8, 0.85, novo and (dg.texto .. "_") or "Click to name (optional)")
            area(24, y, 380, 36, function() PB.digitando = { alvo = "gnovo", texto = "" } end)
            botao(416, y, 260, 36, "Save current party", false, function()
                local nome = (PB.digitando and PB.digitando.alvo == "gnovo") and PB.digitando.texto or nil
                PB.digitando = nil
                P.noJogo(function() PB.grupoSalvar(nome); redesenhar() end)
            end)
            if PB.gmsg ~= "" then t("textoSuave", 690, y + 8, 0.8, PB.gmsg:sub(1, 60)) end
            y = y + 42
            for i, g in ipairs(PB.grupos()) do
                if i > 8 then t("textoSuave", 36, y, 0.85, "..."); y = y + 24; break end
                local ren = dg and dg.alvo == "grupo" and dg.idx == i
                caixa(24, y, U.W - 48, 36, "botao", "borda")
                t(ren and "titulo" or "texto", 36, y + 7, 0.85, ren and (dg.texto .. "_") or PB.textoSeguro(g.nome, "Party " .. i))
                t("textoSuave", 300, y + 8, 0.8, string.format("%d Pals", #g.pals))
                botao(400, y + 2, 90, 32, "Load", false, function() P.noJogo(function() PB.grupoCarregar(i); redesenhar() end) end)
                botao(498, y + 2, 100, 32, "Update", false, function() P.noJogo(function() PB.grupoAtualizar(i); redesenhar() end) end)
                botao(606, y + 2, 100, 32, ren and "OK" or "Rename", ren, function()
                    if ren then PB.grupoRenomear(i, dg.texto); PB.digitando = nil else PB.digitando = { alvo = "grupo", idx = i, texto = g.nome } end
                end)
                local arm = U.apagarArmadoG == i
                botao(714, y + 2, 100, 32, arm and "Confirm" or "Delete", arm, function()
                    if arm then U.apagarArmadoG = nil; P.noJogo(function() PB.grupoApagar(i); redesenhar() end) else U.apagarArmadoG = i end
                end, "vermelho")
                y = y + 40
            end
            y = y + 4
        end
    end
    t("texto", 24, y, 0.9, "Abilities from passives (a Pal needs at least one; best first)")
    y = y + 26
    botao(24, y, 300, 36, string.format("Passive skills (%d)", contar(Q.habBusca)), contar(Q.habBusca) > 0, function() abrirMenu(Q.habBusca, false) end)
    if contar(Q.habBusca) > 0 then t("textoSuave", 336, y + 8, 0.8, resumoTipos(Q.habBusca):sub(1, 70)) end
    y = y + 46
    t("texto", 24, y, 0.9, "Raw stats (highest first)")
    y = y + 26
    y = grade(D, STATS, 24, y, 242, 34, 4, function(s) return s[2] end, function(s) return Q.stats[s[1]] == true end,
        function(s) Q.stats[s[1]] = (not Q.stats[s[1]]) or nil; S() end)
    y = y + 4
    t("texto", 24, y, 0.9, "Work (highest level first; a Pal needs every one you pick)")
    y = y + 26
    y = grade(D, TRAB, 24, y, 242, 34, 4, function(w) return w[2] end, function(w) return Q.trab[w[1]] == true end,
        function(w) Q.trab[w[1]] = (not Q.trab[w[1]]) or nil; S() end)
    y = y + 4
    t("texto", 24, y, 0.9, "Element")
    y = y + 26
    y = grade(D, ELEM, 24, y, 130, 34, 7, function(e) return ELEM_ROT[e] end, function(e) return Q.elem[e] == true end,
        function(e) Q.elem[e] = (not Q.elem[e]) or nil; S() end)
    botao(24, y, 200, 34, "Clear all filters", false, function() Q.habBusca, Q.stats, Q.trab, Q.elem = {}, {}, {}, {}; Q.det = nil; S() end)
    y = y + 48
    if Q.sujoB then calcularBusca() end
    local res = Q.res or {}
    local base
    for _, b in ipairs(Q.bases) do if b.nome == Q.fonte then base = b end end
    if base then
        t("info", 24, y, 0.95, string.format("%s: %d / %d slots used", base.nome, #base.pals, base.total))
        botao(U.W - 190, y - 6, 166, 32, "Rename base", false, function()
            if P.bases and base.id then P.bases.digitando = { alvo = "base", id = base.id, texto = base.nome } end
        end)
        y = y + 30
    end
    -- detalhe do pal clicado
    if Q.det then
        local p = Q.det
        caixa(24, y, U.W - 48, 150, "faixa", "ouro")
        t("titulo", 40, y + 8, 1.0, string.format("%s  Lv %d  (%s)", p.nome, p.nivel, p.lugar))
        t("texto", 40, y + 40, 0.88, string.format("HP %s   Attack %s   Defense %s   Work speed %s", milhar(p.hp), milhar(p.atk), milhar(p.def), milhar(p.work)))
        local tr = {}
        for _, w in ipairs(TRAB) do if (p.trab[w[1]] or 0) > 0 then tr[#tr + 1] = rotTrab(w[1]) .. " " .. math.floor(p.trab[w[1]]) end end
        t("textoSuave", 40, y + 68, 0.85, P.TF("Work: %s", #tr > 0 and table.concat(tr, ", ") or P.T("none")))
        local ps = {}
        for _, id in ipairs(p.pass) do ps[#ps + 1] = P.grausNome(id) or id end
        t("textoSuave", 40, y + 94, 0.85, P.TF("Passives: %s", #ps > 0 and table.concat(ps, ", ") or P.T("none")))
        local el = {}
        for _, e in ipairs(p.el) do el[#el + 1] = ELEM_ROT[e] or e end
        t("textoSuave", 40, y + 120, 0.85, P.TF("Element: %s", #el > 0 and table.concat(el, ", ") or "?"))
        botao(U.W - 170, y + 8, 110, 34, "Close", false, function() Q.det = nil end)
        y = y + 160
        if p.sl and p.lugar and p.lugar:find("^Palbox") then
            botao(24, y, 250, 34, "Send to my party", false, function()
                P.noJogo(function()
                    local ok, err = false, "party service not loaded"
                    if P.bases and P.bases.enviarParaGrupo then ok, err = P.bases.enviarParaGrupo(p.sl) end
                    Q.msg = ok and P.TF("Sending %s to your party...", p.nome) or P.TF("Could not send: %s", P.T(tostring(err)))
                    P.aviso(P.TF("[PalBoxSearch] %s", P.T(Q.msg)), 4,false,{kind="lab",phase="result"})
                    Q.det = nil
                    redesenhar()
                end)
            end)
            y = y + 42
        end
        if p.sl and #Q.bases > 0 then
            t("texto", 24, y + 6, 0.9, "Send this Pal to a base")
            local xx = 250
            for _, b in ipairs(Q.bases) do
                local cheia = #b.pals >= b.total
                botao(xx, y, 220, 34, (b.nome:sub(1, 12)) .. string.format(" %d/%d", #b.pals, b.total), false, function()
                    if cheia then Q.msg = b.nome .. " is full"; return end
                    P.noJogo(function()
                        local ok, err = false, "base service not loaded"
                        if P.bases and P.bases.enviarParaBase then ok, err = P.bases.enviarParaBase(p.sl, b.camp) end
                        Q.msg = ok and P.TF("Sent %s to %s. Updating the lists...", p.nome, b.nome) or P.TF("Could not send: %s", P.T(tostring(err)))
                        P.aviso(P.TF("[PalBoxSearch] %s", P.T(Q.msg)), 4,false,{kind="lab",phase="result"})
                        Q.det = nil
                        redesenhar()
                    end)
                end)
                xx = xx + 226
            end
            y = y + 46
        end
    end
    if #Q.pals == 0 and #Q.bases == 0 then t("textoSuave", 40, y, 0.95, "Nothing scanned yet."); return end
    t("textoSuave", 24, y, 0.9, string.format("%d Pal(s) match", #res))
    y = y + 28
    for i, p in ipairs(res) do
        if i > 80 then t("textoSuave", 40, y, 0.9, "..."); break end
        caixa(24, y, U.W - 48, 36, "botao", "borda")
        t("texto", 36, y + 7, 0.85, string.format("%s  Lv%d", #p.nome > 18 and p.nome:sub(1, 17) .. "." or p.nome, p.nivel))
        t("textoSuave", 250, y + 8, 0.78, p.lugar)
        local partes = {}
        for _, s in ipairs(Q.ssB or {}) do partes[#partes + 1] = nomeStat(s) .. " " .. milhar(p[s]) end
        for k, tp in ipairs(Q.hsB or {}) do if (p.hv and p.hv[k] or 0) > 0 then partes[#partes + 1] = rotDe(tp) .. " " .. fmtV(p.hv[k]) end end
        for _, w in ipairs(Q.tsB or {}) do partes[#partes + 1] = rotTrab(w) .. " " .. math.floor(p.trab[w] or 0) end
        local tx = table.concat(partes, "   ")
        if #tx > 78 then tx = tx:sub(1, 77) .. "." end
        t("info", 390, y + 8, 0.78, tx)
        area(24, y, U.W - 48, 36, function() Q.det = p end)
        y = y + 40
    end
end
-- auto-refresh: com a aba PalBoxSearch aberta, refaz a varredura quando um pal entra/sai de uma base
local function vigiar()
    ExecuteWithDelay(4000, function()
        ExecuteInGameThread(function()
            if P.menu and P.menu.aberto and P.ui and P.ui.aba == 11 and Q.huella and not Q.ocupado and not Q.menu then
                local ok, h = pcall(huella)
                if ok and h ~= Q.huella then P.log("busca: base mudou (" .. tostring(Q.huella) .. " -> " .. h .. "), atualizando"); Q.escanear() end
            end
            vigiar()
        end)
    end)
end
vigiar()
-- usado pela aba Light (ui.lua): mesmo filtro de habilidades, mesmo menu "Passive skills"
Q.habLuz = {}
function P.passivaTem(id, set)
    if not set or next(set) == nil then return true end
    for tp in pairs(set) do if valorTipo(tp, id) > 0 then return true end end
    return false
end
P.passivaValor = valorTipo
function P.passivaPontos(id, set)       -- quantas das habilidades marcadas a passiva tem
    local n = 0
    for tp in pairs(set or {}) do if valorTipo(tp, id) > 0 then n = n + 1 end end
    return n
end
P.buscaMenu = menuTipos
function P.buscaAbrir(alvo) abrirMenu(alvo, false) end
function P.buscaContar(set) return contar(set) end
function P.buscaResumo(set) return resumoTipos(set) end
-- aquece a lista de passivas depois que o jogo carregou, em fatias: nunca le a tabela inteira de uma vez (era um travamento de segundos)
ExecuteWithDelay(45000, function() ExecuteInGameThread(function()
    pcall(aquecerEfeitos)
    if EFC then pcall(tipos) end
end) end)
-- Y: inicia o scan, so com o menu aberto na aba PalBoxSearch e sem nenhuma outra janela/submenu/teclado em foco
RegisterKeyBind(Key.Y, function()
    ExecuteInGameThread(function()
        local U = P.ui
        if not (P.menu and P.menu.aberto and U and U.aba == 11) then return end
        if U.torre or U.glad or Q.menu or Q.ocupado then return end
        if P.bases and P.bases.digitando then return end
        Q.escanear(true)
    end)
end)


-- ------------------------------------------------------------------ acoes para o overlay ImGui (webbridge.lua)
function P.cirSel(pi, slot) Q.cirPal, Q.cirSlot, Q.pend, Q.cirPag = tonumber(pi), tonumber(slot), nil, 1 end
function P.cirCancel() Q.pend = nil end
function P.cirOk() Q.aplicarPend() end
function P.cirRemove()
    local pals = P.lotePalsEquipe() or {}
    local p = Q.cirPal and pals[Q.cirPal]; local slot = Q.cirSlot
    if not p or not slot then Q.msgS = "Pick a Pal slot first"; return end
    local atuais = P.grausPassivas(p.ip); local curR = atuais[slot]
    if not curR or curR == "None" then Q.msgS = "Slot is empty"; return end
    local precoR = P.PRECO_APAGAR or 500000
    if P.loteNivelJogador and P.loteNivelJogador() < 38 then Q.msgS = string.format("Surgery table unlocks at player level 38 (you are %d).", P.loteNivelJogador()); return end
    local gold = P.safe(function() return P.loteTotalItem("Money") end) or 0
    if gold < precoR then Q.msgS = P.TF("Not enough gold (%s G needed)", tostring(precoR)); return end
    Q.msgS = ""
    Q.pend = { texto = string.format("Pay %s G: remove %s from slot %d of %s ?", tostring(precoR), P.grausNome(curR), slot, p.nome or "?"),
        op = { p = p, slot = slot, de = curR, para = "None", item = "Money", n = precoR } }
end
function P.cirPick(id)
    local pals = P.lotePalsEquipe() or {}
    local p = Q.cirPal and pals[Q.cirPal]; local slot = Q.cirSlot
    if not p or not slot then Q.msgS = "Pick a Pal slot first"; return end
    local atuais = P.grausPassivas(p.ip)
    local nm = P.grausNome(id) or id
    if P.loteNivelJogador and P.loteNivelJogador() < 38 then Q.msgS = string.format("Surgery table unlocks at player level 38 (you are %d).", P.loteNivelJogador()); return end
    local base = P.grausBase(id)
    for j, x in ipairs(atuais) do
        if j ~= slot and x ~= "None" and P.grausBase(x) == base then Q.msgS = string.format("%s already has %s", p.nome or "Pal", nm); return end
    end
    local preco = P.grausMesa and P.grausMesa[id] or 0
    local gold = P.safe(function() return P.loteTotalItem("Money") end) or 0
    if gold < preco then Q.msgS = P.TF("Not enough gold (%s G needed)", tostring(preco)); return end
    Q.msgS = ""
    Q.pend = { texto = string.format("Pay %s G: slot %d of %s becomes %s ?", tostring(preco), slot, p.nome or "?", nm),
        op = { p = p, slot = slot, de = atuais[slot] or "None", para = id, item = "Money", n = preco, novo = (atuais[slot] == nil) } }
end
function P.cirPag(d)
    local POR = 5
    local itens
    if next(Q.habSurg) then if Q.sujoS then calcularSurg() end; itens = Q.rankS or {} else itens = listaMesa() end
    local pags = math.max(1, math.ceil(#itens / POR))
    Q.cirPag = math.min(pags, math.max(1, (tonumber(Q.cirPag) or 1) + (tonumber(d) or 0)))
end
function P.cirDados()
    local pals = P.lotePalsEquipe() or {}
    local out = { pals = {}, itens = {}, pag = Q.cirPag or 1, pags = 1, pend = Q.pend ~= nil, ptext = Q.pend and Q.pend.texto or "", msg = Q.msgS or "",
        selPal = Q.cirPal or 0, selSlot = Q.cirSlot or 0, solto = false, cur = "", precoRem = P.PRECO_APAGAR or 500000,
        nivel = P.loteNivelJogador and P.loteNivelJogador() or 0, gold = 0 }
    out.gold = tonumber(P.safe(function() return P.loteTotalItem("Money") end)) or 0
    for i, p in ipairs(pals) do
        local ps = {}
        local ids = P.grausPassivas(p.ip)
        for k = 1, 4 do local id = ids[k]; ps[k] = (id and id ~= "None") and (P.grausNome(id) or id) or "" end
        out.pals[i] = { species = P.safe(function() return p.ip.SaveParameter.CharacterID:ToString() end) or P.safe(function() return p.ip:GetCharacterID():ToString() end), n = (p.nome or "?"):sub(1, 18), ps = ps }
    end
    local p = Q.cirPal and pals[Q.cirPal]
    local atuais = p and P.grausPassivas(p.ip) or {}
    local slot = Q.cirSlot
    if p and slot and atuais[slot] and atuais[slot] ~= "None" then
        out.cur = P.grausNome(atuais[slot]) or ""
        out.solto = (P.grausPalSolto and P.grausPalSolto(p)) and true or false
    end
    local itens
    if next(Q.habSurg) then if Q.sujoS then calcularSurg() end; itens = Q.rankS or {} else itens = {}; for _, id in ipairs(listaMesa()) do itens[#itens + 1] = { id = id } end end
    local POR = 5
    local pags = math.max(1, math.ceil(#itens / POR))
    Q.cirPag = math.min(math.max(1, Q.cirPag or 1), pags)
    out.pags = pags; out.pag = Q.cirPag
    for k = 1, POR do
        local it = itens[(Q.cirPag - 1) * POR + k]
        if not it then break end
        out.itens[#out.itens + 1] = { id = it.id, nome = (P.grausNome(it.id) or it.id), preco = (P.grausMesa and P.grausMesa[it.id]) or 0, on = (p and slot and atuais[slot] == it.id) and true or false }
    end
    return out
end
function P.buscaScan() if Q.escanear then Q.escanear(true) end end
function P.buscaFonte(id) Q.fonte = id; Q.det = nil; Q.sujoB = true end
function P.buscaClear() Q.habBusca, Q.stats, Q.trab, Q.elem = {}, {}, {}, {}; Q.det = nil; Q.sujoB = true end
function P.buscaPick(i) if Q.res and Q.res[tonumber(i) or 0] then Q.det = Q.res[tonumber(i) or 0] end end
function P.buscaDetClose() Q.det = nil end
function P.buscaDados()
    local out = { ocupado = Q.ocupado == true, msg = Q.msg or "", fonte = Q.fonte or "palbox", fontes = {}, grupos = {}, res = {}, resN = 0, det = nil, filtros = 0, gmsg = (P.bases and P.bases.gmsg) or "" }
    out.fontes[#out.fontes + 1] = { id = "palbox", rot = "Палбокс" }
    out.fontes[#out.fontes + 1] = { id = "tudo", rot = "Всё" }
    for _, b in ipairs(Q.bases or {}) do out.fontes[#out.fontes + 1] = { id = b.nome, rot = b.nome:sub(1, 18) .. string.format(" %d/%d", #b.pals, b.total) } end
    if P.bases and P.bases.grupos then
        for _, g in ipairs(P.bases.grupos()) do out.grupos[#out.grupos + 1] = { n = P.bases.textoSeguro(g.nome, "Отряд"), pals = #g.pals } end
    end
    local nf = 0
    for _ in pairs(Q.habBusca) do nf = nf + 1 end
    for _ in pairs(Q.stats) do nf = nf + 1 end
    for _ in pairs(Q.trab) do nf = nf + 1 end
    for _ in pairs(Q.elem) do nf = nf + 1 end
    out.filtros = nf
    if Q.sujoB and not Q.ocupado then pcall(calcularBusca) end
    local res = Q.res or {}
    out.resN = #res
    for i = 1, math.min(#res, 12) do
        local p = res[i]
        out.res[#out.res + 1] = { n = p.nome or "?", lvl = p.nivel or 0, lugar = p.lugar or "" }
    end
    if Q.det then
        local p = Q.det
        local ps = {}
        for _, id in ipairs(p.pass or {}) do local gn = P.grausNome(id) or id; ps[#ps + 1] = P.T and P.T(gn) or gn end
        out.det = { n = p.nome or "?", lvl = p.nivel or 0, lugar = p.lugar or "", hp = p.hp or 0, atk = p.atk or 0, def = p.def or 0, work = p.work or 0, pass = table.concat(ps, ", ") }
    end
    return out
end

return Q
