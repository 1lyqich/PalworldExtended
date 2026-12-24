-- The Last Gladiator. Um "NPC" num ponto fixo: chegando perto, a tecla Y abre a janela do evento (5 desafios; o 1
-- libera o 2, e assim por diante). Ao iniciar, voce vai para a arena e enfrenta um campeao humano com status de raid
-- (linhas GLAD_n do DT_PalHumanParameter, geradas pelo launcher). Vencendo, ganha 1 schematic de joia Legend (+ chance de schematic God) e volta
-- ao NPC. Perde se morrer ou se o tempo acabar. Progresso em ue4ss/Mods/PWE_gladiador.lua.
-- Configuracao: dados_gladiador.lua (launcher, extended_conteudo/gladiador.json).
local P = PWE
local ok, G = pcall(require, "dados_gladiador")
if not ok or type(G) ~= "table" or type(G.niveis) ~= "table" or #G.niveis == 0 or not G.arena then
    P.log("gladiador: dados_gladiador.lua ausente ou sem arena (desligado)")
    return
end
local NIVEIS = G.niveis
local TEMPO = G.tempo or 600
local JOIAS = G.joias or {}                      -- schematics das joias Legend (1 garantido por vitoria)
local GOD = G.godJoias or {}                      -- schematics das joias God (chance por nivel)
local CHANCE_GOD = G.chanceGod or { 1, 3, 5, 7, 9 }

P.glad = { ativo = false, n = 1, msg = "" }
local S = P.glad
local prog, salvar = P.progSave("PWE_gladiador", function(p)    -- progresso por save
    p.liberado = math.max(1, math.min(#NIVEIS, tonumber(p.liberado) or 1))
    p.vitorias = p.vitorias or {}
end)
function P.gladLiberado() return prog.liberado end
function P.gladVitorias(n) return prog.vitorias[n] or 0 end
function P.gladNiveis() return NIVEIS end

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
local function idDe(ator) return P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter.SaveParameter.CharacterID:ToString() end) end
local function morto(ator)
    if not P.valid(ator) then return true end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) then return true end
    if P.safe(function() return ip:IsDead() end) == true then return true end
    local hp = P.num(P.safe(function() return ip:GetHP().Value end))
    return hp ~= nil and hp <= 0
end
local function chave(a) return P.safe(function() return a:GetAddress() end) or tostring(a) end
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
local function puxar(ator)
    local a = eu()
    local p = a and pos(a)
    if not p or not P.valid(U()) then return end
    local ang = math.random() * 2 * math.pi
    local x, y = p.X + math.cos(ang) * 700, p.Y + math.sin(ang) * 700
    if not pcall(function() util:Teleport(ator, { X = x, Y = y, Z = p.Z + 100 }, { X = 0, Y = 0, Z = 0, W = 1 }, true, false) end) then
        pcall(function() ator:K2_SetActorLocation({ X = x, Y = y, Z = p.Z + 100 }, false, {}, true) end)
    end
end

-- ------------------------------------------------------------------ campeoes do evento
S.mobs = {}
local function ehGlad(id) return type(id) == "string" and id:sub(1, 5) == "GLAD_" end
-- o mundo (escala de nivel) nunca mexe nos campeoes nem no boneco
do
    local antes = P.torreIgnora
    P.torreIgnora = function(ator)
        if antes and antes(ator) then return true end
        if P.bonecoEh and P.bonecoEh(ator) then return true end
        return ehGlad(idDe(ator))
    end
end

P.ouvintesNPC[#P.ouvintesNPC + 1] = function(ator)
    if not S.ativo or not S.id then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) then return end
    local cid = P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
    if cid ~= S.id and cid ~= S.idAlt then
        -- qualquer outra coisa que nasca na arena durante o evento (ex.: o grupo original do spawner) e apagada no fim
        if P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return end
        if P.num(P.safe(function() return ip:GetGroupType() end)) == 4 then return end
        local p = pos(ator)
        if p and S.arenaV and dist2(p, S.arenaV) < (G.raioArena or 2500) ^ 2 * 4 then
            S.extras[chave(ator)] = ator
            P.log("gladiador: na arena apareceu " .. tostring(cid) .. " (nao e o campeao, apagado)")
            P.noJogo(function() pcall(function() ator:K2_DestroyActor() end) end)
        end
        return
    end
    if S.mobs[chave(ator)] then return end
    S.mobs[chave(ator)] = ator
    S.marcados = S.marcados + 1
    P.noJogo(function()
        if P.mundoForcarNivel then P.mundoForcarNivel(ator, S.nivel) end
        if P.valid(U()) then pcall(function() util:SetHPByRateToCharacter(ator, 1.0) end) end
    end)
    S.provocarEm = P.agora() + 1.5
    P.log("gladiador: " .. cid .. " entrou na arena (nivel " .. S.nivel .. ")")
end

-- spawn: um spawner de pals do proprio jogo, com o grupo trocado para o campeao (mesmo metodo da Torre)
local CLASSE_PKG = "/Game/Pal/Blueprint/Spawner/SheetsVariant/BP_PalSpawner_Sheets_1_1_plain_begginer"
local CLASSE = CLASSE_PKG .. ".BP_PalSpawner_Sheets_1_1_plain_begginer_C"
S.spawners = {}
local clsCache = nil
local function temHumano(sp)
    local ok, r = pcall(function()
        local lista = sp.SpawnGroupList
        for i = 1, #lista do
            local pal = lista[i].PalList
            for k = 1, #pal do
                local n = pal[k].NPCID.Key:ToString()
                if n and n ~= "None" and n ~= "" then return true end
            end
        end
        return false
    end)
    return ok and r
end
-- classe do spawner: de preferencia um spawner de humanos comum do mapa (nunca um de chefe de campo: esses ignoram o
-- grupo reescrito e soltam o chefe deles)
local function classeSpawner()
    if P.valid(clsCache) then return clsCache end
    local humano, comum = nil, nil
    for _, nome in ipairs({ "PalNPCSpawnerBase", "BP_PalSpawner_Standard_C" }) do
        for _, sp in ipairs(P.safe(function() return FindAllOf(nome) end) or {}) do
            local k = P.safe(function() return sp:GetClass() end)
            local nm = k and (P.safe(function() return k:GetFullName() end) or "") or ""
            if P.valid(k) and nm:find("BP_PalSpawner_Sheets", 1, true) and not nm:upper():find("BOSS", 1, true) then
                if not humano and temHumano(sp) then humano = k end
                if not comum then comum = k end
            end
            if humano then break end
        end
        if humano then break end
    end
    local c = humano or comum
    if not P.valid(c) then
        c = P.safe(function() return StaticFindObject(CLASSE) end)
        if not P.valid(c) and type(LoadAsset) == "function" then
            pcall(LoadAsset, CLASSE_PKG)
            c = P.safe(function() return StaticFindObject(CLASSE) end)
        end
    end
    if P.valid(c) then P.log("gladiador: classe do spawner " .. tostring(P.safe(function() return c:GetFullName() end)) .. (humano and " (de humanos)" or "")) end
    clsCache = P.valid(c) and c or nil
    return clsCache
end
local function reescrever(sp, id, n, nivel)
    local feitos = 0
    for _, campo in ipairs({ "SpawnGroupList", "RandomizeSpawnerGroupInfos" }) do
        pcall(function()
            local lista = sp[campo]
            local tot = P.num(P.safe(function() return #lista end)) or 0
            for i = 1, tot do
                local g = lista[i]
                local pal = g.PalList
                local np = P.num(P.safe(function() return #pal end)) or 0
                for j = 1, np do
                    local e = pal[j]
                    if j == 1 then
                        -- humano: vai no campo NPCID (PalId so aceita pals)
                        pcall(function() e.PalId.Key = FName("None") end)
                        e.NPCID.Key = FName(id)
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
    end
    return feitos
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
local function chamar()
    local cls = classeSpawner()
    local a = eu()
    local w = a and P.safe(function() return a:GetWorld() end)
    if not (cls and P.valid(w)) then
        P.log("gladiador: sem classe de spawner (" .. tostring(cls) .. ") ou mundo")
        return false
    end
    local ang = math.rad(G.arena.yaw or 0)
    local d = G.distanciaChefe or 900                        -- o campeao surge a sua frente
    local x, y = G.arena.x + math.cos(ang) * d, G.arena.y + math.sin(ang) * d
    local sp = P.safe(function() return w:SpawnActor(cls, { X = x, Y = y, Z = G.arena.z + 150 }, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
    if not P.valid(sp) then return false end
    if P.marcarSpawnerEvento then P.marcarSpawnerEvento(sp) end
    S.spawners[#S.spawners + 1] = sp
    -- 2o pedido: o chefe original do jogo (se a linha nova GLAD_n nao for aceita pelo spawner)
    local id = S.id
    if S.pedidos == 2 and NIVEIS[S.n].base then id = NIVEIS[S.n].base; S.idAlt = id end
    local g = reescrever(sp, id, 1, S.nivel)
    pcall(function()
        local e = sp.SpawnGroupList[1].PalList[1]
        P.log("gladiador: grupo -> PalId=" .. tostring(e.PalId.Key:ToString()) .. " NPCID=" .. tostring(e.NPCID.Key:ToString()) ..
            " nivel=" .. tostring(e.Level) .. " num=" .. tostring(e.Num) .. " classe=" .. tostring(P.safe(function() return sp:GetClass():GetFullName() end)))
    end)
    -- o modelo do humano precisa estar carregado antes de criar o grupo
    local okI = pcall(function() sp:SetIgnoreRandomizer(true) end)
    local okP = pcall(function() sp:RequestPreloadCharacterBPs() end)
    S.criar = { sp = sp, id = id, em = P.agora() + 2.5 }
    S.chamadoEm = P.agora()
    S.reforco = P.agora() + 8
    P.log(string.format("gladiador: %s pedido (nivel %d) grupos=%d ignoraRandomizer=%s preload=%s", id, S.nivel, g, tostring(okI), tostring(okP)))
    return true
end
local function criarAgora()
    local C = S.criar
    if not C or P.agora() < C.em then return end
    S.criar = nil
    if not P.valid(C.sp) then return end
    local okC = pcall(function() C.sp:RequestCreateGroup({ FName(C.id) }) end)
    P.log("gladiador: criar grupo " .. C.id .. " -> " .. tostring(okC))
end
local function reforcar()
    for _, sp in ipairs(S.spawners) do
        if P.valid(sp) then
            local okL = pcall(function() sp:RequestLottery() end)
            local okS = pcall(function() sp:SpawnRequest_ByOutside(false) end)
            P.log("gladiador: reforco lottery=" .. tostring(okL) .. " byOutside=" .. tostring(okS))
        end
    end
end
local function limpar()
    for k, a in pairs(S.extras or {}) do
        if P.valid(a) then pcall(function() a:K2_DestroyActor() end) end
        S.extras[k] = nil
    end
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

-- ------------------------------------------------------------------ volta ao NPC
local function voltar()
    local v = G.npc or S.origem
    if v then S.volta = { v = v, em = P.agora() + 1.0, tent = 0 } end
end
local function voltaTick()
    local V = S.volta
    if not V or P.agora() < V.em then return end
    local a = eu()
    local p = a and pos(a)
    if p and dist2(p, { X = V.v.x, Y = V.v.y, Z = V.v.z }) < 3000 ^ 2 then S.volta = nil return end
    V.tent = V.tent + 1
    if V.tent > 6 then P.log("gladiador: nao consegui te levar de volta ao NPC"); S.volta = nil; return end
    teleportar(V.v.x, V.v.y, V.v.z + 100, V.v.yaw)
    V.em = P.agora() + 3.0
end

-- ------------------------------------------------------------------ premio: schematics de joias (sem elixires)
-- 1 schematic Legend aleatorio sempre + chance de 1/3/5/7/9% (por nivel) de um schematic God
function P.gladNomeItem(id)
    for _, l in ipairs({ JOIAS, GOD }) do
        for _, j in ipairs(l) do if j.id == id then return j.nome end end
    end
    return id
end
local function sortearPremio(n)
    local q = {}
    if #JOIAS > 0 then
        local j = JOIAS[math.random(1, #JOIAS)]
        q[#q + 1] = { id = j.id, nome = j.nome }
    end
    local ch = tonumber(CHANCE_GOD[n] or CHANCE_GOD[#CHANCE_GOD]) or 0
    if #GOD > 0 and math.random() * 100 < ch then
        local j = GOD[math.random(1, #GOD)]
        q[#q + 1] = { id = j.id, nome = j.nome, god = true }
    end
    return q
end

local function terminar(venceu, motivo)
    S.ativo = false
    limpar()
    apagarSpawners()
    local nv = NIVEIS[S.n]
    if venceu then
        local inv = P.safe(function() return P.controle().PlayerState.InventoryData end)
        local txt = {}
        for _, it in ipairs(S.premio or {}) do
            if P.valid(inv) then pcall(function() inv:AddItem_ServerInternal(FName(it.id), 1, false, 0.0, true) end) end
            txt[#txt + 1] = it.nome .. (it.god and P.T(" (GOD!)") or "")
        end
        if P.maestria then P.maestria.xp("arena", nil, "desafio " .. S.n) end
        prog.vitorias[S.n] = (prog.vitorias[S.n] or 0) + 1
        if P.conquerer then P.conquerer.registrar("last_gladiator", tostring(S.n), 1) end
        if S.n >= prog.liberado and S.n < #NIVEIS then prog.liberado = S.n + 1 end
        salvar()
        S.msg = P.TF("%s defeated! %s", nv.nome, table.concat(txt, ", "))
        P.aviso(S.msg, 10,false,{kind="arena",phase="progress"})
        P.log("gladiador: vitoria contra " .. nv.id .. " (" .. table.concat(txt, ", ") .. ")")
        voltar()
    else
        S.msg = P.TF("%s: you lost (%s)", nv.nome, P.T(motivo))
        P.aviso(S.msg, 6,false,{kind="arena",phase="progress"})
        P.log("gladiador: derrota contra " .. nv.id .. " - " .. motivo)
        if motivo ~= "you died" then voltar() end
    end
end

function P.gladIniciar(n)
    if S.ativo or (P.torre and P.torre.ativo) then return end
    n = math.max(1, math.min(prog.liberado, n or prog.liberado))
    local a = eu()
    local p = a and pos(a)
    if not p then return end
    local nv = NIVEIS[n]
    S.ativo, S.n, S.id, S.nivel = true, n, nv.id, nv.nivel
    S.premio = sortearPremio(n)
    S.origem = { x = p.X, y = p.Y, z = p.Z, yaw = 0 }
    S.arenaV = { X = G.arena.x, Y = G.arena.y, Z = G.arena.z }
    S.fim = P.agora() + TEMPO
    S.mobs, S.extras, S.marcados, S.tentativas, S.pedidos, S.idAlt = {}, {}, 0, 0, 0, nil
    if P.ui and P.menu.aberto then P.ui.fechar() end
    P.noJogo(function()
        teleportar(G.arena.x, G.arena.y, G.arena.z + 100, G.arena.yaw)
        S.chamarEm = P.agora() + 6
    end)
    P.log(string.format("gladiador: desafio %d iniciado (%s, nivel %d)", n, nv.id, nv.nivel))
end

-- ------------------------------------------------------------------ NPC (boneco) e relogio
if G.npc and P.bonecoNovo then
    S.boneco = P.bonecoNovo({ nome = "gladiador", x = G.npc.x, y = G.npc.y, z = G.npc.z, yaw = G.npc.yaw, raio = G.npcRaio or 400,
                              aparencia = G.npcAparencia or { "Male_Soldier02", "Female_Soldier03", "Male_Soldier04" } })
end

local batidas = 0
function P.gladTick()
    batidas = batidas + 1
    voltaTick()
    if not S.ativo then
        if S.boneco and batidas % 2 == 0 then pcall(S.boneco.tick) end
        if G.npc and batidas % 4 == 0 then
            local a = eu()
            local p = a and pos(a)
            S.pertoNPC = p and dist2(p, { X = G.npc.x, Y = G.npc.y, Z = G.npc.z }) < (G.raioNPC or 400) ^ 2 or false
            if S.pertoNPC and not P.menu.aberto then if P.alerts then P.alerts.setStatus("[Y / 2x L3] The Last Gladiator",1.2,{kind="arena",phase="progress",key="gladiador"}) else P.toast = { t = "[Y / 2x L3] The Last Gladiator", ate = P.agora() + 1.2 } end end
        end
        return
    end
    if S.chamarEm and P.agora() >= S.chamarEm then
        S.chamarEm = nil
        S.pedidos = S.pedidos + 1
        if not chamar() then
            if S.pedidos >= 3 then terminar(false, "spawn failed") return end
            S.chamarEm = P.agora() + 2
        end
        return
    end
    criarAgora()
    if batidas % 2 ~= 0 then return end
    if (S.provocarEm and P.agora() >= S.provocarEm) or batidas % 12 == 0 then
        S.provocarEm = nil
        local raio2 = (G.raioArena or 2500) ^ 2
        for _, m in pairs(S.mobs) do
            if not morto(m) then
                provocar(m)
                local pm = pos(m)
                if pm and dist2(pm, S.arenaV) > raio2 then puxar(m) end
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
    if not S.chamadoEm then return end
    if S.marcados == 0 then
        if P.agora() > S.chamadoEm + 15 then                   -- nao apareceu: novo spawner (ate 5 pedidos)
            apagarSpawners()
            limpar()
            S.chamadoEm = nil
            if S.pedidos >= 3 then terminar(false, "spawn failed") return end
            S.chamarEm = P.agora() + 1
        end
        return
    end
    local n = vivos()
    if n == 0 then terminar(true) return end
    local resta = math.max(0, math.floor(S.fim - P.agora()))
    if P.alerts then P.alerts.setStatus(string.format("%s  |  Lv %d  |  %d:%02d", NIVEIS[S.n].nome, S.nivel, resta // 60, resta % 60),1.2,{kind="arena",phase="progress",key="gladiador"}) else P.toast = { t = string.format("%s  |  Lv %d  |  %d:%02d", NIVEIS[S.n].nome, S.nivel, resta // 60, resta % 60), ate = P.agora() + 1.2 } end
end

RegisterKeyBind(Key.Y, function()
    if S.ativo or not P.ui or not P.ui.abrirGlad then return end
    if P.menu and P.menu.aberto and P.ui.aba == 11 then return end
    if S.pertoNPC then P.ui.abrirGlad() end
end)

P.log(string.format("gladiador: %d desafios, liberado %d%s", #NIVEIS, prog.liberado, G.npc and "" or " (sem NPC)"))
