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
P.aoTrocar(tex, filaTex, falhou)
local TP = tx(UI, "T_icon_map_player")
-- Optional, client-only. Old clients/installations without this module retain V5.
local okV6, V6 = pcall(require, "minimap_icon_stream")
local stream = okV6 and V6.new(P) or nil
local function display(t) if stream then return V6.unwrap(t) end; return t end
local serial, active, proximaCarga = 0, nil, 0
local function pedirTex(caminho, priority)
    if not caminho then return end
    local t=tex[caminho]
    if t and (not M.semGuarda or P.valid(t)) then return t end
    if t then tex[caminho]=nil end
    if stream and V6.target(caminho) then
        local art,known=stream.lookup(caminho)
        if known then return art end
    end
    if falhou[caminho] then return end
    if not filaTex[caminho] then
        serial=serial+1
        filaTex[caminho]={priority=priority or 2,order=serial}
    end
    filaTex[caminho].seen=true
    return nil
end
local function slow(label,started)
    local ms=(os.clock()-started)*1000
    if ms>=8 then P.log(string.format("StartupV5 map %s %.1f ms",label,ms)) end
    return ms
end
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
    local t=P.safe(function()return StaticFindObject(caminho)end)
    if not P.valid(t) and type(LoadAsset)=="function" then
        local ok,r=pcall(LoadAsset,caminho)
        if ok and P.valid(r) then t=r
        else t=P.safe(function()return StaticFindObject(caminho)end) end
    end
    if P.valid(t) then
        if not guardar(t) then M.semGuarda=true end
        tex[caminho]=t
    else
        falhou[caminho]=true
        P.log("mapa: textura nao carregou: "..caminho)
    end
end
-- Stable priority queue. Only the current region and visible categories request art.
local function carregarUma()
    if active or P.carregando or P.agora()<proximaCarga then return end
    local path,head
    local native=stream and stream.supported()
    local canIcon=native and stream.canStart()
    for name,q in pairs(filaTex) do
        if not native or canIcon or not V6.target(name) then
            if not head or q.priority<head.priority or
               (q.priority==head.priority and q.order<head.order) then path,head=name,q end
        end
    end
    if not head then return end
    local gen=P.geracao
    active=head
    P.noJogo(function()
        if active~=head then return end
        active=nil
        if gen~=P.geracao or P.carregando or not cfg().mapa or filaTex[path]~=head then return end
        filaTex[path]=nil
        if stream and stream.supported() and V6.target(path) then
            stream.start(path)
            return
        end
        local started=os.clock()
        local ok=pcall(carregarNoJogo,path)
        local ms=slow("texture "..(path:match("([^/]+)$") or "?"),started)
        if not ok then P.log("StartupV5 texture error "..path) end
        proximaCarga=P.agora()+(ms>=16 and 1 or 0.5)
    end)
end
local function iconeDe(c, extra)
    if c[1] == "effigy" and extra then
        local r = EFIGIE[extra]
        return r and tx(IT, "T_itemicon_" .. r) or tx(IT, "T_itemicon_Relic")
    end
    return c[3]
end
local GENERICO_CHEFE = tx(UI, "T_icon_compass_KeyBoss")      -- alfa sem especie conhecida (o Boss_Unknown e a interrogacao)
local portraitPaths={}
P.aoTrocar(portraitPaths)
local function caminhoRetrato(pal)
    local path=portraitPaths[pal]
    if not path then
        path=pal:sub(1,1)=="/" and pal or ("/Game/Pal/Texture/PalIcon/Normal/T_"..pal.."_icon_normal.T_"..pal.."_icon_normal")
        portraitPaths[pal]=path
    end
    return path
end
local function retratoDe(pal)
    return pedirTex(caminhoRetrato(pal),3)
end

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
    -- Expire requests which have left the local marker list, retaining FIFO order.
    for _,q in pairs(filaTex) do q.seen=false end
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
        -- Reserve display positions even while their art streams; V5 only
        -- counted loaded images and could submit the whole cold spawn list.
        local reserved,nReserved=stream and stream.supported() and {} or nil,0
        for _, c in ipairs(cand) do
            local p = c[2]
            local kk = p[1] * 100000 + p[2]
            local j = usados[kk] or 0
            local t
            if j<3 then
                if not reserved then t=retratoDe(p[3])
                elseif nReserved<60 and (reserved[kk] or 0)<3 then
                    local path=caminhoRetrato(p[3])
                    if not falhou[path] and not stream.rejected(path) then
                        reserved[kk]=(reserved[kk] or 0)+1;nReserved=nReserved+1
                        t=pedirTex(path,3)
                    end
                end
            end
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
    for path,q in pairs(filaTex) do
        if q.priority>=2 and not q.seen then filaTex[path]=nil end
    end
    nPerto = n
end

-- chamado pelo relogio (2x por segundo)
local atlasPath="/Game/Mods/RebornAtlasHUD/T_RebornAtlasHUD.T_RebornAtlasHUD"
local atlasPNG,atlasBusy,atlasTry,atlasNext=nil,false,0,0
local atlasToken,atlasPackTry=0,0
local delays={1,2,4,8,16,30}
P.aoNovoMundo(function()
    if stream then stream.reset() end
    active,serial,proximaCarga=nil,0,0
    guardadas,M.semGuarda=false,false
    ator,pcCache,jog.ok,nPerto=nil,nil,false,0
    proximoEstado,proximoColetados,fatiaPend=0,0,nil
    atlasToken=atlasToken+1;atlasPNG=nil;atlasBusy=false;atlasTry=0;atlasNext=0
    tex[atlasPath]=nil;falhou[atlasPath]=nil;atlasPackTry=0
end)
function M.atlasAsset()
    if atlasPNG and P.valid(atlasPNG) then return atlasPNG,1024 end
    local t=tex[atlasPath]
    if t and P.valid(t) then return t,512 end
    if t then tex[atlasPath]=nil end
end
local function tryHUDArt()
    if P.carregando or atlasBusy or atlasTry>=#delays or (atlasPNG and P.valid(atlasPNG)) or P.agora()<atlasNext then return end
    atlasBusy=true;local token=atlasToken
    P.noJogo(function()
        if token~=atlasToken then return end
        local ok=pcall(function()
            local _,actor=P.jogadorIP()
            if not P.valid(actor) then atlasNext=P.agora()+1;return end
            atlasTry=atlasTry+1;atlasNext=P.agora()+delays[atlasTry]
            -- Only our own local bundled image; never user/network-supplied paths. Once per world, off the draw callback.
            local lib=P.safe(function()return StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")end)
            local file=(P.ROOT or ".").."/Scripts/assets/AtlasHudUI.png"
            local t=P.valid(lib) and P.safe(function()return lib:ImportFileAsTexture2D(actor,file)end)
            if P.valid(t) and guardar(t) then atlasPNG=t;P.log("hud: Atlas UI PNG ready");return end
            if (atlasPackTry==0 or atlasTry==#delays) and not tex[atlasPath] then
                atlasPackTry=atlasPackTry+1;falhou[atlasPath]=nil;pcall(carregarNoJogo,atlasPath)
            end
            if atlasTry==#delays then P.log("hud: Atlas UI PNG unavailable; using packaged art or native fallback") end
        end)
        if not ok then atlasNext=P.agora()+4 end
        if token==atlasToken then atlasBusy=false end
    end)
end
local function measured(label,fn)
    local t=os.clock()
    local ok,err=pcall(fn)
    slow(label,t)
    if not ok then P.log("StartupV5 map "..label.." error "..tostring(err)) end
end
function M.tick()
    if P.carregando then return end
    local t=os.clock()
    local started=t
    tryHUDArt()
    slow("atlas",t)
    if not cfg().mapa then return end
    t=os.clock()
    lerJogador(true)
    slow("player",t)
    if not jog.ok then return end
    local region=mapaAtual()
    filaTex[region==MAPAS.main and MAPAS.tree.tex or MAPAS.main.tex]=nil
    pedirTex(region.tex,0)
    pedirTex(TP,1)
    if M.aplicarFix then M.aplicarFix() end
    if P.agora() >= proximoColetados then
        proximoColetados=P.agora()+10
        P.noJogo(function() measured("collected",lerColetados) end)
    end
    if P.agora() >= proximoEstado then
        proximoEstado=P.agora()+5
        P.noJogo(function()
            measured("records",lerEstado)
            if fatiaPend then proximoEstado=P.agora()+1 end
        end)
    end
    if P.agora() >= proximaLista then
        proximaLista=P.agora()+math.max(0.5,cfg().mapaIntervalo)
        measured("markers",refazerLista)
    end
    if stream then stream.poll() end
    if (os.clock()-started)*1000<5 then carregarUma() end
end

function M.ativo() return cfg().mapa and jog.ok and not P.menu.aberto end

-- ------------------------------------------------------------------ desenho (por frame)
local BRANCO = { R = 1, G = 1, B = 1, A = 1 }
local VERDE = { R = 0.15, G = 0.7, B = 0.25, A = 1 }
local FUNDO = { R = 0.05, G = 0.07, B = 0.1, A = 0.6 }
local NOITE = { R = 0.05, G = 0.07, B = 0.25, A = 0.95 }
local AMARELO = { R = 1, G = 0.88, B = 0.35, A = 1 }

local PIVO = { X = 0.5, Y = 0.5 }
local primeiroErro = false
local quadro = 0
local corPoi = nil

-- ------------------------------------------------------------------ desenho "nucleo do dragao": radar circular
-- O canvas do HUD so tem retangulo/textura/linha: o disco sai de faixas horizontais (DrawRect), os aneis e o
-- contorno de seguimentos de reta (DrawLine) e o mapa do jogo e recortado no circulo faixa a faixa (DrawTexture).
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

-- cores sRGB (0..255, como no overlay/menu) -> linear: o HUD do jogo desenha em espaco linear (MakeColor converte p/ sRGB)
local function s2l(v) if v <= 0.04045 then return v / 12.92 end return ((v + 0.055) / 1.055) ^ 2.4 end
local function srgb(r, g, b, a) return rgba(s2l(r / 255), s2l(g / 255), s2l(b / 255), a) end
local function TT(s) local f = P.T; if f then local ok, r = pcall(f, s); if ok and r ~= nil then return r end end return s end
-- maiusculas tambem para cirilico (string.upper do Lua so cobre ASCII)
local MAIUSC = { ["а"] = "А", ["б"] = "Б", ["в"] = "В", ["г"] = "Г", ["д"] = "Д", ["е"] = "Е", ["ё"] = "Ё", ["ж"] = "Ж", ["з"] = "З",
    ["и"] = "И", ["й"] = "Й", ["к"] = "К", ["л"] = "Л", ["м"] = "М", ["н"] = "Н", ["о"] = "О", ["п"] = "П", ["р"] = "Р", ["с"] = "С",
    ["т"] = "Т", ["у"] = "У", ["ф"] = "Ф", ["х"] = "Х", ["ц"] = "Ц", ["ч"] = "Ч", ["ш"] = "Ш", ["щ"] = "Щ", ["ъ"] = "Ъ", ["ы"] = "Ы",
    ["ь"] = "Ь", ["э"] = "Э", ["ю"] = "Ю", ["я"] = "Я" }
local function maiusculo(t)
    return (t:gsub("[\192-\244][\128-\191]*", function(ch) return MAIUSC[ch] or ch:upper() end))
end

-- circulo aproximado por seguimentos de reta (DrawLine)
local function anel(hud, cx, cy, r, c, th, seg)
    if not podeLinha(hud) or r <= 0 then return end
    seg = seg or 32
    local px, py = cx + r, cy
    for i = 1, seg do
        local ang = (i / seg) * math.pi * 2
        local nx, ny = cx + math.cos(ang) * r, cy + math.sin(ang) * r
        linha(hud, px, py, nx, ny, c, th)
        px, py = nx, ny
    end
end
-- triangulo preenchido por varredura horizontal (seta do jogador)
local function triFill(hud, ax, ay, bx, by, cx, cy, col, step)
    local minY = math.min(ay, by, cy)
    local maxY = math.max(ay, by, cy)
    step = step or 1.2
    local y = minY
    while y < maxY - 0.001 do
        local y1 = math.min(maxY, y + step)
        local ym = (y + y1) * 0.5
        local n, xa, xb = 0, 0, 0
        local function cruza(x1, y1e, x2, y2e)
            if (y1e <= ym and y2e > ym) or (y2e <= ym and y1e > ym) then
                local x = x1 + (x2 - x1) * ((ym - y1e) / (y2e - y1e))
                if n == 0 then xa = x elseif n == 1 then xb = x end
                n = n + 1
            end
        end
        cruza(ax, ay, bx, by); cruza(bx, by, cx, cy); cruza(cx, cy, ax, ay)
        if n >= 2 then
            local xl, xr = math.min(xa, xb), math.max(xa, xb)
            if xr - xl > 0.3 then hud:DrawRect(col, xl, y, xr - xl, (y1 - y) + 0.6) end
        end
        y = y1
    end
end

-- Approved Atlas proportions measured from reference: live terrain is 1.35:1, NW cut 12.6% width, 10% footrail.
-- The old L x L projection (2*zoom metres) remains in the middle; the two unscanned side margins are terrain only.
local ag={}
local function atlasGeom(c,VW,VH)
    local n=(not (P.menu and P.menu.aberto)) and P.reviveHudLinhas and #P.reviveHudLinhas or 0
    local es=c.escala or 1
    if ag.vw==VW and ag.vh==VH and ag.dim==c.mapaTam and ag.side==c.mapaLado and ag.alt==c.mapaAltura and ag.n==n and ag.es==es then return ag end
    ag.vw,ag.vh,ag.dim,ag.side,ag.alt,ag.n,ag.es=VW,VH,c.mapaTam,c.mapaLado,c.mapaAltura,n,es
    local s=(VH and VH>0) and VH/1080 or 1;local L=c.mapaTam*s
    local vw,vh=VW or 1920,VH or 1080;local w=math.min(1.35*L,vw-36*s)
    local b=8*s;local row=math.max(22*s,math.min(34*s,w*.08,30*s*math.max(.84,math.min(1.2,es))))
    local dedicated=false;local cap=row*math.max(1,n) -- one row per actual skill; scale shares row one
    local pw,ph=w+b*2,L+b*2+cap
    local bx=c.mapaLado=="direita" and vw-pw-16*s or 16*s
    local oldRow=math.max(27*s,math.min(44*s,w*.103),30*s*es)
    local oldCap=oldRow*(math.max(1,n)+(n>0 and (w<315*s or es>1.17) and 1 or 0))
    local by=16*s+(c.mapaAltura or 0)*math.max(0,vh-(L+b*2+oldCap)-32*s) -- retain installed map anchor, not unused footer space
    bx=math.max(6*s,math.min(bx,vw-pw-6*s));by=math.max(6*s,math.min(by,vh-ph-6*s))
    ag.s,ag.l,ag.b,ag.cap,ag.bx,ag.by,ag.row,ag.ded,ag.w=s,L,b,cap,bx,by,row,dedicated,w
    ag.x,ag.y,ag.cut=bx+b,by+b,math.min(.127*w,.18*L);ag.endcut=w*.039
    ag.drawn=false;ag.delta=(w-L)/2;ag.bands={}
    local bands=12 -- fixed cap, versus 90–206 map strips prior to Atlas
    for i=0,bands-1 do
        ag.bands[#ag.bands+1]={ag.cut-(i+.5)*ag.cut/bands,i*ag.cut/bands,ag.cut/bands}
    end
    ag.bands[#ag.bands+1]={0,ag.cut,L-ag.cut}
    return ag
end
local function caixa(c,VW,VH)
    local g=atlasGeom(c,VW,VH)
    return g.bx+g.delta,g.by,g.l,g.s,g.b,g.cap
end
function M.retangulo(VW,VH)
    local g=atlasGeom(cfg(),VW,VH)
    return g.bx,g.by,g.w+2*g.b,g.l+2*g.b+g.cap,g.s
end
function M.atlasRail(VW,VH)
    local g=atlasGeom(cfg(),VW,VH);if not g.drawn then return nil end
    return g.x,g.y+g.l,g.w,g.row,g.s,g.ded and 0 or math.min(g.w*.255,math.max(55*g.s,g.w*.205))
end
-- Narrow filled triangle: one span per level; used only on the four compass facets.
local function aTriangle(hud,c,x1,y1,x2,y2,x3,y3,n)
    local lo=math.min(y1,y2,y3);local hi=math.max(y1,y2,y3);if hi-lo<.15 then return end
    local h=(hi-lo)/n
    local function hit(xa,ya,xb,yb,y)
        if (ya<=y and y<yb) or (yb<=y and y<ya) then return xa+(xb-xa)*(y-ya)/(yb-ya) end
    end
    for i=0,n-1 do
        local y=lo+(i+.5)*h;local a=hit(x1,y1,x2,y2,y);local b=hit(x2,y2,x3,y3,y);local d=hit(x3,y3,x1,y1,y)
        if not a then a=d elseif not b then b=d end
        if a and b then hud:DrawRect(c,math.min(a,b),lo+i*h,math.max(.55,math.abs(a-b)),h+.22) end
    end
end
-- Cached positions; axes use DrawRect as well as (optional) diagonal DrawLine for reliable thin screen edges.
local function aOutline(hud,g,off,c,th,dy)
    local x,y=g.x+off,g.y+off+(dy or 0);local w,h=g.w-2*off,g.l+g.cap-2*off
    local cut=g.cut-off*.58;local e=g.endcut-off*.58
    hud:DrawRect(c,x+cut,y,w-cut,th);hud:DrawRect(c,x,y+cut,th,h-cut)
    hud:DrawRect(c,x+w-th,y,th,h-e);hud:DrawRect(c,x,y+h-th,w-e,th)
    if podeLinha(hud) then
        linha(hud,x,y+cut,x+cut,y,c,th);linha(hud,x+w-e,y+h,x+w,y+h-e,c,th)
    else
        local step=cut/18
        for i=0,17 do hud:DrawRect(c,x+i*step,y+cut-(i+1)*step,step+.1,th+step) end
        step=e/6;for i=0,5 do hud:DrawRect(c,x+w-e+i*step,y+h-(i+1)*step,step+.1,th+step) end
    end
end
local function aCompass(hud,ax,ay,r,s)
    local brass=srgb(239,208,147,1);local hi=srgb(255,230,174,1);local shadow=srgb(128,87,42,1)
    local d=r*.21
    aTriangle(hud,hi,ax,ay-r,ax,ay,ax-d,ay-d,6)
    aTriangle(hud,shadow,ax,ay-r,ax+d,ay-d,ax,ay,6)
    aTriangle(hud,brass,ax+r,ay,ax,ay,ax+d,ay-d,3)
    aTriangle(hud,shadow,ax+r,ay,ax+d,ay+d,ax,ay,3)
    aTriangle(hud,shadow,ax,ay+r,ax,ay,ax-d,ay+d,6)
    aTriangle(hud,hi,ax,ay+r,ax+d,ay+d,ax,ay,6)
    aTriangle(hud,hi,ax-r,ay,ax-d,ay-d,ax,ay,3)
    aTriangle(hud,shadow,ax-r,ay,ax,ay,ax-d,ay+d,3)
    linha(hud,ax,ay-r,ax+d,ay-d,brass,math.max(.8,s))
    linha(hud,ax-r,ay,ax-d,ay-d,brass,math.max(.8,s))
end

function M.desenhar(hud, VW, VH, cor, fonte)
    ag.drawn=false
    local c = cfg()
    quadro = quadro + 1
    if quadro % 2 == 0 or not jog.ok then lerJogador() end      -- posicao/yaw: 2 chamadas de reflexao, a cada 2 frames basta (o relogio ja atualiza 4x/s)
    if not jog.ok then return end
    local nIcones = 0
    local BX, BY, L, s, bez, cap = caixa(c, VW, VH)
    local R = L * 0.5
    local CX, CY = BX + bez + R, BY + bez + R
    local X0, Y0 = CX - R, CY - R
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
    local tm = tex[m.tex]
    if tm and not P.valid(tm) then tex[m.tex] = nil; tm = nil end

    local g=atlasGeom(c,VW,VH);local fx,fy,fw=g.x,g.y,g.w
    local ink=srgb(13,25,38,1);local brass=srgb(224,187,120,1);local tint=rgba(.48,.57,.53,1)
    local du=2*hw/L;local dv=2*hh/L
    for i=1,#g.bands do
        local z=g.bands[i];local dx,dy,ht=z[1],z[2],z[3]
        local xx,ww=fx+dx,fw-dx;local ua=u0+(xx-X0)*du;local ub=ua+ww*du
        if not tm or ua<0 or ub>1 then hud:DrawRect(ink,xx,fy+dy,ww,ht+.35*s) end
        -- At an atlas-world border, we do not wrap UVs or move the player/POIs. Missing side land stays navy.
        if tm then
            local uA,uB=math.max(ua,0),math.min(ub,1)
            if uB>uA then
                local ok,e=pcall(hud.DrawTexture,hud,tm,xx+(uA-ua)/du,fy+dy,(uB-uA)/du,ht+(i<#g.bands and .22*s or 0),
                    uA,v0+dy*dv,uB-uA,ht*dv,tint,2,1.0,false,0,PIVO)
                if not ok then
                    if not primeiroErro then primeiroErro=true;P.log("mapa: DrawTexture falhou: "..tostring(e)) end
                    tm=nil;hud:DrawRect(ink,xx,fy+dy,ww,ht+.35*s)
                end
            end
        end
    end
    -- Faceted trestle/footrail. Stack flat navy bands, not an animated gradient.
    local yb=fy+L+g.cap;local e=g.endcut
    hud:DrawRect(srgb(18,34,48,1),fx,fy+L,fw,g.cap-e)
    for i=0,5 do hud:DrawRect(srgb(13+i*.5,25+i*.5,39+i*.6,1),fx,yb-e+i*e/6,fw-(i+.5)*e/6,e/6+.2*s) end
    hud:DrawRect(srgb(39,53,65,.93),fx+2*s,fy+L+2*s,fw-4*s,math.max(1,s*1.6))
    hud:DrawRect(srgb(124,139,145,1),fx+3*s,fy+L,fw-6*s,math.max(1,s))
    local A=P.atlasHudArt
    if A and A.tex then A.frame(hud,fx,fy,fw,L+g.cap)
    else
    aOutline(hud,g,-2.1*s,srgb(9,15,20,.75),math.max(1.7,3.8*s),1.3*s)
    aOutline(hud,g,-.7*s,srgb(70,49,32,1),math.max(1.8,3.0*s))
    aOutline(hud,g,.3*s,srgb(245,207,140,1),math.max(1.45,2.1*s))
    aOutline(hud,g,2.15*s,srgb(130,100,65,1),math.max(.8,1.1*s))
    aOutline(hud,g,3.35*s,srgb(19,31,42,.94),math.max(.8,1.25*s))
    end
    -- Four small brass spurs. They mark the silhouette; they are not interactable markers.
    local tick=math.max(5*s,fw*.023)
    local function spur(x,y,dx,dy)
        hud:DrawRect(brass,dx>0 and x or x-tick,y,tick,1.3*s)
        hud:DrawRect(brass,x,dy>0 and y or y-tick,1.3*s,tick)
        linha(hud,x+dx*tick*.17,y+dy*tick*.16,x+dx*tick*.54,y+dy*tick*.51,brass,1.4*s)
    end
    spur(fx+7*s,fy+g.cut+4*s,1,1);spur(fx+fw-8*s,fy+7*s,-1,1)
    spur(fx+8*s,fy+L-7*s,1,-1);spur(fx+fw-8*s,fy+L-7*s,-1,-1)

    -- metros -> pixels
    local function tela(x, y)
        local uu = (y - m.y0) / larg
        local vv = (m.x1 - x) / alt
        return X0 + (uu - u0) / (2 * hw) * L, Y0 + (vv - v0) / (2 * hh) * L
    end
    local lim = R - 8 * s

    -- 5) pontos proximos: icones originais (pals, baus, chefes...) recortados no circulo
    local base = 26 * s
    for i = 1, nPerto do
        local e = perto[i]
        local sx, sy = tela(e[1], e[2])
        local w = base * e[5]
        if e[10] then sx = sx + e[10] * w * 1.1 end
        local dx, dy = sx - CX, sy - CY
        if dx * dx + dy * dy <= (lim - w * 0.5) * (lim - w * 0.5) then
            local t = display(e[3])
            if t and M.semGuarda and not P.valid(t) then t = nil; e[3] = nil end
            nIcones = nIcones + 1
            if t then
                if e[10] then hud:DrawRect(FUNDO, sx - w * 0.56, sy - w * 0.56, w * 1.12, w * 1.12) end
                hud:DrawTexture(t, sx - w / 2, sy - w / 2, w, w, 0, 0, 1, 1, e[6] or BRANCO, 2, 1.0, false, 0.0, PIVO)
                if e[9] then                                  -- so nasce a noite: lua no canto superior direito
                    local bs = (w >= 20 * s) and math.max(w * 0.42, 14 * s) or (w * 0.55)
                    local u = bs / 6
                    local bx, by = sx + w * 0.5 - bs * 0.8, sy - w * 0.5 - bs * 0.2
                    hud:DrawRect(NOITE, bx, by, bs, bs)
                    hud:DrawRect(AMARELO, bx + 2 * u, by + 1 * u, 2 * u, u)
                    hud:DrawRect(AMARELO, bx + 1 * u, by + 2 * u, u, 3 * u)
                    hud:DrawRect(AMARELO, bx + 2 * u, by + 5 * u, 2 * u, u)
                end
                if e[7] then                                  -- concluido: selo verde com visto
                    local bw = w * (e[11] and 0.42 or 0.6)
                    local u = bw * 0.15
                    local bx, by = sx + w * 0.02, sy + w * 0.02
                    hud:DrawRect(VERDE, bx, by, bw, bw)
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

    -- 6) jogador: icone original girado pelo yaw da camera (0 = norte); sem aneis piscando
    local sx, sy = tela(jog.x, jog.y)
    local tp = tex[TP]
    if tp and not P.valid(tp) then tex[TP] = nil; tp = nil end
    do
        local w = 34 * s
        if tp then
            hud:DrawTexture(tp, sx - w / 2, sy - w / 2, w, w, 0, 0, 1, 1, BRANCO, 2, 1.0, false, jog.yaw, PIVO)
        else
            hud:DrawRect(cor.ouro or BRANCO, sx - 5 * s, sy - 5 * s, 10 * s, 10 * s)
        end
    end

    -- Gold four-point navigation rose at NW; N is drawn with actual serif strokes (no custom texture/font required).
    local cx=fx+fw*.124;local cy=fy+fw*.096;local rr=math.max(10*s,fw*.043)
    if A and A.tex then
        local scale=fw/500
        A.image(hud,"compass",cx-30*.82*scale,cy-40*.82*scale,94*.82*scale,71*.82*scale)
    else
    aCompass(hud,cx,cy,rr,s)
    local nx,ny=cx+rr*.98,cy-rr*1.18
    local ns=rr*.68;local sw=math.max(.8,ns*.105);local nr=srgb(255,230,182,1)
    if podeLinha(hud) then
        local xx=nx+ns*.78
        hud:DrawRect(nr,nx,ny,sw,ns);hud:DrawRect(nr,xx,ny,sw,ns)
        linha(hud,nx+sw*.5,ny,xx+sw*.5,ny+ns,nr,sw*1.35)
        for _,ex in ipairs({nx,xx}) do
            hud:DrawRect(nr,ex-2*sw,ny,4.7*sw,sw*.82)
            hud:DrawRect(nr,ex-2*sw,ny+ns-sw*.65,4.7*sw,sw*.82)
        end
    else hud:DrawText("N",nr,nx,ny,fonte,1.01*s,false) end
    end
    -- Subdued cardinal labels with a one-pixel shadow, never black boxes over the field.
    local fc=.68*s
    local function card(t,x,y)
        local ww,hh=medirTxt(hud,t,fonte,fc);if not ww then ww=larguraTxt(t,fc);hh=20*fc end
        local tx,ty=x-ww*.5,y-hh*.5
        hud:DrawText(t,srgb(12,21,28,.98),tx+s,ty+s,fonte,fc,false)
        hud:DrawText(t,srgb(223,206,171,.95),tx,ty,fonte,fc,false)
    end
    card("E",fx+fw-11*s,CY);card("W",fx+11*s,CY);card("S",CX,fy+L-12*s)
    local ru=P.i18n and P.i18n.carregado=="ru"
    -- Current radius (not a line of arbitrary physical length). A compact compass-divider glyph denotes radius.
    local zoom=string.format(ru and "%d м" or "%d m",c.mapaZoom)
    local fs=math.max(.6*s,math.min(1.03*s,g.row/26));local zw,zh=medirTxt(hud,zoom,fonte,fs)
    if not zw then zw=larguraTxt(zoom,fs)*1.31;zh=22*fs end
    local zy=fy+L+(g.ded and g.n*g.row or 0);local right=fx+fw-9*s
    local zx=right-zw;local zcol=srgb(244,230,201,1)
    if A and A.tex and A.height==1024 and A.radius3 then
        local px=math.min(16*s,g.row*.49);local nw=A.radius3(hud,zoom,nil,0,px,fonte,zcol);zx=right-nw;A.radius3(hud,zoom,zx,zy+g.row*.5,px,fonte,zcol)
    elseif A and A.tex then
        local nf=math.min(16*s,g.row*.48,fw*.040)/29
        local nw=A.number(hud,zoom,0,0,nf,zcol,true)
        zx=right-nw;A.number(hud,zoom,zx,zy+g.row*.5,nf,zcol)
    else hud:DrawText(zoom,zcol,zx,zy+(g.row-zh)*.5,fonte,fs,false) end
    -- Same right-hand "scale" silhouette as the artwork, but with a radial arrow instead of a misleading linear ruler.
    local gx=zx-7*s;local gy=zy+g.row*.56
    local rsv=math.min(fw*.255,math.max(55*s,fw*.205));local measure=math.max(0,math.min(16*s,fw*.036,gx-(fx+fw-rsv+4*s)))
    if measure>3*s then
    linha(hud,gx-measure,gy,gx,gy,zcol,1.1*s)
    hud:DrawRect(zcol,gx-1*s,gy-3*s,1.05*s,3.8*s)
    hud:DrawRect(zcol,gx-measure,gy-3*s,1.05*s,3.8*s)

    end
    if g.n>0 and not g.ded then
        local res=math.min(fw*.255,math.max(55*s,fw*.205))
        hud:DrawRect(srgb(131,144,149,.94),fx+fw-res,zy+g.row*.18,math.max(1,s),g.row*.64)
    end

    ag.drawn=true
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
        return display((extra and extra ~= "" and retratoDe(extra)) or pedirTex(GENERICO_CHEFE))
    end
    return display(pedirTex(iconeDe(cat, extra)))
end
function M.versaoColetados() return nColetados end

-- linhas de estatistica para a aba
function M.info() return P.TF("%d points, %d nearby, %d collected hidden", nPontos, nPerto, nColetados) end
function M.contagens() return nPontos, nPerto, nColetados end
function M.refazer() proximaLista = 0 end
