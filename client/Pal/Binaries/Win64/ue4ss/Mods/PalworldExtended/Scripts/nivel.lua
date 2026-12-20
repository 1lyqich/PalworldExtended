-- Nivel maximo 255 e curva de XP (antes: InfiniteLevelCap + pak). As tabelas (DT_PalExpTable 1..255 e
-- DT_PalPlayerParameter 101..255) vem do PalworldExtended_Content, geradas pelo launcher pela dificuldade "XP".
-- Aqui:
--   1. so libera o nivel 255 DEPOIS de confirmar que as linhas 255 existem nas duas tabelas (sem elas, passar
--      do nivel 100 trava o jogo);
--   2. ajusta o XP salvo do jogador e do pal invocado quando ele nao bate com a curva atual (curva trocada pela
--      dificuldade, ou save que veio do InfiniteLevelCap): o NIVEL nunca muda, so o contador de XP vai para o
--      comeco do nivel em que ele ja esta.
-- O nivel e guardado pelo jogo em 1 byte: 255 e o limite absoluto.
local P = PWE
local M = P.M
if not (M and type(M.xp) == "table" and #M.xp >= 255) then return end
local MAX = 255

local verificado, capOk, jogadorOk = false, false, false
local palOk = {}
local classeVez = 1
local CLASSES = { "BP_PalGameSetting_C", "PalGameSetting" }
P.nivel = { cap = false, msg = "checking tables..." }
local ajustesConquer = {}
local camposConquer = { "AddPowerPerStatusPoint", "AddMaxSPPerStatusPoint",
    "AddMaxHPPerStatusPoint", "AddMaxInventoryWeightPerStatusPoint", "AddWorkSpeedPerStatusPoint" }
local multLogado, mundoLogado = nil, nil
-- O jogo calcula vida/stamina/ataque/carga/trabalho do jogador a partir dos pontos e do ganho por ponto QUANDO os pontos mudam.
-- Mudar o ganho depois (multiplicador do Conquerer, mundo carregado) nao refaz a conta sozinho: regravar cada atributo com o mesmo
-- valor faz o jogo recalcular, entao os pontos ja distribuidos passam a valer o novo ganho (retroativo).
local refrescando = false
function P.nivelAtualizarStatus()
    if refrescando then return end
    refrescando = true
    ExecuteInGameThreadWithDelay(400, function()
        refrescando = false
        pcall(function()
            local ip = P.jogadorIP()
            local def = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalDefine") end)
            if not (P.valid(ip) and P.valid(def)) then return end
            local function hp() return P.num(P.safe(function() return ip:GetMaxHP_withBuff().Value end)) or P.num(P.safe(function() return ip:GetMaxHP_withBuff() end)) end
            local antes, n = hp(), 0
            for _, fn in ipairs({ "StatusPointName_AddMaxHP", "StatusPointName_AddMaxSP", "StatusPointName_AddPower", "StatusPointName_AddMaxInventoryWeight", "StatusPointName_AddWorkSpeed" }) do
                local nome = P.safe(function() return def[fn](def) end)
                local pt = nome ~= nil and P.num(P.safe(function() return ip:GetStatusPoint(nome) end))
                if pt and pcall(function() ip:SetStatusPoint(nome, pt) end) then n = n + 1 end
            end
            P.log(string.format("conquerer: status recalculado (%d atributos); vida maxima %s -> %s", n, tostring(antes), tostring(hp())))
        end)
    end)
end
function P.nivelConquerAplicar()
    local mult = P.conquerer and P.conquerer.multAtributo and P.conquerer.multAtributo() or 1     -- +3% por nivel do Conquerer (x2 com Awakening); o valor final e arredondado para baixo
    local mudados = 0
    local lidoHP = nil
    for ad, estado in pairs(ajustesConquer) do
        local gs = estado.obj
        if not P.valid(gs) then ajustesConquer[ad] = nil end
        if P.valid(gs) then
            for _, campo in ipairs(camposConquer) do
                local valor = P.num(P.safe(function() return gs[campo] end))
                if campo == "AddMaxHPPerStatusPoint" then lidoHP = valor end
                local rec = estado[campo]
                if valor then
                    if not rec or math.abs(valor - rec.ultimo) > 0.001 then
                        rec = { base = valor, ultimo = valor }
                        estado[campo] = rec
                    end
                    local novo = math.floor(rec.base * mult + 1e-6)         -- sempre inteiro: o ataque (base 1) sobe 1,2,3,4 (8 com Awakening)
                    if math.abs(valor - novo) > 0.001 then
                        local ok = pcall(function() gs[campo] = novo end)
                        if ok then rec.ultimo = novo; mudados = mudados + 1 end
                    end
                end
            end
        end
    end
    local mundo = P.saveId and P.saveId() or "?"
    if mudados > 0 then
        P.log(string.format("conquerer: ganhos por ponto x%.2f (%d campos)", mult, mudados))
        P.nivelAtualizarStatus()
    end
    if multLogado ~= mult or mundoLogado ~= mundo then
        multLogado, mundoLogado = mult, mundo
        P.log(string.format("conquerer: mundo %s: multiplicador x%.2f, HP por ponto agora %s", tostring(mundo), mult, tostring(lidoHP)))
    end
end

local function linhaExiste(caminho)
    local lib = P.safe(function() return StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary") end)
    local dt = P.safe(function() return StaticFindObject(caminho) end)
    if not (P.valid(lib) and P.valid(dt)) then return nil end
    return P.safe(function() return lib:DoesDataTableRowExist(dt, FName(tostring(MAX))) end)
end

local function verificar()
    local a = linhaExiste("/Game/Pal/DataTable/Exp/DT_PalExpTable.DT_PalExpTable")
    local b = linhaExiste("/Game/Pal/DataTable/Character/DT_PalPlayerParameter.DT_PalPlayerParameter")
    if a == true and b == true then
        verificado = true
        P.log("nivel: tabelas ate " .. MAX .. " carregadas")
    elseif a == false or b == false then
        P.nivel.msg = "level tables NOT loaded (PalworldExtended_Content missing?) - max level unchanged"
    end
end

local function aplicarCap()
    local cls = CLASSES[classeVez]
    classeVez = classeVez % #CLASSES + 1
    local n = 0
    for _, gs in ipairs(P.safe(function() return FindAllOf(cls) end) or {}) do
        pcall(function() gs.CharacterMaxLevel = MAX end)
        pcall(function() gs.GuildCharacterMaxLevel = MAX end)
        local ad = P.safe(function() return gs:GetAddress() end) or tostring(gs)
        local reg = ajustesConquer[ad]
        if not reg or not P.valid(reg.obj) then ajustesConquer[ad] = { obj = gs } else reg.obj = gs end   -- objeto novo no mesmo endereco (mundo novo): registro novo
        if P.num(P.safe(function() return gs.CharacterMaxLevel end)) == MAX then n = n + 1 end
    end
    P.nivelConquerAplicar()
    if n > 0 and not capOk then
        capOk = true
        P.nivel.cap, P.nivel.msg = true, "max level " .. MAX
        P.log("nivel: maximo " .. MAX .. " aplicado (" .. cls .. ")")
    end
end

-- coloca o XP no comeco do nivel atual se estiver fora da faixa [total(L), total(L+1))
local function realinhar(ip, tabela, rotulo)
    local L = P.num(P.safe(function() return ip:GetLevel() end))
    local E = P.num(P.safe(function() return ip.SaveParameter.Exp end))
    if not (L and E) or L < 1 or L > MAX then return nil end
    local lo, hi = tabela[L], tabela[L + 1]
    if E < lo or (hi and E >= hi) then
        if pcall(function() ip.SaveParameter.Exp = lo end) then
            P.log(string.format("nivel: XP de %s realinhado (L%d: %.0f -> %d)", rotulo, L, E, lo))
        end
    end
    return true
end

P.aoNovoMundo(function()                                     -- mundo novo: o XP do jogador e do pal e conferido de novo
    jogadorOk = false
    capOk = false
    for k in pairs(palOk) do palOk[k] = nil end
end)

function P.nivelTick(b)
    -- o XP do jogador e conferido PRIMEIRO e a cada segundo ate dar certo: se ele ganhasse XP antes disso
    -- (um abate logo depois de carregar), o jogo subiria varios niveis de uma vez pela curva nova
    if verificado and not jogadorOk and b % 4 == 0 then
        local ip = P.jogadorIP()
        if ip and realinhar(ip, M.xp, "jogador") then jogadorOk = true end
        return
    end
    if capOk and b % 4 == 0 then pcall(P.nivelConquerAplicar) end   -- a cada 1 s, barato (so os campos conhecidos): refaz o ganho por ponto se o mundo ou o Conquerer mudou
    if b % 20 ~= 0 then return end                       -- a cada 5 s
    if not verificado then verificar(); return end
    if not capOk or b % 2400 == 0 then aplicarCap(); return end   -- e confere de novo a cada 10 min (FindAllOf e caro)
    local cur = P.invocado()
    if cur then
        local id = P.safe(function()
            local g = cur.ip.IndividualId.InstanceId
            return string.format("%x%x%x%x", g.A, g.B, g.C, g.D)
        end) or cur.especie
        if not palOk[id] and realinhar(cur.ip, M.xpPal, cur.especie) then palOk[id] = true end
    end
end
