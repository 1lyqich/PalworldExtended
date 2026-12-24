-- Skills God e vantagem de elemento.
-- 1) Frutas God de golpes exclusivos (Unique_*): so o pal dono aprende. O jogo deixaria qualquer pal aprender, entao
--    o mod responde "nao" em CanUseItemToCharacter (a lista de pals da fruta) e zera o uso em RequestUseToCharacter.
-- 2) Vantagem de elemento: o jogo calcula o multiplicador em BP_PalGameSetting:GetWeakScale(weakCount); com
--    vantagem (weakCount > 0) o mod devolve D.vantagem (4x).
local P = PWE
local okD, D = pcall(require, "dados_skills_god")
if not okD or type(D) ~= "table" then D = {} end
local EXCL = D.excl or {}
local VANTAGEM = tonumber(D.vantagem) or 4.0

-- ------------------------------------------------------------------ dono do golpe exclusivo
local function guid(g)
    if g == nil then return nil end
    local function n(c) return P.num(P.safe(function() return g[c] end)) or 0 end
    return string.format("%d:%d:%d:%d", n("A"), n("B"), n("C"), n("D"))
end

local indice, indiceEm = nil, -100
local function especieDe(alvo)
    local id = P.safe(function() return alvo:get() end) or alvo
    local k = guid(P.safe(function() return id.InstanceId end))
    if not k then return nil end
    if indice and indice[k] and P.agora() - indiceEm < 30 then return indice[k] end
    if not indice or P.agora() - indiceEm > 2 then              -- uma varredura por abertura do menu
        indice, indiceEm = {}, P.agora()
        for _, ip in ipairs(P.safe(function() return FindAllOf("PalIndividualCharacterParameter") end) or {}) do
            local g = guid(P.safe(function() return ip.IndividualId.InstanceId end) or P.safe(function() return ip:GetIndividualID().InstanceId end))
            local c = g and P.safe(function() return ip:GetCharacterID():ToString() end)
            if g and c then indice[g] = c end
        end
    end
    return indice[k]
end

local function podeAprender(regra, cid)
    cid = tostring(cid or ""):gsub("^[Bb][Oo][Ss][Ss]_", "")
    for _, d in ipairs(regra.donos or {}) do
        if cid == d or cid == d .. "_God" or cid:sub(1, #d + 4) == d .. "_God" then return true end
    end
    return false
end

-- devolve: nil = fruta comum (nao mexe), true/false = pode ou nao
local function verificar(self, alvo)
    local slot = P.safe(function() return self:get() end)
    local item = slot and P.safe(function() return slot:GetItemId().StaticId:ToString() end)
    local regra = item and EXCL[item]
    if not regra then return nil end
    local cid = especieDe(alvo)
    if not cid then return nil end                               -- sem certeza: deixa o jogo decidir
    return podeAprender(regra, cid), regra, cid
end

local avisado = 0
pcall(RegisterHook, "/Script/Pal.PalItemSlot:CanUseItemToCharacter", function() end, function(self, alvo)
    local ok, pode = pcall(verificar, self, alvo)
    if ok and pode == false then return false end
end)
pcall(RegisterHook, "/Script/Pal.PalItemSlot:RequestUseToCharacter", function(self, alvo, usenum)
    local ok, pode, regra, cid = pcall(verificar, self, alvo)
    if ok and pode == false then
        pcall(function() usenum:set(0) end)
        if P.agora() - avisado > 2 then
            avisado = P.agora()
            P.aviso(P.TF("[PWE] Only %s can learn this God skill", tostring(regra.nomes)), 4,false,{kind="lab",phase="error"})
        end
        P.log("skills god: bloqueado " .. tostring(cid))
    end
end)

-- ------------------------------------------------------------------ vantagem de elemento
local CAM_FRACO = "/Game/Pal/Blueprint/System/BP_PalGameSetting.BP_PalGameSetting_C:GetWeakScale"
local instalado, proxima = false, 0
local vistos = {}
local function instalar()
    local ok = pcall(RegisterHook, CAM_FRACO, function() end, function(ctx, weakCount)
        local n = P.num(P.safe(function() return weakCount:get() end)) or 0
        if not vistos[n] then vistos[n] = true; P.log("elemento: GetWeakScale(" .. n .. ") visto") end
        if n > 0 then return VANTAGEM end
    end)
    if ok then instalado = true; P.log("elemento: vantagem x" .. VANTAGEM .. " ligada") end
end

function P.skillsGodTick()
    if instalado or P.agora() < proxima then return end
    proxima = P.agora() + 5
    instalar()
end
local n = 0
for _ in pairs(EXCL) do n = n + 1 end
P.log("skills god: " .. n .. " frutas exclusivas com dono")
