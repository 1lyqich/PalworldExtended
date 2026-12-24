-- Maestrias: XP por atividade, 15 niveis cada, bonus que depende da dificuldade. Progresso POR SAVE (mundo novo = zerado).
-- No SERVIDOR DEDICADO o progresso e POR JOGADOR (PWE_maestrias_<mundo>.lua: { jogadores = { [uid] = {xp, uso} } });
-- no single-player/host e no CLIENTE de servidor dedicado o arquivo e plano ({xp, uso}) e vale para o jogador local
-- (no cliente dedicado ele e o espelho do SEU progresso no servidor).
-- API (usada pelos outros modulos):
--   P.maestria.xp(id, n, motivo, uid)   soma XP (ja multiplicado por xpPor se n == nil); uid = dono do evento (opcional)
--   P.maestria.mult(id)                1 + bonus (ex.: 1.6 = +60%)
--   P.maestria.uso(id, uid)             conta um uso (mineracao/arvores): a cada 'usosPorXp' usos soma 1 XP
--   P.maestria.como(uid, fn, ...)       roda fn com o progresso/bonus do jogador uid (servidor)
--   P.maestria.nivelDe/bonusDe/multDe/qtdDe/reducaoDe(uid, id)   leitura do progresso de um jogador especifico
--   P.maestria.uidPerto(alvo) / uidDeAtor(ator) / uidUnico() / uidsNoSubsolo(z)   atribuicao de eventos do servidor
-- Logs: "maestria: ..." no log.txt.
local P = PWE
local ok, D = pcall(require, "dados_maestrias")
if not ok or type(D) ~= "table" then P.log("maestria: dados_maestrias.lua nao encontrado"); return end

local function SC() return P.servcmd end                -- servcmd.lua carrega por ultimo: consultar so em tempo de execucao
local function ehClienteDedicado()
    local S = SC()
    if not S or not S.clienteRemoto then return false end
    local okc, r = pcall(S.clienteRemoto)
    return okc and r == true
end
-- este processo e o servidor multijogador (dedicado, ou host forcado com cfg.souServidor)? -> progresso por jogador
local function ehServidor()
    local S = SC()
    return S ~= nil and S.ehServidor == true
end

-- ---------------------------------------------------------------- arquivo de progresso
-- servidor: { jogadores = { [uid] = {xp, uso} }, legado = {xp, uso}, legadoDono = uid }
-- local/cliente: { xp, uso } (progresso do jogador local / espelho do proprio progresso no servidor)
local function normalizarEntrada(e)
    if type(e) ~= "table" then e = {} end
    if type(e.xp) ~= "table" then e.xp = {} end
    if type(e.uso) ~= "table" then e.uso = {} end
    return e
end
local function normalizarArquivo(p)
    if ehServidor() then
        if type(p.jogadores) ~= "table" then p.jogadores = {} end
        for uid, e in pairs(p.jogadores) do
            if type(uid) == "string" and uid ~= "" and type(e) == "table" then normalizarEntrada(e) else p.jogadores[uid] = nil end
        end
        if type(p.xp) == "table" or type(p.uso) == "table" then
            -- formato antigo (v2.3.8: progresso unico do mundo): guarda como legado, que vai para o primeiro jogador
            if type(p.legado) ~= "table" then
                p.legado = { xp = type(p.xp) == "table" and p.xp or {}, uso = type(p.uso) == "table" and p.uso or {} }
            end
            p.xp, p.uso = nil, nil
            P.log("maestria: arquivo do servidor estava no formato antigo (progresso unico); guardado como legado do primeiro jogador")
        end
        if type(p.legado) == "table" then p.legado = normalizarEntrada(p.legado) end
    else
        if type(p.jogadores) ~= "table" then       -- (arquivo do servidor lido antes de saber o modo: nao estraga)
            p.xp = type(p.xp) == "table" and p.xp or {}
            p.uso = type(p.uso) == "table" and p.uso or {}
        end
    end
end
local prog, salvar = P.progSave("PWE_maestrias", normalizarArquivo)
local M = { D = D }
P.maestria = M

-- ---------------------------------------------------------------- contexto de jogador (servidor multijogador)
-- uidForcado: nil = automatico (P.ctx, posto por P.usarJogador); false = sem jogador em foco (leitura global do servidor);
-- string = este uid (evento atribuido a ele). No cliente/local uidAtivo() e sempre nil (o arquivo e do jogador local).
local uidForcado = nil
local function uidAtivo()
    if uidForcado == false then return nil end
    if type(uidForcado) == "string" and uidForcado ~= "" then return uidForcado end
    local c = P.ctx
    if type(c) == "table" then
        local u = c.uid
        if type(u) == "string" and u ~= "" then return u end
    end
    return nil
end

-- posicao (x, y, z) de um ator, modelo, pawn, componente ou tabela {X,Y,Z}
local function posDe(a)
    if type(a) == "table" then
        local x, y, z = P.num(a.X or a.x), P.num(a.Y or a.y), P.num(a.Z or a.z)
        if x and y then return x, y, z or 0 end
        local sub = a.modelo or a.ator or a.pawn or a.camp or a.obj
        if sub ~= nil then a = sub end
    end
    for _ = 1, 4 do
        if not P.valid(a) then return nil end
        local tr = P.safe(function() return a:GetTransform() end)
        local t = tr and P.safe(function() return tr.Translation end)
        local x = t and P.num(P.safe(function() return t.X end))
        local y = t and P.num(P.safe(function() return t.Y end))
        if x and y then return x, y, P.num(P.safe(function() return t.Z end)) or 0 end
        local l = P.safe(function() return a:K2_GetActorLocation() end)
        x = l and P.num(P.safe(function() return l.X end))
        y = l and P.num(P.safe(function() return l.Y end))
        if x and y then return x, y, P.num(P.safe(function() return l.Z end)) or 0 end
        local o = P.safe(function() return a:GetOwner() end)
        if not (P.valid(o) and o ~= a) then return nil end
        a = o
    end
end

-- jogadores online (servidor): lista {uid, pc, pawn, x, y, z}, em cache por 1,5 s
local online, onlineT, onlineGer = {}, -100, nil
local function atualizarOnline(forcar)
    local agora = P.agora()
    if not forcar and onlineGer == P.geracao and (agora - onlineT) < 1.5 then return online end
    onlineT, onlineGer = agora, P.geracao
    local out = {}
    if ehServidor() then
        local pcs = P.safe(function() return FindAllOf("PalPlayerController") end)
        if type(pcs) == "table" then
            for _, pc in ipairs(pcs) do
                if P.valid(pc) then
                    local uid = P.safe(function() return P.uidJogador(pc) end)
                    if type(uid) == "string" and uid ~= "" then
                        local pawn = P.safe(function() return pc.Pawn end)
                        local x, y, z = posDe(pawn)
                        out[#out + 1] = { uid = uid, pc = pc, pawn = pawn, x = x, y = y, z = z }
                    end
                end
            end
        end
    end
    online = out
    return online
end
function M.uidUnico()
    local on = atualizarOnline()
    if #on == 1 then return on[1].uid end
    return nil
end
-- jogador mais proximo de alvo (ator/modelo/tabela de posicao); sem posicao, o unico online (se houver so um)
function M.uidPerto(alvo)
    local x, y, z = posDe(alvo)
    local on = atualizarOnline()
    if x then
        local melhor, dist = nil, math.huge
        for _, j in ipairs(on) do
            if j.x then
                local dx, dy, dz = j.x - x, j.y - y, (j.z or 0) - (z or 0)
                local d = dx * dx + dy * dy + dz * dz
                if d < dist then melhor, dist = j.uid, d end
            end
        end
        if melhor then return melhor end
    end
    if #on == 1 then return on[1].uid end
    return nil
end
-- jogadores online abaixo de zLim (dentro de masmorra: Z < -30000)
function M.uidsNoSubsolo(zLim)
    local out = {}
    for _, j in ipairs(atualizarOnline()) do
        if j.z and j.z < (zLim or -30000) then out[#out + 1] = j.uid end
    end
    return out
end
-- uid de um ator/personagem: PlayerController, pawn do jogador ou pal (OwnerPlayerUId); sobe por GetOwner se preciso
function M.uidDeAtor(a)
    for _ = 1, 4 do
        if not P.valid(a) then return nil end
        local uid = P.safe(function() return P.uidJogador(a) end)
        if type(uid) == "string" and uid ~= "" then return uid end
        local ip = P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter end)
        if P.valid(ip) then
            local function g(x)
                if x == nil then return nil end
                local A, B, C, Dd = P.num(P.safe(function() return x.A end)), P.num(P.safe(function() return x.B end)),
                    P.num(P.safe(function() return x.C end)), P.num(P.safe(function() return x.D end))
                if not (A and B and C and Dd) then return nil end
                if A == 0 and B == 0 and C == 0 and Dd == 0 then return nil end
                return string.format("%x-%x-%x-%x", A, B, C, Dd)
            end
            return g(P.safe(function() return ip.IndividualId.PlayerUId end))
                or g(P.safe(function() return ip.SaveParameter.OwnerPlayerUId end))
        end
        local o = P.safe(function() return a:GetOwner() end)
        if not (P.valid(o) and o ~= a) then return nil end
        a = o
    end
end
-- servidor: uid do jogador online dono deste ator (pawn ou montaria do PlayerController); nil se nao e de jogador online.
-- Usado no gancho de mineracao do servidor: FPalDamageInfo.Attacker aponta o pawn (ou a montaria) de quem bateu.
function M.uidDoAtacante(ator)
    if not P.valid(ator) then return nil end
    local ea = P.safe(function() return ator:GetAddress() end)
    if not ea or ea == 0 then return nil end
    for _, j in ipairs(atualizarOnline()) do
        local pawn = j.pawn
        if P.valid(pawn) and P.safe(function() return pawn:GetAddress() end) == ea then return j.uid end
        if P.valid(j.pc) then
            local mont = P.safe(function() return j.pc:GetRiderCharacter() end)
            if P.valid(mont) and P.safe(function() return mont:GetAddress() end) == ea then return j.uid end
        end
    end
    return nil
end

-- entrada de progresso (xp/uso) do jogador uid no servidor; no modo local/cliente devolve o proprio prog (arquivo plano)
local function entradaDe(uid)
    if not ehServidor() then return prog end
    if type(uid) ~= "string" or uid == "" then uid = "local" end
    local j = prog.jogadores
    if type(j) ~= "table" then j = {}; prog.jogadores = j end
    local e = j[uid]
    if type(e) ~= "table" then
        e = { xp = {}, uso = {} }
        j[uid] = e
        local leg = prog.legado
        if type(leg) == "table" and (prog.legadoDono == nil or prog.legadoDono == uid) then
            for k, v in pairs(leg.xp or {}) do e.xp[k] = v end
            for k, v in pairs(leg.uso or {}) do e.uso[k] = v end
            prog.legado, prog.legadoDono = nil, uid
            P.log("maestria: progresso antigo do mundo passado para o jogador " .. uid)
        end
    end
    return e
end
-- entrada para LEITURA de um id: no servidor sem jogador em foco usa o MELHOR nivel entre os jogadores online
-- (ou entre todos os salvos, se ninguem estiver online): as tabelas do jogo no servidor sao uma so para todos
local function entradaLeitura(id)
    if not ehServidor() then return prog end
    local uid = uidAtivo()
    if uid then return entradaDe(uid) end
    local melhor, mx = nil, -1
    local function ver(e)
        if type(e) ~= "table" or type(e.xp) ~= "table" then return end
        local x = tonumber(e.xp[id]) or 0
        if x > mx then melhor, mx = e, x end
    end
    local on = atualizarOnline()
    for _, j in ipairs(on) do ver((prog.jogadores or {})[j.uid]) end
    if not melhor then for _, e in pairs(prog.jogadores or {}) do ver(e) end end
    if melhor then return melhor end
    if type(prog.legado) == "table" then return prog.legado end
    return { xp = {}, uso = {} }
end
-- roda fn com o progresso/bonus do jogador uid (servidor). Sem uid, roda no contexto atual (P.ctx) ou global.
function M.como(uid, fn, ...)
    if uid == nil or uid == "" then return fn(...) end
    local antes = uidForcado
    uidForcado = uid
    local r = table.pack(pcall(fn, ...))
    uidForcado = antes
    if not r[1] then P.log("maestria: erro no contexto do jogador " .. tostring(uid) .. ": " .. tostring(r[2])); return nil end
    return table.unpack(r, 2, r.n)
end

local POS = { muito_facil = 0, facil = 0.25, normal = 0.5, dificil = 0.75, muito_dificil = 1 }
local function posDif()
    local d = P.dif and P.dif.atual
    return POS[d] or 0.5                           -- "Launcher" (personalizado) conta como Normal
end

-- multiplicador do GANHO de XP pela dificuldade (Muito Facil x1 ... Muito Dificil x5; "Launcher" = Normal)
local XP_DIF = { muito_facil = 1, facil = 2, normal = 3, dificil = 4, muito_dificil = 5 }
function M.xpMult()
    local d = P.dif and P.dif.atual
    return XP_DIF[d] or 3
end

-- curva de XP TOTAL por nivel. Com custoNivel = {muito_facil, muito_dificil}: custo por nivel interpolado pela dificuldade
local cacheCurva = {}
function M.curva(id)
    local d = D.maestrias[id]
    if not d then return {} end
    if not d.custoNivel then return d.curva end
    local custo = d.custoNivel[1] + (d.custoNivel[2] - d.custoNivel[1]) * posDif()
    local c = cacheCurva[id]
    if c and c.custo == custo then return c.tab end
    local tab = {}
    for i = 1, 15 do tab[i] = math.floor(custo * i + 0.5) end
    cacheCurva[id] = { custo = custo, tab = tab }
    return tab
end

function M.def(id) return D.maestrias[id] end
function M.xpAtual(id) local e = entradaLeitura(id); return tonumber(e.xp[id]) or 0 end
function M.usoAtual(id) local e = entradaLeitura(id); return tonumber(e.uso[id]) or 0 end
-- MODO DE TESTE: se existir ue4ss/Mods/PWE_teste_maestria.txt, ele forca o nivel (nao mexe no XP salvo).
--   "15"            -> todas as maestrias no nivel 15
--   "laboratorio=5" -> uma por linha (id=nivel); "*=3" vale para as demais. Renomeie/apague o arquivo para voltar ao normal.
local teste, testeLido, testeArq = nil, -100, P.MODS .. "/PWE_teste_maestria.txt"
local function lerTeste()
    if os.clock() - testeLido < 4 then return teste end
    testeLido = os.clock()
    local novo = nil
    local f = io.open(testeArq, "r")
    if f then
        novo = {}
        for linha in f:lines() do
            local k, v = linha:match("^%s*([%w_%*]+)%s*=%s*(%d+)")
            if not k then v = linha:match("^%s*(%d+)%s*$"); k = v and "*" end
            if k and v then novo[k] = math.min(15, tonumber(v)) end
        end
        f:close()
    end
    local mudou = {}
    for _, id in ipairs(D.ordem) do
        local a = teste and (teste[id] or teste["*"]) or nil
        local b = novo and (novo[id] or novo["*"]) or nil
        if a ~= b then mudou[#mudou + 1] = id end
    end
    teste = novo
    if #mudou > 0 then
        P.log("maestria: MODO DE TESTE " .. (novo and "ligado" or "desligado") .. " (" .. #mudou .. " maestrias mudaram de nivel)")
        ExecuteWithDelay(500, function()
            for _, id in ipairs(mudou) do if P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end end
        end)
    end
    return teste
end

local function nivelEm(e, id)
    local d = D.maestrias[id]
    if not d then return 0 end
    local t = lerTeste()
    if t then
        local v = t[id] or t["*"]
        if v then return math.min(v, #M.curva(id)) end
    end
    local x, n = tonumber(e.xp[id]) or 0, 0
    for i, lim in ipairs(M.curva(id)) do if x >= lim then n = i end end
    return n
end
function M.nivel(id) return nivelEm(entradaLeitura(id), id) end
function M.porNivel(id)
    local d = D.maestrias[id]
    if not d then return 0 end
    return d.facil + (d.dificil - d.facil) * posDif()
end
function M.bonus(id) return M.nivel(id) * M.porNivel(id) end            -- em %
function M.reducao(id)                                                   -- 2o bonus (so Lab Master): % de reducao de materiais
    local d = D.maestrias[id]
    if not d or not d.reducaoMax then return 0 end
    return d.reducaoMax * M.nivel(id) / #M.curva(id)
end
function M.qtd(id)                                                       -- bonus fixo de quantidade (nao depende da dificuldade)
    local d = D.maestrias[id]
    if not d then return 0 end
    if d.qtdCada then return math.floor(M.nivel(id) / d.qtdCada) end
    if d.qtdNivel then return M.nivel(id) * d.qtdNivel end
    return 0
end
function M.mult(id) return 1 + M.bonus(id) / 100 end
function M.proximo(id)                                                   -- XP total do proximo nivel (nil no maximo)
    local d = D.maestrias[id]
    return d and M.curva(id)[M.nivel(id) + 1] or nil
end
function M.nivelDe(uid, id) return M.como(uid, M.nivel, id) or 0 end
function M.bonusDe(uid, id) return M.como(uid, M.bonus, id) or 0 end
function M.multDe(uid, id) return M.como(uid, M.mult, id) or 1 end
function M.qtdDe(uid, id) return M.como(uid, M.qtd, id) or 0 end
function M.reducaoDe(uid, id) return M.como(uid, M.reducao, id) or 0 end

local function fmt(v) return (string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")) end

-- ---------------------------------------------------------------- sincronizacao com o servidor dedicado (parte 1)
-- No servidor dedicado o progresso de CADA jogador mora no arquivo do servidor (por uid). O cliente conectado a ele
-- (dono ou amigo) espelha o SEU progresso (vem junto com o estado das quests: quests.lua -> questnet.lua) e manda de
-- volta os eventos que so o cliente ve (golpes em arvore/pedra, Gauntlet, Last Gladiator, arena...), marcados com o uid.
-- As funcoes ficam no fim do arquivo; aqui so as variaveis usadas por M.xp/M.uso.
local espelhoAtivo, ultimaSig, mundoDaSig = false, nil, nil
local pendUso, fila = {}, {}
local mcDe = {}            -- servidor: % de XP extra do Multicutter informado pelo cliente de cada jogador ("maestria <uid> mc x <pct>")
local mcEnviado = nil      -- cliente: ultimo % de Multicutter enviado ao servidor
local uidCache, uidT = nil, -100
local enfileirar, uidCliente, motivoLimpo, verificarGlobal
local ultimoLocal, ultimoRemoto, aplicandoRemoto = {}, {}, false
local JANELA_DUP = { masmorra = 30, arenareal = 20, invasao = 20, gauntlet = 10, arena = 10, expedicao = 10, laboratorio = 5, cozinha = 3, criacao = 3, fazenda = 3, rancho = 3 }
local JANELA_PADRAO = 15
local function janela(id) return JANELA_DUP[id] or JANELA_PADRAO end

local sujo, contLog = false, {}
-- servidor: ignora o evento se o cliente ja mandou o mesmo (ultimoRemoto recente): nao conta em dobro
function M.duplicado(id, uid)
    if aplicandoRemoto then return false end
    local u = uid
    if u == nil then u = uidAtivo() end
    if u then
        local t = ultimoRemoto[u]
        return t ~= nil and (os.clock() - (t[id] or -1e9)) < janela(id)
    end
    for _, t in pairs(ultimoRemoto) do
        if (os.clock() - (t[id] or -1e9)) < janela(id) then return true end
    end
    return false
end
-- Defense rolls are personal. Only the server (or a local world) rolls.
local lastDefense = {}
local function defenseRoll(uid,tier)
    if not P.saveId() or ehClienteDedicado() then return end
    if ehServidor() and (not uid or uid=="") then return end
    local key=tostring(P.saveId())..":"..tostring(uid or "local")
    local now=os.time()
    if now-(lastDefense[key] or 0)<120 then return end
    lastDefense[key]=now
    local chance=9+math.max(1,math.min(13,math.floor(tonumber(tier) or 1)))
    local roll=math.random(100)
    P.log(string.format("Defense skin: tier %s, roll %d of %d%%, player %s",tostring(tier),roll,chance,tostring(uid)))
    if roll>chance then return end
    if ehServidor() then
        local e=entradaDe(uid)
        e.defenseWins=(tonumber(e.defenseWins) or 0)+1
        salvar()
    elseif P.skinPool then
        P.skinPool.dar(1,"defense")
    end
end
function M.defenseVictory(base,tier)
    if ehClienteDedicado() then return end
    if not ehServidor() then return defenseRoll(nil,tier) end
    local x,y,z=posDe(base)
    if not x then P.log("Defense skin: no base position");return end
    for _,j in ipairs(atualizarOnline(true)) do
        if j.x and (j.x-x)^2+(j.y-y)^2+((j.z or 0)-(z or 0))^2<=15000^2 then
            defenseRoll(j.uid,tier)
        end
    end
end
local function defenseXP(uid)
    local siege=P.cerco
    if not siege or siege.ativo or os.time()<(siege.skipDefenseUntil or 0) then return end
    defenseRoll(uid,P.defenseTier and P.defenseTier() or 1)
end
local function claimDefense(est,uid)
    local count=tonumber(est.defenseWins)
    if not count or count<1 or not P.skinPool or not P.skinAsa then return end
    local receipts=prog.defenseClaimed or {}
    local claimed=tonumber(receipts[uid]) or 0
    if claimed>=count then return end
    if P.skinPool.dar(1,"defense")~=1 then return end
    receipts[uid]=claimed+1
    prog.defenseClaimed=receipts
    salvar()
end

local semDono = {}
local xpInterno
-- cliente de servidor dedicado (espelho ligado): o evento vai para o servidor, que soma no SEU progresso (pelo uid)
-- (a recursao com uid chama xpInterno, e nao M.xp, para nao passar duas vezes pelo gancho das quests em quests.lua)
function M.xp(id, n, motivo, uid)
    local d = D.maestrias[id]
    if not d then return end
    if uid ~= nil and uid ~= "" and uid ~= uidAtivo() then
        local antes = uidForcado
        uidForcado = uid
        local okx, e = pcall(xpInterno, id, n, motivo)
        uidForcado = antes
        if not okx then P.log("maestria: erro no XP do jogador " .. tostring(uid) .. ": " .. tostring(e)) end
        return
    end
    return xpInterno(id, n, motivo)
end
xpInterno = function(id, n, motivo)
    local d = D.maestrias[id]
    if espelhoAtivo and not aplicandoRemoto then
        local u = uidCliente()
        if u then
            enfileirar(string.format("maestria %s xp %s %s", u, id, motivoLimpo(motivo)))
            return
        end
    end
    local alvo = uidAtivo()
    if ehServidor() and not alvo then alvo = M.uidUnico() end
    if ehServidor() and not alvo then
        semDono[id] = (semDono[id] or 0) + 1
        if semDono[id] <= 2 or semDono[id] % 25 == 0 then
            P.log(string.format("maestria: evento %s (%s) sem jogador online: ignorado", tostring(id), tostring(motivo)))
        end
        return
    end
    if M.duplicado(id, alvo) then return end
    if id=="invasao" and motivo=="invasao vencida" then pcall(defenseXP,alvo) end
    if not aplicandoRemoto then
        local k = alvo or "*"
        local t = ultimoLocal[k]
        if not t then t = {}; ultimoLocal[k] = t end
        t[id] = os.clock()   -- so o que o SERVIDOR contou sozinho alimenta o dedupe dos eventos do cliente
    end
    local e = entradaDe(alvo)
    n = (n or d.xpPor) * (d.semMultXP and 1 or M.xpMult())
    local antes = nivelEm(e, id)
    local teto = M.curva(id)[#M.curva(id)]
    e.xp[id] = math.min(teto, (tonumber(e.xp[id]) or 0) + n)
    local depois = nivelEm(e, id)
    -- grava em disco no maximo a cada 4 s (ranch/cozinha geram varios eventos por segundo) e o log resume
    if not sujo then
        sujo = true
        ExecuteWithDelay(4000, function() sujo = false; pcall(salvar) end)
    end
    contLog[id] = (contLog[id] or 0) + 1
    if depois > antes or contLog[id] <= 3 or contLog[id] % 25 == 0 or not d.alto then
        local quem = (ehServidor() and alvo) and (" [" .. tostring(alvo) .. "]") or ""
        local bonusPct = nivelEm(e, id) * M.porNivel(id)
        P.log(string.format("maestria: %s%s +%s XP (%s) -> %d/%d XP, nivel %d/%d, bonus %s%% [evento %d]", d.nome, quem, fmt(n), motivo or "?", e.xp[id], teto, depois, #M.curva(id), fmt(bonusPct), contLog[id]))
    end
    if depois > antes then
        local bonusPct = depois * M.porNivel(id)
        P.aviso(string.format("[Mastery] %s reached level %d! (+%s%% %s)", P.T(d.nome), depois, fmt(bonusPct), P.T(d.efeito)), 8,false,{kind="mastery",phase="success",key=tostring(id)})
        if ehServidor() then
            verificarGlobal()          -- as tabelas do servidor seguem o melhor nivel online; so refaz se o global mudou
        elseif P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end
    end
end

-- Passiva "Scholar's Edge" do Plasma Multicutter: com um Multicutter nos slots de arma, mineracao e lenhador ganham +X% de XP
-- (I = 100%, +150% por tier: II 250%, III 400% ... VIII 1150%, God 1300%). Vale o maior entre os Multicutters equipados.
local XP_MULTICUTTER = { LaserMiningTool = 100, LaserMiningTool_God2 = 250, LaserMiningTool_God3 = 400, LaserMiningTool_God4 = 550,
    LaserMiningTool_God5 = 700, LaserMiningTool_God6 = 850, LaserMiningTool_God7 = 1000, LaserMiningTool_God8 = 1150, LaserMiningTool_God = 1300 }
local mcPct, mcQuando = 0, -100
local function bonusMulticutter()
    local agora = P.agora()
    if agora - mcQuando < 2 then return mcPct end
    mcQuando = agora
    local melhor = 0
    local cont = P.containerJogador and P.safe(function() return P.containerJogador("WeaponLoadOutContainerId", 5) end)
    if P.valid(cont) then
        local arr = P.safe(function() return cont.ItemSlotArray end)
        local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, n do
            local sl = P.safe(function() return arr[i] end)
            local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            local v = type(id) == "string" and XP_MULTICUTTER[id]
            if v and v > melhor then melhor = v end
        end
    end
    mcPct = melhor
    return mcPct
end
function M.xpMulticutter() return bonusMulticutter() end

function M.uso(id, uid)
    local d = D.maestrias[id]
    if not d or not d.usosPorXp then return end
    if uid ~= nil and uid ~= "" and uid ~= uidAtivo() then
        local antes = uidForcado
        uidForcado = uid
        local okx, e = pcall(M.uso, id)
        uidForcado = antes
        if not okx then P.log("maestria: erro no uso do jogador " .. tostring(uid) .. ": " .. tostring(e)) end
        return
    end
    -- Multicutter (Scholar's Edge): no cliente/local vale o equipado pelo jogador local; no servidor dedicado, o % que o
    -- cliente do jogador mandou (mcDe[uid]) — o servidor nao tem o inventario de cada um a mao.
    local extra = 0
    if id == "mineracao" or id == "arvores" then
        if ehServidor() then extra = (tonumber(mcDe[uidAtivo()]) or 0) / 100
        else extra = bonusMulticutter() / 100 end
    end
    if espelhoAtivo then                                   -- cliente de servidor dedicado: manda os usos juntos (P.maestriaTick)
        pendUso[id] = (pendUso[id] or 0) + 1 + extra
        return
    end
    local alvo = uidAtivo()
    if ehServidor() and not alvo then alvo = M.uidUnico() end
    local e = entradaDe(alvo)
    e.uso[id] = (tonumber(e.uso[id]) or 0) + 1 + extra
    if e.uso[id] >= d.usosPorXp then
        e.uso[id] = e.uso[id] - d.usosPorXp
        M.xp(id, d.xpPor, "uso", alvo)
    end
end

-- aba do F10
function P.abaMaestrias(C)
    local t, r, caixa, U = C.t, C.r, C.caixa, C.U
    local y0, passo = 126, 80
    for i, id in ipairs(D.ordem) do
        local d = D.maestrias[id]
        local y = y0 + (i - 1) * passo
        local niv, x, prox = M.nivel(id), M.xpAtual(id), M.proximo(id)
        r("faixa", 24, y - 6, U.W - 48, passo - 8)
        C.area(24, y - 6, U.W - 48, passo - 8, function() end)      -- alvo do cursor/controle: permite descer e rolar a lista
        t("titulo", 40, y + 2, 1.0, string.format("%s   Lv %d/%d", P.T(d.nome), niv, #M.curva(id)))
        if d.reducaoMax then t("info", 40, y + 30, 0.9, string.format("-%s%% %s", fmt(M.reducao(id)), P.T(d.efeito)))
        else t("info", 40, y + 30, 0.9, string.format("+%s%% %s  (%s%% per level)", fmt(M.bonus(id)), P.T(d.efeito), fmt(M.porNivel(id)))) end
        if d.reducaoMax then t("info", 40, y + 50, 0.9, string.format("-%s%% research materials  (max %s%% at level %d)", fmt(M.reducao(id)), fmt(d.reducaoMax), #M.curva(id))) end
        if d.qtdMulti then t("info", 40, y + 50, 0.9, string.format("+%dx the base amount and +%d flat %s", M.qtd(id), 2 * M.qtd(id), P.T(d.qtdTexto)))
        elseif d.qtdTexto then t("info", 40, y + 50, 0.9, string.format("+%d %s", M.qtd(id), P.T(d.qtdTexto))) end
        local frac = prox and math.min(1, (x - (M.curva(id)[niv] or 0)) / (prox - (M.curva(id)[niv] or 0))) or 1
        r("fundo", 520, y + 8, 370, 18)
        if frac > 0 then r("ouro", 520, y + 8, 370 * frac, 18) end
        t("textoSuave", 520, y + 32, 0.88, prox and string.format("XP %s / %d  (total %d)", fmt(x), prox, M.curva(id)[#M.curva(id)]) or "MAX LEVEL")
        if d.usosPorXp and (id == "mineracao" or id == "arvores") and M.xpMulticutter() > 0 then t("textoSuave", 520, y + 64, 0.78, string.format("Multicutter bonus: +%d%% mastery XP", M.xpMulticutter())) end
        if d.usosPorXp then t("textoSuave", 520, y + 50, 0.78, string.format("%d uses = 1 XP  (%d/%d)", d.usosPorXp, math.floor(M.usoAtual(id)), d.usosPorXp)) end
    end
    t("textoSuave", 40, y0 + #D.ordem * passo, 0.85, "Progress is per save (a new world starts at zero). Bonus per level depends on the difficulty.")
end

-- ---------------------------------------------------------------- sincronizacao com o servidor dedicado (parte 2)
local MOTIVO_MAX = 48
motivoLimpo = function(m)
    local s = tostring(m or "evento"):gsub("[\r\n\t]", " "):gsub("%s+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if #s > MOTIVO_MAX then s = s:sub(1, MOTIVO_MAX) end
    if s == "" then s = "evento" end
    return s
end
uidCliente = function()
    if uidCache and (P.agora() - uidT) < 5 then return uidCache end
    local okc, u = pcall(function() return P.uidJogador() end)
    if okc and type(u) == "string" and u ~= "" then uidCache, uidT = u, P.agora() end
    return uidCache
end
local function enviar(cmd)
    local S = SC()
    if not (S and S.enviar) then return false end
    local okc, r = pcall(S.enviar, cmd)
    return okc and r == true
end
enfileirar = function(cmd)
    if #fila >= 120 then
        if not fila.cheia then fila.cheia = true; P.log("maestria: fila cheia; evento descartado: " .. cmd) end
        return
    end
    fila[#fila + 1] = cmd
end
local function copiarNumeros(t)
    local out = {}
    if type(t) == "table" then
        for _, id in ipairs(D.ordem) do
            local v = tonumber(t[id])
            if v and v > 0 then out[id] = v end
        end
    end
    return out
end
-- SERVIDOR: estado de UM jogador para publicar ao cliente dele (vai junto com o estado das quests, quests.lua/questnet.lua)
function M.estado(uid)
    if not P.saveId() then return nil end
    local e
    if ehServidor() then
        if type(uid) ~= "string" or uid == "" then return nil end
        e = entradaDe(uid)
    else
        e = prog
    end
    local xp, uso, partes = {}, {}, {}
    for _, id in ipairs(D.ordem) do
        xp[id] = tonumber(e.xp[id]) or 0
        uso[id] = tonumber(e.uso[id]) or 0
        partes[#partes + 1] = tostring(xp[id]) .. "/" .. tostring(uso[id])
    end
    local wins=tonumber(e.defenseWins) or 0
    return { sig = table.concat(partes, ",")..":"..wins, xp = xp, uso = uso, defenseWins=wins }
end
-- CLIENTE: espelha o SEU progresso publicado pelo servidor. O arquivo local vira a copia do seu progresso (o XP que so
-- existia aqui, de antes desta versao, e levado uma vez para o servidor pelo comando "import").
local sujoEsp, ultLogEsp = false, -1000
local function salvarEspelho()
    if sujoEsp then return end
    sujoEsp = true
    ExecuteWithDelay(2000, function() sujoEsp = false; pcall(salvar) end)
end
function M.aplicarRemoto(est)
    if type(est) ~= "table" or type(est.sig) ~= "string" then return end
    if not ehClienteDedicado() then return end
    local sid = P.saveId()
    if not sid then return end
    if sid ~= mundoDaSig then mundoDaSig, ultimaSig = sid, nil end
    local uid = uidCliente()
    if not uid then return end
    pcall(claimDefense,est,uid)
    if est.sig == ultimaSig then return end
    local primeira = not espelhoAtivo
    if prog.espelho ~= 2 then
        local partes = {}
        for _, id in ipairs(D.ordem) do
            local meu, dele = tonumber(prog.xp[id]) or 0, tonumber(est.xp and est.xp[id]) or 0
            if meu > dele then
                if not enviar(string.format("maestria %s import %s %d", uid, id, math.floor(meu))) then return end   -- tenta de novo no proximo estado
                partes[#partes + 1] = id .. "=" .. math.floor(meu)
            end
        end
        if #partes > 0 then P.log("maestria: progresso local levado para o SEU progresso no servidor: " .. table.concat(partes, " ")) end
        prog.espelho = 2
    end
    local antes, mudou = {}, false
    for _, id in ipairs(D.ordem) do antes[id] = M.nivel(id) end
    prog.xp = copiarNumeros(est.xp)
    prog.uso = copiarNumeros(est.uso)
    ultimaSig = est.sig
    if primeira then
        espelhoAtivo = true
        P.log("maestria: sincronizada com o servidor dedicado (progresso por jogador: o SEU fica no servidor; eventos do cliente vao pelo servcmd)")
        pcall(salvar)
    else
        salvarEspelho()
    end
    for _, id in ipairs(D.ordem) do
        local dep = M.nivel(id)
        if dep > antes[id] then
            mudou = true
            local d = D.maestrias[id]
            P.aviso(string.format("[Mastery] %s reached level %d! (+%s%% %s)", P.T(d.nome), dep, fmt(M.bonus(id)), P.T(d.efeito)), 8,false,{kind="mastery",phase="success",key=tostring(id)})
            if P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end
        end
    end
    if mudou or primeira or (P.agora() - ultLogEsp) >= 60 then
        ultLogEsp = P.agora()
        local n, ps = 0, {}
        for _, id in ipairs(D.ordem) do
            local x = tonumber(est.xp[id]) or 0
            if x > 0 then n = n + 1; ps[#ps + 1] = id .. "=" .. fmt(x) end
        end
        P.log(string.format("maestria: espelho do servidor atualizado (%d maestrias com XP: %s)", n, table.concat(ps, " ")))
    end
end
-- SERVIDOR: as tabelas do jogo (producao, laboratorio, expedicao, arena, cerco...) sao UMA so no processo do servidor e
-- seguem o melhor nivel entre os jogadores online. Quando esse valor global muda (jogador entrou/saiu/subiu), refaz.
local globalNiveis = {}
verificarGlobal = function()
    if not ehServidor() then return end
    local antes = uidForcado
    uidForcado = false                      -- leitura global (melhor jogador online / todos)
    local mudou = {}
    for _, id in ipairs(D.ordem) do
        local n = M.nivel(id)
        if globalNiveis[id] ~= nil and globalNiveis[id] ~= n then mudou[#mudou + 1] = id end
        globalNiveis[id] = n
    end
    uidForcado = antes
    if #mudou > 0 then
        local ps = {}
        for _, id in ipairs(mudou) do ps[#ps + 1] = id .. "=" .. tostring(globalNiveis[id]) end
        P.log("maestria: nivel global do servidor mudou (" .. table.concat(ps, " ") .. ")")
        if P.maestriaNivelMudou then
            for _, id in ipairs(mudou) do pcall(P.maestriaNivelMudou, id) end
        end
    end
end
-- CLIENTE (dedicado): manda os usos acumulados (arvore/pedra) e a fila de eventos pelo servcmd, no maximo 1 vez por segundo
-- SERVIDOR: atualiza a lista de jogadores online e confere o nivel global das tabelas
local ultimoUsoEnvio = -100
function P.maestriaTick(b)
    if ehServidor() then
        if (b or 0) % 4 == 0 then
            atualizarOnline(true)
            verificarGlobal()
        end
        return
    end
    if not ehClienteDedicado() then
        if #fila > 0 then fila = {} end
        return
    end
    if espelhoAtivo then
        local uid = uidCliente()
        if uid then
            local agora = P.agora()
            for _, id in ipairs(D.ordem) do
                local d, p = D.maestrias[id], pendUso[id]
                if d and d.usosPorXp and p and p >= 1 and (p >= d.usosPorXp or (agora - ultimoUsoEnvio) >= 1) then
                    local n = math.floor(p)
                    pendUso[id] = p - n
                    enfileirar(string.format("maestria %s uso %s %d", uid, id, n))
                    ultimoUsoEnvio = agora
                end
            end
            -- % de XP extra do Multicutter equipado (mineracao/arvores): o servidor conta a mineracao pelo atacante e
            -- precisa desse valor para somar os usos extras (como o cliente fazia ao mandar "uso")
            local mc = math.floor(bonusMulticutter() + 0.5)
            if mc ~= mcEnviado then
                mcEnviado = mc
                enfileirar(string.format("maestria %s mc x %d", uid, mc))
            end
        end
    end
    local enviados = 0
    while #fila > 0 and enviados < 6 do
        if not enviar(fila[1]) then break end
        table.remove(fila, 1)
        enviados = enviados + 1
    end
    if #fila == 0 then fila.cheia = nil end
end
-- SERVIDOR: recebe do cliente um evento de maestria (servcmd "maestria <uid> <acao> <id> [arg]")
local relJan, relN, relLog = {}, {}, {}
local function dentroDoLimite(uid, max)
    local j = math.floor(os.time() / 60)
    if relJan[uid] ~= j then relJan[uid], relN[uid] = j, 0 end
    relN[uid] = (relN[uid] or 0) + 1
    return relN[uid] <= max
end
function P.maestriaRemoto(uid, acao, id, arg)
    if type(uid) ~= "string" or uid == "" then return "uid invalido" end
    if acao == "mc" then
        -- cliente informa o % de XP extra do Multicutter equipado (mineracao/arvores); o servidor usa nos usos que ele
        -- mesmo conta (mineracao pelo atacante). O id da linha e so um marcador ("x").
        if not dentroDoLimite(uid, 40) then return "limite de eventos" end
        local pct = tonumber(arg) or 0
        if pct < 0 then pct = 0 elseif pct > 2000 then pct = 2000 end
        mcDe[uid] = pct
        return "ok"
    end
    local d = D.maestrias[id]
    if not d then return "maestria desconhecida: " .. tostring(id) end
    local antes = uidForcado
    uidForcado = uid
    local okr, r = pcall(function()
        if acao == "xp" then
            if not dentroDoLimite(uid, 90) then return "limite de eventos" end
            local agora = os.clock()
            local t = ultimoLocal[uid]
            if t and agora - (t[id] or -1e9) < janela(id) then
                if not relLog[id] or agora - relLog[id] > 5 then
                    relLog[id] = agora
                    P.log(string.format("maestria: evento '%s' de %s ignorado (o servidor ja contou ha %.1f s)", tostring(id), tostring(uid), agora - (t[id] or agora)))
                end
                return "duplicado"
            end
            aplicandoRemoto = true
            local okx, e = pcall(M.xp, id, nil, motivoLimpo(arg))
            aplicandoRemoto = false
            if not okx then return "erro: " .. tostring(e) end
            local tr = ultimoRemoto[uid]
            if not tr then tr = {}; ultimoRemoto[uid] = tr end
            tr[id] = os.clock()
            return "ok"
        elseif acao == "uso" then
            if not d.usosPorXp then return "maestria sem uso: " .. tostring(id) end
            if not dentroDoLimite(uid, 150) then return "limite de eventos" end
            local n = math.floor(tonumber(arg) or 0)
            if n < 1 then return "uso invalido: " .. tostring(arg) end
            n = math.min(n, d.usosPorXp * 2)
            local e = entradaDe(uid)
            e.uso[id] = (tonumber(e.uso[id]) or 0) + n
            while e.uso[id] >= d.usosPorXp do
                e.uso[id] = e.uso[id] - d.usosPorXp
                M.xp(id, d.xpPor, "uso")
            end
            return "ok"
        elseif acao == "import" then
            if not dentroDoLimite(uid, 40) then return "limite de eventos" end
            local xp = math.floor(tonumber(arg) or 0)
            if xp < 1 then return "import invalido: " .. tostring(arg) end
            local teto = M.curva(id)[#M.curva(id)]
            if xp > teto then xp = teto end
            local e = entradaDe(uid)
            local atual = tonumber(e.xp[id]) or 0
            if xp <= atual then return "ok" end
            local antesN = nivelEm(e, id)
            e.xp[id] = xp
            local depoisN = nivelEm(e, id)
            P.log(string.format("maestria: %s importado do cliente %s: %d/%d XP, nivel %d/%d", d.nome, tostring(uid), xp, teto, depoisN, #M.curva(id)))
            if depoisN > antesN and P.maestriaNivelMudou then pcall(P.maestriaNivelMudou, id) end
            pcall(salvar)
            return "ok"
        end
        return "acao desconhecida: " .. tostring(acao)
    end)
    uidForcado = antes
    if not okr then return "erro: " .. tostring(r) end
    return r
end
P.aoNovoMundo(function()
    espelhoAtivo, ultimaSig, mundoDaSig, uidCache = false, nil, nil, nil
    pendUso, fila = {}, {}
    mcDe, mcEnviado = {}, nil
    online, onlineT, onlineGer = {}, -100, nil
    ultimoLocal, ultimoRemoto, aplicandoRemoto = {}, {}, false
    uidForcado = nil
    globalNiveis = {}
end)

P.log("maestria: ligada (" .. #D.ordem .. " maestrias, dificuldade " .. tostring(P.dif and P.dif.atual) .. ")")
