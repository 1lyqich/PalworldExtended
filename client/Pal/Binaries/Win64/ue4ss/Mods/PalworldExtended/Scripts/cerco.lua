-- Cercos tematicos. O tier (1 a 13) vem do SEU nivel, como os baus. De tempos em tempos (10 a 30 min) a base e atacada:
--   tier 1-2: 1 invasao de soldados; tier 3: soldados + invasao dos chefes;
--   tier 4+: um TEMA sorteado (soldados, ninjas ou um elemento) com 3 invasoes seguidas: preparacao, reforcada
--   (predadores / soldados de grau maior) e a dos chefes (dupla com status de raid). Cada invasao tem seu premio.
-- Por dentro: os grupos sao linhas proprias do DT_PalInvader (ids 241+, logo depois das do jogo; peso 0). O mod arma o grupo da etapa (peso
-- alto, nivel = seu nivel, maximo 200), chama a invasao e passa para a proxima quando ela acaba. Fora do cerco, as
-- invasoes do proprio jogo usam a etapa 1 de um tema do seu tier e viram cerco tambem. Dados: dados_mundo.lua.
local P = PWE
local M = P.M
if not (M and M.cerco and M.cerco.tiers) then return end
local CF = M.cerco.config or {}
local function sortear()
    local a, b = CF.intervaloMinimo or 10, CF.intervaloMaximo or 30
    if b < a then a, b = b, a end
    return math.random(a * 60, b * 60)
end
local TIERS = M.cerco.tiers
local GRUPOS = M.cerco.grupos or {}
local DT_INV = "/Game/Pal/DataTable/Invader/DT_PalInvader.DT_PalInvader"
local DT_PRECO = "/Game/Pal/DataTable/Invader/DT_PalInvaderCancelCost.DT_PalInvaderCancelCost"
local PESO = 10000.0
local SLOTS = { "A", "B", "C", "D", "E" }

local nossas = {}                                   -- id da linha -> grupo
for nome, g in pairs(GRUPOS) do for _, id in ipairs(g.linhas) do nossas[id] = nome end end

P.cerco = {
    ativo = false, etapa = "", seg = 0, prox = sortear(), calma = 0,
    tier = nil, grupo = nil, nivel = nil, msg = "waiting",
}
local S = P.cerco
-- cliente de servidor dedicado: a invasao roda no servidor (autoritativo); aqui so lemos o estado que ele publica (servcmd.lua)
local function remoto() return P.servcmd ~= nil and P.servcmd.clienteRemoto() end
local function aoServidor(cmd)
    -- so o dono do servidor: amigo remoto nao inicia/cancela osada nem paga clemencia
    if P.servcmd and P.servcmd.souDono and not P.servcmd.souDono() then P.aviso(P.T("Only the host can do that"), 4,false,{kind="siege",phase="error"}); return true end
    if P.servcmd and P.servcmd.enviar(cmd) then P.aviso(P.T("Sent to the server"), 4,false,{kind="siege",phase="request"}); return true end
    if remoto() then P.aviso(P.T("Only the server can do that"), 4,false,{kind="siege",phase="error"}); return true end
    return false
end
local logouSemBase = false
local ctx = nil
local preparado = false
local etapaSeg, viuInimigo, vazioSeg, esperaSeg = 0, false, 0, 0
local retryForca, nLogVivos = 0, 0
local incs, incT = {}, -100
P.aoTrocar(incs)
local avisado = {}
local AVISO_MIN = 5
local function limiteEtapa() return (CF.limiteEtapaMin or 5) * 60 end        -- tempo maximo de cada onda

local function chat(msg)
    P.aviso(msg, 8,false,{kind="siege",phase="active"})
    local u = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local pc = P.controle()
    local w = pc and P.safe(function() return pc:GetWorld() end)
    if P.valid(u) and w then pcall(function() u:SendSystemToPlayerChat(w, P.T(msg), {}) end) end
end

local function linhas(fn)
    local dt = P.safe(function() return StaticFindObject(DT_INV) end)
    if not P.valid(dt) then return false end
    return pcall(function()
        dt:ForEachRow(function(nome, row)
            local id = P.safe(function() return nome:ToString() end) or tostring(nome)
            pcall(fn, id, row)
        end)
    end)
end

-- uma vez por sessao: mais atacantes nas invasoes do jogo e negociador mais caro
local function preparar()
    if preparado then return end
    preparado = true
    local mult, n = CF.multAtacantes or 1, 0
    -- UMA varredura so da tabela (antes eram duas, e a tabela tem ~20 mil linhas): multiplica os atacantes das invasoes do
    -- jogo e zera o peso delas (so os grupos tematicos do mod ficam)
    linhas(function(id, row)
        if nossas[id] then return end
        if mult ~= 1 then
            for _, s in ipairs(SLOTS) do
                local q = P.num(P.safe(function() return row["Number_" .. s] end))
                if q and q > 0 then pcall(function() row["Number_" .. s] = math.max(1, math.floor(q * mult)) end) end
            end
            n = n + 1
        end
        pcall(function() row.Weight = 0.0 end)
    end)
    local pm, np = CF.precoNegociador or 1, 0
    if pm > 1 then
        local dt = P.safe(function() return StaticFindObject(DT_PRECO) end)
        if P.valid(dt) then
            pcall(function()
                dt:ForEachRow(function(_, row)
                    local m = P.num(P.safe(function() return row.Money end))
                    if m and m > 0 then pcall(function() row.Money = math.floor(m * pm) end); np = np + 1 end
                end)
            end)
        end
    end
    P.log(string.format("cerco: %d grupos do jogo com x%s atacantes, negociador x%s (%d linhas)", n, tostring(mult), tostring(pm), np))
end

-- premios das invasoes comuns do jogo (Invader_Group_*): seguem o SEU nivel (dados_invasao.lua, gerado pelo launcher)
local okI, DI = pcall(require, "dados_invasao")
if not okI or type(DI) ~= "table" or type(DI.tiers) ~= "table" then DI = nil end
local DT_PREMIO = "/Game/Pal/DataTable/Invader/DT_PalInvaderReward.DT_PalInvaderReward"
local tierPremio = nil
local premioMax = 10                                       -- slots gravados na ultima vez (a 1a vez limpa os 10)
local function premiosInvasao(Pl)
    if not DI then return end
    local t = #DI.limites
    for i, lim in ipairs(DI.limites) do if Pl <= lim then t = i; break end end
    local mm = P.maestria and P.maestria.mult("invasao") or 1             -- maestria Siege Master
    local chave = t .. ":" .. mm
    if chave == tierPremio then return end
    local dt = P.safe(function() return StaticFindObject(DT_PREMIO) end)
    if not P.valid(dt) then return end
    local itens, n = DI.tiers[t], 0
    if not itens then return end
    -- valores calculados UMA vez (antes: 10 FName + 40 closures por linha, ~1 s por troca de tier); so grava os slots
    -- que tem item agora ou tinham na gravacao anterior (o resto ja esta vazio)
    local usar = math.max(#itens, premioMax)
    if usar > 10 then usar = 10 end
    local nomes, taxas, mins, maxs = {}, {}, {}, {}
    for i = 1, usar do
        local it = itens[i]
        nomes[i] = FName(it and it[1] or "None")
        taxas[i] = it and 100.0 or 0.0
        mins[i] = it and math.max(1, math.floor(it[2] * mm + 0.5)) or 0
        maxs[i] = it and math.max(1, math.floor(it[3] * mm + 0.5)) or 0
    end
    pcall(function()
        dt:ForEachRow(function(nome, row)
            local id = P.safe(function() return nome:ToString() end) or tostring(nome)
            if not id:find("^Invader_Group_") then return end
            for i = 1, usar do
                pcall(function() row["ItemId" .. i] = nomes[i] end)
                pcall(function() row["Rate" .. i] = taxas[i] end)
                pcall(function() row["min" .. i] = mins[i] end)
                pcall(function() row["Max" .. i] = maxs[i] end)
            end
            n = n + 1
        end)
    end)
    premioMax = #itens
    tierPremio = chave
    P.log(string.format("cerco: premios das invasoes no tier %d (seu nivel %d, %d grupos, maestria x%.2f)", t, Pl, n, mm))
end

local premioCerco                                        -- definida depois de tierDe
local function armar(grupo, nivel)
    local alvo = grupo and GRUPOS[grupo]
    local nb = alvo and #alvo.chefes or 0
    local armadas, maxOnda = 0, 0
    S.offG, S.offV = nil, nil
    linhas(function(id, row)
        local g = nossas[id]
        if not g then return end
        local escolhido = (g == grupo)
        pcall(function() row.Weight = escolhido and PESO or 0.0 end)
        -- o jogo nasce os invasores no grau da invasao + WaveLevelOffset (o LevelMin/Max da linha nao vale).
        -- Usa o ultimo grau visto; o aviso do negociador corrige se mudar (sem negociador nao ha aviso)
        local off = (escolhido and nivel) and (nivel - (P.cfg.cercoGrau or 66)) or 0
        pcall(function() row.WaveLevelOffset = off end)
        if escolhido then
            S.offG, S.offV = grupo, off
            armadas = armadas + 1
            local wv = P.num(P.safe(function() return row.Wave end))
            if wv and wv > maxOnda then maxOnda = wv end
            for i, s in ipairs(SLOTS) do
                local q = P.num(P.safe(function() return row["Number_" .. s] end))
                if q and q > 0 then
                    local lv = (i <= nb) and nivel or math.max(1, nivel - 3)
                    pcall(function() row["LevelMin_" .. s] = lv end)
                    pcall(function() row["LevelMax_" .. s] = lv end)
                end
            end
        end
    end)
    if grupo and nivel and armadas > 0 and premioCerco then premioCerco(grupo, nivel) end
    if grupo then S.ondasN = math.max(1, maxOnda); if CF.ondasNativas == false then S.ondasN = 1 end end
    return armadas
end

-- Depois de trocar de mundo sem reiniciar, FindFirstOf pode devolver o gerente do mundo ANTERIOR (ainda na memoria): a invasao ia para
-- um gerente morto e nenhum inimigo nascia. Escolhe o objeto cujo mundo e o mesmo do jogador.
local function doMundo(classe, mundo)
    local primeiro, n, achou = nil, 0, nil
    for _, o in ipairs(P.safe(function() return FindAllOf(classe) end) or {}) do
        if P.valid(o) then
            n = n + 1
            primeiro = primeiro or o
            if not achou and P.valid(mundo) then
                local w = P.safe(function() return o:GetWorld() end)
                if P.valid(w) and P.safe(function() return w:GetFullName() == mundo:GetFullName() end) == true then achou = o end
            end
        end
    end
    return achou or primeiro, n, achou ~= nil
end
local function contexto()
    local _, eu = P.jogadorIP()
    local mundo = eu and P.safe(function() return eu:GetWorld() end)
    local mgr, nMgr, mgrOk = doMundo("PalInvaderManager", mundo)
    local bcm, nBcm, bcmOk = doMundo("PalBaseCampManager", mundo)
    if not (P.valid(mgr) and P.valid(bcm)) then return nil, "raid system not found" end
    P.log(string.format("cerco: contexto: %d gerentes de invasao (do mundo do jogador: %s), %d gerentes de base (%s)", nMgr, tostring(mgrOk), nBcm, tostring(bcmOk)))
    local loc = eu and P.safe(function() return eu:K2_GetActorLocation() end)
    if not loc then return nil, "player not found" end
    -- sem nenhuma base no mundo, perguntar a base mais proxima derruba o jogo: confere antes
    -- (no servidor dedicado o FindAllOf as vezes nao lista o modelo da base: procura tambem nos campos do PalBaseCampManager)
    local bases = P.safe(function() return FindAllOf("PalBaseCampModel") end)
    if not bases or next(bases) == nil then
        bases = nil
        for _, campo in ipairs({ "BaseCampModels", "BaseCampModelMap", "BaseCampModelList" }) do
            local c = P.safe(function() return bcm[campo] end)
            if c ~= nil then
                local achados = {}
                pcall(function() for i = 1, #c do local o = c[i]; if o ~= nil then achados[#achados + 1] = o end end end)
                if #achados == 0 then pcall(function() c:ForEach(function(_, o) if o ~= nil then achados[#achados + 1] = o end end) end) end
                if #achados > 0 then bases = achados; break end
            end
        end
        if not bases then
            if not logouSemBase then
                logouSemBase = true
                local props = {}
                pcall(function()
                    local cls = bcm:GetClass()
                    while cls and cls:IsValid() and cls:GetFName():ToString() ~= "Object" do
                        cls:ForEachProperty(function(pr) props[#props + 1] = P.safe(function() return pr:GetFName():ToString() end) or "?" end)
                        cls = P.safe(function() return cls:GetSuperStruct() end)
                    end
                end)
                P.log("cerco: nenhum PalBaseCampModel no FindAllOf; campos do PalBaseCampManager: " .. table.concat(props, ","))
            end
            return nil, "you have no base yet (place a Palbox)"
        end
    end
    local camp = P.safe(function() return bcm:GetNearestBaseCamp(loc) end)
    local id = camp and P.safe(function() return camp:GetId() end)
    if not id then return nil, "stay inside your base" end
    local tr = P.safe(function() return camp:GetTransform() end)
    local t = tr and P.safe(function() return tr.Translation end)
    local cx, cy, jx, jy = t and P.num(t.X), t and P.num(t.Y), P.num(loc.X), P.num(loc.Y)
    if cx and jx then
        P.log(string.format("cerco: Palbox em %.0f,%.0f; jogador a %.0f m; base %s", cx, cy, math.sqrt((jx - cx) ^ 2 + (jy - cy) ^ 2) / 100, tostring(P.safe(function() return id.A end))))
    end
    return { mgr = mgr, campId = id, camp = camp }
end

local declarou, tentativas = false, 0                  -- o jogo avisou (BroadcastInvaderDeclaration) que a invasao comecou?
function P.cercoCampA() return ctx and ctx.campId and P.safe(function() return ctx.campId.A end) end
local ajustarNivel                                      -- definida mais abaixo

-- Invasao SEM a busca de caminho do jogo. Com piso na base a busca do observador (PalInvaderBaseCampObserver) falha e nenhuma
-- invasao nasce. Aqui: bUseFindPaths=false nos BPs do incidente (os invasores nascem num ponto de partida e vao direto para a base)
-- e um PalInvaderInfo "sem primeira onda" entregue ao gerente: o proprio jogo abre o incidente, conta as ondas e grava os horarios.
-- (O Lua nao consegue gravar FDateTime; um PalInvaderInfo sem onda iniciada nao e dado como "tempo esgotado".)
local BASE_BP = "/Game/Pal/Blueprint/Incident/Invader/"
local function semCaminho()
    for _, nome in ipairs({ "BP_PalIncidentInvaderEnemy", "BP_PalIncidentInvaderVisitorNPC" }) do
        local path = BASE_BP .. nome .. ".Default__" .. nome .. "_C"
        local cdo = P.safe(function() return StaticFindObject(path) end)
        if not P.valid(cdo) then P.safe(function() LoadAsset(BASE_BP .. nome) end); cdo = P.safe(function() return StaticFindObject(path) end) end
        if P.valid(cdo) then pcall(function() cdo.bUseFindPaths = false end) end
    end
end
local infoForcado, infoAnterior = nil, nil
local function mesmoObjeto(a, b)
    if not (P.valid(a) and P.valid(b)) then return false end
    return P.safe(function() return a:GetFullName() == b:GetFullName() end) == true
end
local function forcar(onda0)
    if not (ctx and P.valid(ctx.mgr) and ctx.campId) then return false end
    semCaminho()
    local icls = P.safe(function() return StaticFindObject("/Script/Pal.PalInvaderInfo") end)
    if not icls then return false end
    local w = P.safe(function() return ctx.mgr:GetWorld() end)
    if not P.valid(w) then local pc = P.controle(); w = pc and P.safe(function() return pc:GetWorld() end) end
    if not P.valid(w) then P.log("cerco: forcar: mundo nao achado"); return false end
    -- PalInvaderInfo e um ACTOR (Info -> Actor): so SpawnActor o poe num nivel; criado de outro jeito GetWorld() volta nulo e o jogo cai ao jogador morrer
    local info = P.safe(function() return w:SpawnActor(icls, { X = 0, Y = 0, Z = 0 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
    if not P.valid(info) then P.log("cerco: forcar: SpawnActor do PalInvaderInfo falhou"); return false end
    P.log("cerco: InvaderInfo criado no mundo (mundo " .. tostring(P.valid(P.safe(function() return info:GetWorld() end))) .. ")")
    pcall(function() for _, k in ipairs({ "A", "B", "C", "D" }) do info.BaseCampId[k] = ctx.campId[k] end end)
    pcall(function() info.CurrentWave = onda0 or 0; info.WaveMax = S.ondasN or 1; info.InvadeGrade = P.cfg.cercoGrau or 66; info.bIsFirstWaveStarted = false end)
    if not P.valid(infoAnterior) then infoAnterior = P.safe(function() return ctx.mgr.InvaderInfo end) end
    if not pcall(function() ctx.mgr.InvaderInfo = info end) then return false end
    infoForcado = info
    S.onda = onda0 or 0
    S.forcado = true
    if ajustarNivel then pcall(ajustarNivel, ctx.mgr) end
    return true
end
-- a cada batida do cerco: o gerente precisa continuar apontando para o InvaderInfo (o jogo fechava ao jogador morrer durante a invasao)
local function vigiar()
    if not (S.forcado and ctx and P.valid(ctx.mgr) and P.valid(infoForcado)) then return end
    local wm = P.num(P.safe(function() return infoForcado.WaveMax end))
    local alvoWm = S.ondasN or 1
    if wm and wm ~= alvoWm then
        pcall(function() infoForcado.WaveMax = alvoWm end)
        if (S.logWm or 0) < 4 then S.logWm = (S.logWm or 0) + 1; P.log(string.format("cerco: o jogo mudou WaveMax para %s (onda %s); gravado %d de novo", tostring(wm), tostring(P.num(P.safe(function() return infoForcado.CurrentWave end))), alvoWm)) end
    end
    local atual = P.safe(function() return ctx.mgr.InvaderInfo end)
    if not mesmoObjeto(atual, infoForcado) then
        pcall(function() ctx.mgr.InvaderInfo = infoForcado end)
        P.log("cerco: o gerente largou o InvaderInfo; apontado de novo")
    end
end
local function limparObservador()
    pcall(function()
        ctx.mgr.Observers:ForEach(function(k, v)
            local o = v:get()
            if P.valid(o) and P.safe(function() return o.TargetBaseCampID.A end) == ctx.campId.A then
                o.bIsCoolTime = false; o.bIsInvading = false; o.bIsInvaderPathSearching = false
            end
        end)
    end)
end
local function disparar()
    if not (ctx and P.valid(ctx.mgr)) then return false end
    declarou, tentativas = false, 0
    S.forcado = false
    limparObservador()
    if forcar() then declarou = true; P.log("cerco: invasao criada direto no gerente do jogo (sem busca de caminho)"); return true end
    P.log("cerco: disparando para a base " .. tostring(P.safe(function() return ctx.campId.A end)) .. " (StartInvaderMarchForBaseCamp)")
    if pcall(function() ctx.mgr:StartInvaderMarchForBaseCamp(ctx.campId) end) then return true end
    if pcall(function() ctx.mgr:StartInvaderMarchAll() end) then return true end
    return pcall(function() ctx.mgr:StartInvaderMarchRandom() end)
end

-- invasores vivos: o GetAliveInvaderNum do jogo nao cai quando eles morrem; conta os pals da invasao um a um (registrados ao nascer)
local invasores = {}
local function registrarInvasor(ip)
    local k = P.safe(function() return ip:GetFullName() end)
    if k then invasores[k] = ip end
end

-- Painel na tela (hud.lua): onda atual e tempo restante. A invasao criada sem a busca de caminho nao recebe do jogo os horarios da onda,
-- entao o temporizador/contagem do jogo nao aparecem; este painel mostra o mesmo com os dados do proprio mod.
local function milhar(n)
    local s = tostring(math.floor(n or 0))
    local r = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r:gsub("^,", ""))
end
local function mmss(s)
    s = math.max(0, math.floor(s or 0))
    return string.format("%d:%02d", s // 60, s % 60)
end
function P.cercoPainel()
    if remoto() then
        local e = P.servcmd.estadoSrv()
        if e and type(e.painel) == "string" and e.painel ~= "" then
            local t = {}
            for p in e.painel:gmatch("[^|]+") do t[#t + 1] = p end
            if #t > 0 then
                if e.aviso=="1" then return t,{kind="siege",phase="warning"} end
                return t,{kind="siege",phase="active"}
            end
        end
        return nil
    end
    local av = P.cercoAviso and P.cercoAviso()
    if av then
        return { P.TF("Siege incoming  -  %s", mmss(av.falta)), P.T("F10 > World: Start now"), P.TF("or Pay for clemency (%s gold)", milhar(av.custo)) }, {kind="siege",phase="warning"}
    end
    if not (S.ativo and S.forcado) then return nil end
    local total = S.etapas and #S.etapas or 1
    local i = S.i or 1
    local tema = S.tema and P.T(S.tema.nome) or P.T("Siege")
    local nO = S.ondasN or 1
    local cab = P.TF("%s  -  Invasion %d/%d", tema, i, total)
    if S.etapa == "luta" then
        return { cab, P.TF("Wave %d/%d  -  %s left", math.max(1, S.onda or 1), nO, mmss(limiteEtapa() - etapaSeg)), P.TF("%d enemies", S.vivosN or 0) }
    elseif S.etapa == "intervalo" then
        return { cab, P.TF("Wave %d/%d in %s", (S.proxOnda or 2), nO, mmss(esperaSeg)), P.T("get ready") }
    elseif S.etapa == "espera" then
        return { cab, P.TF("starts in %s", mmss(esperaSeg)), P.T("get ready") }
    end
    return nil
end

local ultimaVarredura, passoVarredura = 0, 0
local function vivos()
    if S.forcado then
        passoVarredura = passoVarredura + 1
        if passoVarredura % 2 == 0 then return ultimaVarredura end      -- a varredura custa ~90 ms: uma a cada 4 s
        -- varre os personagens do mundo: atacantes do cerco = CharacterID SIEGE*_ (o registro ao nascer perdia a maioria)
        local n = 0
        for _, a in ipairs(P.safe(function() return FindAllOf("PalCharacter") end) or {}) do
            if P.valid(a) then
                local ip = P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter end)
                local id = P.valid(ip) and P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
                if type(id) == "string" and id:find("^SIEGE") and P.safe(function() return ip:IsDead() end) ~= true then n = n + 1 end
            end
        end
        ultimaVarredura = n
        return n
    end
    local n = 0
    for k, ip in pairs(invasores) do
        if P.valid(ip) and P.safe(function() return ip:IsDead() end) ~= true then n = n + 1 else invasores[k] = nil end
    end
    return n
end

local function tierDe(Pl)
    local t = nil
    for i, x in ipairs(TIERS) do if Pl >= x.min then t = i end end
    return t or 1
end
function P.defenseTier() return tierDe(P.nivelJogador() or 1) end
local function nivelDo(t, Pl)
    return math.max(1, math.min(t.max or 200, Pl + (t.bonus or 0)))
end
-- premio do cerco: 2^tier de cada item (tier 1 = 2 ... tier 13 = 8192), o tier vem do nivel do INIMIGO; x maestria Siege Master
local premioAtual = nil
function premioCerco(grupo, nivel)
    local alvo = GRUPOS[grupo]
    local PR = M.cerco.premio
    if not (alvo and PR) then return end
    local ids = alvo.boss and PR.chefe or PR.comum
    if not ids or #ids == 0 then return end
    local rt = tierDe(nivel)
    local mm = P.maestria and P.maestria.mult("invasao") or 1
    local q = math.floor(2 ^ rt * mm + 0.5)
    premioAtual = { grupo = grupo, nivel = nivel }
    local dt = P.safe(function() return StaticFindObject(DT_PREMIO) end)
    if not P.valid(dt) then return end
    pcall(function()
        dt:ForEachRow(function(nome, row)
            local id = P.safe(function() return nome:ToString() end) or tostring(nome)
            if id ~= grupo then return end
            for i = 1, 10 do
                local it = ids[i]
                local lim = (it == "Money") and 999999999 or 999999
                local base = (it == "Money") and (500 * 2 ^ rt) or (2 ^ rt)          -- ouro: 1.000 no tier 1, dobrando por tier
                local v = math.max(1, math.min(lim, math.floor(base * mm + 0.5)))
                pcall(function() row["ItemId" .. i] = FName(it or "None") end)
                pcall(function() row["Rate" .. i] = it and 100.0 or 0.0 end)
                pcall(function() row["min" .. i] = it and v or 0 end)
                pcall(function() row["Max" .. i] = it and v or 0 end)
            end
        end)
    end)
    P.log(string.format("cerco: premio de %s = %d de cada item (tier de premio %d pelo nivel %d, maestria x%.2f)", grupo, q, rt, nivel, mm))
end
-- aviso de 5 minutos antes da invasao: comecar agora ou pagar clemencia (como o negociador do jogo)
local function custoClemencia()
    local t = tierDe(P.nivelJogador() or 1)
    return math.max(500, math.floor((CF.clemenciaBase or 6.25) * 2 ^ t))   -- 500 ate o tier 6, dobrando por tier: ~51.000 no tier 13
end
function P.cercoAviso()
    if remoto() then
        local e = P.servcmd.estadoSrv()
        if e and e.aviso == "1" then return { falta = tonumber(e.falta) or 0, custo = tonumber(e.custo) or 0 } end
        return nil
    end
    if S.ativo or P.cfg.cerco == false or (S.calma or 0) > 0 then return nil end
    local falta = (S.prox or 0) - (S.seg or 0)
    if falta > AVISO_MIN * 60 or falta <= 0 then return nil end
    return { falta = falta, custo = custoClemencia() }
end
function P.cercoJa()
    if aoServidor("cerco ja") then return end
    P.noJogo(function()
        if not P.cercoAviso() then P.aviso("No siege is approaching", 4,false,{kind="siege",phase="error"}); return end
        S.seg = S.prox                                    -- o proximo batimento do cerco comeca a invasao
        chat("[SIEGE] You called them: the attackers are coming now!")
    end)
end
function P.cercoClemencia()
    if aoServidor("cerco clemencia") then return end
    P.noJogo(function()
        local av = P.cercoAviso()
        if not av then P.aviso("No siege is approaching", 4,false,{kind="siege",phase="error"}); return end
        if not (P.itemContar and P.itemTirar) then P.aviso("Clemency is not available right now", 5,false,{kind="siege",phase="error"}); return end
        local tem = (P.itemContar({ Money = true }) or {}).Money or 0
        if tem < av.custo then P.aviso(string.format("Not enough gold: clemency costs %s", milhar(av.custo)), 6,false,{kind="siege",phase="error"}); return end
        if not P.itemTirar("Money", av.custo) then P.aviso("The payment failed", 5,false,{kind="siege",phase="error"}); return end
        S.seg, S.prox, avisado = 0, sortear(), {}
        chat(string.format("[SIEGE] The attackers took %s gold and withdrew. Next siege in about %d minutes.", milhar(av.custo), math.floor(S.prox / 60)))
        P.log("cerco: clemencia paga: " .. av.custo)
    end)
end

local function sortearTema(ti)
    local temas = (TIERS[ti] or {}).temas or {}
    if #temas == 0 then return nil end
    return temas[math.random(#temas)]
end

-- nivel de cada invasor (o jogo usa o grau da invasao, que fica bem abaixo): chefes = nivel do tier, o resto -3
local vistosNivel = 0
function P.cercoNivelInvasor(especie, nat, ip)
    if not S.ativo then return nil end
    if ip then registrarInvasor(ip) end
    if vistosNivel < 6 then
        vistosNivel = vistosNivel + 1
        local st = ""
        if ip then
            local function v(m) return P.num(P.safe(function() return ip[m](ip) end)) end
            local mx = P.num(P.safe(function() return ip:GetMaxHP().Value end))
            st = string.format(" | ataque %s, defesa %s, vida %s", tostring(v("GetShotAttack")), tostring(v("GetDefense")), mx and tostring(math.floor(mx / 1000)) or "?")
        end
        P.log(string.format("cerco: invasor %s nasceu no nivel %s (esperado %s)%s", tostring(especie), tostring(nat), tostring(S.nivelEsperado), st))
    end
    do return nil end
    local Pl = P.nivelJogador()
    if not Pl then return nil end
    local lv = nivelDo(TIERS[S.tier or tierDe(Pl)] or TIERS[1], Pl)
    if especie:find("^SIEGE_") then return lv end
    return math.max(1, lv - 3)
end

-- fora do cerco: a invasao natural do jogo ja sai com a etapa 1 de um tema do seu tier
S.ocioso = nil
local function armarOcioso()
    local Pl = P.nivelJogador()
    if not Pl or S.ativo then return end
    local ti = tierDe(Pl)
    local tema = sortearTema(ti)
    if not tema then return end
    S.ocioso = { tier = ti, tema = tema }
    armar(tema.etapas[1], nivelDo(TIERS[ti], Pl))
    return true
end

-- o jogo, ao limpar o campo, nasce a mesma invasao de novo (proxima "onda" dele); ao fechar a etapa o incidente e encerrado
local function encerrarIncidentes()
    for _, inc in ipairs(P.safe(function() return FindAllOf("PalInvaderIncidentBase") end) or {}) do
        if P.valid(inc) then
            if not pcall(function() inc:EndInvadeByTimelimit() end) then pcall(function() inc:Finish() end) end
        end
    end
end

local function terminar(msg)
    S.skipDefenseUntil=os.time()+120
    S.ativo, S.etapa, S.grupo = false, "", nil
    S.calma = (CF.calmaMin or 0) * 60
    S.seg, S.prox = 0, sortear()
    P.log(string.format("cerco: fim (%s); proximo em %d min", tostring(msg), math.floor(S.prox / 60)))
    avisado = {}
    S.msg = msg
    if msg then chat(msg) end
    if not armarOcioso() then armar(nil) end               -- armarOcioso ja reescreve todos os pesos; so limpa se nao armou nada
end

local function iniciarOnda(n)
    etapaSeg, viuInimigo, vazioSeg, retryForca = 0, false, 0, 0
    S.etapa = "luta"
    incT = -100
    for k in pairs(invasores) do invasores[k] = nil end
    S.onda = n - 1
    limparObservador()
    local info = infoForcado
    if P.valid(info) and ctx and P.valid(ctx.mgr) then
        pcall(function() info.CurrentWave = n - 1; info.WaveMax = S.ondasN or 1; info.bIsFirstWaveStarted = false end)
        pcall(function() ctx.mgr.InvaderInfo = info end)
        P.log(string.format("cerco: onda %d/%d: mesmo InvaderInfo, CurrentWave=%d", n, S.ondasN or 1, n - 1))
    elseif not forcar(n - 1) then
        terminar("[SIEGE] The attackers could not march.")
    end
end
local function novaEtapa(nome)
    S.etapa = nome
    etapaSeg, viuInimigo, vazioSeg = 0, false, 0
    retryForca = 0
    S.onda = 0
    incT = -100
    for k in pairs(invasores) do invasores[k] = nil end
end

-- arma a etapa i do tema e chama (depois de esperaSeg)
local function prepararEtapa(i, espera)
    local g = S.etapas and S.etapas[i]
    if not g then terminar("Siege ended."); return end
    local Pl = P.nivelJogador() or 1
    local t = TIERS[S.tier] or TIERS[1]
    S.i, S.grupo, S.nivel = i, g, nivelDo(t, Pl)
    S.nivelEsperado, vistosNivel = S.nivel, 0
    if armar(g, S.nivel) == 0 then
        P.log("cerco: nenhuma linha do grupo " .. g .. " na tabela (PalworldExtended_Content carregado?)")
        terminar("[SIEGE] The attackers did not come (siege data missing).")
        return
    end
    local boss = GRUPOS[g] and GRUPOS[g].boss
    novaEtapa("espera")
    esperaSeg = espera or 0
    local total = #S.etapas
    if boss then
        chat(string.format("[SIEGE] %s - invasion %d/%d: the warlords are coming (level %d)!", P.T(S.tema.nome), i, total, S.nivel))
    elseif i > 1 then
        chat(string.format("[SIEGE] %s - invasion %d/%d: reinforcements arriving (level %d)!", P.T(S.tema.nome), i, total, S.nivel))
    end
end
local function chamarChefes() prepararEtapa(#(S.etapas or {}), CF.esperaChefesSeg or 10) end

local function iniciar(soChefes)
    if S.ativo then P.aviso("A siege is already in progress", 4,false,{kind="siege",phase="error"}); return end
    if remoto() then
        S.msg = "server side"
        P.log("cerco: cliente de servidor - a invasao e iniciada no servidor")
        return
    end
    local c, erro = contexto()
    if not c then P.aviso(P.TF("Siege: %s", P.T(erro)), 6,false,{kind="siege",phase="error"}); S.msg = erro; P.log("cerco: nao comecou (" .. tostring(erro) .. ")"); return end
    ctx = c
    preparar()
    local Pl = P.nivelJogador() or 1
    S.ativo, S.seg = true, 0
    S.defenseCancelled=false
    avisado = {}
    S.tier = tierDe(Pl)
    S.tema = sortearTema(S.tier)
    if not S.tema then terminar("The siege could not start (no data)."); return end
    S.etapas = S.tema.etapas
    P.log(string.format("cerco: tier %d, tema %s, %d invasoes", S.tier, S.tema.nome, #S.etapas))
    if soChefes then
        chamarChefes()
        return
    end
    prepararEtapa(1, 0)
    chat(string.format("[SIEGE] Tier %d - %s: attackers marching on your base!", S.tier, P.T(S.tema.nome)))
end

local function cancelar()
    S.defenseCancelled=true
    for _, inc in ipairs(P.safe(function() return FindAllOf("PalInvaderIncidentBase") end) or {}) do
        if P.valid(inc) then
            if not pcall(function() inc:EndInvadeByTimelimit() end) then pcall(function() inc:Finish() end) end
        end
    end
    terminar("[SIEGE] Siege cancelled.")
end

function P.cercoChamar() if aoServidor("cerco start") then return end P.noJogo(function() iniciar(false) end) end
function P.cercoChefes() if aoServidor("cerco boss") then return end P.noJogo(function() iniciar(true) end) end
function P.cercoCancelar() if aoServidor("cerco cancel") then return end P.noJogo(cancelar) end

-- o jogo avisa o fim da invasao (as vezes um aviso falso logo no comeco: por isso o tempo minimo)
local function fimDeEtapa()
    if not S.ativo or S.etapa ~= "luta" or not viuInimigo then return end
    if not S.forcado and etapaSeg < (CF.minimoEtapaSeg or 45) then return end      -- o aviso falso do jogo so existe no fluxo dele
    if S.forcado then encerrarIncidentes() end
    local k, nO = math.max(1, S.onda or 1), S.ondasN or 1
    P.log(string.format("cerco: invasao %s/%s, onda %d/%d limpa em %d s", tostring(S.i), tostring(S.etapas and #S.etapas), k, nO, math.floor(etapaSeg)))
    if S.forcado and k < nO then                           -- ainda ha ondas NESTA invasao: mesma invasao, so a proxima onda
        S.etapa, S.proxOnda = "intervalo", k + 1
        esperaSeg = CF.intervaloOndaSeg or 8
        chat(string.format("[SIEGE] Wave %d/%d cleared! Wave %d is coming in %d s.", k, nO, k + 1, esperaSeg))
        return
    end
    if S.i and S.etapas and S.i < #S.etapas then
        prepararEtapa(S.i + 1, CF.esperaChefesSeg or 10)
    else
        if not S.defenseCancelled and P.maestria and P.maestria.defenseVictory then
            pcall(P.maestria.defenseVictory,ctx,S.tier)
        end
        terminar(string.format("[SIEGE] Victory! %s defeated (tier %d). The rewards are at your base.", S.tema and P.T(S.tema.nome) or P.T("Siege"), S.tier or 1))
    end
end
-- invasao mandada pelo proprio jogo: ja e a etapa 1 de um tema (armarOcioso); segue o cerco dali
local function adotar()
    if S.ativo or P.cfg.cerco == false then return end
    if remoto() then return end
    local c = contexto()
    if not c then return end
    ctx = c
    preparar()
    S.ativo, S.seg = true, 0
    avisado = {}
    local o = S.ocioso or { tier = tierDe(P.nivelJogador() or 1) }
    S.defenseCancelled=false
    S.tier, S.tema = o.tier, o.tema or sortearTema(o.tier)
    if not S.tema then S.ativo = false; return end
    S.etapas, S.i, S.grupo = S.tema.etapas, 1, S.tema.etapas[1]
    novaEtapa("luta")
    P.log("cerco: invasao do jogo adotada (" .. S.tema.nome .. ")")
    chat(string.format("[SIEGE] Tier %d - %s: your base is under attack!", S.tier, S.tema.nome))
end
-- nivel: o jogo ignora o LevelMin/Max da linha e usa o grau da invasao (ex.: 66). No aviso da invasao (antes das
-- ondas) le o grau e poe a diferenca no WaveLevelOffset das linhas armadas, para nascerem ja no nivel certo.
function ajustarNivel(mgr)
    if not (S.ativo and S.grupo) then return end
    local info = P.safe(function() return mgr:GetInvaderInfo() end)
    local grau = info and P.num(P.safe(function() return info.InvadeGrade end))
    if not grau then P.log("cerco: grau da invasao nao lido"); return end
    local Pl = P.nivelJogador() or 1
    local alvo = nivelDo(TIERS[S.tier] or TIERS[1], Pl)
    local off, n = alvo - grau, 0
    local jaGravado = (S.offG == S.grupo and S.offV == off)
    if not jaGravado then
        linhas(function(id, row)
            if nossas[id] == S.grupo then
                pcall(function() row.WaveLevelOffset = off end)
                n = n + 1
            end
        end)
        S.offG, S.offV = S.grupo, off
    end
    S.nivelEsperado = alvo
    vistosNivel = 0
    if P.cfg.cercoGrau ~= grau then P.cfg.cercoGrau = grau; pcall(P.salvarCfg) end
    P.log(string.format("cerco: grau %d -> nivel %d (offset %+d, %s)", grau, alvo, off, jaGravado and "ja gravado" or (n .. " linhas")))
end
pcall(RegisterHook, "/Script/Pal.PalInvaderManager:BroadcastInvaderDeclaration", function(self)
    local mgr = P.safe(function() return self:get() end)
    declarou = true
    if mgr then pcall(ajustarNivel, mgr) end
end)

pcall(RegisterHook, "/Script/Pal.PalInvaderManager:OnStartWave", function(self, info, n)
    P.log("cerco: [jogo] OnStartWave onda " .. tostring(P.safe(function() return n:get() end)))
end)

pcall(RegisterHook, "/Script/Pal.PalInvaderManager:OnStartWave", function()
    if not S.ativo then P.noJogo(adotar) end
end)

pcall(RegisterHook, "/Script/Pal.PalInvaderManager:BroadcastInvaderEnd", function()
    if S.ativo and not S.forcado then P.noJogo(fimDeEtapa) end
end)

-- a cada 2 s (8 batidas)
local nivelVisto = nil
local limparPend = false
function P.maestriaNivelMudou(id)                       -- subiu de nivel em Siege Master: regrava os premios
    if id == "invasao" and nivelVisto then premiosInvasao(nivelVisto) end
    if id == "invasao" and premioAtual and premioCerco then premioCerco(premioAtual.grupo, premioAtual.nivel) end
end
-- XP de Siege Master: uma vez por invasao (a etapa 2+ de um tema do mod nao conta de novo)
local ultimaInvasaoXp = -1000
-- so conta se houve luta: pagar o negociador cancela a invasao (BroadcastInvaderCancel) e nao da XP
local invasaoCancelada = false
pcall(RegisterHook, "/Script/Pal.PalInvaderManager:BroadcastInvaderDeclaration", function() invasaoCancelada = false end)
pcall(RegisterHook, "/Script/Pal.PalInvaderManager:BroadcastInvaderCancel", function() invasaoCancelada = true; if S.ativo and not S.forcado then S.defenseCancelled=true end end)
pcall(RegisterHook, "/Script/Pal.PalInvaderManager:BroadcastInvaderEnd", function()
    if invasaoCancelada then return end
    if S.ativo and (S.i or 1) > 1 then return end
    if os.clock() - ultimaInvasaoXp < 120 then return end
    ultimaInvasaoXp = os.clock()
    if P.maestria then
        local c = ctx
        P.noJogo(function()
            local uid = (c and P.maestria.uidPerto) and P.maestria.uidPerto(c) or nil   -- quem esta na base invadida
            P.maestria.xp("invasao", nil, "invasao vencida", uid)
        end)
    end
end)
-- mundo trocado: esquece premios, cerco em andamento e tema armado; o mundo novo recalcula tudo
P.aoNovoMundo(function()
    S.skipDefenseUntil=nil
    tierPremio, premioAtual, nivelVisto = nil, nil, nil
    ctx = nil                                                  -- (preparado fica: os atacantes x4 sao gravados uma vez por sessao)
    limparPend = true                                          -- (antes: armar(nil) aqui = ~800 ms; o cercoTick arma o grupo ocioso logo depois)
    S.ativo, S.etapa, S.grupo, S.i, S.etapas, S.ocioso = false, "", nil, nil, nil, nil
    S.forcado, infoForcado = false, nil
    for k in pairs(invasores) do invasores[k] = nil end
    S.seg, S.calma, S.prox, S.msg = 0, 0, sortear(), "waiting"
    avisado = {}
    P.log("cerco: estado zerado (mundo trocado)")
end)
-- TESTE: invasao que persegue o jogador longe da base. Enquanto o jogador esta a mais de 60 m do Palbox invadido, a cada ~4 s o odio dos
-- invasores contra ele e zerado (mesma API de odio do Last Guardian), entao eles seguem para a base. Perto da base tudo volta ao normal.
-- Liga/desliga: P.cfg.cercoAlvoBase (F10 > World, so no modo teste). Log: "cerco: vigia".
local DIST_LONGE = 6000                                  -- 60 m em cm
local vigiaN, vigiaLogN = 0, 0
local function vigiaOdio()
    if P.cfg.cercoAlvoBase == false then return end
    if not (ctx and P.valid(ctx.camp)) then return end
    local _, eu = P.jogadorIP()
    local jl = eu and P.safe(function() return eu:K2_GetActorLocation() end)
    local tr = P.safe(function() return ctx.camp:GetTransform() end)
    local t = tr and P.safe(function() return tr.Translation end)
    local cx, cy = t and P.num(t.X), t and P.num(t.Y)
    local jx, jy = jl and P.num(jl.X), jl and P.num(jl.Y)
    if not (cx and jx) then return end
    local d = math.sqrt((jx - cx) ^ 2 + (jy - cy) ^ 2)
    if d <= DIST_LONGE then return end
    vigiaN = vigiaN + 1
    if vigiaN % 2 ~= 0 then return end
    local n = 0
    for _, a in ipairs(P.safe(function() return FindAllOf("PalCharacter") end) or {}) do
        if P.valid(a) and a ~= eu then
            local ip = P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter end)
            if P.valid(ip) and P.safe(function() return ip.SaveParameter.IsPlayer end) ~= true then
                local id = P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
                local inv = type(id) == "string" and id:find("^SIEGE") ~= nil
                if not inv and not S.forcado then
                    local k = P.safe(function() return ip:GetFullName() end)
                    inv = k ~= nil and invasores[k] ~= nil
                end
                if inv and P.safe(function() return ip:IsDead() end) ~= true then
                    local c = P.safe(function() return a:GetController() end) or P.safe(function() return a.Controller end)
                    local h = P.valid(c) and P.safe(function() return c:GetHateSystem() end)
                    if P.valid(h) and pcall(function() h:ChangeHate(eu, -100000.0) end) then n = n + 1 end
                end
            end
        end
    end
    if n > 0 and vigiaLogN < 40 then
        vigiaLogN = vigiaLogN + 1
        P.log(string.format("cerco: vigia: jogador a %.0f m do Palbox; odio de %d invasores zerado", d / 100, n))
    end
end

function P.cercoTick(b)
    if b % 8 ~= 0 then return end
    if remoto() then
        local e = P.servcmd.estadoSrv()
        if e then S.msg = e.msg or S.msg; S.ativo = false end
        return
    end
    local dt = 2
    local PlA = P.nivelJogador()
    if PlA and PlA ~= nivelVisto then                    -- atacantes e premios das invasoes do jogo no seu nivel
        nivelVisto = PlA
        preparar()
        premiosInvasao(PlA)
        if armarOcioso() then limparPend = false end
    end
    if limparPend and PlA and PlA == nivelVisto and not S.ativo then limparPend = false; pcall(armar, nil) end
    if nivelVisto and b % 120 == 0 then premiosInvasao(nivelVisto) end     -- a maestria pode ter mudado (so regrava se mudou)
    if not S.ativo then
        if P.cfg.cerco == false then S.msg = "automatic sieges off"; return end
        if S.calma > 0 then S.calma = math.max(0, S.calma - dt); S.msg = "calm after the siege"; return end
        S.seg = S.seg + dt
        local falta = S.prox - S.seg
        S.msg = string.format("next siege in %d min", math.ceil(falta / 60))
        for _, m in ipairs({ AVISO_MIN, 1 }) do
            if m > 0 and falta <= m * 60 and not avisado[m] then
                avisado[m] = true
                chat(string.format("[SIEGE] Attackers spotted near your base: siege in %d minute%s. F10 > World: Start now or Pay for clemency.", m, m > 1 and "s" or ""))
            end
        end
        if falta <= 0 then
            S.seg = 0
            iniciar(false)
            if not S.ativo then S.prox = 3 * 60 end          -- nao deu (sem base?): tenta de novo em 3 min
        end
        return
    end
    etapaSeg = etapaSeg + dt
    if S.etapa == "espera" then
        esperaSeg = esperaSeg - dt
        if esperaSeg <= 0 then
            novaEtapa("luta")
            if disparar() then P.log("cerco: invasao " .. tostring(S.i) .. " disparada (" .. tostring(S.grupo) .. ")")
            else terminar("[SIEGE] The attackers could not march.") end
        end
        return
    end
    if S.etapa == "intervalo" then
        esperaSeg = esperaSeg - dt
        S.msg = string.format("wave %d in %d s", S.proxOnda or 2, math.max(0, math.floor(esperaSeg)))
        if esperaSeg <= 0 then iniciarOnda(S.proxOnda or 2) end
        return
    end
    if S.etapa == "luta" and not declarou and tentativas < 2 and etapaSeg >= 30 * (tentativas + 1) then
        -- o jogo aceitou a chamada mas nao abriu a invasao: tenta de outro jeito (antes ficava 8 min esperando ninguem)
        tentativas = tentativas + 1
        local nome = tentativas == 1 and "StartInvaderMarchAll" or "StartInvaderMarchRandom"
        local ok = ctx and P.valid(ctx.mgr) and pcall(function() ctx.mgr[nome](ctx.mgr) end)
        P.log(string.format("cerco: o jogo nao declarou a invasao em %d s; tentativa %d com %s -> %s", math.floor(etapaSeg), tentativas, nome, tostring(ok)))
    end
    vigiar()
    if S.etapa == "luta" then pcall(vigiaOdio) end
    if S.forcado and P.valid(infoForcado) then          -- o jogo comecou uma onda (a 1a ou a que pedimos): vale a partir daqui
        local cw = P.num(P.safe(function() return infoForcado.CurrentWave end))
        if cw and cw > (S.onda or 0) then
            P.log(string.format("cerco: onda %d/%d comecou (CurrentWave=%d, esperado %d)", cw, S.ondasN or 1, cw, (S.onda or 0) + 1))
            if cw > 1 or viuInimigo then etapaSeg, viuInimigo, vazioSeg = 0, false, 0 end
            S.onda = cw
            if cw > 1 then chat(string.format("[SIEGE] Wave %d/%d!", cw, S.ondasN or 1)) end
        end
    end
    local v = vivos()
    if v ~= S.vivosN and nLogVivos < 400 then
        nLogVivos = nLogVivos + 1
        P.log(string.format("cerco: onda %s/%s: %d inimigos vivos (antes %s)", tostring(S.i), tostring(S.etapas and #S.etapas), v, tostring(S.vivosN)))
    end
    S.vivosN = v
    if v >= (S.forcado and 1 or 2) then                  -- no fluxo do jogo o negociador chega sozinho (1 corpo nao conta); no proprio nao ha negociador
        if not viuInimigo then chat(string.format("[SIEGE] They are here: %d enemies!", v)) end
        viuInimigo, vazioSeg = true, 0
    elseif viuInimigo and v == 0 then
        vazioSeg = vazioSeg + dt
    end
    -- a onda nao apareceu (o gerente nao abriu o incidente): cria o InvaderInfo de novo, sem incidente aberto para nao duplicar
    if S.forcado and not viuInimigo and retryForca < 2 and etapaSeg >= ((S.onda or 0) >= 1 and 12 or 25) * (retryForca + 1) then
        retryForca = retryForca + 1
        local n = 0
        for _, inc in ipairs(P.safe(function() return FindAllOf("PalInvaderIncidentBase") end) or {}) do if P.valid(inc) then n = n + 1 end end
        P.log(string.format("cerco: onda %s sem inimigos apos %d s (incidentes abertos: %d); tentativa %d", tostring(S.i), math.floor(etapaSeg), n, retryForca))
        if n == 0 then limparObservador(); forcar(S.onda or 0) end
    end
    S.msg = string.format("invasion %d/%d: %d enemies alive", S.i or 1, S.etapas and #S.etapas or 1, v)
    if viuInimigo and vazioSeg >= (S.forcado and 4 or CF.campoLimpoSeg or 20) then fimDeEtapa(); return end
    if not viuInimigo and etapaSeg >= (S.forcado and 90 or CF.desistirSeg or 480) then
        terminar("[SIEGE] The attackers never arrived. Leave free space around the Palbox.")
    end
    if etapaSeg >= limiteEtapa() then
        if S.forcado then encerrarIncidentes() end
        terminar("[SIEGE] Siege ended (time limit).")
    end
end

P.log(string.format("cerco: %d tiers, %d grupos, a cada %d-%d min (primeiro em %d min)", #TIERS, (function() local n = 0; for _ in pairs(GRUPOS) do n = n + 1 end; return n end)(),
    CF.intervaloMinimo or 10, CF.intervaloMaximo or 30, math.floor(S.prox / 60)))
