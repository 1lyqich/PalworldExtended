-- asas.lua: visual e animacao das asas da fabrica (itens PWE_*), codigo proprio do Palworld Extended.
-- O jogo cria um PalGliderObject quando a asa e equipada. Aqui: acha esse ator, esconde a malha base do jetpack,
-- pendura a malha da asa (pak /Game/Mods/<id>/Visual) e toca as animacoes conforme o estado de voo.
-- Combustivel (Dog Coin) e velocidades vem do blueprints/*_parity.json de cada asa (propriedades do proprio jogo).
local P = PWE

-- ============================================================================================================
-- MODO BASICO (publicacao): asa comum do jogo + nossa malha. Sem animacao de abrir/fechar, sem efeitos proprios, sem
-- pouso/audio da asa original; os efeitos que o jogo da (rastro, boost, inicio) continuam como na asa original.
-- Para voltar ao comportamento completo: BASICO = false.
-- DEPENDENCIAS DO MORE WINGS (todas isoladas por este flag; cada uma esta marcada [MW] no codigo):
--   [MW] nomes de asset SK_SCWD_SB01_DarkMecha / MI_DarkMechaDragon_Extra (invólucro do molde DarkMecha)
--   [MW] esqueleto de 59 ossos do molde DarkMecha (dentro do SK_SCWD_SB01_DarkMecha_Skeleton)
--   [MW] animacoes AS_SB01_* (Folded/Deploy/Fold/Cruise/Boost*) -- em BASICO so Folded e Cruise (pose fixa)
--   [MW] pouso: BP_SB01_LandingImpact, NS_SB01_LandingImpact*, Audio/SCWD_SB01_LandingImpact -- REMOVIDOS dos paks
--   [nosso] FX01/NS_SB01_*X (rastro proprio) -- desligado em BASICO; usa so assets do jogo
-- ============================================================================================================
local BASICO = true

local PADRAO_CLASSE = "/Game/Mods/(PWE_[%w_]+)/Actor/"
local MAX_TENTATIVAS = 24
local TICK_MS = 50

-- geometria (cm) das animacoes/esqueleto do molde: pose guardada (nas costas) e aberta
local ESCALA_GUARDADA, ESCALA_ABERTA = 2.0 / 3.0, 1.0
local POS_GUARDADA = { X = 0.0, Y = -15.0, Z = -3.0 }
local POS_ABERTA = { X = 0.0, Y = -26.95, Z = -3.0 }
local FOLGA_TRANSICAO = 7.0
-- asas novas (nao-azure): deslocamento extra na direcao frente/tras (positivo = mais perto do personagem)
local NOVAS_DY = 8.0
-- duracao (s) de cada transicao
local DUR = { deploy = 0.70, fold = 0.55, boost_in = 0.35, boost_out = 0.30 }
-- pontas das asas (para o rastro): lado + / -
local PONTA = { X = 108.0, Y = 84.0, Z = -21.0 }
local ROT_E = { X = 0.011977, Y = 0.090765, Z = -0.129960, W = 0.987283 }
local ROT_D = { X = 0.090765, Y = 0.011929, Z = -0.987280, W = 0.129987 }

local ANIM = {
    folded = "AS_SB01_Folded", deploy = "AS_SB01_Deploy", fold = "AS_SB01_Fold", cruise = "AS_SB01_Cruise",
    -- no boost as asas ficam abertas (a animacao de boost do molde fechava uma contra a outra)
    boost_in = "AS_SB01_Cruise", boost_loop = "AS_SB01_Cruise", boost_out = "AS_SB01_Cruise",
}

local ativas = {}        -- chave do ator -> registro
local rodando = false
local cache = {}

local function achar(caminho)
    local o = cache[caminho]
    if o and P.valid(o) then return o end
    o = P.safe(function() return StaticFindObject(caminho) end)
    if not P.valid(o) and type(LoadAsset) == "function" then
        pcall(LoadAsset, caminho)
        o = P.safe(function() return StaticFindObject(caminho) end)
        if not P.valid(o) then
            local pacote = caminho:match("^([^%.]+)")
            if pacote then pcall(LoadAsset, pacote); o = P.safe(function() return StaticFindObject(caminho) end) end
        end
    end
    if P.valid(o) then cache[caminho] = o; return o end
    return nil
end

local function idDaAsa(ator)
    local cls = P.safe(function() return ator:GetClass():GetFullName() end)
    if type(cls) ~= "string" then return nil end
    return cls:match(PADRAO_CLASSE)
end

local function caminho(id, sub, nome) return string.format("/Game/Mods/%s/%s/%s.%s", id, sub, nome, nome) end

local function malhaPrincipal(ator)
    local m = P.safe(function() return ator:GetMainMesh() end)
    if P.valid(m) then return m end
    local classe = achar("/Script/Engine.SkeletalMeshComponent")
    local lista = P.valid(classe) and P.safe(function() return ator:GetComponentsByClass(classe) end) or nil
    if type(lista) == "table" then
        for _, c in ipairs(lista) do
            if P.valid(c) then return c end
        end
    end
    return nil
end

local function esconderBase(m)
    if BASICO then
        -- so esconde a malha; a animacao do jogo continua (o notify AS_JetPack_Start dispara o efeito de inicio)
        pcall(function() m:SetCollisionEnabled(0) end)
        pcall(function() m:SetGenerateOverlapEvents(false) end)
        pcall(function() m.VisibilityBasedAnimTickOption = 0 end)
        pcall(function() m:SetVisibility(false, false) end)
        pcall(function() m:SetHiddenInGame(true, false) end)
        return
    end
    pcall(function() m.bPauseAnims = true end)
    pcall(function() m.GlobalAnimRateScale = 0.0 end)
    pcall(function() m:SetCollisionEnabled(0) end)
    pcall(function() m:SetGenerateOverlapEvents(false) end)
    pcall(function() m:SetVisibility(false, false) end)
    pcall(function() m:SetHiddenInGame(true, false) end)
    pcall(function() m:SetComponentTickEnabled(false) end)
    pcall(function() m:Stop() end)
end

-- efeitos de voo que ja vem na asa base do jogo (rastro verde): remove todos os Niagara do ator antes de criar os nossos
-- componentes do ator por classe (o retorno vem como tabela ou como TArray, conforme o caso)
local function componentes(ator, caminhoClasse)
    local classe = achar(caminhoClasse)
    local out = {}
    if not (P.valid(classe) and P.valid(ator)) then return out end
    local r = P.safe(function() return ator:GetComponentsByClass(classe) end)
    if type(r) == "userdata" then
        local u = P.safe(function() return r:get() end)
        if u ~= nil then r = u end
    end
    if type(r) == "table" then
        for _, c in ipairs(r) do out[#out + 1] = P.safe(function() return c:get() end) or c end
    elseif r ~= nil then
        pcall(function() r:ForEach(function(_, v) out[#out + 1] = P.safe(function() return v:get() end) or v end) end)
    end
    return out
end

local function removerEfeitosBase(ator)
    local n = 0
    for _, comp in ipairs(componentes(ator, "/Script/Niagara.NiagaraComponent")) do
        if P.valid(comp) then
            local sis = P.safe(function() return comp:GetAsset():GetFullName() end) or "?"
            if not sis:find("/Game/Mods/PWE_", 1, true) then
                if pcall(function() comp:Deactivate(); comp:K2_DestroyComponent(comp) end) then n = n + 1; P.log("asas: efeito da asa base removido " .. sis) end
            end
        end
    end
    P.log("asas: efeitos da asa base removidos=" .. n)
end

-- visuais nossos que ja estejam na asa (montagem repetida no carregamento): destroi antes de montar
local function removerVisuaisAntigos(ator)
    local n = 0
    for _, comp in ipairs(componentes(ator, "/Script/Engine.SkeletalMeshComponent")) do
        local mesh = P.safe(function() return comp.SkeletalMeshAsset:GetFullName() end) or ""
        if mesh:find("SK_SCWD_SB01_DarkMecha", 1, true) then
            if matarComponente(comp, 'antigo') then n = n + 1 end
        end
    end
    if n > 0 then P.log("asas: visuais antigos removidos=" .. n) end
end

-- combustivel: a propriedade do proprio jogo na asa em uso (o jogo le dela para consumir e para desenhar o medidor)
local function aplicarCombustivel(ator, log)
    local atual = P.safe(function() return ator.JetpackFuelItemId:ToString() end)
    local cons = P.num(P.safe(function() return ator.JetpackFuelConsumptionPerSecond end))
    -- combustivel comum do jogo (WingGlider_Fuel), consumo 10x o da asa vanilla (5.0/s e boost 10.0/s -> 50/100)
    if atual ~= "WingGlider_Fuel" or not cons or math.abs(cons - 50.0) > 0.01 then
        pcall(function() ator.JetpackFuelItemId = FName("WingGlider_Fuel") end)
        pcall(function() ator.JetpackFuelConsumptionPerSecond = 50.0 end)
        pcall(function() ator.JetpackBoostFuelConsumptionPerSecond = 100.0 end)
        if log then
            local depois = P.safe(function() return ator.JetpackFuelItemId:ToString() end)
            P.log("asas: combustivel da asa " .. tostring(atual) .. " -> " .. tostring(depois))
        end
    end
end

local function pose(rec, q)
    -- q: 0 = guardada, 1 = aberta
    if not P.valid(rec.visual) then return end
    if rec.q ~= nil and math.abs(rec.q - q) < 0.002 then return end
    rec.q = q
    local t = q * q * (3 - 2 * q)
    local esc = ESCALA_GUARDADA + (ESCALA_ABERTA - ESCALA_GUARDADA) * t
    local x = POS_GUARDADA.X + (POS_ABERTA.X - POS_GUARDADA.X) * t
    local y = POS_GUARDADA.Y + (POS_ABERTA.Y - POS_GUARDADA.Y) * t - FOLGA_TRANSICAO * math.sin(math.pi * t) + (rec.dy or 0.0)
    local z = POS_GUARDADA.Z + (POS_ABERTA.Z - POS_GUARDADA.Z) * t
    pcall(function() rec.visual:SetRelativeScale3D({ X = esc, Y = esc, Z = esc }) end)
    pcall(function() rec.visual:K2_SetRelativeLocation({ X = x, Y = y, Z = z }, false, {}, false) end)
end

local function tocar(rec, nome, laco)
    local anim = achar(caminho(rec.id, "Animation/Wing", ANIM[nome]))
    if not anim then
        if not rec['semanim' .. nome] then rec['semanim' .. nome] = true; P.log('asas: animacao nao encontrada: ' .. nome) end
        return false
    end
    rec.ultimaAnim = nome
    local ok, err = pcall(function()
        rec.visual:SetAnimationMode(1)
        rec.visual.bPauseAnims = false
        rec.visual.GlobalAnimRateScale = 1.0
        rec.visual:SetComponentTickEnabled(true)
        rec.visual:PlayAnimation(anim, laco == true)
    end)
    if not ok then P.log('asas: PlayAnimation falhou: ' .. tostring(err)) end
    return ok
end

-- ---------------------------------------------------------------- efeitos de rastro (Niagara do pak da asa)
local function criarAncoras(rec)
    local classe = achar("/Script/Engine.SceneComponent")
    if not P.valid(classe) then return end
    rec.ancoras = {}
    for _, lado in ipairs({ -1.0, 1.0 }) do
        local a
        local ok = pcall(function()
            a = rec.ator:AddComponentByClass(classe, true, {
                Rotation = lado > 0 and ROT_E or ROT_D,
                Translation = { X = PONTA.X * lado, Y = PONTA.Y, Z = PONTA.Z },
                Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }, false)
            a:SetMobility(2)
            a:K2_AttachToComponent(rec.visual, FName("None"), 0, 0, 0, false)
            a:SetAbsolute(false, false, false)
        end)
        if ok and P.valid(a) then rec.ancoras[#rec.ancoras + 1] = a end
    end
end

local function gerarFx(alvo, sistema, pr)
    pr = pr or {}
    local lib = achar("/Script/Niagara.Default__NiagaraFunctionLibrary")
    if not (P.valid(lib) and P.valid(sistema) and P.valid(alvo)) then return nil end
    local c
    local ok = pcall(function()
        c = lib:SpawnSystemAttached(sistema, alvo, FName("None"), { X = 0.0, Y = 0.0, Z = 0.0 },
            { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, 0, true, false, 0, true)
        c:SetNiagaraVariableVec3("User.ParticleOffset", { X = 0.0, Y = 0.0, Z = 0.0 })
        c:SetNiagaraVariableFloat("User.Scale", pr.escala or 1.0)
        c:SetNiagaraVariableFloat("User.SmokeRate", pr.fumaca or 1.0)
        c:SetNiagaraVariableFloat("User.TrailLifeTime", pr.vida or 1.0)
        c:SetNiagaraVariableFloat("User.TrailRate", pr.taxa or 1.0)
        c:SetVisibility(true, false)
        c:Activate(true)
    end)
    if ok and P.valid(c) then return c end
    return nil
end

local function pararFx(lista, destruir)
    for _, c in ipairs(lista or {}) do
        if P.valid(c) then
            pcall(function() c:Deactivate() end)
            if destruir then matarComponente(c, 'fx') end
        end
    end
end

local function fxPar(rec, nome, pr)
    local sistema = achar(caminho(rec.id, "FX01", nome))
    if not sistema and not rec['semfx' .. nome] then rec['semfx' .. nome] = true; P.log('asas: efeito nao encontrado: ' .. nome) end
    if #(rec.ancoras or {}) == 0 and not rec.semAnc then rec.semAnc = true; P.log('asas: sem ancoras de efeito') end
    local lista = {}
    for _, anc in ipairs(rec.ancoras or {}) do
        local c = gerarFx(anc, sistema, pr)
        if c then lista[#lista + 1] = c end
    end
    return lista
end

-- o rastro do voo normal (TrailLoopX) tem sempre a cor certa; no boost usamos o mesmo efeito, mais intenso.
-- (o Continuum, usado antes no boost, tinha o raio longo com cor errada nas asas quentes)
local INTENSO = { escala = 1.35, fumaca = 2.5, vida = 1.7, taxa = 2.2 }
local function atualizarFx(rec, voando, boost)
    local chave = voando and (boost and "b" or "n") or false
    if rec.fxRastro ~= chave then
        rec.fxRastro = chave
        pararFx(rec.listaRastro, true); rec.listaRastro = {}
        if chave then rec.listaRastro = fxPar(rec, "NS_SB01_TrailLoopX", boost and INTENSO or nil) end
    end
    local imp = voando and boost
    if rec.fxBoost ~= imp then
        rec.fxBoost = imp
        if imp then
            local sist = achar(caminho(rec.id, "FX01", "NS_SB01_BoostTrailBurstX"))
            gerarFx(rec.visual, sist)           -- pulso unico: o Niagara se destroi sozinho
        end
    end
end

-- destroi um componente de qualquer jeito: esconde, solta, e tenta as duas formas de destruir (loga o erro)
function matarComponente(c, rotulo)
    if not P.valid(c) then return false end
    pcall(function() c:SetVisibility(false, true); c:SetHiddenInGame(true, true); c:SetComponentTickEnabled(false) end)
    local ok1, e1 = pcall(function() c:K2_DestroyComponent(c) end)
    local vivo = P.valid(c)
    if ok1 and not vivo then return true end
    local ok2, e2 = pcall(function() c:DestroyComponent() end)
    vivo = P.valid(c)
    if (ok2 or ok1) and not vivo then return true end
    pcall(function() c:K2_DetachFromComponent(0, 0, 0, false) end)
    pcall(function() c:SetSkeletalMeshAsset(nil) end)
    P.log("asas: destruir " .. tostring(rotulo) .. " falhou ok1=" .. tostring(ok1) .. " " .. tostring(e1) .. " ok2=" .. tostring(ok2) .. " " .. tostring(e2) .. " aindaValido=" .. tostring(P.valid(c)))
    return false
end

local function limpar(rec)
    pararFx(rec.listaRastro, true); pararFx(rec.listaBoost, true)
    for _, a in ipairs(rec.ancoras or {}) do
        if P.valid(a) then matarComponente(a, 'ancora') end
    end
    if P.valid(rec.visual) then matarComponente(rec.visual, 'visual') end
end

-- ---------------------------------------------------------------- estado de voo do dono da asa
local function pawnDaAsa(rec)
    local pawn = P.safe(function() return rec.ator:GetAttachParentActor() end)
    if P.valid(pawn) then return pawn, "anexo" end
    pawn = P.safe(function() return rec.ator:GetOwner() end)
    if P.valid(pawn) then return pawn, "dono" end
    local ctl = P.safe(function() return P.controle() end)
    pawn = P.valid(ctl) and P.safe(function() return ctl:GetPawn() end) or nil
    if P.valid(pawn) then return pawn, "controle" end
    return nil, "nenhum"
end

local function estadoDeVoo(rec)
    local pawn, via = pawnDaAsa(rec)
    if not rec.logPawn then rec.logPawn = true; P.log("asas: pawn via " .. via .. " = " .. tostring(pawn and P.safe(function() return pawn:GetFullName() end))) end
    if not pawn then return false, false end
    local mov = P.safe(function() return pawn:GetPalCharacterMovementComponent() end)
    if not P.valid(mov) then
        if not rec.logMov then rec.logMov = true; P.log("asas: sem movement component no pawn") end
        return false, false
    end
    local voo = P.safe(function() return mov:IsJetpackGliding() end)
    if voo ~= true and voo ~= 1 then return false, false end
    local imp = P.safe(function() return mov:IsRequestJetpackBoost() end)
    return true, (imp == true or imp == 1)
end

-- efeitos de voo do proprio jogo (rastro verde do jetpack) que ficam ativos na asa base escondida: desliga os que nao sao nossos

local function passo(rec, agora)
    local voando, boost = estadoDeVoo(rec)
    local s, dt = rec.estado, agora - rec.t0
    if voando ~= rec.vLog or boost ~= rec.bLog then rec.vLog, rec.bLog = voando, boost; P.log('asas: voo=' .. tostring(voando) .. ' boost=' .. tostring(boost) .. ' estado=' .. s) end
    if P.valid(rec.base) then
        pcall(function() rec.base:SetVisibility(false, false); rec.base:SetHiddenInGame(true, false) end)
    end
    if (agora - (rec.calar or 0)) > 0.4 then rec.calar = agora; pcall(aplicarCombustivel, rec.ator, false) end
    if BASICO then
        -- sem transicao: pose guardada no chao, pose aberta em voo (troca instantanea), sem boost proprio
        if voando and s ~= "aberta" then
            rec.estado = "aberta"; rec.t0 = agora; tocar(rec, "cruise", true); pose(rec, 1)
        elseif (not voando) and s ~= "guardada" then
            rec.estado = "guardada"; rec.t0 = agora; tocar(rec, "folded", true); pose(rec, 0)
        end
        return
    end
    if voando then
        if s == "guardada" or s == "fechando" then
            rec.estado = "abrindo"; rec.t0 = agora; tocar(rec, "deploy", false)
        elseif s == "abrindo" and dt >= DUR.deploy then
            rec.estado = "aberta"; rec.t0 = agora; tocar(rec, "cruise", true)
        elseif s == "aberta" and boost then
            rec.estado = "boost_in"; rec.t0 = agora; tocar(rec, "boost_in", false)
        elseif s == "boost_in" and not boost then
            rec.estado = "boost_out"; rec.t0 = agora; tocar(rec, "boost_out", false)
        elseif s == "boost_in" and dt >= DUR.boost_in then
            rec.estado = "boost"; rec.t0 = agora; tocar(rec, "boost_loop", true)
        elseif s == "boost" and not boost then
            rec.estado = "boost_out"; rec.t0 = agora; tocar(rec, "boost_out", false)
        elseif s == "boost_out" and boost then
            rec.estado = "boost_in"; rec.t0 = agora; tocar(rec, "boost_in", false)
        elseif s == "boost_out" and dt >= DUR.boost_out then
            rec.estado = "aberta"; rec.t0 = agora; tocar(rec, "cruise", true)
        end
    else
        if s ~= "guardada" and s ~= "fechando" then
            rec.estado = "fechando"; rec.t0 = agora; tocar(rec, "fold", false)
        elseif s == "fechando" and dt >= DUR.fold then
            rec.estado = "guardada"; rec.t0 = agora; tocar(rec, "folded", true)
        end
    end
    local q
    s, dt = rec.estado, agora - rec.t0
    if s == "guardada" then q = 0
    elseif s == "abrindo" then q = math.min(1, dt / DUR.deploy)
    elseif s == "fechando" then q = 1 - math.min(1, dt / DUR.fold)
    else q = 1 end
    pose(rec, q)
    atualizarFx(rec, voando, boost and voando)
end

local function loop0()
    local agora = os.clock()
    local n = 0
    for chave, rec in pairs(ativas) do
        if not P.valid(rec.ator) or not P.valid(rec.visual) then
            pcall(limpar, rec); ativas[chave] = nil
        else
            n = n + 1
            local ok, e = pcall(passo, rec, agora)
            if not ok then
                rec.erros = (rec.erros or 0) + 1
                if rec.erros == 1 then P.log("asas: erro no passo: " .. tostring(e)) end
            end
        end
    end
    if n == 0 then rodando = false; return true end
    return false
end

local function loop()
    local t0 = os.clock()
    local r = loop0()
    if P.perfAdd then P.perfAdd("asas.loop", (os.clock() - t0) * 1000) end
    return r
end

local function iniciarLoop()
    if rodando then return end
    rodando = true
    if type(LoopInGameThreadWithDelay) == "function" then
        LoopInGameThreadWithDelay(TICK_MS, loop)
    else
        LoopAsync(TICK_MS, function() local ok, r = pcall(loop); return (not ok) or r end)
    end
end

-- ---------------------------------------------------------------- montagem do visual no ator
local function montar(ator, id)
    removerVisuaisAntigos(ator)
    local malha = achar(caminho(id, "Visual", "SK_SCWD_SB01_DarkMecha"))
    local mat = achar(caminho(id, "Visual", "MI_DarkMechaDragon_Extra"))
    local base = malhaPrincipal(ator)
    local classe = achar("/Script/Engine.SkeletalMeshComponent")
    if not (malha and P.valid(base) and P.valid(classe)) then
        return false, string.format("assets/base malha=%s mat=%s base=%s classe=%s", tostring(malha ~= nil), tostring(mat ~= nil), tostring(P.valid(base)), tostring(P.valid(classe)))
    end
    local visual
    local ok, e = pcall(function()
        visual = ator:AddComponentByClass(classe, true, {
            Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 },
            Translation = POS_GUARDADA,
            Scale3D = { X = ESCALA_GUARDADA, Y = ESCALA_GUARDADA, Z = ESCALA_GUARDADA } }, false)
        visual:SetMobility(2)
        if visual:K2_AttachToComponent(base, FName("None"), 0, 0, 0, false) == false then error("anexar falhou") end
        visual:SetAbsolute(false, false, false)
        visual:SetCollisionEnabled(0)
        visual:SetGenerateOverlapEvents(false)
        visual:SetCastShadow(true)
        visual:SetSkeletalMeshAsset(malha)
        if mat then
            local n = tonumber(visual:GetNumMaterials()) or 0
            for i = 0, n - 1 do visual:SetMaterial(i, mat) end
        end
        visual:SetAnimationMode(1)
    end)
    if not ok or not P.valid(visual) then
        if P.valid(visual) then matarComponente(visual, 'visual') end
        return false, tostring(e)
    end
    esconderBase(base)
    if not BASICO then removerEfeitosBase(ator) end
    aplicarCombustivel(ator, true)
    local rec = { ator = ator, base = base, id = id, visual = visual, estado = "guardada", t0 = os.clock() }
    if not tostring(id):find("azuremecha", 1, true) then rec.dy = NOVAS_DY
        -- evita sumico momentaneo: limites de culling maiores e animacao sempre atualizada
        pcall(function() visual.BoundsScale = 6.0 end)
        pcall(function() visual.VisibilityBasedAnimTickOption = 0 end)
        pcall(function() visual:SetCullDistance(0.0) end)
        pcall(function() visual.bComponentUseFixedSkelBounds = false end)
    end
    if not BASICO then criarAncoras(rec) end
    tocar(rec, "folded", true)
    pose(rec, 0)
    pcall(function() visual:SetVisibility(true, false); visual:SetHiddenInGame(false, false) end)
    ativas[P.safe(function() return ator:GetFullName() end) or tostring(ator)] = rec
    iniciarLoop()
    P.log("asas: visual montado id=" .. id)
    return true
end


-- malhas nossas orfas (montagem repetida): varre uma vez e destroi as que nao sao o visual de um registro vivo
local function limparOrfas(motivo)
    local lista = P.safe(function() return FindAllOf("SkeletalMeshComponent") end)
    P.log("asas: varredura tipo=" .. type(lista) .. " n=" .. tostring(type(lista) == "table" and #lista or "?"))
    if type(lista) ~= "table" then return end
    local vivos = {}
    for _, r in pairs(ativas) do if P.valid(r.visual) then vivos[P.safe(function() return r.visual:GetFullName() end) or ""] = true end end
    local n, total = 0, 0
    for _, c in ipairs(lista) do
        if P.valid(c) then
            local nome = P.safe(function() return c:GetFullName() end) or ""
            if nome:find("BP_PWE", 1, true) then
                local mesh = P.safe(function() return c:GetSkeletalMeshAsset():GetFullName() end)
                    or P.safe(function() return c.SkeletalMeshAsset:GetFullName() end)
                    or P.safe(function() return c.SkeletalMesh:GetFullName() end) or "?"
                total = total + 1
                local nossa = mesh:find("SK_SCWD_SB01_DarkMecha", 1, true) or vivos[nome]
                P.log("asas: malha " .. nome:match("[^%.]+$") .. " mesh=" .. mesh .. (vivos[nome] and " (viva)" or (nossa and " (ORFA)" or " (base)")))
                if nossa and not vivos[nome] then
                    if matarComponente(c, 'orfa') then n = n + 1 end
                end
            end
        end
    end
    P.log("asas: varredura de orfas (" .. tostring(motivo) .. ") malhas=" .. total .. " destruidas=" .. n)
end

local desistiu = {}
local function tentar(ator, n, viaEquip)
    if not P.valid(ator) then return end
    local id = idDaAsa(ator)
    if not id then return end
    local chave = P.safe(function() return ator:GetFullName() end) or tostring(ator)
    if ativas[chave] then return end
    -- freio: depois de desistir de uma asa, nao tenta de novo por 60 s (cada tentativa carrega assets e trava o jogo)
    if desistiu[id] and os.clock() - desistiu[id] < 60 then return end
    local ok, motivo = montar(ator, id)
    if ok then
        ExecuteWithDelay(1500, function() pcall(limparOrfas, 'montagem') end)
        local novo = ativas[chave]
        if novo then
            novo.equipado = viaEquip == true
            local pawn = P.safe(function() return ator:GetAttachParentActor():GetFullName() end)
            for ch, outro in pairs(ativas) do
                if ch ~= chave and pawn and P.safe(function() return outro.ator:GetAttachParentActor():GetFullName() end) == pawn then
                    -- duas asas no mesmo personagem: fica a que veio do equipar (ou a mais nova)
                    local descartar = (outro.equipado and not novo.equipado) and chave or ch
                    local rec = ativas[descartar]
                    pcall(limpar, rec); ativas[descartar] = nil
                    if descartar == chave then novo = nil end
                    P.log("asas: asa duplicada descartada")
                end
            end
        end
        return
    end
    if n < MAX_TENTATIVAS then
        ExecuteWithDelay(400, function() tentar(ator, n + 1, viaEquip) end)
    else
        desistiu[id] = os.clock()
        P.log("asas: desisti de " .. id .. " (" .. tostring(motivo) .. ")")
    end
end

pcall(NotifyOnNewObject, "/Script/Pal.PalGliderObject", function(ator)
    ExecuteWithDelay(300, function() tentar(ator, 1) end)
end)
pcall(RegisterHook, "/Script/Pal.PalGliderObject:OnEquipJetpack", function() end, function(ctx)
    local ator = ctx:get()
    ExecuteWithDelay(100, function() tentar(ator, 1, true) end)
end)

-- medidor de combustivel na tela (WBP_JetPackGauge): mostra Dog Coin (icone e quantidade) com asa nossa equipada
local COMBUSTIVEL = "WingGlider_Fuel"
local CAMINHO_MEDIDOR = "/Game/Pal/Blueprint/UI/UserInterface/InGame/JetPack/WBP_JetPackGauge.WBP_JetPackGauge_C"
local medidorOcupado, medidorGancho, metodoContagem = false, false, nil
local METODOS_CONTAGEM = { "GetItemCountByStaticId", "CountItemNumByStaticId", "GetItemNum", "CountItemNum", "GetItemCount", "TryGetItemNum" }

local function temAsaAtiva()
    for _, rec in pairs(ativas) do if P.valid(rec.ator) then return true end end
    return false
end

local function saldoDogCoinReal()
    local pc = P.controle()
    if not P.valid(pc) then return nil end
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end) or nil
    if not P.valid(inv) then inv = P.safe(function() return pc.PlayerState:GetInventoryData() end) end
    if not P.valid(inv) then return nil end
    for _, m in ipairs(metodoContagem and { metodoContagem } or METODOS_CONTAGEM) do
        local ok, v = pcall(function() return inv[m](inv, FName(COMBUSTIVEL)) end)
        v = ok and P.num(type(v) == "userdata" and P.safe(function() return v:get() end) or v) or nil
        if v and v >= 0 then
            if not metodoContagem then metodoContagem = m; P.log("asas: Dog Coin contado por " .. m) end
            return math.floor(v)
        end
    end
    return nil
end

local saldoCache, saldoT = nil, 0
local function saldoDogCoin()
    local agora = os.clock()
    if saldoCache and agora - saldoT < 0.5 then return saldoCache end
    local v = saldoDogCoinReal()
    if v then saldoCache, saldoT = v, agora end
    return v
end
local logsMedidor = 0
local medidorIcone, iconeGanchado = setmetatable({}, { __mode = "k" }), false
-- o jogo refaz o icone (Setup com a moeda padrao) a cada quadro: troca o argumento quando o icone e o do medidor de voo
function ganchoIcone(icone)
    if iconeGanchado then return end
    local cam = P.safe(function() return icone:GetClass():GetFullName() end)
    if not cam then return end
    cam = cam:gsub("^%S+%s+", "")
    iconeGanchado = true
    local ok, e = pcall(RegisterHook, cam .. ":Setup", function(ctx, item)
        if not temAsaAtiva() or medidorOcupado then return end
        local dono = P.safe(function() return ctx:get():GetFullName() end) or ""
        if not dono:find("WBP_JetPackGauge", 1, true) then return end
        pcall(function() item:set(FName(COMBUSTIVEL)) end)
    end)
    P.log("asas: gancho do icone " .. cam .. " ok=" .. tostring(ok) .. " " .. tostring(ok and "" or e))
end
local function ajustarMedidor(medidor, origem)
    if medidorOcupado or not P.valid(medidor) or not temAsaAtiva() then return end
    medidorOcupado = true
    local ok, e = pcall(function()
        medidor:SetFuelItemName(FName(COMBUSTIVEL))
        local icone = P.safe(function() return medidor.WBP_PalCommonItemIcon end)
        if icone and P.valid(icone) then
            ganchoIcone(icone)
            if not medidorIcone[medidor] then medidorIcone[medidor] = true; icone:Setup(FName(COMBUSTIVEL)) end
        end
        local n = saldoDogCoin()
        if n then
            medidor:SetRemainFuelCount(math.min(n, 1000))
            -- o jogo manda sempre 0 (conta o combustivel padrao); com o ultimo valor igual a 0 a chamada dele nao mexe no texto
            medidor.LastFuelCount = 0
        end
        -- o medidor nativo acha que o combustivel padrao acabou: some com o aviso de "zerado" e as animacoes dele
        for _, nome in ipairs({ "Anm_Low", "Anm_Default" }) do
            local anim = P.safe(function() return medidor[nome] end)
            if anim and P.valid(anim) then pcall(function() medidor:StopAnimation(anim) end) end
        end
        if n and n > 0 then
            local aviso = P.safe(function() return medidor.Image_Caution end)
            if aviso and P.valid(aviso) then pcall(function() aviso:SetRenderOpacity(0.0); aviso:SetVisibility(1) end) end
            if icone and P.valid(icone) then pcall(function() icone:SetRenderOpacity(1.0) end) end
        end
        if logsMedidor < 4 and origem ~= 'loop' or logsMedidor < 1 then
            logsMedidor = logsMedidor + 1
            P.log("asas: medidor ajustado (" .. tostring(origem) .. ") saldo=" .. tostring(n) .. " icone=" .. tostring(icone ~= nil))
        end
    end)
    if not ok and logsMedidor < 8 then logsMedidor = logsMedidor + 1; P.log("asas: medidor erro " .. tostring(e)) end
    medidorOcupado = false
end

-- chamado pelo loop de voo: acha o medidor vivo e corrige (cobre o caso do gancho nao disparar)
local medidorCache, buscaMedidor = nil, 0
function ajustarMedidorVoo()
    local agora = os.clock()
    if not (medidorCache and P.valid(medidorCache)) and agora >= buscaMedidor then
        buscaMedidor = agora + 0.5
        medidorCache = P.safe(function() return FindFirstOf("WBP_JetPackGauge_C") end)
    end
    if medidorCache and P.valid(medidorCache) then ajustarMedidor(medidorCache, "loop") end
end

local logsGancho = {}
local function logGancho(t) local k = t:match("^%S+"); logsGancho[k] = (logsGancho[k] or 0) + 1; if logsGancho[k] <= 4 then P.log("asas: gancho " .. t) end end
-- neste UE4SS o primeiro callback roda DEPOIS do corpo da funcao do jogo: corrige o que ela acabou de escrever, no mesmo quadro
local function ganchoMedidor()
    if medidorGancho then return end
    local ok1 = pcall(RegisterHook, CAMINHO_MEDIDOR .. ":SetFuelItemName", function(ctx, nome)
        if medidorOcupado or not temAsaAtiva() then return end
        local m = P.safe(function() return ctx:get() end)
        if not (m and P.valid(m)) then return end
        local atual = P.safe(function() return nome:get():ToString() end)
        if atual == COMBUSTIVEL then return end
        medidorOcupado = true
        local ok, e = pcall(function()
            m:SetFuelItemName(FName(COMBUSTIVEL))
            local icone = P.safe(function() return m.WBP_PalCommonItemIcon end)
            if icone and P.valid(icone) then icone:Setup(FName(COMBUSTIVEL)) end
        end)
        medidorOcupado = false
        logGancho("nome " .. tostring(atual) .. " -> DogCoin ok=" .. tostring(ok) .. " " .. tostring(ok and "" or e))
    end)
    local ok2 = pcall(RegisterHook, CAMINHO_MEDIDOR .. ":SetRemainFuelCount", function(ctx, qtd)
        if medidorOcupado or not temAsaAtiva() then return end
        local m = P.safe(function() return ctx:get() end)
        if not (m and P.valid(m)) then return end
        medidorOcupado = true
        local ok, e = pcall(function()
            local n = saldoDogCoin()
            if n then m:SetRemainFuelCount(math.min(n, 1000)) end
            pcall(function() m:SetFuelItemName(FName(COMBUSTIVEL)) end)
            local ic = P.safe(function() return m.WBP_PalCommonItemIcon end)
            if ic and P.valid(ic) then
                local oki, ei = pcall(function() ic:Setup(FName(COMBUSTIVEL)) end)
                logGancho("icone-setup ok=" .. tostring(oki) .. " " .. tostring(oki and "" or ei))
            else
                logGancho("icone-setup sem widget")
            end
            for _, nome in ipairs({ "Anm_Low", "Anm_Default" }) do
                local anim = P.safe(function() return m[nome] end)
                if anim and P.valid(anim) then pcall(function() m:StopAnimation(anim) end) end
            end
            local aviso = P.safe(function() return m.Image_Caution end)
            if aviso and P.valid(aviso) then pcall(function() aviso:SetRenderOpacity(0.0); aviso:SetVisibility(1) end) end
        end)
        medidorOcupado = false
        logGancho("qtd corrigida ok=" .. tostring(ok) .. " " .. tostring(ok and "" or e))
    end)
    if ok1 and ok2 then medidorGancho = true; P.log("asas: ganchos do medidor instalados") end
end

-- icone do medidor: o jogo chama Setup com o combustivel padrao; depois do corpo dele, repomos Dog Coin
local iconeGancho = false
local function ganchoIconeBase()
    if iconeGancho then return end
    local ok = pcall(RegisterHook, "/Game/Pal/Blueprint/UI/Thumbnails/Item/Base/WBP_PalItemIconBase.WBP_PalItemIconBase_C:Setup", function(ctx, item)
        if medidorOcupado or not temAsaAtiva() then return end
        local ic = P.safe(function() return ctx:get() end)
        if not (ic and P.valid(ic)) then return end
        local dono = P.safe(function() return ic:GetFullName() end) or ""
        if not dono:find("WBP_JetPackGauge", 1, true) then return end
        local atual = P.safe(function() return item:get():ToString() end)
        if atual == COMBUSTIVEL then return end
        medidorOcupado = true
        pcall(function() ic:Setup(FName(COMBUSTIVEL)) end)
        medidorOcupado = false
        logGancho("icone " .. tostring(atual) .. " -> DogCoin")
    end)
    if ok then iconeGancho = true; P.log("asas: gancho do icone (base) instalado") end
end

local function tentarGancho(n)
    ganchoMedidor()
    ganchoIconeBase()
    if not (medidorGancho and iconeGancho) and n < 60 then ExecuteWithDelay(3000, function() tentarGancho(n + 1) end) end
end
tentarGancho(1)

-- asas ja existentes (carregar o jogo/mundo com a asa equipada): varre de tempos em tempos ate achar
-- FindAllOf custava ~80 ms a cada 3 s (engasgo): varre so nos ~45 s apos carregar o mundo, depois 1x/30 s (asas novas ja entram pelo NotifyOnNewObject)
local ticksVarrer = 0
local function varrer()
    ticksVarrer = ticksVarrer + 1
    if ticksVarrer > 15 and ticksVarrer % 40 ~= 0 then return end     -- depois da carga: 1x/2 min (FindAllOf ~60 ms)
    local lista = P.safe(function() return FindAllOf("PalGliderObject") end)
    if type(lista) == "table" then for _, a in ipairs(lista) do tentar(a, 1) end end
end
pcall(LoopInGameThreadWithDelay, 3000, function() varrer() end)

P.aoNovoMundo(function()
    ticksVarrer = 0
    for chave, rec in pairs(ativas) do ativas[chave] = nil end
end)
P.log("asas: modulo carregado")
