-- Uso rapido de elixires e gemas de nivel (antigo PalUsoRapido): com o modo x10/x100 ligado no menu,
-- um uso normal do item vira 10 (ou 100) usos, limitado ao estoque. So afeta itens Elixir_* e LvUP*.
-- A janela de confirmacao continua aparecendo (a auto-confirmacao foi tirada de proposito: crashava no x100).
local P = PWE
local PERMITIDOS = { "Elixir_", "LvUP" }
local ult = { t = -100, n = 0, d = nil }       -- trava anti-duplicata (dois pedidos em menos de 3 s)

local function idDoSlot(slot)
    return P.safe(function() return slot:GetItemId().StaticId:ToString() end)
end

local function permitido(nome)
    if not nome then return nil end
    for _, pre in ipairs(PERMITIDOS) do
        if nome:sub(1, #pre) == pre then return true end
    end
    return false
end

local function estoque(slot)
    for _, m in ipairs({ "GetStackCount", "GetNum", "GetItemNum", "GetStackNum", "GetCount" }) do
        local ok, v = pcall(function() return slot[m](slot) end)
        v = ok and P.num(v) or nil
        if v and v >= 0 then return v end
    end
    for _, campo in ipairs({ "StackCount", "Num", "ItemNum" }) do
        local ok, v = pcall(function() return slot[campo] end)
        if ok and type(v) == "number" then return v end
    end
end

local function aoUsar(self, alvo, usenum)
    local qtd = P.cfg.elixir
    if not qtd or qtd <= 1 then return end
    local okn, n = pcall(function() return usenum:get() end)
    if not okn or n ~= 1 then return end
    local slot = P.safe(function() return self:get() end)
    local item = slot and idDoSlot(slot) or nil
    local ok_item = permitido(item)
    if ok_item == false then return end
    local disp = slot and estoque(slot) or nil
    local agora = P.agora()
    local repetido = (agora - ult.t) < 3 and disp ~= nil and disp == ult.d
    local lido = disp
    if repetido then disp = disp - ult.n end
    local pedir = qtd
    if disp ~= nil then pedir = math.min(qtd, disp) end
    if pedir > 1 then
        ult.n = (repetido and ult.n or 0) + pedir
        ult.t, ult.d = agora, lido
        local oks, e = pcall(function() usenum:set(pedir) end)
        P.log(string.format("uso rapido: %s x%d%s", tostring(item), pedir, oks and "" or (" ERRO " .. tostring(e))))
    end
end

local ok, err = pcall(RegisterHook, "/Script/Pal.PalItemSlot:RequestUseToCharacter", function(self, alvo, usenum)
    pcall(aoUsar, self, alvo, usenum)
end)
if not ok then P.log("uso rapido: nao consegui instalar (" .. tostring(err) .. ")") end
