-- Lote na Palbox (F10, aba Palbox): numa pagina da Palbox, sobe todos os pals ate um nivel (cristais de nivel) e ate
-- 4 estrelas (macas de rank-up: a da estrela certa primeiro, depois a madura/generica). Usa a mesma funcao do jogo
-- de usar item num pal (PalItemSlot:RequestUseToCharacter), pelo id do pal: o jogo confere e gasta os itens.
local P = PWE
local function grava(s)                                          -- so o que importa vai para o log.txt
    if s:find("ATENCAO", 1, true) or s:find("erro", 1, true) then P.log(s) end
end

-- ===================================================================== lote
-- Cada pal da pagina e uma pequena maquina: age (usa item / pede a estatua), espera o jogo aplicar e confere.
-- Todos os pals da pagina andam juntos, a cada batida do relogio (4 por segundo).
P.lote = { pagina = 1, msg = "", ativo = false, fonte = "pagina", qtd = 0, estPasso = 0 }  -- qtd 0 = todos; estPasso 0 = maximo
local L = P.lote
local fila, res = {}, {}
local POR_PAGINA = 30
local okC, CUSTO = pcall(require, "dados_estatua_custo")
if not okC or type(CUSTO) ~= "table" then CUSTO = {} end
local ESTATUA_MAX = (#CUSTO > 0) and #CUSTO or 200
local CONF_MAX, CONF_FRUTA = 200000, 20000                     -- confianca 10 = 200.000 pontos; fruta 01 = 20.000
local DESPERTAR = { "PalAwakening_Neutral", "PalAwakening_Fire", "PalAwakening_Water", "PalAwakening_Grass", "PalAwakening_Electric",
    "PalAwakening_Ice", "PalAwakening_Ground", "PalAwakening_Dark", "PalAwakening_Dragon" }

local function storage()
    local pc = P.controle()
    local ps = P.valid(pc) and P.safe(function() return pc.PlayerState end)
    if not P.valid(ps) then return nil end
    local st = P.safe(function() return ps.PalStorage end)
    if not P.valid(st) then st = P.safe(function() return ps:GetPalStorage() end) end
    return P.valid(st) and st or nil
end

local function palsDaPagina(pg)
    local st = storage()
    if not st then return nil, "Palbox not found" end
    local m = P.safe(function() return FindFirstOf("PalUIPalBoxModel") end)
    local n = P.valid(m) and P.num(P.safe(function() return m:GetSlotCountInPage() end)) or 0
    if n < 1 or n > 120 then n = POR_PAGINA end
    local out = {}
    for i = 0, n - 1 do
        local sl = P.safe(function() return st:GetSlot(pg - 1, i) end)
        local h = P.valid(sl) and P.safe(function() return sl:GetHandle() end)
        local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
        local id = P.valid(h) and P.safe(function() return h:GetIndividualID() end)
        if P.valid(ip) and id then
            out[#out + 1] = { sl = sl, h = h, ip = ip, id = id, nome = P.nomePal(P.safe(function() return ip.SaveParameter.CharacterID:ToString() end) or "?") }
        end
    end
    return out
end

P.lotePalsPagina = palsDaPagina                                 -- usado pela aba PalBoxSearch

local function palsDaEquipe()
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local oh = P.valid(util) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
    if not P.valid(oh) then oh = P.safe(function() return FindFirstOf("PalOtomoHolderComponentBase") end) end
    if not P.valid(oh) then return nil, "Party not found" end
    local max = P.num(P.safe(function() return oh:GetMaxOtomoNum() end)) or 5
    local out = {}
    for i = 0, max - 1 do
        local sl = P.safe(function() return oh:GetOtomoIndividualCharacterSlot(i) end)
        local h = P.valid(sl) and P.safe(function() return sl:GetHandle() end)
        local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
        local id = P.valid(h) and P.safe(function() return h:GetIndividualID() end)
        if P.valid(ip) and id then
            out[#out + 1] = { sl = sl, h = h, ip = ip, id = id, naEquipe = true,
                nome = P.nomePal(P.safe(function() return ip.SaveParameter.CharacterID:ToString() end) or "?") }
        end
    end
    return out
end

local function palsAlvo()                                       -- pagina (ou equipe), so os N primeiros se pedido
    local pals, err
    if L.fonte == "equipe" then pals, err = palsDaEquipe() else pals, err = palsDaPagina(L.pagina) end
    if not pals then return nil, err end
    if (L.qtd or 0) > 0 and #pals > L.qtd then
        local c = {}
        for i = 1, L.qtd do c[i] = pals[i] end
        pals = c
    end
    return pals
end
function P.loteOnde()
    local q = (L.qtd or 0) > 0 and P.TF("first %d Pals", L.qtd) or P.T("all Pals")
    return L.fonte == "equipe" and P.TF("party, %s", q) or P.TF("page %d, %s", L.pagina, q)
end

local function acharItem(item)
    for _, campo in ipairs({ "CommonContainerId", "EssentialContainerId" }) do
        local c = P.containerJogador(campo, 1)
        local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
        local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, n do
            local sl = P.safe(function() return arr[i] end)
            local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            if id and string.lower(id) == string.lower(item) then
                local q = P.num(P.safe(function() return sl:GetStackCount() end)) or 0
                if q > 0 then return sl, q end
            end
        end
    end
    return nil, 0
end

local function usar(p, item, n)
    local sl, q = acharItem(item)
    if not sl then return false end
    n = math.max(1, math.min(n, q))
    local ok = pcall(function() sl:RequestUseToCharacter(p.id, n) end)
    if not ok then
        ok = pcall(function() sl:RequestUseToCharacter({ PlayerUId = p.id.PlayerUId, InstanceId = p.id.InstanceId, DebugName = p.id.DebugName }, n) end)
    end
    if ok then res.itens = res.itens + n end
    return ok
end

-- ---------------------------------------------------------- Estatua do Poder (pedido do jogo, que gasta as almas)
local EST = nil                                                 -- { comp, enum = {hp,atk,def,work}, campoEnum, campoNum }
local function estatuaPreparar()
    if EST then return EST end
    EST = { enum = {} }
    local fnA = P.safe(function() return StaticFindObject("/Script/Pal.PalNetworkCharacterStatusOperationComponent:RequestOtomoStatusPointAdd_ToServer") end)
    local fnM = P.safe(function() return StaticFindObject("/Script/Pal.PalNetworkCharacterStatusOperationComponent:RequestOtomoStatusPointAdd") end)
    local function lerEnum(prop)
        local en = P.safe(function() return prop:GetEnum() end)
        if not en then return end
        pcall(function() en:ForEachName(function(nome, v)
            local s = nome:ToString(); local b = s:lower()
            grava("estatua: enum " .. s .. " = " .. tostring(v))
            if b:find("hp", 1, true) then EST.enum.hp = v
            elseif b:find("attack", 1, true) or b:find("power", 1, true) then EST.enum.atk = v
            elseif b:find("defen", 1, true) then EST.enum.def = v
            elseif b:find("work", 1, true) or b:find("craft", 1, true) then EST.enum.work = v end
        end) end)
    end
    if P.valid(fnA) then
        pcall(function() fnA:ForEachProperty(function(pr)
            local inner = P.safe(function() return pr:GetInner() end)
            local st = inner and P.safe(function() return inner:GetStruct() end)
            if st then
                st:ForEachProperty(function(c)
                    local nome, cls = c:GetFName():ToString(), c:GetClass():GetFName():ToString()
                    grava("estatua: campo " .. nome .. ":" .. cls)
                    if cls == "EnumProperty" or cls == "ByteProperty" then EST.campoEnum = nome; lerEnum(c)
                    elseif cls == "IntProperty" then EST.campoNum = nome end
                end)
            end
        end) end)
    end
    if not EST.enum.hp and P.valid(fnM) then
        pcall(function() fnM:ForEachProperty(function(pr)
            local k = P.safe(function() return pr:GetKeyProp() end)
            if k then lerEnum(k) end
        end) end)
    end
    if not EST.enum.hp then EST.enum = { hp = 0, atk = 1, def = 2, work = 3 } end -- ordem da tela
    grava(string.format("estatua: hp=%s atk=%s def=%s work=%s campos=%s/%s", tostring(EST.enum.hp), tostring(EST.enum.atk),
        tostring(EST.enum.def), tostring(EST.enum.work), tostring(EST.campoEnum), tostring(EST.campoNum)))
    return EST
end

local function compEstatua()
    local c = EST and EST.comp
    if P.valid(c) then return c end
    local pc = P.controle()
    local cdo = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalNetworkCharacterStatusOperationComponent") end)
    c = P.valid(cdo) and P.safe(function() return cdo:NetCharacterStatusOperation(pc) end)
    if not P.valid(c) then c = P.safe(function() return FindFirstOf("PalNetworkCharacterStatusOperationComponent") end) end
    if EST then EST.comp = c end
    return P.valid(c) and c or nil
end

local function rankEst(ip, qual)
    local f = ({ hp = "GetHPRank", atk = "GetAttackRank", def = "GetDefenceRank", work = "GetWorkSpeedRank" })[qual]
    return P.num(P.safe(function() return ip[f](ip) end)) or 0
end

local metodoEst = nil                                           -- o que o jogo aceitou (1 = mapa, 2 = lista)
local nLogEst = 0
local function pedirEstatua(p, alvos, forcar)                   -- alvos = { hp = 10, ... } (rank final)
    local E, c = estatuaPreparar(), compEstatua()
    if not c then return false end
    local mapa, lista = {}, {}
    for q, r in pairs(alvos) do
        local ev = E.enum[q]
        if ev then
            mapa[ev] = r
            lista[#lista + 1] = { [E.campoEnum or "StatusName"] = ev, [E.campoNum or "Rank"] = r }
        end
    end
    local function m1() c:RequestOtomoStatusPointAdd(p.h, mapa) end
    local function m2() c:RequestOtomoStatusPointAdd_ToServer(p.id, lista) end
    local qual = forcar or metodoEst or 1
    local ordem = qual == 2 and { m2, m1 } or { m1, m2 }
    for i, f in ipairs(ordem) do
        local ok, e = pcall(f)
        if nLogEst < 6 then
            nLogEst = nLogEst + 1
            grava(string.format("estatua: %s metodo %d -> %s %s", p.nome, (ordem[i] == m1) and 1 or 2, ok and "ok" or "erro", ok and "" or tostring(e)))
        end
        if ok then return true end
    end
    return false
end

-- ---------------------------------------------------------- tipos de lote
-- valor(t) = numero que precisa subir; agir(t) = um pedido; trocar(t) = proxima tentativa quando o jogo recusa
local TIPOS = {}
TIPOS.nivel = {
    valor = function(t) return P.num(P.safe(function() return t.p.ip:GetLevel() end)) or 0 end,
    feito = function(t, v) return v >= t.alvo end,
    agir = function(t, v) return usar(t.p, "LvUP_01", t.alvo - v) end,
}
TIPOS.estrelas = {
    valor = function(t) return P.num(P.safe(function() return t.p.ip:GetRank() end)) or 1 end,
    feito = function(t, v) return v >= 5 end,
    agir = function(t, v)
        if not t.generica and acharItem("Rankup_" .. v) then return usar(t.p, "Rankup_" .. v, 1) end
        return usar(t.p, "Rankup_Arbitrary", 1)
    end,
    trocar = function(t) if t.generica then return false end; t.generica = true; return true end,
    avancou = function(t) t.generica = false end,
}
TIPOS.confianca = {
    valor = function(t) return P.num(P.safe(function() return t.p.ip.SaveParameter.FriendshipPoint end)) or 0 end,
    feito = function(t, v) return v >= CONF_MAX end,
    agir = function(t, v) return usar(t.p, "AffectionFruit_01", math.ceil((CONF_MAX - v) / CONF_FRUTA)) end,
}
TIPOS.despertar = {
    valor = function(t) return P.safe(function() return t.p.ip:IsAwakening() end) and 1 or 0 end,
    feito = function(t, v) return v >= 1 end,
    agir = function(t)
        t.k = t.k or 1
        while t.k <= #DESPERTAR and not acharItem(DESPERTAR[t.k]) do t.k = t.k + 1 end
        if t.k > #DESPERTAR then return false end
        return usar(t.p, DESPERTAR[t.k], 1)
    end,
    trocar = function(t) t.k = (t.k or 1) + 1; return t.k <= #DESPERTAR end,
}
local IV_MAX, IV_FRUTA = 100, 10                               -- IV vai ate 100; cada fruta da +10
local IV = { { "Talent_HP", "Fruit_hp_01" }, { "Talent_Shot", "Fruit_attack_01" }, { "Talent_Defense", "Fruit__defense_01" } }
local function ivDe(ip, campo) return P.num(P.safe(function() return ip.SaveParameter[campo] end)) or 0 end
TIPOS.iv = {
    valor = function(t) local s = 0; for _, c in ipairs(IV) do s = s + math.min(IV_MAX, ivDe(t.p.ip, c[1])) end; return s end,
    feito = function(t, v) return v >= IV_MAX * #IV end,
    agir = function(t)
        t.k = t.k or 1
        while t.k <= #IV do
            local c = IV[t.k]
            local v = ivDe(t.p.ip, c[1])
            if v < IV_MAX then return usar(t.p, c[2], math.ceil((IV_MAX - v) / IV_FRUTA)) end
            t.k = t.k + 1
        end
        return false
    end,
    trocar = function(t) t.k = (t.k or 1) + 1; return t.k <= #IV end,
}

local function tipoEstatua(quais)
    return {
        valor = function(t) local s = 0; for _, q in ipairs(quais) do s = s + rankEst(t.p.ip, q) end; return s end,
        feito = function(t, v) return v >= ESTATUA_MAX * #quais end,
        agir = function(t)
            t.passo = t.passo or ESTATUA_MAX
            local alvos = {}
            for _, q in ipairs(quais) do
                local r = rankEst(t.p.ip, q)
                if r < ESTATUA_MAX then alvos[q] = math.min(ESTATUA_MAX, r + t.passo) end
            end
            return next(alvos) ~= nil and pedirEstatua(t.p, alvos, t.forcar)
        end,
        trocar = function(t)
            if not metodoEst and not t.tentou2 then t.tentou2 = true; t.forcar = 2; return true end  -- o jogo ignorou o mapa: tenta a lista
            t.passo = math.floor((t.passo or ESTATUA_MAX) / 2); return t.passo >= 1
        end,
        avancou = function(t) if t.forcar and not metodoEst then metodoEst = t.forcar; grava("estatua: o jogo aceitou o metodo " .. t.forcar) end end,
    }
end
TIPOS.combate = tipoEstatua({ "hp", "atk", "def" })
TIPOS.trabalho = tipoEstatua({ "work" })
TIPOS.todos = tipoEstatua({ "hp", "atk", "def", "work" })

-- ---------------------------------------------------------- modo equipe (despertar e estatua so valem na equipe)
-- O jogo so aceita esses dois pedidos para pals da equipe (resposta 9 = FailedNotFoundOtomo). Entao cada pal da pagina
-- troca de lugar com um espaco da equipe (a mesma troca que voce faz arrastando na Palbox), recebe o pedido (o jogo
-- confere e gasta as almas / o cristal) e volta para o mesmo lugar na Palbox.
local ultimaResp = nil
pcall(RegisterHook, "/Script/Pal.PalNetworkCharacterStatusOperationComponent:ReceiveOperationResult_ToClient", function(self, r)
    ultimaResp = P.num(P.safe(function() return r:get() end))
end)

local function endereco(o) return o and (P.safe(function() return o:GetAddress() end) or P.safe(function() return o:GetFullName() end)) end
local function mesmo(a, b) local x, y = endereco(a), endereco(b); return x ~= nil and x == y end

local function equipe()
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local oh = P.valid(util) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
    if not P.valid(oh) then oh = P.safe(function() return FindFirstOf("PalOtomoHolderComponentBase") end) end
    return P.valid(oh) and oh or nil
end

local function vagaEquipe()                                    -- um espaco da equipe que nao seja o pal chamado agora
    local oh = equipe()
    if not oh then return nil end
    local max = P.num(P.safe(function() return oh:GetMaxOtomoNum() end)) or 5
    local sel = P.num(P.safe(function() return oh:GetSelectedOtomoID() end)) or 0
    local vazia, outra
    for i = max - 1, 0, -1 do
        local sl = P.safe(function() return oh:GetOtomoIndividualCharacterSlot(i) end)
        if P.valid(sl) and i ~= sel then
            local h = P.safe(function() return sl:GetHandle() end)
            if not P.valid(h) then vazia = vazia or sl else outra = outra or sl end
        end
    end
    return vazia or outra
end

local function compContainer()
    local c = P.safe(function() return FindFirstOf("PalNetworkCharacterContainerComponent") end)
    return P.valid(c) and c or nil
end

local function trocar(a, b)
    local c = compContainer()
    if not c then return false end
    local ia, ib = P.safe(function() return a:GetSlotId() end), P.safe(function() return b:GetSlotId() end)
    if not ia or not ib then return false end
    return pcall(function() c:RequestSwap_ToServer_Rep(ia, ib) end)
end

local FALTA = { [8] = true, [12] = true, [13] = true, [14] = true, [15] = true, [16] = true, [17] = true, [19] = true }
local function estatuaNaEquipe(t, quais)                       -- true = terminou, false = esperar o jogo
    local inc = (t.inc or 0) > 0 and t.inc or nil
    t.passo = t.passo or inc or ESTATUA_MAX
    t.lim = t.lim or {}
    for _ = 1, 40 do
        local alvos = {}
        for _, q in ipairs(quais) do
            local r = rankEst(t.p.ip, q)
            if not t.lim[q] then t.lim[q] = inc and math.min(ESTATUA_MAX, r + inc) or ESTATUA_MAX end
            if r < t.lim[q] then alvos[q] = math.min(t.lim[q], r + t.passo) end
        end
        if next(alvos) == nil then return true end
        ultimaResp = nil
        if not pedirEstatua(t.p, alvos, 1) then return true end
        local r = ultimaResp
        if r == nil then return false end                       -- resposta ainda nao veio
        if r == 0 then
            t.subiu = true
        elseif r == 10 then return true
        elseif FALTA[r] then
            t.passo = math.floor(t.passo / 2)
            if t.passo < 1 then return true end
        else
            grava(string.format("estatua: %s resposta %s", t.p.nome, tostring(r)))
            return true
        end
    end
    return false
end


local nLogDesp = 0
local EST_QUAIS = { combate = { "hp", "atk", "def" }, hp = { "hp" }, atk = { "atk" }, def = { "def" }, trabalho = { "work" }, todos = { "hp", "atk", "def", "work" } }
local okEl, ELEM = pcall(require, "dados_elementos")
if not okEl or type(ELEM) ~= "table" then ELEM = {} end
local function aplicarNaEquipe(t)                             -- true = terminou
    local p = t.p
    if t.tipo == "despertar" then
        -- o teste do jogo (CanUsePalAwakeningItem) diz nao ate para o cristal certo; entao tenta: o indicado primeiro,
        -- depois cada elemento, um por vez, conferindo se o pal despertou
        local function desperto() return P.safe(function() return p.ip:IsAwakening() end) == true end
        if desperto() then t.subiu = true; return true end
        if t.item then
            local _, q = acharItem(t.item)
            if t.qAntes and nLogDesp < 12 then
                nLogDesp = nLogDesp + 1
                grava(string.format("despertar: %s %s -> %s (cristais %d -> %d)", p.nome, t.item, desperto() and "DESPERTOU" or "nao", t.qAntes, q))
            end
            t.esp = (t.esp or 0) + 1
            if t.esp < 2 then return false end                     -- da uma batida para o jogo aplicar
        end
        if not t.ordem then
            -- espera o jogo terminar de colocar o pal na equipe (o primeiro cristal era recusado por chegar cedo demais)
            t.aquece = (t.aquece or 0) + 1
            if t.aquece < 3 then return false end
            t.ordem, t.k = {}, 0
            local cid = (P.safe(function() return p.ip.SaveParameter.CharacterID:ToString() end) or ""):lower()
            local el = ELEM[cid]
            if el then                                              -- o cristal do elemento do pal (2 tentativas)
                for _ = 1, 2 do for _, it in ipairs(el) do t.ordem[#t.ordem + 1] = it end end
            else                                                    -- pal de fora do jogo: tenta todos
                for _, it in ipairs(DESPERTAR) do t.ordem[#t.ordem + 1] = it end
            end
        end
        t.k = t.k + 1
        local it = t.ordem[t.k]
        if not it then grava("despertar: " .. p.nome .. " - nenhum cristal funcionou"); return true end
        local _, q = acharItem(it)
        if q < 1 then t.item = nil; return false end
        t.item, t.qAntes, t.esp = it, q, 0
        usar(p, it, 1)
        if desperto() then t.subiu = true; return true end
        return false
    else return estatuaNaEquipe(t, EST_QUAIS[t.tipo] or { "work" }) end
end

local function passoEquipe(t)                                  -- "fim" / "esperar" / "seguir"
    local p = t.p
    t.fase = t.fase or "ida"
    if t.fase == "ida" then
        if t.tipo == "despertar" and P.safe(function() return p.ip:IsAwakening() end) then res.ok = res.ok + 1; return "fim" end
        if p.naEquipe then t.fase, t.esp = "aplicar", 0; return "seguir" end
        t.vaga = vagaEquipe()
        if not t.vaga then L.msg = P.T("No free party slot"); grava("lote: sem espaco na equipe"); return "parar" end
        if not trocar(p.sl, t.vaga) then grava("lote: troca falhou " .. p.nome); res.recusado = res.recusado + 1; return "fim" end
        t.fase, t.esp = "esperaIda", 0
        return "seguir"
    elseif t.fase == "esperaIda" then
        if mesmo(P.safe(function() return t.vaga:GetHandle() end), p.h) then t.fase, t.esp = "aplicar", 0; return "seguir" end
        t.esp = t.esp + 1
        if t.esp > 12 then grava("lote: " .. p.nome .. " nao entrou na equipe"); res.recusado = res.recusado + 1; t.fase = "volta"; return "seguir" end
        return "esperar"
    elseif t.fase == "aplicar" then
        local ok, fim = pcall(aplicarNaEquipe, t)
        if not ok then grava("lote: erro " .. tostring(fim)); fim = true end
        if not fim then return "esperar" end
        if t.subiu then res.ok = res.ok + 1 else res.recusado = res.recusado + 1 end
        t.fase = "volta"
        return "seguir"
    elseif t.fase == "volta" then
        if p.naEquipe then return "fim" end
        if mesmo(P.safe(function() return p.sl:GetHandle() end), p.h) then return "fim" end
        trocar(p.sl, t.vaga)
        t.fase, t.esp = "esperaVolta", 0
        return "seguir"
    elseif t.fase == "esperaVolta" then
        if mesmo(P.safe(function() return p.sl:GetHandle() end), p.h) then return "fim" end
        t.esp = t.esp + 1
        if t.esp > 12 then grava("lote: ATENCAO " .. p.nome .. " pode ter ficado na equipe"); return "fim" end
        return "esperar"
    end
    return "fim"
end
local EQUIPE = { despertar = true, combate = true, trabalho = true, hp = true, atk = true, def = true, todos = true }

local NOMES = { graus = "Passives +1 grade", grausMax = "Passives to grade IV", reroll = "Reroll page", cirurgia = "Surgery", remover = "Remove passives", graus2 = "", hp = "Statue (HP)", atk = "Statue (attack)", def = "Statue (defense)", iv = "IVs", nivel = "Level", estrelas = "Stars", confianca = "Trust", despertar = "Awakening", combate = "Statue (combat)", trabalho = "Statue (work)", todos = "Statue (all 4)" }
local function nomeTipo(t) local n = NOMES[t] or t; return P.T and P.T(n) or n end

-- ---------------------------------------------------------- orcamento (mostrado antes de confirmar)
local NOME_ITEM = { LvUP_01 = "Level crystal", Rankup_1 = "Star apple 1", Rankup_2 = "Star apple 2", Rankup_3 = "Star apple 3",
    Rankup_4 = "Star apple 4", Rankup_Arbitrary = "Ripe star apple", AffectionFruit_01 = "Trust fruit",
    Fruit_hp_01 = "HP IV fruit", Fruit_attack_01 = "Attack IV fruit", Fruit__defense_01 = "Defense IV fruit",
    PalUpgradeStone = "Small Pal Soul", PalUpgradeStone2 = "Medium Pal Soul", PalUpgradeStone3 = "Large Pal Soul",
    PalUpgradeStone4 = "Giant Pal Soul", Money = "Gold", PWE_PassiveEnhancer = "Passive Enhancer", PWE_PassiveReroll = "Passive Reroll" }
local function nomeItem(id)
    if NOME_ITEM[id] then return P.T and P.T(NOME_ITEM[id]) or NOME_ITEM[id] end
    local e = id:match("^PalAwakening_(.+)$")
    if e then return P.TF and P.TF("%s awakening crystal", e) or (e .. " awakening crystal") end
    return P.nomeDe and P.nomeDe(id) or id
end
local function totalItem(id)
    local tot = 0
    for _, campo in ipairs({ "CommonContainerId", "EssentialContainerId" }) do
        local c = P.containerJogador(campo, 1)
        local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
        local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, n do
            local sl = P.safe(function() return arr[i] end)
            local sid_ = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            if sid_ and string.lower(sid_) == string.lower(id) then
                tot = tot + (P.num(P.safe(function() return sl:GetStackCount() end)) or 0)
            end
        end
    end
    return tot
end

local function orcar(tipo, alvo, pals)
    local precisa, ordem, pals_n, extra = {}, {}, 0, nil
    local function soma(id, n) if n > 0 then if not precisa[id] then ordem[#ordem + 1] = id end; precisa[id] = (precisa[id] or 0) + n end end
    local estoque = {}
    local function tem(id) if estoque[id] == nil then estoque[id] = totalItem(id) end; return estoque[id] end
    local semElem = 0
    for _, p in ipairs(pals) do
        local ip = p.ip
        local antes = 0
        for _, q in pairs(precisa) do antes = antes + q end
        if tipo == "graus" or tipo == "grausMax" then
            if P.grausCustoPal then soma(P.dadosGraus.item, P.grausCustoPal(ip, tipo == "grausMax")) end
        elseif tipo == "cirurgia" then
            soma("Money", P.grausPrecoCirurgia and P.grausPrecoCirurgia(L.cirurgia) or 0)
        elseif tipo == "remover" then
            if P.grausApagarPals and P.grausApagarPals({ p }, L.remSlots or {}) > 0 then soma("Money", P.PRECO_APAGAR) end
        elseif tipo == "reroll" then
            -- sem numero: gasta o que for preciso (mostrado so como texto)
        elseif tipo == "nivel" then
            soma("LvUP_01", math.max(0, alvo - (P.num(P.safe(function() return ip:GetLevel() end)) or alvo)))
        elseif tipo == "estrelas" then
            local r = P.num(P.safe(function() return ip:GetRank() end)) or 5
            for st = r, 4 do
                local esp = "Rankup_" .. st
                if tem(esp) - (precisa[esp] or 0) > 0 then soma(esp, 1) else soma("Rankup_Arbitrary", 1) end
            end
        elseif tipo == "confianca" then
            local pt = P.num(P.safe(function() return ip.SaveParameter.FriendshipPoint end)) or CONF_MAX
            soma("AffectionFruit_01", math.max(0, math.ceil((CONF_MAX - pt) / CONF_FRUTA)))
        elseif tipo == "iv" then
            for _, c in ipairs(IV) do soma(c[2], math.max(0, math.ceil((IV_MAX - ivDe(ip, c[1])) / IV_FRUTA))) end
        elseif tipo == "despertar" then
            if not P.safe(function() return ip:IsAwakening() end) then
                local cid = (P.safe(function() return ip.SaveParameter.CharacterID:ToString() end) or ""):lower()
                local el = ELEM[cid]
                if el then soma(el[1], 1) else semElem = semElem + 1 end
            end
        else
            local quais = EST_QUAIS[tipo] or { "work" }
            local inc = (L.estPasso or 0) > 0 and L.estPasso or nil
            for _, q in ipairs(quais) do
                local r0 = rankEst(ip, q)
                for rk = r0 + 1, inc and math.min(ESTATUA_MAX, r0 + inc) or ESTATUA_MAX do
                    local c = CUSTO[rk]
                    if c then soma(c[1], c[2]) end
                end
            end
        end
        local depois = 0
        for _, q in pairs(precisa) do depois = depois + q end
        if depois > antes or (tipo == "despertar" and semElem > 0) then pals_n = pals_n + 1 end
    end
    local linhas = {}
    for _, id in ipairs(ordem) do
        local q, t = precisa[id], tem(id)
        linhas[#linhas + 1] = { nome = nomeItem(id), qtd = q, tem = t, falta = t < q }
    end
    if tipo == "reroll" and P.grausContarRerollPagina and L.rerollAlvo then
        local n = P.grausContarRerollPagina(pals, L.rerollAlvo, L.rerollSlots)
        local sl = {}
        for i = 1, 4 do if (L.rerollSlots or { true, true, true, true })[i] then sl[#sl + 1] = tostring(i) end end
        linhas[#linhas + 1] = { texto = string.format("Slots %s: %d passive(s) of the same rank will be rerolled until they become %s.", table.concat(sl, ", "), n, P.grausNome(L.rerollAlvo)) }
        linhas[#linhas + 1] = { texto = string.format("Spends as many Passive Reroll as needed (you have %d). If they run out, the last one ends random.", tem(P.dadosGraus.reroll)) }
    end
    if semElem > 0 then extra = P.TF("%d Pal(s) from other mods: may try several crystals (wrong ones are not spent)", semElem) end
    return linhas, pals_n, extra
end

-- botao da aba: monta o orcamento e espera o OK
P.loteTotalItem, P.loteAcharItem, P.lotePalsAlvo, P.lotePalsEquipe = totalItem, acharItem, palsAlvo, palsDaEquipe

local NIVEL_MESA = 38                                            -- a mesa de cirurgia do jogo libera no nivel 38
function P.loteNivelJogador()
    local ip = P.jogadorIP and P.jogadorIP()
    return P.valid(ip) and (P.num(P.safe(function() return ip:GetLevel() end)) or 0) or 0
end
function P.lotePedir(tipo, alvo)
    if L.ativo then return end
    if (tipo == "cirurgia" or tipo == "remover") and P.loteNivelJogador() < NIVEL_MESA then
        L.msg = P.TF("Surgery table unlocks at player level %d (you are %d).", NIVEL_MESA, P.loteNivelJogador())
        return
    end
    local pals, err = palsAlvo()
    if not pals then L.msg = err; return end
    local ok, linhas, n, extra = pcall(orcar, tipo, alvo, pals)
    if not ok then grava("lote: orcamento falhou " .. tostring(linhas)); linhas, n = {}, #pals end
    L.confirma = { tipo = tipo, alvo = alvo, linhas = linhas, pals = n, extra = extra,
        titulo = string.format("%s%s%s - %s", nomeTipo(tipo), alvo and tipo == "nivel" and (" " .. alvo) or "",
            EST_QUAIS[tipo] and ((L.estPasso or 0) > 0 and (" +" .. L.estPasso) or " макс") or "", P.loteOnde()) }
end
function P.loteConfirmar()
    local c = L.confirma
    L.confirma = nil
    if c then P.loteIniciar(c.tipo, c.alvo) end
end
function P.loteCancelar() L.confirma = nil end

function P.loteIniciar(tipo, alvo)
    if L.ativo then return end
    local pals, err = palsAlvo()
    if not pals then L.msg = err; return end
    local cb = function(m) L.msg = m end
    if tipo == "graus" or tipo == "grausMax" then
        if P.grausLote then P.grausLote(pals, cb, tipo == "grausMax") end
        return
    elseif tipo == "reroll" then
        if P.grausRerollPagina and L.rerollAlvo then P.grausRerollPagina(pals, L.rerollAlvo, cb, L.rerollSlots) end
        return
    elseif tipo == "cirurgia" then
        if P.grausCirurgia and L.cirurgia and #L.cirurgia > 0 then P.grausCirurgia(pals, L.cirurgia, cb) end
        return
    elseif tipo == "remover" then
        if P.grausApagar then P.grausApagar(pals, L.remSlots or {}, cb) end
        return
    end
    fila, res = {}, { ok = 0, recusado = 0, itens = 0, tipo = tipo, inicio = P.agora() }
    for _, p in ipairs(pals) do fila[#fila + 1] = { p = p, alvo = alvo, T = TIPOS[tipo], tipo = tipo, equipe = EQUIPE[tipo], inc = L.estPasso } end
    L.ativo = #fila > 0
    L.msg = P.TF("%s - %s: %d Pals...", nomeTipo(tipo), P.loteOnde(), #fila)
    grava(string.format("lote: %s (alvo %s) em %s: %d pals", tipo, tostring(alvo), P.loteOnde(), #fila))
end

function P.loteParar()                                         -- no modo equipe, o pal da vez ainda volta para a Palbox
    local t = fila[1]
    if t and t.equipe and t.fase and t.fase ~= "ida" then t.fase = (t.fase == "esperaVolta") and t.fase or "volta"; fila = { t }; t.parar = true
    else fila = {} end
end

local ESPERA = 3                                                -- batidas sem mudar = o jogo recusou
local function passo(t)
    local T = t.T
    if not P.valid(t.p.ip) then return true end
    local v = T.valor(t)
    if T.feito(t, v) then res.ok = res.ok + 1; return true end
    if t.pend then
        if v > t.antes then t.pend = false; if T.avancou then T.avancou(t) end
        else
            t.esp = t.esp + 1
            if t.esp < ESPERA then return false end
            t.pend = false
            if not (T.trocar and T.trocar(t)) then
                res.recusado = res.recusado + 1
                grava(string.format("lote: %s parou em %s", t.p.nome, tostring(v)))
                return true
            end
        end
    end
    if not T.agir(t, v) then
        if T.trocar and T.trocar(t) then return false end
        res.recusado = res.recusado + 1
        grava(string.format("lote: %s sem item / pedido falhou (%s)", t.p.nome, tostring(v)))
        return true
    end
    t.pend, t.antes, t.esp = true, v, 0
    return false
end

function P.loteExecTick()
    if not L.ativo then return end
    if fila[1] and fila[1].equipe then                         -- um pal por vez, varios por batida se o jogo responder na hora
        for _ = 1, 400 do
            local t = fila[1]
            if not t then break end
            local ok, r = pcall(passoEquipe, t)
            if not ok then grava("lote: erro " .. tostring(r)); r = "fim" end
            if r == "parar" then fila = {}; break end
            if r == "fim" then table.remove(fila, 1)
            elseif r == "esperar" then break end
        end
        if #fila > 0 then L.msg = P.TF("%s - %s: %d Pals left...", nomeTipo(res.tipo), P.loteOnde(), #fila); return end
    end
    local resta = {}
    for _, t in ipairs(fila) do
        local ok, fim = pcall(passo, t)
        if not ok then grava("lote: erro " .. tostring(fim)) end
        if ok and not fim then resta[#resta + 1] = t end
    end
    fila = resta
    if #fila == 0 then
        L.ativo = false
        L.msg = P.TF("%s - %s: %d done, %d stopped (items/limit), %d items used, %.0f s", nomeTipo(res.tipo),
            P.loteOnde(), res.ok, res.recusado, res.itens, P.agora() - res.inicio)
        grava("lote: " .. L.msg)
        P.aviso(L.msg, 8,false,{kind="lab",phase="result"})
    else
        L.msg = P.TF("%s - %s: %d Pals left...", nomeTipo(res.tipo), P.loteOnde(), #fila)
    end
end
