-- Maestrias: XP por atividade, 15 niveis cada, bonus que depende da dificuldade. Progresso POR SAVE (mundo novo = zerado).
-- API (usada pelos outros modulos):
--   P.maestria.xp(id, n, motivo)   soma XP (ja multiplicado por xpPor se n == nil)
--   P.maestria.mult(id)            1 + bonus (ex.: 1.6 = +60%)
--   P.maestria.uso(id)             conta um uso (mineracao/arvores): a cada 'usosPorXp' usos soma 1 XP
-- Logs: "maestria: ..." no log.txt.
local P = PWE
local ok, D = pcall(require, "dados_maestrias")
if not ok or type(D) ~= "table" then P.log("maestria: dados_maestrias.lua nao encontrado"); return end

local prog, salvar = P.progSave("PWE_maestrias", function(p) p.xp = p.xp or {}; p.uso = p.uso or {} end)
local M = { D = D }
P.maestria = M

-- ---------------------------------------------------------------- sincronizacao com o servidor dedicado
-- No servidor dedicado (PalServer) o progresso das maestrias do MUNDO mora no arquivo do servidor. O cliente conectado
-- a ele (dono ou amigo) espelha esse estado (vem junto com o estado das quests: quests.lua -> questnet.lua) e manda de
-- volta os eventos que so o cliente ve (golpes em arvore/pedra, Gauntlet, Last Gladiator, arena...). Assim o mundo tem
-- UM progresso so, como no single-player/host: todo mundo contribui e os bonus sao aplicados no servidor. As funcoes
-- ficam no fim do arquivo; aqui so as variaveis usadas por M.xp/M.uso.
local espelhoAtivo, ultimaSig, mundoDaSig = false, nil, nil
local pendUso, fila = {}, {}
local uidCache, uidT = nil, -100
local enfileirar, uidCliente, motivoLimpo
local ultimoLocal, ultimoRemoto, aplicandoRemoto = {}, {}, false
local JANELA_DUP = { masmorra = 30, arenareal = 20, invasao = 20, gauntlet = 10, arena = 10, expedicao = 10, laboratorio = 5, cozinha = 3, criacao = 3, fazenda = 3, rancho = 3 }
local JANELA_PADRAO = 15
local function janela(id) return JANELA_DUP[id] or JANELA_PADRAO end
local function SC() return P.servcmd end                -- servcmd.lua carrega por ultimo: consultar so em tempo de execucao
local function ehClienteDedicado()
    local S = SC()
    if not S or not S.clienteRemoto then return false end
    local ok, r = pcall(S.clienteRemoto)
    return ok and r == true
end

local POS = { muito_facil = 0, facil = 0.25, normal = 0.5, dificil = 0.75, muito_dificil = 1 }
local function posDif()
    local d = P.dif and P.dif.atual
    return POS[d] or 0.5                           -- "Launcher" (personalizado) conta como Normal
end

-- multiplicador do GANHO de XP pela dificuldade (Muito Facil x1 ... Muito Dificil x5; "Launcher" = Normal)
local XP_DIF = { muito_facil = 1, facil = 2, normal = 3, dificil = 4, muito_dificil = 5 }
function M.xpMult()
    local d = P.dif and P.dif.atual
    return XP_DIF[d] or 3
end

-- curva de XP TOTAL por nivel. Com custoNivel = {muito_facil, muito_dificil}: custo por nivel interpolado pela dificuldade
local cacheCurva = {}
function M.curva(id)
    local d = D.maestrias[id]
    if not d then return {} end
    if not d.custoNivel then return d.curva end
    local custo = d.custoNivel[1] + (d.custoNivel[2] - d.custoNivel[1]) * posDif()
    local c = cacheCurva[id]
    if c and c.custo == custo then return c.tab end
    local tab = {}
    for i = 1, 15 do tab[i] = math.floor(custo * i + 0.5) end
    cacheCurva[id] = { custo = custo, tab = tab }
    return tab
end

function M.def(id) return D.maestrias[id] end
function M.xpAtual(id) return prog.xp[id] or 0 end
-- MODO DE TESTE: se existir ue4ss/Mods/PWE_teste_maestria.txt, ele forca o nivel (nao mexe no XP salvo).
--   "15"            -> todas as maestrias no nivel 15
--   "laboratorio=5" -> uma por linha (id=nivel); "*=3" vale para as demais. Renomeie/apague o arquivo para voltar ao normal.
local teste, testeLido, testeArq = nil, -100, P.MODS .. "/PWE_teste_maestria.txt"
local function lerTeste()
    if os.clock() - testeLido < 4 then return teste end
    testeLido = os.clock()
    local novo = nil
    local f = io.open(testeArq, "r")
    if f then
        novo = {}
        for linha in f:lines() do
            local k, v = linha:match("^%s*([%w_%*]+)%s*=%s*(%d+)")
            if not k then v = linha:match("^%s*(%d+)%s*$"); k = v and "*" end
            if k and v then novo[k] = math.min(15, tonumber(v)) end
        end
        f:close()
    end
    local mudou = {}
    for _, id in ipairs(D.ordem) do
        local a = teste and (teste[id] or teste["*"]) or nil
        local b = novo and (novo[id] or novo["*"]) or nil
        if a ~= b then mudou[#mudou + 1] = id end
    end
    teste = novo
    if #mudou > 0 then
        P.log("maestria: MODO DE TESTE " .. (novo and "ligado" or "desligado") .. " (" .. #mudou .. " maestrias mudaram de nivel)")
        ExecuteWithDelay(500, function()
            for _, id in ipairs(mudou) do if P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end end
        end)
    end
    return teste
end

function M.nivel(id)
    local d, x, n = D.maestrias[id], prog.xp[id] or 0, 0
    if not d then return 0 end
    local t = lerTeste()
    if t then
        local v = t[id] or t["*"]
        if v then return math.min(v, #M.curva(id)) end
    end
    for i, lim in ipairs(M.curva(id)) do if x >= lim then n = i end end
    return n
end
function M.porNivel(id)
    local d = D.maestrias[id]
    if not d then return 0 end
    return d.facil + (d.dificil - d.facil) * posDif()
end
function M.bonus(id) return M.nivel(id) * M.porNivel(id) end            -- em %
function M.reducao(id)                                                   -- 2o bonus (so Lab Master): % de reducao de materiais
    local d = D.maestrias[id]
    if not d or not d.reducaoMax then return 0 end
    return d.reducaoMax * M.nivel(id) / #M.curva(id)
end
function M.qtd(id)                                                       -- bonus fixo de quantidade (nao depende da dificuldade)
    local d = D.maestrias[id]
    if not d then return 0 end
    if d.qtdCada then return math.floor(M.nivel(id) / d.qtdCada) end
    if d.qtdNivel then return M.nivel(id) * d.qtdNivel end
    return 0
end
function M.mult(id) return 1 + M.bonus(id) / 100 end
function M.proximo(id)                                                   -- XP total do proximo nivel (nil no maximo)
    local d = D.maestrias[id]
    return d and M.curva(id)[M.nivel(id) + 1] or nil
end

local function fmt(v) return (string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")) end

local sujo, contLog = false, {}
-- cliente de servidor dedicado (espelho ligado): o evento vai para o servidor, que soma no progresso do mundo
-- servidor: ignora o evento se o cliente ja mandou o mesmo (ultimoRemoto recente): nao conta em dobro
function M.duplicado(id)
    if aplicandoRemoto then return false end
    return (os.clock() - (ultimoRemoto[id] or -1e9)) < janela(id)
end
function M.xp(id, n, motivo)
    local d = D.maestrias[id]
    if not d then return end
    if espelhoAtivo and not aplicandoRemoto then
        local uid = uidCliente()
        if uid then
            enfileirar(string.format("maestria %s xp %s %s", uid, id, motivoLimpo(motivo)))
            return
        end
    end
    if M.duplicado(id) then return end
    if not aplicandoRemoto then ultimoLocal[id] = os.clock() end   -- so o que o SERVIDOR contou sozinho alimenta o dedupe dos eventos do cliente
    n = (n or d.xpPor) * (d.semMultXP and 1 or M.xpMult())
    local antes = M.nivel(id)
    local teto = M.curva(id)[#M.curva(id)]
    prog.xp[id] = math.min(teto, (prog.xp[id] or 0) + n)
    local depois = M.nivel(id)
    -- grava em disco no maximo a cada 4 s (ranch/cozinha geram varios eventos por segundo) e o log resume
    if not sujo then
        sujo = true
        ExecuteWithDelay(4000, function() sujo = false; pcall(salvar) end)
    end
    contLog[id] = (contLog[id] or 0) + 1
    if depois > antes or contLog[id] <= 3 or contLog[id] % 25 == 0 or not d.alto then
        P.log(string.format("maestria: %s +%s XP (%s) -> %d/%d XP, nivel %d/%d, bonus %s%% [evento %d]", d.nome, fmt(n), motivo or "?", prog.xp[id], teto, depois, #M.curva(id), fmt(M.bonus(id)), contLog[id]))
    end
    if depois > antes then
        P.aviso(string.format("[Mastery] %s reached level %d! (+%s%% %s)", P.T(d.nome), depois, fmt(M.bonus(id)), P.T(d.efeito)), 8)
        if P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end
    end
end

-- Passiva "Scholar's Edge" do Plasma Multicutter: com um Multicutter nos slots de arma, mineracao e lenhador ganham +X% de XP
-- (I = 100%, +150% por tier: II 250%, III 400% ... VIII 1150%, God 1300%). Vale o maior entre os Multicutters equipados.
local XP_MULTICUTTER = { LaserMiningTool = 100, LaserMiningTool_God2 = 250, LaserMiningTool_God3 = 400, LaserMiningTool_God4 = 550,
    LaserMiningTool_God5 = 700, LaserMiningTool_God6 = 850, LaserMiningTool_God7 = 1000, LaserMiningTool_God8 = 1150, LaserMiningTool_God = 1300 }
local mcPct, mcQuando = 0, -100
local function bonusMulticutter()
    local agora = P.agora()
    if agora - mcQuando < 2 then return mcPct end
    mcQuando = agora
    local melhor = 0
    local cont = P.containerJogador and P.safe(function() return P.containerJogador("WeaponLoadOutContainerId", 5) end)
    if P.valid(cont) then
        local arr = P.safe(function() return cont.ItemSlotArray end)
        local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, n do
            local sl = P.safe(function() return arr[i] end)
            local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            local v = type(id) == "string" and XP_MULTICUTTER[id]
            if v and v > melhor then melhor = v end
        end
    end
    mcPct = melhor
    return mcPct
end
function M.xpMulticutter() return bonusMulticutter() end

function M.uso(id)
    local d = D.maestrias[id]
    if not d or not d.usosPorXp then return end
    local extra = (id == "mineracao" or id == "arvores") and (bonusMulticutter() / 100) or 0
    if espelhoAtivo then                                   -- cliente de servidor dedicado: manda os usos juntos (P.maestriaTick)
        pendUso[id] = (pendUso[id] or 0) + 1 + extra
        return
    end
    prog.uso[id] = (prog.uso[id] or 0) + 1 + extra
    if prog.uso[id] >= d.usosPorXp then
        prog.uso[id] = prog.uso[id] - d.usosPorXp
        M.xp(id, d.xpPor, "uso")
    end
end



-- aba do F10
function P.abaMaestrias(C)
    local t, r, caixa, U = C.t, C.r, C.caixa, C.U
    local y0, passo = 126, 80
    for i, id in ipairs(D.ordem) do
        local d = D.maestrias[id]
        local y = y0 + (i - 1) * passo
        local niv, x, prox = M.nivel(id), M.xpAtual(id), M.proximo(id)
        r("faixa", 24, y - 6, U.W - 48, passo - 8)
        C.area(24, y - 6, U.W - 48, passo - 8, function() end)      -- alvo do cursor/controle: permite descer e rolar a lista
        t("titulo", 40, y + 2, 1.0, string.format("%s   Lv %d/%d", P.T(d.nome), niv, #M.curva(id)))
        if d.reducaoMax then t("info", 40, y + 30, 0.9, string.format("-%s%% %s", fmt(M.reducao(id)), P.T(d.efeito)))
        else t("info", 40, y + 30, 0.9, string.format("+%s%% %s  (%s%% per level)", fmt(M.bonus(id)), P.T(d.efeito), fmt(M.porNivel(id)))) end
        if d.reducaoMax then t("info", 40, y + 50, 0.9, string.format("-%s%% research materials  (max %s%% at level %d)", fmt(M.reducao(id)), fmt(d.reducaoMax), #M.curva(id))) end
        if d.qtdMulti then t("info", 40, y + 50, 0.9, string.format("+%dx the base amount and +%d flat %s", M.qtd(id), 2 * M.qtd(id), P.T(d.qtdTexto)))
        elseif d.qtdTexto then t("info", 40, y + 50, 0.9, string.format("+%d %s", M.qtd(id), P.T(d.qtdTexto))) end
        local frac = prox and math.min(1, (x - (M.curva(id)[niv] or 0)) / (prox - (M.curva(id)[niv] or 0))) or 1
        r("fundo", 520, y + 8, 370, 18)
        if frac > 0 then r("ouro", 520, y + 8, 370 * frac, 18) end
        t("textoSuave", 520, y + 32, 0.88, prox and string.format("XP %s / %d  (total %d)", fmt(x), prox, M.curva(id)[#M.curva(id)]) or "MAX LEVEL")
        if d.usosPorXp and (id == "mineracao" or id == "arvores") and M.xpMulticutter() > 0 then t("textoSuave", 520, y + 64, 0.78, string.format("Multicutter bonus: +%d%% mastery XP", M.xpMulticutter())) end
        if d.usosPorXp then t("textoSuave", 520, y + 50, 0.78, string.format("%d uses = 1 XP  (%d/%d)", d.usosPorXp, math.floor(prog.uso[id] or 0), d.usosPorXp)) end
    end
    t("textoSuave", 40, y0 + #D.ordem * passo, 0.85, "Progress is per save (a new world starts at zero). Bonus per level depends on the difficulty.")
end

-- ---------------------------------------------------------------- sincronizacao com o servidor dedicado (parte 2)
local MOTIVO_MAX = 48
motivoLimpo = function(m)
    local s = tostring(m or "evento"):gsub("[\r\n\t]", " "):gsub("%s+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if #s > MOTIVO_MAX then s = s:sub(1, MOTIVO_MAX) end
    if s == "" then s = "evento" end
    return s
end
uidCliente = function()
    if uidCache and (P.agora() - uidT) < 5 then return uidCache end
    local ok, u = pcall(function() return P.uidJogador() end)
    if ok and type(u) == "string" and u ~= "" then uidCache, uidT = u, P.agora() end
    return uidCache
end
local function enviar(cmd)
    local S = SC()
    if not (S and S.enviar) then return false end
    local ok, r = pcall(S.enviar, cmd)
    return ok and r == true
end
enfileirar = function(cmd)
    if #fila >= 120 then
        if not fila.cheia then fila.cheia = true; P.log("maestria: fila cheia; evento descartado: " .. cmd) end
        return
    end
    fila[#fila + 1] = cmd
end
local function copiarNumeros(t)
    local out = {}
    if type(t) == "table" then
        for _, id in ipairs(D.ordem) do
            local v = tonumber(t[id])
            if v and v > 0 then out[id] = v end
        end
    end
    return out
end
-- SERVIDOR: estado do mundo para publicar aos clientes (vai junto com o estado das quests, quests.lua/questnet.lua)
function M.estado()
    if not P.saveId() then return nil end
    local xp, uso, partes = {}, {}, {}
    for _, id in ipairs(D.ordem) do
        xp[id] = prog.xp[id] or 0
        uso[id] = prog.uso[id] or 0
        partes[#partes + 1] = tostring(xp[id]) .. "/" .. tostring(uso[id])
    end
    return { sig = table.concat(partes, ","), xp = xp, uso = uso }
end
-- CLIENTE: espelha o estado do mundo publicado pelo servidor. O arquivo local vira a copia do mundo (o XP que so
-- existia aqui, de antes desta versao, e levado uma vez para o servidor pelo comando "import").
local sujoEsp, ultLogEsp = false, -1000
local function salvarEspelho()
    if sujoEsp then return end
    sujoEsp = true
    ExecuteWithDelay(2000, function() sujoEsp = false; pcall(salvar) end)
end
function M.aplicarRemoto(est)
    if type(est) ~= "table" or type(est.sig) ~= "string" then return end
    if not ehClienteDedicado() then return end
    local sid = P.saveId()
    if not sid then return end
    if sid ~= mundoDaSig then mundoDaSig, ultimaSig = sid, nil end
    if est.sig == ultimaSig then return end
    local uid = uidCliente()
    if not uid then return end
    local primeira = not espelhoAtivo
    if not prog.espelho then
        local partes = {}
        for _, id in ipairs(D.ordem) do
            local meu, dele = tonumber(prog.xp[id]) or 0, tonumber(est.xp and est.xp[id]) or 0
            if meu > dele then
                if not enviar(string.format("maestria %s import %s %d", uid, id, math.floor(meu))) then return end   -- tenta de novo no proximo estado
                partes[#partes + 1] = id .. "=" .. math.floor(meu)
            end
        end
        if #partes > 0 then P.log("maestria: progresso local levado para o mundo do servidor: " .. table.concat(partes, " ")) end
        prog.espelho = true
    end
    local antes, mudou = {}, false
    for _, id in ipairs(D.ordem) do antes[id] = M.nivel(id) end
    prog.xp = copiarNumeros(est.xp)
    prog.uso = copiarNumeros(est.uso)
    ultimaSig = est.sig
    if primeira then
        espelhoAtivo = true
        P.log("maestria: sincronizada com o servidor dedicado (o progresso do mundo fica no servidor; eventos do cliente vao pelo servcmd)")
        pcall(salvar)
    else
        salvarEspelho()
    end
    for _, id in ipairs(D.ordem) do
        local dep = M.nivel(id)
        if dep > antes[id] then
            mudou = true
            local d = D.maestrias[id]
            P.aviso(string.format("[Mastery] %s reached level %d! (+%s%% %s)", P.T(d.nome), dep, fmt(M.bonus(id)), P.T(d.efeito)), 8)
            if P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end
        end
    end
    if mudou or primeira or (P.agora() - ultLogEsp) >= 60 then
        ultLogEsp = P.agora()
        local n, ps = 0, {}
        for _, id in ipairs(D.ordem) do
            local x = tonumber(est.xp[id]) or 0
            if x > 0 then n = n + 1; ps[#ps + 1] = id .. "=" .. fmt(x) end
        end
        P.log(string.format("maestria: espelho do servidor atualizado (%d maestrias com XP: %s)", n, table.concat(ps, " ")))
    end
end
-- CLIENTE (dedicado): manda os usos acumulados (arvore/pedra) e a fila de eventos pelo servcmd, no maximo 1 vez por segundo
local ultimoUsoEnvio = -100
function P.maestriaTick(b)
    if not ehClienteDedicado() then
        if #fila > 0 then fila = {} end
        return
    end
    if espelhoAtivo then
        local uid = uidCliente()
        if uid then
            local agora = P.agora()
            for _, id in ipairs(D.ordem) do
                local d, p = D.maestrias[id], pendUso[id]
                if d and d.usosPorXp and p and p >= 1 and (p >= d.usosPorXp or (agora - ultimoUsoEnvio) >= 1) then
                    local n = math.floor(p)
                    pendUso[id] = p - n
                    enfileirar(string.format("maestria %s uso %s %d", uid, id, n))
                    ultimoUsoEnvio = agora
                end
            end
        end
    end
    local enviados = 0
    while #fila > 0 and enviados < 6 do
        if not enviar(fila[1]) then break end
        table.remove(fila, 1)
        enviados = enviados + 1
    end
    if #fila == 0 then fila.cheia = nil end
end
-- SERVIDOR: recebe do cliente um evento de maestria (servcmd "maestria <uid> <acao> <id> [arg]")
local relJan, relN, relLog = {}, {}, {}
local function dentroDoLimite(uid, max)
    local j = math.floor(os.time() / 60)
    if relJan[uid] ~= j then relJan[uid], relN[uid] = j, 0 end
    relN[uid] = (relN[uid] or 0) + 1
    return relN[uid] <= max
end
function P.maestriaRemoto(uid, acao, id, arg)
    local d = D.maestrias[id]
    if not d then return "maestria desconhecida: " .. tostring(id) end
    if acao == "xp" then
        if not dentroDoLimite(uid, 90) then return "limite de eventos" end
        local agora = os.clock()
        if agora - (ultimoLocal[id] or -1e9) < janela(id) then
            if not relLog[id] or agora - relLog[id] > 5 then
                relLog[id] = agora
                P.log(string.format("maestria: evento '%s' de %s ignorado (o servidor ja contou ha %.1f s)", tostring(id), tostring(uid), agora - (ultimoLocal[id] or agora)))
            end
            return "duplicado"
        end
        aplicandoRemoto = true
        local ok, e = pcall(M.xp, id, nil, motivoLimpo(arg))
        aplicandoRemoto = false
        if not ok then return "erro: " .. tostring(e) end
        ultimoRemoto[id] = os.clock()
        return "ok"
    elseif acao == "uso" then
        if not d.usosPorXp then return "maestria sem uso: " .. tostring(id) end
        if not dentroDoLimite(uid, 150) then return "limite de eventos" end
        local n = math.floor(tonumber(arg) or 0)
        if n < 1 then return "uso invalido: " .. tostring(arg) end
        n = math.min(n, d.usosPorXp * 2)
        prog.uso[id] = (prog.uso[id] or 0) + n
        while prog.uso[id] >= d.usosPorXp do
            prog.uso[id] = prog.uso[id] - d.usosPorXp
            M.xp(id, d.xpPor, "uso")
        end
        return "ok"
    elseif acao == "import" then
        if not dentroDoLimite(uid, 40) then return "limite de eventos" end
        local xp = math.floor(tonumber(arg) or 0)
        if xp < 1 then return "import invalido: " .. tostring(arg) end
        local teto = M.curva(id)[#M.curva(id)]
        if xp > teto then xp = teto end
        local atual = prog.xp[id] or 0
        if xp <= atual then return "ok" end
        local antes = M.nivel(id)
        prog.xp[id] = xp
        local depois = M.nivel(id)
        P.log(string.format("maestria: %s importado do cliente %s: %d/%d XP, nivel %d/%d", d.nome, tostring(uid), xp, teto, depois, #M.curva(id)))
        if depois > antes and P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end
        pcall(salvar)
        return "ok"
    end
    return "acao desconhecida: " .. tostring(acao)
end
P.aoNovoMundo(function()
    espelhoAtivo, ultimaSig, mundoDaSig, uidCache = false, nil, nil, nil
    pendUso, fila = {}, {}
end)

P.log("maestria: ligada (" .. #D.ordem .. " maestrias, dificuldade " .. tostring(P.dif and P.dif.atual) .. ")")
