-- Perfis de base: salva a lista de pals que trabalham na base mais proxima e troca a base inteira por outro perfil.
-- Carregar: manda para o Palbox quem nao esta no perfil e traz do Palbox quem esta (ate o limite da base).
-- Pals do perfil que estao no time, em outra base ou mortos ficam de fora (aviso no fim).
-- Usa os mesmos pedidos que a interface do Palbox faz (PalNetworkBaseCampComponent). Perfis por save: ue4ss/Mods/PWE_bases_<save>.lua
local P = PWE
local B = {}
P.bases = B

local prog, salvar = P.progSave("PWE_bases", function(p) p.perfis = p.perfis or {}; p.apelidos = p.apelidos or {}; p.grupos = p.grupos or {}; p.travados = p.travados or {} end)
B.msg = ""
B.job = nil
local POR_BATIDA = 3          -- pedidos de troca por batida (0,25 s)
local TENTATIVAS = 6          -- batidas esperando um pal mudar de lugar antes de desistir dele

-- ------------------------------------------------------------------ utilitarios
local function n(f) return P.num(P.safe(f)) or 0 end
local function guidT(g) return { A = n(function() return g.A end), B = n(function() return g.B end), C = n(function() return g.C end), D = n(function() return g.D end) } end
local function guidS(g) local t = guidT(g); return string.format("%x-%x-%x-%x", t.A % 2^32, t.B % 2^32, t.C % 2^32, t.D % 2^32) end
local function vazioG(t) return t.A == 0 and t.B == 0 and t.C == 0 and t.D == 0 end

local diag = false
local function slotInfo(slot)
    local h = P.safe(function() return slot:GetHandle() end)
    if not P.valid(h) then h = P.safe(function() return slot.Handle end) end
    if not P.valid(h) then return nil end
    local ip = P.safe(function() return h:TryGetIndividualParameter() end)
    local g = P.safe(function() return h.ID.InstanceId end)
    if (not g or vazioG(guidT(g))) and P.valid(ip) then g = P.safe(function() return ip.IndividualId.InstanceId end) end
    if not g or vazioG(guidT(g)) then return nil end
    local idx = P.num(P.safe(function() return slot:GetSlotIndex() end)) or P.num(P.safe(function() return slot.SlotIndex end))
    local nome, nivel = "?", 0
    if P.valid(ip) then
        local nick = P.safe(function() return ip.SaveParameter.NickName:ToString() end)
        local cid = P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
        nome = (nick and nick ~= "") and nick or P.nomePal(cid)
        nivel = n(function() return ip.SaveParameter.Level end)
    end
    if not diag then diag = true; P.log(string.format("bases: slot lido (indice %s, handle %s, ip %s)", tostring(idx), tostring(P.valid(h)), tostring(P.valid(ip)))) end
    local uid = P.valid(ip) and P.safe(function() return ip.IndividualId.PlayerUId end)
    return { iid = guidS(g), g = guidT(g), uid = uid and guidT(uid) or nil, idx = idx, nome = nome, nivel = nivel }
end

-- slots de um container: lista de { slot, info|nil }
local function ler(cont)
    local out = {}
    if not P.valid(cont) then return out end
    pcall(function()
        cont.SlotArray:ForEach(function(_, e)
            local s = e:get()
            if P.valid(s) then out[#out + 1] = { slot = s, info = slotInfo(s) } end
        end)
    end)
    return out
end
local function contId(cont) return { ID = guidT(P.safe(function() return cont.ID.ID end)) } end
local function slotId(cont, idx) return { ContainerId = contId(cont), SlotIndex = idx } end

-- nomes que a fonte do F10 nao desenha (o jogo da um nome interno em japones as bases sem nome) viram "Base N"
local function legivel(s) return type(s) == "string" and s ~= "" and not s:find("[\128-\255]") end
function B.textoSeguro(s, reserva) if legivel(s) then return s end return reserva or "?" end
local function nomeBase(camp, bases)
    local ap = prog.apelidos and prog.apelidos[guidS(P.safe(function() return camp.ID end))]
    if type(ap) == "string" and ap ~= "" then return ap end
    local nome = P.safe(function() return camp:GetBaseCampName():ToString() end)
    if legivel(nome) then return nome end
    local ids, meu = {}, guidS(P.safe(function() return camp.ID end))
    for _, b in ipairs(bases or {}) do ids[#ids + 1] = guidS(P.safe(function() return b.ID end)) end
    table.sort(ids)
    for i, x in ipairs(ids) do if x == meu then return "Base " .. i end end
    return "Base"
end

B.nomeCamp = nomeBase
-- nome (apelido do jogador ou o do jogo) de uma base pelo id; reserva = nome salvo no perfil
function B.nomeDeId(id, reserva)
    local ap = id and prog.apelidos and prog.apelidos[id]
    if type(ap) == "string" and ap ~= "" then return ap end
    return B.textoSeguro(reserva, "Base")
end
local contextoMemo, contextoQuando, contexto_ = nil, -10, nil
local function contexto()
    if contextoMemo and os.clock() - contextoQuando < 2 then return table.unpack(contextoMemo) end
    local a, b = contexto_()
    contextoMemo, contextoQuando = { a, b }, os.clock()
    return a, b
end
contexto_ = function()
    local bcm = P.safe(function() return FindFirstOf("PalBaseCampManager") end)
    local bases = P.safe(function() return FindAllOf("PalBaseCampModel") end)
    if not P.valid(bcm) or not bases or next(bases) == nil then return nil, "no base found" end
    local _, eu = P.jogadorIP()
    local loc = eu and P.safe(function() return eu:K2_GetActorLocation() end)
    if not loc then return nil, "player not found" end
    local camp = P.safe(function() return bcm:GetNearestBaseCamp(loc) end)
    if not P.valid(camp) then return nil, "stay inside your base" end
    local base = P.safe(function() return camp.WorkerDirector.CharacterContainer end)
    local ps = P.safe(function() return FindFirstOf("PalPlayerState") end)
    local box = ps and P.safe(function() return ps:GetPalStorage().TargetContainer end)
    if not (P.valid(base) and P.valid(box)) then return nil, "base or Palbox not found" end
    return {
        camp = camp, base = base, box = box,
        campId = guidT(P.safe(function() return camp.ID end)),
        campS = guidS(P.safe(function() return camp.ID end)),
        dono = guidT(P.safe(function() return camp.OwnerMapObjectInstanceId end)),
        nome = nomeBase(camp, bases),
        net = P.safe(function() return FindFirstOf("PalNetworkBaseCampComponent") end),
        ncc = P.safe(function() return FindFirstOf("PalNetworkCharacterContainerComponent") end),
    }
end
B.contexto = contexto                                         -- reviver.lua: pals da base mais proxima

-- componentes dos pals que estao no mundo, por iid (so os da base interessam)
local function componentes()
    local m = {}
    for _, c in ipairs(P.safe(function() return FindAllOf("PalCharacterParameterComponent") end) or {}) do
        local g = P.safe(function() return c.IndividualParameter.IndividualId.InstanceId end)
        if g then m[guidS(g)] = c end
    end
    return m
end
local NADA = "0-0-0-0"
local function trabalhoFixo(comp)
    if not P.valid(comp) then return nil end
    if P.safe(function() return comp:IsAssignedFixed() end) ~= true then return nil end
    local w = P.safe(function() return comp:GetWorkId() end)
    if not w or guidS(w) == NADA then return nil end
    return guidT(w)
end

-- ------------------------------------------------------------------ resumo da base atual (para a aba)
local cacheAtual = { t = -100, v = nil }
function B.atual()                                               -- a aba redesenha a cada clique/botao: guarda 3 s
    if P.agora() - cacheAtual.t < 3 then return cacheAtual.v end
    local c = contexto()
    local v = nil
    if c then
        local slots = ler(c.base)
        local n_ = 0
        for _, s in ipairs(slots) do if s.info then n_ = n_ + 1 end end
        v = { nome = c.nome, pals = n_, max = #slots, id = c.campS }
    end
    cacheAtual.t, cacheAtual.v = P.agora(), v
    return v
end
function B.perfis() return prog.perfis end

-- ------------------------------------------------------------------ salvar / atualizar / renomear / apagar
local function capturar()
    local c, erro = contexto()
    if not c then return nil, erro end
    local pals, comps, fixos = {}, componentes(), 0
    for _, s in ipairs(ler(c.base)) do
        local i = s.info
        if i then
            local w = trabalhoFixo(comps[i.iid])
            if w then fixos = fixos + 1 end
            pals[#pals + 1] = { id = i.iid, g = i.g, uid = i.uid, nome = i.nome, nivel = i.nivel, fixo = w }
        end
    end
    if #pals == 0 then return nil, "this base has no Pals" end
    P.log(string.format("bases: capturados %d pals, %d com trabalho fixo", #pals, fixos))
    return pals, c.nome, fixos, c.campS
end
function B.salvarNovo(nome)
    local pals, base, fixos, bid = capturar()
    if not pals then P.aviso(P.TF("[Base Profiles] %s", P.T(base)), 4,false,{kind="base",phase="error"}); return end
    local lista = prog.perfis
    nome = (nome and nome ~= "") and nome or ("Profile " .. (#lista + 1))
    lista[#lista + 1] = { nome = nome, base = base, baseId = bid, pals = pals }
    salvar()
    P.aviso(string.format("[Base Profiles] '%s' saved (%d Pals, %d fixed jobs)", nome, #pals, fixos), 4,false,{kind="base",phase="result"})
    B.sincronizarExpedicao(true)
end
function B.atualizar(i)
    local p = prog.perfis[i]; if not p then return end
    local pals, base, fixos, bid = capturar()
    if not pals then P.aviso(P.TF("[Base Profiles] %s", P.T(base)), 4,false,{kind="base",phase="error"}); return end
    if p.baseId and p.baseId ~= bid then
        P.aviso(string.format("[Base Profiles] '%s' belongs to %s - go to that base to update it", p.nome, B.nomeDeId(p.baseId, p.base)), 5,false,{kind="base",phase="error"}); return
    end
    p.pals, p.base, p.baseId = pals, base, bid
    salvar()
    P.aviso(string.format("[Base Profiles] '%s' updated (%d Pals, %d fixed jobs)", p.nome, #pals, fixos), 4,false,{kind="base",phase="result"})
    B.sincronizarExpedicao(true)
end
function B.renomear(i, nome)
    local p = prog.perfis[i]; if not p or not nome or nome == "" then return end
    p.nome = nome; salvar()
end
-- apelido da base (vale para a aba Bases e para a PalBoxSearch)
function B.renomearBase(id, nome)
    if not id then return end
    nome = (nome or ""):gsub("^%s+", ""):gsub("%s+$", "")
    prog.apelidos[id] = (nome ~= "") and nome or nil
    salvar()
    cacheAtual.t = -100
    contextoMemo = nil
    P.aviso(P.TF("[Bases] %s", (nome ~= "") and P.TF("renamed to '%s'", nome) or P.T("name reset")), 3,false,{kind="base",phase="result"})
    if P.busca and P.busca.nomes then P.busca.nomes() end
end
function B.apagar(i)
    local p = table.remove(prog.perfis, i)
    salvar()
    if p then P.aviso(P.TF("[Base Profiles] '%s' deleted", p.nome), 3,false,{kind="base",phase="result"}) end
    B.sincronizarExpedicao(true)
end

-- ------------------------------------------------------------------ carregar (aos poucos, no relogio)
function B.carregar(i)
    local p = prog.perfis[i]; if not p then return end
    if B.job then P.aviso("[Base Profiles] a profile is already loading", 3,false,{kind="base",phase="error"}); return end
    local c, erro = contexto()
    if not c then P.aviso(P.TF("[Base Profiles] %s", P.T(erro)), 4,false,{kind="base",phase="error"}); return end
    if not p.baseId then
        p.baseId = c.campS; salvar()                 -- perfil antigo: passa a pertencer a esta base
        P.log("bases: perfil '" .. p.nome .. "' ligado a base " .. c.nome)
    elseif p.baseId ~= c.campS then
        P.aviso(string.format("[Base Profiles] '%s' belongs to %s - go to that base to load it", p.nome, B.nomeDeId(p.baseId, p.base)), 5,false,{kind="base",phase="error"})
        return
    end
    local quer = {}
    for _, x in ipairs(p.pals) do quer[x.id] = x end
    B.job = { baseId = c.campS, perfil = p, quer = quer, fase = "sair", saiu = 0, entrou = 0, falha = {}, esperando = {}, cheia = false }
    B.msg = P.TF("loading '%s'...", p.nome)
    P.log(string.format("bases: carregando '%s' (%d pals) na base %s", p.nome, #p.pals, c.nome))
end

-- Clone Formation: copia a formacao de outra base para a base mais proxima e carrega, se nenhum pal estiver em uso em outra base
function B.clonar(i)
    local p = prog.perfis[i]; if not p then return end
    if B.job then P.aviso("[Clone Formation] a profile is already loading", 3,false,{kind="base",phase="error"}); return end
    local c, erro = contexto()
    if not c then P.aviso(P.TF("[Clone Formation] %s", P.T(erro)), 4,false,{kind="base",phase="error"}); return end
    if p.baseId == c.campS then P.aviso("[Clone Formation] this formation already belongs to this base - use Load", 4,false,{kind="base",phase="error"}); return end
    local quer = {}
    for _, x in ipairs(p.pals) do quer[x.id] = true end
    local bases = P.safe(function() return FindAllOf("PalBaseCampModel") end) or {}
    local uso, nUso, ondeS, onde = {}, 0, {}, {}
    for _, camp in ipairs(bases) do
        if P.valid(camp) and guidS(P.safe(function() return camp.ID end)) ~= c.campS then
            local cont = P.safe(function() return camp.WorkerDirector.CharacterContainer end)
            local nm = nomeBase(camp, bases)
            for _, s in ipairs(ler(cont)) do
                if s.info and quer[s.info.iid] and not uso[s.info.iid] then
                    uso[s.info.iid] = true; nUso = nUso + 1
                    if not ondeS[nm] then ondeS[nm] = true; onde[#onde + 1] = nm end
                end
            end
        end
    end
    if nUso > 0 then
        P.aviso(string.format("[Clone Formation] cannot clone: %d Pal(s) are in use at %s", nUso, table.concat(onde, ", ")), 6,false,{kind="base",phase="error"})
        P.log("bases: clonar bloqueado, " .. nUso .. " pals em uso")
        return
    end
    local copia = { nome = ((p.nome or "Profile") .. " (clone)"):sub(1, 24), base = c.nome, baseId = c.campS, pals = {} }
    for _, x in ipairs(p.pals) do copia.pals[#copia.pals + 1] = { id = x.id, g = x.g, uid = x.uid, nome = x.nome, nivel = x.nivel } end
    prog.perfis[#prog.perfis + 1] = copia
    salvar()
    P.aviso(P.TF("[Clone Formation] cloned to %s (fixed jobs are not copied) - loading...", c.nome), 5,false,{kind="base",phase="request"})
    B.carregar(#prog.perfis)
end

local function pedir(c, oQue, cont, idx)
    if oQue == "sair" then
        if P.valid(c.net) and pcall(function() c.net:RequestMoveWorkerToPalBox_ToServer(c.campId, slotId(cont, idx), 0, c.dono) end) then return true end
        return P.valid(c.ncc) and pcall(function() c.ncc:RequestMoveToPalBox_ToServer_Rep(slotId(cont, idx), contId(c.box), 0) end)
    else
        if P.valid(c.net) and pcall(function() c.net:RequestMoveCharacterToWorker_ToServer(c.campId, slotId(cont, idx), contId(c.base), c.dono) end) then return true end
        return P.valid(c.ncc) and pcall(function() c.ncc:RequestMove_ToServer_Rep(slotId(cont, idx), contId(c.base)) end)
    end
end

-- Palbox -> base escolhida (mesmo longe dela): usado pela aba PalBoxSearch. slot = slot do Palbox, camp = PalBaseCampModel
function B.enviarParaBase(slot, camp)
    if not (P.valid(slot) and P.valid(camp)) then return false, "slot or base not found" end
    local ps = P.safe(function() return FindFirstOf("PalPlayerState") end)
    local box = ps and P.safe(function() return ps:GetPalStorage().TargetContainer end)
    local base = P.safe(function() return camp.WorkerDirector.CharacterContainer end)
    if not (P.valid(box) and P.valid(base)) then return false, "Palbox or base container not found" end
    local idx = P.num(P.safe(function() return slot:GetSlotIndex() end)) or P.num(P.safe(function() return slot.SlotIndex end))
    if not idx then return false, "slot index not found" end
    local c = {
        camp = camp, base = base, box = box,
        campId = guidT(P.safe(function() return camp.ID end)),
        dono = guidT(P.safe(function() return camp.OwnerMapObjectInstanceId end)),
        net = P.safe(function() return FindFirstOf("PalNetworkBaseCampComponent") end),
        ncc = P.safe(function() return FindFirstOf("PalNetworkCharacterContainerComponent") end),
    }
    local ok = pedir(c, "entrar", box, idx)
    P.log("bases: enviar pal do Palbox (slot " .. tostring(idx) .. ") para a base -> " .. tostring(ok))
    return ok and true or false, ok and nil or "request refused"
end

local function terminar(c)
    local J = B.job
    local txtFix = ""
    if J.fixados or J.fixFalha then txtFix = string.format(", %d jobs fixed", J.fixados or 0) .. ((J.fixFalha or 0) > 0 and string.format(" (%d failed)", J.fixFalha) or "") end
    local faltam = 0
    for id in pairs(J.quer) do if not J.dentro or not J.dentro[id] then faltam = faltam + 1 end end
    local txt = string.format("'%s' loaded: %d out, %d in", J.perfil.nome, J.saiu, J.entrou) .. txtFix
    if faltam > 0 then txt = txt .. string.format(", %d not found%s", faltam, J.cheia and " (base full)" or " (party, other base or dead)") end
    B.msg = txt
    P.aviso(P.TF("[Base Profiles] %s", P.T(txt)), 6,false,{kind="base",phase="result"})
    P.log("bases: " .. txt)
    B.job = nil
end

local function pedirFixo(c, x, w)
    local ind = { PlayerUId = x.uid or { A = 0, B = 0, C = 0, D = 0 }, InstanceId = x.g, DebugName = "" }
    if w then return pcall(function() c.net:RequestFixedAssignWorkInBaseCamp_ToServer(c.campId, w, ind) end) end
    return false
end
local function soltar(c, x, w)
    local ind = { PlayerUId = x.uid or { A = 0, B = 0, C = 0, D = 0 }, InstanceId = x.g, DebugName = "" }
    return pcall(function() c.net:RequestUnassignWorkInBaseCamp_ToServer(c.campId, w, ind) end)
end

-- depois que todos entraram: espera os pals aparecerem e refixa cada um no trabalho salvo (e solta quem nao era fixo)
local ESPERA_FIX, TENT_FIX = 12, 5
local function fixar(c)
    local J = B.job
    if not P.valid(c.net) then terminar(c); return end
    J.fix = J.fix or { espera = ESPERA_FIX, t = {}, ok = {} }
    local F = J.fix
    if F.espera > 0 then F.espera = F.espera - 1; return end
    F.espera = 4                                  -- confere de novo a cada 1 s
    local comps = componentes()
    local feitos, pend = 0, false
    for id, x in pairs(J.quer) do
        if J.dentro[id] and x.g and not F.ok[id] then
            local comp = comps[id]
            local atual = trabalhoFixo(comp)
            local alvo = x.fixo
            local certo = (alvo == nil and atual == nil) or (alvo and atual and guidS(alvo) == guidS(atual))
            if certo then F.ok[id] = true
            elseif (F.t[id] or 0) >= TENT_FIX then F.ok[id] = "falha"; P.log("bases: nao fixou " .. (x.nome or id))
            elseif P.valid(comp) and feitos < 10 then
                F.t[id] = (F.t[id] or 0) + 1
                if atual and (not alvo or guidS(alvo) ~= guidS(atual)) then soltar(c, x, atual) end
                if alvo then pedirFixo(c, x, alvo) end
                feitos = feitos + 1
                pend = true
            else
                pend = true                       -- ainda nao apareceu no mundo
                F.t[id] = (F.t[id] or 0) + (P.valid(comp) and 0 or 0.25)
            end
        end
    end
    if not pend then
        J.fixados, J.fixFalha = 0, 0
        for id, v in pairs(F.ok) do
            if v == "falha" then J.fixFalha = J.fixFalha + 1 elseif J.quer[id] and J.quer[id].fixo then J.fixados = J.fixados + 1 end
        end
        terminar(c)
    end
end


-- ------------------------------------------------------------------ formacoes do grupo (time do jogador) + bloqueio de expedicao
-- Salva os pals do time; carregar manda para o Palbox quem nao esta na formacao e traz do Palbox quem esta.
-- Todo pal que esta em uma formacao salva (de grupo ou perfil de base) recebe a marca nativa "excluir das expedicoes".
B.gmsg = ""
B.gjob = nil
local ENTRAR_NO_GRUPO = true    -- usa o mesmo pedido da interface (RequestSwapWorkerSlot_ToServer: slot do Palbox <-> slot vazio do grupo); NAO usar AddOtomoHandleToFreeSlot (duplica o pal)
local ZERO = { A = 0, B = 0, C = 0, D = 0 }
local function pedirSwapGrupo(box, idx, party, li, modo)
    local net = P.safe(function() return FindFirstOf("PalNetworkBaseCampComponent") end)
    if not P.valid(net) then return false, "network component not found" end
    local camp, dono = ZERO, ZERO
    if modo == 2 then
        local c = contexto()
        if c then camp, dono = c.campId, c.dono end
    end
    return pcall(function() net:RequestSwapWorkerSlot_ToServer(camp, slotId(box, idx), slotId(party, li), dono) end)
end
local function boxEPs()
    local ps = P.safe(function() return FindFirstOf("PalPlayerState") end)
    return ps and P.safe(function() return ps:GetPalStorage().TargetContainer end)
end
local function contGrupo()
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local oh = P.valid(util) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
    if not P.valid(oh) then oh = P.safe(function() return FindFirstOf("PalOtomoHolderComponentBase") end) end
    if not P.valid(oh) then return nil end
    local cont = P.safe(function() return oh:TryGetContainer() end)
    if not P.valid(cont) then cont = P.safe(function() return oh.CharacterContainer end) end
    return P.valid(cont) and cont or nil
end
local function idxLivre(party, usados)
    for _, e in ipairs(ler(party)) do
        if not e.info then
            local ix = P.num(P.safe(function() return e.slot:GetSlotIndex() end)) or P.num(P.safe(function() return e.slot.SlotIndex end))
            if ix and not (usados and usados[ix]) then return ix end
        end
    end
end
function B.grupos() return prog.grupos end
local function capturarGrupo()
    local cont = contGrupo()
    if not cont then return nil, "party not found" end
    local pals = {}
    for _, s in ipairs(ler(cont)) do
        local i = s.info
        if i then pals[#pals + 1] = { id = i.iid, g = i.g, uid = i.uid, nome = i.nome, nivel = i.nivel } end
    end
    if #pals == 0 then return nil, "your party is empty" end
    return pals
end
function B.grupoSalvar(nome)
    local pals, erro = capturarGrupo()
    if not pals then B.gmsg = erro; P.aviso(P.TF("[Party Formations] %s", P.T(erro)), 4,false,{kind="base",phase="error"}); return end
    nome = (nome and nome ~= "") and nome or ("Party " .. (#prog.grupos + 1))
    prog.grupos[#prog.grupos + 1] = { nome = nome, pals = pals }
    salvar(); B.sincronizarExpedicao(true)
    B.gmsg = string.format("'%s' saved (%d Pals)", nome, #pals)
    P.aviso(P.TF("[Party Formations] %s", P.T(B.gmsg)), 4,false,{kind="base",phase="result"})
end
function B.grupoAtualizar(i)
    local g = prog.grupos[i]; if not g then return end
    local pals, erro = capturarGrupo()
    if not pals then B.gmsg = erro; P.aviso(P.TF("[Party Formations] %s", P.T(erro)), 4,false,{kind="base",phase="error"}); return end
    g.pals = pals; salvar(); B.sincronizarExpedicao(true)
    B.gmsg = string.format("'%s' updated (%d Pals)", g.nome, #pals)
    P.aviso(P.TF("[Party Formations] %s", P.T(B.gmsg)), 4,false,{kind="base",phase="result"})
end
function B.grupoRenomear(i, nome)
    local g = prog.grupos[i]; if not g or not nome or nome == "" then return end
    g.nome = nome; salvar()
end
function B.grupoApagar(i)
    local g = table.remove(prog.grupos, i)
    salvar(); B.sincronizarExpedicao(true)
    if g then B.gmsg = P.TF("'%s' deleted", g.nome); P.aviso(P.TF("[Party Formations] %s", B.gmsg), 3,false,{kind="base",phase="result"}) end
end
function B.grupoCarregar(i)
    local g = prog.grupos[i]; if not g then return end
    if not ENTRAR_NO_GRUPO then B.gmsg = "Load is disabled for now (being fixed)"; P.aviso(P.TF("[Party Formations] %s", P.T(B.gmsg)), 4,false,{kind="base",phase="error"}); return end
    if B.gjob then P.aviso("[Party Formations] a formation is already loading", 3,false,{kind="base",phase="error"}); return end
    local quer = {}
    for _, x in ipairs(g.pals) do quer[x.id] = x end
    B.gjob = { g = g, quer = quer, fase = "sair", saiu = 0, entrou = 0, esperando = {}, falha = {}, t = 0 }
    B.gmsg = "loading '" .. g.nome .. "'..."
end
local function grupoTick()
    local J = B.gjob
    local party, box = contGrupo(), boxEPs()
    local ncc = P.safe(function() return FindFirstOf("PalNetworkCharacterContainerComponent") end)
    if not (party and P.valid(box) and P.valid(ncc)) then B.gmsg = "load stopped: party or Palbox not found"; B.gjob = nil; return end
    J.t = J.t + 1
    if J.t > 240 then B.gmsg = "load timed out"; B.gjob = nil; return end
    local naEq, livres = {}, 0
    local slots = ler(party)
    if J.fase == "sair" then J.usados = {} end
    for _, s in ipairs(slots) do if s.info then naEq[s.info.iid] = true else livres = livres + 1 end end
    for id, e in pairs(J.esperando) do
        local mudou = (e.fase == "sair") ~= (naEq[id] == true)
        if mudou then
            J.esperando[id] = nil
            if e.fase == "sair" then J.saiu = J.saiu + 1 else J.entrou = J.entrou + 1 end
        else
            e.t = e.t + 1
            if e.t >= TENTATIVAS then J.esperando[id] = nil; J.falha[id] = true; P.log("grupo: pal " .. id .. " nao mudou (" .. e.fase .. ")") end
        end
    end
    local feitos = 0
    if J.fase == "sair" then
        for _, s in ipairs(slots) do
            if feitos >= POR_BATIDA then break end
            local i = s.info
            if i and not J.quer[i.iid] and not J.esperando[i.iid] and not J.falha[i.iid] then
                local ok = pcall(function() ncc:RequestMoveToPalBox_ToServer_Rep(slotId(party, i.idx), contId(box), 0) end)
                if ok then J.esperando[i.iid] = { fase = "sair", t = 0 } else J.falha[i.iid] = true end
                feitos = feitos + 1
            end
        end
        if feitos == 0 and next(J.esperando) == nil then J.fase = "entrar" end
        return
    end
    local pend = false
    for id in pairs(J.quer) do if not naEq[id] and not J.falha[id] then pend = true; break end end
    if pend and livres > 0 and ENTRAR_NO_GRUPO then
        for _, s in ipairs(ler(box)) do
            if feitos >= POR_BATIDA or livres <= 0 then break end
            local i = s.info
            if i and J.quer[i.iid] and not naEq[i.iid] and not J.esperando[i.iid] and not J.falha[i.iid] then
                J.usados = J.usados or {}
                local li = idxLivre(party, J.usados)
                local ok = false
                if li then J.usados[li] = true; ok = pedirSwapGrupo(box, i.idx, party, li, B.modoGrupo or 1) end
                if ok then J.esperando[i.iid] = { fase = "entrar", t = 0 } else J.falha[i.iid] = true end
                feitos = feitos + 1; livres = livres - 1
            end
        end
    end
    if feitos == 0 and next(J.esperando) == nil then
        local faltam = 0
        for id in pairs(J.quer) do if not naEq[id] then faltam = faltam + 1 end end
        local txt = string.format("'%s' loaded: %d out, %d in", J.g.nome, J.saiu, J.entrou)
        if faltam > 0 then txt = txt .. string.format(", %d not found (in a base, dead or full party)", faltam) end
        B.gmsg = txt; P.aviso(P.TF("[Party Formations] %s", P.T(txt)), 6,false,{kind="base",phase="result"}); P.log("grupo: " .. txt)
        if P.busca and P.busca.escanear then P.busca.escanear() end
        B.gjob = nil
    end
end

-- Palbox -> time (usado pela aba PalBoxSearch). slot = slot do Palbox
function B.enviarParaGrupo(slot)
    if not ENTRAR_NO_GRUPO then return false, "disabled for now (being fixed)" end
    if not P.valid(slot) then return false, "slot not found" end
    local party, box = contGrupo(), boxEPs()
    local ncc = P.safe(function() return FindFirstOf("PalNetworkCharacterContainerComponent") end)
    if not (party and P.valid(box) and P.valid(ncc)) then return false, "party or Palbox not found" end
    local livre = false
    for _, s in ipairs(ler(party)) do if not s.info then livre = true; break end end
    if not livre then return false, "your party is full" end
    local idx = P.num(P.safe(function() return slot:GetSlotIndex() end)) or P.num(P.safe(function() return slot.SlotIndex end))
    if not idx then return false, "slot index not found" end
    local li = idxLivre(party)
    if not li then return false, "your party is full" end
    local info = slotInfo(slot)
    local iid = info and info.iid
    P.log(string.format("grupo: enviar (box %s slot %s -> party %s slot %s) iid=%s", guidS(P.safe(function() return box.ID.ID end)), tostring(idx), guidS(P.safe(function() return party.ID.ID end)), tostring(li), tostring(iid)))
    local function chegou()
        for _, e in ipairs(ler(party)) do if e.info and e.info.iid == iid then return true end end
        return false
    end
    local metodos = { { "swap-zero", function() return pedirSwapGrupo(box, idx, party, li, 1) end },
        { "swap-base", function() return pedirSwapGrupo(box, idx, party, li, 2) end } }
    if B.modoGrupo == 2 then metodos = { metodos[2], metodos[1] } end
    local function tentar(k)
        local m = metodos[k]
        if not m then P.log("grupo: nenhum metodo funcionou"); B.gmsg = "could not move Pal to party (see log)"; return end
        local ok, err = m[2]()
        P.log("grupo: metodo " .. m[1] .. " -> " .. tostring(ok) .. " " .. tostring(err))
        ExecuteWithDelay(1500, function() ExecuteInGameThread(function()
            if chegou() then
                local aindaNoBox = false
                for _, e in ipairs(ler(box)) do if e.info and e.info.iid == iid then aindaNoBox = true end end
                B.modoGrupo = (m[1] == "swap-base") and 2 or 1
                P.log("grupo: metodo " .. m[1] .. " FUNCIONOU (ainda no Palbox: " .. tostring(aindaNoBox) .. ")"); P.aviso("[Party] Pal moved to your party", 4,false,{kind="base",phase="result"})
                B.gmsg = "Pal moved to your party"
                if P.busca and P.busca.escanear then P.busca.escanear() end
            else tentar(k + 1) end
        end) end)
    end
    tentar(1)
    return true
end

-- confere no jogo se a marca "excluir das expedicoes" esta valendo nos pals travados (so log)
function B.verificarBloqueio()
    local ok, certo, errado, vistos = pcall(function()
        local c, e, v = 0, 0, 0
        for _, ip in ipairs(FindAllOf("PalIndividualCharacterParameter") or {}) do
            if P.valid(ip) then
                local g = P.safe(function() return ip.IndividualId.InstanceId end)
                local id = g and guidS(g)
                if id and prog.travados[id] then
                    v = v + 1
                    local x = P.safe(function() return ip:IsExcludedFromTeamMission() end)
                    if x == true then c = c + 1
                    else
                        e = e + 1
                        local okw = pcall(function() ip.SaveParameter.bIsExcludedFromTeamMission = true end)   -- reforco direto no parametro do pal
                        local depois = P.safe(function() return ip:IsExcludedFromTeamMission() end)
                        if not B.logFlag or B.logFlag < 5 then B.logFlag = (B.logFlag or 0) + 1; P.log("bases: reforco direto da marca: gravou=" .. tostring(okw) .. " agora=" .. tostring(depois)) end
                    end
                end
            end
        end
        return c, e, v
    end)
    P.log(string.format("bases: conferencia do bloqueio: lidos=%s COM a marca=%s SEM a marca=%s (pcall=%s)", tostring(vistos), tostring(certo), tostring(errado), tostring(ok)))
end
-- marca/desmarca "excluir das expedicoes" (flag nativa) em todo pal de qualquer formacao salva
local ultimaSync = -100
local ncCache = nil
local function instId(t)         -- o jogo pede FPalInstanceID (PlayerUId + InstanceId), nao so o Guid
    return { PlayerUId = t.uid or { A = 0, B = 0, C = 0, D = 1 }, InstanceId = t.g, DebugName = "" }
end
function B.sincronizarExpedicao(forcar)
    if not forcar and P.agora and (P.agora() - ultimaSync) < 20 then return end
    ultimaSync = P.agora and P.agora() or 0
    if prog.travadosV ~= 2 then prog.travados = {}; prog.travadosV = 2 end      -- versao antiga gravava o tipo errado: refaz tudo
    local quer = {}
    for _, l in ipairs({ prog.perfis, prog.grupos }) do
        for _, f in ipairs(l) do for _, x in ipairs(f.pals or {}) do if x.id and x.g then quer[x.id] = { g = x.g, uid = x.uid } end end end
    end
    -- nada para travar/destravar: nem procura o componente (o FindFirstOf varre todos os objetos: ~40 ms a cada 20 s)
    local pend = false
    for id in pairs(quer) do if not prog.travados[id] then pend = true; break end end
    if not pend then for id in pairs(prog.travados) do if not quer[id] then pend = true; break end end end
    if not pend then return end
    if not P.valid(ncCache) then ncCache = P.safe(function() return FindFirstOf("PalNetworkCharacterComponent") end) end
    local nc = ncCache
    if not P.valid(nc) then return end
    local feitos = 0
    for id, t in pairs(quer) do
        if not prog.travados[id] and feitos < 12 then
            local ok1, e1 = pcall(function() nc:RequestChangeExcludeTeamMissionFlag(instId(t), true) end)
            if ok1 then prog.travados[id] = t; feitos = feitos + 1 elseif not B.errFlag then B.errFlag = true; P.log("bases: flag de expedicao falhou: " .. tostring(e1)) end
        end
    end
    for id, t in pairs(prog.travados) do
        if not quer[id] and feitos < 12 then
            if pcall(function() nc:RequestChangeExcludeTeamMissionFlag(instId(t), false) end) then prog.travados[id] = nil; feitos = feitos + 1 end
        end
    end
    if feitos > 0 then salvar(); P.log("bases: bloqueio de expedicao atualizado em " .. feitos .. " pal(s)"); ExecuteWithDelay(3000, function() ExecuteInGameThread(B.verificarBloqueio) end) end
end

function P.basesTick()
    if B.gjob then pcall(grupoTick) end
    if not B.confInicial and P.agora and P.agora() > 60 then B.confInicial = true; pcall(B.verificarBloqueio) end
    pcall(B.sincronizarExpedicao)
    local J = B.job
    if not J then return end
    local c = contexto()
    if not c or c.campS ~= J.baseId then B.msg = "load stopped: left the base"; P.aviso("[Base Profiles] load stopped: stay inside your base", 4,false,{kind="base",phase="error"}); B.job = nil; return end
    local naBase = ler(c.base)
    J.dentro = {}
    local livres = 0
    for _, s in ipairs(naBase) do if s.info then J.dentro[s.info.iid] = true else livres = livres + 1 end end
    -- quem foi pedido e ja mudou de lugar conta como feito; quem nao mudou depois de TENTATIVAS vira falha
    for id, e in pairs(J.esperando) do
        local mudou = (e.fase == "sair") ~= (J.dentro[id] == true)
        if mudou then
            J.esperando[id] = nil
            if e.fase == "sair" then J.saiu = J.saiu + 1 else J.entrou = J.entrou + 1 end
        else
            e.t = e.t + 1
            if e.t >= TENTATIVAS then J.esperando[id] = nil; J.falha[id] = true; P.log("bases: pal " .. id .. " nao mudou (" .. e.fase .. ")") end
        end
    end
    local feitos = 0
    if J.fase == "sair" then
        for _, s in ipairs(naBase) do
            if feitos >= POR_BATIDA then break end
            local i = s.info
            if i and not J.quer[i.iid] and not J.esperando[i.iid] and not J.falha[i.iid] then
                if pedir(c, "sair", c.base, i.idx) then J.esperando[i.iid] = { fase = "sair", t = 0 } else J.falha[i.iid] = true end
                feitos = feitos + 1
            end
        end
        if feitos == 0 and next(J.esperando) == nil then J.fase = "entrar" end
        return
    end
    if J.fase == "fixar" then fixar(c); return end
    -- fase entrar
    local pend = false
    for id in pairs(J.quer) do if not J.dentro[id] and not J.falha[id] then pend = true; break end end
    if pend and livres > 0 then
        for _, s in ipairs(ler(c.box)) do
            if feitos >= POR_BATIDA or livres <= 0 then break end
            local i = s.info
            if i and J.quer[i.iid] and not J.dentro[i.iid] and not J.esperando[i.iid] and not J.falha[i.iid] then
                if pedir(c, "entrar", c.box, i.idx) then J.esperando[i.iid] = { fase = "entrar", t = 0 } else J.falha[i.iid] = true end
                feitos = feitos + 1
                livres = livres - 1
            end
        end
    end
    if pend and livres <= 0 and next(J.esperando) == nil then J.cheia = true end
    if feitos == 0 and next(J.esperando) == nil then J.fase = "fixar" end
end

-- ------------------------------------------------------------------ digitar nome (teclado na tela do F10, clicado com o mouse)
-- (teclas fisicas nao servem: os atalhos do jogo, como I e M, continuam abrindo menus por baixo)
B.digitando = nil     -- { alvo = "novo" | indice, texto = "" }
B.maiusc = true
function B.tecla(ch)
    local d = B.digitando
    if not d then return end
    if ch == "\b" then d.texto = d.texto:sub(1, -2)
    elseif ch == "\n" then
        if d.alvo == "novo" then local t_ = d.texto; P.noJogo(function() B.salvarNovo(t_) end)
        elseif d.alvo == "gnovo" then local t_ = d.texto; P.noJogo(function() B.grupoSalvar(t_) end)
        elseif d.alvo == "grupo" then B.grupoRenomear(d.idx, d.texto)
        elseif d.alvo == "base" then local t_, id_ = d.texto, d.id; P.noJogo(function() B.renomearBase(id_, t_) end)
        else B.renomear(d.alvo, d.texto) end
        B.digitando = nil
    elseif ch == "\27" then B.digitando = nil
    elseif #d.texto < 24 then
        if B.maiusc and ch:match("%a") then ch = ch:upper() else ch = ch:lower() end
        d.texto = d.texto .. ch
    end
end
