-- Bonecos: "NPCs" decorativos dos eventos (Torre, Last Gladiator). So a aparencia de um morador do jogo, sem dialogo
-- e sem funcao, andando devagar em volta de um ponto. O jogo nao deixa spawner de pal criar gente dentro da cidade,
-- entao o boneco e criado como os personagens de cutscene (so o modelo), copiando a classe de um morador ja
-- carregado, e anda com o controlador de IA simples da Unreal.
local P = PWE
local refs = {}            -- CharacterID -> ator ja carregado (fonte da aparencia)
local lista = {}
P.aoTrocar(refs, lista)

P.ouvintesNPC[#P.ouvintesNPC + 1] = function(ator)
    local falta = false
    for _, b in ipairs(lista) do if not P.valid(b.ator) then falta = true break end end
    if not falta then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) or P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return end
    local cid = P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
    if cid and not refs[cid] then refs[cid] = ator end
end

local function pos(a)
    local v = P.safe(function() return a:K2_GetActorLocation() end)
    if not v then return nil end
    return { X = P.num(P.safe(function() return v.X end)), Y = P.num(P.safe(function() return v.Y end)), Z = P.num(P.safe(function() return v.Z end)) }
end
local function eu()
    local _, a = P.jogadorIP()
    if P.valid(a) then return a end
    local pc = P.controle()
    return pc and P.safe(function() return pc.Pawn end) or nil
end
local function cidDe(a) return P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter.SaveParameter.CharacterID:ToString() end) end

local RESERVA = { "MobuVillager", "Male_People02", "Female_People02", "Male_Soldier03", "Male_Soldier02", "Female_Soldier03", "GoodwillAmbassador", "ArenaShop" }
local function classeMorador(prefs, evitar)
    local quer = {}
    for _, x in ipairs(prefs or {}) do quer[#quer + 1] = x end
    for _, x in ipairs(RESERVA) do quer[#quer + 1] = x end
    local faltando = false
    for _, q in ipairs(prefs or {}) do if not P.valid(refs[q]) then faltando = true end end
    if faltando then
        for _, a in ipairs(P.safe(function() return FindAllOf("PalCharacter") end) or {}) do
            local cid = cidDe(a)
            if cid and not P.valid(refs[cid]) then refs[cid] = a end
        end
    end
    for passo = 1, 2 do                         -- 1o tenta uma aparencia diferente do outro boneco; senao, repete
        for _, q in ipairs(quer) do
            local r = refs[q]
            if P.valid(r) and (passo == 2 or q ~= evitar) then
                local cls = P.safe(function() return r:GetClass() end)
                if P.valid(cls) then return cls, q end
            end
        end
    end
end

-- cfg: { nome, x, y, z, yaw, raio, aparencia = { ids preferidos } }
function P.bonecoNovo(cfg)
    local B = { cfg = cfg }
    lista[#lista + 1] = B
    local function destino()
        local ang, d = math.random() * math.pi * 2, math.random() * (cfg.raio or 400)
        return { X = cfg.x + math.cos(ang) * d, Y = cfg.y + math.sin(ang) * d, Z = cfg.z + (B.voando and 5 or 0) }
    end
    local function andar()
        local b, c = B.ator, B.ctrl
        local p = pos(b)
        if p and p.Z < cfg.z - 120 then
            if not B.voando then
                -- sem chao pra ele: flutua na altura do ponto (gravidade zero) e anda em linha reta
                B.voando = true
                pcall(function() b.CharacterMovement.GravityScale = 0.0 end)
                pcall(function() b.CharacterMovement:SetMovementMode(5, 0) end)
                P.log(cfg.nome .. ": boneco afundou, preso na altura do ponto")
            end
            pcall(function() b:K2_SetActorLocation({ X = p.X, Y = p.Y, Z = cfg.z + 5 }, false, {}, true) end)
        end
        if not P.valid(c) or P.agora() < (B.prox or 0) then return end
        if B.voando then
            pcall(function() c:MoveToLocation(destino(), 30.0, true, false, false, false, nil, true) end)
        else
            pcall(function() c:MoveToLocation(destino(), 30.0, true, true, true, false, nil, true) end)
        end
        B.prox = P.agora() + 5 + math.random() * 7            -- anda, para um pouco, anda de novo
    end
    function B.tick()
        if P.valid(B.ator) then andar() return end
        if B.desistiu or P.agora() < (B.espera or 0) then return end
        local a = eu()
        local p = a and pos(a)
        if not p or (p.X - cfg.x) ^ 2 + (p.Y - cfg.y) ^ 2 > 15000 ^ 2 then return end
        B.espera = P.agora() + 10
        local outro = nil                                         -- cada evento com uma aparencia diferente
        for _, o in ipairs(lista) do if o ~= B and o.de then outro = o.de end end
        local cls, de = classeMorador(cfg.aparencia, outro)
        if not cls then
            B.tent = (B.tent or 0) + 1
            if B.tent == 1 or B.tent == 6 then P.log(cfg.nome .. ": nenhum morador carregado pra copiar ainda") end
            return
        end
        local cu = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalCutsceneUtility") end)
        local w = P.safe(function() return a:GetWorld() end)
        if not (P.valid(cu) and P.valid(w)) then return end
        local h = math.rad(cfg.yaw or 0) / 2
        local tf = { Rotation = { X = 0.0, Y = 0.0, Z = math.sin(h), W = math.cos(h) },
                     Translation = { X = cfg.x, Y = cfg.y, Z = cfg.z + 5 }, Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 } }
        local ok, b = pcall(function() return cu:SpawnCharacterForCutscene(w, cls, tf) end)
        if not (ok and P.valid(b)) then
            B.desistiu = true
            P.log(cfg.nome .. ": falhou ao criar o boneco (" .. tostring(de) .. ") " .. tostring(b))
            return
        end
        B.ator, B.de, B.voando = b, de, false
        -- personagem de cutscene vem sem colisao: liga de novo pra ele pisar no chao
        pcall(function() b:SetActorEnableCollision(true) end)
        pcall(function() b.CapsuleComponent:SetCollisionEnabled(3) end)
        pcall(function() b.CharacterMovement:SetMovementMode(1, 0) end)
        local aic = P.safe(function() return StaticFindObject("/Script/AIModule.AIController") end)
        if P.valid(aic) then pcall(function() b.AIControllerClass = aic end) end
        pcall(function() b:SpawnDefaultController() end)
        B.ctrl = P.safe(function() return b.Controller end)
        pcall(function() b.CharacterMovement.MaxWalkSpeed = 160 end)
        B.prox = P.agora() + 3
        P.log(cfg.nome .. ": boneco de " .. tostring(de) .. " criado no ponto (anda=" .. tostring(P.valid(B.ctrl)) .. ")")
    end
    function B.eh(ator)
        return P.valid(B.ator) and P.valid(ator) and P.safe(function() return ator:GetAddress() end) == P.safe(function() return B.ator:GetAddress() end)
    end
    return B
end
function P.bonecoEh(ator)
    for _, b in ipairs(lista) do if b.eh(ator) then return true end end
    return false
end
