-- Conforto (substitui QuickCatch, InstantAutoLockpick, SkipArenaCutscenes, FastTravel2s, PureWinter_BaseAreaX2 e
-- ExpandedWorldSettings). Cada parte e independente e liga/desliga por P.cfg.qol_<parte>; os numeros vem de
-- dados_qol.lua (gerado pelo launcher). Mapa aberto, criacao so de alfas, chocadeira instantanea, reciclador,
-- construcao livre e pilhas grandes ficam no PalSchema (sem Lua).
local P = PWE
local okQ, Q = pcall(require, "dados_qol")
if not okQ or type(Q) ~= "table" then Q = {} end

P.qol = { pesca = 0, cadeado = 0, arena = 0, viagem = 0, base = 0 }
local S = P.qol
local function ligado(k) return P.cfg["qol_" .. k] ~= false end

-- espera ms e roda na thread do jogo
local function depois(ms, fn)
    local function run() local ok, e = pcall(fn); if not ok then P.log("qol: " .. tostring(e)) end end
    if type(ExecuteInGameThreadWithDelay) == "function" then
        pcall(ExecuteInGameThreadWithDelay, ms, run)
    else
        ExecuteWithDelay(ms, function() if type(ExecuteInGameThread) == "function" then ExecuteInGameThread(run) else run() end end)
    end
end
local function desembrulha(v)
    if v == nil then return nil end
    local ok, r = pcall(function() return v:get() end)
    if ok and r ~= nil then return r end
    return v
end
local function nomeCompleto(o) return P.safe(function() return o:GetFullName() end) or "" end

-- ganchos que dependem de uma classe de blueprint ainda nao carregada: tenta agora e quando o primeiro objeto nasce
local feitos = {}
local function gancho(caminho, pre, pos, classeParaEsperar, primeiro)
    local function tenta()
        if feitos[caminho] then return true end
        local ok = pcall(RegisterHook, caminho, pre or function() end, pos)
        if ok then feitos[caminho] = true end
        return ok
    end
    if not tenta() and classeParaEsperar then
        pcall(NotifyOnNewObject, classeParaEsperar, function(obj)
            if not feitos[caminho] then
                depois(0, tenta)
                -- o objeto que fez a classe carregar ja passou do ponto do gancho: trata ele direto
                if primeiro then depois(0, function() pcall(primeiro, obj) end) end
            end
        end)
    end
end

-- ===================================================================== 0. pilhas grandes: sem duplicar ao soltar
-- O jogo junta itens arrastados num espaco cujo limite interno e 9.999: soltar uma pilha em cima de um espaco que ja
-- tem 9.999 ou mais duplica itens (as pilhas do Extended vao a 999.999). Antes do OnDrop do botao de item, se o espaco
-- de destino ja tem 9.999+, o arrastar-e-soltar daquele botao e desligado so durante essa chamada (o jogo ignora o
-- drop) e volta como estava logo depois. Mesma regra do StackSizeDuplicationFix, sem substituir o arquivo do jogo.
local SLOTBTN = "/Game/Pal/Blueprint/UI/Thumbnails/Item/Base/WBP_PalItemSlotButtonBase.WBP_PalItemSlotButtonBase_C"
local LIMITE_SOLTAR = 9999
local travados = {}                      -- endereco do botao -> valor original
gancho(SLOTBTN .. ":OnDrop", function(ctx)
    local w = desembrulha(ctx)
    if w == nil then return end
    local n = P.num(P.safe(function() return w.MyItemSlotWidget.targetSlot:GetStackCount() end)) or 0
    if n >= LIMITE_SOLTAR then
        local antes = P.safe(function() return w.IsEnableDragDrop end)
        local k = P.safe(function() return w:GetAddress() end)
        if k and antes ~= false and pcall(function() w.IsEnableDragDrop = false end) then
            travados[k] = antes
            if not S.pilhaAvisou then S.pilhaAvisou = true; P.log("pilhas: soltar em espaco com " .. n .. " itens bloqueado (anti-duplicacao)") end
        end
    end
end, function(ctx)
    local w = desembrulha(ctx)
    local k = w ~= nil and P.safe(function() return w:GetAddress() end)
    if k and travados[k] ~= nil then
        local v = travados[k]
        travados[k] = nil
        pcall(function() w.IsEnableDragDrop = v end)
    end
end, SLOTBTN)

-- ===================================================================== 1. cadeado: abre na hora
local CADEADO = "/Game/Pal/Blueprint/UI/Picking/WBP_PickingGame_ForDisplay.WBP_PickingGame_ForDisplay_C"
local abrindo = setmetatable({}, { __mode = "k" })
gancho(CADEADO .. ":OnStartGame", function(ctx)
    if not ligado("cadeado") then return end
    local w = desembrulha(ctx)
    if w == nil or abrindo[w] then return end
    abrindo[w] = true
    depois(60, function()
        abrindo[w] = nil
        if not P.valid(w) then return end
        w:OnSuccessGame()
        S.cadeado = S.cadeado + 1
    end)
end, nil, CADEADO, function(w)
    -- primeiro cadeado da sessao (antes do gancho existir)
    if not ligado("cadeado") or w == nil or abrindo[w] then return end
    abrindo[w] = true
    depois(400, function()
        abrindo[w] = nil
        if P.valid(w) and P.safe(function() return w:IsVisible() end) ~= false then w:OnSuccessGame(); S.cadeado = S.cadeado + 1 end
    end)
end)

-- ===================================================================== 2. arena: pula as cenas de abertura e resultado
gancho("/Script/Pal.PalCutsceneComponent:PlayCutscene", nil, function(ctx, ator)
    if not ligado("arena") then return end
    local comp, a = desembrulha(ctx), desembrulha(ator)
    local n = nomeCompleto(a)
    if not (n:find("BP_CutsceneActor_Arena_PreBattle_C", 1, true) or n:find("BP_CutsceneActor_Arena_Result_C", 1, true)) then return end
    depois(120, function()
        if P.valid(comp) and P.safe(function() return comp:IsPlayingCutscene() end) == true then
            comp:StopCutscene()
            S.arena = S.arena + 1
        end
    end)
end)

-- ===================================================================== 3. pesca: peixe morde rapido e a luta e vencida sozinha
local PQ = Q.pesca or {}
local tabelaPeixe = false
local function ajustarParametros(dono)
    if not P.valid(dono) then return end
    pcall(function()
        local p = dono.CatchBattleParameter
        if p == nil then return end
        p.RequiredCatchAmount = 0.01
        p.DefaultProgressAmount = 1000
        p.SuccessFightCatchAmount = 1000
        p.HitBarMoveSpeed = 0.01
        p.StartDelayTime = 0
        p.CheckFishPickInterval = PQ.intervalo or 0.15
        p.SinkWaitMinTime = 0
        p.SinkWaitMaxTime = PQ.espera or 0.15
        p.OverrideSearchAreaRate = PQ.area or 3.0
        p.OverrideSearchProbability = 100
        dono.CatchBattleParameter = p
    end)
end
local function minhaVara()
    local pc = P.controle()
    local eu = P.valid(pc) and P.safe(function() return pc.Pawn end)
    if not P.valid(eu) then return nil end
    local c = P.safe(function() return eu.BP_PalFishingComponent end) or P.safe(function() return eu.FishingComponent end)
    if P.valid(c) then return c end
    local cls = P.safe(function() return StaticFindObject("/Script/Pal.PalFishingComponent") end)
    return cls and P.safe(function() return eu:GetComponentByClass(cls) end) or nil
end
local function prepararPesca()
    if not ligado("pesca") then return end
    for _, s in ipairs(P.safe(function() return FindAllOf("PalFishingSystem") end) or {}) do ajustarParametros(s) end
    ajustarParametros(minhaVara())
    if tabelaPeixe then return end
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Fishing/DT_PalFishShadowDataTable.DT_PalFishShadowDataTable") end)
    if not P.valid(dt) then return end
    local n = 0
    pcall(function()
        dt:ForEachRow(function(_, r)
            r.MoveSpeedPerSec = (tonumber(r.MoveSpeedPerSec) or 100) * (PQ.velocidade or 4.0)
            r.SearchRadius = (tonumber(r.SearchRadius) or 500) * (PQ.raio or 2.5)
            r.SearchProbability = 100
            n = n + 1
        end)
    end)
    tabelaPeixe = n > 0
end
gancho("/Script/Pal.PalNetworkFishingComponent:StartFishing_ToServer", nil, function() prepararPesca() end)
gancho("/Script/Pal.PalFishingRodModule:OnStartWaitPick", nil, function() prepararPesca() end)
gancho("/Script/Pal.PalFishShadow:OnSearchHit", nil, function(ctx)
    if not ligado("pesca") then return end
    local sombra = desembrulha(ctx)
    depois(80, function() if P.valid(sombra) then sombra:OnReachedPickLocation() end end)
end)

local luta = { ativa = false, enviada = false, id = 0 }
local function vencer(id)
    if not ligado("pesca") or luta.enviada or luta.id ~= id then return end
    local comp = minhaVara()
    if not (P.valid(comp) and P.safe(function() return comp:IsCatchBattle() end) == true) then return end
    local pc = P.controle()
    local rede = P.safe(function() return pc.Transmitter.Fishing end)
    if not P.valid(rede) then return end
    if pcall(function() rede:SuccessCatchBattle_ToServer() end) then
        luta.enviada = true
        S.pesca = S.pesca + 1
    end
end
local function comecouLuta()
    if not ligado("pesca") or luta.ativa then return end
    luta.ativa, luta.enviada, luta.id = true, false, luta.id + 1
    local id = luta.id
    depois(PQ.limite or 2500, function() vencer(id) end)        -- se o pal nunca for anunciado, vence assim mesmo
end
local function acabouLuta() luta.ativa, luta.enviada = false, false end
gancho("/Script/Pal.PalFishingComponent:NotifyStartCatchBattle_ToALL", nil, function(ctx)
    local c = desembrulha(ctx)
    local minha = minhaVara()
    if minha and c and P.safe(function() return c:GetAddress() end) ~= P.safe(function() return minha:GetAddress() end) then return end
    comecouLuta()
end)
gancho("/Script/Pal.PalNetworkFishingComponent:StartCatchBattle_ToServer", nil, function() comecouLuta() end)
gancho("/Script/Pal.PalFishingComponent:NotifyObtainedCharacter_ToALL", nil, function()
    if not luta.ativa then return end
    local id = luta.id
    depois(PQ.atraso or 300, function() vencer(id) end)           -- o pal fisgado ja existe: a tela de captura mostra certo
end)
for _, f in ipairs({ "NotifyFinishCutscene_ToALL", "NotifyEndFishing_ToALL", "OnFailedCatchBattle" }) do
    gancho("/Script/Pal.PalFishingComponent:" .. f, nil, acabouLuta)
end

-- ===================================================================== 4. viagem rapida sem tela de carregamento longa
local V = { ativa = false, chegou = false, fim = false, gen = 0 }
local function liberar(gen, tentativa)
    if gen ~= V.gen or not V.chegou or not V.fim then return end
    local _, eu = P.jogadorIP()
    local ac = eu and (P.safe(function() return eu:GetActionComponent() end) or P.safe(function() return eu.ActionComponent end))
    local acao = P.valid(ac) and (P.safe(function() return ac:GetCurrentAction() end) or P.safe(function() return ac.CurrentAction end))
    if P.valid(acao) and nomeCompleto(acao):find("BP_Action_WaitLoadingWorldPartition_C", 1, true) then
        pcall(function() ac:CancelAction(acao) end)
        S.viagem = S.viagem + 1
        if S.viagem <= 8 then P.log("qol: viagem: acao de carregamento cancelada (" .. S.viagem .. ")") end
        V.chegou, V.fim = false, false
        return
    end
    if tentativa < 15 then depois(100, function() liberar(gen, tentativa + 1) end) end
end
gancho("/Script/Pal.PalPlayerController:RequestFastTravel_ToServer", function()
    if not ligado("viagem") then return end
    if (V.nLog or 0) < 8 then V.nLog = (V.nLog or 0) + 1; P.log("qol: viagem: pedido de viagem rapida visto (gancho RequestFastTravel)") end
    V.gen = V.gen + 1
    V.ativa, V.chegou, V.fim = true, false, false
    local g = V.gen
    depois(30000, function() if V.gen == g then V.ativa, V.chegou, V.fim = false, false, false end end)
end)
local function pularFade(param)
    local p = desembrulha(param)
    if p == nil then return end
    pcall(function() p.bIsFadeOutSkip = true; p.bIsFadeInSkip = false end)
end
gancho("/Script/Pal.PalSyncTeleportComponent:SyncTeleport_ToClient", function(_, param) if V.ativa then pularFade(param) end end)
gancho("/Script/Pal.PalSyncTeleportComponent:RequestSyncTeleportStart_ToServer", function(_, param) if V.ativa then pularFade(param) end end)
gancho("/Script/Pal.PalHUDService:StartFadeOut", function(_, camada, param)
    if not (V.ativa or V.chegou) or tonumber(desembrulha(camada)) ~= 5 then return end
    local p = desembrulha(param)
    if not P.valid(p) then return end
    if pcall(function() local c = p.CustomColor; c.A = 0.0 end) then
        pcall(function() p.FadeWidgetType = 1; p.FadeOutTime = 0.05; p.FadeInTime = 0.05; p.ShowLoadingProgress = false end)
    else
        pcall(function() p.ShowLoadingProgress = false end)
    end
end)
gancho("/Script/Pal.PalSyncTeleportComponent:ReceiveSyncTeleportMoveResult_ToClient", nil, function(_, ok)
    if not V.ativa then return end
    if desembrulha(ok) ~= true then V.ativa = false; return end
    V.chegou = true
    local g = V.gen
    depois(Q.viagemMs or 2000, function() liberar(g, 1) end)
end)
gancho("/Script/Pal.PalSyncTeleportComponent:ReceiveSyncTeleportEnd_ToClient", nil, function()
    if not V.ativa then return end
    V.ativa, V.fim = false, true
    if V.chegou then liberar(V.gen, 1) end
end)
-- diagnostico: quais ganchos da viagem rapida existem neste build (se algum nao instalar, o log diz qual)
do
    local faltam = {}
    for _, pth in ipairs({ "/Script/Pal.PalPlayerController:RequestFastTravel_ToServer", "/Script/Pal.PalSyncTeleportComponent:SyncTeleport_ToClient",
        "/Script/Pal.PalSyncTeleportComponent:RequestSyncTeleportStart_ToServer", "/Script/Pal.PalHUDService:StartFadeOut",
        "/Script/Pal.PalSyncTeleportComponent:ReceiveSyncTeleportMoveResult_ToClient", "/Script/Pal.PalSyncTeleportComponent:ReceiveSyncTeleportEnd_ToClient" }) do
        if not feitos[pth] then faltam[#faltam + 1] = pth:match("([^:]+:[^:]+)$") or pth end
    end
    if #faltam > 0 then P.log("qol: viagem: ganchos NAO instalados: " .. table.concat(faltam, ", "))
    else P.log("qol: viagem: 6 ganchos instalados") end
end

-- ===================================================================== 5. area da base maior
local AREA = 3500.0 * (Q.areaBase or 1.0)
local function areaNaBase(o)
    if not ligado("base") or (Q.areaBase or 1.0) <= 1.0 or not P.valid(o) then return end
    local atual = P.num(P.safe(function() return o.AreaRange end))
    if atual and atual < AREA - 1 then
        pcall(function() o.AreaRange = AREA end)
        S.base = S.base + 1
    end
end
local function todasAsBases()
    for _, c in ipairs({ "PalBaseCampModel", "PalBuildObjectBaseCampPoint" }) do
        for _, o in ipairs(P.safe(function() return FindAllOf(c) end) or {}) do areaNaBase(o) end
    end
end
pcall(NotifyOnNewObject, "/Script/Pal.PalBaseCampModel", function(o) depois(8000, function() areaNaBase(o) end) end)
pcall(NotifyOnNewObject, "/Script/Pal.PalBuildObjectBaseCampPoint", function(o) depois(8000, function() areaNaBase(o) end) end)
for _, ms in ipairs({ 12000, 30000, 70000 }) do depois(ms, todasAsBases) end

-- ===================================================================== 6. opcoes do mundo com limites maiores
local LIM = Q.opcoes or {}
pcall(NotifyOnNewObject, "/Script/Pal.PalOptionSubsystem", function(sub)
    if not ligado("opcoes") then return end
    depois(500, function()
        if not P.valid(sub) then return end      -- o subsistema pode ja ter sido destruido na troca de mundo
        local ws = P.safe(function() return sub.OptionWorldStaticSettings end)
        if ws == nil then return end
        local n = 0
        for campo, faixa in pairs(LIM) do
            local e = P.safe(function() return ws[campo] end)
            if e ~= nil and pcall(function()
                if e.Min ~= nil then e.Min = faixa[1] end
                if e.Max ~= nil then e.Max = faixa[2] end
            end) then n = n + 1 end
        end
        P.log("qol: limites das opcoes do mundo ampliados (" .. n .. " campos)")
    end)
end)

-- ===================================================================== 7. base x2 e viagem sem loading: liga/desliga no menu F10 (aba World & Siege)
-- viagem: P.cfg.qol_viagem (vale na hora). base x2: os valores do jogo ficam em PalSchema/.../blueprints/PWE_BaseX2.json;
-- ligar/desligar renomeia o arquivo (.json <-> .json.off): com enableAutoReload=true no PalSchema/config/config.json o
-- PalSchema recarrega o blueprint na hora (sem reiniciar); alem disso aplicamos na hora GameSetting, bases e PalBox.
local ARQ_BASE = P.MODS .. "/PalSchema/mods/PalworldExtended_Content/blueprints/PWE_BaseX2.json"
local function existeArq(c) local f = io.open(c, "r"); if f then f:close(); return true end return false end
local function baseAtiva() return ligado("base") and (Q.areaBase or 1.0) > 1.0 end
local function sincronizarArquivoBase()
    local on, off = ARQ_BASE, ARQ_BASE .. ".off"
    if baseAtiva() then
        if not existeArq(on) and existeArq(off) then pcall(os.rename, off, on) end
    elseif existeArq(on) then
        if existeArq(off) then pcall(os.remove, off) end          -- o launcher regravou o .json: Windows nao renomeia por cima
        pcall(os.rename, on, off)
    end
end
sincronizarArquivoBase()
local function aplicarBaseVivo(ligar)
    local m = ligar and (Q.areaBase or 1.0) or 1.0
    local v = { BaseCampAreaRange = 3500.0 * m, BaseCampExtraWorkAreaRange = 7000.0 * m, BaseCampPalCombatRange_AddCampRange = 2000.0 * m,
                BaseCampFoliageWorkableRange = 50.0 * m, SpawnerDisableDistanceCM_FromBaseCamp = 5000.0 + 3500.0 * (m - 1) }
    for _, cls in ipairs({ "BP_PalGameSetting_C", "PalGameSetting" }) do
        for _, gs in ipairs(P.safe(function() return FindAllOf(cls) end) or {}) do
            if P.valid(gs) then for k, val in pairs(v) do pcall(function() gs[k] = val end) end end
        end
    end
    for _, c in ipairs({ "PalBaseCampModel", "PalBuildObjectBaseCampPoint" }) do
        for _, o in ipairs(P.safe(function() return FindAllOf(c) end) or {}) do
            if P.valid(o) and P.num(P.safe(function() return o.AreaRange end)) then pcall(function() o.AreaRange = 3500.0 * m end) end
        end
    end
    -- PalBox construida: AreaRange/AreaRange1 sao os componentes que definem a area de construcao (o json do PalSchema
    -- muda a escala deles: 70/70/100 no x1, 140/140/200 no x2). Sem o reload do blueprint isso so valia no reinicio.
    local esc = { X = 70.0 * m, Y = 70.0 * m, Z = 100.0 * m }
    for _, cls in ipairs({ "BP_BuildObject_PalBoxV2_C", "BP_BuildObject_PalBoxV2" }) do
        for _, o in ipairs(P.safe(function() return FindAllOf(cls) end) or {}) do
            if P.valid(o) then
                for _, campo in ipairs({ "AreaRange", "AreaRange1" }) do
                    local comp = P.safe(function() return o[campo] end)
                    if P.valid(comp) then pcall(function() comp:SetRelativeScale3D(esc) end) end
                end
            end
        end
    end
end
function P.qolBaseDefinir(ligar)                             -- liga/desliga com valor explicito (menu F10 envia "set qol_base true|false")
    P.cfg.qol_base = ligar and true or false
    sincronizarArquivoBase()
    aplicarBaseVivo(baseAtiva())
    if P.salvarCfg then pcall(P.salvarCfg) end
    P.log("qol: base x2 " .. (baseAtiva() and "ON" or "OFF") .. " (PalSchema " .. (existeArq(ARQ_BASE) and "ativo" or ".off") .. "; auto-reload recarrega o blueprint)")
    if P.aviso then P.aviso(baseAtiva() and "Base area x2: ON (applied live; PalSchema reloads the patch)" or "Base area x2: OFF (applied live; PalSchema reloads the patch)", 6) end
end
function P.qolBaseAlternar()
    P.qolBaseDefinir(not ligado("base"))
end

P.log(string.format("qol: pesca, cadeado, arena, viagem, base x%.1f, opcoes", Q.areaBase or 1.0))
