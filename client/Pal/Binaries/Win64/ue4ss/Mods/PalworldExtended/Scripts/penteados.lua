-- Penteados de boss: matar UMA vez um boss Hard (GYM_<boss>_2) libera TODOS os penteados (PWE_Hair_*) no guarda-roupa.
-- So os penteados; as roupas inteiras (Full Skin) continuam caindo das masmorras (skins_drop.lua).
-- Por save (PWE_penteados): depois da primeira vez nao acompanha mais nenhum boss.
local P = PWE
local ST, salvar = P.progSave("PWE_penteados", function(t) t.feito = t.feito or false; t.itens = t.itens or false end)
local K = {}
P.penteados = K

local function liberarTodos(motivo)
    local S = P.skinAsa
    if not (S and S.liberarPenteados) then return false end
    local n = S.liberarPenteados()
    -- os itens (PalSchema PalworldExtended_BossHair) caem no inventario, um de cada, uma vez por save
    local dados, tot = 0, 0
    if not ST.itens then
        local inv = P.safe(function() return P.controle().PlayerState.InventoryData end)
        if P.valid(inv) then
            for _, e in ipairs(S.grupos.capacete.skins) do
                if type(e[1]) == "string" and e[1]:find("^PWE_Hair_") then
                    tot = tot + 1
                    if pcall(function() inv:AddItem_ServerInternal(FName(e[1]), 1, false, 0.0, true) end) then dados = dados + 1 end
                end
            end
            if dados > 0 then ST.itens = true end
        end
    end
    ST.feito = true
    salvar()
    P.log("penteados: " .. motivo .. " -> " .. tostring(n) .. " penteado(s) liberado(s), " .. dados .. "/" .. tot .. " item(ns) entregue(s)")
    pcall(function() P.aviso("Boss hairstyles unlocked! (Wardrobe > Helmet)", 8,false,{kind="wardrobe",phase="result"}) end)
    return true
end
K.liberarTodos = liberarTodos

local seguidos, rodando, contados = {}, false, {}
local function morto(ator, ip)
    if P.safe(function() return ip:IsDead() end) == true then return true end
    local comp = P.safe(function() return ator:GetCharacterParameterComponent() end)
    if comp and (P.safe(function() return comp:IsDead() end) == true) then return true end
    local hp = P.safe(function() return ip:GetHP().Value end)
    return type(hp) == "number" and hp <= 0
end
local function passo()
    if ST.feito then seguidos = {}; return false end
    local resto = false
    for ad, s in pairs(seguidos) do
        if not P.valid(s.ator) then
            seguidos[ad] = nil
            P.log(string.format("penteados: boss Hard %s sumiu (ultima vida %s)", tostring(s.nome), tostring(s.ultimoHp)))
            -- sumiu: so conta se estava praticamente sem vida (despawn pos-morte); fugir/sair nao libera
            if s.ultimoHp and s.ultimoHp <= 0.03 and not contados[ad] then
                contados[ad] = true; if P.conquerer then P.conquerer.registrar("tower_hard", tostring(s.nome), 3) end; liberarTodos("boss Hard " .. tostring(s.nome) .. " derrotado")
            end
        else
            local ip = P.safe(function() return s.ator:GetCharacterParameterComponent().IndividualParameter end)
            if P.valid(ip) then
                local mx = P.num(P.safe(function() return ip:GetMaxHP().Value end))
                local hp = P.num(P.safe(function() return ip:GetHP().Value end))
                if mx and hp and mx > 0 then s.ultimoHp = hp / mx end
                if morto(s.ator, ip) then
                    seguidos[ad] = nil
                    if not contados[ad] then contados[ad] = true; if P.conquerer then P.conquerer.registrar("tower_hard", tostring(s.nome), 3) end; liberarTodos("boss Hard " .. tostring(s.nome) .. " derrotado") end
                else resto = true end
            else resto = true end
        end
    end
    return resto
end
local function laco()
    ExecuteInGameThreadWithDelay(1000, function()
        local ok, resto = pcall(passo)
        if ok and resto and not ST.feito then laco() else rodando = false end
    end)
end
-- gancho de morte: o jogo avisa quando qualquer personagem morre (o mesmo gancho que as quests usam)
local okH = pcall(RegisterHook, "/Script/Pal.PalCharacter:OnDeadCharacter", function(self)
    local ch = P.safe(function() return self:get() end)
    if not P.valid(ch) then return end
    local id = P.safe(function() return ch:GetCharacterParameterComponent().IndividualParameter.SaveParameter.CharacterID:ToString() end)
    -- um alfa SEU (capturado) nasce morto na base ao carregar o mundo e dispara este gancho: so conta alfa selvagem (grupo != 4 = guilda do jogador)
    local grupo = P.num(P.safe(function() return ch:GetCharacterParameterComponent().IndividualParameter:GetGroupType() end))
    if type(id) == "string" and id:find("^[Bb][Oo][Ss][Ss]_") and grupo ~= 4 and P.alfaMorreu then
        pcall(P.alfaMorreu, P.safe(function() return ch:GetAddress() end))        -- morreu: o acompanhamento de captura nao conta este corpo
    end
    if type(id) == "string" and id:find("^[Bb][Oo][Ss][Ss]_") and P.mapa and P.mapa.alphaExtendedConcluido and grupo ~= 4 then
        local pos = P.safe(function() return ch:K2_GetActorLocation() end)
        if pos then P.mapa.alphaExtendedConcluido(id, pos.X, pos.Y) end
    end
    if type(id) ~= "string" or not id:find("^GYM_") then return end
    P.log("penteados: morte de " .. id .. (ST.feito and " (ja liberado)" or ""))
    local hard = id:match("^GYM_%a+_2$") ~= nil
    local normal = id:match("^GYM_%a+$") ~= nil
    if P.conquerer and (hard or normal) then
        P.conquerer.registrar(hard and "tower_hard" or "tower_normal", id, hard and 3 or 1)
    end
    if id:find("^GYM_%a+_2$") and (not ST.feito or not ST.itens) then liberarTodos("boss Hard " .. id .. " derrotado (morte)") end
end)
P.log("penteados: gancho de morte " .. (okH and "instalado" or "FALHOU"))

-- chamado pelo mundo.lua para cada boss Hard que nasce
function K.seguir(ator, nome)
    if ST.feito then return end
    local ad = P.safe(function() return ator:GetAddress() end)
    if not ad or seguidos[ad] or contados[ad] then return end
    seguidos[ad] = { ator = ator, nome = nome }
    P.log("penteados: acompanhando o boss Hard " .. tostring(nome))
    if not rodando then rodando = true; laco() end
end
-- save que ja liberou os penteados antes dos itens existirem (ou cujo bau/inventario estava indisponivel): quando o mundo ja foi
-- identificado, entrega os itens que faltam. Confere a cada 10 s ate entregar (o progresso por save so e lido depois que o mundo carrega).
local function pendentes()
    ExecuteInGameThreadWithDelay(10000, function()
        if P.saveId() and ST.feito and not ST.itens and P.nivelJogador() then
            pcall(liberarTodos, "itens pendentes")
        end
        if not ST.itens then pendentes() end
    end)
end
pendentes()
P.log("penteados: " .. (ST.feito and "ja liberados neste save" or "ainda travados (derrote um boss Hard)"))
