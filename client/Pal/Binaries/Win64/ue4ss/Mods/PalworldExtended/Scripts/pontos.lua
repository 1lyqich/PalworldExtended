-- Distribuicao de pontos de status em lote (x10 / x100), no menu de inventario do jogo (botoes + e - de cada atributo).
-- Com o modo ligado, cada clique em + (ou -) repete o mesmo clique ate N vezes; o jogo para sozinho quando acabam os pontos
-- (IsStatusPointAddable). O fluxo normal do jogo (simular -> confirmar) continua igual.
-- Liga/desliga: F10 > General > "Status points" ou Ctrl+Shift+P.
local P = PWE
local BASE = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/InventoryEquipment/WBP_InventoryEquipment.WBP_InventoryEquipment_C:"
local emLote = false
local pronto = { OnClickedStatusPointIncrementButton = false, OnClickedStatusPointDecrementButton = false }

local function repetir(nome)
    return function(self, botao)
        local qtd = tonumber(P.cfg.pontosLote) or 0
        if qtd <= 1 or emLote then return end
        local w = P.safe(function() return self:get() end)
        local b = P.safe(function() return botao:get() end)
        if not P.valid(w) or b == nil then return end
        emLote = true
        local feitos = 1
        for _ = 2, qtd do
            local ok = pcall(function() w[nome](w, b) end)
            if not ok then break end
            feitos = feitos + 1
        end
        emLote = false
        P.log(string.format("pontos em lote: %s x%d", nome, feitos))
    end
end

-- depois de distribuir pontos: refaz na hora a carga e o ganho por ponto (sem esperar o ciclo)
local function aplicarJa()
    for _, ms in ipairs({ 200, 900 }) do
        ExecuteInGameThreadWithDelay(ms, function()
            if P.carga and P.carga.atualizar then pcall(P.carga.atualizar, "pontos") end
            if P.nivelConquerAplicar then pcall(P.nivelConquerAplicar) end
        end)
    end
end

local function instalar()
    for nome in pairs(pronto) do
        if not pronto[nome] then
            local rep = repetir(nome)
            local ok = pcall(RegisterHook, BASE .. nome, function() end, function(self, botao) pcall(rep, self, botao); aplicarJa() end)
            if ok then pronto[nome] = true; P.log("pontos em lote: gancho " .. nome .. " instalado") end
        end
    end
end

instalar()
pcall(NotifyOnNewObject, "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/InventoryEquipment/WBP_InventoryEquipment.WBP_InventoryEquipment_C", function()
    ExecuteInGameThreadWithDelay(300, function() pcall(instalar) end)
end)

RegisterKeyBind(Key.P, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    local atual = tonumber(P.cfg.pontosLote) or 0
    P.cfg.pontosLote = (atual == 0) and 10 or ((atual == 10) and 100 or 0)
    P.salvarCfg()
    P.aviso(P.TF("Status points: %s", P.cfg.pontosLote == 0 and P.T("off") or ("x" .. P.cfg.pontosLote)), 3,false,{kind="settings",phase="result"})
    if P.menu and P.menu.aberto and P.ui then P.ui.montar() end
end)
