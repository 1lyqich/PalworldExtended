-- Pool de skins cosmeticas do pacote opcional (Extended Skins + asas skin): dados_skins_pool.lua = { "ItemId", ... }.
-- Sem esse arquivo o modulo nao faz nada. Cada skin cai UMA vez por save (sem repetir); acabou o pool, nao cai mais skin
-- (os drops normais da masmorra e dos eventos continuam). Masmorra: chance da masmorra (20% + 3%/tier) por chefe derrotado.
-- Raid comum: 1 skin garantida; raid ULTRA: 3 skins diferentes (+15% diagrama God, +1% Awakening Star).
local P = PWE

-- Blueprints God: qualquer raid ULTRA tem 15% de chance de entregar UM diagrama God aleatorio; cada diagrama so cai uma vez por save
local BPG = { "Blueprint_AncientArmor_God", "Blueprint_AncientHelmet_God", "Blueprint_BeamLauncher_God", "Blueprint_DroneLauncher_God", "Blueprint_ElectricArcAssaultRifle_God", "Blueprint_Shield_07_God", "Blueprint_SkyBeamSword_God", "Blueprint_WidePenetrateShotgun_God", "Blueprint_YakushimaBlade003_God" }
local BPG_CHANCE = 0.15
local BPS, salvarBP = P.progSave("PWE_blueprints_god", function(t) t.ids = t.ids or {} end)
math.randomseed(os.time() + 13); math.random()
local function atlasCount(inv,id)
    local n=P.safe(function() return inv:CountItemNum64(FName(id)) end)
    return type(n)=="number" and n>=0 and n%1==0 and n or nil
end
local function blueprintGod()
    if math.random() >= BPG_CHANCE then return end
    local inv = P.safe(function() return P.controle().PlayerState.InventoryData end)
    if not P.valid(inv) then return end
    local ids = BPS.ids or {}
    local livres = {}
    for _, id in ipairs(BPG) do if not ids[id] then livres[#livres + 1] = id end end
    if #livres == 0 then return end
    local item = livres[math.random(#livres)]
    local atlasBefore=atlasCount(inv,item)
    if pcall(function() inv:AddItem_ServerInternal(FName(item), 1, false, 0.0, true) end) then
        ids[item] = true; BPS.ids = ids; salvarBP()
        P.log("blueprints god: raid ultra -> " .. item .. " (" .. (#livres - 1) .. " restantes)")
        pcall(function() P.aviso("God Blueprint drop!", 5,false,{kind="loot",phase=atlasBefore and atlasCount(inv,item)==atlasBefore+1 and "success" or "result"}) end)
    end
end
-- Skins NAO entram mais na mochila: o drop (masmorra / raid) so LIBERA a skin no Wardrobe e mostra o aviso
-- "1x skin Unlocked: <Categoria> > <Nome>" (skinAsa.desbloquear). Uma skin ja liberada (por drop, compra ou posse) nao cai de novo.
math.randomseed(os.time() + 7); math.random(); math.random()
local K = {}
P.skinPool = K

function K.restantes()
    local S = P.skinAsa
    return (S and S.bloqueadas) and #S.bloqueadas(nil) or 0
end

-- libera ate n skins diferentes; devolve quantas foram liberadas
function K.dar(n, motivo)
    local S = P.skinAsa
    if not (S and S.bloqueadas and S.desbloquear) then P.log("skins: wardrobe ainda nao carregado (" .. motivo .. ")"); return 0 end
    local livres = S.bloqueadas(nil)
    local dados = 0
    for _ = 1, n do
        if #livres == 0 then break end
        local e = table.remove(livres, math.random(#livres))
        if S.desbloquear(e[1]) then
            dados = dados + 1
            P.log("skins: " .. motivo .. " -> liberou " .. e[1] .. " (" .. #livres .. " restantes)")
        end
    end
    if #livres == 0 and dados == 0 then P.log("skins: todas as skins ja liberadas neste save (" .. motivo .. ")") end
    return dados
end

-- masmorra: chamado pelo masmorra.lua ao derrotar o chefe, ja com o sorteio de chance feito
function K.masmorra() return K.dar(1, "masmorra") end

-- raids: o mundo.lua registra cada raid boss visto; aqui se acompanha a vida e, ao morrer, entrega
local seguidos, rodando, contados = {}, false, {}
local function morto(ator, ip)
    if P.safe(function() return ip:IsDead() end) == true then return true end
    local comp = P.safe(function() return ator:GetCharacterParameterComponent() end)
    if comp and (P.safe(function() return comp:IsDead() end) == true) then return true end
    local hp = P.safe(function() return ip:GetHP().Value end)
    return type(hp) == "number" and hp <= 0
end
-- World Conquerer: a morte do chefe da raid (detectada aqui) registra a raid. Repetir a mesma raid nao repete o premio (o ledger so aceita
-- o mesmo id uma vez).
local function conquista(id)
    if not (P.conquerer and type(id) == "string") then return end
    local cid = P.conquerer.raidId and P.conquerer.raidId(id) or id
    if not cid then P.log("conquerer: raid fora do catalogo, nao conta: " .. id); return end
    local ultra = cid:match("_2$") ~= nil
    local novo = P.conquerer.registrar(ultra and "raid_ultra" or "raid_normal", cid, ultra and 3 or 2)
    P.log("conquerer: raid " .. cid .. (novo and " registrada" or " ja registrada (sem novo premio)"))
end
-- Awakening Star (ativa o Awakening do World Conquerer): so cai de raid ULTRA, 1% por raid derrotada
local ESTRELA_CHANCE = 0.01
local function estrelaAwakening()
    if math.random() >= ESTRELA_CHANCE then return end
    local inv = P.safe(function() return P.controle().PlayerState.InventoryData end)
    if not P.valid(inv) then return end
    local atlasBefore=atlasCount(inv,"PWE_AwakeningStar")
    if pcall(function() inv:AddItem_ServerInternal(FName("PWE_AwakeningStar"), 1, false, 0.0, true) end) then
        P.log("awakening star: raid ultra -> PWE_AwakeningStar")
        pcall(function() P.aviso("Awakening Star drop!", 6,false,{kind="loot",phase=atlasBefore and atlasCount(inv,"PWE_AwakeningStar")==atlasBefore+1 and "success" or "result"}) end)
    end
end
local function fim(ultra, id)
    pcall(conquista, id)
    K.dar(ultra and 3 or 1, ultra and "raid ultra" or "raid")
    if ultra then pcall(blueprintGod); pcall(estrelaAwakening) end
end
local function passo()
    local resto = false
    for ad, s in pairs(seguidos) do
        if not P.valid(s.ator) then
            -- sumiu: so conta se estava praticamente sem vida (despawn pos-morte); fugir/sair nao da skin
            seguidos[ad] = nil
            if s.ultimoHp and s.ultimoHp <= 0.03 and not contados[ad] then
                contados[ad] = true; fim(s.ultra, s.id)
            end
        else
            local ip = P.safe(function() return s.ator:GetCharacterParameterComponent().IndividualParameter end)
            if P.valid(ip) then
                local mx = P.num(P.safe(function() return ip:GetMaxHP().Value end))
                local hp = P.num(P.safe(function() return ip:GetHP().Value end))
                if mx and hp and mx > 0 then s.ultimoHp = hp / mx end
                if morto(s.ator, ip) then
                    seguidos[ad] = nil
                    if not contados[ad] then
                        contados[ad] = true; fim(s.ultra, s.id)
                    end
                else resto = true end
            else resto = true end
        end
    end
    return resto
end
local function laco()
    ExecuteInGameThreadWithDelay(1000, function()
        local ok, resto = pcall(passo)
        if ok and resto then laco() else rodando = false end
    end)
end
function K.raid(ator, ultra)
    local ad = P.safe(function() return ator:GetAddress() end)
    if not ad or seguidos[ad] or contados[ad] then return end
    local id = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter.SaveParameter.CharacterID:ToString() end)
    seguidos[ad] = { ator = ator, ultra = ultra and true or false, id = id }
    if not rodando then rodando = true; laco() end
end
P.log("skins: drops liberam a skin direto no Wardrobe (sem item na mochila)")
