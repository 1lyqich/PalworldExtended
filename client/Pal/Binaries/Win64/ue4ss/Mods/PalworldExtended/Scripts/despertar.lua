-- Despertar (Awakening): o jogo multiplica vida/ataque/defesa (x2 pelo launcher). Aqui o mesmo bonus vale para o
-- trabalho: cada pal SEU despertado (SaveParameter.bIsAwakening) ganha a passiva oculta PX_Awaken_Work
-- (velocidade de trabalho), aplicada no componente de passivas quando o pal aparece (base, invocado).
local P = PWE
local fila = {}
local feitos = {}
P.aoTrocar(fila, feitos)
local avisou = false
local avisouGrupo = false

function P.despertado(ip)
    if not P.valid(ip) then return false end
    if P.safe(function() return ip.SaveParameter.bIsAwakening end) == true then return true end
    return P.safe(function() return ip:IsAwakening() end) == true
end

P.ouvintesNPC[#P.ouvintesNPC + 1] = function(ator)
    fila[#fila + 1] = { ator = ator, quando = P.agora() + 2.0 }
end

local function aplicar(ator)
    if not P.valid(ator) then return end
    local k = P.safe(function() return ator:GetAddress() end)
    if not k or feitos[k] then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) or P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return end
    if not P.despertado(ip) then return end
    local grupo = P.num(P.safe(function() return ip:GetGroupType() end))
    if grupo ~= 4 then                                                                  -- so pals da sua guilda
        if not avisouGrupo then avisouGrupo = true; P.log("despertar: despertado fora da guilda (grupo " .. tostring(grupo) .. ")") end
        return
    end
    local comp = P.safe(function() return ator.PassiveSkillComponent end)
    local dono = P.safe(function() return P.controle().PlayerState end)
    if not (P.valid(comp) and P.valid(dono)) then return end
local ok = pcall(function() comp:AddSkillFromSelf(dono, { FName("PX_Awaken_Work") }) end)
    feitos[k] = true
    if not avisou then avisou = true; P.log("despertar: trabalho do despertado -> " .. tostring(ok)) end
end

function P.despertarTick()
    if #fila == 0 then return end
    local agora, n = P.agora(), 0
    while #fila > 0 and n < 6 do
        local it = fila[1]
        if agora < it.quando then break end
        table.remove(fila, 1)
        pcall(aplicar, it.ator)
        n = n + 1
    end
end
