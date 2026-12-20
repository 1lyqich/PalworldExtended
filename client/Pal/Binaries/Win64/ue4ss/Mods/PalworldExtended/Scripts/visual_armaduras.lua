-- Visual das armaduras/elmos novos no personagem: o jogo acha o modelo pelo ItemBaseName dos dados estaticos (as variantes _2.._5 do jogo
-- repetem o da base). Nos itens do mod esse campo fica com o proprio id, entao nao existe modelo. Aqui ele aponta para a armadura de origem.
local P = PWE
local MAPA = {
    AncientArmor_God = "AncientArmor",
    AncientArmor_God2 = "AncientArmor",
    AncientArmor_God3 = "AncientArmor",
    AncientArmor_God4 = "AncientArmor",
    AncientArmor_God5 = "AncientArmor",
    AncientArmor_God6 = "AncientArmor",
    AncientArmor_God7 = "AncientArmor",
    AncientArmor_God8 = "AncientArmor",
    AncientHelmet_God = "AncientHelmet",
    AncientHelmet_God2 = "AncientHelmet",
    AncientHelmet_God3 = "AncientHelmet",
    AncientHelmet_God4 = "AncientHelmet",
    AncientHelmet_God5 = "AncientHelmet",
    AncientHelmet_God6 = "AncientHelmet",
    AncientHelmet_God7 = "AncientHelmet",
    AncientHelmet_God8 = "AncientHelmet",
    Armor_Meteor = "PlasticArmorWeight",
    Helmet_Meteor = "PlasticHelmet",
}
local feito = false
local function txt(v) return P.safe(function() return type(v) == 'userdata' and v:ToString() or tostring(v) end) or '?' end
local function aplicar()
    if feito or P.carregando then return end
    local lista = P.safe(function() return FindAllOf('PalStaticArmorItemData') end) or {}
    if #lista == 0 then return end
    feito = true
    local n, ruim, ja = 0, 0, 0
    for _, o in ipairs(lista) do
        if P.valid(o) then
            local id = txt(P.safe(function() return o.ID end))
            local alvo = MAPA[id]
            if alvo then
                local antes = txt(P.safe(function() return o.ItemBaseName end))
                if antes == alvo then ja = ja + 1
                else pcall(function() o.ItemBaseName = FName(alvo) end) end
                local lido = txt(P.safe(function() return o.ItemBaseName end))
                if lido == alvo then n = n + 1 else ruim = ruim + 1; P.log('visual_armaduras: ' .. id .. ' ItemBaseName ficou ' .. lido .. ' (queria ' .. alvo .. ')') end
            end
        end
    end
    P.log('visual_armaduras: ItemBaseName ja correto pelo item em ' .. ja .. ' de ' .. n .. ' itens; ' .. ruim .. ' falhas')
end
pcall(function() ExecuteInGameThreadWithDelay(20000, aplicar) end)
pcall(function() ExecuteInGameThreadWithDelay(60000, function() feito = false; aplicar() end) end)   -- 2a passada, caso o inventario carregue tarde
