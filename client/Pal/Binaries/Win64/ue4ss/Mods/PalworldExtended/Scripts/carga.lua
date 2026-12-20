-- Capacidade das asas e dos escudos: converte o bonus fixo da passiva em percentual da carga
-- adquirida com pontos de status. O calculo usa sempre o valor nativo recalculado,
-- nunca o resultado anterior deste modulo.
local P = PWE
local C = { ultimo = nil, mundo = P.geracao, proxima = 0 }
P.carga = C

local function inventario()
    local pc = P.controle()
    local inv = P.valid(pc) and P.safe(function() return pc.PlayerState.InventoryData end)
    if not P.valid(inv) then inv = P.valid(pc) and P.safe(function() return pc.PlayerState:GetInventoryData() end) end
    return inv
end

-- Bonus fixo de carga dos itens equipados (asa e escudo usam as mesmas passivas PWE_WingT<n>_Carry = 4000n - 2000).
-- Devolve: soma total, soma sem repetir a mesma passiva, texto dos itens (ou nil se o container nao esta pronto).
local okI, ITENS = pcall(require, "dados_itens_mod")
if not okI or type(ITENS) ~= "table" then ITENS = {} end
local function fixoEquipado()
    local cont = P.containerJogador and P.safe(function() return P.containerJogador("PlayerEquipArmorContainerId", 5) end)
    if not P.valid(cont) then return nil end
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local n = P.num(P.safe(function() return #arr end)) or 0
    local total, unico, vistos, ids = 0, 0, {}, {}
    for i = 1, math.min(n, 16) do
        local sl = P.safe(function() return arr[i] end)
        local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
        local m = type(id) == "string" and ITENS[id]
        if m and type(m[2]) == "table" then
            for _, pas in ipairs(m[2]) do
                local t = type(pas) == "string" and tonumber(pas:match("^PWE_WingT(%d+)_Carry$"))
                if t and t >= 1 and t <= 13 then
                    local v = 4000 * t - 2000
                    total = total + v
                    if not vistos[pas] then vistos[pas] = true; unico = unico + v end
                    ids[#ids + 1] = id
                end
            end
        end
    end
    return total, unico, table.concat(ids, "+")
end

local function numero(obj, campo)
    return P.num(P.safe(function() return obj[campo] end))
end

-- Sonda: 1,5 s depois de aplicar, le de volta onde o jogo guarda a carga (para ver qual valor a tela/peso realmente usa).
local sondaN = 0
function C.sonda(esperado)
    local inv = inventario()
    if not P.valid(inv) then return end
    local ip, ator = P.jogadorIP()
    local function rd(f) local v = P.safe(f); local n = P.num(v); if n == nil and v ~= nil then n = P.safe(function() return P.num(v.Value) end) end; return tostring(n or v) end
    P.log(string.format("carga SONDA: esperado=%.0f inv.Max=%s cached=%s passivo=%s agora=%s inv:GetMax=%s ip:GetMax=%s ator.Max=%s",
        esperado, rd(function() return inv.MaxInventoryWeight end), rd(function() return inv.MaxInventoryWeight_Cached end),
        rd(function() return inv.PassiveBuffedMaxWeight end), rd(function() return inv.NowItemWeight end),
        rd(function() return inv:GetMaxInventoryWeight() end), rd(function() return ip:GetMaxInventoryWeight() end),
        rd(function() return ator.MaxInventoryWeight end)))
end

function C.atualizar(motivo)
    local inv = inventario()
    if not P.valid(inv) then return false end
    local fixoTotal, fixoUnico, id = fixoEquipado()
    if fixoTotal == nil then return false end
    local atual, passivo = numero(inv, "MaxInventoryWeight"), numero(inv, "PassiveBuffedMaxWeight")
    if not (atual and passivo and atual >= 0 and passivo >= 0) then return false end
    local endereco = P.safe(function() return inv:GetAddress() end)
    local anterior = C.ultimo
    -- se o jogo nao empilha a mesma passiva (asa e escudo do mesmo tier), vale a soma sem repetidos
    local fixo = fixoTotal
    if fixo > 0 and passivo + 0.5 < fixo and fixoUnico > 0 and passivo + 0.5 >= fixoUnico then fixo = fixoUnico end
    local nativo = atual
    if anterior and anterior.endereco == endereco and math.abs(atual - anterior.aplicado) < 0.5 then
        if anterior.fixo == fixo then return true end
        nativo = anterior.nativo - anterior.fixo + fixo
    end
    local base = nativo - passivo
    if base < 0 or (fixo > 0 and passivo + 0.5 < fixo) then
        P.log("carga: valores nativos inconsistentes; ajuste adiado")
        return false
    end
    local desejado = fixo > 0 and (nativo - fixo + base * fixo / 1000) or nativo
    if desejado < 0 or desejado > 100000000 then
        P.log("carga: valor calculado fora do limite; ajuste adiado")
        return false
    end
    if fixo > 0 or (anterior and anterior.endereco == endereco) then
        local ok, err = pcall(function()
            inv.MaxInventoryWeight = desejado
            inv.MaxInventoryWeight_Cached = desejado
        end)
        if not ok then P.log("carga: falha ao aplicar: " .. tostring(err)); return false end
    end
    C.ultimo = { endereco = endereco, nativo = nativo, aplicado = desejado, fixo = fixo }
    if not anterior or anterior.endereco ~= endereco or anterior.fixo ~= fixo
        or math.abs(anterior.nativo - nativo) >= 0.5 or math.abs(anterior.aplicado - desejado) >= 0.5 then
        P.log(string.format("carga: %s fixo=%d base=%.0f nativo=%.0f passivo=%.0f final=%.0f (%s)",
            (id and id ~= "") and id or "sem asa/escudo", fixo, base, nativo, passivo, desejado, tostring(motivo)))
        if fixo > 0 and sondaN < 8 then
            sondaN = sondaN + 1
            local g0 = P.geracao
            ExecuteInGameThreadWithDelay(1500, function() if P.geracao == g0 then pcall(C.sonda, desejado) end end)
        end
    end
    return true
end

P.aoNovoMundo(function() C.ultimo = nil; C.mundo = P.geracao; C.proxima = 0 end)
P.cargaTick = function()
    if P.agora() < C.proxima then return end
    C.proxima = P.agora() + 1                                  -- a cada 1 s (era 5): carga %, pontos e equipamento aplicam quase na hora
    C.atualizar("tick")
end
local ok, err = pcall(RegisterHook, "/Script/Pal.PalPlayerInventoryData:UpdatePassiveSkill",
    function() end, function()
        ExecuteInGameThreadWithDelay(100, function() C.atualizar("passiva") end)
    end)
P.log("carga: gancho de passivas " .. (ok and "instalado" or ("falhou: " .. tostring(err))))
