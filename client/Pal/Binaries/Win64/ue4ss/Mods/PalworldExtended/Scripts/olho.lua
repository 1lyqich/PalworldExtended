-- Olho do elmo: com um elmo lendario que tem a passiva "Seer's Eye", mirar num pal selvagem mostra o IV
-- (HP / ATK / DEF) e as passivas dele num painel perto da mira, e as barras de vida dos pals passam a mostrar
-- o IV como os oculos do jogo. O alcance cresce com o tier do elmo (dados.lua: olho = { [elmo] = metros }).
-- Como sabe o elmo: o jogo avisa cada troca de equipamento (OnUpdateEquipmentSlot); guardamos o item de cada
-- slot. Como acha o alvo: o pal cuja direcao fica mais perto do centro da camera (cone de ~6 graus).
-- Nada roda por frame: o alvo e recalculado 4x por segundo (relogio do main.lua); o frame so desenha o painel pronto.
local P = PWE
local ALCANCES = P.D.olho or {}
if next(ALCANCES) == nil then return end

local slots = {}            -- tipo do slot -> item equipado
P.aoTrocar(slots)
P.olho = { alcance = 0, alvo = nil, selvagens = {} }
local O = P.olho
O.slots = slots
local CONE = math.cos(math.rad(6))
local avisoAtivo = false

local function recalcularElmo()
    local melhor = 0
    for _, item in pairs(slots) do
        local m = ALCANCES[item]
        if m and m > melhor then melhor = m end
    end
    -- Alcance e uma propriedade do elmo, nao uma confirmacao de que o HUD esta ligado.
    local ativo = melhor > 0 and P.cfg.olho ~= false
    if ativo ~= avisoAtivo then
        avisoAtivo = ativo
        P.aviso(ativo and string.format("Seer's Eye: active (range %d m)", melhor) or "Seer's Eye: off", 4,false,{kind="settings",phase="result"})
    end
    O.alcance = melhor
    if not ativo then O.alvo = nil end
end

local function itemDoSlot(itemSlot)
    local id = P.safe(function() return itemSlot:GetItemId().StaticId:ToString() end)
    if type(id) ~= "string" or id == "" or id == "None" then return nil end
    return id
end

-- troca de equipamento (todos os slots passam por aqui)
pcall(RegisterHook, "/Script/Pal.PalGliderComponent:OnUpdateEquipmentSlot", function(ctx, itemSlot, slotType)
    local tipo = P.num(P.safe(function() return slotType:get() end)) or -1
    local slot = P.safe(function() return itemSlot:get() end)
    slots[tipo] = slot and itemDoSlot(slot) or nil
    recalcularElmo()
end)

-- leitura direta do equipamento (o aviso acima so vem quando voce TROCA uma peca; ao carregar o save, nao):
-- inventario do jogador -> id do container de armadura (InventoryInfo.PlayerEquipArmorContainerId) -> o container
-- (procurado uma vez entre os PalItemContainer e guardado) -> os itens de cada slot. Lido a cada 2 s.
local container, contTentativa, contAvisado = nil, -100, false
local falhasCont = 0         -- tentativas seguidas sem achar o container pelo caminho barato
local contEspera = 4          -- segundos entre buscas do container (cada busca varre todos os PalItemContainer): dobra a cada falha, ate 30
local invVisto = nil          -- inventario do jogador capturado pelo proprio jogo (gancho dos oculos, logo abaixo)
local function guid(g)
    local function n(f) return P.num(P.safe(f)) or 0 end
    return string.format("%x-%x-%x-%x", n(function() return g.A end), n(function() return g.B end), n(function() return g.C end), n(function() return g.D end))
end
-- plano B: entre os containers pequenos (o de armadura tem poucos slots), o que tem um elmo com Seer's Eye
local function acharPorElmo()
    local melhor, menor = nil, 99
    for _, c in ipairs(P.safe(function() return FindAllOf("PalItemContainer") end) or {}) do
        if P.valid(c) then
            local arr = P.safe(function() return c.ItemSlotArray end)
            local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
            if n > 0 and n <= 16 and n < menor then
                for i = 1, n do
                    local sl = P.safe(function() return arr[i] end)
                    local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
                    if id and ALCANCES[id] then melhor, menor = c, n; break end
                end
            end
        end
    end
    return melhor
end

local function acharContainer()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local pc = P.controle()
    if not (P.valid(util) and P.valid(pc)) then return nil, "sem controle" end
    local inv = P.safe(function() return util:GetLocalInventoryData(pc) end)
    if not P.valid(inv) then inv = P.safe(function() return pc.PlayerState.InventoryData end) end
    if not P.valid(inv) then inv = P.safe(function() return pc.PlayerState:GetInventoryData() end) end
    if not P.valid(inv) and P.valid(invVisto) then inv = invVisto end
    if not P.valid(inv) then return nil, "sem inventario" end
    local alvo = P.safe(function() return guid(inv.InventoryInfo.PlayerEquipArmorContainerId.ID) end)
    if not alvo or alvo == "0-0-0-0" then return nil, "sem id do container de armadura" end
    for _, c in ipairs(P.safe(function() return FindAllOf("PalItemContainer") end) or {}) do
        if P.valid(c) and P.safe(function() return guid(c.ID.ID) end) == alvo then return c end
    end
    return nil, "container " .. alvo .. " nao encontrado"
end
local function lerEquipamento()
    if not P.valid(container) then
        container = nil
        if P.agora() - contTentativa < contEspera then return end
        contTentativa = P.agora()
        local c, erro = P.containerJogador and P.containerJogador("PlayerEquipArmorContainerId", 4), nil
        if not c then c, erro = acharContainer() end
        -- o achado pelo elmo varre todos os containers do mundo (~1 s): so se o id do container EXISTE e nao foi achado,
        -- ou depois de 5 falhas seguidas; 'sem inventario/sem id' = o jogo ainda esta carregando, o caminho barato resolve sozinho
        falhasCont = falhasCont + 1
        if not c and ((type(erro) == "string" and erro:find("^container ")) or falhasCont >= 5) then
            c = acharPorElmo()
            if c then P.log("olho: container de armadura achado pelo elmo (" .. tostring(erro) .. ")") end
        end
        if not c then
            contEspera = math.min(30, contEspera * 2)
            if erro ~= contAvisado then contAvisado = erro; P.log("olho: equipamento ainda nao lido (" .. tostring(erro) .. ")") end
            return
        end
        container = c
        contEspera = 4
        falhasCont = 0
        P.log("olho: container de armadura encontrado")
    end
    local arr = P.safe(function() return container.ItemSlotArray end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    local achou = {}
    for i = 1, n do
        local s = P.safe(function() return arr[i] end)
        local id = s and itemDoSlot(s)
        if id then achou["c" .. i] = id end
    end
    for k in pairs(slots) do if type(k) == "string" then slots[k] = nil end end
    for k, v in pairs(achou) do slots[k] = v end
    recalcularElmo()
end

-- IV nas barras de vida (mesma checagem dos oculos do jogo): verdadeiro enquanto o elmo estiver no corpo
pcall(RegisterHook, "/Script/Pal.PalPlayerInventoryData:CanCheckPalTalentsByInventoryItem",
    function(ctx)
        if not P.valid(invVisto) then
            invVisto = P.safe(function() return ctx:get() end)
            if P.valid(invVisto) and not container then contTentativa = -100 end    -- tenta ler o elmo ja
        end
    end,
    function()
        if O.alcance > 0 and P.cfg.olho ~= false then return true end
        return nil
    end)

function P.olhoRegistrar(ator)
    O.selvagens[P.safe(function() return ator:GetAddress() end) or tostring(ator)] = ator
end
P.ouvintesNPC[#P.ouvintesNPC + 1] = P.olhoRegistrar

local function vetor(v)
    local x, y, z = P.num(P.safe(function() return v.X end)), P.num(P.safe(function() return v.Y end)), P.num(P.safe(function() return v.Z end))
    if x and y and z then return x, y, z end
end


local function lerAlvo(ator, metros)
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) then return nil end
    if P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return nil end
    if P.num(P.safe(function() return ip:GetGroupType() end)) == 4 then return nil end
    if P.safe(function() return ip:IsDead() end) == true then return nil end
    local sp = P.safe(function() return ip.SaveParameter end)
    local t = {
        especie = P.nomePal(P.safe(function() return ip:GetCharacterID():ToString() end)),
        nivel = P.num(P.safe(function() return ip:GetLevel() end)) or 0,
        hp = P.num(P.safe(function() return sp.Talent_HP end)) or 0,
        atk = P.num(P.safe(function() return sp.Talent_Shot end)) or 0,
        def = P.num(P.safe(function() return sp.Talent_Defense end)) or 0,
        metros = math.floor(metros + 0.5),
        passivas = {},
    }
    local ids = {}
    for _, p in ipairs(P.passivasDe(ip)) do
        t.passivas[#t.passivas + 1] = { nome = P.nomeDe(p.id), rank = P.rankDe(p.id) or 0 }
        ids[#ids + 1] = p.id
    end
    -- status reais: o componente do ator ja soma nivel, IV, estado (alfa/chefe) e passivas
    local comp = P.safe(function() return ator:GetCharacterParameterComponent() end)
    if P.valid(comp) then
        local function lerV(nome, fixo)
            local x = P.safe(function() return comp[nome](comp) end)
            local v = P.num(x) or P.num(P.safe(function() return x.Value end))
            if v and fixo then v = v / 1000 end
            return v
        end
        t.hpReal, t.atkReal, t.defReal = lerV("GetMaxHP", true), lerV("GetShotAttack"), lerV("GetDefense")
    end
    return t
end

local cam = nil
local cacheAlvo = nil
local function procurar()
    if O.alcance <= 0 or P.cfg.olho == false then O.alvo = nil; return end
    local pc = P.controle()
    if not P.valid(pc) then return end
    cam = P.safe(function() return pc.PlayerCameraManager end)
    if not P.valid(cam) then return end
    local cx, cy, cz = vetor(P.safe(function() return cam:GetCameraLocation() end))
    local rot = P.safe(function() return cam:GetCameraRotation() end)
    local pitch, yaw = P.num(P.safe(function() return rot.Pitch end)), P.num(P.safe(function() return rot.Yaw end))
    if not (cx and pitch and yaw) then return end
    local fx = math.cos(math.rad(pitch)) * math.cos(math.rad(yaw))
    local fy = math.cos(math.rad(pitch)) * math.sin(math.rad(yaw))
    local fz = math.sin(math.rad(pitch))
    local limite = O.alcance * 100 + 800              -- a camera fica uns 8 m atras do jogador
    local melhor, melhorCos, melhorDist = nil, CONE, 0
    local n = 0
    for k, ator in pairs(O.selvagens) do
        n = n + 1
        if n > 400 or P.pausa then break end
        if not P.valid(ator) then
            O.selvagens[k] = nil
        else
            local x, y, z = vetor(P.safe(function() return ator:K2_GetActorLocation() end))
            if x then
                local dx, dy, dz = x - cx, y - cy, (z + 60) - cz
                local d = math.sqrt(dx * dx + dy * dy + dz * dz)
                if d > 1 and d <= limite then
                    local c = (dx * fx + dy * fy + dz * fz) / d
                    if c > melhorCos then melhor, melhorCos, melhorDist = ator, c, d end
                end
            end
        end
    end
    if not melhor then O.alvo = nil; cacheAlvo = nil; return end
    local metros = math.max(0, melhorDist - 800) / 100
    local k = P.safe(function() return melhor:GetAddress() end)
    if cacheAlvo and k and cacheAlvo.k == k and P.agora() - cacheAlvo.t < ((P.agora() - (cacheAlvo.p or 0) < 12) and 1 or 3) and cacheAlvo.alvo then
        cacheAlvo.alvo.metros = math.floor(metros + 0.5)                -- mesmo pal: reaproveita (so a distancia muda)
        O.alvo = cacheAlvo.alvo
    else
        O.alvo = lerAlvo(melhor, metros)
        cacheAlvo = k and { k = k, t = P.agora(), p = (cacheAlvo and cacheAlvo.k == k and cacheAlvo.p) or P.agora(), alvo = O.alvo } or nil
    end
end

-- 4x por segundo (main.lua chama a cada batida de 0,5 s; aqui agenda a outra metade)
local batidas = 0
function P.olhoTick()
    batidas = batidas + 1
    if batidas % 8 == 1 then lerEquipamento() end           -- a cada 2 s
    if O.alcance <= 0 then O.alvo = nil; return end
    if batidas % 2 == 0 then procurar() end                    -- 2x por segundo basta para a mira
end
