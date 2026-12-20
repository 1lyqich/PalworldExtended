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
function M.xp(id, n, motivo)
    local d = D.maestrias[id]
    if not d then return end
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

P.log("maestria: ligada (" .. #D.ordem .. " maestrias, dificuldade " .. tostring(P.dif and P.dif.atual) .. ")")
