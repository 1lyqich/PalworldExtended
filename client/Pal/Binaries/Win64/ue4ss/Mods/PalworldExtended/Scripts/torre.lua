-- Torre das Provacoes (no jogo: Endless Gauntlet). Um "NPC" num ponto fixo do mapa: chegando perto, a tecla Y abre a janela da
-- Torre (andares 1 a 100; o 1 libera o 2, e assim por diante). Ao iniciar, voce vai para uma das arenas, enfrenta 3
-- ondas de pals do nivel do andar e, vencendo, ganha almas de pal e volta ao NPC. Perde se morrer ou se o tempo
-- acabar; os pals do evento somem. Progresso em ue4ss/Mods/PWE_torre.lua. Configuracao: dados_torre.lua (launcher).
local P = PWE
local ok, T = pcall(require, "dados_torre")
if not ok or type(T) ~= "table" or type(T.arenas) ~= "table" or #T.arenas == 0 then
    P.log("torre: dados_torre.lua ausente ou sem arenas (desligada)")
    return
end
local ANDARES = T.andares or 100
local ONDAS = T.ondas or 3
local POR_ONDA = T.porOnda or 30
local TEMPO = T.tempo or 600
local POOL = T.pool or {}
local ALFAS = T.alfas or {}

P.torre = { ativo = false, andar = 1, onda = 0, msg = "" }
local S = P.torre
local prog, salvar = P.progSave("PWE_torre", function(p)        -- progresso por save
    p.liberado = math.max(1, tonumber(p.liberado) or 1)
    p.vitorias = p.vitorias or {}
end)
function P.torreLiberado() return prog.liberado end
function P.torreVitorias(n) return prog.vitorias[n] or 0 end

-- ------------------------------------------------------------------ regras do andar
function P.torreNivel(n)
    local a, b = T.nivelMin or 80, T.nivelMax or 200
    return math.max(1, math.min(255, math.floor(a + (n - 1) * (b - a) / math.max(1, ANDARES - 1) + 0.5)))
end
-- fichas da arena (BattleTicket) por andar: pontos de referencia, crescimento geometrico entre eles
local REF = T.fichas or { { 1, 100 }, { 10, 1000 }, { 20, 3000 }, { 30, 11000 }, { 40, 25000 }, { 50, 55000 },
                          { 60, 90000 }, { 70, 155000 }, { 80, 245000 }, { 90, 400000 }, { 100, 1000000 } }
function P.torreFichas(n)
    for i = 2, #REF do
        local a, b = REF[i - 1], REF[i]
        if n <= b[1] then
            local f = (n - a[1]) / math.max(1, b[1] - a[1])
            local v = a[2] * (b[2] / a[2]) ^ f
            local arred = v >= 10000 and 1000 or (v >= 1000 and 100 or 10)
            return math.floor(v / arred + 0.5) * arred
        end
    end
    return REF[#REF][2]
end
-- ouro dos andares de chefe raid (10, 20 ... 100): crescimento geometrico de ouroMin a ouroMax
function P.torreOuro(n)
    if n % 10 ~= 0 then return 0 end
    local a, b = T.ouroMin or 1000000, T.ouroMax or 100000000
    local k, tot = n // 10, math.max(1, ANDARES // 10)
    local v = a * (b / a) ^ ((k - 1) / math.max(1, tot - 1))
    local arred = v >= 10000000 and 1000000 or 100000
    return math.floor(v / arred + 0.5) * arred
end
function P.torrePremio(n, primeira)
    local mult = primeira and (T.primeira or 3) or 1
    local r = { { "BattleTicket", P.torreFichas(n) * mult } }
    local ouro = P.torreOuro(n)
    if ouro > 0 then r[#r + 1] = { "Money", ouro } end
    -- Passive Enhancer: do stage 25 (1) ao 100 (1.000), crescendo em curva
    if n >= 25 and P.D and P.dadosGraus and P.dadosGraus.item then
        r[#r + 1] = { P.dadosGraus.item, math.max(1, math.floor(1000 ^ ((n - 25) / 75) + 0.5)) }
    end
    return r
end
function P.torreDesbloquearTudo()
    prog.liberado = ANDARES
    salvar()
    P.aviso("Endless Gauntlet: all stages unlocked (test)", 3,false,{kind="arena",phase="progress"})
end
local NOME_ALMA = { BattleTicket = "Arena Tokens", Money = "Gold", PWE_PassiveEnhancer = "Passive Enhancer" }
function P.torreNomeItem(id) return NOME_ALMA[id] or id end

-- ------------------------------------------------------------------ utilidades
local util = nil
local function U() if not P.valid(util) then util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end) end return util end
local function eu()
    local _, a = P.jogadorIP()
    if P.valid(a) then return a end
    local pc = P.controle()
    return pc and P.safe(function() return pc.Pawn end) or nil
end
local function pos(a)
    local v = P.safe(function() return a:K2_GetActorLocation() end)
    if not v then return nil end
    return { X = P.num(P.safe(function() return v.X end)), Y = P.num(P.safe(function() return v.Y end)), Z = P.num(P.safe(function() return v.Z end)) }
end
local function dist2(a, b) return (a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2 + (a.Z - b.Z) ^ 2 end
local function teleportar(x, y, z, yaw)
    local a = eu()
    if not P.valid(a) or not P.valid(U()) then return false end
    local h = math.rad(yaw or 0) / 2
    local q = { X = 0.0, Y = 0.0, Z = math.sin(h), W = math.cos(h) }
    local okT = pcall(function() util:Teleport(a, { X = x, Y = y, Z = z }, q, true, false) end)
    if not okT then okT = pcall(function() a:K2_SetActorLocation({ X = x, Y = y, Z = z }, false, {}, true) end) end
    return okT
end
local function morto(ator)
    if not P.valid(ator) then return true end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) then return true end
    if P.safe(function() return ip:IsDead() end) == true then return true end
    local hp = P.num(P.safe(function() return ip:GetHP().Value end))
    return hp ~= nil and hp <= 0
end
local function chave(a) return P.safe(function() return a:GetAddress() end) or tostring(a) end
-- faz o pal mirar o jogador (alvo de inimigo + odio no maximo)
local function provocar(ator)
    local a = eu()
    if not (P.valid(ator) and P.valid(a)) then return end
    if P.acordar then pcall(P.acordar, ator) end                     -- nascidos a noite vem dormindo
    local c = P.safe(function() return ator:GetController() end) or P.safe(function() return ator.Controller end)
    if not P.valid(c) then return end
    pcall(function() c:AddTargetPlayer_ForEnemy(a) end)
    local h = P.safe(function() return c:GetHateSystem() end)
    if P.valid(h) then pcall(function() h:ChangeHate(a, 100000.0) end) end
end
-- quem ficou longe da arena (caiu, nasceu fora, fugiu) e trazido para perto de voce
local function puxar(ator)
    local a = eu()
    local p = a and pos(a)
    if not p or not P.valid(U()) then return end
    local ang = math.random() * 2 * math.pi
    local x, y = p.X + math.cos(ang) * 600, p.Y + math.sin(ang) * 600
    if not pcall(function() util:Teleport(ator, { X = x, Y = y, Z = p.Z + 100 }, { X = 0, Y = 0, Z = 0, W = 1 }, true, false) end) then
        pcall(function() ator:K2_SetActorLocation({ X = x, Y = y, Z = p.Z + 100 }, false, {}, true) end)
    end
end

-- ------------------------------------------------------------------ pals do evento
S.mobs = {}          -- chave -> ator
S.pedidos = {}       -- especie -> quantos faltam marcar
local janela = 0
function P.torreIgnora(ator) return (P.bonecoEh and P.bonecoEh(ator)) or S.mobs[chave(ator)] ~= nil or (S.ativo and P.agora() < janela) end

P.ouvintesNPC[#P.ouvintesNPC + 1] = function(ator)
    if not S.ativo or P.agora() > janela then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) or P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return end
    if P.num(P.safe(function() return ip:GetGroupType() end)) == 4 then return end      -- seus pals
    local p = pos(ator)
    if not (p and S.arena) or dist2(p, S.arena) > (T.raioMarcar or 8000) ^ 2 then return end
    if S.mobs[chave(ator)] then return end
    S.mobs[chave(ator)] = ator
    S.marcados = S.marcados + 1
    P.noJogo(function()
        -- a forca do evento ja vem na linha do pal (TWP_/TWA_); so corrige o nivel se o spawner nao o aplicou
        local nat = P.num(P.safe(function() return ip:GetLevel() end))
        if nat ~= S.nivel and P.mundoForcarNivel then P.mundoForcarNivel(ator, S.nivel) end
        if P.valid(U()) then pcall(function() util:SetHPByRateToCharacter(ator, 1.0) end) end
    end)
    S.provocarEm = P.agora() + 1.5
end

local function sortear(lista)
    if #lista == 0 then return nil end
    return lista[math.random(1, #lista)]
end

-- spawn: um "spawner" de pals do proprio jogo por grupo, colocado em volta do centro da arena. O grupo dele e
-- reescrito para a especie/nivel/quantidade do andar e o spawn e forcado (sem depender da distancia).
local CLASSE_PKG = "/Game/Pal/Blueprint/Spawner/SheetsVariant/BP_PalSpawner_Sheets_1_1_plain_begginer"
local CLASSE = CLASSE_PKG .. ".BP_PalSpawner_Sheets_1_1_plain_begginer_C"
S.spawners = {}
local clsCache = nil
local function classeSpawner()
    if P.valid(clsCache) then return clsCache end
    local c = P.safe(function() return StaticFindObject(CLASSE) end)
    if not P.valid(c) and type(LoadAsset) == "function" then
        pcall(LoadAsset, CLASSE_PKG)
        c = P.safe(function() return StaticFindObject(CLASSE) end)
        if not P.valid(c) then pcall(LoadAsset, CLASSE); c = P.safe(function() return StaticFindObject(CLASSE) end) end
    end
    if not P.valid(c) then                                       -- pega a classe de um spawner que ja existe no mapa
        for _, nome in ipairs({ "BP_PalSpawner_Standard_C", "PalNPCSpawnerBase" }) do
            local lista = P.safe(function() return FindAllOf(nome) end) or {}
            for _, sp in ipairs(lista) do
                local k = P.safe(function() return sp:GetClass() end)
                local nm = k and (P.safe(function() return k:GetFullName() end) or "") or ""
                if P.valid(k) and nm:find("BP_PalSpawner_Sheets", 1, true) then c = k; break end
                if P.valid(k) and not P.valid(c) and nm:find("BP_PalSpawner_Standard", 1, true) then c = k end
            end
            if P.valid(c) then break end
        end
        if P.valid(c) then P.log("torre: classe do spawner: " .. tostring(P.safe(function() return c:GetFullName() end))) end
    end
    clsCache = P.valid(c) and c or nil
    return clsCache
end
local function mundo()
    local a = eu()
    return a and P.safe(function() return a:GetWorld() end) or nil
end
local function reescreverGrupos(sp, id, n, nivel)
    local feitos = 0
    pcall(function()
        local lista = sp.SpawnGroupList
        local tot = P.num(P.safe(function() return #lista end)) or 0
        for i = 1, tot do
            local g = lista[i]
            local pal = g.PalList
            local np = P.num(P.safe(function() return #pal end)) or 0
            for j = 1, np do
                local e = pal[j]
                if j == 1 then
                    e.PalId.Key = FName(id)
                    e.Level, e.Level_Max, e.Num, e.Num_Max = nivel, nivel, n, n
                else
                    e.Num, e.Num_Max = 0, 0
                end
            end
            pcall(function() g.OnlyTime = 0 end)
            pcall(function() g.OnlyWeather = 0 end)
            feitos = feitos + 1
        end
    end)
    return feitos
end
local function criarGrupo(cls, w, x, y, z, id, n)
    local sp = P.safe(function() return w:SpawnActor(cls, { X = x, Y = y, Z = z }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
    if not P.valid(sp) then return nil, "SpawnActor falhou" end
    if P.marcarSpawnerEvento then P.marcarSpawnerEvento(sp) end
    S.spawners[#S.spawners + 1] = sp
    local nota = {}
    nota[#nota + 1] = "grupos=" .. reescreverGrupos(sp, id, n, S.nivel)
    local ids = {}
    for _ = 1, n do ids[#ids + 1] = FName(id) end
    nota[#nota + 1] = "createGroup=" .. tostring(pcall(function() sp:RequestCreateGroup(ids) end))
    nota[#nota + 1] = "byOutside=" .. tostring(pcall(function() sp:SpawnRequest_ByOutside(true) end))
    return sp, table.concat(nota, " ")
end
-- o "NPC" da Torre: so a aparencia de um morador do jogo, andando em volta do ponto (boneco.lua)
if T.npc and P.bonecoNovo then
    S.boneco = P.bonecoNovo({ nome = "torre", x = T.npc.x, y = T.npc.y, z = T.npc.z, yaw = T.npc.yaw, raio = T.npcRaio or 400,
                              aparencia = { T.npcAparencia or "Male_Soldier03" } })
end

local function chamarOnda()
    S.onda = S.onda + 1
    S.pedidos, S.marcados, S.esperados = {}, 0, 0
    local cls, w = classeSpawner(), mundo()
    if not (cls and P.valid(w)) then
        P.log("torre: sem classe de spawner (" .. tostring(cls) .. ") ou mundo (" .. tostring(w) .. ")")
        return false
    end
    local grupos = {}
    local especies = T.especiesPorOnda or 5
    local cada = math.max(1, math.floor(POR_ONDA / especies))
    local ti = 1                                                -- forca do andar: linha _T<tier> do nivel (perfil do cerco)
    for i, m in ipairs(T.tierMin or {}) do if S.nivel >= m then ti = i end end
    local function comTier(id) return (id and T.tierMin) and (id .. "_T" .. ti) or id end
    for _ = 1, especies do grupos[#grupos + 1] = { comTier(sortear(POOL)), cada } end
    local raid = nil
    if S.onda == ONDAS and S.andar % 10 == 0 then                -- andar de chefe: um chefe raid na ultima onda
        raid = sortear(T.raids or {})
        if not raid then
            for _ = 1, (T.alfasChefe or 3) do grupos[#grupos + 1] = { comTier(sortear(ALFAS)), 1 } end
        end
    end
    janela = P.agora() + 15
    local raio = T.raioSpawn or 900
    for i, g in ipairs(grupos) do
        local id, n = g[1], g[2]
        if id then
            local ang = (i - 1) / #grupos * 2 * math.pi
            local x, y = S.arena.X + math.cos(ang) * raio, S.arena.Y + math.sin(ang) * raio
            local sp, nota = criarGrupo(cls, w, x, y, S.arena.Z + 150, id, n)
            S.esperados = S.esperados + n
            if i == 1 or not sp then P.log("torre: spawner " .. id .. " -> " .. tostring(nota)) end
        end
    end
    if raid then
        -- o chefe raid tem spawner proprio: modelo carregado antes, grupo criado 2,5 s depois
        local ang = math.rad(S.arenaYaw or 0)
        local sp = P.safe(function() return w:SpawnActor(cls, { X = S.arena.X + math.cos(ang) * 1200, Y = S.arena.Y + math.sin(ang) * 1200, Z = S.arena.Z + 300 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
        if P.valid(sp) then
            if P.marcarSpawnerEvento then P.marcarSpawnerEvento(sp) end
            S.spawners[#S.spawners + 1] = sp
            reescreverGrupos(sp, raid, 1, S.nivel)
            pcall(function() sp:SetIgnoreRandomizer(true) end)
            pcall(function() sp:RequestPreloadCharacterBPs() end)
            S.criarRaid = { sp = sp, id = raid, em = P.agora() + 2.5 }
            S.esperados = S.esperados + 1
            janela = P.agora() + 20
            P.log("torre: chefe raid " .. raid .. " (nivel " .. S.nivel .. ")")
            P.aviso("RAID BOSS incoming!", 4,false,{kind="arena",phase="warning"})
        end
    end
    S.ondaEm = P.agora()
    S.reforco = P.agora() + 5                                   -- se nada aparecer em 5 s, tenta o sorteio do spawner
    P.log(string.format("torre: andar %d onda %d/%d - %d pals em %d grupos (nivel %d)", S.andar, S.onda, ONDAS, S.esperados, #grupos, S.nivel))
    P.aviso(string.format("Stage %d - Wave %d/%d", S.andar, S.onda, ONDAS), 4,false,{kind="arena",phase="progress"})
    return true
end
local function reforcar()
    local n = 0
    for _, sp in ipairs(S.spawners) do
        if P.valid(sp) then
            local okL = pcall(function() sp:RequestLottery() end)
            local okS = pcall(function() sp:SpawnRequest_ByOutside(true) end)
            local okB = pcall(function() sp["Lottery and Spawn Reauest"](sp) end)
            if n == 0 then P.log(string.format("torre: reforco lottery=%s byOutside=%s lotterySpawn=%s", tostring(okL), tostring(okS), tostring(okB))) end
            n = n + 1
        end
    end
end
local function apagarSpawners()
    for _, sp in ipairs(S.spawners) do
        if P.valid(sp) then
            pcall(function() sp:RequestDespawn() end)
            pcall(function() sp:K2_DestroyActor() end)
        end
    end
    S.spawners = {}
end

local function limpar()
    for k, a in pairs(S.mobs) do
        if P.valid(a) and not morto(a) then pcall(function() a:K2_DestroyActor() end) end
        S.mobs[k] = nil
    end
end
local function vivos()
    local n = 0
    for k, a in pairs(S.mobs) do
        if morto(a) then S.mobs[k] = nil else n = n + 1 end
    end
    return n
end
local function voltar()
    local v = T.npc or S.origem
    if not v then return end
    S.volta = { v = v, em = P.agora() + 1.0, tent = 0 }
end
local function voltaTick()
    local V = S.volta
    if not V or P.agora() < V.em then return end
    local a = eu()
    local p = a and pos(a)
    if p and dist2(p, { X = V.v.x, Y = V.v.y, Z = V.v.z }) < 3000 ^ 2 then
        P.log("torre: de volta ao NPC")
        S.volta = nil
        return
    end
    V.tent = V.tent + 1
    if V.tent > 6 then P.log("torre: nao consegui te levar de volta ao NPC"); S.volta = nil; return end
    local okT = teleportar(V.v.x, V.v.y, V.v.z + 100, V.v.yaw)
    P.log("torre: teleporte de volta, tentativa " .. V.tent .. " -> " .. tostring(okT))
    V.em = P.agora() + 3.0
end

-- XP do mundo reduzida enquanto o evento roda (o valor original fica no arquivo de progresso: se o jogo fechar no
-- meio do andar, e restaurado ao carregar)
local function opcoes()
    local sub = P.safe(function() return FindFirstOf("PalOptionSubsystem") end)
    if not P.valid(sub) then return nil end
    local ws = P.safe(function() return sub.OptionWorldSettings end)
    return ws
end
local function xpEvento(ligar)
    local ws = opcoes()
    if not ws then return end
    if ligar and (T.xpEvento or 1) == 1 then return end   -- XP normal: nao mexe no ExpRate
    if ligar then
        local atual = P.num(P.safe(function() return ws.ExpRate end))
        if not atual then return end
        if not prog.xpOriginal then prog.xpOriginal = atual; salvar() end
        pcall(function() ws.ExpRate = prog.xpOriginal * (T.xpEvento or 1) end)
    elseif prog.xpOriginal then
        pcall(function() ws.ExpRate = prog.xpOriginal end)
        prog.xpOriginal = nil
        salvar()
    end
end

local function terminar(venceu, motivo)
    S.ativo = false
    xpEvento(false)
    limpar()
    apagarSpawners()
    if venceu then
        local primeira = (prog.vitorias[S.andar] or 0) == 0
        local inv = P.safe(function() return P.controle().PlayerState.InventoryData end)
        local txt = {}
        local mm = P.maestria and P.maestria.mult("gauntlet") or 1
        for _, it in ipairs(P.torrePremio(S.andar, primeira)) do
            local qtd = math.max(1, math.floor(it[2] * mm + 0.5))
            if P.valid(inv) then
                local resta = qtd
                while resta > 0 do
                    local q = math.min(resta, 99999999)
                    pcall(function() inv:AddItem_ServerInternal(FName(it[1]), q, false, 0.0, true) end)
                    resta = resta - q
                end
            end
            txt[#txt + 1] = P.TF("%d %s", qtd, P.T(P.torreNomeItem(it[1])))
        end
        if P.maestria then P.maestria.xp("gauntlet", nil, "andar " .. S.andar) end
        prog.vitorias[S.andar] = (prog.vitorias[S.andar] or 0) + 1
        if primeira and P.conquerer and (S.andar % 3 == 0 or S.andar == ANDARES) then P.conquerer.registrar("endless", tostring(S.andar), 1) end
        if S.andar >= prog.liberado and S.andar < ANDARES then prog.liberado = S.andar + 1 end
        salvar()
        S.msg = P.TF("Stage %d cleared! %s", S.andar, table.concat(txt, ", "))
        P.aviso(S.msg, 8,false,{kind="arena",phase="progress"})
        P.log("torre: vitoria no andar " .. S.andar .. " (" .. table.concat(txt, ", ") .. ")")
        voltar()
    else
        S.msg = P.TF("Stage %d failed (%s)", S.andar, P.T(motivo))
        P.aviso(S.msg, 6,false,{kind="arena",phase="progress"})
        P.log("torre: derrota no andar " .. S.andar .. " - " .. motivo)
        if motivo ~= "you died" then voltar() end
    end
end

function P.torreIniciar(n)
    if S.ativo or (P.glad and P.glad.ativo) then return end
    n = math.max(1, math.min(prog.liberado, n or prog.liberado))
    local a = eu()
    local p = a and pos(a)
    if not p then return end
    local ar = T.arenas[math.random(1, #T.arenas)]
    S.ativo, S.andar, S.onda, S.nivel = true, n, 0, P.torreNivel(n)
    P.noJogo(function() xpEvento(true) end)
    S.origem = { x = p.X, y = p.Y, z = p.Z, yaw = 0 }
    S.arena = { X = ar.x, Y = ar.y, Z = ar.z }
    S.arenaYaw = ar.yaw or 0
    S.criarRaid = nil
    S.fim = P.agora() + TEMPO
    S.mobs = {}
    if P.ui and P.menu.aberto then P.ui.fechar() end
    P.noJogo(function()
        teleportar(ar.x, ar.y, ar.z + 100, ar.yaw)
        S.chamarEm = P.agora() + 6                               -- da tempo do mapa carregar antes da primeira onda
    end)
    P.log(string.format("torre: andar %d iniciado (nivel %d, arena %.0f %.0f %.0f)", n, S.nivel, ar.x, ar.y, ar.z))
end
function P.torreDesistir() if S.ativo then terminar(false, "gave up") end end

-- ------------------------------------------------------------------ relogio (chamado 4x por segundo)
local batidas = 0
function P.torreTick()
    batidas = batidas + 1
    voltaTick()
    if not S.ativo and prog.xpOriginal and batidas % 20 == 0 then xpEvento(false) end   -- jogo fechado no meio do andar
    if not S.ativo then
        if S.boneco and batidas % 2 == 0 then pcall(S.boneco.tick) end
        -- perto do NPC: dica na tela
        if T.npc and batidas % 4 == 0 then
            local a = eu()
            local p = a and pos(a)
            S.pertoNPC = p and dist2(p, { X = T.npc.x, Y = T.npc.y, Z = T.npc.z }) < (T.raioNPC or 400) ^ 2 or false
            if S.pertoNPC and not P.menu.aberto then if P.alerts then P.alerts.setStatus("[Y / 2x L3] Endless Gauntlet",1.2,{kind="arena",phase="progress",key="torre"}) else P.toast = { t = "[Y / 2x L3] Endless Gauntlet", ate = P.agora() + 1.2 } end end
        end
        return
    end
    if S.chamarEm and P.agora() >= S.chamarEm then
        S.chamarEm = nil
        if not chamarOnda() then
            S.tentativas = (S.tentativas or 0) + 1
            if S.tentativas >= 5 then terminar(false, "spawn failed") return end
            S.onda = S.onda - 1
            S.chamarEm = P.agora() + 2
        else
            S.tentativas = 0
        end
        return
    end
    if S.criarRaid and P.agora() >= S.criarRaid.em then
        local C = S.criarRaid
        S.criarRaid = nil
        if P.valid(C.sp) then
            local okC = pcall(function() C.sp:RequestCreateGroup({ FName(C.id) }) end)
            P.log("torre: criar chefe raid " .. C.id .. " -> " .. tostring(okC))
        end
    end
    if batidas % 2 ~= 0 then return end
    -- a cada 3 s: todos os pals do evento miram voce; quem esta longe da arena e trazido
    if (S.provocarEm and P.agora() >= S.provocarEm) or batidas % 12 == 0 then
        S.provocarEm = nil
        local raio2 = (T.raioArena or 2500) ^ 2
        for _, m in pairs(S.mobs) do
            if not morto(m) then
                provocar(m)
                local pm = pos(m)
                if pm and dist2(pm, S.arena) > raio2 then puxar(m) end
            end
        end
    end
    local ip = P.jogadorIP()
    if ip and (P.safe(function() return ip:IsDead() end) == true) then terminar(false, "you died"); return end
    if P.agora() > S.fim then terminar(false, "time is up"); return end
    if S.reforco and P.agora() > S.reforco then
        S.reforco = nil
        if S.marcados == 0 then reforcar() end
    end
    if S.ondaEm and P.agora() > janela then
        local n = vivos()
        if S.marcados == 0 and P.agora() > janela then
            P.log("torre: nenhum pal da onda apareceu (o pedido de spawn nao funcionou)")
            terminar(false, "spawn failed")
            return
        end
        if n == 0 then
            if S.onda >= ONDAS then terminar(true) return end
            apagarSpawners()
            S.ondaEm = nil
            S.chamarEm = P.agora() + (T.pausa or 4)
            P.aviso(string.format("Wave %d cleared!", S.onda), 3,false,{kind="arena",phase="progress"})
        end
        local resta = math.max(0, math.floor(S.fim - P.agora()))
        if P.alerts then P.alerts.setStatus(string.format("Stage %d  |  Wave %d/%d  |  %d left  |  %d:%02d", S.andar, S.onda, ONDAS, n, resta // 60, resta % 60),1.2,{kind="arena",phase="progress",key="torre"}) else P.toast = { t = string.format("Stage %d  |  Wave %d/%d  |  %d left  |  %d:%02d", S.andar, S.onda, ONDAS, n, resta // 60, resta % 60), ate = P.agora() + 1.2 } end
    end
end

-- ------------------------------------------------------------------ teclas
RegisterKeyBind(Key.Y, function()
    if S.ativo or not P.ui then return end
    if P.menu and P.menu.aberto and P.ui.aba == 11 then return end
    if S.pertoNPC then P.ui.abrirTorre() end
end)


P.log(string.format("torre: %d arenas, %d especies, andar liberado %d%s", #T.arenas, #POOL, prog.liberado, T.npc and "" or " (sem NPC: Shift+F10)"))
