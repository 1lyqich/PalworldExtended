-- Quests (aba do F10): a cada 2-5 min chega uma quest de Rank D a SSS. A reputacao (0-100, 5 quests por nivel) muda a
-- chance de cada rank. Tipos: Collector, Crafter, Hunter, Rescuer, Conqueror, Black Market, Last Gladiator, Arena,
-- Siege Survivor, Endless Gauntlet, Raid Hunter + Special (ovo no lugar de ouro/Dog Coin).
-- Custo: nada roda por frame. O relogio so confere o prazo a cada 2 s; o resto vem de ganchos do jogo (so mexem em quest
-- ativa do tipo certo) e do botao Deliver (conta os itens uma vez, quando voce clica). Progresso por save: PWE_quests_<mundo>.lua.
local P = PWE
local okD, D = pcall(require, "dados_quests")
if not okD or type(D) ~= "table" then P.log("quests: dados_quests.lua ausente (desligado)"); return end
local okB, DB = pcall(require, "dados_baus")
if not okB or type(DB) ~= "table" then DB = nil end

local MAX_ATIVAS = 5
local Q = { sub = 1, msg = "" }
P.quests = Q
Q.D = D   -- overlay: rank ids for active quests

-- ------------------------------------------------------------------ modos de execucao
-- "servidor": PalServer dedicado -> as quests sao autoritativas e por jogador (PWE_quests_<mundo>.lua: { jogadores = { [uid] = {...} } })
-- "local":    single-player / host -> como sempre (um jogador local, mesmo arquivo por uid)
-- "cliente":  cliente de servidor dedicado -> nao gera nem paga nada; recebe o estado do servidor (questnet.lua) e manda pedidos
local MODO = nil
local function srvcmd() return P.servcmd end           -- servcmd.lua carrega por ultimo: so consultar em tempo de execucao
local function modo()
    if MODO then return MODO end
    local sc = srvcmd()                                  -- nil enquanto servcmd.lua (ultimo modulo) nao carregou: nao decidir ainda
    if (sc and sc.ehServidor) or (P.cfg and P.cfg.souServidor == true) then MODO = "servidor"
    elseif sc and sc.clienteRemoto and sc.clienteRemoto() == true then MODO = "cliente"
    elseif sc and (not sc.autoridade or sc.autoridade() == true) then MODO = "local"
    else return "local" end                              -- ainda sem resposta (carregando): usa local so agora, sem fixar o modo
    return MODO
end
local function ehCliente() return modo() == "cliente" end
local function ehServidor() return modo() == "servidor" end

-- ------------------------------------------------------------------ progresso por jogador
local function normalizar(p)
    p.feitas = math.max(0, math.floor(tonumber(p.feitas) or 0))
    p.ativas = type(p.ativas) == "table" and p.ativas or {}
    for _, x in ipairs(p.ativas) do
        if type(x) == "table" and x.item == "Gunpowder" then x.item = "Gunpowder2" end
    end
    p.seq = math.floor(tonumber(p.seq) or 0)
    p.serie = math.max(0, math.min(30, math.floor(tonumber(p.serie) or 0)))   -- quests normais concluidas desde o ultimo Special
end
local estadoRemoto = nil           -- modo cliente: ultima tabela recebida do servidor
local estadoVazio = nil            -- modo servidor: leitura fora do contexto de um jogador (nao cria estado "local")
local estados, idCarregado = {}, nil
local legado, legadoDono = nil, nil
local uidAtual = nil               -- modo servidor/local: uid do jogador em foco (nil = "local")
local function arq(i) return P.MODS .. "/PWE_quests_" .. i .. ".lua" end
local function carregar()
    local s = P.saveId()
    if not s or s == idCarregado then return end
    idCarregado = s
    estados, legado, legadoDono = {}, nil, nil
    local t = P.lerArquivoLua(arq(s))
    if type(t) == "table" then
        if type(t.jogadores) == "table" then
            for uid, p in pairs(t.jogadores) do
                if type(p) == "table" and type(uid) == "string" then normalizar(p); estados[uid] = p end
            end
            legado = type(t.legado) == "table" and t.legado or nil
            legadoDono = type(t.legadoDono) == "string" and t.legadoDono or nil
        elseif t.feitas ~= nil or t.ativas ~= nil then
            normalizar(t); legado = t                 -- formato antigo (um dono so): vai para o primeiro jogador que aparecer
        end
    end
end
local function estadoDe(uid)
    carregar()
    local p = estados[uid]
    if not p then
        p = {}
        if legado and (not legadoDono or legadoDono == uid) then
            for k, v in pairs(legado) do p[k] = v end
            legado, legadoDono = nil, nil
            P.log("quests: progresso antigo passado para o jogador " .. tostring(uid))
        end
        normalizar(p)
        estados[uid] = p
    end
    return p
end
local function estadoAtual()
    if modo() == "cliente" then
        if not estadoRemoto then estadoRemoto = { feitas = 0, ativas = {}, serie = 0, seq = 0 } end
        return estadoRemoto
    end
    if modo() == "servidor" and not uidAtual then
        if not estadoVazio then estadoVazio = { feitas = 0, ativas = {}, serie = 0, seq = 0 } end
        return estadoVazio
    end
    return estadoDe(uidAtual or "local")
end
local function salvar()
    if modo() == "cliente" then return end
    carregar()
    local s = P.saveId()
    if not s then return end
    local j = {}
    for uid, p in pairs(estados) do j[uid] = p end
    local out = { jogadores = j }
    if legado then out.legado = legado; out.legadoDono = legadoDono end
    P.gravarArquivoLua(arq(s), out)
end
local prog = setmetatable({}, {
    __index = function(_, k) return estadoAtual()[k] end,
    __newindex = function(_, k, v) estadoAtual()[k] = v end,
})

-- estado de execucao por jogador (nao vai para o arquivo): timer da proxima quest, contagens, prazos, avisos
local rtPorUid, rtRemoto = {}, {}
local function rtNovo() return { prox = nil, cont = { t = -100, m = {} }, ultTick = nil, ultSalvo = nil, capPend = nil, verEquipeEm = nil, sigMenu = nil, tierT = -100, tierV = 1 } end
local function rtAtual()
    if modo() == "cliente" then
        if not rtRemoto.cont then rtRemoto = rtNovo() end
        return rtRemoto
    end
    local u = uidAtual or "local"
    local r = rtPorUid[u]
    if not r then r = rtNovo(); rtPorUid[u] = r end
    return r
end
Q.rt = setmetatable({}, {
    __index = function(_, k) return rtAtual()[k] end,
    __newindex = function(_, k, v) rtAtual()[k] = v end,
})
Q.cont = setmetatable({}, {
    __index = function(_, k) return rtAtual().cont[k] end,
    __newindex = function(_, k, v) rtAtual().cont[k] = v end,
})

-- ------------------------------------------------------------------ avisos e eventos para o cliente
-- no servidor o aviso tambem entra na fila do jogador: vai junto com o estado publicado e o cliente mostra la
-- O id do evento e monotono e BASEADO NO RELOGIO (os.time()*1000): depois de reiniciar o servidor o contador
-- continua de onde o tempo esta, nunca volta para 1. (Antes o contador zerava no restart e um cliente que ja
-- estava com o jogo aberto, com "ultimo id visto" alto, ignorava todos os avisos novos -> F10 atualizava, mas
-- nenhum aviso aparecia na tela.) O evento tambem guarda a hora (ts) para avisos velhos nao serem reenviados.
local EVENTO_VALIDADE = 20     -- segundos que um aviso fica na fila esperando o cliente buscar
local eventosPorUid, evSeq = {}, 0
local INSTANCIA = tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))   -- muda a cada carga do servidor
local function qEvento(uid, texto, seg, meta)
    if not uid then return end
    local agora = os.time()
    evSeq = math.max(evSeq + 1, agora * 1000)
    local l = eventosPorUid[uid]
    if not l then l = {}; eventosPorUid[uid] = l end
    l[#l + 1] = { id = evSeq, t = tostring(texto), s = tonumber(seg) or 6, ts = agora, meta = P.alerts and P.alerts.clean(meta) or nil }
    while #l > 12 do table.remove(l, 1) end
end
-- tira da fila os avisos que ja venceram (cliente que entra depois nao recebe aviso antigo de presente)
local function eventosVivos(uid)
    local l = eventosPorUid[uid]
    if not l then return {} end
    local agora = os.time()
    local vivos = {}
    for _, e in ipairs(l) do
        if agora - (tonumber(e.ts) or agora) <= EVENTO_VALIDADE then vivos[#vivos + 1] = e end
    end
    if #vivos ~= #l then eventosPorUid[uid] = vivos end
    return vivos
end

-- ------------------------------------------------------------------ utilidades
local function fmt(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    while true do
        local novo, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        s = novo
        if k == 0 then break end
    end
    return s
end
local function clamp(v, a, b) return math.max(a, math.min(b, v)) end

-- aviso azul (mesma faixa do aviso do mod, com a cor azul)
function P.avisoAzul(texto, segundos, meta)
    if P.alerts then
        local event=P.alerts.push(texto,segundos or 8,false,meta);if event then event.cor="azul" end
    else P.toast = { t = tostring(texto), ate = P.agora() + (segundos or 8), cor = "azul" } end
    P.log(texto)
    if ehServidor() and uidAtual then qEvento(uidAtual, texto, segundos or 8, meta) end
end

-- ------------------------------------------------------------------ reputacao
function Q.nivel() return math.min(100, math.floor(prog.feitas / D.QUESTS_POR_NIVEL)) end
function Q.feitas() return prog.feitas end
function Q.progressoNivel()                       -- 0..1 dentro do nivel atual
    if Q.nivel() >= 100 then return 1 end
    return (prog.feitas % D.QUESTS_POR_NIVEL) / D.QUESTS_POR_NIVEL
end

-- chances por rank no nivel nv: array de 8 (D C B A S SS SSS Special), soma 100
function Q.taxas(nv, comSerie)
    nv = clamp(nv or Q.nivel(), 0, 100)
    local a = math.floor(nv / 10) * 10
    local b = math.min(100, a + 10)
    local A, B = D.REP[a], D.REP[b]
    local f = (b == a) and 0 or (nv - a) / (b - a)
    local out, soma = {}, 0
    for i = 1, 8 do
        out[i] = A[i] + (B[i] - A[i]) * f
        soma = soma + out[i]
    end
    for i = 1, 8 do out[i] = out[i] * 100 / soma end
    if comSerie and (prog.serie or 0) > 0 then          -- Special dobra a cada quest normal concluida; os outros ranks dividem o resto
        local base = out[8]
        local ef = math.min(D.ESPECIAL_TETO or 100, base * 2 ^ prog.serie)
        if base < 100 then
            local f = (100 - ef) / (100 - base)
            for i = 1, 7 do out[i] = out[i] * f end
        end
        out[8] = ef
    end
    return out
end
function Q.serie() return prog.serie or 0 end

-- tipos liberados pelo nivel do jogador (D.NIVEL_TIPO); sem leitura do nivel (menu / carregando) libera so os simples
local function liberado(id)
    local L = P.nivelJogador() or 1
    return L >= ((D.NIVEL_TIPO and D.NIVEL_TIPO[id]) or 1)
end
function Q.tipoLiberado(id) return liberado(id) end

-- chance de cada tipo (%) no nivel de reputacao nv (Special sorteia o rank com as mesmas chances dos ranks normais); so conta os tipos liberados
function Q.pesosTipo(rank)
    local pesos, tot = {}, 0
    for i, T in ipairs(D.TIPOS) do
        pesos[i] = liberado(T.id) and T.w[rank] or 0
        tot = tot + pesos[i]
    end
    if tot <= 0 then for i, T in ipairs(D.TIPOS) do pesos[i] = (T.id == "coletor") and 1 or 0 end end
    return pesos
end
function Q.chancesTipos(nv, comSerie)
    local tx = Q.taxas(nv, comSerie)
    local pr = {}
    local bs, ts = Q.taxas(nv, false), 0
    for r = 1, 7 do ts = ts + bs[r] end
    for r = 1, 7 do pr[r] = tx[r] + (ts > 0 and tx[8] * bs[r] / ts or tx[8] / 7) end   -- Special segue as chances de rank
    local out = {}
    for ti, T in ipairs(D.TIPOS) do
        local c = 0
        for r = 1, 7 do
            local ps, tot = Q.pesosTipo(r), 0
            for _, w in ipairs(ps) do tot = tot + w end
            if tot > 0 then c = c + pr[r] * ps[ti] / tot end
        end
        out[ti] = c
    end
    return out
end

local function sortear(pesos)
    local tot = 0
    for i = 1, #pesos do tot = tot + pesos[i] end
    if tot <= 0 then return 1 end
    local x = math.random() * tot
    for i = 1, #pesos do
        x = x - pesos[i]
        if x < 0 then return i end
    end
    return #pesos
end

-- ------------------------------------------------------------------ tier, xp e rewards
local function tierAtual()
    local rt = rtAtual()
    if rt.tierT and P.agora() - rt.tierT < 3 then return rt.tierV or 1 end
    local Pl = P.nivelJogador()
    rt.tierT = P.agora()
    if Pl and DB and type(DB.limites) == "table" then
        for i, lim in ipairs(DB.limites) do if Pl <= lim then rt.tierV = i; return i end end
        rt.tierV = #DB.limites
        return rt.tierV
    end
    rt.tierV = rt.tierV or 1
    return rt.tierV
end
function Q.tier() return tierAtual() end

-- media de ouro e Dog Coin de um bau do mundo no tier t (tabela dos baus)
local function mediaBau(t)
    local m, d = nil, nil
    local T = DB and DB.tiers and DB.tiers[t]
    if T and type(T.W) == "table" then
        for _, e in ipairs(T.W) do
            if e[1] == "Money" and e[5] == 3 and not m then m = (e[2] + e[3]) / 2 end
            if e[1] == "DogCoin" and e[5] == 4 and not d then d = (e[2] + e[3]) / 2 end
        end
    end
    return m or (500 * 2 ^ (t - 1)), d or (12 * 2 ^ (t - 1))
end

local function opcoes()
    local sub = P.safe(function() return FindFirstOf("PalOptionSubsystem") end)
    if not P.valid(sub) then return nil end
    return P.safe(function() return sub.OptionWorldSettings end)
end
local cacheRate = { t = -100, v = 1, lido = false }
local function expRate(forcar)
    if not forcar and P.agora() - cacheRate.t < 2 then return cacheRate.v end      -- le de novo a cada 2 s (a rate pode mudar no jogo)
    cacheRate.t = P.agora()
    local ws = opcoes()
    local v = ws and P.num(P.safe(function() return ws.ExpRate end))
    if v and v > 0 then cacheRate.v, cacheRate.lido = v, true else cacheRate.lido = false end
    return cacheRate.v
end
-- bonus de XP do jogador (multiplicador, 1 = nenhum). Outros modulos podem definir P.xpBonusJogador() -> numero.
local function bonusJogador()
    local fixo = tonumber(P.cfg and P.cfg.questXpBonus)          -- ajuste manual (P.cfg.questXpBonus), se existir
    if fixo and fixo > 0 and fixo ~= 1 then return fixo end
    local f = P.xpBonusJogador
    if type(f) == "function" then
        local ok, v = pcall(f)
        v = ok and tonumber(v)
        if v and v > 0 then return v end
    end
    return 1
end
function Q.multXP() return expRate() * bonusJogador(), expRate(), bonusJogador() end
-- XP que o jogador precisa para o proximo nivel
local function xpDoNivel()
    local L = P.nivelJogador()
    local M = P.M
    if L and M and type(M.xp) == "table" and M.xp[L] and M.xp[L + 1] then return M.xp[L + 1] - M.xp[L], L end
    return 0, L
end

-- rewards de uma quest ao concluir (valores do tier ATUAL)
function Q.recompensa(q)
    local R = D.RANKS[q.rank]
    local t = tierAtual()
    local bm, bd = mediaBau(t)
    local need = xpDoNivel()
    local out = { xpPct = R.xp, xpPctEf = R.xp * expRate() * bonusJogador(), xp = need * R.xp / 100 * expRate() * bonusJogador(), anc = R.anc, ancQtd = t * q.rank, tier = t }
    if q.esp then out.ovo = true
    else
        local mm = (P.maestria and P.maestria.mult and tonumber(P.maestria.mult("masmorra"))) or 1
        if mm < 1 then mm = 1 end
        out.maestria = mm
        out.ouro = math.min(2100000000, math.floor(bm * R.bau * (D.OURO_X or 1) * mm))
        out.dog = math.min(2100000000, math.floor(bd * R.bau * (D.DOG_X or 1) * mm))
    end
    return out
end

-- ------------------------------------------------------------------ inventario
local function inventario()
    local pc = P.controle()
    return P.valid(pc) and (P.safe(function() return pc.PlayerState.InventoryData end) or P.safe(function() return pc.PlayerState:GetInventoryData() end)) or nil
end
local function dar(id, qtd)
    local inv = inventario()
    if not P.valid(inv) then return false end
    local resta, ok = math.floor(qtd), true
    while resta > 0 do
        local q = math.min(resta, 99999999)
        if not pcall(function() inv:AddItem_ServerInternal(FName(id), q, false, 0.0, true) end) then ok = false; break end
        resta = resta - q
    end
    return ok
end
-- contagem do proprio jogo (inventario inteiro, por id). Bone e Horn nao eram achados na varredura dos slots; o jogo os conta.
local METODOS_CONTA = { "GetItemCountByStaticId", "CountItemNumByStaticId", "GetItemNum", "CountItemNum", "GetItemCount", "TryGetItemNum" }
local metodoConta = nil
local function contagemJogo(ids)
    local pc = P.controle()
    if not P.valid(pc) then return nil end
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end) or nil
    if not P.valid(inv) then inv = inventario() end
    if not P.valid(inv) then return nil end
    local out, algum = {}, false
    for id in pairs(ids) do
        for _, m in ipairs(metodoConta and { metodoConta } or METODOS_CONTA) do
            local ok, v = pcall(function() return inv[m](inv, FName(id)) end)
            if ok and v ~= nil then
                if type(v) ~= "number" and type(v) ~= "string" then v = P.safe(function() return v:get() end) end
                v = P.num(v)
                if v and v >= 0 then
                    if not metodoConta then metodoConta = m; P.log("quests: inventario contado por " .. m) end
                    out[id] = v; algum = true
                    break
                end
            end
        end
    end
    return algum and out or nil
end
-- conta varios itens de uma vez (uma passada pelos containers do jogador + a contagem do jogo; vale a maior)
-- Bone e Horn nao estavam em Common/Essential (a contagem do jogo achava, a varredura nao): varre tambem DropSlot e FoodEquip
local CAMPOS = { "CommonContainerId", "DropSlotContainerId", "EssentialContainerId", "FoodEquipContainerId" }
local logConta = {}
local function contar(ids)
    local out, minus = {}, {}
    for id in pairs(ids) do out[id] = 0; minus[string.lower(id)] = id end
    for _, campo in ipairs(CAMPOS) do
        local c = P.containerJogador(campo, 1)
        local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
        local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, n do
            local sl = P.safe(function() return arr[i] end)
            local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            local k = id and minus[string.lower(id)]
            if k then
                if id ~= k and not logConta["caixa:" .. k] then logConta["caixa:" .. k] = true; P.log("quests: o slot guarda o id como '" .. id .. "' (pedido '" .. k .. "')") end
                out[k] = out[k] + (P.num(P.safe(function() return sl:GetStackCount() end)) or 0)
            end
        end
    end
    local jogo = contagemJogo(ids)
    if jogo then
        for id, v in pairs(jogo) do
            if v > out[id] then
                if not logConta[id] then logConta[id] = true; P.log(string.format("quests: contagem de %s: slots %d, jogo %d (usando a do jogo)", id, out[id], v)) end
                out[id] = v
            end
        end
    end
    return out
end
-- diagnostico de onde o item esta: por container (campos do jogador), por tipo de inventario e pelo container que o jogo indica para o id
local function conteudoContainer(c, id)
    local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
    local tot = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    local n, ids = 0, {}
    local min = string.lower(id)
    for i = 1, tot do
        local sl = P.safe(function() return arr[i] end)
        local sid = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
        if sid and string.lower(sid) == min then n = n + (P.num(P.safe(function() return sl:GetStackCount() end)) or 0) end
        if sid and sid ~= "None" and #ids < 6 then ids[#ids + 1] = sid end
    end
    return tot, n, table.concat(ids, ",")
end
local ultDiag = -100
local function diagItem(id)
    if P.agora() - ultDiag < 30 then return end
    ultDiag = P.agora()
    for _, campo in ipairs({ "CommonContainerId", "DropSlotContainerId", "EssentialContainerId", "FoodEquipContainerId", "WeaponLoadOutContainerId", "PlayerEquipArmorContainerId" }) do
        local c = P.containerJogador(campo, 0)
        if P.valid(c) then
            local tot, n, ids = conteudoContainer(c, id)
            P.log(string.format("quests: diag %s: %s slots=%d com o item=%d, 1os ids: %s", id, campo, tot, n, ids))
        else
            P.log("quests: diag " .. id .. ": " .. campo .. " nao encontrado")
        end
    end
    local pc = P.controle()
    local util = P.valid(pc) and P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end) or inventario()
    if P.valid(inv) then
        local ok, r1, r2 = pcall(function() return inv:GetInventoryTypeFromStaticItemID(FName(id)) end)
        P.log("quests: diag " .. id .. ": GetInventoryTypeFromStaticItemID -> " .. tostring(ok) .. " " .. tostring(r1))
        for _, forma in ipairs({ 1, 2 }) do
            local ok2, a, b = pcall(function()
                if forma == 1 then local out = {}; local r = inv:TryGetContainerFromStaticItemID(FName(id), out); return r, out end
                return inv:TryGetContainerFromStaticItemID(FName(id))
            end)
            local cont = (type(b) == "table" and (b.OutContainer or b[1])) or b
            if not (type(cont) == "userdata") then cont = a end
            local desc = tostring(ok2) .. " " .. tostring(a) .. " " .. tostring(b)
            if ok2 and type(cont) == "userdata" and P.valid(cont) then
                local tot, n, ids = conteudoContainer(cont, id)
                desc = desc .. string.format(" | container slots=%d com o item=%d, ids: %s", tot, n, ids)
            end
            P.log("quests: diag " .. id .. ": TryGetContainerFromStaticItemID forma " .. forma .. " -> " .. desc)
        end
    end
end
-- container que o jogo usa para o id (por TryGetContainerFromStaticItemID); nil se nao der
local function containerDoItem(id)
    local pc = P.controle()
    local util = P.valid(pc) and P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end) or inventario()
    if not P.valid(inv) then return nil end
    for _, forma in ipairs({ 1, 2 }) do
        local ok, a, b = pcall(function()
            if forma == 1 then local out = {}; local r = inv:TryGetContainerFromStaticItemID(FName(id), out); return r, out end
            return inv:TryGetContainerFromStaticItemID(FName(id))
        end)
        local cont = (type(b) == "table" and (b.OutContainer or b[1])) or b
        if not (type(cont) == "userdata") then cont = a end
        if ok and type(cont) == "userdata" and P.valid(cont) then return cont end
    end
end

-- tira n itens da mochila; confere pela contagem; se o AddItem negativo nao bastar, baixa a pilha direto
local function tirar(id, n)
    local c0 = contar({ [id] = true })[id]
    if c0 < n then P.log(string.format("quests: tirar %d %s: contagem agora %d (menor que o pedido)", n, id, c0)); return false end
    local inv = inventario()
    if P.diagCompra then P.log(string.format("compra: tirar %s x%d: AddItem_ServerInternal negativo (antes %d, inventario valido %s)", id, n, c0, tostring(P.valid(inv)))) end
    if P.valid(inv) then pcall(function() inv:AddItem_ServerInternal(FName(id), -n, false, 0.0, true) end) end
    local c1 = contar({ [id] = true })[id]
    local resta = n - (c0 - c1)
    if P.diagCompra then P.log(string.format("compra: depois do AddItem negativo: %d -> %d, falta tirar %d", c0, c1, resta)) end
    if resta > 0 then
        for _, campo in ipairs(CAMPOS) do
            local c = P.containerJogador(campo, 1)
            local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
            local tot = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
            for i = 1, tot do
                if resta <= 0 then break end
                local sl = P.safe(function() return arr[i] end)
                local sid = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
                if sid and string.lower(sid) == string.lower(id) then
                    local q = P.num(P.safe(function() return sl:GetStackCount() end)) or 0
                    local k = math.min(resta, q)
                    if k > 0 and pcall(function() sl.StackCount = q - k end) then
                        if q - k == 0 then
                            pcall(function() sl.ItemId.StaticId = FName("None") end)
                        end
                        pcall(function() sl:OnRep_StackCount() end)
                        resta = resta - k
                    end
                end
            end
        end
    end
    local c2 = contar({ [id] = true })[id]
    if (c0 - c2) < n then
        local cont = containerDoItem(id)
        if cont then
            local resta2 = n - (c0 - c2)
            local arr = P.safe(function() return cont.ItemSlotArray end)
            local tot = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
            for i = 1, tot do
                if resta2 <= 0 then break end
                local sl = P.safe(function() return arr[i] end)
                local sid = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
                if sid and string.lower(sid) == string.lower(id) then
                    local q = P.num(P.safe(function() return sl:GetStackCount() end)) or 0
                    local k = math.min(resta2, q)
                    if k > 0 and pcall(function() sl.StackCount = q - k end) then
                        if q - k == 0 then pcall(function() sl.ItemId.StaticId = FName("None") end) end
                        pcall(function() sl:OnRep_StackCount() end)
                        resta2 = resta2 - k
                    end
                end
            end
            c2 = contar({ [id] = true })[id]
        end
    end
    if (c0 - c2) < n then diagItem(id) end
    local ok = (c0 - c2) >= n
    P.log(string.format("quests: tirar %d %s da mochila: antes %d, depois %d -> %s", n, id, c0, c2, ok and "ok" or "FALHOU"))
    return ok
end
Q.tirar = tirar                                   -- usado tambem pelo Awakening (conquerer.lua)

-- ------------------------------------------------------------------ XP do jogador
local metodoXP = nil
local function xpLido(ip) return P.num(P.safe(function() return ip.SaveParameter.Exp end)) end
local function darXP(v)
    v = math.floor(v)
    if v <= 0 then return false, "xp 0" end
    local ip, pawn = P.jogadorIP()
    if not ip then return false, "player not found" end
    local L = P.nivelJogador()
    if L and L >= 255 then return false, "max level" end
    local E0, L0 = xpLido(ip) or 0, L or 0
    local pc = P.controle()
    local metodos = {
        function(q)                                         -- banco de XP do jogo (da XP e sobe de nivel)
            local util = StaticFindObject("/Script/Pal.Default__PalUtility")
            local db = util:GetExpDatabase(pc)
            db:AddExpValue_forPlayerParty_Server(q, { pawn }, true)
        end,
        function(q)                                         -- gerenciador de cheats
            local cm = P.safe(function() return pc.CheatManager end)
            if not P.valid(cm) then cm = FindFirstOf("PalCheatManager") end
            cm:AddPlayerExp(q)
        end,
        function(q) ip.SaveParameter.Exp = (xpLido(ip) or 0) + q end,      -- escreve direto (o nivel sobe no proximo XP ganho)
    }
    -- O jogo aplica por conta propria os bonus do jogador (estatua, comida) ao XP entregue. Para a quest dar exatamente o
    -- valor calculado aqui (% do nivel x rate x bonus), uma entrega pequena mede quanto o jogo multiplica e o resto e
    -- pedido ja dividido por esse fator.
    local function entregar(m, req)
        local a = xpLido(ip) or 0
        if not pcall(metodos[m], req) then return nil end
        local b = xpLido(ip) or a
        return b - a
    end
    local ordem = metodoXP and { metodoXP } or { 1, 2, 3 }
    for _, m in ipairs(ordem) do
        local sonda = math.min(v, 20000)
        local d0 = entregar(m, sonda)
        if d0 and d0 > 0 then
            if metodoXP ~= m then P.log("quests: XP entregue pelo metodo " .. m .. " (1=banco de XP, 2=cheat, 3=escrita direta)") end
            metodoXP = m
            local g = d0 / sonda
            local falta = v - d0
            local d1 = 0
            if falta >= 1 then
                local pedido = math.max(1, math.floor(falta / g))
                d1 = entregar(m, pedido) or 0
                P.log(string.format("quests: XP multiplicador do jogo medido x%.3f (sonda %d -> %d); pedido final %d -> %d", g, sonda, d0, pedido, d1))
            end
            P.log(string.format("quests: XP desejada %d; entregue %d; Exp do jogador %s -> %s (nivel %s -> %s)", v, d0 + d1, tostring(E0), tostring(xpLido(ip)), tostring(L0), tostring(P.nivelJogador())))
            return true
        end
    end
    metodoXP = nil
    return false, "no XP method worked"
end

-- ------------------------------------------------------------------ pals (Black Market)
local idLogado = 0
local function idDe(ip, h)
    local function guid(g)
        local a, b, c, d = P.num(g.A), P.num(g.B), P.num(g.C), P.num(g.D)
        if a and b and c and d and (a~=0 or b~=0 or c~=0 or d~=0) then return string.format("%x-%x-%x-%x", a, b, c, d) end
    end
    local id = P.safe(function() return guid(h:GetIndividualID().InstanceId) end)
        or P.safe(function() return guid(ip.IndividualId.InstanceId) end)
        or P.safe(function() return guid(ip:GetIndividualID().InstanceId) end)
        or P.safe(function() return guid(h.ID.InstanceId) end)
    if not id and idLogado < 3 then idLogado = idLogado + 1; P.log("quests: nao consegui ler o id de um pal da equipe") end
    return id
end
-- Keep elemental variants distinct. Only presentation prefixes are optional.
local function marketSpecies(v)
    if type(v) ~= "string" then return nil end
    local key = v:upper():gsub("^BOSS_", ""):gsub("^LUCKY_", "")
    if key ~= "" and key ~= "NONE" and key ~= "?" then return key end
end
local function palsDaEquipe()
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local oh = P.valid(util) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
    if not P.valid(oh) and ehServidor() and P.ctx and P.valid(P.ctx.pawn) then
        oh = P.safe(function() return util:GetOtomoHolderComponent(P.ctx.pawn) end)
    end
    if not P.valid(oh) and not ehServidor() then oh = P.safe(function() return FindFirstOf("PalOtomoHolderComponentBase") end) end
    if not P.valid(oh) then return nil end
    local max = P.num(P.safe(function() return oh:GetMaxOtomoNum() end)) or 5
    local out = {}
    for i = 0, max - 1 do
        local sl = P.safe(function() return oh:GetOtomoIndividualCharacterSlot(i) end)
        local h = P.valid(sl) and P.safe(function() return sl:GetHandle() end)
        local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
        if P.valid(ip) then
            local esp = marketSpecies(P.safe(function() return ip:GetCharacterID():ToString() end))
                or marketSpecies(P.safe(function() return ip.SaveParameter.CharacterID:ToString() end))
            out[#out + 1] = { idx = i, id = idDe(ip, h), ip = ip, esp = esp }
        end
    end
    return out
end
local function idsEquipe()
    local s = {}
    for _, p in ipairs(palsDaEquipe() or {}) do if p.id then s[p.id] = true end end
    return s
end
-- componente de rede do jogador em foco (no servidor FindFirstOf("PalNetworkPlayerComponent") pegaria um jogador qualquer)
local function npcDoJogador()
    local pc = P.controle()
    if P.valid(pc) then
        local cls = P.safe(function() return StaticFindObject("/Script/Pal.PalNetworkPlayerComponent") end)
        local c = P.valid(cls) and P.safe(function() return pc:GetComponentByClass(cls) end) or nil
        if P.valid(c) then return c end
    end
    if ehServidor() then return nil end
    return P.safe(function() return FindFirstOf("PalNetworkPlayerComponent") end)
end
-- remove da equipe os pals capturados NESTA quest (pelos ids guardados na captura; se nao der, os que nao estavam na
-- equipe quando a quest comecou). Nunca mexe em pal antigo. Devolve quantos saiu.
local function removerCapturados(q)
    local lista = palsDaEquipe()
    if not lista then return 0 end
    local alvo = {}
    for _, id in ipairs(q.ids or {}) do alvo[id] = true end
    local base = {}
    for _, id in ipairs(q.base or {}) do base[id] = true end
    local sel = {}
    for _, p in ipairs(lista) do if p.id and alvo[p.id] then sel[#sel + 1] = p end end
    for _, p in ipairs(lista) do                                -- pals novos da especie pedida que a contagem de ids nao pegou
        if #sel < (q.alvo or 5) and p.id and not alvo[p.id] and not base[p.id] and p.esp and p.esp == marketSpecies(q.especie) then sel[#sel + 1] = p end
    end
    table.sort(sel, function(x, y) return x.idx > y.idx end)       -- do ultimo slot para o primeiro
    local npc = npcDoJogador()
    local n = 0
    for _, p in ipairs(sel) do
        if P.valid(npc) and pcall(function() npc:RequestDropOtomoPal_ToServer(p.idx) end) then n = n + 1 end
    end
    P.log(string.format("quests: Black Market: %d capturados achados na equipe, %d removidos", #sel, n))
    return n
end

-- Paldex: quantas capturas o jogador ja tem de cada especie (chave normalizada em maiusculas)
local function normEsp(id) return ((tostring(id):gsub("^%u+_", "")):gsub("[^%w]", ""):upper()) end
local function capturasPaldex()
    local out = {}
    local pc = P.controle()
    local ps = P.valid(pc) and P.safe(function() return pc.PlayerState end)
    local rec = P.valid(ps) and P.safe(function() return ps:GetRecordData() end)
    if not P.valid(rec) then return out end
    pcall(function()
        local arr = rec.PalCaptureCount.Items
        for k = 1, #arr do
            local e = arr[k]
            local key = P.safe(function() return e.Key:ToString() end)
            local v = P.num(P.safe(function() return e.Value end))
            if key and v then out[(key:gsub("[^%w]", "")):upper()] = v end
        end
    end)
    return out
end

-- ------------------------------------------------------------------ texto da quest
local nomesCache = {}
local function nomeDe(id)
    local c = nomesCache[id]
    if c then return c end
    local n = P.nomePal and P.nomePal(id) or id
    if n == id then                                          -- nao achou: tira prefixo/sufixo de variante e tenta de novo
        local base = id:gsub("^%u+_", ""):gsub("_%u%l+$", ""):gsub("_%d+$", ""):gsub("%d+$", "")
        local n2 = P.D.pals[base] or P.D.pals[id:gsub("^%u+_", "")]
        if n2 then n = n2 else n = base:gsub("(%l)(%u)", "%1 %2") end
    end
    nomesCache[id] = n
    return n
end
-- metros do mini-mapa (mundo/100) -> coordenadas mostradas pelo mapa do jogo.
-- Formula do jogo (a mesma dos conversores da comunidade, confirmada nos exemplos deles): X = (Y_mundo - 158000) / 459 ; Y = (X_mundo + 123888) / 459
function Q.coordJogo(xm, ym)
    return math.floor((ym * 100 - 158000) / 459 + 0.5), math.floor((xm * 100 + 123888) / 459 + 0.5)
end
-- o mapa da World Tree fica depois de X = 347351 (cm), separado do continente
function Q.naArvore(xm, ym) return xm * 100 >= 347351 and ym * 100 >= -818197 and ym * 100 <= -476400 end
function Q.titulo(q)
    for _, T in ipairs(D.TIPOS) do if T.id == q.tipo then return P.T(T.nome) end end
    return q.tipo
end
function Q.descricao(q)
    local n = q.alvo or 1
    if q.tipo == "coletor" then return P.TF("Collect and deliver %s %s", fmt(n), P.T(q.nome))
    elseif q.tipo == "criador" then return P.TF("Craft and deliver %s %s", fmt(n), P.T(q.nome))
    elseif q.tipo == "cacador" then
        if q.x then
            local gx, gy = Q.coordJogo(q.x, q.y)
            return P.TF("Defeat the alpha %s  at X %d, Y %d%s", q.nome, gx, gy, Q.naArvore(q.x, q.y) and P.T("  (World Tree)") or "")
        end
        return P.TF("Defeat the alpha %s", q.nome)
    elseif q.tipo == "salvador" then return P.TF("Rescue %d Pal%s from camp cages", n, n > 1 and "s" or "")
    elseif q.tipo == "conquista" then return P.TF("Clear %d dungeon%s", n, n > 1 and "s" or "")
    elseif q.tipo == "mercado" then return P.TF("Capture %d %s  (new captures only, keep them in your party)", n, q.nome)
    elseif q.tipo == "gladiador" then return P.TF("Win %d The Last Gladiator challenge%s", n, n > 1 and "s" or "")
    elseif q.tipo == "arena" then return P.TF("Win %d arena battles", n)
    elseif q.tipo == "cerco" then return P.TF("Survive %d siege%s", n, n > 1 and "s" or "")
    elseif q.tipo == "torre" then return P.TF("Clear %d Endless Gauntlet stage%s", n, n > 1 and "s" or "")
    elseif q.tipo == "raid" then return P.TF("Defeat the raid boss %s", q.nome)
    end
    return q.tipo
end
local function itemQuest(q) return q.tipo == "coletor" or q.tipo == "criador" end
function Q.textoRecompensa(q)
    local r = Q.recompensa(q)
    local ef = r.xpPctEf or r.xpPct
    local pct = (math.abs(ef - math.floor(ef + 0.5)) < 0.05) and string.format("%d", math.floor(ef + 0.5)) or string.format("%.1f", ef)
    local p = { P.TF("XP %s%% (~%s)", pct, fmt(r.xp)) }
    if r.ovo then p[#p + 1] = P.T("1 Egg")
    else p[#p + 1] = P.TF("%s Gold", fmt(r.ouro)); p[#p + 1] = P.TF("%s Dog Coin", fmt(r.dog)) end
    p[#p + 1] = string.format("%s x%d", D.ANC_NOME[r.anc] or r.anc, r.ancQtd)
    return table.concat(p, "  -  ")
end

-- ------------------------------------------------------------------ gerar
local function escolher(pool, tier, rank)
    local ok = {}
    for _, e in ipairs(pool) do if e[3] <= tier and e[4] <= rank then ok[#ok + 1] = e end end
    if #ok == 0 then ok[1] = pool[1] end
    return ok[math.random(#ok)]
end
local function nomeAlfa(id) return nomeDe(id) end

-- filtra especies pelo nivel nativo (tabela nivelDe) numa janela em volta do nivel do jogador; relaxa se ficar vazio
local function porNivel(lista, nivelDe)
    local L = P.nivelJogador() or 1
    local topo = math.max(D.JANELA_MIN or 15, L + (D.JANELA_ACIMA or 10))
    local piso = L - (D.JANELA_ABAIXO or 40)
    local ok, abaixo = {}, {}
    for _, id in ipairs(lista) do
        local n = nivelDe(id)
        if n <= topo then
            abaixo[#abaixo + 1] = id
            if n >= piso then ok[#ok + 1] = id end
        end
    end
    if #ok > 0 then return ok end
    if #abaixo > 0 then return abaixo end
    -- nada dentro do teto: as de menor nivel
    local menor, saida = 1e9, {}
    for _, id in ipairs(lista) do menor = math.min(menor, nivelDe(id)) end
    for _, id in ipairs(lista) do if nivelDe(id) == menor then saida[#saida + 1] = id end end
    return (#saida > 0) and saida or lista
end
local function nivelAlfa(id)
    local N = D.NIVEL_ALFA
    return (N and (N[id] or N["Boss_" .. tostring(id):gsub("^BOSS_", "")])) or 45
end
local function nivelEspecie(id)
    local N, A = D.NIVEL_ESP, D.NIVEL_ALFA
    return (N and N[id]) or (A and A["BOSS_" .. id]) or 45
end

-- prazo (s) para concluir uma quest, pela dificuldade do mundo
local function prazo()
    local dif = P.dif and P.dif.atual or "normal"
    local base = (D.PRAZO and D.PRAZO[dif]) or 1800
    local nivel = P.conquerer and P.conquerer.nivelHabilidade("quest_delivery") or 0
    return math.floor(base * (1 + 0.33 * nivel) + 0.5)
end
function Q.prazo() return prazo() end

-- rank de uma quest Special: sorteado com as chances de rank da reputacao atual (sem a serie), nunca um rank com 0%
function Q.rankEspecial(nv)
    local tx = Q.taxas(nv, false)
    local pesos = {}
    for r = 1, 7 do pesos[r] = tx[r] end
    return sortear(pesos)
end

-- opts: rank (1..7), tipo (id), especial (bool)
function Q.novaQuest(opts)
    opts = opts or {}
    local rank, esp = opts.rank, opts.especial
    if not rank then
        local i = sortear(Q.taxas(nil, true))
        if i == 8 then esp = true; rank = Q.rankEspecial() else rank = i end
    end
    local tipo = opts.tipo
    if not tipo then tipo = D.TIPOS[sortear(Q.pesosTipo(rank))].id end
    if esp then prog.serie = 0 end                              -- chegou um Special: a chance volta ao padrao
    local t = tierAtual()
    prog.seq = prog.seq + 1
    local q = { n = prog.seq, rank = rank, tipo = tipo, esp = esp and true or nil, prog = 0, alvo = 1, resta = prazo() }
    q.total = q.resta
    q.deliveryNivel = P.conquerer and P.conquerer.nivelHabilidade("quest_delivery") or 0
    if tipo == "coletor" then
        local e = escolher(D.COLETA, t, rank)
        q.item, q.nome = e[1], e[2]
        q.alvo = math.max(10, math.floor(D.QTD_COLETA[rank] * e[5] / 10 + 0.5) * 10)
    elseif tipo == "criador" then
        local pool = {}
        for _, e in ipairs(D.CRIA) do pool[#pool + 1] = { e[1], e[2], e[3], e[4], e[5], false } end
        if rank >= 4 then for _, e in ipairs(D.EQUIP) do pool[#pool + 1] = { e[1], e[2], e[3], e[4], 1, true } end end
        local e = escolher(pool, t, rank)
        q.item, q.nome = e[1], e[2]
        if e[6] then q.alvo = D.QTD_EQUIP[rank] else q.alvo = math.max(5, math.floor(D.QTD_CRIA[rank] * e[5] / 5 + 0.5) * 5) end
    elseif tipo == "cacador" then
        local lista = {}
        for _, id in ipairs(D.ALFAS) do if D.ALFA_POS and D.ALFA_POS[id] then lista[#lista + 1] = id end end
        if #lista == 0 then lista = D.ALFAS end
        lista = porNivel(lista, nivelAlfa)
        local id = lista[math.random(#lista)]
        q.boss, q.nome = id, nomeAlfa(id)
        local pos = D.ALFA_POS and D.ALFA_POS[id]
        if pos then
            local k = math.random(#pos // 2)
            q.x, q.y = pos[2 * k - 1], pos[2 * k]                -- ponto de alfa dessa especie no mapa
        end
    elseif tipo == "salvador" then q.alvo = D.QTD_RESGATE[rank]
    elseif tipo == "conquista" then q.alvo = D.QTD_MASMORRA[rank]
    elseif tipo == "mercado" then
        q.alvo = D.QTD_MERCADO; q.ids = {}
        local dex, menos, todos = capturasPaldex(), {}, {}
        for _, id in ipairs(porNivel(D.MERCADO or {}, nivelEspecie)) do
            todos[#todos + 1] = id
            if (dex[normEsp(id)] or 0) < 5 then menos[#menos + 1] = id end        -- prefere especies com menos de 5 capturas na Paldex
        end
        local lista = (#menos > 0) and menos or todos
        if #lista == 0 then lista = { "SheepBall" } end
        q.especie = lista[math.random(#lista)]
        q.nome = nomeDe(q.especie)
        q.dex = dex[normEsp(q.especie)] or 0
        q.dexOk = next(dex) ~= nil                               -- a leitura da Paldex funcionou na criacao?
        local b = {}
        for id in pairs(idsEquipe()) do b[#b + 1] = id end
        q.base = b
    elseif tipo == "gladiador" then q.alvo = D.QTD_GLAD[rank]
    elseif tipo == "arena" then q.alvo = D.QTD_ARENA
    elseif tipo == "cerco" then q.alvo = D.QTD_CERCO[rank]
    elseif tipo == "torre" then q.alvo = D.QTD_TORRE[rank]
    elseif tipo == "raid" then
        local id = D.RAIDS[math.random(#D.RAIDS)]
        q.boss, q.nome = id, nomeDe(id)
    end
    return q
end

function Q.adicionar(opts, avisar)
    if #prog.ativas >= MAX_ATIVAS then return nil, P.TF("quest list is full (%d)", MAX_ATIVAS) end
    local q = Q.novaQuest(opts)
    prog.ativas[#prog.ativas + 1] = q
    salvar()
    if avisar ~= false then
        P.avisoAzul(P.TF("[Quest] Rank %s%s  %s: %s  (F10 > Quests)", D.RANKS[q.rank].id, q.esp and (" " .. P.T("SPECIAL")) or "", Q.titulo(q), Q.descricao(q)), 10,{kind="quest",phase="issued",key=tostring(q.n)})
    end
    return q
end

function Q.estenderAtivas(novoNivel)
    if ehCliente() then return end                 -- no cliente quem estende e o servidor
    local alteradas = 0
    for _, q in ipairs(prog.ativas) do
        local antigo = math.max(0, math.min(3, tonumber(q.deliveryNivel) or 0))
        if novoNivel > antigo then
            local total = tonumber(q.total) or tonumber(q.resta) or 0
            local base = total / (1 + 0.33 * antigo)
            local extra = math.floor(base * 0.33 * (novoNivel - antigo) + 0.5)
            q.total = total + extra
            q.resta = (tonumber(q.resta) or total) + extra
            q.deliveryNivel = novoNivel
            alteradas = alteradas + 1
        end
    end
    if alteradas > 0 then salvar(); P.log("conquerer: Quest Delivery estendeu " .. alteradas .. " quests ativas") end
end

-- ------------------------------------------------------------------ concluir
-- ovos: o item precisa nascer com os dados de ovo (pal dentro); AddItem sozinho gera um ovo vazio que nao choca.
local function contarOvos()
    local n = 0
    for _, campo in ipairs(CAMPOS) do
        local c = P.containerJogador(campo, 1)
        local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
        local tot = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, tot do
            local sl = P.safe(function() return arr[i] end)
            local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            if type(id) == "string" and id:find("^PalEgg") then n = n + (P.num(P.safe(function() return sl:GetStackCount() end)) or 1) end
        end
    end
    return n
end
local function gerenciadorCheat()
    local pc = P.controle()
    if not P.valid(pc) then P.log("quests: ovo: sem controle do jogador"); return nil end
    local cm = P.safe(function() return pc.CheatManager end)
    if P.valid(cm) then return cm, "controle" end
    cm = P.safe(function() return FindFirstOf("PalCheatManager") end)
    if P.valid(cm) then return cm, "FindFirstOf" end
    -- o jogo nao cria o gerenciador de cheats no modo normal: cria um e liga no controle
    local ok, e = pcall(function()
        local classe = StaticFindObject("/Script/Pal.PalCheatManager")
        cm = StaticConstructObject(classe, pc)
        pc.CheatManager = cm
    end)
    if not ok then P.log("quests: ovo: nao consegui criar o PalCheatManager: " .. tostring(e)) end
    if P.valid(cm) then return cm, "criado" end
    cm = P.safe(function() return pc.CheatManager end)
    if P.valid(cm) then return cm, "criado(2)" end
    P.log("quests: ovo: PalCheatManager indisponivel")
end
local function dadosDoOvo(sl)
    local obj = P.safe(function() return sl.DynamicItemData:get() end)
    if P.valid(obj) then return obj, "weak" end
    local ok, r1, r2 = pcall(function() return sl:TryGetDynamicItemData({}) end)
    local cand = (type(r2) == "userdata" and r2) or (type(r1) == "userdata" and r1) or nil
    if cand and not P.valid(cand) then cand = P.safe(function() return cand:get() end) end
    if P.valid(cand) then return cand, "try" end
    P.log(string.format("quests: ovo: sem dados dinamicos (weak=%s, Try=%s %s %s)", tostring(obj), tostring(ok), tostring(r1), tostring(r2)))
end
local function idOvoDoPal(pal)                              -- id do item de ovo que o proprio jogo usa para esse pal
    local ok, r = pcall(function()
        local mgr = FindFirstOf("PalItemIDManager")
        return mgr:GetStaticItemIdPalEgg(P.controle(), FName(pal), 0)
    end)
    local id = ok and r and (P.safe(function() return r:ToString() end) or (type(r) == "string" and r)) or nil
    if type(id) == "string" and id ~= "None" and id ~= "" then return id end
end
local function preencherOvo(obj, pal)                       -- dados de ovo completos: pal, nivel 1, genero, talentos
    pcall(function() obj.CharacterID = FName(pal) end)
    local sp = P.safe(function() return obj.SaveParameter end)
    if not sp then return end
    pcall(function() sp.CharacterID = FName(pal) end)
    pcall(function() sp.Level = 1 end)
    pcall(function() sp.Hp.Value = 1000 end)
    pcall(function() sp.FullStomach = 150 end)
    pcall(function() sp.PalReviveTimer = 0 end)
    pcall(function() sp.Gender = math.random(1, 2) end)
    for _, f in ipairs({ "Talent_HP", "Talent_Melee", "Talent_Shot", "Talent_Defense" }) do
        pcall(function() sp[f] = math.random(0, 100) end)
    end
end

local function ovoEspecial()
    local pool = {}
    for id in pairs(P.D.pals or {}) do
        if not id:find("^BOSS_") and not id:find("NPC") and not id:find("^GYM") and not id:find("^RAID") and not id:find("^SIEGE")
            and not id:find("^TW") and not id:find("Quest") and not id:find("^Male") and not id:find("^Female") then
            pool[#pool + 1] = id
        end
    end
    table.sort(pool)
    local deuses = D.DEUSES or {}
    local pal
    if #deuses > 0 and math.random() < 0.15 then pal = deuses[math.random(#deuses)]   -- 15% dos Special saem God
    else pal = pool[math.random(#pool)] end
    if not pal then return false end
    -- 1) ovo comum + pal escrito nos dados do ovo (confere lendo de volta). Escolhe um tipo de ovo que o jogador nao tem, para achar o slot certo.
    local ids = {}
    for _, id in ipairs(D.OVOS) do ids[id] = true end
    local tem = contar(ids)
    local ovo = D.OVOS[math.random(#D.OVOS)]
    for _, id in ipairs(D.OVOS) do if tem[id] == 0 then ovo = id; break end end
    local proprio = idOvoDoPal(pal)                          -- ovo do tipo certo para o pal (se o jogo informar)
    if proprio then
        local t2 = contar({ [proprio] = true })
        if t2[proprio] == 0 then ovo = proprio end
    end
    P.log("quests: ovo: pal " .. pal .. ", item " .. ovo .. (proprio and (" (do jogo: " .. proprio .. ")") or " (sem id do jogo)"))
    ids[ovo] = true
    local novo = (contar({ [ovo] = true })[ovo] == 0)
    if dar(ovo, 1) then
        -- o ovo recem-criado e o que tem os dados VAZIOS (CharacterID None). Antes so achava o slot se o jogador nao tivesse nenhum ovo desse
        -- tipo; com ovos iguais na mochila o ovo novo ficava sem pal (Pal sem identidade -> slot invisivel). Agora procura o vazio sempre.
        local function vazioId(x) return x == nil or x == "" or x == "None" end
        local function ovosVazios(acao)
            for _, campo in ipairs(CAMPOS) do
                local c = P.containerJogador(campo, 1)
                local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
                local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
                for i = n, 1, -1 do
                    local sl = P.safe(function() return arr[i] end)
                    local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
                    if id == ovo then
                        local obj, via = dadosDoOvo(sl)
                        if obj then
                            local cid = P.safe(function() return obj.CharacterID:ToString() end)
                            local cid2 = P.safe(function() return obj.SaveParameter.CharacterID:ToString() end)
                            if vazioId(cid) and vazioId(cid2) then
                                local r = acao(sl, obj, via, c, cid)
                                if r ~= nil then return r end
                            end
                        end
                    end
                end
            end
        end
        local ok1 = ovosVazios(function(sl, obj, via, c, antes)
            preencherOvo(obj, pal)
            local lido = P.safe(function() return obj.CharacterID:ToString() end)
            local lido2 = P.safe(function() return obj.SaveParameter.CharacterID:ToString() end)
            if lido ~= pal or lido2 ~= pal then                  -- uma segunda tentativa antes de desistir
                preencherOvo(obj, pal)
                lido = P.safe(function() return obj.CharacterID:ToString() end)
                lido2 = P.safe(function() return obj.SaveParameter.CharacterID:ToString() end)
            end
            pcall(function() sl:OnRep_DynamicItemData() end)
            pcall(function() c:OnUpdateSlotContent(sl) end)
            P.log(string.format("quests: ovo %s (dados via %s): CharacterID %s -> %s, SaveParameter.CharacterID = %s", ovo, via, tostring(antes), tostring(lido), tostring(lido2)))
            if lido == pal and lido2 == pal then return true end
            return nil
        end)
        if ok1 then return true, pal end
        -- nao conseguiu preencher: o ovo vazio NUNCA fica na mochila (viraria um Pal sem identidade)
        local tirou = ovosVazios(function(sl, obj, via, c)
            pcall(function() sl.ItemId.StaticId = FName("None") end)
            pcall(function() sl.StackCount = 0 end)
            pcall(function() sl:OnRep_ItemId() end)
            pcall(function() sl:OnRep_StackCount() end)
            pcall(function() c:OnUpdateSlotContent(sl) end)
            P.log("quests: ovo vazio removido da mochila (nao deu para escrever o pal nos dados do ovo)")
            return true
        end)
        if not tirou and novo then tirar(ovo, 1) end
    end
    -- 2) comando de cheat do jogo (GetPalEgg), conferindo se um ovo apareceu
    local antes = contarOvos()
    local cm, via = gerenciadorCheat()
    if cm then
        local ok, e = pcall(function() cm:GetPalEgg(FName(pal)) end)
        local depois = contarOvos()
        P.log(string.format("quests: ovo: GetPalEgg(%s) via %s -> %s, ovos %d -> %d", pal, tostring(via), ok and "ok" or ("erro: " .. tostring(e)), antes, depois))
        if ok and depois > antes then return true, pal end
    end
    P.log("quests: ovo especial FALHOU")
    return false
end

local function remover(q)
    for i, x in ipairs(prog.ativas) do if x == q or x.n == q.n then table.remove(prog.ativas, i); return true end end
    return false
end

function Q.concluir(q)
    if not remover(q) then return false end
    Q.rt.tierT = -100; cacheRate.t = -100
    local r = Q.recompensa(q)
    local linhas = {}
    if r.ouro and r.ouro > 0 and dar("Money", r.ouro) then linhas[#linhas + 1] = fmt(r.ouro) .. " Gold" end
    if r.dog and r.dog > 0 and dar("DogCoin", r.dog) then linhas[#linhas + 1] = P.TF("%s Dog Coin", fmt(r.dog)) end
    if r.ancQtd > 0 and dar(r.anc, r.ancQtd) then linhas[#linhas + 1] = string.format("%s x%d", D.ANC_NOME[r.anc] or r.anc, r.ancQtd) end
    if r.ovo then
        local ok, pal = ovoEspecial()
        if ok then linhas[#linhas + 1] = pal and ("Egg (" .. nomeDe(pal) .. ")") or "1 Egg"
        else linhas[#linhas + 1] = "Egg failed (see log)" end
    end
    do
        local mt, mw, mj = Q.multXP()
        P.log(string.format("quests: [nivel do jogador %s] XP do rank %s = %s%% do nivel (%s) x rate do mundo %.3f (%s) x bonus %.3f = %s",
            tostring(P.nivelJogador()), D.RANKS[q.rank].id, r.xpPct, fmt(xpDoNivel()), mw, cacheRate.lido and "lida" or "NAO LIDA, usando 1", mj, fmt(r.xp)))
    end
    local okx, erro = darXP(r.xp)
    if okx then table.insert(linhas, 1, string.format("%s XP", fmt(r.xp)))
    elseif r.xp > 0 then P.log("quests: XP nao entregue: " .. tostring(erro)) end
    local nvAntes = Q.nivel()
    prog.feitas = prog.feitas + 1
    if not q.esp then prog.serie = math.min(30, (prog.serie or 0) + 1) end       -- a chance de Special dobra a cada quest normal
    salvar()
    local nvDepois = Q.nivel()
    P.avisoAzul(string.format("[Quest complete] Rank %s %s: %s", D.RANKS[q.rank].id, Q.titulo(q), table.concat(linhas, ", ")), 10,{kind="quest",phase="result",key=tostring(q.n)})
    if nvDepois > nvAntes then P.log("quests: reputacao subiu para o nivel " .. nvDepois) end
    return true
end

-- ------------------------------------------------------------------ eventos do jogo
local function casa(q, dado)
    if q.tipo == "mercado" or q.tipo == "salvador" or q.tipo == "conquista" or q.tipo == "gladiador" or q.tipo == "arena"
        or q.tipo == "cerco" or q.tipo == "torre" then return true end
    if q.tipo == "cacador" then return dado == q.boss end
    if q.tipo == "raid" then
        if type(dado) ~= "string" then return true end      -- nao deu para ler a especie do chefe: conta qualquer raid
        return dado == q.boss or dado:gsub("_2$", "") == q.boss
    end
    return false
end
function Q.evento(tipo, dado)
    local lista = {}
    for _, q in ipairs(prog.ativas) do if q.tipo == tipo then lista[#lista + 1] = q end end
    if #lista == 0 then return end
    for _, q in ipairs(lista) do
        if casa(q, dado) then
            if tipo == "mercado" and type(dado) == "string" then q.ids = q.ids or {}; q.ids[#q.ids + 1] = dado end
            q.prog = (q.prog or 0) + 1
            P.log(string.format("quests: %s %d/%d (%s)", tipo, q.prog, q.alvo, tostring(dado)))
            if q.prog >= q.alvo then
                if tipo == "mercado" then pcall(removerCapturados, q) end
                Q.concluir(q)
            else
                salvar()
                P.avisoAzul(string.format("[Quest] %s: %d/%d", Q.titulo(q), q.prog, q.alvo), 5,{kind="quest",phase="progress",key=tostring(q.n)})
            end
            if tipo == "raid" or tipo == "cacador" then break end   -- um evento conta para uma quest do tipo
        end
    end
end

-- Black Market, contagem principal: capturas da especie na Paldex desde o inicio da quest (so sobe com captura de verdade)
function Q.pollDex()
    local qs = {}
    for _, q in ipairs(prog.ativas) do if q.tipo == "mercado" and q.dex then qs[#qs + 1] = q end end
    if #qs == 0 then return end
    local dex = capturasPaldex()
    if next(dex) == nil then return end
    for _, q in ipairs(qs) do
        local agora = dex[normEsp(q.especie)] or 0
        if not q.dexOk then q.dex, q.dexOk = agora, true end     -- primeira leitura valida vira a base
        local delta = math.min(q.alvo, agora - q.dex)
        if agora < q.dex then q.dex = agora end                  -- contagem diminuiu (outro save/ajuste): recomeca a base
        if delta > (q.prog or 0) then
            q.prog = delta
            P.log(string.format("quests: Black Market %d/%d (%s, Paldex %d -> %d)", q.prog, q.alvo, q.especie, q.dex, agora))
            salvar()
            if q.prog >= q.alvo then
                P.avisoAzul(string.format("[Quest] Black Market: %d/%d %s captured. Keep them in your party and press Deliver (F10 > Quests)", q.prog, q.alvo, q.nome), 9,{kind="quest",phase="ready",key=tostring(q.n)})
            else
                P.avisoAzul(string.format("[Quest] Black Market: %d/%d %s", q.prog, q.alvo, q.nome), 5,{kind="quest",phase="progress",key=tostring(q.n)})
            end
        end
    end
end

-- Black Market, apoio: depois de uma captura, procura na equipe pals NOVOS da especie pedida
Q.rt.capPend = nil
function Q.verificarCapturas()
    local qs = {}
    for _, q in ipairs(prog.ativas) do if q.tipo == "mercado" then qs[#qs + 1] = q end end
    if #qs == 0 then Q.rt.capPend = nil; return end
    local lista = palsDaEquipe()
    if not lista then return end
    for _, q in ipairs(qs) do
        local base, vistos = {}, {}
        for _, id in ipairs(q.base or {}) do base[id] = true end
        q.ids = q.ids or {}
        for _, id in ipairs(q.ids) do vistos[id] = true end
        local novos = 0
        for _, p in ipairs(lista) do
            if p.id and p.esp and p.esp == marketSpecies(q.especie) and not base[p.id] and not vistos[p.id] and #q.ids < q.alvo then
                q.ids[#q.ids + 1] = p.id; vistos[p.id] = true; novos = novos + 1
            end
        end
        if novos > 0 then
            q.prog = math.max(q.prog or 0, #q.ids)
            P.log(string.format("quests: Black Market %d/%d (%s, pals na equipe)", q.prog, q.alvo, q.especie))
            salvar()
        end
    end
end

-- modo cliente (servidor dedicado): manda o pedido para o servidor; quem entrega/remove e o servidor
local function pedirServidor(acao, n)
    local uid = P.uidJogador()
    local QN = P.questnet
    if uid and QN and QN.pedido("quest " .. uid .. " " .. acao .. " " .. tostring(n)) then return true end
    return false
end
-- entregar itens (Collector / Crafter), pelo botao Deliver
function Q.entregar(q)
    if ehCliente() then
        if pedirServidor("deliver", q.n) then return true end
        return false, "server not reachable", q.tipo == "coletor" and not q.esp and "collector_not_queued" or nil
    end
    if q.tipo == "mercado" then
        if (q.prog or 0) < q.alvo then return false, string.format("capture %d more %s first", q.alvo - (q.prog or 0), q.nome) end
        local lista = palsDaEquipe()
        if not lista then return false, "party not found" end
        local base = {}
        for _, id in ipairs(q.base or {}) do base[id] = true end
        local sel, seen, want = {}, {}, marketSpecies(q.especie)
        local old, missing, other, repeated = 0, 0, 0, 0
        for _, p in ipairs(lista) do
            if not p.id or not p.esp then missing = missing + 1
            elseif p.esp ~= want then other = other + 1
            elseif base[p.id] then old = old + 1
            elseif seen[p.id] then repeated = repeated + 1
            else
                seen[p.id] = true
                if #sel < q.alvo then sel[#sel+1] = p end
            end
        end
        P.log(string.format("quests: Black Market party=%d eligible=%d species=%s old=%d missing=%d other=%d duplicate=%d",
            #lista, #sel, tostring(want), old, missing, other, repeated))
        if #sel < q.alvo then
            return false, string.format("В отряде подходят %d из %d %s. Уже в отряде при выдаче: %d. Другой вид: %d. Нет данных: %d. Дубликаты: %d.",
                #sel, q.alvo, q.nome, old, other, missing, repeated)
        end
        table.sort(sel, function(x, y) return x.idx > y.idx end)
        local npc = npcDoJogador()
        if not P.valid(npc) then return false, "could not remove the Pals" end
        local n = 0
        for _, p in ipairs(sel) do
            if pcall(function() npc:RequestDropOtomoPal_ToServer(p.idx) end) then n = n + 1 end
        end
        if n < #sel then return false, "could not remove the Pals" end
        Q.rt.verEquipeEm = P.agora() + 2                             -- confere no log se sairam da equipe
        Q.concluir(q)
        return true
    end
    if not itemQuest(q) then return false, "not a delivery quest" end
    local c = contar({ [q.item] = true })[q.item]
    P.log(string.format("quests: Deliver clicado: %s (%s) contagem %s / alvo %s", tostring(q.item), tostring(q.tipo), tostring(c), tostring(q.alvo)))
    if c < q.alvo then return false, string.format("missing %s (%s/%s)", q.nome, fmt(c), fmt(q.alvo)) end
    if not tirar(q.item, q.alvo) then return false, "could not remove the items" end
    q.prog = q.alvo
    Q.concluir(q)
    return true
end
-- depois de abandonar (ou perder o prazo) a proxima quest chega em ~1 min, se o relogio normal nao for mais curto
local function acelerarProxima()
    local alvo = P.agora() + (D.ESPERA_ABANDONO or 60)
    if not Q.rt.prox or Q.rt.prox > alvo then Q.rt.prox = alvo end
end
function Q.abandonar(q)
    if ehCliente() then
        if pedirServidor("abandon", q.n) then return true end
        return false
    end
    if remover(q) then
        acelerarProxima()
        salvar()
        P.log("quests: quest abandonada (" .. Q.titulo(q) .. ")")
        return true
    end
end
function Q.ativas() return prog.ativas end

-- contagem em cache para a aba (no maximo a cada 3 s)
function Q.atualizarContagens(forcar)
    if not forcar and P.agora() - Q.cont.t < 3 then return end
    Q.cont.t = P.agora()
    local ids, tem = {}, false
    for _, q in ipairs(prog.ativas) do if itemQuest(q) then ids[q.item] = true; tem = true end end
    Q.cont.m = tem and contar(ids) or {}
end

-- ------------------------------------------------------------------ ganchos
local ultimo = {}
local function trava(k, s)
    k = (uidAtual or "") .. "|" .. k                      -- trava separada por jogador (servidor multijogador)
    if os.clock() - (ultimo[k] or -100) < s then return false end
    ultimo[k] = os.clock(); return true
end
local function temQuest(tipo)
    for _, q in ipairs(prog.ativas) do if q.tipo == tipo then return true end end
    return false
end

-- ------------------------------------------------------------------ jogadores (servidor multijogador)
-- cada jogador online vira um contexto: P.usarJogador faz P.controle/P.jogadorIP/P.containerJogador responderem por ele
local function jogadorDe(pc)
    if not P.valid(pc) then return nil end
    local pawn = P.safe(function() return pc.Pawn end)
    local ip = P.valid(pawn) and P.safe(function() return pawn:GetCharacterParameterComponent().IndividualParameter end) or nil
    if not P.valid(ip) then return nil end
    if P.safe(function() return ip.SaveParameter.IsPlayer end) == false then return nil end
    local uid = P.uidJogador(pc)
    if not uid then return nil end
    return { pc = pc, ip = ip, pawn = pawn, uid = uid }
end
local function jogadoresOnline()
    local out = {}
    local pcs = P.safe(function() return FindAllOf("PalPlayerController") end)
    if type(pcs) ~= "table" then return out end
    for _, pc in ipairs(pcs) do
        local j = jogadorDe(pc)
        if j then out[#out + 1] = j end
    end
    return out
end
local function entrar(j)
    uidAtual = j and j.uid or nil
    P.usarJogador(j and { pc = j.pc, ip = j.ip, pawn = j.pawn, uid = j.uid } or nil)
end
local function sair() uidAtual = nil; P.usarJogador(nil) end
-- roda fn para cada jogador (servidor) ou uma vez para o jogador local (single/host); no cliente nao roda nada
local function paraCadaJogador(fn)
    if ehCliente() then return end
    if ehServidor() then
        for _, j in ipairs(jogadoresOnline()) do
            entrar(j)
            local ok, e = pcall(fn, j)
            if not ok then P.log("quests: erro no jogador " .. tostring(j.uid) .. ": " .. tostring(e)) end
            sair()
        end
    else
        entrar(nil)
        local ok, e = pcall(fn, nil)
        if not ok then P.log("quests: erro: " .. tostring(e)) end
        sair()
    end
end

-- maestrias ja avisam: boss de masmorra (masmorra), invasao vencida (invasao), Gauntlet (gauntlet), Last Gladiator (arena), arena real (arenareal)
local MAPA_MAESTRIA = { masmorra = "conquista", invasao = "cerco", gauntlet = "torre", arena = "gladiador", arenareal = "arena" }
do
    local M = P.maestria
    if M and type(M.xp) == "function" then
        local velho = M.xp
        M.xp = function(id, ...)
            local t = MAPA_MAESTRIA[id]
            if t then
                if ehCliente() then
                    -- no cliente nada: quem conta e o servidor
                elseif ehServidor() and not uidAtual then
                    if not (M.duplicado and M.duplicado(id)) then
                        paraCadaJogador(function() pcall(Q.evento, t) end)   -- evento global do servidor: vale para os jogadores online
                    end
                elseif not (M.duplicado and M.duplicado(id)) then
                    pcall(Q.evento, t)
                end
            end
            return velho(id, ...)
        end
    else
        P.log("quests: P.maestria.xp nao achada (dungeon/siege/Gauntlet/Gladiator/arena sem deteccao)")
    end
end

local function ipDoPersonagem(ch)
    return P.safe(function() return ch:GetCharacterParameterComponent().IndividualParameter end)
end
local function idPal(ch)
    local ip = ipDoPersonagem(ch)
    return P.valid(ip) and P.safe(function() return ip.SaveParameter.CharacterID:ToString() end) or nil
end

-- alfa (BOSS_*) morreu perto de voce
local okA = pcall(RegisterHook, "/Script/Pal.PalCharacter:OnDeadCharacter", function(self)
    if ehCliente() then return end
    paraCadaJogador(function()
    if not temQuest("cacador") and not temQuest("raid") then return end
    local ch = P.safe(function() return self:get() end)
    if not P.valid(ch) then return end
    local id = idPal(ch)
    if type(id) == "string" and id:find("^RAID_") then
        if trava("raidmorte_" .. id, 20) then
            P.log("quests: morte de chefe de raid " .. id)
            if trava("raid", 20) then Q.evento("raid", id) end
        end
        return
    end
    if type(id) ~= "string" or not id:find("^BOSS_") then return end
    if P.num(P.safe(function() return ipDoPersonagem(ch):GetGroupType() end)) == 4 then return end     -- alfa seu (capturado) nao e caca
    local _, eu = P.jogadorIP()
    if P.valid(eu) then
        local a, b = P.safe(function() return ch:K2_GetActorLocation() end), P.safe(function() return eu:K2_GetActorLocation() end)
        if a and b then
            local dx, dy = (P.num(a.X) or 0) - (P.num(b.X) or 0), (P.num(a.Y) or 0) - (P.num(b.Y) or 0)
            if dx * dx + dy * dy > 15000 ^ 2 then return end           -- 150 m
        end
    end
    if not trava("alfa_" .. id, 5) then return end
    Q.evento("cacador", id)
    end)
end)
P.log("quests: gancho de morte de alfa " .. (okA and "instalado" or "FALHOU"))
-- capturar o alfa tambem conta como caca (o gancho de captura do jogo nao dispara; alfas.lua detecta e avisa por aqui)
P.ouvintesCapturaAlfa = P.ouvintesCapturaAlfa or {}
P.ouvintesCapturaAlfa[#P.ouvintesCapturaAlfa + 1] = function(id, x, y)
    if ehCliente() then return end
    paraCadaJogador(function()
    if not temQuest("cacador") or type(id) ~= "string" then return end
    local _, eu = P.jogadorIP()
    if P.valid(eu) and x and y then
        local b = P.safe(function() return eu:K2_GetActorLocation() end)
        if b and ((P.num(b.X) or 0) - x) ^ 2 + ((P.num(b.Y) or 0) - y) ^ 2 > 15000 ^ 2 then return end     -- 150 m
    end
    if not trava("alfa_" .. id, 5) then return end
    Q.evento("cacador", id)
    end)
end

local acampamentosConquerer = {}
if P.mapa and P.mapa.paraCada then P.mapa.paraCada(function(x, y, cat)
    if cat[1] == "enemy_camp" then acampamentosConquerer[#acampamentosConquerer + 1] = { x, y } end
end) end
-- gaiola de acampamento aberta
local okG = pcall(RegisterHook, "/Script/Pal.PalCapturedCage:CapturePal_ServerInternal", function(self)
    if ehCliente() then return end
    local o = P.safe(function() return self:get() end)
    if P.conquerer and P.valid(o) then pcall(function()
        local cage = o
        local pos = cage:K2_GetActorLocation()
        local x, y = (P.num(pos.X) or 0) / 100, (P.num(pos.Y) or 0) / 100
        local melhor, dist = nil, 150 * 150
        for _, p in ipairs(acampamentosConquerer) do
            local d = (p[1] - x)^2 + (p[2] - y)^2
            if d < dist then melhor, dist = p, d end
        end
        if melhor then P.conquerer.registrar("enemy_camp", string.format("%d:%d", melhor[1], melhor[2]), 1) end
    end) end
    paraCadaJogador(function()
        if not temQuest("salvador") then return end
        local k = o and (P.safe(function() return o:GetAddress() end) or 0) or 0
        if not trava("gaiola_" .. tostring(k), 20) then return end
        Q.evento("salvador")
    end)
end)
P.log("quests: gancho de gaiola " .. (okG and "instalado" or "FALHOU"))

-- captura bem-sucedida: marca uma janela de 12 s em que pals novos da especie pedida entram na contagem
local okC = pcall(RegisterHook, "/Script/Pal.PalCaptureJudgeObject:OnCaptureSuccess", function(self, personagem)
    if ehCliente() then return end
    paraCadaJogador(function()
        if not temQuest("mercado") then return end
        Q.rt.capPend = P.agora()
        local ch = personagem and P.safe(function() return personagem:get() end)
        P.log("quests: captura detectada" .. (P.valid(ch) and (": " .. tostring(idPal(ch))) or ""))
    end)
end)
P.log("quests: gancho de captura " .. (okC and "instalado" or "FALHOU"))

-- raid terminada (vitoria: chefe morto ou tempo sobrando)
local okR = pcall(RegisterHook, "/Script/Pal.PalRaidBossComponent:OnEndBattle_Server_BP", function(self)
    if ehCliente() then return end
    local comp = P.safe(function() return self:get() end)
    if not P.valid(comp) then return end
    local mortos = P.num(P.safe(function() return #comp.DeadRaidBossPalList end)) or 0
    local resta = P.num(P.safe(function() return comp.RemainBattleTimer end)) or 0
    if mortos <= 0 and resta <= 1 then return end
    local achado = nil
    local function ler(campo)
        pcall(function()
            local arr = comp[campo]
            local n = P.num(#arr) or 0
            for i = 1, n do
                local el = arr[i]
                local ch = P.safe(function() return el:get() end) or el
                local id = P.valid(ch) and idPal(ch) or nil
                if type(id) == "string" and id:find("^RAID_") then achado = achado or id end
            end
        end)
    end
    ler("RaidBossPalList"); if not achado then ler("DeadRaidBossPalList") end
    if achado and P.conquerer then
        local cid = P.conquerer.raidId and P.conquerer.raidId(achado) or achado
        if cid then
            local ultra = cid:match("_2$") ~= nil
            P.conquerer.registrar(ultra and "raid_ultra" or "raid_normal", cid, ultra and 3 or 2)
        else
            P.log("conquerer: raid fora do catalogo, nao conta: " .. tostring(achado))
        end
    end
    paraCadaJogador(function()
        if not temQuest("raid") or not trava("raid", 30) then return end
        Q.evento("raid", achado)
    end)
end)
P.log("quests: gancho de raid " .. (okR and "instalado" or "FALHOU"))

-- ------------------------------------------------------------------ relogio (a cada 2 s)
P.aoNovoMundo(function()
    Q.rt.prox = nil
    rtPorUid, rtRemoto = {}, {}
    estados, idCarregado, legado, legadoDono = {}, nil, nil, nil
    estadoRemoto, estadoVazio = nil, nil
end)
local function verificarProntas()
    local tem = false
    for _, q in ipairs(prog.ativas) do if itemQuest(q) and not q.avisado then tem = true end end
    if not tem then return end
    Q.atualizarContagens(true)
    for _, q in ipairs(prog.ativas) do
        if itemQuest(q) and not q.avisado and (Q.cont.m[q.item] or 0) >= q.alvo then
            q.avisado = true
            P.avisoAzul(string.format("[Quest] Ready to deliver: %s  (F10 > Quests > Deliver)", Q.descricao(q)), 8,{kind="quest",phase="ready",key=tostring(q.n)})
        end
    end
end
local function clampDt(d) return (d < 0 and 0) or (d > 10 and 10) or d end
function Q.proximaEm() return Q.rt.prox and math.max(0, Q.rt.prox - P.agora()) or nil end
function Q.pularTimer() Q.rt.prox = P.agora() end
-- ------------------------------------------------------------------ publicacao do estado (servidor) e pedidos
local function serialLinha(v)
    local s = P.serial(v)
    s = s:gsub("\\\n", "\\n")          -- string com quebra de linha: %q grava "\" + newline; vira "\n" de verdade
    s = s:gsub("\n", " ")
    return s
end
local function publicarEstadoJogador(uid)
    if not ehServidor() or not uid then return end
    local sc = srvcmd()
    local SCb = sc and sc.bridge
    if not SCb then return end
    local p = estadoDe(uid)
    local r = rtPorUid[uid] or rtNovo()
    local payload = {
        t = os.time(),
        est = { feitas = p.feitas, serie = p.serie, seq = p.seq, ativas = p.ativas },
        prox = r.prox and math.max(0, r.prox - P.agora()) or 0,
        ev = eventosVivos(uid),
        si = INSTANCIA,                -- identidade desta carga do servidor (o cliente zera a contagem de avisos se mudar)
    }
    if P.maestria and P.maestria.estado then       -- progresso das maestrias DESTE jogador no servidor (o cliente espelha: maestrias.lua)
        local okm, mae = pcall(P.maestria.estado, uid)
        if okm and type(mae) == "table" then payload.mae = mae end
    end
    if sc.publicarRotas then payload.colroute = sc.publicarRotas() end
    local s = serialLinha(payload)
    local caminho = SCb .. "qstate_" .. uid .. ".txt"
    local tmp = caminho .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then return end
    local ok = pcall(f.write, f, s)
    f:close()
    if not ok then return end
    os.remove(caminho)
    os.rename(tmp, caminho)
end
-- pedido de um cliente (servcmd "quest <uid> <acao> <n>"): entrega/abandono na conta DESTE jogador
function P.questsPedido(uid, acao, arg)
    if not ehServidor() then return false end
    local j = nil
    for _, x in ipairs(jogadoresOnline()) do if x.uid == uid then j = x; break end end
    if not j then P.log("quests: pedido para jogador offline: " .. tostring(uid)); return false end
    entrar(j)
    local n = tonumber(arg)
    local alvo
    for _, q in ipairs(prog.ativas) do if q.n == n then alvo = q; break end end
    local ok, r = false, "quest not found"
    if alvo then
        if acao == "deliver" then ok, r = Q.entregar(alvo)
        elseif acao == "abandon" then ok, r = Q.abandonar(alvo) end
    end
    pcall(publicarEstadoJogador, uid)
    sair()
    P.log(string.format("quests: pedido %s %s %s -> %s %s", tostring(uid), tostring(acao), tostring(arg), tostring(ok), tostring(r or "")))
    return ok
end

-- ------------------------------------------------------------------ cliente fino (servidor dedicado)
local ultimoPayload, ultimoEv, ultimoSi = nil, 0, nil
local clienteLogado, semEstado, avisouSem = false, 0, false
local function tickCliente(b)
    local QN = P.questnet
    if not QN then return end
    local uid = P.uidJogador()
    if not uid then return end
    QN.uid = uid
    if b % 4 == 0 then QN.configurar(uid) end
    if b % 2 == 0 then
        local linha = QN.lerEstado(uid)
        if linha then semEstado, avisouSem = 0, false else semEstado = semEstado + 1 end
        if linha and linha ~= ultimoPayload then
            ultimoPayload = linha
            local ok, p = pcall(function() return load("return " .. linha, "qstate", "t", {})() end)
            if ok and type(p) == "table" and type(p.est) == "table" then
                normalizar(p.est)
                estadoRemoto = p.est
                local sc = srvcmd()
                if sc and sc.receberRotas then pcall(sc.receberRotas,p.colroute,p.t) end
                if type(p.mae) == "table" and P.maestria and P.maestria.aplicarRemoto then pcall(P.maestria.aplicarRemoto, p.mae) end
                local rt = rtAtual()
                rt.prox = P.agora() + (tonumber(p.prox) or 0)
                if not clienteLogado then
                    clienteLogado = true
                    P.log(string.format("quests: estado recebido do servidor (%d ativa(s), feitas=%d)", #estadoRemoto.ativas, estadoRemoto.feitas or 0))
                end
                if type(p.ev) == "table" then
                    -- servidor reiniciou (outra instancia): recomeca a contagem de avisos vistos
                    if p.si ~= nil and p.si ~= ultimoSi then
                        ultimoSi = p.si
                        ultimoEv = 0
                    end
                    -- compatibilidade: servidor com contador antigo (ids menores que o ultimo visto)
                    local maior = 0
                    for _, ev in ipairs(p.ev) do local id = tonumber(ev.id) or 0; if id > maior then maior = id end end
                    if maior > 0 and maior < ultimoEv then ultimoEv = 0 end
                    for _, ev in ipairs(p.ev) do
                        local id = tonumber(ev.id) or 0
                        if id > ultimoEv then
                            ultimoEv = id
                            local seg = tonumber(ev.s) or 6
                            if P.alerts then
                                local item=P.alerts.push(ev.t,seg,false,ev.meta);if item then item.cor="azul" end
                            else P.toast = { t = tostring(ev.t), ate = P.agora() + seg, cor = "azul" } end
                            P.log("quests: aviso do servidor: " .. tostring(ev.t))
                        end
                    end
                end
            elseif not P._qstateErr then
                P._qstateErr = true
                P.log("quests: estado do servidor nao interpretou: " .. tostring(linha):sub(1, 160))
            end
        end
        -- diagnostico: em modo cliente o estado tem que chegar pelo arquivo/TCP; se nao chega, avisa no log
        if semEstado >= 30 and not avisouSem then
            avisouSem = true
            local b0 = P.ROOT and (P.ROOT .. "/bridge/") or ""
            local fnet = io.open(b0 .. "net.txt", "r")
            local net = fnet and (fnet:read("*a") or ""):gsub("%s+", "") or ""
            if fnet then fnet:close() end
            P.log("quests: modo cliente SEM estado do servidor (bridge=" .. tostring(P.ROOT) .. ", net.txt=" .. (net ~= "" and net or "AUSENTE") .. ", uid=" .. tostring(uid) .. ")")
        end
    end
    if b % 8 == 0 then pcall(Q.atualizarContagens) end
end

local function tickJogador(b)
    if not P.nivelJogador() then return end               -- ainda no menu / carregando
    if P.conquerer then
        Q.estenderAtivas(P.conquerer.nivelHabilidade("quest_delivery"))
    end
    local agora = P.agora()
    if not Q.rt.prox then Q.rt.prox = agora + 120 + math.random() * 180 end
    if agora >= Q.rt.prox then
        Q.rt.prox = agora + 120 + math.random() * 180
        if #prog.ativas < MAX_ATIVAS then Q.adicionar(nil, true) end
    end
    -- prazos: desconta o tempo real desde a ultima conferencia (no maximo 10 s por vez)
    local dt = Q.rt.ultTick and clampDt(agora - Q.rt.ultTick) or 0
    Q.rt.ultTick = agora
    if #prog.ativas > 0 then
        local venceu
        for i = #prog.ativas, 1, -1 do
            local q = prog.ativas[i]
            if not q.resta then q.resta = prazo(); q.total = q.resta end
            q.resta = q.resta - dt
            if q.resta <= 0 then
                table.remove(prog.ativas, i)
                venceu = true
                P.avisoAzul(string.format("[Quest failed] Time ran out: Rank %s %s", D.RANKS[q.rank].id, Q.titulo(q)), 10,{kind="quest",phase="error",key=tostring(q.n)})
            elseif q.resta <= 60 and not q.avisoTempo then
                q.avisoTempo = true
                P.avisoAzul(string.format("[Quest] 1 minute left: Rank %s %s", D.RANKS[q.rank].id, Q.titulo(q)), 6,{kind="quest",phase="warning",key=tostring(q.n)})
            end
        end
        if venceu then acelerarProxima(); salvar(); Q.rt.ultSalvo = agora
        elseif not Q.rt.ultSalvo or agora - Q.rt.ultSalvo >= 30 then salvar(); Q.rt.ultSalvo = agora end
    end
    -- aba Quests aberta: a lista do menu so e montada ao abrir/clicar; refaz quando o multiplicador de XP muda
    -- (comeu, a rate mudou...) e a cada ~4 s para a contagem regressiva dos cartoes
    do
        local U = P.ui
        if U and P.menu and P.menu.aberto and U.aba == 12 and not U.torre and not U.glad then
            local mt, mw, mj = Q.multXP()
            local sig = string.format("%.4f|%.4f", mw, mj)
            if sig ~= Q.rt.sigMenu or b % 16 == 0 then
                Q.rt.sigMenu = sig
                pcall(U.montar)
            end
        end
    end
    if b % 16 == 0 and temQuest("mercado") then pcall(Q.pollDex) end
    if Q.rt.verEquipeEm and agora >= Q.rt.verEquipeEm then
        Q.rt.verEquipeEm = nil
        local l = palsDaEquipe() or {}
        local nomes = {}
        for _, p in ipairs(l) do nomes[#nomes + 1] = tostring(p.esp) end
        P.log("quests: equipe depois da entrega: " .. #l .. " pal(s): " .. table.concat(nomes, ","))
    end
    if Q.rt.capPend then
        local dt = agora - Q.rt.capPend
        if dt >= 1.5 then pcall(Q.verificarCapturas) end
        if dt > 12 then Q.rt.capPend = nil end
    end
    if b % 80 == 40 then verificarProntas() end
end

-- servidor: roda o relogio de cada jogador online no contexto dele e publica o estado para o cliente
local function tickServidor(b)
    for _, j in ipairs(jogadoresOnline()) do
        entrar(j)
        local ok, e = pcall(tickJogador, b)
        if not ok then P.log("quests: erro no jogador " .. tostring(j.uid) .. ": " .. tostring(e)) end
        pcall(publicarEstadoJogador, j.uid)
        sair()
    end
end

local modoLogado = nil
function P.questsTick(b)
    local m = modo()
    if modoLogado ~= m then
        modoLogado = m
        P.log("quests: modo " .. m .. (m == "servidor" and " (progresso por jogador, autoritativo)" or (m == "cliente" and " (estado vem do servidor)" or " (single-player/host)")))
    end
    if m == "cliente" then return tickCliente(b) end
    if b % 8 ~= 0 then return end
    if m == "servidor" then return tickServidor(b) end
    entrar(nil)
    local ok, e = pcall(tickJogador, b)
    if not ok then P.log("quests: erro: " .. tostring(e)) end
    sair()
end


-- posicao do jogador em metros (so chamada pela aba, a cada 0,5 s com o menu aberto)
function Q.posJogador()
    local _, pawn = P.jogadorIP()
    if not P.valid(pawn) then return nil end
    local l = P.safe(function() return pawn:K2_GetActorLocation() end)
    if not l then return nil end
    return (P.num(l.X) or 0) / 100, (P.num(l.Y) or 0) / 100
end

-- ------------------------------------------------------------------ aba do F10
local COR_RANK = { "textoSuave", "verde", "azul", "g1", "g2", "ouro", "vermelho" }
local function pct(v) return string.format("%.1f%%", v) end
local function tempo(s)
    s = math.floor(s)
    return string.format("%d:%02d", s // 60, s % 60)
end

function P.abaQuests(C)
    local t, r, caixa, botao, area, U = C.t, C.r, C.caixa, C.botao, C.area, C.U
    local X0, LARG = 24, U.W - 48
    local y = 126
    -- sub-abas
    local subs = { "Active", "Chances" }
    for i, nome in ipairs(subs) do
        botao(X0 + (i - 1) * 160, y, 150, 38, nome, Q.sub == i, function() Q.sub = i; Q.msg = "" end)
    end
    local nv = Q.nivel()
    local ts = Q.proximaEm()
    t("textoSuave", X0 + 500, y + 10, 0.85, string.format("Next quest in %s    Active %d/%d", ts and tempo(ts) or "--:--", #prog.ativas, MAX_ATIVAS))
    y = y + 50
    -- cartao de reputacao
    r("faixa", X0, y, LARG, 66)
    t("titulo", X0 + 16, y + 8, 1.0, string.format("Reputation  Lv %d / 100", nv))
    r("fundo", X0 + 16, y + 40, 420, 14)
    local frac = (nv >= 100) and 1 or (nv + Q.progressoNivel()) / 100
    if frac > 0 then r("ouro", X0 + 16, y + 40, 420 * frac, 14) end
    local ate = (nv >= 100) and "MAX" or string.format("%d/%d to next level", prog.feitas % D.QUESTS_POR_NIVEL, D.QUESTS_POR_NIVEL)
    t("textoSuave", X0 + 460, y + 8, 0.85, string.format("Quests completed %d    %s", prog.feitas, ate))
    do
        local px, py = Q.posJogador()
        if px then
            local gx, gy = Q.coordJogo(px, py)
            t("info", X0 + 270, y + 10, 0.85, string.format("You: X %d, Y %d", gx, gy))
        end
    end
    do
        local mt, mw, mj = Q.multXP()
        local xtxt = (mj ~= 1) and string.format("XP x%s (world %s x bonus %s)", tostring(math.floor(mt * 100 + 0.5) / 100), tostring(math.floor(mw * 100 + 0.5) / 100), tostring(math.floor(mj * 100 + 0.5) / 100))
            or string.format("XP rate %sx", tostring(math.floor(mw * 100 + 0.5) / 100))
        t("textoSuave", X0 + 460, y + 36, 0.85, P.TF("Tier %d    %s    Time limit %s", tierAtual(), xtxt, tempo(prazo())))
    end
    y = y + 80

    if Q.sub == 1 then
        Q.atualizarContagens()
        if #prog.ativas == 0 then
            t("texto", X0 + 16, y + 10, 1.0, "No active quests.")
            t("textoSuave", X0 + 16, y + 40, 0.85, "A new quest arrives every 2 to 5 minutes (1 minute after you abandon one). A blue message appears on screen.")
            t("textoSuave", X0 + 16, y + 64, 0.85, "Higher reputation brings higher ranks. Special quests give an Egg instead of Gold / Dog Coin.")
            area(X0, y, LARG, 90, function() end)
        end
        for _, q in ipairs(prog.ativas) do
            local alt = 100
            r("faixa", X0, y, LARG, alt - 6)
            r(COR_RANK[q.rank], X0, y, 6, alt - 6)
            t(COR_RANK[q.rank], X0 + 20, y + 8, 1.0, P.TF("Rank %s%s   %s", D.RANKS[q.rank].id, q.esp and ("  " .. P.T("SPECIAL")) or "", Q.titulo(q)))
            t("texto", X0 + 20, y + 34, 0.9, Q.descricao(q))
            t("textoSuave", X0 + 20, y + 62, 0.8, P.TF("Reward: %s", Q.textoRecompensa(q)))
            local prog1
            if itemQuest(q) then
                local c = Q.cont.m[q.item] or 0
                prog1 = string.format("Have %s / %s", fmt(c), fmt(q.alvo))
            elseif q.tipo == "cacador" or q.tipo == "raid" then prog1 = "Not defeated yet"
            elseif q.tipo == "mercado" then prog1 = string.format("Captured %d / %d", q.prog or 0, q.alvo)
            else prog1 = string.format("Progress %d / %d", q.prog or 0, q.alvo) end
            if q.x then
                local px, py = Q.posJogador()
                if px then prog1 = string.format("%s m away", fmt(math.sqrt((px - q.x) ^ 2 + (py - q.y) ^ 2))) end
            end
            t("info", X0 + 560, y + 62, 0.85, prog1)
            if q.resta then
                local urgente = q.resta <= 120
                t(urgente and "vermelho" or "textoSuave", X0 + LARG - 230, y + 62, 0.85, P.TF("Time left %s", tempo(math.max(0, q.resta))))
            end
            local bx = X0 + LARG - 136
            if itemQuest(q) then
                local pronto = (Q.cont.m[q.item] or 0) >= q.alvo
                botao(bx, y + 8, 124, 34, "Deliver", pronto, function()
                    local ok, e = Q.entregar(q)
                    Q.msg = ok and "" or P.TF("Cannot deliver: %s", P.T(tostring(e)))
                    Q.atualizarContagens(true)
                end, "verde")
                bx = bx - 134
            end
            if q.tipo == "mercado" then
                botao(bx, y + 8, 124, 34, "Deliver", (q.prog or 0) >= q.alvo, function()
                    local ok, e = Q.entregar(q)
                    Q.msg = ok and "" or P.TF("Cannot deliver: %s", P.T(tostring(e)))
                end, "verde")
                bx = bx - 134
            end
            botao(bx, y + 8, 124, 34, "Abandon", false, function() Q.abandonar(q) end)
            y = y + alt
        end
        if Q.msg ~= "" then t("vermelho", X0 + 16, y + 6, 0.9, Q.msg) end

    elseif Q.sub == 2 then
        local ver = Q.verNivel or nv
        t("titulo", X0 + 16, y + 6, 1.0, string.format("Chances at reputation Lv %d", ver))
        local bx = X0 + LARG - 4 * 74
        for i, d in ipairs({ -10, -1, 1, 10 }) do
            botao(bx + (i - 1) * 74, y, 66, 34, (d > 0 and "+" or "") .. d, false, function() Q.verNivel = clamp(ver + d, 0, 100) end)
        end
        botao(bx - 160, y, 150, 34, "Current", ver == nv, function() Q.verNivel = nil end)
        y = y + 46
        local atual = (ver == nv)
        local tx = Q.taxas(ver, atual)
        local nomes = { "D", "C", "B", "A", "S", "SS", "SSS", "Special" }
        for i = 1, 8 do
            r("faixa", X0, y, LARG, 28)
            t(i <= 7 and COR_RANK[i] or "azul", X0 + 16, y + 3, 0.95, i <= 7 and ("Rank " .. nomes[i]) or "Special (Egg)")
            r("fundo", X0 + 200, y + 7, 560, 14)
            local w = 560 * math.min(1, tx[i] / 60)
            if w > 0.5 then r(i <= 7 and COR_RANK[i] or "azul", X0 + 200, y + 7, w, 14) end
            t("texto", X0 + 780, y + 3, 0.95, pct(tx[i]))
            if i == 8 and atual then
                local base = Q.taxas(ver, false)[8]
                t("textoSuave", X0 + 880, y + 5, 0.8, string.format("base %s  x2 per normal quest done (streak %d)", pct(base), Q.serie()))
            end
            y = y + 32
        end
        y = y + 10
        t("titulo", X0 + 16, y, 1.0, "Quest type chances")
        y = y + 32
        t("textoSuave", X0 + 16, y, 0.8, "Type")
        t("textoSuave", X0 + 250, y, 0.8, "Overall")
        for i = 1, 7 do t(COR_RANK[i], X0 + 520 + (i - 1) * 66, y, 0.8, D.RANKS[i].id) end
        t("textoSuave", X0 + 520 + 7 * 66 - 10, y, 0.7, "(per rank)")
        y = y + 24
        local gerais = Q.chancesTipos(ver, ver == nv)
        local tot, pw = {}, {}
        for rk = 1, 7 do
            pw[rk] = Q.pesosTipo(rk)
            tot[rk] = 0
            for _, w in ipairs(pw[rk]) do tot[rk] = tot[rk] + w end
        end
        local ordem = {}
        for i, T in ipairs(D.TIPOS) do ordem[i] = i end
        for i, ti in ipairs(ordem) do
            local T = D.TIPOS[ti]
            r("faixa", X0, y, LARG, 28)
            local trav = not Q.tipoLiberado(T.id)
            t(trav and "textoSuave" or "texto", X0 + 16, y + 3, 0.9, T.nome)
            if trav then t("vermelho", X0 + 250, y + 3, 0.85, string.format("Unlocks at player Lv %d", (D.NIVEL_TIPO and D.NIVEL_TIPO[T.id]) or 1))
            else t("info", X0 + 250, y + 3, 0.9, pct(gerais[ti])) end
            r("fundo", X0 + 335, y + 8, 160, 12)
            local w = trav and 0 or 160 * math.min(1, gerais[ti] / 25)
            if w > 0.5 then r("ouro", X0 + 335, y + 8, w, 12) end
            for rk = 1, 7 do
                local sh = tot[rk] > 0 and pw[rk][ti] * 100 / tot[rk] or 0
                t(sh >= 12 and "info" or "textoSuave", X0 + 520 + (rk - 1) * 66, y + 4, 0.8, string.format("%d%%", math.floor(sh + 0.5)))
            end
            y = y + 32
        end
        t("textoSuave", X0 + 16, y + 6, 0.8, "Per-rank columns show how likely each type is once the rank is rolled. Special quests roll their rank from the same rank chances above and can be any type.")
        area(X0, y, LARG, 30, function() end)

    end
end

P.itemContar, P.itemTirar = contar, tirar            -- usados pelo cerco (clemencia)
P.log("quests: ligado (o modo - servidor / local / cliente - e definido ao entrar no mundo)")
