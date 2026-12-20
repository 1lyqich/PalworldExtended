-- Mini-mapa do Palworld Extended. Desenho no HUD do jogo (o mesmo ReceiveDrawHUD da janela F10):
--   * fundo = textura do mapa do proprio jogo (T_WorldMap / T_TreeMap), recortada em volta do jogador (DrawTexture)
--   * pontos fixos vem prontos de dados_mapa.lua (extraidos dos arquivos do jogo pelo launcher): nada e varrido no mundo
--   * a lista de pontos perto e refeita a cada X segundos (F10); por frame so converte posicao e desenha (sem alocar)
local P = PWE
local okD, D = pcall(require, "dados_mapa")
if not okD or type(D) ~= "table" then D = {} end
local M = {}
P.mapa = M

-- limites do mapa (DT_WorldMapUIData): norte = +X (para cima), leste = +Y (direita). Em metros.
local MAPAS = {
    main = { tex = "/Game/Pal/Texture/UI/Map/T_WorldMap.T_WorldMap", x0 = -10994, x1 = 3494, y0 = -7244, y1 = 7244 },
    tree = { tex = "/Game/Pal/Texture/UI/Map/T_TreeMap.T_TreeMap", x0 = 3473.515, x1 = 6891.485, y0 = -8181.97, y1 = -4764.0 },
}

local UI = "/Game/Pal/Texture/UI/InGame/"
local IT = "/Game/Others/InventoryItemIcon/Texture/"
local BO = "/Game/Pal/Texture/BuildObject/PNG/"
local function tx(base, n) return base .. n .. "." .. n end
-- categorias: id, nome no F10, icone, ligado por padrao, cor de reserva (se o icone nao carregar), tamanho
M.CATS = {
    { "fast_travel", "Fast travel", tx(UI, "T_icon_compass_FTtower"), true, "azul", 1.8 },
    { "watchtower", "Watchtowers", tx(UI, "T_icon_compass_tower"), true, "azul", 1.6 },
    { "tower", "Boss towers", tx(UI, "T_icon_compass_BossGate"), true, "vermelho", 1.2 },
    { "alpha", "Alpha bosses", tx("/Game/Pal/Texture/UI/Map/", "T_icon_compass_Boss_Unknown"), true, "vermelho", 1.1 },
    { "alpha_extended", "Alphas (Extended)", nil, true, "vermelho", 1.1 },
    { "raid", "Raid altars", tx(UI, "T_icon_compass_KeyBoss"), true, "vermelho", 1.1 },
    { "dungeon", "Dungeons", tx(UI, "T_icon_compass_dungeon"), true, "g1", 1.0 },
    { "enemy_camp", "Enemy camps", tx(UI, "T_icon_compass_EnemyCamp"), true, "vermelho", 1.0 },
    { "statue_power", "Statue of Power", tx(IT, "T_itemicon_Relic"), true, "ouro", 1.1 },
    { "effigy_capture", "Lifmunk Effigies", tx(IT, "T_itemicon_Relic"), true, "verde", 0.9 },
    { "effigy", "Other Effigies", nil, true, "g2", 0.9 },
    { "journal", "Journals", tx(UI, "T_icon_Compass_Quest_0"), true, "info", 0.9 },
    { "treasure_map", "Treasure map spots", tx(UI, "T_icon_compass_TreasureMap_01"), true, "ouro", 1.0 },
    { "chest", "Chests", tx(BO, "T_icon_buildObject_ItemChest"), true, "ouro", 0.8 },
    { "chest_elemental", "Elemental chests", tx(BO, "T_icon_buildObject_ItemChest_03"), true, "ouro", 0.9 },
    { "oilrig_chest", "Oil rig chests", tx(BO, "T_icon_buildObject_ItemChest_03"), true, "ouro", 0.9 },
    { "supply", "Supply drops", tx(BO, "T_icon_buildObject_ItemChest_02"), false, "ouro", 0.8 },
    { "egg", "Eggs", tx(IT, "T_itemicon_Material_PalEgg"), true, "texto", 0.8 },
    { "skill_fruit", "Skill fruit trees", tx(IT, "T_itemicon_Consume_AffectionFruit_01"), true, "g3", 0.9 },
    { "kinship_peach", "Kinship peaches", tx(IT, "T_itemicon_Consume_AffectionFruit_01"), true, "g1", 0.9 },
    { "ore", "Ore", tx(IT, "T_itemicon_Material_CopperOre"), false, "textoSuave", 0.8 },
    { "coal", "Coal", tx(IT, "T_itemicon_Material_Coal"), false, "textoSuave", 0.8 },
    { "sulfur", "Sulfur", tx(IT, "T_itemicon_Material_Sulfur"), false, "g2", 0.8 },
    { "quartz", "Pure quartz", tx(IT, "T_itemicon_Material_Quartz"), false, "info", 0.8 },
    { "chromite", "Chromite", tx(IT, "T_itemicon_Material_Chromium"), false, "info", 0.8 },
    { "nightstar", "Nightstar sand", tx(IT, "T_itemicon_Material_NightStone"), false, "g1", 0.8 },
    { "hexolite", "Hexolite", tx(IT, "T_itemicon_Material_SkyIslandOre"), false, "info", 0.8 },
    { "worldtree_ore", "World Tree ore", tx(IT, "T_itemicon_Material_WorldTreeOre"), false, "verde", 0.8 },
    { "oil", "Crude oil", tx(IT, "T_itemicon_Material_CrudeOil"), false, "textoEscuro", 0.8 },
    { "dog_coin", "Dog coins", tx(IT, "T_itemicon_Material_DogCoin"), false, "ouro", 0.8 },
    { "fishing", "Fishing spots", tx(IT, "T_itemicon_Weapon_FishingRod_1"), false, "azul", 0.8 },
    { "fishing_rare", "Rare fishing spots", tx(IT, "T_itemicon_Weapon_FishingRod_5"), false, "azul", 0.9 },
    { "warp_altar", "Warp altars", tx(UI, "T_icon_compass_Teleport"), false, "azul", 0.9 },
    { "respawn", "Respawn points", tx(UI, "T_icon_compass_00"), false, "texto", 0.8 },
    { "heat_source", "Heat sources", nil, false, "vermelho", 0.8 },
    { "incident", "Random events", nil, false, "g2", 0.8 },
    { "capture", "Pals to capture (<5)", nil, true, "verde", 0.7 },
}
local EFIGIE = { SheepBall = "Relic_01", Penguin = "Relic_02", IceCrocodile = "Relic_03", FlameBambi = "Relic_04",
                 LeafMomonga = "Relic_05", Monkey = "Relic_06", NegativeKoala = "Relic_07", PinkCat = "Relic_08",
                 Mutant = "Relic_09", LazyDragon = "Relic_10", GuardianDog = "Relic_11" }

-- ------------------------------------------------------------------ configuracao (P.cfg)
local function cfg()
    local c = P.cfg
    if c.mapa == nil then c.mapa = true end
    c.mapaZoom = c.mapaZoom or 250          -- metros do centro ate a borda
    c.mapaTam = c.mapaTam or 300            -- lado em pixels (em 1080p)
    if c.mapaLado ~= "direita" then c.mapaLado = "esquerda" end   -- canto da tela (F10)
    c.mapaAltura = c.mapaAltura or 0        -- 0 = topo ... 1 = embaixo (fracao do espaco livre na vertical)
    c.mapaIntervalo = c.mapaIntervalo or 1  -- segundos entre atualizacoes da lista de pontos
    c.mapaCats = c.mapaCats or {}
    return c
end
function M.catLigada(id, padrao)
    local v = cfg().mapaCats[id]
    if v == nil then return padrao end
    return v
end

-- ------------------------------------------------------------------ grade espacial (montada uma vez)
local G = 250                                    -- celula de 250 m
local grade = {}                                 -- chave -> lista de { x, y, catIdx, icone }
local function chave(cx, cy) return cx * 100000 + cy end
local nPontos = 0
local idsMapa = {}            -- ids que existem no mapa (para o diagnostico)
for ci, c in ipairs(M.CATS) do
    local pts, ic, ids = D[c[1]], D[c[1] .. "_ic"], D[c[1] .. "_id"]
    if type(pts) == "table" then
        for i = 1, #pts - 1, 2 do
            local x, y = pts[i], pts[i + 1]
            local k = chave(math.floor(x / G), math.floor(y / G))
            local cel = grade[k]
            if not cel then cel = {}; grade[k] = cel end
            local id = ids and ids[(i + 1) / 2] or nil
            if id == nil or id == "" then id = nil else id = (id:gsub("[^%w]", "")):upper(); idsMapa[id] = true end
            cel[#cel + 1] = { x, y, ci, ic and ic[(i + 1) / 2] or nil, id }
            nPontos = nPontos + 1
        end
    end
end
local effigiesCatalogadas = {}
local dungeonIds = {}
for _, cel in pairs(grade) do for _, p in ipairs(cel) do
    if M.CATS[p[3]][1] == "effigy" and p[5] then effigiesCatalogadas[p[5]] = true end
    if M.CATS[p[3]][1] == "dungeon" and p[5] then dungeonIds[p[5]] = true end
end end
function M.dungeonConcluida(id)
    local chaveId = type(id) == "string" and (id:gsub("[^%w]", "")):upper() or nil
    if not (chaveId and dungeonIds[chaveId] and P.conquerer) then return false end
    local novo = P.conquerer.registrar("dungeon", chaveId, 1)
    if novo and M.refazer then M.refazer() end
    return novo
end
function M.dungeonPerto(x, y)
    x, y = x / 100, y / 100
    local melhor, menor = nil, 1000000
    for cx = math.floor((x - 250) / G), math.floor((x + 250) / G) do
        for cy = math.floor((y - 250) / G), math.floor((y + 250) / G) do
            for _, p in ipairs(grade[chave(cx, cy)] or {}) do
                if M.CATS[p[3]][1] == "dungeon" and p[5] then
                    local d = (p[1] - x) ^ 2 + (p[2] - y) ^ 2
                    if d < menor then melhor, menor = p[5], d end
                end
            end
        end
    end
    return melhor, melhor and math.sqrt(menor) or nil
end
D = nil
P.log(string.format("mapa: %d pontos na grade", nPontos))

-- ids de teleporte/chefe e spawns por especie (dados_mapa_ext.lua, gerado pelo launcher)
local okE, E = pcall(require, "dados_mapa_ext")
if not okE or type(E) ~= "table" then E = { ft = {}, boss = {}, spawn = {} } end
local function normId(t) return (tostring(t):gsub("[^%w]", "")):upper() end
local ftAberto, chefeFeito, capturas = {}, {}, {}      -- id normalizado -> true / true / quantidade
P.aoTrocar(ftAberto, chefeFeito, capturas)
local alfaPorFlag = {}
do
    local function maisPerto(lista, x, y)
        local m, d = nil, 4
        for _, e in ipairs(lista) do
            local q = (e[1] - x) ^ 2 + (e[2] - y) ^ 2
            if q < d then m, d = e, q end
        end
        return m
    end
    local nf, nb = 0, 0
    for _, cel in pairs(grade) do
        for _, p in ipairs(cel) do
            local c = M.CATS[p[3]][1]
            if c == "fast_travel" then
                local e = maisPerto(E.ft, p[1], p[2])
                if e then p[6] = { e[3], e[4] }; nf = nf + 1 end
            elseif c == "alpha_extended" then
                local e = maisPerto(E.boss_ext or {}, p[1], p[2])
                if e then
                    local pal = e[3]:gsub("^BOSS", "")
                    local ids = { e[3], pal, "PALWORLDEXTENDEDCONTENTFB" .. pal }
                    for nm in tostring(e[5] or ""):gmatch("[^|]+") do ids[#ids + 1] = nm end
                    p[6] = ids; p[7] = e[4] == 1 or nil
                end
            elseif c == "alpha" then
                local e = maisPerto(E.boss, p[1], p[2])
                if e then
                    local ch = normId(e[4])
                    local ids = { normId(e[3]), ch, (ch:gsub("^BOSS", "")) }
                    for nm in tostring(e[5] or ""):gmatch("[^|]+") do ids[#ids + 1] = nm end
                    p[6] = ids; p[7] = e[6] == 1 or nil; nb = nb + 1
                end
            end
        end
    end
    for _, cel in pairs(grade) do for _, p in ipairs(cel) do
        local cat = M.CATS[p[3]][1]
        if cat == "alpha" and p[6] then
            local id = string.format("%s:%d:%d", cat, p[1], p[2])
            alfaPorFlag[normId(p[6][1])] = id
        end
    end end
    P.log(string.format("mapa: ids ligados: %d teleportes, %d chefes", nf, nb))
end
local gradeCap, nCap = {}, 0                          -- spawns por especie: celula -> { x, y, especie, idNorm }
for _, par in ipairs({ { E.spawn, false }, { E.spawn_noite or {}, true } }) do
    for sp, pts in pairs(par[1]) do
        local idn = normId(sp)
        for i = 1, #pts - 1, 2 do
            local x, y = pts[i], pts[i + 1]
            local k = chave(math.floor(x / G), math.floor(y / G))
            local cel = gradeCap[k]
            if not cel then cel = {}; gradeCap[k] = cel end
            cel[#cel + 1] = { x, y, sp, idn, par[2] }
            nCap = nCap + 1
        end
    end
end
local especiesCapturaveis = {}
local okQ, QD = pcall(require, "dados_quests")
if okQ and type(QD) == "table" and type(QD.MERCADO) == "table" then
    for _, id in ipairs(QD.MERCADO) do especiesCapturaveis[normId(id)] = true end
    for _, id in ipairs(QD.DEUSES or {}) do especiesCapturaveis[normId(id)] = true end
else
    for _, cel in pairs(gradeCap) do for _, sp in ipairs(cel) do especiesCapturaveis[sp[4]] = true end end
end
E.spawn, E.spawn_noite = nil, nil
P.log("mapa: " .. nCap .. " pontos de spawn por especie")

-- ------------------------------------------------------------------ texturas (carregadas aos poucos, 1 por vez)
local tex, falhou, filaTex = {}, {}, {}
P.aoTrocar(tex, filaTex)
local function pedirTex(caminho)
    if not caminho or tex[caminho] or falhou[caminho] then return tex[caminho] end
    filaTex[caminho] = true
    return nil
end
local carregando = false
local preCarregado = false
local proximaCarga = 0
-- textura carregada pelo mod nao tem dono: o coletor de lixo do jogo a apaga e desenhar com ela derruba o jogo.
-- Guarda cada uma na lista ExtraReferencedObjects do mundo (o jogo nao apaga o que esta la).
local guardadas = false
local function guardar(t)
    local _, a = P.jogadorIP()
    local w = P.valid(a) and P.safe(function() return a:GetWorld() end)
    if not P.valid(w) then return false end
    local ok, n0, n1 = pcall(function()
        local arr = w.ExtraReferencedObjects
        local n = #arr
        arr[n + 1] = t
        return n, #arr
    end)
    local certo = ok and n1 == n0 + 1
    if not guardadas then P.log("mapa: textura guardada no mundo -> " .. tostring(certo) .. " (" .. tostring(n0) .. " -> " .. tostring(n1) .. ")") end
    guardadas = guardadas or certo
    return certo
end
local function carregarNoJogo(caminho)
    local t = nil
    if type(LoadAsset) == "function" then                       -- ja carregada: volta na hora; senao carrega (1-2 ms)
        local ok, r = pcall(LoadAsset, caminho)
        if ok and P.valid(r) then t = r end
    end
    if not P.valid(t) then t = P.safe(function() return StaticFindObject(caminho) end) end
    if P.valid(t) then
        if guardar(t) then tex[caminho] = t else tex[caminho] = t; M.semGuarda = true end
    else falhou[caminho] = true; P.log("mapa: textura nao carregou: " .. caminho) end
end
-- carregar textura so pode no thread do jogo (o relogio do mod roda fora dele): 1 por vez, com folga
local function carregarUma()
    if carregando or P.agora() < proximaCarga then return end
    local lote = {}
    for caminho in pairs(filaTex) do
        lote[#lote + 1] = caminho
        if #lote >= (preCarregado and 1 or 999) then break end
    end
    if #lote == 0 then return end
    for _, c in ipairs(lote) do filaTex[c] = nil end
    carregando = true
    proximaCarga = P.agora() + 0.5
    P.noJogo(function()
        for _, c in ipairs(lote) do pcall(carregarNoJogo, c) end
        carregando = false
    end)
end
local function iconeDe(c, extra)
    if c[1] == "effigy" and extra then
        local r = EFIGIE[extra]
        return r and tx(IT, "T_itemicon_" .. r) or tx(IT, "T_itemicon_Relic")
    end
    return c[3]
end
-- retrato do alfa: so se o jogo ja tiver a textura na memoria (ex.: depois de abrir o Paldex). Carregar 250 retratos
-- do disco travaria o jogo; enquanto nao acha, fica o icone de chefe. Procura barata, no maximo a cada 20 s por pal.
local GENERICO_CHEFE = tx(UI, "T_icon_compass_KeyBoss")      -- alfa sem especie conhecida (o Boss_Unknown e a interrogacao)
local retrato, retratoTenta = {}, {}
P.aoTrocar(retrato, retratoTenta)
local function retratoDe(pal)
    local t = retrato[pal]
    if t then
        if P.valid(t) then return t end
        retrato[pal] = nil
    end
    if (retratoTenta[pal] or 0) > P.agora() then return nil end
    retratoTenta[pal] = P.agora() + 3
    -- o launcher manda o caminho do icone (da tabela de icones do jogo); dado antigo manda so o nome do pal
    local caminho = pal:sub(1, 1) == "/" and pal or ("/Game/Pal/Texture/PalIcon/Normal/T_" .. pal .. "_icon_normal.T_" .. pal .. "_icon_normal")
    local t2 = pedirTex(caminho)                -- fila de carga (LoadAsset na thread do jogo, 1 por vez)
    if t2 then retrato[pal] = t2; retratoTenta[pal] = nil end
    return t2
end

-- todos os icones sao pedidos logo ao entrar no mundo (carregar no meio do jogo engasga)
local function preCarregar()
    if preCarregado then return end
    preCarregado = true
    for _, cel in pairs(grade) do
        for _, p in ipairs(cel) do
            local id = M.CATS[p[3]][1]
            if id == "alpha" or id == "alpha_extended" then pedirTex(GENERICO_CHEFE) else pedirTex(iconeDe(M.CATS[p[3]], p[4])) end
        end
    end
end

-- ------------------------------------------------------------------ estado
local perto = {}          -- pontos perto do jogador: { x, y, textura|nil, corReserva, tamanho }
P.aoTrocar(perto)
local nPerto = 0
local jog = { x = 0, y = 0, yaw = 0, ok = false }
local ator, pcCache = nil, nil
local function lerJogador(doTick)
    if doTick or not P.valid(ator) then
        local _, a = P.jogadorIP()
        ator = a
        pcCache = P.controle()
    end
    local a = ator
    if not P.valid(a) then jog.ok = false; return end
    local okL, l = pcall(a.K2_GetActorLocation, a)
    if not okL then l = nil end
    if not l then jog.ok = false; return end
    jog.x, jog.y = (P.num(l.X) or 0) / 100, (P.num(l.Y) or 0) / 100
    local pc = pcCache
    local r = nil
    if pc then local okR, rr = pcall(pc.GetControlRotation, pc); if okR then r = rr end end
    jog.yaw = (r and P.num(r.Yaw)) or jog.yaw
    jog.ok = true
end
local function mapaAtual()
    local T = MAPAS.tree
    if jog.x > MAPAS.main.x1 and jog.x <= T.x1 and jog.y >= T.y0 and jog.y <= T.y1 then return T end
    return MAPAS.main
end

-- ------------------------------------------------------------------ ja coletados (estatuas e diarios)
-- O registro do jogador guarda, por tipo, as instancias ja pegas (RelicObtainForInstanceFlag_*, e o dos diarios).
-- Lido a cada 15 s; o id de cada ponto (A-B-C-D em hex) vem do launcher.
local coletados, nColetados = {}, 0
local proximaLista = 0
local camposItem, campoBool = {}, {}
local function norm(t) return (tostring(t):gsub("[^%w]", "")):upper() end
local listas = nil            -- { { nome, campoK, campoV } } descoberto uma vez
local lidos = {}              -- nome -> quantos itens ja lidos (a lista so cresce)
-- estado do registro do jogador e POR MUNDO: sem isto as estatuas do mundo anterior entravam no Conquerer do mundo novo
P.aoTrocar(coletados, lidos)
P.aoNovoMundo(function() nColetados, proximaLista = 0, 0 end)
local function descobrirListas(rec)
    listas = {}
    local partes = {}
    pcall(function()
        local cls = rec:GetClass()
        while P.valid(cls) do
            if cls:GetFName():ToString() == "Object" then break end
            cls:ForEachProperty(function(prop)
                local nome = prop:GetFName():ToString()
                if not (nome:find("^RelicObtainForInstanceFlag") or nome == "NoteObtainForInstanceFlag") then return end
                local item = { nome }
                prop:GetStruct():ForEachProperty(function(f)
                    if f:GetFName():ToString() == "Items" then
                        f:GetInner():GetStruct():ForEachProperty(function(g)
                            local gn, gt = g:GetFName():ToString(), g:GetClass():GetFName():ToString()
                            if gt == "BoolProperty" then item[3] = gn elseif not item[2] then item[2] = gn end
                        end)
                    end
                end)
                if item[2] then listas[#listas + 1] = item; partes[#partes + 1] = nome end
            end)
            cls = cls:GetSuperStruct()
        end
    end)
    P.log("mapa: listas de coletados: " .. #listas)
end
local amostraLog = false
local diagFeito = false
local function lerColetados()
    local pc = P.controle()
    local ps = P.valid(pc) and pc.PlayerState
    if not P.valid(ps) then return end
    local rec = ps:GetRecordData()
    if not P.valid(rec) then return end
    if not listas then descobrirListas(rec) end
    for _, L in ipairs(listas) do
        local ok = pcall(function()
            local arr = rec[L[1]].Items
            local n = #arr
            local de = lidos[L[1]] or 0
            if n < de then de = 0 end
            for k = de + 1, n do
                local e = arr[k]
                if not L[3] or e[L[3]] ~= false then
                    local id = norm(e[L[2]]:ToString())
                    if not coletados[id] then coletados[id] = true; nColetados = nColetados + 1 end
                    if not amostraLog then amostraLog = true; P.log("mapa: exemplo de coletado: " .. id) end
                end
            end
            if n ~= de then proximaLista = 0 end
            lidos[L[1]] = n
        end)
        if not ok then lidos[L[1]] = nil end
    end
    if P.conquerer then
        local n = 0; for id in pairs(effigiesCatalogadas) do if coletados[id] then n = n + 1 end end
        local eventos = {}
        for marco = 1, math.floor(n / 5) do eventos[#eventos + 1] = { "effigy_5", tostring(marco), 1 } end
        P.conquerer.registrarLote(eventos)
    end
    if not diagFeito and nColetados > 0 then
        diagFeito = true
        local bate, total = 0, 0
        for id in pairs(idsMapa) do total = total + 1; if coletados[id] then bate = bate + 1 end end
        local ex
        for id in pairs(idsMapa) do ex = id; break end
        P.log(string.format("mapa: %d coletados no registro, %d deles estao no mapa (de %d ids; ex. do mapa %s)", nColetados, bate, total, tostring(ex)))
    end
end
-- estado do jogador no registro: teleportes liberados, chefes de campo derrotados, capturas por especie.
-- Mesmo tipo de lista dos coletados (Items = chave + bool/inteiro). Uma lista por vez, a cada 5 s.
local descr = {}
local logEstado = {}
local fatiaL = {}          -- nome da lista -> quantos itens ja lidos (leitura em fatias)
P.aoTrocar(fatiaL)
local fatiaPend = nil      -- indice (1..3) da lista que ficou pela metade
local function lerLista(rec, nome, f, orcMs)
    local d = descr[nome]
    if d == nil then
        d = false
        pcall(function()
            local cls = rec:GetClass()
            while P.valid(cls) and not d do
                if cls:GetFName():ToString() == "Object" then break end
                cls:ForEachProperty(function(prop)
                    if prop:GetFName():ToString() ~= nome then return end
                    prop:GetStruct():ForEachProperty(function(f2)
                        if f2:GetFName():ToString() == "Items" then
                            local it = {}
                            f2:GetInner():GetStruct():ForEachProperty(function(g)
                                local gn, gt = g:GetFName():ToString(), g:GetClass():GetFName():ToString()
                                if gt == "BoolProperty" or gt:find("^U?Int") then it.v = gn elseif not it.k then it.k = gn end
                            end)
                            if it.k and it.v then d = it end
                        end
                    end)
                end)
                cls = cls:GetSuperStruct()
            end
        end)
        descr[nome] = d
        P.log("mapa: lista " .. nome .. " -> " .. (d and (d.k .. "/" .. d.v) or "nao achei"))
    end
    if not d then return true end
    local fim = true
    pcall(function()
        local arr = rec[nome].Items
        local n = #arr
        local ini = (orcMs and fatiaL[nome]) or 0
        if ini > n then ini = 0 end
        local t0 = os.clock()
        for k = ini + 1, n do
            if orcMs and k > ini + 1 and (os.clock() - t0) * 1000 > orcMs then fatiaL[nome] = k - 1; fim = false; return end
            local e = arr[k]
            local chv = normId(e[d.k]:ToString())
            local val = e[d.v]
            if not logEstado[nome] and k <= 3 then P.log(string.format("mapa: %s[%d] = %s %s", nome, k, chv, tostring(val))) end
            f(chv, val)
        end
        fatiaL[nome] = nil
        logEstado[nome] = true
    end)
    return fim
end
local rodizio = 0
-- periodo de cada lista do registro (s): teleportes, chefes, capturas. Antes: uma por vez a cada 5 s (= cada uma a cada 15 s, 60-100 ms por leitura)
local dueE, PERIODO_E = {}, { 30, 30, 90 }
P.aoTrocar(dueE)
local liberaLogChefe = false
local function lerEstado()
    local pc = P.controle()
    local ps = P.valid(pc) and pc.PlayerState
    if not P.valid(ps) then return end
    local rec = ps:GetRecordData()
    if not P.valid(rec) then return end
    local agoraE, escolhida = P.agora(), fatiaPend             -- lista que ficou pela metade termina antes de escolher outra
    if not escolhida then
        for i = 1, 3 do
            if agoraE >= (dueE[i] or 0) and (not escolhida or (dueE[i] or 0) < (dueE[escolhida] or 0)) then escolhida = i end
        end
        if not escolhida then return end
        dueE[escolhida] = agoraE + PERIODO_E[escolhida]
    end
    rodizio = escolhida
    fatiaPend = nil
    local mudou, pendentes = false, {}
    if rodizio == 1 then
        local antes = 0; for _, e in ipairs(E.ft or {}) do if ftAberto[normId(e[3])] or ftAberto[normId(e[4])] then antes = antes + 1 end end
        if not lerLista(rec, "FastTravelPointUnlockFlag", function(k, v)
            if v and v ~= 0 and not ftAberto[k] then ftAberto[k] = true; mudou = true end
        end, 12) then fatiaPend = 1 end
        if mudou and P.conquerer then
            local total = 0; for _, e in ipairs(E.ft or {}) do if ftAberto[normId(e[3])] or ftAberto[normId(e[4])] then total = total + 1 end end
            for marco = math.floor(antes / 3) + 1, math.floor(total / 3) do pendentes[#pendentes + 1] = { "fast_travel_3", tostring(marco), 1 } end
        end
    elseif rodizio == 2 then
        local function marca(k, v)
            if v and v ~= 0 and not chefeFeito[k] then
                chefeFeito[k] = true; mudou = true
                if alfaPorFlag[k] and P.conquerer then pendentes[#pendentes + 1] = { "alpha", alfaPorFlag[k], 1 } end
                if liberaLogChefe then P.log("mapa: chefe derrotado, chave " .. k) end
            end
        end
        lerLista(rec, "SpecificBossDefeatFlag", marca)
        lerLista(rec, "NormalBossDefeatFlag", marca)
        if not liberaLogChefe then
            local t = {}
            for k in pairs(chefeFeito) do t[#t + 1] = k end
            table.sort(t)
            P.log("mapa: chefes derrotados (" .. #t .. "): " .. table.concat(t, ","))
        end
        liberaLogChefe = true
    else
        if not lerLista(rec, "PalCaptureCount", function(k, v)
            if type(v) == "number" and capturas[k] ~= v then capturas[k] = v; mudou = true
                if v >= 5 and especiesCapturaveis[k] and P.conquerer then pendentes[#pendentes + 1] = { "palpedia_5", k, 1 } end end
        end, 12) then fatiaPend = 3 end
    end
    if #pendentes > 0 and P.conquerer then P.conquerer.registrarLote(pendentes) end
    if mudou then proximaLista = 0 end
end
local proximoEstado = 0

local proximoColetados = 0
pcall(RegisterHook, "/Script/Pal.PalLevelObjectObtainable:OnUpdateFlagMapRecord", function(self, key, flag)
    pcall(function()
        local f = flag:get()
        if f == false then return end
        local k = key:get()
        local id = norm(type(k) == "string" and k or k:ToString())
        if not coletados[id] then coletados[id] = true; nColetados = nColetados + 1; proximaLista = 0 end
    end)
end)

local FECHADO = { R = 0.16, G = 0.16, B = 0.19, A = 1 }
local function refazerLista()
    local c = cfg()
    local esconder = c.mapaEsconder ~= false
    local raio = c.mapaZoom * 1.15
    local cx0, cx1 = math.floor((jog.x - raio) / G), math.floor((jog.x + raio) / G)
    local cy0, cy1 = math.floor((jog.y - raio) / G), math.floor((jog.y + raio) / G)
    local n = 0
    for cx = cx0, cx1 do
        for cy = cy0, cy1 do
            local cel = grade[chave(cx, cy)]
            if cel then
                for _, p in ipairs(cel) do
                    local cat = M.CATS[p[3]]
                    local pego = p[5] and esconder and coletados[p[5]]
                    if not pego and M.catLigada(cat[1], cat[4]) and math.abs(p[1] - jog.x) <= raio and math.abs(p[2] - jog.y) <= raio then
                        n = n + 1
                        local e = perto[n]
                        if not e then e = {}; perto[n] = e end
                        local t
                        if (cat[1] == "alpha" or cat[1] == "alpha_extended") then
                            t = (p[4] and p[4] ~= "" and retratoDe(p[4])) or pedirTex(GENERICO_CHEFE)
                        else
                            t = pedirTex(iconeDe(cat, p[4]))
                        end
                        e[1], e[2], e[3], e[4], e[5] = p[1], p[2], t, cat[5], cat[6]
                        e[6], e[7], e[8], e[9], e[10] = nil, nil, nil, p[7], nil
                        e[11] = nil
                        if cat[1] == "enemy_camp" and P.conquerer then
                            local id = string.format("%d:%d", p[1], p[2])
                            if P.conquerer.feito("enemy_camp", id) then e[7], e[11] = true, true end
                        end
                        if cat[1] == "alpha_extended" and P.conquerer
                            and P.conquerer.feito("alpha_extended", string.format("%d_%d", math.floor(p[1] + 0.5), math.floor(p[2] + 0.5))) then e[7] = true end
                        if cat[1] == "alpha" and P.conquerer
                            and P.conquerer.feito("alpha", string.format("alpha:%d:%d", p[1], p[2])) then e[7] = true end
                        if cat[1] == "dungeon" and p[5] and P.conquerer
                            and P.conquerer.feito("dungeon", p[5]) then e[7] = true end
                        if (cat[1] == "effigy" or cat[1] == "effigy_capture")
                            and p[5] and coletados[p[5]] then e[7] = true end
                        local ids = p[6]
                        if cat[1] == "fast_travel" or cat[1] == "watchtower" then e[8] = true end
                        if ids then
                            if cat[1] == "fast_travel" then
                                if not (ftAberto[ids[1]] or ftAberto[ids[2]]) then e[6] = FECHADO end
                            else
                                for k = 1, #ids do if chefeFeito[ids[k]] then e[7] = true; break end end
                            end
                        end
                        if n >= 60 then break end           -- teto de icones por frame
                    end
                end
            end
            if n >= 60 then break end
        end
        if n >= 60 then break end
    end
    -- pals que ainda nao tenho 5: miniatura pequena onde nascem (so as de textura ja carregada)
    if M.catLigada("capture", true) then
        local cand = {}
        for cx = cx0, cx1 do
            for cy = cy0, cy1 do
                local cel = gradeCap[chave(cx, cy)]
                if cel then
                    for _, p in ipairs(cel) do
                        local dx, dy = p[1] - jog.x, p[2] - jog.y
                        if (capturas[p[4]] or 0) < 5 and math.abs(dx) <= raio and math.abs(dy) <= raio then
                            cand[#cand + 1] = { dx * dx + dy * dy, p }
                        end
                    end
                end
            end
        end
        table.sort(cand, function(a, b)
            if a[1] ~= b[1] then return a[1] < b[1] end
            local ca, cb = capturas[a[2][4]] or 0, capturas[b[2][4]] or 0
            if ca ~= cb then return ca < cb end
            return a[2][4] < b[2][4]
        end)
        local usados, nc = {}, 0
        for _, c in ipairs(cand) do
            local p = c[2]
            local t = retratoDe(p[3])
            local kk = p[1] * 100000 + p[2]
            local j = usados[kk] or 0
            if t and j < 3 then                           -- ate 3 especies por ponto, lado a lado (as menos capturadas)
                usados[kk] = j + 1
                n = n + 1; nc = nc + 1
                local e = perto[n]
                if not e then e = {}; perto[n] = e end
                e[1], e[2], e[3], e[4], e[5] = p[1], p[2], t, "verde", 0.5
                e[6], e[7], e[8], e[9], e[10] = nil, nil, nil, p[5], j
                if nc >= 60 then break end
            end
        end
    end
    nPerto = n
end

-- chamado pelo relogio (2x por segundo)
function M.tick()
    if not cfg().mapa then return end
    carregarUma()
    lerJogador(true)
    if not jog.ok then return end
    pedirTex(MAPAS.main.tex); pedirTex(MAPAS.tree.tex); pedirTex(tx(UI, "T_icon_map_player"))
    preCarregar()
    if M.aplicarFix then M.aplicarFix() end              -- definida mais abaixo no arquivo
    if P.agora() >= proximoColetados then
        proximoColetados = P.agora() + 10
        P.noJogo(function() pcall(lerColetados) end)
    end
    if P.agora() >= proximoEstado then
        proximoEstado = P.agora() + 5
        P.noJogo(function() pcall(lerEstado); if fatiaPend then proximoEstado = P.agora() + 1 end end)      -- lista em fatias: continua em 1 s
    end
    if P.agora() >= proximaLista then
        proximaLista = P.agora() + math.max(0.5, cfg().mapaIntervalo)
        refazerLista()
    end
end

function M.ativo() return cfg().mapa and jog.ok and not P.menu.aberto end

-- ------------------------------------------------------------------ desenho (por frame)
local BRANCO = { R = 1, G = 1, B = 1, A = 1 }
local VERDE = { R = 0.15, G = 0.7, B = 0.25, A = 1 }
local FUNDO = { R = 0.05, G = 0.07, B = 0.1, A = 0.6 }
local NOITE = { R = 0.05, G = 0.07, B = 0.25, A = 0.95 }
local AMARELO = { R = 1, G = 0.88, B = 0.35, A = 1 }
local TP = tx(UI, "T_icon_map_player")
local PIVO = { X = 0.5, Y = 0.5 }
local primeiroErro = false
local quadro = 0

-- ------------------------------------------------------------------ desenho Aurora (cantos arredondados, contorno com brilho)
-- O canvas do HUD so tem retangulo/textura/linha: os cantos arredondados saem de faixas (DrawRect) e o contorno de
-- seguimentos de reta (DrawLine). O visual segue o overlay: placa de vidro escura, contorno fino e um brilho parcial
-- na borda esquerda -> canto superior esquerdo -> topo (sumindo), igual ao EdgeGlow do overlay.
local COR_CIANO = { 0.208, 0.886, 1.0 }
local COR_VIOLETA = { 0.608, 0.482, 1.0 }
local COR_NAVY = { 0.027, 0.043, 0.086 }
local temLinha = nil
local function podeLinha(hud)
    if temLinha == nil then
        local ok, v = pcall(function() return hud.DrawLine end)
        temLinha = ok and v ~= nil
    end
    return temLinha
end
-- cor com alfa de verdade (FLinearColor via MakeColor; tabela Lua {R,G,B,A} perde o alfa no DrawLine/DrawRect do HUD)
local kml, corCache = nil, {}
local function rgba(r, g, b, a)
    a = a or 1
    local aq = math.floor(a * 100 + 0.5) / 100
    local k = string.format("%.3f_%.3f_%.3f_%.2f", r, g, b, aq)
    local c = corCache[k]
    if c then return c end
    if kml == nil then kml = P.safe(function() return StaticFindObject("/Script/Engine.Default__KismetMathLibrary") end) or false end
    if kml then c = P.safe(function() return kml:MakeColor(r, g, b, aq) end) end
    if not c then c = { R = r, G = g, B = b, A = aq } end
    corCache[k] = c
    return c
end
local function linha(hud, x1, y1, x2, y2, c, th)
    if not podeLinha(hud) then return end
    pcall(hud.DrawLine, hud, x1, y1, x2, y2, c, th or 1)
end
local medCache = {}
local function medirTxt(hud, txt, f, esc)
    local k = txt .. "|" .. tostring(f) .. "|" .. string.format("%.2f", esc)
    local v = medCache[k]
    if v then return v[1] or nil, v[2] or nil end
    local ok, w, h = pcall(hud.GetTextSize, hud, txt, 0.0, 0.0, f, esc)
    w, h = ok and P.num(w) or nil, ok and P.num(h) or nil
    if w and h and w > 0 then v = { w, h } else v = { false, false } end      -- falha tambem fica em cache (nao repete a chamada todo frame)
    medCache[k] = v
    return v[1] or nil, v[2] or nil
end
-- largura estimada do texto (mesma tabela do hud.lua; o GetTextSize nao funciona neste jogo)
local LARGOS = { ["m"] = 0.86, ["w"] = 0.74, ["M"] = 0.84, ["W"] = 0.92 }
local ESTREITOS = { ["i"] = 0.26, ["l"] = 0.26, ["j"] = 0.28, ["t"] = 0.34, ["f"] = 0.32, ["r"] = 0.36, ["."] = 0.28, [","] = 0.28,
    [":"] = 0.28, [";"] = 0.28, ["'"] = 0.2, ["!"] = 0.28, ["|"] = 0.28, ["("] = 0.32, [")"] = 0.32, [" "] = 0.28, ["-"] = 0.34, ["I"] = 0.28, ["/"] = 0.36 }
local function larguraTxt(txt, esc)
    local soma, i, n = 0, 1, #txt
    while i <= n do
        local b = txt:byte(i)
        local l = b < 0x80 and 1 or (b < 0xE0 and 2 or (b < 0xF0 and 3 or 4))
        local ch = txt:sub(i, i + l - 1)
        local w
        if l == 1 then
            if LARGOS[ch] then w = LARGOS[ch] elseif ESTREITOS[ch] then w = ESTREITOS[ch]
            elseif b >= 48 and b <= 57 then w = 0.5 elseif b >= 65 and b <= 90 then w = 0.62 else w = 0.5 end
        elseif l == 2 then w = 0.54 else w = 1.0 end
        soma = soma + w
        i = i + l
    end
    return soma * 13.2 * esc
end
-- retangulo arredondado preenchido: faixas de ~1 px nos cantos; cada faixa usa o encosto mais largo (fica um pouco
-- alem da curva, <1 px, escondido sob a linha do contorno) -> canto liso sem degraus escuros aparecendo fora da linha
local function rrFill(hud, c, x, y, w, h, r)
    if w <= 0 or h <= 0 then return end
    r = math.max(0, math.min(r or 0, w * 0.5, h * 0.5))
    if r < 1 then hud:DrawRect(c, x, y, w, h); return end
    local n = math.max(1, math.ceil(r))
    local st = r / n
    if h - 2 * r > 0.01 then hud:DrawRect(c, x, y + r, w, h - 2 * r) end
    for i = 0, n - 1 do
        local dy = (i + 1) * st
        local ins = r - math.sqrt(math.max(0, r * r - (r - dy) * (r - dy)))
        hud:DrawRect(c, x + ins, y + i * st, w - 2 * ins, st + 0.6)
        hud:DrawRect(c, x + ins, y + h - (i + 1) * st, w - 2 * ins, st + 0.6)
    end
end
-- contorno arredondado num unico passe: base fraca em toda a volta + brilho parcial (esquerda -> canto sup. esq. -> topo
-- sumindo), igual ao EdgeGlow do overlay. nc = seguimentos por canto (2 = rapido, 3 = mais liso).
local function rrFrame(hud, x, y, w, h, r, R, G, B, aBase, aGlow, span, th, nc)
    if not podeLinha(hud) then return end
    r = math.max(0, math.min(r or 0, w * 0.5, h * 0.5))
    nc = nc or 2
    local function seg(x1, y1, x2, y2, ag)
        local a = math.max(aBase, aGlow * ag)
        if a > 0.004 then linha(hud, x1, y1, x2, y2, rgba(R, G, B, a), th) end
    end
    local yT, yB = y + r, y + h * 0.62
    if yB > yT + 1 then
        local ym = (yT + yB) * 0.5
        seg(x, yB, x, ym, 0.2125)
        seg(x, ym, x, yT, 0.6375)
    end
    local px, py = x, y + r
    for i = 0, nc - 1 do
        local a0 = math.pi + (i / nc) * math.pi * 0.5
        local a1 = math.pi + ((i + 1) / nc) * math.pi * 0.5
        local qx, qy = x + r + math.cos(a1) * r, y + r + math.sin(a1) * r
        seg(px, py, qx, qy, 0.85 + 0.15 * ((i + 0.5) / nc))
        px, py = qx, qy
    end
    local full = math.max(0, math.min(1, span or 0.6))
    local x1 = x + r + (w - r) * full
    local xa = x + r
    if x1 > x + r + 0.5 then
        local xm = x + r + (x1 - (x + r)) * 0.5
        seg(x + r, y, xm, y, 0.925)
        seg(xm, y, x1, y, 0.425)
        xa = x1
    end
    if x + w - r > xa + 0.5 then seg(xa, y, x + w - r, y, 0) end
    local function arc(cx, cy, a0)
        local ax, ay = cx + math.cos(a0) * r, cy + math.sin(a0) * r
        for i = 1, nc do
            local an = a0 + (math.pi * 0.5) * (i / nc)
            local bx, by = cx + math.cos(an) * r, cy + math.sin(an) * r
            seg(ax, ay, bx, by, 0)
            ax, ay = bx, by
        end
    end
    arc(x + w - r, y + r, -math.pi * 0.5)
    if y + h - r > y + r + 0.5 then seg(x + w, y + r, x + w, y + h - r, 0) end
    arc(x + w - r, y + h - r, 0)
    if x + w - r > x + r + 0.5 then seg(x + w - r, y + h, x + r, y + h, 0) end
    arc(x + r, y + h - r, math.pi * 0.5)
    if y + h - r > yB + 0.5 then seg(x, y + h - r, x, yB, 0) end
end


-- cores sRGB (0..255, como no overlay/menu) -> linear: o HUD do jogo desenha em espaco linear (MakeColor converte p/ sRGB)
local function s2l(v) if v <= 0.04045 then return v / 12.92 end return ((v + 0.055) / 1.055) ^ 2.4 end
local function srgb(r, g, b, a) return rgba(s2l(r / 255), s2l(g / 255), s2l(b / 255), a) end
local function s2lf(r, g, b) return s2l(r / 255), s2l(g / 255), s2l(b / 255) end
local function TT(s) local f = P.T; if f then local ok, r = pcall(f, s); if ok and r ~= nil then return r end end return s end

-- painel do mini-mapa: mapa (X0,Y0,L) + margem (pad) + cabecalho (hdr) = placa retangular de lado PW = L + 2*pad, altura PW + hdr
local PAD, HDR, RAIO = 8, 26, 16
local function caixa(c, VW, VH)
    local s = (VH and VH > 0) and (VH / 1080) or 1.0
    local L = c.mapaTam * s
    local pad, hdr = PAD * s, HDR * s
    local PH = L + 2 * pad + hdr
    local X0 = c.mapaLado == "direita" and ((VW or 1920) - L - pad - 16 * s) or (pad + 16 * s)
    local Y0 = (hdr + pad + 16 * s) + (c.mapaAltura or 0) * math.max(0, (VH or 1080) - PH - 32 * s)
    -- nunca deixa a placa sair da tela (janela redimensionada / resolucao diferente da esperada)
    local mg = 6 * s
    if VW then
        if X0 + L + pad > VW - mg then X0 = VW - mg - pad - L end
        if X0 - pad < mg then X0 = mg + pad end
    end
    if VH then
        if Y0 + L + pad > VH - mg then Y0 = VH - mg - pad - L end
        if Y0 - pad - hdr < mg then Y0 = mg + pad + hdr end
    end
    return X0, Y0, L, s, pad, hdr
end
-- placa inteira (para o HUD de Revive se ancorar logo abaixo dela): x, y, largura, altura, escala
function M.retangulo(VW, VH)
    local X0, Y0, L, s, pad, hdr = caixa(cfg(), VW, VH)
    return X0 - pad, Y0 - pad - hdr, L + 2 * pad, L + 2 * pad + hdr, s
end
function M.desenhar(hud, VW, VH, cor, fonte)
    local c = cfg()
    quadro = quadro + 1
    if quadro % 2 == 0 or not jog.ok then lerJogador() end      -- posicao/yaw: 2 chamadas de reflexao, a cada 2 frames basta (o relogio ja atualiza 4x/s)
    if not jog.ok then return end
    local nIcones = 0
    local X0, Y0, L, s, pad, hdr = caixa(c, VW, VH)
    local m = mapaAtual()
    local larg = m.y1 - m.y0                       -- metros que a textura inteira cobre
    local alt = m.x1 - m.x0
    local janela = c.mapaZoom * 2
    -- centro da janela em UV (preso dentro da textura)
    local u = (jog.y - m.y0) / larg
    local v = (m.x1 - jog.x) / alt
    local hw, hh = (janela / 2) / larg, (janela / 2) / alt
    local u0 = math.min(math.max(u - hw, 0), 1 - 2 * hw)
    local v0 = math.min(math.max(v - hh, 0), 1 - 2 * hh)
    -- mapa com cantos arredondados + contorno com brilho (estilo Aurora)
    local R = math.min(11 * s, L * 0.1)
    local tm = tex[m.tex]
    if tm and not P.valid(tm) then tex[m.tex] = nil; tm = nil end
    -- painel estilo Aurora (igual ao painel do menu): sombra, fundo azul-noite, cabecalho e mapa (sem contorno)
    local PX0, PY0, PW = X0 - pad, Y0 - pad - hdr, L + 2 * pad
    local PH = PW + hdr
    local RP = RAIO * s
    local cr, cg, cb = s2lf(10, 15, 33)
    local hr, hg, hb = s2lf(25, 35, 76)
    rrFill(hud, rgba(0, 0, 0, 0.32), PX0 + 2 * s, PY0 + 3 * s, PW, PH, RP)
    rrFill(hud, rgba(cr, cg, cb, 0.97), PX0, PY0, PW, PH, RP)
    -- cabecalho: tampa arredondada (25,35,76) que some no fundo, como no painel do menu
    rrFill(hud, rgba(hr, hg, hb, 0.98), PX0 + 1 * s, PY0 + 1 * s, PW - 2 * s, hdr + RP, math.max(1, RP - 1 * s))
    do
        local n = 6
        for i = 0, n - 1 do
            local k = (i + 0.5) / n
            local y = PY0 + hdr - 2 * s + (RP + 2 * s) * i / n
            local hh = (RP + 2 * s) / n + 0.6
            hud:DrawRect(rgba(hr + (cr - hr) * k, hg + (cg - hg) * k, hb + (cb - hb) * k, 0.97), PX0 + 1 * s, y, PW - 2 * s, hh)
        end
    end
    -- linha divisoria do cabecalho
    linha(hud, PX0 + 1 * s, PY0 + hdr, PX0 + PW - 1 * s, PY0 + hdr, srgb(126, 170, 255, 0.16), 1 * s)
    -- conteudo do cabecalho: ponto ciano + titulo a esquerda, zoom a direita
    do
        local dot = 6 * s
        rrFill(hud, srgb(53, 226, 255, 0.95), PX0 + 12 * s, PY0 + (hdr - dot) * 0.5, dot, dot, 2 * s)
        local ft = 0.70 * s
        local tit = TT("Миникарта")
        local tw1, th1 = medirTxt(hud, tit, fonte, ft)
        if not tw1 then tw1 = larguraTxt(tit, ft); th1 = 22 * ft end
        hud:DrawText(tit, srgb(246, 249, 255, 0.96), PX0 + 24 * s, PY0 + (hdr - th1) * 0.5 + th1 * 0.16, fonte, ft, false)
        local etxt = string.format("%d m", c.mapaZoom)
        local tw2, th2 = medirTxt(hud, etxt, fonte, ft)
        if not tw2 then tw2 = larguraTxt(etxt, ft); th2 = 22 * ft end
        hud:DrawText(etxt, srgb(159, 232, 255, 0.96), PX0 + PW - 12 * s - tw2, PY0 + (hdr - th2) * 0.5 + th2 * 0.16, fonte, ft, false)
    end
    if tm then
        -- textura recortada no retangulo arredondado: faixa central + faixas curtas nos cantos (UV recortado por faixa)
        local function faixa(xl, yt, wf, hf)
            local uu = u0 + (xl / L) * 2 * hw
            local vv = v0 + (yt / L) * 2 * hh
            local ok, e = pcall(hud.DrawTexture, hud, tm, X0 + xl, Y0 + yt, wf, hf, uu, vv, (wf / L) * 2 * hw, (hf / L) * 2 * hh, BRANCO, 2, 1.0, false, 0.0, PIVO)
            if not ok and not primeiroErro then primeiroErro = true; P.log("mapa: DrawTexture falhou: " .. tostring(e)) end
        end
        faixa(0, R, L, L - 2 * R)
        local nf = math.max(2, math.ceil(R))
        local fh = R / nf
        for i = 0, nf - 1 do
            local dy = (i + 1) * fh
            local ins = R - math.sqrt(math.max(0, R * R - (R - dy) * (R - dy)))
            faixa(ins, i * fh, L - 2 * ins, fh + 0.8)
            faixa(ins, L - (i + 1) * fh, L - 2 * ins, fh + 0.8)
        end
    else
        rrFill(hud, FUNDO, X0, Y0, L, L, R, 3)
    end
    -- metros -> pixels
    local function tela(x, y)
        local uu = (y - m.y0) / larg
        local vv = (m.x1 - x) / alt
        return X0 + (uu - u0) / (2 * hw) * L, Y0 + (vv - v0) / (2 * hh) * L
    end
    -- pontos
    local base = 26 * s
    local function dentro(sx, sy, mg)
        if sx < X0 + mg or sx > X0 + L - mg or sy < Y0 + mg or sy > Y0 + L - mg then return false end
        local bx = (sx < X0 + R) or (sx > X0 + L - R)
        local by = (sy < Y0 + R) or (sy > Y0 + L - R)
        if not (bx and by) then return true end
        local cx = (sx < X0 + R) and (X0 + R) or (X0 + L - R)
        local cy = (sy < Y0 + R) and (Y0 + R) or (Y0 + L - R)
        local dx, dy = sx - cx, sy - cy
        local lim = math.max(0, R - mg)
        return dx * dx + dy * dy <= lim * lim
    end
    for i = 1, nPerto do
        local e = perto[i]
        local sx, sy = tela(e[1], e[2])
        local w = base * e[5]
        if e[10] then sx = sx + e[10] * w * 1.1 end
        if dentro(sx, sy, w * 0.5 + 2 * s) then
            local t = e[3]
            if t and M.semGuarda and not P.valid(t) then t = nil; e[3] = nil end
            nIcones = nIcones + 1
            if t then
                if e[10] then hud:DrawRect(FUNDO, sx - w * 0.56, sy - w * 0.56, w * 1.12, w * 1.12) end
                hud:DrawTexture(t, sx - w / 2, sy - w / 2, w, w, 0, 0, 1, 1, e[6] or BRANCO, 2, 1.0, false, 0.0, PIVO)
                if e[9] then                                  -- so nasce a noite: lua no canto superior direito
                    local bs = (w >= 20 * s) and math.max(w * 0.42, 14 * s) or (w * 0.55)   -- lado do selo; nas miniaturas de captura (w ~ 13) o selo antigo (14) cobria o icone inteiro
                    local u = bs / 6
                    local bx, by = sx + w * 0.5 - bs * 0.8, sy - w * 0.5 - bs * 0.2
                    hud:DrawRect(NOITE, bx, by, bs, bs)
                    -- lua em "C" com 3 retangulos (eram 9 pontinhos)
                    hud:DrawRect(AMARELO, bx + 2 * u, by + 1 * u, 2 * u, u)
                    hud:DrawRect(AMARELO, bx + 1 * u, by + 2 * u, u, 3 * u)
                    hud:DrawRect(AMARELO, bx + 2 * u, by + 5 * u, 2 * u, u)
                end
                if e[7] then                                  -- concluido: selo verde com visto
                    local bw = w * (e[11] and 0.42 or 0.6)
                    local u = bw * 0.15
                    local bx, by = sx + w * 0.02, sy + w * 0.02
                    hud:DrawRect(VERDE, bx, by, bw, bw)
                    -- visto com 3 retangulos (eram 5 pontinhos)
                    hud:DrawRect(BRANCO, bx + 0.9 * u, by + 2.9 * u, u, u)
                    hud:DrawRect(BRANCO, bx + 1.9 * u, by + 3.9 * u, 2 * u, u)
                    hud:DrawRect(BRANCO, bx + 3.9 * u, by + 0.9 * u, u, 3 * u)
                end
            else
                local q = 8 * s * e[5]
                hud:DrawRect(cor[e[4]] or cor.texto, sx - q / 2, sy - q / 2, q, q)
            end
        end
    end
    -- jogador (seta girada pelo yaw da camera: 0 = norte)
    local sx, sy = tela(jog.x, jog.y)
    local tp = tex[TP]
    if tp and not P.valid(tp) then tex[TP] = nil; tp = nil end
    local w = 34 * s
    if tp then
        hud:DrawTexture(tp, sx - w / 2, sy - w / 2, w, w, 0, 0, 1, 1, BRANCO, 2, 1.0, false, jog.yaw, PIVO)
    else
        hud:DrawRect(cor.ouro, sx - 5 * s, sy - 5 * s, 10 * s, 10 * s)
    end
    if P.perfAdd then P.perfAdd("mapa.icones", nIcones) end      -- (no PERF: 'med' = media de icones desenhados por frame; o 'ms' e so a unidade do contador)
end

-- ------------------------------------------------------------------ chefe visto ao vivo
-- Quando um alfa de verdade aparece no mundo (alfas.lua avisa com a especie e a posicao), o ponto de chefe mais perto
-- (ate 80 m) passa a usar a especie real. Se o dado do launcher estava diferente, vai para o log.
local divergentes = 0
-- correcoes guardadas por mundo (mundo com randomizer: os chefes ficam no lugar, mas a especie muda)
local fixProg, fixSalvar = P.progSave("PWE_mapa_chefes", function(t) t.fix = t.fix or {} end)
local fixAplicado = nil
local function chaveP(p) return string.format("%d_%d", math.floor(p[1] + 0.5), math.floor(p[2] + 0.5)) end
-- Suporte a randomizer DESLIGADO (por enquanto): nao troca mais o icone dos chefes pela especie vista ao vivo.
local RANDOMIZER = false
local function aplicarFix()
    if not RANDOMIZER then return end
    local s = P.saveId and P.saveId()
    if not s or s == fixAplicado then return end
    fixAplicado = s
    local fx = fixProg.fix
    if not next(fx) then return end
    local n = 0
    for _, cel in pairs(grade) do
        for _, p in ipairs(cel) do
            local c = M.CATS[p[3]][1]
            if (c == "alpha" or c == "alpha_extended") and fx[chaveP(p)] then p[4] = fx[chaveP(p)]; n = n + 1 end
        end
    end
    if n > 0 then P.log("mapa: " .. n .. " chefes corrigidos deste mundo"); proximaLista = 0 end
end
M.aplicarFix = aplicarFix
-- ha um ponto de alfa (campo ou Extended) a ate 300 m? (x, y em cm do jogo). Chefe de masmorra nasce longe de qualquer um.
function M.alfaPerto(x, y)
    x, y = x / 100, y / 100
    local R = 300
    for cx = math.floor((x - R) / G), math.floor((x + R) / G) do
        for cy = math.floor((y - R) / G), math.floor((y + R) / G) do
            local cel = grade[chave(cx, cy)]
            if cel then
                for _, p in ipairs(cel) do
                    local c = M.CATS[p[3]][1]
                    if (c == "alpha" or c == "alpha_extended") and (p[1] - x) ^ 2 + (p[2] - y) ^ 2 <= R * R then return true end
                end
            end
        end
    end
    return false
end
-- Os alphas extras nao possuem flag vanilla. A morte so conta se ocorrer no
-- ponto exato de spawn catalogado, evitando premiar o mesmo Pal em outro lugar.
function M.alphaExtendedConcluido(id, x, y)
    if type(id) ~= "string" or not id:find("^[Bb][Oo][Ss][Ss]_") or not P.conquerer then return false end
    x, y = x / 100, y / 100
    local melhor, dmin = nil, 80 * 80
    for cx = math.floor((x - 80) / G), math.floor((x + 80) / G) do
        for cy = math.floor((y - 80) / G), math.floor((y + 80) / G) do
            local cel = grade[chave(cx, cy)]
            if cel then for _, p in ipairs(cel) do
                if M.CATS[p[3]][1] == "alpha_extended" then
                    local d = (p[1] - x) ^ 2 + (p[2] - y) ^ 2
                    if d < dmin then melhor, dmin = p, d end
                end
            end end
        end
    end
    if not melhor then return false end
    local ponto = chaveP(melhor)
    local novo = P.conquerer.registrar("alpha_extended", ponto, 1)
    if novo then proximaLista = 0; P.log("conquerer: alpha Extended " .. ponto .. " (" .. id .. ")") end
    return novo
end
-- Capturar um alfa vale o mesmo ponto de matar. O ponto e o do PROPRIO alfa (o ponto de alfa catalogado mais perto, ate 80 m, de
-- campo ou Extended) e usa o mesmo registro do livro-razao que a morte (vanilla: alpha:X:Y como a flag; Extended: chaveP), entao
-- matar + capturar, ou ler a flag depois, nunca da dois pontos.
function M.alfaCapturado(id, x, y)
    if type(id) ~= "string" or not id:find("^[Bb][Oo][Ss][Ss]_") or not P.conquerer then return false end
    x, y = x / 100, y / 100
    local melhor, dmin = nil, 80 * 80
    for cx = math.floor((x - 80) / G), math.floor((x + 80) / G) do
        for cy = math.floor((y - 80) / G), math.floor((y + 80) / G) do
            local cel = grade[chave(cx, cy)]
            if cel then for _, p in ipairs(cel) do
                local c = M.CATS[p[3]][1]
                if c == "alpha" or c == "alpha_extended" then
                    local d = (p[1] - x) ^ 2 + (p[2] - y) ^ 2
                    if d < dmin then melhor, dmin = p, d end
                end
            end end
        end
    end
    if not melhor then P.log("conquerer: alfa capturado " .. id .. " sem ponto catalogado a 80 m"); return false end
    local novo, ponto
    if M.CATS[melhor[3]][1] == "alpha_extended" then
        ponto = chaveP(melhor)
        novo = P.conquerer.registrar("alpha_extended", ponto, 1)
    else
        ponto = string.format("alpha:%d:%d", melhor[1], melhor[2])
        novo = P.conquerer.registrar("alpha", ponto, 1)
    end
    if novo then proximaLista = 0; P.log("conquerer: alpha capturado " .. ponto .. " (" .. id .. ")") end
    return novo
end
function M.chefeVisto(id, x, y)
    if not RANDOMIZER or type(id) ~= "string" then return end
    aplicarFix()
    local pal = id:gsub("^[Bb][Oo][Ss][Ss]_", "")
    local caminho = "/Game/Pal/Texture/PalIcon/Normal/T_" .. pal .. "_icon_normal.T_" .. pal .. "_icon_normal"
    x, y = x / 100, y / 100
    local melhor, dmin = nil, 80 * 80
    for cx = math.floor((x - 80) / G), math.floor((x + 80) / G) do
        for cy = math.floor((y - 80) / G), math.floor((y + 80) / G) do
            local cel = grade[chave(cx, cy)]
            if cel then
                for _, p in ipairs(cel) do
                    local c = M.CATS[p[3]][1]
                    if c == "alpha" or c == "alpha_extended" then
                        local d = (p[1] - x) ^ 2 + (p[2] - y) ^ 2
                        if d < dmin then melhor, dmin = p, d end
                    end
                end
            end
        end
    end
    if not melhor or melhor[4] == caminho then return end
    -- chefe humano (recompensa): o icone vem da pasta de NPC e o nome do personagem nao vira caminho de icone de pal
    if type(melhor[4]) == "string" and melhor[4]:find("/NPC/", 1, true) then return end
    if id:find("^[Bb][Oo][Ss][Ss]_[MF][ae]") then return end
    if divergentes < 20 then
        divergentes = divergentes + 1
        P.log(string.format("mapa: chefe em (%.0f, %.0f) e %s, o mapa dizia %s (%.0f m)", x, y, id, tostring(melhor[4]), math.sqrt(dmin)))
    end
    melhor[4] = caminho
    proximaLista = 0
    fixProg.fix[chaveP(melhor)] = caminho
    fixSalvar()
end

-- ------------------------------------------------------------------ para o mapa M (mapa_m.lua)
function M.paraCada(f)
    for _, cel in pairs(grade) do
        for _, p in ipairs(cel) do f(p[1], p[2], M.CATS[p[3]], p[4], p[5]) end
    end
end
function M.coletado(id) return id ~= nil and coletados[id] == true end
function M.textura(cat, extra)
    if cat[1] == "alpha" or cat[1] == "alpha_extended" then
        return (extra and extra ~= "" and retratoDe(extra)) or pedirTex(GENERICO_CHEFE)
    end
    return pedirTex(iconeDe(cat, extra))
end
function M.versaoColetados() return nColetados end

-- linhas de estatistica para a aba
function M.info() return P.TF("%d points, %d nearby, %d collected hidden", nPontos, nPerto, nColetados) end
function M.contagens() return nPontos, nPerto, nColetados end
function M.refazer() proximaLista = 0 end
