-- Gatilhos de XP das maestrias (descobertos pelo recon): chefe da masmorra, golpes em arvore e em pedra.
local P = PWE
local ultimoChefe = -1000
-- Visita a uma masmorra: o jogador esta "dentro" quando Z < -30000 (interior ~ -43000..-71000). A conclusao (chefe morto/capturado, bau final
-- ou pedra de saida) vale UMA vez por visita: XP e ponto do World Conquerer nao duplicam se mais de um gatilho disparar.
local DENTRO_Z = -30000
local visita = { dentro = false, xp = false, reg = false, fx = nil, fy = nil, ix = nil, iy = nil, maxD = 0, morreu = false, t0 = 0,
    baus = 0, bausV = {}, pedra = false, polls = 0, diag = false, mdl = nil, motivo = nil }
-- chefe de masmorra derrotado (gancho) ou CAPTURADO (alfas.lua detecta): mesmo XP, com trava de 10 s contra duplicar
-- No servidor o XP vai para o(s) jogador(es) que estao DENTRO da masmorra (ou, se nenhum, o mais proximo do modelo).
function P.chefeMasmorraXP(motivo, modelo)
    if os.clock() - ultimoChefe < 10 then return end
    if visita.dentro and visita.xp then return end                          -- esta visita ja deu o XP
    ultimoChefe = os.clock()
    visita.xp = true
    P.noJogo(function()
        local M = P.maestria
        if not M then return end
        local alvos = {}
        if M.uidsNoSubsolo then
            alvos = M.uidsNoSubsolo(DENTRO_Z) or {}
            if #alvos == 0 and modelo and M.uidPerto then
                local u = M.uidPerto(modelo)
                if u then alvos = { u } end
            end
        end
        if #alvos == 0 then M.xp("masmorra", nil, motivo)
        else for _, u in ipairs(alvos) do M.xp("masmorra", nil, motivo, u) end end
    end)
    if type(motivo) == "string" and motivo:find("captur") then            -- captura: acha o modelo da masmorra aberta (so se for um)
        P.noJogo(function()
            local ms = P.safe(function() return FindAllOf("PalDungeonInstanceModel") end) or {}
            if #ms == 1 and P.dungeonConcluidaDoModelo then pcall(P.dungeonConcluidaDoModelo, ms[1], "capturado")
            elseif P.dungeonConcluidaPorPosicao then pcall(P.dungeonConcluidaPorPosicao, "capturado") end
        end)
    end
end
-- World Conquerer: o GUID da instancia e temporario; a entrada fixa e achada pela posicao do warp (RepFieldWarpPointLocation),
-- que ficou a 0,33 m e a 3,33 m do minimapa da entrada certa nos testes (outra masmorra, a 166 m). As 188 entradas ficam a >= 45 m
-- uma da outra; so conta se < 20 m.
function P.dungeonConcluidaDoModelo(m, motivo)
    if not (P.conquerer and P.mapa and P.mapa.dungeonPerto and P.valid(m)) then return false end
    local w = P.safe(function() return m.RepFieldWarpPointLocation end)
    local wx, wy = P.num(P.safe(function() return w.X end)), P.num(P.safe(function() return w.Y end))
    if not (wx and wy) then P.log("conquerer: masmorra " .. tostring(motivo) .. " sem posicao de warp (sem ponto)"); return false end
    local guid, dist = P.mapa.dungeonPerto(wx, wy)
    if guid and dist and dist < 20 then
        local novo = P.mapa.dungeonConcluida(guid)
        P.log(string.format("conquerer: masmorra %s (entrada %s, dist %.2f) %s", tostring(motivo), guid, dist, novo and "registrada" or "ja registrada"))
        return novo
    end
    P.log(string.format("conquerer: masmorra %s sem entrada catalogada perto (dist %s): sem ponto", tostring(motivo), tostring(dist)))
    return false
end

-- Sem o modelo da masmorra: a entrada e a ULTIMA posicao do jogador no mundo aberto (guardada a cada 2 s); a entrada catalogada
-- mais proxima (< 40 m) e a masmorra concluida.
function P.dungeonConcluidaPorPosicao(motivo)
    if not (P.conquerer and P.mapa and P.mapa.dungeonPerto and visita.fx) then return false end
    local guid, dist = P.mapa.dungeonPerto(visita.fx, visita.fy)
    if guid and dist and dist < 40 then
        local novo = P.mapa.dungeonConcluida(guid)
        P.log(string.format("conquerer: masmorra %s (entrada %s, dist %.1f m, por posicao) %s", tostring(motivo), guid, dist, novo and "registrada" or "ja registrada"))
        return novo
    end
    P.log(string.format("conquerer: masmorra %s sem entrada catalogada perto da ultima posicao (dist %s): sem ponto", tostring(motivo), tostring(dist)))
    return false
end
-- gatilho unico de conclusao: chefe derrotado, bau final aberto ou pedra de saida usada (masmorras sem chefe)
function P.masmorraConcluida(motivo, modelo)
    if not visita.dentro then return false end
    if visita.reg then
        if not visita.xp then P.chefeMasmorraXP(motivo, modelo) end
        return false
    end
    visita.reg = true
    P.log("maestrias: masmorra concluida (" .. tostring(motivo) .. ")")
    local ok = false
    if modelo and P.dungeonConcluidaDoModelo then ok = P.dungeonConcluidaDoModelo(modelo, motivo) end
    if not ok then pcall(function() ok = P.dungeonConcluidaPorPosicao(motivo) end) end
    P.chefeMasmorraXP(motivo, modelo)
    return ok
end
local okDB, errDB = pcall(RegisterHook, "/Script/Pal.PalDungeonInstanceModel:OnDeadBoss_ServerInternal", function(self)
    P.log("maestrias: chefe de masmorra morreu (gancho OnDeadBoss disparou)")
    visita.reg = true
    local mdl = P.safe(function() return self:get() end)
    if P.dungeonConcluidaDoModelo then pcall(P.dungeonConcluidaDoModelo, mdl, "derrotado") end
    P.chefeMasmorraXP("chefe da masmorra derrotado", mdl)
end)
P.log("maestrias: gancho OnDeadBoss " .. (okDB and "instalado" or ("FALHOU: " .. tostring(errDB))))

-- Posicao do jogador a cada 2 s: entra/sai da masmorra, ultima posicao no mundo aberto (entrada), distancia percorrida la dentro e morte.
-- Conclusao da masmorra (uma vez por visita), do sinal mais forte ao mais fraco, para o jogador nao perder a tentativa (masmorras sem chefe nascem
-- por sorteio e sao raras): (1) chefe morto (gancho OnDeadBoss, estado do chefe, captura); (2) bau final (loteria/id com "Dungeon");
-- (3) saida do FIM da masmorra confirmada (PalDungeonExit com bStartPoint = false); (4) pedra de saida: sai vivo, perto da entrada, depois de andar >= 70 m;
-- (5) reserva: abriu >= 1 bau (ou libertou uma jaula de recompensa) la dentro e saiu vivo depois de >= 60 s e >= 40 m percorridos.
local function posJogador()
    local pc = P.controle()
    local pawn = P.valid(pc) and P.safe(function() return pc.Pawn end)
    local l = P.valid(pawn) and P.safe(function() return pawn:K2_GetActorLocation() end)
    local x, y, z = l and P.num(l.X), l and P.num(l.Y), l and P.num(l.Z)
    if x and y and z then return x, y, z end
end
-- Modelo da masmorra onde o jogador esta: o mais proximo do ponto de partida interno (StartPointTransform). So vale se estiver a < 200 m e o segundo
-- colocado for pelo menos 2x mais longe; sem isso a conclusao usa a ultima posicao do mundo aberto (nao arrisca registrar a masmorra errada).
local function modeloAtual(x, y, z)
    local ms = P.safe(function() return FindAllOf("PalDungeonInstanceModel") end)
    if type(ms) ~= "table" then return nil end
    local melhor, d1, d2
    for _, m in ipairs(ms) do
        if P.valid(m) then
            local t = P.safe(function() return m.StartPointTransform.Translation end)
            local tx, ty, tz = t and P.num(t.X), t and P.num(t.Y), t and P.num(t.Z)
            if tx and ty and tz then
                local d = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2 + (tz - z) ^ 2)
                if not d1 or d < d1 then d2 = d1; d1 = d; melhor = m elseif not d2 or d < d2 then d2 = d end
            end
        end
    end
    if melhor and d1 < 20000 and (not d2 or d2 >= d1 * 2) then return melhor, d1 end
    if #ms == 1 and P.valid(ms[1]) then return ms[1], nil end
    return nil
end
-- recompensas da masmorra (RewardSpawnerContentMapBySpawnerPoint): quantas de cada tipo e as loterias (so diagnostico, 1x por visita)
local function diagnosticar(m, est)
    local rn = P.safe(function() return m.EnemySpawner_Boss_RowName:ToString() end)
    local n, tipos, lots = 0, {}, {}
    pcall(function()
        m.RewardSpawnerContentMapBySpawnerPoint:ForEach(function(_, v)
            local c = v:get()
            if not P.valid(c) then return end
            n = n + 1
            local cn = P.safe(function() return c:GetClass():GetFName():ToString() end) or "?"
            cn = (cn:gsub("PalDungeonRewardSpawnerContent_?", ""))
            if cn == "" then cn = "base" end
            tipos[cn] = (tipos[cn] or 0) + 1
            local lo = P.safe(function() return c.RewardLotteryId:ToString() end)
            if type(lo) == "string" and lo ~= "" and lo ~= "None" and #lots < 10 then lots[#lots + 1] = lo end
        end)
    end)
    local tt = {}
    for k, q in pairs(tipos) do tt[#tt + 1] = k .. "=" .. q end
    P.log(string.format("maestrias: masmorra (diagnostico): estado do chefe=%s linha do chefe=%s | recompensas=%d [%s] | loterias: %s",
        tostring(est), tostring(rn), n, table.concat(tt, " "), table.concat(lots, ", ")))
end
-- jaula de recompensa libertada (bObtained): conta como bau aberto
local function jaulaObtida(m)
    local achou = false
    pcall(function()
        m.RewardSpawnerContentMapBySpawnerPoint:ForEach(function(_, v)
            if achou then return end
            local c = v:get()
            if not P.valid(c) then return end
            local cn = P.safe(function() return c:GetClass():GetFName():ToString() end)
            if type(cn) == "string" and cn:find("Cage", 1, true) and P.safe(function() return c.bObtained end) == true then achou = true end
        end)
    end)
    return achou
end
-- a cada ~6 s dentro da masmorra: acha o modelo, confere o estado do chefe e as jaulas
local function redundancia(x, y, z)
    if not visita.dentro then return end
    local m = visita.mdl
    if not P.valid(m) then
        local d
        m, d = modeloAtual(x, y, z)
        visita.mdl = m
        if m then P.log(string.format("maestrias: modelo da masmorra identificado (%s)", d and string.format("a %.0f m do ponto de partida", d / 100) or "unico modelo")) end
    end
    if not P.valid(m) then return end
    local est = P.num(P.safe(function() return m:GetBossState() end))
    if not visita.diag then visita.diag = true; pcall(diagnosticar, m, est) end
    if visita.reg then return end
    if est == 1 then
        P.masmorraConcluida("chefe derrotado (estado do chefe)", m)
    elseif not visita.gaiola and jaulaObtida(m) then
        visita.gaiola = true
        visita.baus = visita.baus + 1
        P.log("maestrias: jaula de recompensa da masmorra libertada (conta como bau aberto)")
    end
end
local function posUma()
    local x, y, z = posJogador()
    if not z then return end
    if z < DENTRO_Z then
        if not visita.dentro then
            visita.dentro, visita.xp, visita.reg, visita.morreu, visita.maxD, visita.t0 = true, false, false, false, 0, os.clock()
            visita.ix, visita.iy = x, y
            visita.baus, visita.bausV, visita.pedra, visita.polls, visita.diag, visita.mdl, visita.gaiola, visita.motivo = 0, {}, false, 0, false, nil, false, nil
        end
        local dx, dy = x - visita.ix, y - visita.iy
        local d = math.sqrt(dx * dx + dy * dy)
        if d > visita.maxD then visita.maxD = d end
        local ip = P.jogadorIP()
        if ip and P.safe(function() return ip:IsDead() end) == true then visita.morreu = true end
        visita.polls = visita.polls + 1
        if visita.polls % 3 == 0 then pcall(redundancia, x, y, z) end
    else
        if visita.dentro then
            local dentroMs = os.clock() - visita.t0
            local perto = visita.fx and ((x - visita.fx) ^ 2 + (y - visita.fy) ^ 2) < 5000 ^ 2
            if not visita.reg and not visita.morreu and perto and visita.maxD >= 7000 and dentroMs >= 30 then
                P.masmorraConcluida("pedra de saida (voce saiu vivo, a " .. string.format("%.0f", visita.maxD / 100) .. " m da entrada)", visita.mdl)
            end
            if not visita.reg and visita.baus >= 1 and dentroMs >= 60 and visita.maxD >= 4000 then
                P.masmorraConcluida(string.format("reserva: %d bau(s) aberto(s) e saiu da masmorra (%.0f s, a %.0f m da entrada)", visita.baus, dentroMs, visita.maxD / 100), visita.mdl)
            end
            P.log(string.format("maestrias: saiu da masmorra: %.0f s dentro, andou %.0f m, baus=%d, pedra=%s, morreu=%s, concluida=%s",
                dentroMs, visita.maxD / 100, visita.baus, tostring(visita.pedra), tostring(visita.morreu), tostring(visita.reg)))
            visita.dentro = false
        end
        visita.fx, visita.fy = x, y
    end
end
local function posTick()
    pcall(posUma)
    ExecuteInGameThreadWithDelay(2000, posTick)
end
ExecuteInGameThreadWithDelay(8000, posTick)

-- Bau final: o bau do chefe (<Area>_Dungeon_TechnologyBook) e o especial (<Area>_Dungeon_Elixir) existem em TODA masmorra, com ou sem chefe.
-- Abrir um bau cuja loteria tem "Dungeon" dentro da masmorra conclui a visita.
local function loteriaDe(o)
    local achado
    local function ler(obj, cls, prof)
        if achado or not obj or not cls or prof > 2 then return end
        local passos = 0
        while P.valid(cls) and passos < 8 and not achado do
            pcall(function() cls:ForEachProperty(function(pr)
                if achado then return end
                local nm = pr:GetFName():ToString()
                local baixo = nm:lower()
                if baixo:find("lottery", 1, true) then
                    local v = P.safe(function() return obj[nm] end)
                    local sv = type(v) == "string" and v or P.safe(function() return v.Key:ToString() end) or P.safe(function() return v:ToString() end)
                    if type(sv) == "string" and sv ~= "" and sv ~= "None" then achado = sv end
                end
                local tipo = pr:GetClass():GetFName():ToString()
                if tipo == "StructProperty" and (baixo:find("parameter") or baixo:find("save") or baixo:find("init") or baixo:find("treasure")) then
                    ler(P.safe(function() return obj[nm] end), P.safe(function() return pr:GetStruct() end), prof + 1)
                end
            end) end)
            cls = P.safe(function() return cls:GetSuperStruct() end)
            passos = passos + 1
        end
    end
    ler(o, P.safe(function() return o:GetClass() end), 0)
    return achado
end
-- Diagnostico: o nome da loteria do bau nao e legivel por esse caminho (loteria = nil). Registra o que o bau expoe (classe, ids, grau, campos com
-- "lottery"/"mapobjectid"/"grade"/"dungeon" e a posicao) nas primeiras aberturas, para achar um identificador confiavel do bau final.
local function valorTxt(v)
    if v == nil then return "nil" end
    if type(v) == "number" or type(v) == "boolean" or type(v) == "string" then return tostring(v) end
    return P.safe(function() return v:ToString() end) or P.safe(function() return v.Key:ToString() end) or tostring(v)
end
local function propsBau(o)
    local t = {}
    local function ler(obj, cls, prof)
        if not obj or not cls or prof > 2 then return end
        local passos = 0
        while P.valid(cls) and passos < 8 do
            pcall(function() cls:ForEachProperty(function(pr)
                local nm = pr:GetFName():ToString()
                local baixo = nm:lower()
                if baixo:find("lottery", 1, true) or baixo:find("mapobjectid", 1, true) or baixo:find("grade", 1, true) or baixo:find("dungeon", 1, true) or baixo:find("rarity", 1, true) then
                    if #t < 14 then t[#t + 1] = nm .. "=" .. valorTxt(P.safe(function() return obj[nm] end)):sub(1, 80) end
                end
                local tipo = pr:GetClass():GetFName():ToString()
                if tipo == "StructProperty" and (baixo:find("parameter") or baixo:find("save") or baixo:find("init") or baixo:find("treasure") or baixo:find("concrete")) then
                    ler(P.safe(function() return obj[nm] end), P.safe(function() return pr:GetStruct() end), prof + 1)
                end
            end) end)
            cls = P.safe(function() return cls:GetSuperStruct() end)
            passos = passos + 1
        end
    end
    ler(o, P.safe(function() return o:GetClass() end), 0)
    local cn = P.safe(function() return o:GetClass():GetFName():ToString() end) or "?"
    local mid = P.safe(function() return o:GetMapObjectId():ToString() end)
    return cn .. (mid and (" id=" .. mid) or "") .. " | " .. table.concat(t, ", ")
end
local nBauLog, nBauDiag, nSp = 0, 0, 0
-- ponto de recompensa (PalDungeonRewardSpawnerPoint) mais proximo do jogador ao abrir o bau: so diagnostico (tipo Easy/Medium/Hard) nas primeiras aberturas
local function pontoRecompensaPerto()
    if nSp >= 8 then return end
    nSp = nSp + 1
    local x, y, z = posJogador()
    if not z then return end
    local ps = P.safe(function() return FindAllOf("PalDungeonRewardSpawnerPoint") end)
    if type(ps) ~= "table" then return end
    local melhor, dm
    for _, a in ipairs(ps) do
        if P.valid(a) then
            local l = P.safe(function() return a:K2_GetActorLocation() end)
            local ax, ay, az = l and P.num(l.X), l and P.num(l.Y), l and P.num(l.Z)
            if ax and ay and az then
                local d = math.sqrt((ax - x) ^ 2 + (ay - y) ^ 2 + (az - z) ^ 2)
                if not dm or d < dm then melhor, dm = a, d end
            end
        end
    end
    if melhor then
        P.log(string.format("maestrias: bau da masmorra a %.1f m do ponto de recompensa tipo %s (%d pontos)", dm / 100, valorTxt(P.safe(function() return melhor.RewardSpawnerType end)), #ps))
    end
end
local function bauAberto(modelo, ator)
    if not visita.dentro then pcall(posUma) end                -- abriu o bau antes do relogio de 2 s perceber que entrou
    if not visita.dentro then return end
    local campo = (P.valid(modelo) and loteriaDe(modelo)) or (P.valid(ator) and loteriaDe(ator)) or nil
    if not campo then                                          -- reserva: nome em cache da loteria do campo e id do objeto do bau
        for _, o in ipairs({ modelo, ator }) do
            if P.valid(o) then
                local c = P.safe(function() return o.CachedFieldLotteryName:ToString() end)
                if type(c) == "string" and c ~= "" and c ~= "None" then campo = c; break end
                local mid = P.safe(function() return o:GetMapObjectId():ToString() end)
                if type(mid) == "string" and mid:find("Dungeon", 1, true) then campo = mid; break end
            end
        end
    end
    if nBauLog < 12 then nBauLog = nBauLog + 1; P.log("maestrias: bau aberto na masmorra, loteria = " .. tostring(campo)) end
    if nBauDiag < 8 then
        nBauDiag = nBauDiag + 1
        for rot, o in pairs({ modelo = modelo, ator = ator }) do
            if P.valid(o) then P.log("maestrias: bau da masmorra (" .. rot .. "): " .. propsBau(o)) end
        end
    end
    -- bau distinto (cada abertura dispara 2 ganchos: modelo e ator): conta para a conclusao de reserva
    local alvo = P.valid(modelo) and modelo or (P.valid(ator) and ator or nil)
    local ad = alvo and P.safe(function() return alvo:GetAddress() end)
    if ad and not visita.bausV[ad] then
        visita.bausV[ad] = true
        visita.baus = visita.baus + 1
        pcall(pontoRecompensaPerto)
    end
    if type(campo) == "string" and campo:find("Dungeon", 1, true) and not visita.reg then
        P.masmorraConcluida("bau final (" .. campo .. ")", visita.mdl)
    end
end
pcall(RegisterHook, "/Script/Pal.PalMapObjectTreasureBoxModel:RequestOpen_ServerInternal", function(self)
    pcall(function() bauAberto(self:get(), nil) end)
end)
pcall(RegisterHook, "/Script/Pal.PalMapObjectTreasureBox:OnReceiveOpenInServer", function(self, modelo)
    pcall(function() bauAberto(P.safe(function() return modelo:get() end), self:get()) end)
end)
-- Pedra de saida (PalDungeonExit): bStartPoint = true e a saida do comeco (sair antes da hora); false e a saida do FIM da masmorra.
-- Confirmou a saida (resposta true) pela saida do fim = masmorra concluida, mesmo sem chefe nem bau lido.
local nSaida = 0
local okEx, errEx = pcall(RegisterHook, "/Script/Pal.PalDungeonExit:OnResponseDialogExitDungeon", function(self, resp)
    pcall(function()
        local r = P.safe(function() return resp:get() end)
        local ex = P.safe(function() return self:get() end)
        local inicio = nil
        if P.valid(ex) then inicio = P.safe(function() return ex.bStartPoint end) end
        if nSaida < 12 then nSaida = nSaida + 1; P.log("maestrias: saida da masmorra: resposta=" .. tostring(r) .. " ponto de partida=" .. tostring(inicio)) end
        if r ~= true then return end
        if not visita.dentro then pcall(posUma) end
        if not visita.dentro then return end
        visita.pedra = true
        if inicio == false and not visita.reg then P.masmorraConcluida("saida do fim da masmorra", visita.mdl) end
    end)
end)
P.log("maestrias: gancho da saida da masmorra " .. (okEx and "instalado" or ("FALHOU: " .. tostring(errEx))))
-- Quem bateu: so conta golpe do PERSONAGEM (pal da base minerando/cortando nao da XP).
-- Procura o atacante nos parametros do gancho (objeto direto ou campo Attacker/Instigator/... de uma struct).
local CAMPOS_ATACANTE = { "Attacker", "Instigator", "DamageCauser", "Causer", "AttackerActor", "Owner", "AttackActor" }
local function enderecoDe(a) return P.safe(function() return a:GetAddress() end) end
-- o atacante e o personagem do jogador? Montado, o pawn do controle e o PAL da montaria (classe sem "Player"): compara pelo endereco com o pawn
-- e com quem monta, senao o golpe de quem corta arvore voando/montado nunca contava.
local function ehPersonagemLocal(ator)
    if not ator then return false end
    local ea = enderecoDe(ator)
    if not ea or ea == 0 then return false end
    local pc = P.controle and P.safe(function() return P.controle() end)
    if not P.valid(pc) then return false end
    local pawn = P.safe(function() return pc.Pawn end)
    if P.valid(pawn) and enderecoDe(pawn) == ea then return true end
    local montador = P.safe(function() return pc:GetRiderCharacter() end)
    if P.valid(montador) and enderecoDe(montador) == ea then return true end
    return false
end
-- Nome da classe so para objeto UE valido. Nulo (endereco 0) e struct nao passam: GetClass num objeto nulo le [0x0+0x10] e derruba o jogo.
local function classeDe(v)
    if type(v) ~= "userdata" then return nil end
    local ea = enderecoDe(v)
    if ea == 0 then return nil end
    return P.safe(function() return v:GetClass():GetFullName() end)
end
-- Quem bateu e achado pelo NOME da classe (Character/Player) ou por ser o pawn/montaria do jogador local.
-- NAO chamar funcao de Actor (K2_GetActorLocation) em parametro qualquer: no gancho de mineracao o 1o parametro e o
-- modelo do objeto do mapa (UObject, nao Actor) e ProcessEvent nele derruba o jogo (leitura de 0x10 no GameThread).
local function acharAtacante(v, prof)
    if type(v) ~= "userdata" or prof > 2 then return nil end
    if enderecoDe(v) == 0 then return nil end
    local cn = classeDe(v)
    if type(cn) == "string" and (cn:find("Character", 1, true) or cn:find("Player", 1, true) or ehPersonagemLocal(v)) then
        return cn, v
    end
    for _, campo in ipairs(CAMPOS_ATACANTE) do
        local x = P.safe(function() return v[campo] end)
        if x ~= nil then
            local r, ator = acharAtacante(x, prof + 1)
            if r then return r, ator end
        end
    end
    return nil
end
local logAtq = { arvores = 0, mineracao = 0 }
-- No cliente o pawn local existe: so o pawn/montaria DELE conta. Sem isso, o nome "Player" da classe aceitaria o
-- atacante de outro jogador (ex.: gancho que recebe dano pedido por outro cliente) e o XP iria para quem nao bateu.
local function temPawnLocal()
    local pc = P.controle and P.safe(function() return P.controle() end)
    return P.valid(pc) and P.valid(P.safe(function() return pc.Pawn end))
end
local function foiOJogador(quem, ...)
    local achado, ator
    for _, a in ipairs({ ... }) do
        local ok, v = pcall(function() return a:get() end)
        if ok and v ~= nil then
            local cn, at = acharAtacante(v, 0)
            if cn then achado, ator = cn, at; break end
        end
    end
    local meu = false
    if achado then
        if ator and temPawnLocal() then meu = ehPersonagemLocal(ator)
        else meu = achado:find("Player", 1, true) ~= nil or ehPersonagemLocal(ator) end
    end
    if logAtq[quem] < 8 then
        logAtq[quem] = logAtq[quem] + 1
        local ps = {}
        for i, a in ipairs({ ... }) do
            local okp, v = pcall(function() return a:get() end)
            if okp and v ~= nil then ps[#ps + 1] = string.format("[%d]=%s:%s", i, type(v), tostring(classeDe(v) or "?")) end
        end
        P.log("maestrias: golpe em " .. quem .. ", atacante = " .. tostring(achado) .. " | do jogador/montaria = " .. tostring(meu) .. " | parametros: " .. table.concat(ps, " "))
    end
    if not achado then return true end                       -- atacante nao identificado: conta (comportamento antigo)
    if not meu then P.golpeUltAtq = achado end
    return meu
end
-- UM golpe = uma RAJADA de disparos do gancho (arvores: ~7-10 componentes em ~20 ms; pedra: 1+). Conta 1 uso por rajada: golpe novo = primeiro
-- disparo depois de GAP de silencio (ou TETO desde o inicio da rajada anterior). Golpes rapidos (multicutter, par direita/esquerda) ficam a
-- >= 0,1 s uns dos outros e contam TODOS. So conta golpe com dano confirmado: campo de dano legivel nos parametros e > 0.
local GAP, TETO = 0.045, 0.25
local rajada = { arvores = { ult = -10, ini = -10 }, mineracao = { ult = -10, ini = -10 } }
local CAMPOS_DANO = { "Damage", "DamageValue", "NativeDamageValue", "DamageAmount", "FinalDamage", "DamagePoint" }
local function danoDe(v, prof)
    if type(v) ~= "userdata" or prof > 2 then return nil end
    if enderecoDe(v) == 0 then return nil end
    for _, c in ipairs(CAMPOS_DANO) do
        local x = P.safe(function() return v[c] end)
        local n = P.num(x)
        if n then return n end
        if type(x) == "userdata" then local r = danoDe(x, prof + 1); if r then return r end end
    end
    return nil
end
local nParam = { arvores = 0, mineracao = 0 }                      -- 6 logs de parametros por gancho
local function danoConfirmado(quem, ...)
    local logar = nParam[quem] < 6
    local partes
    if logar then nParam[quem] = nParam[quem] + 1; partes = {} end
    local achado
    for i, a in ipairs({ ... }) do
        local ok, v = pcall(function() return a:get() end)
        if logar then partes[#partes + 1] = string.format("[%d]=%s:%s", i, type(v), tostring(classeDe(v) or v)) end
        if ok and v ~= nil and achado == nil then
            local d = danoDe(v, 0)
            if d ~= nil then achado = d end
        end
    end
    if logar then P.log("maestrias: parametros do gancho " .. quem .. " -> " .. table.concat(partes, " ") .. " | dano lido = " .. tostring(achado)) end
    if achado ~= nil then return achado > 0, achado end
    return true, nil                                      -- dano nao legivel: o gancho so dispara quando o golpe recebe dano
end
-- contabilidade dos disparos do gancho (para conferir que NENHUM golpe valido deixa de contar): f = disparos, m = junto de outro disparo do
-- mesmo golpe (rajada), a = atacante nao e o jogador/montaria (pal de base, NPC), d = dano 0 (alvo ja esgotado/sem dano), ok = contados
local gst = { arvores = { f = 0, m = 0, a = 0, d = 0, ok = 0 }, mineracao = { f = 0, m = 0, a = 0, d = 0, ok = 0 } }
local gVisto, gProx, nRecusa = { arvores = 0, mineracao = 0 }, 0, 0
local function resumoGolpes()
    for _, q in ipairs({ "arvores", "mineracao" }) do
        local g = gst[q]
        if g.f ~= gVisto[q] then
            gVisto[q] = g.f
            P.log(string.format("maestrias: golpes %s: disparos=%d contados=%d | junto de outro disparo do mesmo golpe=%d | atacante nao era o jogador=%d (ultimo: %s) | dano 0=%d",
                q, g.f, g.ok, g.m, g.a, (tostring(P.golpeUltAtq):gsub("^BlueprintGeneratedClass ", "")), g.d))
        end
    end
end
-- Cliente de servidor dedicado? (o progresso e do servidor; cache de 2 s)
local cliRemotoCache, cliRemotoT = nil, -100
local function clienteDeServidor()
    local S = P.servcmd
    if not S or not S.clienteRemoto then return false end
    local agora = P.agora and P.agora() or os.time()
    if cliRemotoCache ~= nil and agora - cliRemotoT < 2 then return cliRemotoCache end
    cliRemotoT = agora
    local ok, r = pcall(S.clienteRemoto)
    cliRemotoCache = ok and r == true
    return cliRemotoCache
end
-- SERVIDOR: quem bateu? Le o campo Attacker da struct de dano (no servidor o ponteiro do ator e real; no RPC de volta
-- ao cliente ele vem vazio) e devolve o uid do jogador online dono do ator (pawn ou montaria). Se o ator nao for
-- legivel, cai no jogador mais proximo do alvo (o gancho de minerio so dispara em no de pedra/minerio, que no servidor
-- so o jogador quebra) ou no unico jogador online. 2o retorno: o ator foi lido? (sim e uid nil = nao era de jogador)
local logSrv = { arvores = 0, mineracao = 0 }
local function atacanteDosParams(...)
    for _, a in ipairs({ ... }) do
        local ok, v = pcall(function() return a:get() end)
        if ok and v ~= nil and type(v) == "userdata" then
            local at = P.safe(function() return v.Attacker end)
            if at ~= nil and type(at) == "userdata" and P.valid(at) then
                local ea = P.safe(function() return at:GetAddress() end)
                if ea and ea ~= 0 then return at end
            end
        end
    end
    return nil
end
local function uidNoServidor(...)
    local M = P.maestria
    if not M then return nil, false end
    local at = atacanteDosParams(...)
    if at ~= nil then
        local u = M.uidDoAtacante and M.uidDoAtacante(at) or nil
        return u, true
    end
    local alvo = nil
    local a1 = select(1, ...)
    if a1 ~= nil then local ok, v = pcall(function() return a1:get() end); if ok then alvo = v end end
    local u = (M.uidPerto and M.uidPerto(alvo)) or (M.uidUnico and M.uidUnico()) or nil
    return u, false
end
local function golpe(quem, ...)
    local S = P.servcmd
    local souSrv = S ~= nil and S.ehServidor == true
    -- Cliente de servidor dedicado: mineracao quem conta e o SERVIDOR (com o atacante real). O antigo gancho
    -- RecieveDamageMapObject_ToClient chegava aqui para QUALQUER objeto do mapa danificado (inclusive as estruturas de
    -- producao da base trabalhadas pelos pals, com Attacker vazio), contava tudo como golpe do jogador e ainda travava
    -- ~40 ms por chamada; foi removido.
    if quem == "mineracao" and clienteDeServidor() then return end
    -- Servidor dedicado: arvores/Gauntlet/arena continuam sendo contados pelos clientes (foliage etc.)
    if souSrv and quem ~= "mineracao" then return end
    local r = rajada[quem]
    local agora = os.clock()
    local g = gst[quem]
    g.f = g.f + 1
    if agora > gProx then gProx = agora + 20; pcall(resumoGolpes) end
    if agora - r.ult < GAP and agora - r.ini < TETO then r.ult = agora; g.m = g.m + 1; return end      -- continuacao da rajada: nada a fazer
    local uid = nil
    if souSrv then
        local temAtor
        uid, temAtor = uidNoServidor(...)
        if not uid then
            g.a = g.a + 1
            if logSrv[quem] < 8 then
                logSrv[quem] = logSrv[quem] + 1
                P.log("maestrias: golpe " .. quem .. " no servidor ignorado: " .. (temAtor and "atacante nao e de jogador online" or "atacante nao legivel e nenhum jogador online"))
            end
            return
        end
    elseif not foiOJogador(quem, ...) then g.a = g.a + 1; return end
    local confirmado, dano = danoConfirmado(quem, ...)
    if not confirmado then
        g.d = g.d + 1
        if nRecusa < 12 then nRecusa = nRecusa + 1; P.log(string.format("maestrias: golpe em %s recusado, dano = %s", quem, tostring(dano))) end
        return
    end
    g.ok = g.ok + 1
    r.ult, r.ini = agora, agora
    -- fora da pilha do gancho: o uso (toast, XP, gravacao) roda no jogo logo depois, nao dentro da chamada do jogo
    ExecuteInGameThread(function() pcall(P.maestria.uso, quem, uid) end)
end
pcall(RegisterHook, "/Script/Pal.PalFoliageISMComponentBase:OnReceiveDamageInClient", function(self, ...) golpe("arvores", ...) end)
-- Mineracao: o progresso e do SERVIDOR (por jogador, v2.3.8+), entao o golpe e contado no proprio servidor:
--  - OnDamage_ServerInternal (modelo do no de pedra/minerio: so dispara para objetos que soltam item ao quebrar,
--    ou seja, nos de pedra/minerio, e nao as estruturas da base trabalhadas pelos pals);
--  - RequestDamageMapObject_ToServer (pedido de dano ao objeto do mapa) fica como reserva no servidor; o mesmo golpe
--    pelos dois ganchos cai na trava de rajada (GAP/TETO) e conta 1 uso so.
-- No single-player/host (mesmo processo) vale o caminho local de sempre (foiOJogador).
local okPed, errPed = pcall(RegisterHook, "/Script/Pal.PalNetworkMapObjectComponent:RequestDamageMapObject_ToServer", function(self, ...) golpe("mineracao", ...) end)
local okSrv, errSrv = pcall(RegisterHook, "/Script/Pal.PalMapObjectItemDropOnDamagModel:OnDamage_ServerInternal", function(self, ...) golpe("mineracao", ...) end)
P.log("maestrias: gancho de mineracao (servidor, pelo atacante) " .. (okSrv and "instalado" or ("FALHOU: " .. tostring(errSrv)))
    .. "; pedido do cliente " .. (okPed and "instalado" or ("FALHOU: " .. tostring(errPed))))
P.log("maestrias: gatilhos ligados (chefe de masmorra, arvore, pedra)")

-- ---------------------------------------------------------------- Grand Voyager (expedicoes)
-- XP: ao coletar a recompensa (modelo da expedicao com State=3 atualiza o bau). Uma vez por expedicao: a trava
-- solta quando uma nova expedicao e iniciada naquele modelo.
local pago = {}
local iniciada = {}
-- Id da missao: PalMapObjectCharacterTeamMissionModel.TargetMissionId (ex. DUNGEON_GRASS) existe enquanto a expedicao esta em andamento e
-- volta a "None" quando conclui. Guardado por modelo (endereco) ao iniciar, ao atualizar o bau e por varredura periodica.
local missaoDe = {}
local function lerMissao(o, a)
    local id = P.safe(function() return o.TargetMissionId:ToString() end)
    if type(id) == "string" and id ~= "" and id ~= "None" then missaoDe[a] = id end
end
local function endereco(self)
    local o = P.safe(function() return self:get() end)
    return o and P.safe(function() return o:GetAddress() end), o
end
pcall(RegisterHook, "/Script/Pal.PalMapObjectCharacterTeamMissionModel:RequestStartMission_ServerInternal", function(self)
    local a, o = endereco(self)
    if a then pago[a] = nil; iniciada[a] = true end
    if a and o then lerMissao(o, a) end
end)
pcall(RegisterHook, "/Script/Pal.PalMapObjectCharacterTeamMissionModel:OnUpdateItemContainerContents_ServerInternal", function(self)
    local a, o = endereco(self)
    if not a then return end
    if o then lerMissao(o, a) end
    if pago[a] then return end
    local st = P.num(P.safe(function() return o.State end))
    if st ~= 3 then return end
    pago[a] = true
    local id = missaoDe[a]; missaoDe[a] = nil
    -- World Conquerer: vale tambem para expedicao iniciada em outra sessao (o ledger so aceita cada id uma vez)
    if P.conquerer then
        if type(id) == "string" and id ~= "" and id ~= "None" then
            local novo = P.conquerer.registrar("expedition", id, 1)
            P.log("conquerer: expedicao " .. id .. (novo and " registrada" or " ja registrada (sem novo premio)"))
        else
            P.log("conquerer: expedicao concluida sem id de missao conhecido (iniciada antes de a varredura ler o modelo): nao conta")
        end
    end
    -- so conta XP de maestria de expedicao iniciada nesta sessao: ao carregar o save, as ja concluidas disparam este gancho de novo (XP em dobro)
    if not iniciada[a] then P.log("maestrias: expedicao ja concluida ao carregar o save; sem XP"); return end
    iniciada[a] = nil
    if P.cfg.conquererTeste then
        P.log("conquerer TESTE expedition: " .. tostring(id))
    end
    local uid = (P.maestria and P.maestria.uidPerto) and P.maestria.uidPerto(o) or nil   -- quem esta no posto de expedicao
    P.noJogo(function() P.maestria.xp("expedicao", nil, "expedicao concluida (recompensa coletada)", uid) end)
end)

local function varreMissoes()
    pcall(function()
        for _, o in ipairs(FindAllOf("PalMapObjectCharacterTeamMissionModel") or {}) do
            if P.valid(o) then
                local a = P.safe(function() return o:GetAddress() end)
                if a then lerMissao(o, a) end
            end
        end
    end)
    ExecuteWithDelay(30000, function() ExecuteInGameThread(varreMissoes) end)
end
ExecuteWithDelay(20000, function() ExecuteInGameThread(varreMissoes) end)

-- Bonus: multiplica Min/Max das linhas PWE_EX_* da loteria (as recompensas das expedicoes), guardando os originais.
local EXP_CAP = 999999
local origExp, chaveExp = {}, nil
local function premiosExpedicao()
    local m = P.maestria.mult("expedicao")
    if chaveExp == m then return end
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Item/DT_ItemLotteryDataTable.DT_ItemLotteryDataTable") end)
    if not P.valid(dt) then return end
    local n, amostra = 0, {}
    pcall(function()
        dt:ForEachRow(function(nome, row)
            local s = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
            if type(s) ~= "string" or not s:find("^PWE_EX_") then return end
            local o = origExp[s]
            if not o then
                o = { P.num(P.safe(function() return row.MinNum end)) or 0, P.num(P.safe(function() return row.MaxNum end)) or 0 }
                origExp[s] = o
            end
            if o[2] > 0 then
                pcall(function() row.MinNum = math.min(EXP_CAP, math.max(1, math.floor(o[1] * m + 0.5))) end)
                pcall(function() row.MaxNum = math.min(EXP_CAP, math.max(1, math.floor(o[2] * m + 0.5))) end)
                n = n + 1
                if #amostra < 3 and o[2] > 1 then          -- le de volta (original -> valor agora na tabela)
                    amostra[#amostra + 1] = string.format("%s %d-%d -> %s-%s", s, o[1], o[2],
                        tostring(P.num(P.safe(function() return row.MinNum end))), tostring(P.num(P.safe(function() return row.MaxNum end))))
                end
            end
        end)
    end)
    if n > 0 then chaveExp = m end
    P.log("maestrias: amostra de expedicao: " .. table.concat(amostra, " | "))
    P.log(string.format("maestrias: recompensas de expedicao x%.2f (%d linhas)", m, n))
end

-- Bonus da Arena real: multiplica Min/Max dos premios (primeira vitoria e repetidas) em DT_ArenaSoloRewardTable.
local origAr, chaveAr, dtArena = {}, nil, nil
local function premiosArena()
    local m = P.maestria.mult("arenareal")
    if chaveAr == m then return end
    if not P.valid(dtArena) then
        dtArena = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Arena/DT_ArenaSoloRewardTable.DT_ArenaSoloRewardTable") end)
        if not P.valid(dtArena) then
            pcall(function()
                for _, t in ipairs(FindAllOf("DataTable") or {}) do
                    local nm = P.safe(function() return t:GetFName():ToString() end)
                    if nm == "DT_ArenaSoloRewardTable" then dtArena = t; break end
                end
            end)
        end
    end
    if not P.valid(dtArena) then P.log("maestrias: DT_ArenaSoloRewardTable nao encontrada"); return end
    local n, amostra = 0, {}
    pcall(function()
        dtArena:ForEachRow(function(nome, row)
            local rn = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end) or "?"
            for _, campo in ipairs({ "FirstClearReward", "RepeatClearReward" }) do
                pcall(function()
                    row[campo]:ForEach(function(i, el)
                        local e = el:get()
                        local k = rn .. "." .. campo .. "." .. i
                        local o = origAr[k]
                        if not o then o = { P.num(e.Min) or 0, P.num(e.Max) or 0 }; origAr[k] = o end
                        if o[2] > 0 then
                            e.Min = math.min(EXP_CAP, math.max(1, math.floor(o[1] * m + 0.5)))
                            e.Max = math.min(EXP_CAP, math.max(1, math.floor(o[2] * m + 0.5)))
                            n = n + 1
                            if #amostra < 3 then amostra[#amostra + 1] = string.format("%s %d-%d -> %s-%s", k, o[1], o[2], tostring(P.num(e.Min)), tostring(P.num(e.Max))) end
                        end
                    end)
                end)
            end
        end)
    end)
    if n > 0 then chaveAr = m end
    P.log("maestrias: amostra de arena: " .. table.concat(amostra, " | "))
    P.log(string.format("maestrias: recompensas da arena x%.2f (%d itens)", m, n))
end
local anterior = P.maestriaNivelMudou
function P.maestriaNivelMudou(id)
    if anterior then pcall(anterior, id) end
    if id == "expedicao" then chaveExp = nil; premiosExpedicao() end
    if id == "arenareal" then chaveAr = nil; premiosArena() end
end
local function ciclo()
    ExecuteInGameThread(function() pcall(premiosExpedicao); pcall(premiosArena) end)
    ExecuteWithDelay(120000, ciclo)
end
ExecuteWithDelay(40000, ciclo)

-- ---------------------------------------------------------------- Arena real do jogo
-- OnArenaSequenceEnd dispara varias vezes por luta; BattleResultInfo.BattleResult: 0 = em andamento, 1 = vitoria, 2 = derrota.
local ultimaArena = -1000
pcall(RegisterHook, "/Script/Pal.PalArenaSequencer:OnArenaSequenceEnd", function(self)
    local o = P.safe(function() return self:get() end)
    if not o then return end
    local r = P.num(P.safe(function() return o.BattleResultInfo.BattleResult end))
    if r ~= 1 then return end
    if P.cfg.conquererTeste then
        local rank = P.safe(function() return o.BattleResultInfo.Rank end)
            or P.safe(function() return o.ArenaRank end)
            or P.safe(function() return o.Rank end)
        P.log("conquerer TESTE arena: rank=" .. tostring(P.num(rank) or rank))
    end
    if os.clock() - ultimaArena < 15 then return end
    ultimaArena = os.clock()
    if P.conquerer then
        -- catalogo: 7 vitorias de arena. Chave = rank da luta quando legivel; sem ele, proximo indice livre (ate 7).
        local rk = P.num(P.safe(function() return o.BattleResultInfo.Rank end))
            or P.num(P.safe(function() return o.ArenaRank end)) or P.num(P.safe(function() return o.Rank end))
        P.log("conquerer: vitoria na arena, rank=" .. tostring(rk))
        P.noJogo(function()
            if rk then pcall(P.conquerer.registrar, "arena", tostring(rk), 1)
            else pcall(P.conquerer.registrarProximo, "arena", 7, 1) end
        end)
    end
    local uid = (P.maestria and P.maestria.uidPerto) and P.maestria.uidPerto(o) or nil     -- quem esta na arena
    P.noJogo(function() P.maestria.xp("arenareal", nil, "vitoria na arena", uid) end)
end)
