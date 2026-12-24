-- Passive Evolution (F10 -> aba Evolution) e "Enhance all passives" (aba Palbox).
-- Cada passiva de pal tem graus I (a base) -> II -> III -> IV, gerados pelo launcher (dados_graus.lua).
-- Subir um grau gasta Passive Enhancer (1 / 10 / 25); o reroll gasta 1 Passive Reroll e troca a passiva por outra do
-- mesmo rank, mantendo o grau. O mod confere a quantidade, gasta o item e grava a passiva no pal (lista salva do pal).
local P = PWE
local ok, G = pcall(require, "dados_graus")
if not ok or type(G) ~= "table" then P.log("graus: dados_graus.lua nao encontrado (gere de novo no launcher)"); return end
P.dadosGraus = G
local EV = { pal = nil, slot = nil, pend = nil, msg = "" }
P.grausEstado = EV

local function canon(id) return (G.legado and G.legado[id]) or id end
local function nomeP(id) return G.nome[canon(id)] or (P.nomeDe and P.nomeDe(id)) or id end
local function passivas(ip)
    local out = {}
    local arr = P.safe(function() return ip.SaveParameter.PassiveSkillList end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    for i = 1, n do out[i] = P.safe(function() return arr[i]:ToString() end) or "None" end
    return out
end
local function escrever(ip, i, id) return pcall(function() ip.SaveParameter.PassiveSkillList[i] = FName(id) end) end
local function proximo(id) return G.prox[canon(id)] end
local function custoDe(para) return G.custo[G.grau[para] or 2] or 1 end

function P.grausCustoPal(ip)                                     -- orcamento do lote: soma de +1 grau em cada passiva
    local s = 0
    for _, id in ipairs(passivas(ip)) do local nx = proximo(id); if nx then s = s + custoDe(nx) end end
    return s
end

-- ---------------------------------------------------------------- gastar item (2 jeitos, o que o jogo aceitar)
-- 1) usar o item no pal (o item da 0 de EXP: o jogo so o tira da mochila); 2) AddItem com quantidade negativa.
-- Sempre conferido pela contagem na mochila; sem confirmacao, a passiva NAO e gravada.
local metodo = nil
local function inventario()
    local pc = P.controle()
    return P.valid(pc) and (P.safe(function() return pc.PlayerState.InventoryData end) or P.safe(function() return pc.PlayerState:GetInventoryData() end)) or nil
end
local function tentar(m, item, n, p)
    if m == 1 then
        local resta = n
        for _ = 1, 50 do
            if resta <= 0 then break end
            local sl, q = P.loteAcharItem(item)
            if not sl then break end
            local k = math.min(resta, q)
            if not pcall(function() sl:RequestUseToCharacter(p.id, k) end) then break end
            resta = resta - k
        end
    elseif m == 2 then
        local inv = inventario()
        if P.valid(inv) then pcall(function() inv:AddItem_ServerInternal(FName(item), -n, false, 0.0, true) end) end
    else                                                         -- 3) baixa direto a pilha do espaco da mochila
        local resta = n
        for _ = 1, 50 do
            if resta <= 0 then break end
            local sl, q = P.loteAcharItem(item)
            if not sl then break end
            local k = math.min(resta, q)
            local novo = q - k
            local okE, e = pcall(function() sl.StackCount = novo end)
            if not okE then P.log("graus: StackCount nao aceitou escrita: " .. tostring(e)); break end
            if novo == 0 then
                pcall(function() sl.ItemId.StaticId = FName("None") end)
                pcall(function() sl:OnRep_StackCount() end)
            end
            if (P.num(P.safe(function() return sl:GetStackCount() end)) or q) >= q then P.log("graus: StackCount nao mudou"); break end
            resta = resta - k
        end
    end
end

-- fila de operacoes: { p, slot, de, para, item, n }; processada no relogio (o jogo pode levar uma batida para tirar o item)
local fila, aviso = {}, nil
local function finalizar(op, okGasto)
    local okEsc = false
    if okGasto then
        if op.para == "None" then                                 -- apagar: tira a passiva (se a lista ainda a tiver, grava None no espaco)
            pcall(function() op.p.ip:RemovePassiveSkill(FName(op.de)) end)
            local ainda = false
            for _, x in ipairs(passivas(op.p.ip)) do if x == op.de then ainda = true end end
            okEsc = (not ainda) or escrever(op.p.ip, op.slot, "None")
        else
            okEsc = escrever(op.p.ip, op.slot, op.para)
        end
    end
    if okGasto and okEsc then
        EV.feitos = (EV.feitos or 0) + 1
        if op.resultado then EV.resultado = op.resultado end
        P.log(string.format("graus: %s slot %d: %s -> %s (%d %s)", op.p.nome, op.slot, op.de, op.para, op.n, op.item))
    else
        EV.falhas = (EV.falhas or 0) + 1
    end
end

local function passo(op)                                         -- true = terminou
    if not op.fase then
        op.antes = P.loteTotalItem(op.item)
        if op.antes < op.n then EV.falta = true; return true end
        op.m = metodo or 1
        tentar(op.m, op.item, op.n, op.p)
        op.fase, op.esp = "conferir", 0
    end
    if P.loteTotalItem(op.item) <= op.antes - op.n then
        if not metodo then metodo = op.m; P.log("graus: o jogo aceitou o metodo de gasto " .. op.m) end
        finalizar(op, true)
        return true
    end
    op.esp = op.esp + 1
    if op.esp < 4 then return false end
    if not metodo and op.m < 3 then                              -- esse jeito nao tirou: tenta o proximo
        P.log(string.format("graus: metodo %d nao gastou %s (tinha %d, tem %d)", op.m, op.item, op.antes, P.loteTotalItem(op.item)))
        op.m, op.esp = op.m + 1, 0
        op.antes = P.loteTotalItem(op.item)
        tentar(op.m, op.item, op.n, op.p)
        return false
    end
    P.log("graus: nao consegui gastar " .. op.item .. " (" .. op.p.nome .. ")")
    EV.semGasto = true
    finalizar(op, false)
    return true
end

function P.grausTick()
    if #fila == 0 then return end
    for _ = 1, 200 do
        local op = fila[1]
        if not op then break end
        local okp, fim = pcall(passo, op)
        if not okp then P.log("graus: erro " .. tostring(fim)); fim = true; EV.falhas = (EV.falhas or 0) + 1 end
        if EV.falta then fila = {} break end
        if fim then table.remove(fila, 1) else break end
    end
    if #fila == 0 then
        local m = (EV.resultado and (EV.resultado .. "  ") or "") .. P.TF("Passives: %d changed%s%s%s", EV.feitos or 0, (EV.falhas or 0) > 0 and P.TF(", %d failed", EV.falhas) or "",
            EV.falta and P.T(" - not enough items, stopped") or "", EV.semGasto and P.T(" (item could not be spent: see log)") or "") .. (EV.solto and P.TF("  WARNING: %s", P.T(EV.avisoSolto or "")) or "")
        EV.msg = m
        if aviso then aviso(m) end
        P.aviso(m, 6,false,{kind="lab",phase="result"})
    else
        EV.msg = string.format("Working... %d left", #fila)
        if aviso then aviso(EV.msg) end
    end
end

local AVISO_SOLTO = "Put the Pal back in its ball first: with it summoned, the new passives only take effect after you summon it again."
local function palSolto(p)                                      -- o pal esta fora da esfera? (passivas novas so valem ao invocar de novo)
    local inv = P.invocado and P.invocado()
    if not (inv and P.valid(inv.ip) and p and P.valid(p.ip)) then return false end
    local a = P.safe(function() return inv.ip:GetAddress() end)
    return a ~= nil and a == P.safe(function() return p.ip:GetAddress() end)
end
local function novaFila(ops, cb)
    fila, aviso = ops, cb
    EV.solto = false
    for _, op in ipairs(ops) do if palSolto(op.p) then EV.solto = true; break end end
    EV.avisoSolto = AVISO_SOLTO
    if EV.solto then P.aviso(AVISO_SOLTO, 8,false,{kind="lab",phase="warning"}) end
    EV.feitos, EV.falhas, EV.falta, EV.semGasto, EV.resultado = 0, 0, false, false, nil
    if #fila == 0 then EV.msg = "Nothing to do"; if cb then cb(EV.msg) end end
end

-- ---------------------------------------------------------------- reroll
-- Sempre do mesmo rank, mantendo o grau. SEM repetidas: a mesma passiva duas vezes no pal nao soma (so a primeira vale), entao o
-- reroll nunca sorteia uma passiva que o pal ja tem em outro espaco.
-- As raras (G.raro, ex.: Divine 0,1%) tem chance fixa; as outras do rank dividem o resto igualmente.
G.raro = G.raro or { PX_Divine_1 = 0.001 }
for id in pairs(G.raro) do
    local rk = G.rank[id]
    if rk and G.pool[rk] then
        local tem = false
        for _, x in ipairs(G.pool[rk]) do if x == id then tem = true end end
        if not tem then table.insert(G.pool[rk], id) end
    end
end
local function comGrau(b, g)
    if g > 1 and G.tier[b] and G.tier[b][g] then return G.tier[b][g] end
    return b
end
local function rolar(rk, atual, excl)                                  -- uma rolagem (id base), nunca a propria passiva
    local pool = G.pool[rk]
    if not pool then return nil end
    local x, acc = math.random(), 0
    for id, ch in pairs(G.raro) do
        if G.rank[id] == rk then acc = acc + ch; if x < acc and not (excl and excl[id]) then return id end end
    end
    local cand = {}
    for _, b in ipairs(pool) do if not G.raro[b] and not (excl and excl[b]) then cand[#cand + 1] = b end end
    if #cand == 0 then return nil end
    return cand[math.random(#cand)]
end
local function chance(rk, alvo, atual)                           -- chance por rolagem de sair o alvo
    if G.raro[alvo] then return G.raro[alvo] end
    local comuns, raro = 0, 0
    for _, b in ipairs(G.pool[rk] or {}) do if not G.raro[b] then comuns = comuns + 1 end end
    for id, ch in pairs(G.raro) do if G.rank[id] == rk then raro = raro + ch end end
    return (1 - raro) / math.max(1, comuns)
end
local function baseDe(id) local c = canon(id); return G.base[c] or c, G.grau[c] or 1 end
local function baseSet(ip, exceto)                              -- passivas (base) que o pal ja tem, menos a do espaco 'exceto'
    local s = {}
    for i, x in ipairs(passivas(ip)) do
        if i > 4 then break end
        if i ~= exceto then s[(baseDe(x))] = true end
    end
    return s
end
local function sortear(ip, id, slot)
    local b, g = baseDe(id)
    local novo = rolar(G.rank[b] or -1, b, baseSet(ip, slot))
    return novo and comGrau(novo, g) or nil
end
-- rola ate sair o alvo (ou acabar o que voce tem): devolve (rolagens gastas, id final, saiu?)
local function rolarAte(id, alvo, maxN, rkFixo, excl)
    local b, g = baseDe(id)
    if excl and excl[alvo] then return 0, nil, false end          -- o pal ja tem o alvo em outro espaco
    local rk = rkFixo or G.rank[b] or -1
    -- listas montadas uma vez (pode rolar centenas de milhares de vezes)
    local raros, cand = {}, {}
    for id, ch in pairs(G.raro) do if G.rank[id] == rk and not (excl and excl[id]) then raros[#raros + 1] = { id, ch } end end
    for _, x in ipairs(G.pool[rk] or {}) do if not G.raro[x] and not (excl and excl[x]) then cand[#cand + 1] = x end end
    if #cand == 0 and #raros == 0 then return 0, nil, false end
    local ult, nc = nil, #cand
    for k = 1, maxN do
        local x, acc = math.random(), 0
        ult = nil
        for _, rr in ipairs(raros) do acc = acc + rr[2]; if x < acc then ult = rr[1]; break end end
        if not ult and nc > 0 then ult = cand[math.random(nc)] end
        if ult == alvo then return k, comGrau(ult, g), true end
    end
    return maxN, ult and comGrau(ult, g) or nil, false
end
local function alvosDoRank(rk, atual)                           -- lista para escolher o alvo (raras primeiro)
    local l = {}
    for _, b in ipairs(G.pool[rk] or {}) do l[#l + 1] = b end
    table.sort(l, function(a, c)
        if (G.raro[a] ~= nil) ~= (G.raro[c] ~= nil) then return G.raro[a] ~= nil end
        return (G.nome[a] or a) < (G.nome[c] or c)
    end)
    return l
end

-- ---------------------------------------------------------------- escolher passiva (sub menu em grade, como o da luz)
-- EV.picker = { titulo, lista = {ids}, multi = max (0 = um so), marcados = {id=true}, pag, cb(id ou lista) }
local POR_PAG = 30
local okM, MESA = pcall(require, "dados_mesa")
if not okM or type(MESA) ~= "table" then MESA = {} end
P.grausMesa = MESA
local function fmtN(n)
    local s2 = tostring(math.floor(n or 0))
    local r2 = s2:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r2:gsub("^,", ""))
end

function P.grausAbrirPicker(titulo, lista, multi, cb, rotulo, habil)
    EV.picker = { titulo = titulo, lista = lista, multi = multi or 0, marcados = {}, ordem = {}, pag = 1, cb = cb, rotulo = rotulo, habil = habil }
end

function P.grausPicker(D)                                       -- true = desenhou (a aba nao desenha o resto)
    local pk = EV.picker
    if not pk then return false end
    local t, botao, caixa, U = D.t, D.botao, D.caixa, D.U
    if pk.habil and P.buscaMenu and P.buscaMenu(D) then return true end       -- menu "Passive skills" aberto por cima do seletor
    local lista = pk.lista
    local nHab = (pk.habil and P.buscaHabSurg) and P.buscaContar(P.buscaHabSurg()) or 0
    if nHab > 0 then lista = P.buscaRanqueada() end                          -- so as passivas com as habilidades, melhores primeiro
    local tot = #lista
    local paginas = math.max(1, math.ceil(tot / POR_PAG))
    if pk.pag > paginas then pk.pag = paginas end
    caixa(24, 120, U.W - 48, U.H - 140, "faixa", "ouro")
    t("titulo", 40, 130, 1.0, pk.titulo)
    botao(U.W - 460, 124, 200, 38, "< Back", false, function() EV.picker = nil end)
    if pk.multi > 0 then botao(U.W - 250, 124, 200, 38, "Confirm (Y)", false, function() local cb, l = pk.cb, pk.ordem; EV.picker = nil; cb(l) end) end
    local tx0 = 40
    if pk.habil and P.buscaAbrirSurg then
        botao(40, 160, 280, 30, string.format("Passive skills (%d)", nHab), nHab > 0, function() P.buscaAbrirSurg(); pk.pag = 1 end)
        tx0 = 332
    end
    if pk.multi > 0 then t("textoSuave", tx0, 164, 0.85, string.format("Pick up to %d (click again to remove). Picked: %d", pk.multi, #pk.ordem)) end
    local i0 = (pk.pag - 1) * POR_PAG
    for k = 1, POR_PAG do
        local id = lista[i0 + k]
        if not id then break end
        local col, lin = (k - 1) % 3, math.floor((k - 1) / 3)
        local nm = (pk.rotulo and pk.rotulo(id)) or nomeP(id)
        if #nm > 30 then nm = nm:sub(1, 29) .. "." end
        botao(40 + col * 326, 194 + lin * 44, 318, 38, nm, pk.marcados[id] == true, function()
            if pk.multi == 0 then local cb = pk.cb; EV.picker = nil; cb(id); return end
            if pk.marcados[id] then
                pk.marcados[id] = nil
                for j, x in ipairs(pk.ordem) do if x == id then table.remove(pk.ordem, j); break end end
            elseif #pk.ordem < pk.multi then
                pk.marcados[id] = true; pk.ordem[#pk.ordem + 1] = id
            end
        end)
    end
    local by = U.H - 74
    botao(40, by, 60, 44, " <", false, function() pk.pag = math.max(1, pk.pag - 1) end)
    t("texto", 112, by + 10, 0.95, string.format("%d / %d", pk.pag, paginas))
    botao(196, by, 60, 44, " >", false, function() pk.pag = math.min(paginas, pk.pag + 1) end)
    if pk.multi > 0 then
        botao(U.W - 480, by, 200, 44, "Confirm (Y)", false, function() local cb, l = pk.cb, pk.ordem; EV.picker = nil; cb(l) end)
    end
    botao(U.W - 260, by, 200, 44, "< Back", false, function() EV.picker = nil end)
    return true
end

-- ---------------------------------------------------------------- lote da Palbox: graus, reroll ate o alvo, cirurgia
local function cadeia(ops, p, i, id, ate)                        -- +1 grau (ate = 2) ou ate o IV (ate = 4)
    local atual, passos = id, 0
    while true do
        local nx = proximo(atual)
        if not nx or passos >= ate then break end
        ops[#ops + 1] = { p = p, slot = i, de = atual, para = nx, item = G.item, n = custoDe(nx) }
        atual, passos = nx, passos + 1
    end
end
function P.grausCustoPal(ip, maximo)                             -- orcamento: +1 grau (ou ate o IV) em cada passiva
    local s2 = 0
    for _, id in ipairs(passivas(ip)) do
        local atual, passos = id, 0
        while true do
            local nx = proximo(atual)
            if not nx or passos >= (maximo and 3 or 1) then break end
            s2, atual, passos = s2 + custoDe(nx), nx, passos + 1
        end
    end
    return s2
end
function P.grausLote(pals, cb, maximo)
    local ops = {}
    for _, p in ipairs(pals) do
        for i, id in ipairs(passivas(p.ip)) do cadeia(ops, p, i, id, maximo and 3 or 1) end
    end
    novaFila(ops, cb)
end

-- todas as passivas que podem ser alvo de reroll (de todos os ranks), raras primeiro
function P.grausAlvosTodos()
    local l = {}
    for rk = 5, 1, -1 do for _, b in ipairs(alvosDoRank(rk)) do l[#l + 1] = b end end
    return l
end
function P.grausNome(id) return nomeP(id) end
function P.grausRankDe(id) local b = baseDe(id); return G.rank[b] end
-- reroll da pagina: nos espacos marcados (1-4), toda passiva do MESMO rank do alvo e rerrolada ate virar o alvo
-- (sem repetidas: um espaco por pal, e nao se o pal ja tem o alvo). Vai ate acabar o Passive Reroll (a ultima fica aleatoria).
local function slotsAlvo(p, alvo, marcados)
    local l, rk = {}, G.rank[alvo]
    for i, id in ipairs(passivas(p.ip)) do
        if i > 4 then break end
        if (baseDe(id)) == alvo then return {} end               -- ja tem o alvo: nada a fazer (repetida nao soma)
    end
    for i, id in ipairs(passivas(p.ip)) do
        if i > 4 then break end
        local b = baseDe(id)
        if marcados[i] and G.rank[b] == rk and b ~= alvo then l[#l + 1] = { i = i, id = id }; break end   -- um espaco por pal
    end
    return l
end
function P.grausRerollPagina(pals, alvo, cb, marcados)
    marcados = marcados or { true, true, true, true }
    local resta = P.loteTotalItem(G.reroll)
    local ops, viraram, sobra = {}, 0, nil
    for _, p in ipairs(pals) do
        for _, sl in ipairs(slotsAlvo(p, alvo, marcados)) do
            if resta <= 0 then break end
            local n, final, saiu = rolarAte(sl.id, alvo, resta, nil, baseSet(p.ip, sl.i))
            if final and n > 0 then
                ops[#ops + 1] = { p = p, slot = sl.i, de = sl.id, para = final, item = G.reroll, n = n }
                resta = resta - n
                if saiu then viraram = viraram + 1 else sobra = p.nome end
            end
        end
    end
    novaFila(ops, cb)
    EV.resultado = P.TF("%d passive(s) became %s.%s", viraram, nomeP(alvo), sobra and P.T(" Ran out of Passive Reroll (one ended random).") or "")
end
function P.grausContarRerollPagina(pals, alvo, marcados)        -- quantos espacos da pagina vao ser rerrolados
    local n = 0
    for _, p in ipairs(pals) do n = n + #slotsAlvo(p, alvo, marcados or { true, true, true, true }) end
    return n
end

-- cirurgia: as passivas escolhidas vao para os primeiros espacos de cada pal (paga o preco da mesa de cada uma, em gold)
function P.grausPrecoCirurgia(lista)
    local s2 = 0
    for _, id in ipairs(lista or {}) do s2 = s2 + (MESA[id] or 0) end
    return s2
end
function P.grausMesaLista()
    local l = {}
    for id in pairs(MESA) do if G.grau[id] == 1 or G.grau[id] == nil then l[#l + 1] = id end end
    -- por linha: T1, T2, T3, T4, T5, T5^2 (God), T5^3 (Divine) em sequencia; passivas sem linha (vanilla) vem depois, por rank
    local D = P.D or {}
    local fam, sup, div = D.fam or {}, {}, {}
    for _, x in ipairs(D.sup or {}) do sup[x] = true end
    for _, x in ipairs(D.divinas or {}) do div[x] = true end
    local function tier(id) return div[id] and 7 or (sup[id] and 6 or (G.rank[id] or 0)) end
    table.sort(l, function(a, b)
        local fa, fb = fam[a], fam[b]
        if (fa ~= nil) ~= (fb ~= nil) then return fa ~= nil end
        if fa and fa ~= fb then return fa:lower() < fb:lower() end
        if fa then
            local ta, tb = tier(a), tier(b)
            if ta ~= tb then return ta < tb end
            return nomeP(a) < nomeP(b)
        end
        local ra, rb = G.rank[a] or 0, G.rank[b] or 0
        if ra ~= rb then return ra > rb end
        return nomeP(a) < nomeP(b)
    end)
    return l
end
P.PRECO_APAGAR = 500000
function P.grausApagarPals(pals, slots)                          -- pals que tem alguma passiva nos espacos marcados
    local n = 0
    for _, p in ipairs(pals) do
        local at = passivas(p.ip)
        for j = 1, 4 do if slots[j] and at[j] and at[j] ~= "None" then n = n + 1; break end end
    end
    return n
end
function P.grausApagar(pals, slots, cb)
    local ops = {}
    for _, p in ipairs(pals) do
        local at, primeiro = passivas(p.ip), true
        for j = 1, 4 do
            if slots[j] and at[j] and at[j] ~= "None" then
                ops[#ops + 1] = { p = p, slot = j, de = at[j], para = "None", item = "Money", n = primeiro and P.PRECO_APAGAR or 0 }
                primeiro = false
            end
        end
    end
    novaFila(ops, cb)
end
function P.grausCirurgia(pals, lista, cb)
    local vistos, l2 = {}, {}                                   -- sem repetidas (mesma passiva base, qualquer grau)
    for _, id in ipairs(lista or {}) do
        local b = baseDe(id)
        if not vistos[b] then vistos[b] = true; l2[#l2 + 1] = id end
    end
    lista = l2
    local preco = P.grausPrecoCirurgia(lista)
    local ops = {}
    for _, p in ipairs(pals) do
        local atuais = passivas(p.ip)
        for j, id in ipairs(lista) do
            -- o gold do pal inteiro sai na primeira passiva dele; as outras vem junto (custo 0 = so grava)
            ops[#ops + 1] = { p = p, slot = j, de = atuais[j] or "None", para = id, item = "Money", n = (j == 1) and preco or 0,
                              novo = (atuais[j] == nil) }
        end
    end
    novaFila(ops, cb)
end

-- ---------------------------------------------------------------- aba Evolution (equipe, uma passiva por vez)
function P.abaEvolucao(D)
    if P.grausPicker(D) then return end
    local t, r, botao, caixa, U = D.t, D.r, D.botao, D.caixa, D.U
    local pals = P.lotePalsEquipe and P.lotePalsEquipe() or {}
    local qE, qR = P.loteTotalItem(G.item), P.loteTotalItem(G.reroll)
    t("texto", 40, 126, 0.95, string.format("Party Pals - pick a passive.   Passive Enhancer: %s   Passive Reroll: %s", fmtN(qE), fmtN(qR)))
    local y = 162
    if #pals == 0 then t("textoSuave", 40, y, 0.95, "No Pals in the party.") end
    for pi, p in ipairs(pals) do
        r("faixa", 24, y - 4, U.W - 48, 52)
        t("texto", 36, y + 8, 0.85, (p.nome or "?"):sub(1, 16))
        for i, id in ipairs(passivas(p.ip)) do
            if i > 4 then break end
            local sel = EV.pal == pi and EV.slot == i
            local nm = nomeP(id)
            if #nm > 21 then nm = nm:sub(1, 20) .. "." end
            botao(220 + (i - 1) * 200, y, 192, 42, nm, sel, function() EV.pal, EV.slot, EV.pend = pi, i, nil end)
        end
        y = y + 58
    end
    local cy = 462
    caixa(24, cy, U.W - 48, 232, "cartao", "borda")
    local p = EV.pal and pals[EV.pal]
    local lista = p and passivas(p.ip)
    local id = lista and EV.slot and lista[EV.slot]
    if not id then
        t("textoSuave", 40, cy + 16, 0.95, "Click a passive above. Changes apply to the summoned Pal after you call it back and out.")
    else
        local nx = proximo(id)
        local b0, g0 = baseDe(id)
        local rk0 = G.rank[b0]
        t("titulo", 40, cy + 12, 1.0, nomeP(id))
        if EV.pend then
            local pe = EV.pend
            t("aviso", 40, cy + 56, 0.95, pe.texto)
            if palSolto(p) then t("aviso", 40, cy + 78, 0.85, "Pal is summoned: put it back in its ball first.") end
            botao(40, cy + 100, 200, 44, "OK", false, function()
                local op = pe.op or (pe.criar and pe.criar())
                EV.pend = nil
                if op then novaFila({ op }, function(m) EV.msg = m end) else EV.msg = "Nothing to do" end
            end)
            botao(260, cy + 100, 200, 44, "Cancel", false, function() EV.pend = nil end)
        else
            if nx then
                local cu = custoDe(nx)
                t("texto", 40, cy + 56, 0.95, string.format("Next grade: %s  -  costs %d Passive Enhancer", nomeP(nx), cu))
                botao(40, cy + 100, 260, 44, string.format("Enhance (%d)", cu), false, function()
                    if qE < cu then EV.msg = "Not enough Passive Enhancer"; return end
                    EV.pend = { texto = string.format("Spend %d Passive Enhancer: %s -> %s ?", cu, nomeP(id), nomeP(nx)),
                        op = { p = p, slot = EV.slot, de = id, para = nx, item = G.item, n = cu } }
                end)
            else
                t("textoSuave", 40, cy + 56, 0.95, (G.grau[canon(id)] or 0) >= 4 and "Max grade (IV)." or "This passive has no grades.")
            end
            if rk0 and G.pool[rk0] then
                botao(320, cy + 100, 260, 44, "Reroll (1)", false, function()
                    if qR < 1 then EV.msg = "Not enough Passive Reroll"; return end
                    EV.pend = { texto = string.format("Spend 1 Passive Reroll: %s -> random passive of the same rank and grade?", nomeP(id)),
                        criar = function()
                            local novo = sortear(p.ip, id, EV.slot)
                            return novo and { p = p, slot = EV.slot, de = id, para = novo, item = G.reroll, n = 1 } or nil
                        end }
                end)
                EV.alvo = EV.alvo or {}
                local alvo = EV.alvo[rk0]
                if not alvo or G.rank[alvo] ~= rk0 then alvo = alvosDoRank(rk0)[1]; EV.alvo[rk0] = alvo end
                t("texto", 40, cy + 158, 0.9, "Reroll target:")
                botao(220, cy + 150, 420, 40, string.format("%s  (%.2f%%)  - change", nomeP(alvo), chance(rk0, alvo) * 100), false, function()
                    P.grausAbrirPicker(P.TF("Reroll target (rank %s)", tostring(rk0)), alvosDoRank(rk0), 0, function(x) EV.alvo[rk0] = x end,
                        function(x) return string.format("%s (%.2f%%)", nomeP(x), chance(rk0, x) * 100) end)
                end)
                botao(600, cy + 100, 380, 44, P.TF("Reroll until %s", nomeP(alvo):sub(1, 18)), false, function()
                    if qR < 1 then EV.msg = "Not enough Passive Reroll"; return end
                    local slot = EV.slot
                    EV.pend = { texto = string.format("Spend as many Passive Reroll as needed until %s. If you run out, it ends on a random passive.", nomeP(alvo)),
                        criar = function()
                            local excl = baseSet(p.ip, slot)
                            if excl[alvo] then EV.msg = "This pal already has " .. nomeP(alvo) .. " (repeats do not stack)"; return nil end
                            local n, final, saiu = rolarAte(id, alvo, P.loteTotalItem(G.reroll), nil, excl)
                            if not final or n < 1 then return nil end
                            return { p = p, slot = slot, de = id, para = final, item = G.reroll, n = n,
                                     resultado = saiu and P.TF("Got %s!", nomeP(final)) or P.TF("Ran out of Passive Reroll: ended as %s.", nomeP(final)) }
                        end }
                end)
            end
        end
    end
    if EV.msg ~= "" then t("info", 40, cy + 200, 0.9, EV.msg) end
end

P.log(string.format("graus: carregado (%d passivas com graus, %d na mesa)", (function() local n = 0; for _ in pairs(G.tier or {}) do n = n + 1 end; return n end)(),
    (function() local n = 0; for _ in pairs(MESA) do n = n + 1 end; return n end)()))

-- usados pela aba SurgeryTable (busca.lua)
P.grausNovaFila, P.grausPassivas, P.grausPalSolto = novaFila, passivas, palSolto
function P.grausBase(id) return (baseDe(id)) end


-- ------------------------------------------------------------------ acoes para o overlay ImGui (webbridge.lua)
function P.evoSel(pi, slot) EV.pal, EV.slot, EV.pend, EV.msg = pi, slot, nil, "" end
function P.evoCancel() EV.pend = nil end
function P.evoOk()
    local pe = EV.pend
    EV.pend = nil
    if not pe then return end
    local op = pe.op or (pe.criar and pe.criar())
    if op then novaFila({ op }, function(m) EV.msg = m end) elseif EV.msg == "" then EV.msg = "Nothing to do" end
end
function P.evoAcao(tipo, alvo)
    local pals = P.lotePalsEquipe and P.lotePalsEquipe() or {}
    local p = EV.pal and pals[EV.pal]
    local lista = p and passivas(p.ip)
    local id = lista and EV.slot and lista[EV.slot]
    if not id then EV.msg = "Pick a passive first" return end
    EV.msg = ""
    local qE, qR = P.loteTotalItem(G.item), P.loteTotalItem(G.reroll)
    if tipo == "enh" then
        local nx = proximo(id)
        if not nx then EV.msg = "Max grade (IV)" return end
        local cu = custoDe(nx)
        if qE < cu then EV.msg = "Not enough Passive Enhancer" return end
        EV.pend = { texto = string.format("Spend %d Passive Enhancer: %s -> %s ?", cu, nomeP(id), nomeP(nx)),
            op = { p = p, slot = EV.slot, de = id, para = nx, item = G.item, n = cu } }
    elseif tipo == "reroll" then
        if qR < 1 then EV.msg = "Not enough Passive Reroll" return end
        EV.pend = { texto = string.format("Spend 1 Passive Reroll: %s -> random passive of the same rank and grade?", nomeP(id)),
            criar = function() local novo = sortear(p.ip, id, EV.slot); return novo and { p = p, slot = EV.slot, de = id, para = novo, item = G.reroll, n = 1 } or nil end }
    elseif tipo == "until" then
        local rk0 = G.rank[baseDe(id)]
        local alvoId = alvo or (EV.alvo and rk0 and EV.alvo[rk0])
        if not rk0 or not alvoId then EV.msg = "No reroll target for this rank" return end
        if qR < 1 then EV.msg = "Not enough Passive Reroll" return end
        local slot = EV.slot
        EV.pend = { texto = string.format("Spend as many Passive Reroll as needed until %s. If you run out, it ends on a random passive.", nomeP(alvoId)),
            criar = function()
                local excl = baseSet(p.ip, slot)
                if excl[alvoId] then EV.msg = "This pal already has " .. nomeP(alvoId); return nil end
                local n, final, saiu = rolarAte(id, alvoId, P.loteTotalItem(G.reroll), nil, excl)
                if not final or n < 1 then return nil end
                return { p = p, slot = slot, de = id, para = final, item = G.reroll, n = n }
            end }
    end
end
function P.evoDados()
    local pals = P.lotePalsEquipe and P.lotePalsEquipe() or {}
    local out = { pals = {}, qE = 0, qR = 0, pal = EV.pal or 0, slot = EV.slot or 0, pend = EV.pend ~= nil, ptext = EV.pend and EV.pend.texto or "", msg = EV.msg or "",
        solto = false, curNome = "", nextNome = "", nextCusto = 0, curRank = 0, alvoNome = "" }
    out.qE = tonumber(P.loteTotalItem(G.item)) or 0
    out.qR = tonumber(P.loteTotalItem(G.reroll)) or 0
    for i, p in ipairs(pals) do
        local ps = {}
        local ids = passivas(p.ip)
        for k = 1, 4 do local id = ids[k]; ps[k] = id and nomeP(id) or "" end
        out.pals[i] = { species = P.safe(function() return p.ip.SaveParameter.CharacterID:ToString() end) or P.safe(function() return p.ip:GetCharacterID():ToString() end), n = (p.nome or "?"):sub(1, 18), lvl = P.num(P.safe(function() return p.ip.SaveParameter.Level end)) or p.nivel or 0, ps = ps }
    end
    local p = EV.pal and pals[EV.pal]
    local ids = p and passivas(p.ip)
    local id = ids and EV.slot and ids[EV.slot]
    if id then
        out.curNome = nomeP(id)
        local nx = proximo(id)
        if nx then out.nextNome = nomeP(nx); out.nextCusto = custoDe(nx) end
        local rk0 = G.rank[baseDe(id)] or 0
        out.curRank = rk0
        if rk0 > 0 then
            EV.alvo = EV.alvo or {}
            local alvo = EV.alvo[rk0]
            if not alvo or G.rank[alvo] ~= rk0 then alvo = alvosDoRank(rk0)[1]; EV.alvo[rk0] = alvo end
            out.alvoNome = alvo and nomeP(alvo) or ""
        end
        out.solto = palSolto(p)
    end
    return out
end
