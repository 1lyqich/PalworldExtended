-- Luz sobre pals selvagens que tem as passivas que voce quer: um feixe de luz para cima (o mesmo efeito
-- de luz dos baus do jogo), preso ao pal. Some quando o pal e capturado, morre ou sai da area.
-- Como acha os pals: o jogo avisa quando um personagem termina de carregar (PalNPC:OnCompletedInitParam);
-- o aviso so entra numa fila, e a fila e processada aos poucos (8 por batida). Nada roda por frame.
-- Cores: grupos que voce monta na janela (F10 > Luz das passivas): roxo = prioridade 1, amarelo = 2,
-- verde = 3. Mimog = azul. Um pal que bate em mais de um grupo fica com a cor da prioridade mais alta.
local P = PWE
local EFEITO = "/Game/Pal/Effect/Treasure/NS_MapObject_TreasureLight.NS_MapObject_TreasureLight"
local GANCHO = "/Script/Pal.PalNPC:OnCompletedInitParam"
local MAX_LUZES = 30

local fila, naFila = {}, {}
local luzes = {}            -- endereco do ator -> { ator, feixe }
P.aoTrocar(fila, naFila, luzes)
local nLuzes = 0
local ganchoOk, ultimaTentativaGancho = false, -100
local sistema, biblioteca = nil, nil
local nomeNone, nomeCor, nomeEsc = nil, nil, nil
-- User.Scale do efeito = comprimento do feixe em metros (o efeito e emitido no mundo, nao preso ao pal)
local ESCALAS = { 50.0, 100.0, 200.0, 350.0, 500.0 }
local GROSSURA = 3.0            -- escala lateral do componente (deixa o feixe mais grosso)
local CORES = {
    [1] = { R = 0.68, G = 0.3, B = 1.0, A = 1.0 },     -- roxo
    [2] = { R = 1.0, G = 0.85, B = 0.1, A = 1.0 },     -- amarelo
    [3] = { R = 0.25, G = 1.0, B = 0.35, A = 1.0 },    -- verde
    mimog = { R = 0.2, G = 0.55, B = 1.0, A = 1.0 },   -- azul
    god = { R = 1.0, G = 0.04, B = 0.55, A = 1.0 },    -- rosa intenso: qualquer passiva God
    divine = { R = 1.0, G = 1.0, B = 1.0, A = 1.0 },   -- arco-iris: qualquer passiva Divine (a cor muda sozinha, ver arcoIris)
}

local function endereco(ator)
    return P.safe(function() return ator:GetAddress() end) or tostring(ator)
end

local function enfileirar(ator, tentativas, forcar)
    if not P.cfg.luz or not P.valid(ator) then return end
    local k = endereco(ator)
    if naFila[k] or (luzes[k] and not forcar) then return end
    naFila[k] = true
    fila[#fila + 1] = { ator = ator, k = k, t = tentativas or 0, quando = P.agora() + 0.5 }
end

local function instalarGancho()
    local fn = P.safe(function() return StaticFindObject(GANCHO) end)
    if not P.valid(fn) then return false end
    local ok = pcall(RegisterHook, GANCHO, function() end, function(self)
        local ator = P.safe(function() return self:get() end)
        if ator then
            P.npcNovo(ator)
            enfileirar(ator)
        end
    end)
    if ok then P.log("luz: aviso de pals novos ligado") end
    return ok
end

-- passiva -> grupo (as 4 copias da Divine contam como uma so; IDs antigos do PE contam como a nova)
local function normal(id)
    if id:find("^PX_Divine_") then return "PX_Divine_1" end
    id = id:gsub("_G%d$", "")                     -- graus II-IV contam como a passiva base marcada
    return (P.D.legado and P.D.legado[id]) or id
end

-- tiers automaticos (valem sem montar grupo): Divine = arco-iris, God = rosa. Desligavel com luzAuto = false no PWE_config.lua
local function semGrau(id) return (id:gsub("_G%d$", "")) end
local function ehDivina(id)
    id = semGrau(id)
    return id:find("^PX_Div_") ~= nil or id == "PX_Divine_1" or id == "PX_Trainer_Divine"
end
local function ehGod(id)
    id = semGrau(id)
    return id:find("^PX_God_") ~= nil or id == "God Blessing" or id == "Evolution" or id == "PX_Trainer_Evo" or id:find("^God of ") ~= nil
end

local function ehMimog(especie)
    return P.cfg.mimog and type(especie) == "string" and especie:find("MimicDog", 1, true) ~= nil
end

local function corPara(especie, passivas)
    if ehMimog(especie) then return "mimog" end
    if P.cfg.luzAuto ~= false then
        local god = false
        for _, p in ipairs(passivas) do
            local id = normal(p.id)
            if ehDivina(id) and P.cfg.luzDivine ~= false then return "divine" end
            if ehGod(id) and P.cfg.luzGod ~= false then god = true end
        end
        if god then return "god" end
    end
    local melhor = nil
    for _, p in ipairs(passivas) do
        local g = P.cfg.luzGrupos[normal(p.id)]
        if g and (not melhor or g < melhor) then melhor = g end
    end
    return melhor
end

local function apagar(k)
    local l = luzes[k]
    if not l then return end
    luzes[k] = nil
    nLuzes = nLuzes - 1
    local feixes = l.feixes or {}
    P.noJogo(function()
        for _, feixe in ipairs(feixes) do
            if P.valid(feixe) then
                pcall(function() feixe:Deactivate() end)
                pcall(function() feixe:K2_DestroyComponent(feixe) end)
            end
        end
    end)
end

local function posDe(ator)
    local v = P.safe(function() return ator:K2_GetActorLocation() end)
    if not v then return nil end
    local x, y, z = P.num(P.safe(function() return v.X end)), P.num(P.safe(function() return v.Y end)), P.num(P.safe(function() return v.Z end))
    if x and y and z then return { x, y, z } end
end

-- o feixe e desenhado no mundo: quando o pal anda mais de 1,5 m, o efeito e reiniciado na posicao nova
local function seguir()
    local n = 0
    for _, l in pairs(luzes) do
        if n >= 10 then break end
        if P.valid(l.ator) then
            local p = posDe(l.ator)
            local a = l.pos
            if p and (not a or (p[1] - a[1]) ^ 2 + (p[2] - a[2]) ^ 2 + (p[3] - a[3]) ^ 2 > 22500) then
                l.pos = p
                n = n + 1
                for _, f in ipairs(l.feixes or {}) do
                    if P.valid(f) then pcall(function() f:ReinitializeSystem() end) end
                end
            end
        end
    end
end

local nDiag = 0
local function dlog(msg)
    if nDiag < 60 then nDiag = nDiag + 1; P.log("luz: " .. msg) end
end
local function hsv(h)
    h = h % 1
    local i = math.floor(h * 6)
    local f = h * 6 - i
    local q, t = 1 - f, f
    i = i % 6
    if i == 0 then return 1, t, 0 elseif i == 1 then return q, 1, 0 elseif i == 2 then return 0, 1, t
    elseif i == 3 then return 0, q, 1 elseif i == 4 then return t, 0, 1 else return 1, 0, q end
end
local function corHsv(h)
    local r, g, b = hsv(h)
    return { R = r, G = g, B = b, A = 1.0 }
end
local N_ARCO = 6            -- feixes finos lado a lado, cada um numa cor do arco-iris (se a troca de cor falhar, ainda e um arco-iris fixo)

local function acender(ator, k, nomeCorEscolhida)
    local prio = (nomeCorEscolhida == "divine" or nomeCorEscolhida == "god")
    if nLuzes >= MAX_LUZES then
        local vitima = nil                                  -- Divine/God tomam o lugar de uma luz comum
        if prio then for k2, l2 in pairs(luzes) do if l2.cor ~= "divine" and l2.cor ~= "god" then vitima = k2; break end end end
        if not vitima then P.log("luz: limite de luzes (" .. MAX_LUZES .. ") atingido; sem luz para " .. tostring(nomeCorEscolhida)); return end
        apagar(vitima)
    end
    P.noJogo(function()
        if not P.valid(ator) or luzes[k] then return end
        if not P.valid(biblioteca) then biblioteca = StaticFindObject("/Script/Niagara.Default__NiagaraFunctionLibrary") end
        if not P.valid(sistema) then
            sistema = StaticFindObject(EFEITO)
            if not P.valid(sistema) and type(LoadAsset) == "function" then sistema = LoadAsset(EFEITO) end
        end
        if not (P.valid(biblioteca) and P.valid(sistema)) then dlog("efeito/biblioteca invalido"); return end
        nomeNone = nomeNone or FName("None")
        nomeCor = nomeCor or FName("User.Color")
        nomeEsc = nomeEsc or FName("User.Scale")
        local raiz = P.safe(function() return ator:K2_GetRootComponent() end)
        if not P.valid(raiz) then raiz = P.safe(function() return ator.RootComponent end) end
        if not P.valid(raiz) then dlog("sem componente raiz"); return end
        -- um feixe so; o proprio efeito tem os parametros User.Color e User.Scale (Altura da luz no menu, 1 a 5)
        local tam = math.max(1, math.min(5, P.cfg.luzTam or 3))
        local feixes = {}
        local arco = nomeCorEscolhida == "divine"
        for idx = 1, (arco and N_ARCO or 1) do
        local ang = (idx - 1) * (2 * math.pi / N_ARCO)
        local desl = arco and { X = math.cos(ang) * 22.0, Y = math.sin(ang) * 22.0, Z = 0.0 } or { X = 0.0, Y = 0.0, Z = 0.0 }
        local f = biblioteca:SpawnSystemAttached(sistema, raiz, nomeNone, desl,
            { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }, 0, false, true, 0, true)
        if P.valid(f) then
            local c, esc = CORES[nomeCorEscolhida], ESCALAS[tam]
            local gr = GROSSURA
            if arco then c = corHsv((idx - 1) / N_ARCO); gr = GROSSURA * 0.55 end
            pcall(function() f:SetRelativeScale3D({ X = gr, Y = gr, Z = 1.0 }) end)
            pcall(function() f:SetAllowScalability(false) end)
            pcall(function() f:SetCullDistance(100000.0) end)
            pcall(function() f:SetColorParameter(nomeCor, c) end)
            pcall(function() f:SetVariableLinearColor(nomeCor, c) end)
            pcall(function() f:SetFloatParameter(nomeEsc, esc) end)
            pcall(function() f:SetVariableFloat(nomeEsc, esc) end)
            feixes[#feixes + 1] = f
        end
        end
        if #feixes == 0 then dlog("SpawnSystemAttached nao criou o feixe"); return end
        dlog("luz acesa cor " .. tostring(nomeCorEscolhida))
        luzes[k] = { ator = ator, feixes = feixes, pos = posDe(ator), cor = nomeCorEscolhida }
        nLuzes = nLuzes + 1
        if nomeCorEscolhida == "divine" and P.luzArco then P.luzArco() end
    end)
end

local function avaliar(item)
    local ator, k = item.ator, item.k
    if not P.valid(ator) then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) then return end
    if P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return end
    local grupo = P.num(P.safe(function() return ip:GetGroupType() end))
    if grupo == 4 then return end                         -- pal seu (guilda)
    local especie = P.safe(function() return ip:GetCharacterID():ToString() end)
    local passivas = P.passivasDe(ip)
    if #passivas == 0 and not ehMimog(especie) then
        if item.t < 2 then                                -- as passivas podem chegar depois: tenta de novo
            naFila[k] = nil
            local antes = #fila
            enfileirar(ator, item.t + 1)
            if #fila > antes then fila[#fila].quando = P.agora() + 3 end
        end
        return
    end
    local c = corPara(especie, passivas)
    if luzes[k] then                                       -- ja tem luz: so refaz se a cor mudou (passivas trocadas)
        if luzes[k].cor == c then return end
        apagar(k)
    end
    do
        local ids = {}
        for _, p in ipairs(passivas) do ids[#ids + 1] = p.id end
        dlog(string.format("%s t=%d passivas [%s] -> %s", tostring(especie), item.t or 0, table.concat(ids, ","), tostring(c)))
    end
    if c == "divine" or c == "god" then P.log("luz: " .. tostring(especie) .. " -> " .. c .. " (luzes ativas " .. nLuzes .. ")") end
    if c then acender(ator, k, c) end
end

-- chamado 2x por segundo
function P.luzTick(batida)
    if not ganchoOk and batida - ultimaTentativaGancho >= 10 then
        ultimaTentativaGancho = batida
        ganchoOk = instalarGancho()
    end
    if not P.cfg.luz then return end
    -- processa ate 8 da fila
    local agora, feitos, atual = P.agora(), 0, fila
    fila = {}                                             -- o que entrar durante o processamento vai para a nova fila
    for _, item in ipairs(atual) do
        if feitos < 8 and agora >= item.quando then
            feitos = feitos + 1
            naFila[item.k] = nil
            pcall(avaliar, item)
        else
            fila[#fila + 1] = item
        end
    end
    -- acompanha os pals que andaram (2x por segundo)
    if nLuzes > 0 then P.noJogo(seguir) end
    -- a cada 2 s: apaga a luz de quem foi capturado, morreu ou sumiu
    if batida % 4 == 0 then
        for k, l in pairs(luzes) do
            local fim = not P.valid(l.ator)
            if not fim then
                local ip = P.safe(function() return l.ator:GetCharacterParameterComponent().IndividualParameter end)
                fim = (not P.valid(ip)) or P.num(P.safe(function() return ip:GetGroupType() end)) == 4
                    or P.safe(function() return ip:IsDead() end) == true
            end
            if fim then apagar(k) end
        end
    end
end

-- ARCO-IRIS (luz Divine): a cor do feixe gira pelo circulo de matizes ~3x por segundo (passo de 120 ms: suave e barato,
-- so mexe nos feixes divine que existem; o laco para sozinho quando nao ha nenhum)
local arcoAtivo = false
local arcoLogou = false
local function arcoPasso()
    local algum = false
    local ok, err = pcall(function()
        local base = (os.clock() * 0.45) % 1
        for _, l in pairs(luzes) do
            if l.cor == "divine" then
                algum = true
                for i, f in ipairs(l.feixes or {}) do
                    if P.valid(f) then
                        local c = corHsv(base + (i - 1) / N_ARCO)
                        pcall(function() f:SetColorParameter(nomeCor, c) end)
                        pcall(function() f:SetVariableLinearColor(nomeCor, c) end)
                    end
                end
            end
        end
    end)
    if not ok and not arcoLogou then arcoLogou = true; P.log("luz: erro no arco-iris: " .. tostring(err)) end
    if algum then ExecuteWithDelay(120, arcoPasso) else arcoAtivo = false end
end
function P.luzArco()
    if arcoAtivo then return end
    arcoAtivo = true
    P.log("luz: arco-iris ligado")
    ExecuteWithDelay(120, arcoPasso)
end

-- quem troca as passivas de um pal (sorteio, alfa) avisa aqui: a luz e refeita com as passivas novas. Como a vida dos
-- chefes (vigiarVida), confere em varios momentos: a lista de passivas do jogo pode demorar a refletir a troca
function P.luzReavaliar(ator)
    if not P.cfg.luz or not P.valid(ator) then return end
    local k = endereco(ator)
    naFila[k] = nil
    enfileirar(ator, 2, true)
    for _, ms in ipairs({ 2500, 6000, 15000, 40000 }) do
        ExecuteWithDelay(ms, function()
            if P.valid(ator) and P.cfg.luz then
                naFila[k] = nil
                enfileirar(ator, 2, true)
            end
        end)
    end
end

-- liga/desliga, troca de modo ou de lista: apaga tudo e procura de novo nos pals que ja estao por perto
function P.luzMudou()
    for k in pairs(luzes) do apagar(k) end
    fila, naFila = {}, {}
    if not P.cfg.luz then return end
    P.noJogo(function()
        local todos = FindAllOf("PalCharacter") or {}
        local n = 0
        for _, ator in ipairs(todos) do
            if n >= 300 then break end
            n = n + 1
            enfileirar(ator)
        end
        P.log("luz: " .. n .. " personagens por perto para checar")
    end)
end

function P.luzAdicionarDoInvocado(grupo)
    grupo = grupo or 1
    local cur = P.invocado()
    if not cur then P.aviso("Summon a Pal to take its passives", 4,false,{kind="lab",phase="error"}); return end
    local novos = 0
    for _, p in ipairs(P.passivasDe(cur.ip)) do
        local id = normal(p.id)
        if P.cfg.luzGrupos[id] ~= grupo then P.cfg.luzGrupos[id] = grupo; novos = novos + 1 end
    end
    P.salvarCfg()
    P.aviso(string.format("Light: %d passives from the summoned Pal added to priority %d", novos, grupo), 4,false,{kind="lab",phase="result"})
    P.luzMudou()
end
