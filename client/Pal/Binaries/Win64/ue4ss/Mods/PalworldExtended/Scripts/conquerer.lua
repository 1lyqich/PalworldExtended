-- World Conquerer: ledger por mundo. Os eventos entram apenas por registrar();
-- nenhum polling ou recompensa e aplicado antes de um gatilho confirmado.
local P = PWE
local C = {}
P.conquerer = C
local ITEM_AWAKEN = "PWE_AwakeningStar"
local function normalizar(t)
    t.feitos = type(t.feitos) == "table" and t.feitos or {}
    t.pontos = tonumber(t.pontos) or 0
    t.xp = tonumber(t.xp) or 0
    t.habilidades = type(t.habilidades) == "table" and t.habilidades or {}
    t.awakened = t.awakened == true
    if type(t.awakeningPending) ~= "table" then t.awakeningPending = nil end
    t.seq = tonumber(t.seq) or 0
    t.entregues = tonumber(t.entregues) or 0          -- pontos de conquista ja entregues como pontos de status
    -- entregues que o jogo ainda pode nao ter salvo: d = quantos, t = total de pontos de status do personagem logo apos a entrega
    if type(t.voo) == "table" then t.voo = { d = tonumber(t.voo.d) or 0, t = tonumber(t.voo.t) } else t.voo = nil end
    return t
end
local idAtual, progresso = nil, normalizar({})
local pendenteGravacao, proximaTentativa = false, 0
local salvar
local testePontos, testeXP, testeHabilidades = 0, 0, {}
local function caminho(id) return P.MODS .. "/PWE_conquerer_" .. id .. ".lua" end
local function existe(c)
    local f = io.open(c, "r")
    if f then f:close(); return true end
    return false
end
-- Dados do Modo Teste (pontos/XP/habilidades) ficam no arquivo de configuracao, NUNCA no ledger do mundo: sobrevivem a reinicios
-- enquanto o Modo Teste estiver ligado e nao tocam no progresso real.
local testeCarregado = false
local function carregarTeste()
    if testeCarregado or not P.cfg then return end
    testeCarregado = true
    local d = P.cfg.conquererTesteDados
    if type(d) == "table" then
        testePontos, testeXP = tonumber(d.pontos) or 0, tonumber(d.xp) or 0
        testeHabilidades = {}
        for k, v in pairs(type(d.hab) == "table" and d.hab or {}) do testeHabilidades[k] = tonumber(v) or 0 end
    end
end
local function salvarTeste()
    if not P.cfg then return end
    P.cfg.conquererTesteDados = { pontos = testePontos, xp = testeXP, hab = testeHabilidades }
    pcall(P.salvarCfg)
end
local function get()
    carregarTeste()
    local id = P.saveId()
    if not id then return nil end
    if id ~= idAtual then
        if idAtual and pendenteGravacao then
            salvar()
            if pendenteGravacao then P.log("conquerer: ALERTA, progresso do mundo anterior ainda nao gravado: " .. idAtual) end
        end
        pendenteGravacao, proximaTentativa = false, 0
        idAtual = id
        local base = caminho(id)
        local a = P.lerArquivoLua(base)
        local b = P.lerArquivoLua(base .. ".mirror")
        if not a and not b and (existe(base) or existe(base .. ".mirror")
            or existe(base .. ".bak") or existe(base .. ".mirror.bak")
            or existe(base .. ".tmp") or existe(base .. ".mirror.tmp")) then
            progresso = nil
            P.log("conquerer: PROGRESSO BLOQUEADO: principal e espelho ilegíveis; arquivos preservados para recuperacao")
            return nil
        end
        if b and (not a or (tonumber(b.seq) or 0) > (tonumber(a.seq) or 0)) then
            progresso = normalizar(b)
            P.log("conquerer: recuperado do espelho, mundo " .. id)
        else progresso = normalizar(a or {}) end
    end
    return progresso
end
salvar = function()
    if not idAtual or not progresso then return false end
    progresso.seq = progresso.seq + 1
    local base = caminho(idAtual)
    local a = P.gravarArquivoLua(base, progresso)
    local b = P.gravarArquivoLua(base .. ".mirror", progresso)
    local lidoA = a and P.lerArquivoLua(base)
    local lidoB = b and P.lerArquivoLua(base .. ".mirror")
    a = a and lidoA and lidoA.seq == progresso.seq and lidoA.xp == progresso.xp and lidoA.pontos == progresso.pontos
    b = b and lidoB and lidoB.seq == progresso.seq and lidoB.xp == progresso.xp and lidoB.pontos == progresso.pontos
    pendenteGravacao = not (a and b)
    if not (a and b) then P.log("conquerer: ERRO ao gravar progresso, mundo " .. idAtual) end
    return a and b
end

local XP = { [1] = 1, [2] = 3, [3] = 5 }
-- 188 dungeons + 34 endless + 5 guardian + 7 arena + 57 camps (media XP 2)
-- + 50 travel + 530 species + 54 story + 43 raids + 287 alphas (126 de campo + 161 Extended; o jogo lista 33 chefes humanos duas vezes, contados uma so) + 50 effigies + 18 expeditions.
-- Recalibrar se a classificacao final dos camps ou o catalogo do jogo mudar.
-- Raids: catalogo gerado em dados_raids.lua (jogo + Extended: normal = RAID_X, ultra = RAID_X_2). Raid normal vale 2 pontos (3 XP), ultra 3 (5 XP).
-- Sem o arquivo: 6 normais + 5 ultra (so as do jogo). 1375 = XP de todo o resto do catalogo.
local okRaids, RAIDS = pcall(require, "dados_raids")
local nRaidN, nRaidU, raidSet = 6, 5, nil
if okRaids and type(RAIDS) == "table" and type(RAIDS.normal) == "table" and type(RAIDS.ultra) == "table" and #RAIDS.normal > 0 then
    nRaidN, nRaidU, raidSet = #RAIDS.normal, #RAIDS.ultra, {}
    for _, id in ipairs(RAIDS.normal) do raidSet[id] = true end
    for _, id in ipairs(RAIDS.ultra) do raidSet[id] = true end
end
C.TOTAL_XP = 1375 + 3 * nRaidN + 5 * nRaidU
-- id canonico de uma raid concluida: partes do chefe (Hand_Left/Hand_Right/Head) contam como o chefe; id fora do catalogo nao conta.
function C.raidId(id)
    if type(id) ~= "string" then return nil end
    id = id:gsub("_Hand_Left", ""):gsub("_Hand_Right", ""):gsub("_Head", "")
    if raidSet and not raidSet[id] then return nil end
    return id
end
-- Marcos cumulativos de conteudo ponderado para cada dez niveis.
-- O denominador vira fixo somente depois de fechar o catalogo de eventos.
local MARCOS = { 0, 0.03, 0.07, 0.12, 0.18, 0.25, 0.35, 0.45, 0.60, 0.75, 0.90 }
function C.nivelDe(xp, totalXP)
    if type(xp) ~= "number" or type(totalXP) ~= "number" or totalXP <= 0 then return 0 end
    local nivel = 0
    for l = 1, 100 do
        local faixa = math.ceil(l / 10)
        local fracao = (l - (faixa - 1) * 10) / 10
        local alvo = totalXP * (MARCOS[faixa] + (MARCOS[faixa + 1] - MARCOS[faixa]) * fracao)
        if xp + 0.00001 >= alvo then nivel = l else break end
    end
    return nivel
end
local HABILIDADES = { mercy_player = true, mercy_pal = true, cooldown = true, quest_delivery = true }
local IMPLEMENTADAS = { quest_delivery = true, cooldown = true, mercy_player = true, mercy_pal = true }
local CUSTO = { 1, 9, 15 }
-- { chave, nome, quantidade, XP de cada evento no valor maximo (valor 1 = 1 XP, 2 = 3 XP, 3 = 5 XP) }
-- Camps: ate valor 2 (3 XP); Story Hard: valor 3 (5 XP); raids normais: valor 2 (3 XP); ultra: valor 3 (5 XP); o resto vale 1 XP.
local CATEGORIAS = {
    { "dungeon", "Dungeons", 188, 1 }, { "endless", "Endless Nightmare", 34, 1 },
    { "last_gladiator", "Last Guardian", 5, 1 }, { "arena", "Arena", 7, 1 },
    { "enemy_camp", "Enemy camps", 57, 3 }, { "fast_travel_3", "Fast travel groups", 50, 1 },
    { "palpedia_5", "Palpedia species", 530, 1 }, { "tower_normal", "Story bosses", 9, 1 },
    { "tower_hard", "Story bosses (Hard)", 9, 5 }, { "raid_normal", "Raids", nRaidN, 3 },
    { "raid_ultra", "Ultra raids", nRaidU, 5 }, { "alpha", "Alpha bosses", 126, 1 },
    { "alpha_extended", "Extended alphas", 161, 1 }, { "effigy_5", "Effigy groups", 50, 1 },
    { "expedition", "Expeditions", 18, 1 },
}
-- Catalogo fechado: o XP total e a soma exata de todos os eventos no valor maximo (a curva 3/7/12/18/25/35/45/60/75/90% usa isso).
do
    local total = 0
    for _, c in ipairs(CATEGORIAS) do total = total + c[3] * c[4] end
    C.TOTAL_XP = total
end
-- Percentual do mundo concluido (ponderado pelo XP de cada evento).
function C.completude()
    local estado = get()
    if not estado or C.TOTAL_XP <= 0 then return 0 end
    return math.max(0, math.min(100, 100 * estado.xp / C.TOTAL_XP))
end
local resumoChave, resumoCache = nil, nil
function C.catalogoResumo()
    local estado = get()
    if not estado then return {} end
    local chaveCache = tostring(idAtual) .. ":" .. tostring(estado.seq)
    if resumoChave == chaveCache and resumoCache then return resumoCache end
    local n = {}
    for chave in pairs(estado.feitos) do
        local cat = chave:match("^([^:]+):")
        if cat then n[cat] = (n[cat] or 0) + 1 end
    end
    local r = {}
    for _, c in ipairs(CATEGORIAS) do r[#r + 1] = { c[2], n[c[1]] or 0, c[3] } end
    resumoChave, resumoCache = chaveCache, r
    return r
end
function C.nivelReal()
    local estado = get()
    return C.nivelDe(estado and estado.xp or 0, C.TOTAL_XP)
end
function C.nivel()
    local estado = get()
    return C.nivelDe((estado and estado.xp or 0) + (P.cfg.conquererTeste and testeXP or 0), C.TOTAL_XP)
end
function C.multAtributo()
    local estado = get()
    -- C.nivel() = nivel real + XP do Modo Teste (so quando o Modo Teste esta ligado): permite testar o ganho de atributos sem jogar o mundo todo
    return (1 + 0.03 * C.nivel()) * (estado and estado.awakened and 2 or 1)
end
-- Multiplicador em DEGRAUS (so valores inteiros no ganho por ponto): +0,3 a cada 10 niveis do Conquerer (1,0 ... 4,0); Awakening dobra (ate 8,0).
function C.multDegrau()
    local estado = get()
    return (1 + 0.3 * math.floor(C.nivelReal() / 10)) * (estado and estado.awakened and 2 or 1)
end
function C.awakened()
    local estado = get()
    return estado and estado.awakened == true or false
end
function C.nivelHabilidadeReal(id)
    local estado = get()
    if not HABILIDADES[id] or not estado then return 0 end
    return math.max(0, math.min(3, tonumber(estado.habilidades[id]) or 0))
end
function C.nivelHabilidade(id)
    return math.min(3, C.nivelHabilidadeReal(id)
        + (P.cfg.conquererTeste and (testeHabilidades[id] or 0) or 0))
end
function C.pontosHabilidade()
    local estado = get()
    if not estado then return 0 end
    local gasto = 0
    for id in pairs(HABILIDADES) do
        local nivel = C.nivelHabilidade(id)
        for i = 1, nivel do gasto = gasto + CUSTO[i] end
    end
    return math.max(0, C.nivel() + (P.cfg.conquererTeste and testePontos or 0) - gasto)
end
function C.comprarHabilidade(id)
    if not HABILIDADES[id] or not IMPLEMENTADAS[id] then return false end
    local estado = get()
    if not estado then return false end
    local atual = math.max(0, math.min(3, tonumber(estado.habilidades[id]) or 0))
    local custo = CUSTO[C.nivelHabilidade(id) + 1]
    if not custo or C.pontosHabilidade() < custo then return false end
    if P.cfg.conquererTeste then
        testeHabilidades[id] = (testeHabilidades[id] or 0) + 1
        salvarTeste()
        if id == "cooldown" and P.estatuas then P.estatuas.forcar = true end
        if id == "quest_delivery" and P.quests and P.quests.estenderAtivas then
            P.quests.estenderAtivas(C.nivelHabilidade(id))
        end
    else
        estado.habilidades[id] = atual + 1
        salvar()
        if id == "quest_delivery" and P.quests and P.quests.estenderAtivas then
            P.quests.estenderAtivas(atual + 1)
        end
        if id == "cooldown" and P.estatuas then P.estatuas.forcar = true end
    end
    P.log(string.format("conquerer: habilidade %s nivel %d (custo %d)", id, C.nivelHabilidade(id), custo))
    return true
end
function C.registrarLote(eventos)
    local estado = get()
    if not estado or type(eventos) ~= "table" then return 0 end
    local n, pontos, xp = 0, 0, 0
    local chaves = {}
    for _, ev in ipairs(eventos) do
        local categoria, id, valor = ev[1], ev[2], ev[3]
        if type(categoria) == "string" and type(id) == "string" and XP[valor] then
            local chave = categoria .. ":" .. id
            local antigo = tonumber(estado.feitos[chave]) or 0
            if valor > antigo then
                estado.feitos[chave] = valor
                n, pontos, xp = n + 1, pontos + valor - antigo, xp + XP[valor] - (XP[antigo] or 0)
                if #chaves < 8 then chaves[#chaves + 1] = chave end
            end
        end
    end
    if n > 0 then
        local nivelAntes = C.nivelDe(estado.xp, C.TOTAL_XP)
        estado.pontos, estado.xp = estado.pontos + pontos, estado.xp + xp
        salvar()
        if P.nivelConquerAplicar and C.nivelDe(estado.xp, C.TOTAL_XP) ~= nivelAntes then
            P.noJogo(P.nivelConquerAplicar)
        end
        P.log(string.format("conquerer: %d conquistas, +%d pontos, +%d XP [%s]", n, pontos, xp, table.concat(chaves, ", ")))
        P.noJogo(function() pcall(C.entregarPontos) end)
    end
    return n
end
-- Pontos de conquista = pontos de status para distribuir (SaveParameter.UnusedStatusPoint, UInt16). O ledger guarda quantos ja
-- foram entregues (`entregues`), entao nada e entregue duas vezes e o que falhar fica pendente ate o personagem existir.
local proxEntrega = 0
-- Total de pontos de status do personagem no save: livres + ja distribuidos. Gastar nao muda o total; so sobe ao ganhar pontos.
local function totalStatus(ip)
    local sp = P.safe(function() return ip.SaveParameter end)
    if not sp then return nil end
    local livres = P.num(P.safe(function() return sp.UnusedStatusPoint end))
    local arr = P.safe(function() return sp.GotStatusPointList end)
    local n = arr ~= nil and P.num(P.safe(function() return #arr end)) or nil
    if not livres or not n then return nil end
    local soma = 0
    for i = 1, n do
        local v = P.num(P.safe(function() return arr[i].StatusPoint end))
        if not v then return nil end
        soma = soma + v
    end
    return livres + soma, livres, soma
end
-- O personagem so fica pronto um tempo DEPOIS do mapa carregar (no cliente o carregamento passa dos 25 s do aviso do menu).
-- Escrever UnusedStatusPoint antes disso, ou decidir pela primeira leitura de totalStatus (que pode vir incompleta enquanto o
-- save sincroniza), cria ponto "fantasma": ele aparece na tela, mas ao confirmar o jogo nao aceita o gasto e o ponto volta.
local ESPERA_STATUS = 45              -- segundos depois do inicio do mapa antes de entregar/conferir pontos de status
local ESTAVEL_SEG = 5                 -- totalStatus so vale se duas leituras com este intervalo forem iguais
local leitura = nil                   -- { ger, total, t } ultima leitura do total para a conferencia de estabilidade
local function mundoPronto()
    if P.carregando then return false end
    local desde = P.mundoDesde
    if not desde or (P.t - desde) < ESPERA_STATUS then return false end
    local ip, pawn = P.jogadorIP()
    if not P.valid(ip) or not P.valid(pawn) then return false end
    if not P.valid(P.controle()) then return false end
    return true
end
local function totalEstavel(ip)
    local total = totalStatus(ip)
    if not total then leitura = nil; return nil end
    local l = leitura
    if l and l.ger == P.geracao and l.total == total and (P.t - l.t) >= ESTAVEL_SEG then return total end
    if not l or l.ger ~= P.geracao or l.total ~= total then leitura = { ger = P.geracao, total = total, t = P.t } end
    return nil
end
-- O arquivo do mod grava "entregue" na hora, mas o jogo so leva o ponto de status ao save no autosave. Se o jogo fechou antes disso
-- (queda de luz, Alt+F4, crash), o save volta sem o ponto. A cada mundo carregado confere o total de pontos do save com o total
-- gravado logo apos a entrega: o que faltar volta a ser pendente e e entregue de novo. XP e % do Conquerer nunca dependem disso.
local reconcGer = nil
local function reconciliar()
    local estado = get()
    if not estado then return end
    if not estado.voo then reconcGer = P.geracao; return end
    if not mundoPronto() then return end                                     -- o personagem ainda esta sendo carregado
    local ip = P.jogadorIP()
    if not P.valid(ip) then return end
    local total = totalEstavel(ip)                                           -- duas leituras iguais: so entao da para dizer que faltou ponto
    if not total then return end
    if total <= 0 then reconcGer = P.geracao; return end
    reconcGer = P.geracao
    local _, livres, gastos = totalStatus(ip)
    local voo = estado.voo
    local naoSalvo = voo.t and math.min(voo.d, math.max(0, voo.t - total)) or 0
    estado.voo = nil
    if naoSalvo > 0 then
        estado.entregues = math.max(0, estado.entregues - naoSalvo)
        P.log(string.format("conquerer: o jogo fechou antes de salvar %d ponto(s) de status (save tem %d, esperado %d): voltam a ser entregues", naoSalvo, total, voo.t or -1))
    else
        P.log(string.format("conquerer: pontos de status entregues antes estao no save (total %d = %d livres + %d gastos)", total, livres or 0, gastos or 0))
    end
    salvar()
end
local falhasEntrega, falhasGer = 0, -1
function C.entregarPontos()
    local estado = get()
    if not estado then return false end
    local pend = estado.pontos - estado.entregues
    if pend <= 0 and not estado.voo then return false end
    if not mundoPronto() then return false end               -- carregando o mundo: escrever agora criaria ponto fantasma
    if falhasGer ~= P.geracao then falhasGer, falhasEntrega = P.geracao, 0 end
    if falhasEntrega >= 3 then return false end              -- o jogo recusou 3 vezes neste mundo: espera o proximo carregamento
    local ip = P.jogadorIP()
    if not P.valid(ip) then return false end
    if estado.voo and reconcGer ~= P.geracao then            -- primeiro confere o que ficou da sessao anterior
        pcall(reconciliar)
        if reconcGer ~= P.geracao then return false end
        pend = estado.pontos - estado.entregues
    end
    if pend <= 0 then return false end
    local atual = P.num(P.safe(function() return ip.SaveParameter.UnusedStatusPoint end))
    if not atual then return false end
    local antes = totalStatus(ip)                            -- total ANTES de escrever: base do voo e da conferencia
    local novo = math.min(60000, atual + pend)
    local dado = novo - atual
    if dado <= 0 then return false end
    local ok = pcall(function() ip.SaveParameter.UnusedStatusPoint = novo end)
    local lido = P.num(P.safe(function() return ip.SaveParameter.UnusedStatusPoint end))
    if not (ok and lido == novo) then
        P.log("conquerer: falha ao entregar pontos de status (lido=" .. tostring(lido) .. ")")
        return false
    end
    estado.entregues = estado.entregues + dado
    local depois = totalStatus(ip)
    local totalDepois = (antes and antes > 0) and (antes + dado) or depois
    if totalDepois then
        estado.voo = { d = (estado.voo and tonumber(estado.voo.d) or 0) + dado, t = totalDepois }
        reconcGer = P.geracao                                -- nesta sessao o voo e nosso: so se confere no proximo mundo carregado
    end
    salvar()
    P.log(string.format("conquerer: +%d pontos de status entregues (livres %d; entregues %d/%d)", dado, novo, estado.entregues, estado.pontos))
    pcall(function() P.aviso(P.TF("World Conquerer: +%s status point(s)", dado), 4,false,{kind="awakening",phase="progress"}) end)
    -- Conferencia: se o jogo sobrescrever o valor (load ainda terminando / o servidor manda o dele), o ponto nao valeu.
    -- Nao pode ficar contado como entregue: desfaz no ledger e tenta de novo no proximo ciclo (nunca cria ponto fantasma).
    if antes and antes > 0 then
        local ger = P.geracao
        ExecuteInGameThreadWithDelay(5000, function()
            if P.geracao ~= ger then return end
            local est = get()
            if not est then return end
            local ip2 = P.jogadorIP()
            if not P.valid(ip2) then return end
            local t2 = totalStatus(ip2)
            if not t2 or t2 <= 0 then return end
            if t2 >= antes + dado then falhasEntrega = 0; return end
            est.entregues = math.max(0, est.entregues - dado)
            if est.voo then
                est.voo.d = (tonumber(est.voo.d) or 0) - dado
                if est.voo.d <= 0 then est.voo = nil else est.voo.t = antes + dado end
            end
            if falhasGer ~= P.geracao then falhasGer, falhasEntrega = P.geracao, 0 end
            falhasEntrega = falhasEntrega + 1
            salvar()
            P.log(string.format("conquerer: entrega de +%d ponto(s) de status nao pegou (total %d, esperado %d): volta a ser entregue (tentativa %d)", dado, t2, antes + dado, falhasEntrega))
        end)
    end
    return true
end
function C.registrar(categoria, id, pontos)
    return C.registrarLote({ { categoria, id, pontos } }) > 0
end
-- Para eventos sem identidade estavel no jogo (arena, expedicao): cada ocorrencia ganha o proximo indice livre da categoria, ate `maximo`.
function C.registrarProximo(categoria, maximo, valor)
    local estado = get()
    if not estado then return false end
    local n, prefixo = 0, categoria .. ":"
    for chave in pairs(estado.feitos) do
        if chave:sub(1, #prefixo) == prefixo then n = n + 1 end
    end
    if n >= maximo then return false end
    return C.registrar(categoria, tostring(n + 1), valor or 1)
end
function C.estado()
    local carregado = get()
    local estado = carregado or normalizar({})
    return { pontos = estado.pontos, xp = estado.xp, feitos = estado.feitos,
        nivel = C.nivel(), livres = C.pontosHabilidade(),
        testePontos = testePontos, testeXP = testeXP, bloqueado = carregado == nil }
end
function C.ajustarTeste(tipo, delta)
    if not get() then return false end
    if not (P.cfg and P.cfg.conquererTeste == true) then return false end
    if tipo == "pontos" then testePontos = math.max(0, testePontos + delta)
    elseif tipo == "xp" then testeXP = math.max(0, testeXP + delta)
    else return false end
    salvarTeste()
    P.log(string.format("conquerer TESTE: pontos=%d XP=%d (so Modo Teste)", testePontos, testeXP))
    return true
end
function C.feito(categoria, id)
    local estado = get()
    return estado and estado.feitos[categoria .. ":" .. id] ~= nil or false
end
function C.diagnosticoCarga()
    if not P.cfg.conquererTeste then return end
    local ip, ator = P.jogadorIP()
    local pc = P.safe(function() return P.controle() end)
    local inv = P.safe(function() return pc.PlayerState.InventoryData end)
    if not P.valid(inv) then inv = P.safe(function() return pc.PlayerState:GetInventoryData() end) end
    local cargaAtor = P.safe(function() return ator.MaxInventoryWeight end)
    local dados = {
        { "IP.GetMaxInventoryWeight", P.safe(function() return ip:GetMaxInventoryWeight().Value end) },
        { "IP.GetMaxInventoryWeight scalar", P.safe(function() return ip:GetMaxInventoryWeight() end) },
        { "Save.MaxInventoryWeight", P.safe(function() return ip.SaveParameter.MaxInventoryWeight end) },
        { "Actor.MaxInventoryWeight", P.safe(function() return ator.MaxInventoryWeight end) },
        { "Actor.MaxInventoryWeight.Value", P.safe(function() return cargaAtor.Value end) },
        { "Actor.MaxInventoryWeight.get", P.safe(function() return cargaAtor:get() end) },
        { "Actor.MaxInventoryWeight.ToString", P.safe(function() return cargaAtor:ToString() end) },
        { "Actor.GetMaxInventoryWeight", P.safe(function() return ator:GetMaxInventoryWeight() end) },
        { "Actor.GetMaxInventoryWeight.Value", P.safe(function() return ator:GetMaxInventoryWeight().Value end) },
        { "Inventory.NowItemWeight", P.safe(function() return inv.NowItemWeight end) },
        { "Inventory.MaxInventoryWeight", P.safe(function() return inv.MaxInventoryWeight end) },
        { "Inventory.MaxInventoryWeight_Cached", P.safe(function() return inv.MaxInventoryWeight_Cached end) },
        { "Inventory.PassiveBuffedMaxWeight", P.safe(function() return inv.PassiveBuffedMaxWeight end) },
        { "Inventory.PassiveBuffedCurrentWeight", P.safe(function() return inv.PassiveBuffedCurrentWeight end) },
    }
    for _, par in ipairs(dados) do P.log("conquerer TESTE carga: " .. par[1] .. "=" .. tostring(P.num(par[2]) or par[2])) end
    local valor = cargaAtor
    for nivel = 1, 5 do
        valor = P.safe(function() return valor.Value end)
        if valor == nil then break end
        P.log("conquerer TESTE carga: Value nivel " .. nivel .. " tipo=" .. type(valor)
            .. " numero=" .. tostring(P.num(valor)) .. " objeto=" .. tostring(valor))
        if type(valor) == "number" then break end
    end
    for _, alvo in ipairs({ { "Actor", ator }, { "Individual", ip },
        { "Parameter", P.safe(function() return ator:GetCharacterParameterComponent() end) } }) do
        local classe = P.safe(function() return alvo[2]:GetClass() end)
        local nomes, vistos, profundidade = {}, {}, 0
        while P.valid(classe) and profundidade < 5 do
            pcall(function() classe:ForEachProperty(function(prop)
                local nome = P.safe(function() return prop:GetFName():ToString() end) or ""
                local low = nome:lower()
                if #nomes < 30 and not vistos[nome] and (low:find("weight") or low:find("inventory") or low:find("carry")) then
                    vistos[nome] = true
                    local x = P.safe(function() return alvo[2][nome] end)
                    nomes[#nomes + 1] = nome .. "=" .. tostring(P.num(x) or x)
                end
            end) end)
            classe = P.safe(function() return classe:GetSuperStruct() end)
            profundidade = profundidade + 1
        end
        P.log("conquerer TESTE carga propriedades " .. alvo[1] .. ": " .. table.concat(nomes, ","))
    end
end
local sondaDano, linhasDano = false, 0
local sondaHP, linhasHP, alvoHP = false, 0, nil
function C.diagnosticoDano()
    if not P.cfg.conquererTeste then return end
    local _, ator = P.jogadorIP()
    alvoHP = P.safe(function() return ator:GetCharacterParameterComponent():GetAddress() end)
    if not sondaHP then
        local okHP, errHP = pcall(RegisterHook, "/Script/Pal.PalCharacterParameterComponent:SetHP",
            function(self, novo)
                if not P.cfg.conquererTeste or linhasHP >= 8 or not alvoHP then return end
                local comp = P.safe(function() return self:get() end)
                if P.safe(function() return comp:GetAddress() end) ~= alvoHP then return end
                linhasHP = linhasHP + 1
                local valor = P.safe(function() return novo:get() end)
                local hpAntes = P.num(P.safe(function() return comp:GetHP().Value end))
                P.log("conquerer TESTE SetHP jogador: antes=" .. tostring(hpAntes)
                    .. " novo=" .. tostring(P.num(P.safe(function() return valor.Value end)) or P.num(valor) or valor))
            end)
        sondaHP = okHP
        P.log("conquerer TESTE gancho SetHP: " .. (okHP and "instalado" or tostring(errHP)))
    end
    local cls, vistos = P.safe(function() return ator:GetClass() end), {}
    local n = 0
    while P.valid(cls) and n < 8 do
        pcall(function() cls:ForEachFunction(function(fn)
            local nome = P.safe(function() return fn:GetFName():ToString() end) or ""
            local l = nome:lower()
            if (l:find("damage") or l:find("dead") or l:find("hp") or l:find("revive")) and not vistos[nome] then
                vistos[nome] = true
                P.log("conquerer TESTE dano: " .. nome)
            end
        end) end)
        cls = P.safe(function() return cls:GetSuperStruct() end)
        n = n + 1
    end
    if not sondaDano then
        local ok, err = pcall(RegisterHook, "/Script/Pal.PalPlayerCharacter:OnDamagePlayer_Server", function(self, ...)
            if not P.cfg.conquererTeste or linhasDano >= 12 then return end
            linhasDano = linhasDano + 1
            local ch = P.safe(function() return self:get() end)
            local ip = P.safe(function() return ch:GetCharacterParameterComponent().IndividualParameter end)
            local hp = P.num(P.safe(function() return ip:GetHP().Value end))
            local args = { ... }
            local info = {}
            for i = 1, math.min(#args, 5) do
                local v = args[i]
                info[#info + 1] = i .. "=" .. tostring(P.num(v) or v)
            end
            P.log("conquerer TESTE golpe jogador: HP antes=" .. tostring(hp) .. " args=" .. table.concat(info, ","))
            if linhasDano <= 3 and args[1] then
                local parametro = P.safe(function() return args[1]:get() end)
                P.log("conquerer TESTE golpe parametro: tipo=" .. type(parametro) .. " valor=" .. tostring(P.num(parametro) or parametro))
                for _, campo in ipairs({ "Damage", "DamageAmount", "DamageValue", "Value", "AttackPower" }) do
                    local v = P.safe(function() return parametro[campo] end)
                    if v ~= nil then P.log("conquerer TESTE golpe campo " .. campo .. "=" .. tostring(P.num(v) or v)) end
                end
            end
            ExecuteInGameThreadWithDelay(100, function()
                local depois = P.num(P.safe(function() return ip:GetHP().Value end))
                P.log("conquerer TESTE golpe jogador: HP depois=" .. tostring(depois))
            end)
        end)
        sondaDano = ok
        P.log("conquerer TESTE gancho de dano do jogador: " .. (ok and "instalado" or tostring(err)))
    end
end
local aura, atorAura, sistemaAura, libAura = nil, nil, nil, nil
local confirmarAwakening = false
local CAMINHO_AURA = "/Game/Pal/Effect/Common/AwakeningAura/NS_AwakeningAura.NS_AwakeningAura"
-- O NS_AwakeningAura nasce azul/branco; o blueprint do jogo (BP_VisualEffect_AwakeningAura) define o parametro de usuario "Color".
-- Aqui o mesmo parametro recebe dourado (valores > 1 = brilho HDR). Tenta os nomes/funcoes conhecidos; o log diz o que funcionou.
local OURO_AURA = { R = 2.0, G = 1.35, B = 0.3, A = 1.0 }
local pinturaLog = 0
function C.pintarAuraDourada(fx)
    local feito = {}
    for _, fn in ipairs({ "SetVariableLinearColor", "SetColorParameter" }) do
        for _, nome in ipairs({ "User.Color", "Color" }) do
            local ok = pcall(function() fx[fn](fx, FName(nome), OURO_AURA) end)
            if ok then feito[#feito + 1] = fn .. "(" .. nome .. ")" end
        end
    end
    if pinturaLog < 4 then
        pinturaLog = pinturaLog + 1
        P.log("conquerer: aura Awakening pintada de dourado via: " .. (#feito > 0 and table.concat(feito, ", ") or "NENHUM metodo funcionou"))
    end
end
function C.aplicarAura()
    if not C.awakened() then return false end
    local _, ator = P.jogadorIP()
    if not P.valid(ator) then return false end
    local ad = P.safe(function() return ator:GetAddress() end)
    if ad == atorAura and P.valid(aura) then return true end
    if not P.valid(libAura) then libAura = P.safe(function() return StaticFindObject("/Script/Niagara.Default__NiagaraFunctionLibrary") end) end
    if not P.valid(sistemaAura) then
        sistemaAura = P.safe(function() return StaticFindObject(CAMINHO_AURA) end)
        if not P.valid(sistemaAura) and type(LoadAsset) == "function" then
            P.safe(function() return LoadAsset(CAMINHO_AURA) end)
            sistemaAura = P.safe(function() return StaticFindObject(CAMINHO_AURA) end)
        end
    end
    local raiz = P.safe(function() return ator:K2_GetRootComponent() end)
    if not P.valid(raiz) then raiz = P.safe(function() return ator.RootComponent end) end
    if not (P.valid(libAura) and P.valid(sistemaAura) and P.valid(raiz)) then
        P.log("conquerer: aura Awakening aguardando asset/personagem")
        return false
    end
    local ok, fx = pcall(function()
        return libAura:SpawnSystemAttached(sistemaAura, raiz, FName("None"),
            { X = 0.0, Y = 0.0, Z = 0.0 }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 },
            0, false, true, 0, true)
    end)
    if ok and P.valid(fx) then
        aura, atorAura = fx, ad
        pcall(function() fx:SetAllowScalability(false) end)
        C.pintarAuraDourada(fx)
        local g0 = P.geracao
        ExecuteInGameThreadWithDelay(400, function()
            if P.geracao == g0 and P.valid(fx) and fx == aura then C.pintarAuraDourada(fx) end
        end)
        P.log("conquerer: aura Awakening aplicada ao personagem")
        return true
    end
    P.log("conquerer: falha ao anexar aura Awakening: " .. tostring(fx))
    return false
end
P.aoNovoMundo(function()
    aura, atorAura = nil, nil
    confirmarAwakening = false
    for _, ms in ipairs({ 5000, 12000, 25000 }) do
        ExecuteInGameThreadWithDelay(ms, function()
            if not P.valid(aura) then pcall(C.aplicarAura) end
        end)
    end
end)
pcall(NotifyOnNewObject, "/Script/Pal.PalPlayerCharacter", function()
    ExecuteInGameThreadWithDelay(1500, function() pcall(C.aplicarAura) end)
end)
function C.ativarAwakening()
    local estado = get()
    if not estado or estado.awakened or estado.awakeningPending or not P.loteTotalItem then return false end
    if (tonumber(P.loteTotalItem(ITEM_AWAKEN)) or 0) < 1 then return false end
    confirmarAwakening = false
    estado.awakeningPending = { antes = 1, tentativas = 0 }       -- trava contra clique duplo enquanto consome
    P.noJogo(function()
        local Q = P.quests
        local consumiu = Q and Q.tirar and Q.tirar(ITEM_AWAKEN, 1)
        local e = get()
        if e then e.awakeningPending = nil end
        if not consumiu or not e then
            P.log("conquerer: Awakening nao ativado, a Awakening Star nao foi consumida")
            pcall(function() P.aviso("Awakening failed: could not use the Awakening Star", 4,false,{kind="awakening",phase="error"}) end)
            return
        end
        e.awakened = true
        salvar()
        P.log("conquerer: personagem despertado; Awakening Star consumida")
        if P.nivelConquerAplicar then pcall(P.nivelConquerAplicar) end
        pcall(C.aplicarAura)
        pcall(function() P.aviso("Awakening complete!", 5,false,{kind="awakening",phase="result"}) end)
    end)
    return true
end

-- ------------------------------------------------------------------ Mercy (sobreviver a um golpe fatal)
-- Sem gancho de dano: uma checagem barata a cada 0,5 s, so quando a habilidade foi comprada.
-- Cura total quando a vida de um vivo (jogador ou Pal da equipe) cai a 20% ou menos. Nao ha gancho pre-dano validado, entao
-- golpes que matam de uma vez ainda nao sao interceptados; revive pos-morte foi removido porque quebra o respawn.
-- Nivel N = N cargas; cada carga usada volta depois de 300 s (menos a reducao da habilidade Cooldown). Cargas nao sao salvas (recarregam ao entrar).
local MERCY_BASE = 300
local mercyFila = { mercy_player = {}, mercy_pal = {} }
local mercyProx = 0
function C.mercyRecarga()
    local red = ({ 0, 15, 30, 75 })[C.nivelHabilidade("cooldown") + 1] or 0
    return MERCY_BASE * (1 - red / 100)
end
-- Modo Teste: devolve todas as cargas na hora (o resfriamento normal continua valendo; isto so zera a espera)
function C.recarregarMercy()
    mercyFila.mercy_player, mercyFila.mercy_pal = {}, {}
    P.log("conquerer TESTE: cargas do Revive/Pal Revive recarregadas")
    pcall(function() P.aviso("Revive charges recharged", 3,false,{kind="revive",phase="recharge"}) end)
end
function C.mercyCargas(id)
    local n = C.nivelHabilidade(id)
    if n <= 0 then return 0 end
    local agora, novo = P.agora(), {}
    for _, t in ipairs(mercyFila[id]) do if t > agora then novo[#novo + 1] = t end end
    mercyFila[id] = novo
    return math.max(0, n - #novo)
end
local function mercyGasta(id)
    mercyFila[id][#mercyFila[id] + 1] = P.agora() + C.mercyRecarga()
end
-- Dados do HUD opcional de Revive: lista de { rotulo, cargas, nivel, segundosAteProxima|nil }. So tabelas em memoria (sem FindAllOf).
function C.mercyHudInfo()
    local out = {}
    for _, h in ipairs({ { "Revive", "mercy_player" }, { "Pal Revive", "mercy_pal" } }) do
        local nivel = C.nivelHabilidade(h[2])
        if nivel > 0 then
            local cargas = C.mercyCargas(h[2])      -- tambem limpa as cargas ja recarregadas
            local prox
            local agora = P.agora()
            for _, t in ipairs(mercyFila[h[2]]) do
                local falta = t - agora
                if falta > 0 and (prox == nil or falta < prox) then prox = falta end
            end
            out[#out + 1] = { h[1], cargas, nivel, prox }
        end
    end
    return out
end
local MERCY_LIMIAR = 0.50          -- cura total quando a vida cai a 50% ou menos (vivo). NUNCA mexe em quem ja esta caido/morto:
                                   -- reviver depois da morte deixa o personagem morto com vida cheia (bug visto em 19/11 15:40)
local function vivoEBaixo(ip, comp)
    if not P.valid(ip) then return false end
    if comp and P.safe(function() return comp:IsDying() end) == true then return false end
    if P.safe(function() return ip:IsDead() end) == true then return false end
    local hp = P.num(P.safe(function() return ip:GetHP().Value end))
    local mx = P.num(P.safe(function() return ip:GetMaxHP().Value end))
    return hp ~= nil and mx ~= nil and mx > 0 and hp > 0 and hp / mx <= MERCY_LIMIAR
end
local function mercyPals()
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local oh = P.valid(util) and P.valid(pc) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
    local cont = P.valid(oh) and (P.safe(function() return oh:TryGetContainer() end) or P.safe(function() return oh.CharacterContainer end))
    if not P.valid(cont) then return end
    pcall(function()
        cont.SlotArray:ForEach(function(_, e)
            if C.mercyCargas("mercy_pal") <= 0 then return end
            local sl = e:get()
            local h = P.valid(sl) and P.safe(function() return sl:GetHandle() end)
            local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
            if vivoEBaixo(ip, nil) then
                mercyGasta("mercy_pal")
                pcall(function() ip:FullRecoveryHP() end)
                P.log(string.format("conquerer: Pal Mercy (recarga %.0f s)", C.mercyRecarga()))
                pcall(function() P.aviso("Pal Revive! Your Pal was healed", 4,false,{kind="revive",phase="result"}) end)
            end
        end)
    end)
end
-- Interceptacao do golpe fatal: antes de o jogo gravar HP <= 0 (PalCharacterParameterComponent:SetHP), troca o valor pela vida maxima.
-- So age quando o novo HP e <= 0 (filtro barato) e ha carga. Se o jogo nao chamar SetHP por esse caminho, nada acontece (a cura aos 20% continua).
local setHPLog, setHPVisto = 0, 0
-- O ator/pawn e o JOGADOR LOCAL (dono das cargas deste processo)? No cliente de servidor dedicado os eventos de morte
-- (OnDeadCharacter / status Dying) chegam tambem para os outros jogadores; sem esta checagem o Revive de quem tem a
-- habilidade disparava quando um timmey morria perto, nao levantava o timmey e ainda gastava a carga (ia para o cooldown).
local function atorEhJogadorLocal(ator, ip)
    if not P.valid(ator) then return false end
    local addr = P.safe(function() return ator:GetAddress() end)
    local pc = P.controle()
    local pawn = pc and P.safe(function() return pc.Pawn end)
    if P.valid(pawn) and addr ~= nil and P.safe(function() return pawn:GetAddress() end) == addr then return true end
    local ipL = P.jogadorIP()
    if P.valid(ipL) and P.valid(ip) then
        local a, b = P.safe(function() return ipL:GetAddress() end), P.safe(function() return ip:GetAddress() end)
        if a ~= nil and a == b then return true end
    end
    return false
end
local function mesmoGuid(a, b)
    if a == nil or b == nil then return false end
    for _, c in ipairs({ "A", "B", "C", "D" }) do
        if (P.num(P.safe(function() return a[c] end)) or 0) ~= (P.num(P.safe(function() return b[c] end)) or 0) then return false end
    end
    return true
end
-- O Pal e do jogador LOCAL? (antes bastava ter QUALQUER dono: o Pal de um timmey morrendo perto gastava o NOSSO Pal Revive)
local function guidUsadoOwner(g)
    if g == nil then return false end
    local ip = P.jogadorIP()
    local meu = P.valid(ip) and (P.safe(function() return ip.IndividualId.PlayerUId end) or P.safe(function() return ip.SaveParameter.OwnerPlayerUId end)) or nil
    if meu ~= nil then return mesmoGuid(g, meu) end
    for _, c in ipairs({ "A", "B", "C", "D" }) do
        if (P.num(P.safe(function() return g[c] end)) or 0) ~= 0 then return true end
    end
    return false
end
-- (gancho SetHP removido: caminho quente, causava crash ao trocar de mundo)
-- Golpe fatal via PalCharacterParameterComponent:OnDamage(DamageResult): ANTES, marca bCannotKill (o jogo deixa o alvo com o minimo de vida);
-- DEPOIS, se a vida ficou no piso, cura 100% e gasta a carga. A marca so e posta com carga disponivel (jogador ou Pal do jogador).
local mercyTemNivel, danoLog = false, 0
local dyingStatus, reviveJanela, herbilNativo, morteJanela = nil, 0, false, 0   -- status 'caido' atual; janela (s) em que um revive do jogador deve sair com 100% de vida
pcall(RegisterHook, "/Script/Pal.PalCharacter:OnDeadCharacter", function(self)
    if not mercyTemNivel then return end
    local ator = P.safe(function() return self:get() end)
    local ip = P.valid(ator) and P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if P.valid(ip) and P.safe(function() return ip.SaveParameter.IsPlayer end) == true then
        if not atorEhJogadorLocal(ator, ip) then return end     -- morte de timmey nao e a nossa morte
        P.log(string.format("conquerer: OnDeadCharacter (jogador) hp=%s IsDead=%s cargas=%d", tostring(P.num(P.safe(function() return ip:GetHP().Value end))),
            tostring(P.safe(function() return ip:IsDead() end)), C.mercyCargas("mercy_player")))
        morteJanela = P.agora() + 14
        local g0 = P.geracao      -- todo callback atrasado abaixo guarda objetos do mundo: se o mundo trocou, NAO toca neles (memoria liberada derruba o jogo)
        -- O jogo reviveu o jogador com o Herbil DEPOIS desta morte (confirmado em 19/11 16:58): o revive pelo Pal funciona no estado morto.
        -- Chama o mesmo pedido que o Pal usa (sem precisar do Pal): RequestReviveCharacterFromDyingByPartnerSkill. So gasta a carga se funcionar.
        if C.nivelHabilidade("mercy_player") > 0 and C.mercyCargas("mercy_player") > 0 then
            ExecuteInGameThreadWithDelay(400, function()
                if P.geracao ~= g0 then return end
                -- Convivencia com o Herbil: se o jogo ja iniciou o revive do Pal (IsOtomoRevive), deixa o Pal reviver e NAO gasta a carga.
                local herbil = herbilNativo
                if herbil == true then
                    P.log("conquerer: revive do Pal (Herbil) em andamento; carga do Revive preservada")
                    return
                end
                -- Cliente de servidor dedicado: o revive local levanta so a copia do cliente; o servidor continua com o
                -- jogador morto e o movimento (glider!) e puxado de volta. Pede ao servidor para levantar o pawn dele.
                if P.servcmd and P.servcmd.clienteRemoto and P.servcmd.clienteRemoto() == true and P.servcmd.enviar then
                    local uid = P.uidJogador and P.uidJogador() or nil
                    if uid then
                        local okE, enviado = pcall(P.servcmd.enviar, "revive " .. uid)
                        P.log(string.format("conquerer: revive no servidor pedido (uid=%s, enviado=%s)", tostring(uid), tostring(okE and enviado)))
                    end
                end
                local lista = P.safe(function() return FindAllOf("PalNetworkCharacterStatusOperationComponent") end) or {}
                local feito = 0
                reviveJanela = P.agora() + 12
                for _, op in ipairs(lista) do
                    if P.valid(op) then
                        local ok = pcall(function() op:RequestReviveCharacterFromDyingByPartnerSkill(ator) end)
                        feito = feito + (ok and 1 or 0)
                    end
                end
                P.log(string.format("conquerer: pedido de revive enviado a %d/%d componentes (IsOtomoRevive=%s)", feito, #lista, tostring(herbil)))
                -- O estado caido fica aberto ~1,8 s (CancelOtomoRevive depois disso). Se o pedido nao reviveu em 300 ms (sem Pal rodando a acao
                -- de revive), tenta o revive direto ENQUANTO o estado ainda esta aberto (antes do ToDeath).
                ExecuteInGameThreadWithDelay(300, function()
                    if P.geracao ~= g0 then return end
                    local comp3 = P.safe(function() return ator:GetCharacterParameterComponent() end)
                    local ipc = P.valid(comp3) and P.safe(function() return comp3.IndividualParameter end)
                    local function est() return string.format("IsDead=%s IsDying=%s hp=%s", tostring(P.safe(function() return ipc:IsDead() end)),
                        tostring(P.safe(function() return comp3:IsDying() end)), tostring(P.num(P.safe(function() return ipc:GetHP().Value end)) or "?")) end
                    P.log("conquerer: 300 ms apos o pedido: " .. est())
                    if P.valid(ipc) and P.safe(function() return ipc:IsDead() end) == true then
                        pcall(function() comp3:ReviveFromDying() end)
                        pcall(function() ipc:FullRecoveryHP() end)
                        P.log("conquerer: revive direto com o estado caido aberto: " .. est())
                        -- Encerra o estado caido (status 15) para o temporizador de cancelamento nao chamar ToDeath e te matar depois.
                        local sc = P.safe(function() return ator.StatusComponent end)
                        local okR = P.valid(sc) and pcall(function() sc:RemoveStatus(15) end)
                        local okS = P.valid(sc) and pcall(function() sc:RemoveStatus_ToServer(15, 0) end)
                        P.log(string.format("conquerer: RemoveStatus(Dying) comp=%s RemoveStatus=%s ToServer=%s", tostring(P.valid(sc)), tostring(okR), tostring(okS)))
                        -- A vida voltou e o estado caido acabou, mas o personagem ficou preso na acao de morte (imovel, sem tela de morte).
                        -- O Herbil tira o jogador dela tocando a acao "PlayerReviveByPartner" (101): faz o mesmo, depois de cancelar a acao Death (3).
                        local ac = P.safe(function() return ator.ActionComponent end) or P.safe(function() return ator:GetActionComponent() end)
                        if P.valid(ac) then
                            local function tipo()
                                local a = P.safe(function() return ac:GetCurrentAction() end)
                                local cls = P.valid(a) and P.safe(function() return a:GetClass():GetFName():ToString() end) or "nenhuma"
                                return "classe=" .. tostring(cls) .. " tipo=" .. tostring(P.num(P.safe(function() return ac:GetCurrentActionType() end)) or "?")
                            end
                            -- A acao 101 (PlayerReviveByPartner) so termina quando o Pal avisa; sem Pal ela nunca acaba e o personagem fica deitado.
                            -- Cancela a acao (e marca IsEnd) para o jogo liberar movimento e armas.
                            P.log("conquerer: acao atual antes: " .. tipo())
                            local a0 = P.safe(function() return ac:GetCurrentAction() end)
                            if P.valid(a0) then pcall(function() a0.IsEnd = true end) end
                            pcall(function() ac:CancelActionByType(101) end)
                            P.log("conquerer: acao atual apos cancelar 101: " .. tipo())
                            -- Invulneravel por 5 s apos reviver (o mesmo SetMuteki que o jogo usa apos teleporte). Sempre desliga ao fim.
                            local MUTEKI_SEG = 5
                            local okM = P.valid(comp3) and pcall(function() comp3:SetMuteki(FName("PWE_ReviveMuteki"), true) end)
                            P.log(string.format("conquerer: invulneravel %ds apos o Revive: ligado=%s IsMuteki=%s", MUTEKI_SEG, tostring(okM),
                                tostring(P.safe(function() return comp3:IsMuteki() end))))
                            ExecuteInGameThreadWithDelay(MUTEKI_SEG * 1000, function()
                                if P.geracao ~= g0 then return end
                                pcall(function() comp3:SetMuteki(FName("PWE_ReviveMuteki"), false) end)
                                P.log("conquerer: invulnerabilidade do Revive acabou (IsMuteki=" .. tostring(P.safe(function() return comp3:IsMuteki() end)) .. ")")
                            end)
                            ExecuteInGameThreadWithDelay(600, function()
                                if P.geracao ~= g0 then return end
                                P.log("conquerer: acao atual 600 ms depois: " .. tipo())
                                local a1 = P.safe(function() return ac:GetCurrentAction() end)
                                if P.valid(a1) then
                                    pcall(function() ac:CancelAllAction() end)
                                    P.log("conquerer: ainda havia acao; CancelAllAction -> " .. tipo())
                                    if P.ui and P.ui.hudJogoRestaurar then pcall(P.ui.hudJogoRestaurar, "apos CancelAllAction") end
                                end
                            end)
                        else
                            P.log("conquerer: sem componente de acao no personagem")
                        end
                    end
                end)
                local function encher(rotulo)
                    local ip2 = P.jogadorIP()
                    if not P.valid(ip2) or P.safe(function() return ip2:IsDead() end) == true then return false end
                    pcall(function() ip2:FullRecoveryHP() end)
                    P.log(string.format("conquerer: Revive %s: hp=%s/%s", rotulo,
                        tostring(P.num(P.safe(function() return ip2:GetHP().Value end)) or "?"), tostring(P.num(P.safe(function() return ip2:GetMaxHP().Value end)) or "?")))
                    return true
                end
                -- o jogo esconde o HUD no estado de morte e so o mostra de volta no respawn normal (que o Revive direto nao
                -- passa): depois de cancelar a acao de morte e encher a vida, restaura o HUD do jogo (ui.lua)
                local function hudVoltar(rot)
                    if P.ui and P.ui.hudJogoRestaurar then pcall(P.ui.hudJogoRestaurar, rot) end
                end
                ExecuteInGameThreadWithDelay(1500, function()
                    if P.geracao ~= g0 then return end
                    if encher("encheu a vida") then
                        mercyGasta("mercy_player")
                        pcall(function() P.aviso("Revive! You came back", 4,false,{kind="revive",phase="success"}) end)
                        hudVoltar("vida cheia")
                        for _, ms in ipairs({ 2500, 7500 }) do ExecuteInGameThreadWithDelay(ms, function() if P.geracao == g0 then encher("reforco " .. ms); hudVoltar("reforco " .. ms) end end) end
                    else
                        reviveJanela = 0
                        P.log("conquerer: Revive nao concluiu (IsDead); carga preservada")
                    end
                end)
            end)
        end
    end
end)
-- Revive autoritativo no SERVIDOR (pedido do cliente pelo servcmd: "revive <uid>"). O cliente que tem a carga do
-- Revive levanta a copia local na hora; aqui o pawn do servidor tambem e levantado (ReviveFromDying + FullRecoveryHP +
-- RemoveStatus(15) + cancela a acao de morte). Sem isso o servidor ficava com o jogador morto e o movimento no glider
-- era puxado de volta (borracha) depois de cada Revive.
function C.reviverServidor(uid)
    if not (P.servcmd and P.servcmd.ehServidor) then return false end
    local ctx = P.contextoJogador and P.contextoJogador(uid) or nil
    if not ctx then P.log("conquerer: revive no servidor: jogador offline " .. tostring(uid)); return false end
    local ator = ctx.pawn
    if not P.valid(ator) then return false end
    local g0 = P.geracao
    local function passo(rotulo)
        if P.geracao ~= g0 or not P.valid(ator) then return end
        local comp = P.safe(function() return ator:GetCharacterParameterComponent() end)
        local ip = P.valid(comp) and P.safe(function() return comp.IndividualParameter end)
        if not (P.valid(comp) and P.valid(ip)) then return end
        local function est() return string.format("IsDead=%s IsDying=%s hp=%s", tostring(P.safe(function() return ip:IsDead() end)),
            tostring(P.safe(function() return comp:IsDying() end)), tostring(P.num(P.safe(function() return ip:GetHP().Value end)) or "?")) end
        local morto = P.safe(function() return ip:IsDead() end) == true
        local caido = P.safe(function() return comp:IsDying() end) == true
        P.log(string.format("conquerer: revive no servidor (%s) uid=%s: %s", rotulo, tostring(uid), est()))
        if not (morto or caido) then return end
        pcall(function() comp:ReviveFromDying() end)
        pcall(function() ip:FullRecoveryHP() end)
        local sc = P.safe(function() return ator.StatusComponent end)
        if P.valid(sc) then
            pcall(function() sc:RemoveStatus(15) end)
            pcall(function() sc:RemoveStatus_ToServer(15, 0) end)
        end
        local ac = P.safe(function() return ator.ActionComponent end) or P.safe(function() return ator:GetActionComponent() end)
        if P.valid(ac) then
            local a0 = P.safe(function() return ac:GetCurrentAction() end)
            if P.valid(a0) then pcall(function() a0.IsEnd = true end) end
            pcall(function() ac:CancelActionByType(3) end)
            pcall(function() ac:CancelActionByType(101) end)
        end
        P.log(string.format("conquerer: revive no servidor: levantado (%s) %s", rotulo, est()))
        if P.valid(ac) then
            ExecuteInGameThreadWithDelay(500, function()
                if P.geracao ~= g0 or not P.valid(ac) then return end
                local a1 = P.safe(function() return ac:GetCurrentAction() end)
                if P.valid(a1) then
                    pcall(function() a1.IsEnd = true end)
                    pcall(function() ac:CancelAllAction() end)
                    P.log("conquerer: revive no servidor: acao de morte cancelada")
                end
            end)
        end
    end
    pcall(passo, "agora")
    ExecuteInGameThreadWithDelay(300, function() pcall(passo, "300ms") end)
    ExecuteInGameThreadWithDelay(1200, function() pcall(passo, "1200ms") end)
    return true
end
-- (gancho OnDamage removido)
-- Ponto realmente anterior a aplicacao do dano: PalUtility:ProcessDamageAndPlayEffectsByDamageInfo(Attacker, Defender, DamageInfo, ...).
-- PalDamageInfo tem bCannotKill; marcamos quando o Defender e o jogador (ou Pal do jogador) com carga. O OnDamage (acima) cura depois.
-- (ganchos ProcessDamage removidos)
-- Principio do Pal "reviver o jogador": o jogo ja tem esse fluxo. Sozinho (sem amigos vivos) BP_Status_Dying:IsInstantDeath manda direto
-- para a morte (~170 ms). Aqui (1) HasRevivePalPartnerSkill -> true e IsInstantDeath -> false para o jogador com carga, para o jogo ficar
-- no estado "caido" em vez de morrer; (2) ao entrar no estado caido (Setup) reviver com vida cheia, SO se ainda nao estiver IsDead.
local dyingGanchos, dyingProx = {}, 0
-- Unico gancho de gameplay do Revive: o estado "caido" (statusID 15 = Dying) e criado com Param.GeneralIndex (1 = morte imediata,
-- 2 = revive por Pal). O Setup do status le o indice NA CRIACAO, entao a troca e feita aqui, em PalStatusComponent:AddStatus_ToServer.
local palNoGrupo          -- definida mais abaixo (diagnostico do grupo)
-- diagnostico do ATOR do Pal: oculto? onde esta? colisao? acao atual? (o Pal fica vivo no log mas some do campo)
local function palAtorDiag(pal)
    if not P.valid(pal) then return "ator invalido" end
    local pc = P.controle()
    local eu = pc and P.safe(function() return pc.Pawn end)
    local function loc(a) local v = P.safe(function() return a:K2_GetActorLocation() end); if not v then return nil end
        return P.num(P.safe(function() return v.X end)), P.num(P.safe(function() return v.Y end)), P.num(P.safe(function() return v.Z end)) end
    local px, py, pz = loc(pal)
    local ex, ey, ez = nil, nil, nil
    if P.valid(eu) then ex, ey, ez = loc(eu) end
    local dist = (px and ex) and math.floor(math.sqrt((px - ex) ^ 2 + (py - ey) ^ 2 + (pz - ez) ^ 2)) or "?"
    local ac = P.safe(function() return pal.ActionComponent end) or P.safe(function() return pal:GetActionComponent() end)
    local a = P.valid(ac) and P.safe(function() return ac:GetCurrentAction() end)
    local acl = P.valid(a) and P.safe(function() return a:GetClass():GetFName():ToString() end) or "nenhuma"
    local mesh = P.safe(function() return pal.Mesh end)
    return string.format("hidden=%s meshVisivel=%s colisao=%s dist=%s acao=%s", tostring(P.safe(function() return pal.bHidden end)),
        tostring(P.valid(mesh) and P.safe(function() return mesh:IsVisible() end)), tostring(P.safe(function() return pal:GetActorEnableCollision() end)),
        tostring(dist), tostring(acl))
end
local palEmCurso = {}
local palStatusLog = 0
-- Pal do jogador (hardcore/bPalLost): mesmo caminho do jogador. O estado "caido" (status 15) e criado com GeneralIndex 1 (morte imediata);
-- trocamos para 2 (aguarda reviver por Pal) para o estado ficar aberto ~1,8 s, e entao levantamos o Pal sozinhos (sem Gildra).
local function palReviverCaido(pal, ip, comp, g0, chave)
    ExecuteInGameThreadWithDelay(700, function()
        if P.geracao ~= g0 then return end
        if not (P.valid(pal) and P.valid(ip) and P.valid(comp)) then palEmCurso[chave] = nil; return end
        local function est() return string.format("IsDead=%s IsDying=%s hp=%s", tostring(P.safe(function() return ip:IsDead() end)),
            tostring(P.safe(function() return comp:IsDying() end)), tostring(P.num(P.safe(function() return ip:GetHP().Value end)) or "?")) end
        P.log("conquerer: Pal Revive 700 ms apos cair: " .. est())
        pcall(function() comp:ReviveFromDying() end)
        pcall(function() ip:FullRecoveryHP() end)
        local sc = P.safe(function() return pal.StatusComponent end)
        local okR = P.valid(sc) and pcall(function() sc:RemoveStatus(15) end)
        local okS = P.valid(sc) and pcall(function() sc:RemoveStatus_ToServer(15, 0) end)
        local ac = P.safe(function() return pal.ActionComponent end) or P.safe(function() return pal:GetActionComponent() end)
        if P.valid(ac) then
            -- o Pal ficava preso na acao de morte (BP_ActionDeath_C, tipo 3) mesmo vivo: ela termina com o corpo sumindo
            local a0 = P.safe(function() return ac:GetCurrentAction() end)
            if P.valid(a0) then pcall(function() a0.IsEnd = true end) end
            pcall(function() ac:CancelActionByType(3) end)
            pcall(function() ac:CancelActionByType(101) end)
            ExecuteInGameThreadWithDelay(400, function()
                if P.geracao ~= g0 or not P.valid(ac) then return end
                local a1 = P.safe(function() return ac:GetCurrentAction() end)
                if P.valid(a1) then
                    pcall(function() a1.IsEnd = true end)
                    pcall(function() ac:CancelAllAction() end)
                end
            end)
        end
        P.log(string.format("conquerer: Pal Revive: levantado (RemoveStatus=%s ToServer=%s) %s", tostring(okR), tostring(okS), est()))
        P.log("conquerer: Pal Revive grupo +700 ms: " .. palNoGrupo(ip) .. " | ator: " .. palAtorDiag(pal))
        if P.safe(function() return ip:IsDead() end) ~= true then
            mercyGasta("mercy_pal")
            pcall(function() P.aviso("Pal Revive! Your Pal got back up", 4,false,{kind="revive",phase="result"}) end)
            -- O Pal reviveu preso no lugar (parado): recolhe para a esfera; basta invocar de novo.
            ExecuteInGameThreadWithDelay(1200, function()
                if P.geracao ~= g0 or not P.valid(pal) then return end
                local pc = P.controle()
                local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
                local oh = P.valid(util) and P.valid(pc) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
                local inv = P.valid(oh) and P.safe(function() return oh:TryGetSpawnedOtomo() end)
                local mesmo = P.valid(inv) and P.safe(function() return inv:GetAddress() end) == P.safe(function() return pal:GetAddress() end)
                local ok = false
                if mesmo and P.valid(util) and P.valid(pc) then ok = pcall(function() util:ReturnOtomoPalToHolder(pc) end) end
                if mesmo and not ok and P.valid(oh) then ok = pcall(function() oh:InactivateCurrentOtomo() end) end
                P.log(string.format("conquerer: Pal Revive: recolhido para a esfera=%s (era o Pal invocado=%s)", tostring(ok), tostring(mesmo)))
            end)
        else
            P.log("conquerer: Pal Revive nao concluiu (IsDead); carga preservada")
        end
        for _, ms in ipairs({ 1500, 3500 }) do
            ExecuteInGameThreadWithDelay(ms, function()
                if P.geracao ~= g0 or not (P.valid(ip) and P.valid(comp)) then return end
                P.log(string.format("conquerer: Pal Revive +%d ms: %s | grupo: %s", ms, est(), palNoGrupo(ip) .. " | ator: " .. palAtorDiag(pal)))
            end)
        end
        ExecuteInGameThreadWithDelay(4000, function() palEmCurso[chave] = nil end)
    end)
end
local function aoCriarStatus(self, id, param)
    local v = P.num(P.safe(function() return id:get() end))
    if v ~= 15 then return end
    local dono = P.safe(function() return self:get():GetOwner() end)
    local compP = P.valid(dono) and P.safe(function() return dono:GetCharacterParameterComponent() end)
    local ipD = P.valid(compP) and P.safe(function() return compP.IndividualParameter end)
    if not P.valid(ipD) then return end
    local jogador = P.safe(function() return ipD.SaveParameter.IsPlayer end) == true
    local st = param ~= nil and P.safe(function() return param:get() end) or nil
    local idx = st ~= nil and P.num(P.safe(function() return st.GeneralIndex end)) or nil
    if not jogador then
        if not mercyTemNivel or C.nivelHabilidade("mercy_pal") <= 0 then return end
        if not guidUsadoOwner(P.safe(function() return ipD.SaveParameter.OwnerPlayerUId end)) then return end
        local cls = P.safe(function() return dono:GetClass():GetFName():ToString() end)
        if palStatusLog < 20 then
            palStatusLog = palStatusLog + 1
            P.log(string.format("conquerer: Pal caindo (status Dying): pal=%s indice=%s cargas=%d", tostring(cls), tostring(idx), C.mercyCargas("mercy_pal")))
        end
        if idx == 2 or st == nil or C.mercyCargas("mercy_pal") <= 0 then return end     -- indice 2: o jogo ja tem um Pal reviver (Gildra); nao mexe
        local chave = tostring(P.safe(function() return dono:GetAddress() end))
        if palEmCurso[chave] then return end
        palEmCurso[chave] = true
        pcall(function() st.GeneralIndex = 2 end)
        palReviverCaido(dono, ipD, compP, P.geracao, chave)
        return
    end
    if not atorEhJogadorLocal(dono, ipD) then return end      -- status Dying de outro jogador nao mexe no nosso Revive
    herbilNativo = (idx == 2)
    if mercyTemNivel and C.mercyCargas("mercy_player") > 0 and st ~= nil and idx ~= 2 then
        pcall(function() st.GeneralIndex = 2 end)
    end
end
-- Pal Revive: o jogo decide se um Pal que morre pode voltar por partner skill (Gildra) em PalDamageReactionComponent:HasRevivePalPartnerSkill.
-- Em mundo com bPalLost o Pal que morre some do grupo na hora; com carga do Pal Revive devolvemos true (o jogo nao o perde) e levantamos o Pal.
-- Porta do hardcore: a perda definitiva do Pal (bPalLost) e decidida logo depois desta pergunta do jogo (HasRevivePalPartnerSkill, que
-- vem ANTES do AddHardcorePalDeathLog que tira o Pal do grupo). Se o Pal e do jogador e o Pal Revive tem carga, desliga bPalLost por ~1,5 s
-- (o Pal cai como em mundo normal e o fluxo de aoCriarStatus o levanta); sem carga nao mexe em nada e a regra do hardcore vale.
local palPortaN, palLostLigado, palLostFlip = 0, false, false
local palLostEstado, palLostLido, palLostProx = nil, false, 0   -- cache: FindAllOf a cada 0,5 s causava travadas
-- diagnostico: o Pal ainda esta no grupo? (conta os slots com Pal e procura o individuo pelo endereco)
function palNoGrupo(ipAlvo)
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local oh = P.valid(util) and P.valid(pc) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
    local cont = P.valid(oh) and (P.safe(function() return oh:TryGetContainer() end) or P.safe(function() return oh.CharacterContainer end))
    if not P.valid(cont) then return "container?" end
    local alvo = P.valid(ipAlvo) and P.safe(function() return ipAlvo:GetAddress() end)
    local total, achou, nomes = 0, false, {}
    pcall(function()
        cont.SlotArray:ForEach(function(_, e)
            local sl = e:get()
            local h = P.valid(sl) and P.safe(function() return sl:GetHandle() end)
            local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
            if P.valid(ip) then
                total = total + 1
                if alvo and P.safe(function() return ip:GetAddress() end) == alvo then achou = true end
                nomes[#nomes + 1] = tostring(P.safe(function() return ip.SaveParameter.CharacterID:ToString() end) or "?")
            end
        end)
    end)
    local inv = P.valid(oh) and P.safe(function() return oh:TryGetSpawnedOtomo() end)
    local invAddr = P.valid(inv) and P.safe(function() return inv:GetAddress() end)
    return string.format("slots=%d noGrupo=%s [%s] invocado=%s", total, tostring(achou), table.concat(nomes, ","),
        P.valid(inv) and tostring(P.safe(function() return inv:GetClass():GetFName():ToString() end)) or "nenhum")
end
local function palLostObjetos()
    local lista = {}
    local sub = P.safe(function() return FindFirstOf("PalOptionSubsystem") end)
    if P.valid(sub) then lista[#lista + 1] = sub end
    for _, r in ipairs(P.safe(function() return FindAllOf("PalOptionReplicator") end) or {}) do
        if P.valid(r) then lista[#lista + 1] = r end
    end
    return lista
end
local function palLostLer()
    for _, o in ipairs(palLostObjetos()) do
        local v = P.safe(function() return o.OptionWorldSettings.bPalLost end)
        if v ~= nil then return v end
    end
end
-- Marca no cfg (por save) enquanto bPalLost esta desligado por nos. Se o jogo fechar nesse intervalo, a proxima abertura religa.
local function palLostMarcar(ligado)
    local id = P.saveId and P.saveId() or nil
    local atual = P.cfg.palLostFlip
    local novo = ligado and (id or "?") or nil
    if atual ~= novo then P.cfg.palLostFlip = novo; pcall(P.salvarCfg) end
end
local function palLostEscrever(valor)
    palLostMarcar(valor == false)
    local n = 0
    for _, o in ipairs(palLostObjetos()) do
        if pcall(function() local ws = o.OptionWorldSettings; ws.bPalLost = valor end) then n = n + 1 end
    end
    return n
end
local function aoPalMorrer(self, ...)
    if not mercyTemNivel or C.nivelHabilidade("mercy_pal") <= 0 or C.mercyCargas("mercy_pal") <= 0 then return end
    local comp = P.safe(function() return self:get() end)
    local pal = P.valid(comp) and P.safe(function() return comp:GetOwner() end)
    local pcomp = P.valid(pal) and P.safe(function() return pal:GetCharacterParameterComponent() end)
    local ip = P.valid(pcomp) and P.safe(function() return pcomp.IndividualParameter end)
    if not P.valid(ip) or P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return end
    if not guidUsadoOwner(P.safe(function() return ip.SaveParameter.OwnerPlayerUId end)) then return end
    local atual = palLostEstado
    if atual == nil then atual = palLostLer() end
    if palPortaN < 12 then
        palPortaN = palPortaN + 1
        P.log("conquerer: Pal Revive porta: pal=" .. tostring(P.safe(function() return pal:GetClass():GetFName():ToString() end)) .. " bPalLost=" .. tostring(atual))
        P.log("conquerer: Pal Revive grupo ANTES: " .. palNoGrupo(ip) .. " | ator: " .. palAtorDiag(pal))
    end
    if atual == true then
        local n = palLostEscrever(false)
        palLostFlip = true
        palLostEstado = false
        P.log(string.format("conquerer: Pal Revive porta: bPalLost desligado em %d objeto(s)", n))
    end
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local pc = P.controle()
    local oh = P.valid(util) and P.valid(pc) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
    local okOh = P.valid(oh) and pcall(function() oh:SetDisableDeadReturnOtomo(true) end)
    P.log("conquerer: Pal Revive porta: DeadReturnOtomo desligado=" .. tostring(okOh))
    local g0 = P.geracao
    ExecuteInGameThreadWithDelay(6000, function()
        if P.geracao ~= g0 then return end
        local pc2 = P.controle()
        local util2 = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
        local oh2 = P.valid(util2) and P.valid(pc2) and P.safe(function() return util2:GetOtomoHolderComponent(pc2) end)
        if P.valid(oh2) then pcall(function() oh2:SetDisableDeadReturnOtomo(false) end) end
    end)
end
-- Portao do bPalLost POR TICK: a perda definitiva pode ser decidida antes da pergunta do gancho (o Pal sumia do grupo no instante do HP 0).
-- Enquanto o Pal Revive tem carga, bPalLost fica desligado (o Pal cai como em mundo normal e o fluxo o levanta); com a carga em zero volta
-- a ligar, entao a regra do hardcore vale. So age em mundo que ja esta com bPalLost ligado; religa ao trocar de mundo.
local palLostOrig, palLostGer, palLostLogN = nil, nil, 0
function C.palLostPortao()
    if palLostGer ~= P.geracao then
        if palLostFlip then pcall(palLostEscrever, true); palLostFlip = false end
        palLostOrig, palLostGer, palLostLido, palLostEstado, palLostProx = nil, P.geracao, false, nil, 0
    end
    if not mercyTemNivel or C.nivelHabilidade("mercy_pal") <= 0 then
        if palLostFlip then pcall(palLostEscrever, true); palLostFlip = false; palLostEstado = true end
        return
    end
    if not palLostLido then
        -- UMA leitura por mundo (FindAllOf e caro): descobre se o mundo tem bPalLost e cura marca de sessao anterior
        if P.agora() < palLostProx then return end
        palLostProx = P.agora() + 5
        local atual = palLostLer()
        if atual == nil then return end
        palLostLido = true
        local id = P.saveId and P.saveId() or nil
        if atual == false and id and P.cfg.palLostFlip == id then
            palLostEscrever(true); atual = true
            P.log("conquerer: bPalLost estava desligado desde a sessao anterior; religado")
        elseif P.cfg.palLostFlip ~= nil and id then
            P.cfg.palLostFlip = nil; pcall(P.salvarCfg)
        end
        palLostEstado = atual
        palLostOrig = (atual == true) and true or nil
    end
    if palLostOrig ~= true then return end
    local quero = C.mercyCargas("mercy_pal") > 0          -- desligado enquanto ha carga
    local desligado = palLostEstado == false
    if quero and not desligado then
        palLostEscrever(false); palLostFlip = true; palLostEstado = false
        if palLostLogN < 12 then palLostLogN = palLostLogN + 1; P.log("conquerer: Pal Revive portao: bPalLost desligado (ha carga)") end
    elseif (not quero) and desligado then
        palLostEscrever(true); palLostFlip = false; palLostEstado = true
        if palLostLogN < 12 then palLostLogN = palLostLogN + 1; P.log("conquerer: Pal Revive portao: bPalLost religado (sem carga)") end
    end
end
local function tentarGanchosDying()
    if dyingGanchos.AddStatus_ToServer and dyingGanchos.HasRevivePal and dyingGanchos.Lost and dyingGanchos.LostLog then return end
    if P.agora() < dyingProx then return end
    dyingProx = P.agora() + 5
    if not dyingGanchos.AddStatus_ToServer then
        local ok = pcall(RegisterHook, "/Script/Pal.PalStatusComponent:AddStatus_ToServer", function(self, id, param) pcall(aoCriarStatus, self, id, param) end)
        if ok then dyingGanchos.AddStatus_ToServer = true; P.log("conquerer: gancho AddStatus_ToServer instalado") end
    end
    -- diagnostico (so loga com Pal Revive comprado): quando o jogo tira o Pal do grupo no hardcore (bPalLost)
    local lostN = 0
    local function lostLog(msg) if mercyTemNivel and C.nivelHabilidade("mercy_pal") > 0 and lostN < 10 then lostN = lostN + 1; P.log("conquerer DIAG: " .. msg) end end
    if not dyingGanchos.Lost then
        local ok = pcall(RegisterHook, "/Script/Pal.PalOtomoHolderComponentBase:LostOtomoByID", function() lostLog("LostOtomoByID (Pal removido do grupo)") end)
        if ok then dyingGanchos.Lost = true end
    end
    if not dyingGanchos.LostLog then
        local ok = pcall(RegisterHook, "/Script/Pal.PalLogManager:AddHardcorePalDeathLog", function() lostLog("AddHardcorePalDeathLog (morte de Pal no hardcore)") end)
        if ok then dyingGanchos.LostLog = true end
    end
    if not dyingGanchos.HasRevivePal then
        local ok = pcall(RegisterHook, "/Script/Pal.PalDamageReactionComponent:HasRevivePalPartnerSkill",
            function(self, ...) pcall(aoPalMorrer, self, ...) end, function() end)
        if ok then dyingGanchos.HasRevivePal = true; P.log("conquerer: gancho HasRevivePalPartnerSkill instalado") end
    end
end
function C.mercyTick()
    if P.agora() < mercyProx then return end
    mercyProx = P.agora() + 0.5
    pcall(tentarGanchosDying)
    mercyTemNivel = C.nivelHabilidade("mercy_player") > 0 or C.nivelHabilidade("mercy_pal") > 0
    if C.nivelHabilidade("mercy_pal") > 0 then pcall(mercyPals) end
    pcall(C.palLostPortao)
end
-- Ctrl+Shift+R (so no Modo Teste): devolve as cargas do Revive / Pal Revive na hora
pcall(RegisterKeyBind, Key.R, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    ExecuteInGameThread(function()
        if P.cfg.conquererTeste then pcall(C.recarregarMercy)
        else pcall(function() P.aviso("Recharge works only in World Conquerer Test mode", 3,false,{kind="revive",phase="error"}) end) end
    end)
end)
function P.conquererTick()
    if C.mercyTick then C.mercyTick() end
    local estado = get()
    if estado and P.agora() >= proxEntrega then                  -- pendencias de entrega (tela de carga, mundo novo): confere a cada 10 s
        proxEntrega = P.agora() + 3
        if estado.voo and reconcGer ~= P.geracao then pcall(reconciliar) end
        if estado.pontos > estado.entregues then pcall(C.entregarPontos) end
    end
    if pendenteGravacao and P.agora() >= proximaTentativa then
        proximaTentativa = P.agora() + 5
        salvar()
    end
    if not estado or not estado.awakeningPending or not P.loteTotalItem then return end
    local pend = estado.awakeningPending
    local agora = tonumber(P.loteTotalItem(ITEM_AWAKEN)) or pend.antes
    if agora < pend.antes then
        estado.awakened, estado.awakeningPending = true, nil
        salvar()
        P.log("conquerer: personagem despertado; item consumido")
        if P.nivelConquerAplicar then P.nivelConquerAplicar() end
        C.aplicarAura()
    else
        pend.tentativas = (pend.tentativas or 0) + 1
        if pend.tentativas >= 20 then
            estado.awakeningPending = nil
            salvar()
            P.log("conquerer: Awakening nao ativado, item nao foi consumido")
        end
    end
end
function P.abaConquerer(ui)
    local e = C.estado()
    ui.t("tituloOuro", 40, 185, 1.1, "WORLD CONQUERER")
    if e.bloqueado then
        ui.t("aviso", 40, 225, 0.9, "Progress unavailable. Check the Conquerer log and backup files.")
        return
    end
    ui.t("texto", 40, 225, 1.0, string.format("Level %d/100  |  XP %d  |  Achievement points %d (status points granted)", e.nivel, e.xp, e.pontos))
    ui.t("tituloOuro", 400, 188, 0.95, string.format("WORLD COMPLETION  %.1f%%", C.completude()))
    ui.botao(790, 220, 190, 36, C.paginaCatalogo and "Skills & test" or "Event catalog", false,
        function() C.paginaCatalogo = not C.paginaCatalogo end)
    if C.paginaCatalogo then
        ui.t("textoSuave", 40, 265, 0.9, string.format("World completion %.1f%% (weighted by XP). Completed once per world.", C.completude()))
        for i, cat in ipairs(C.catalogoResumo()) do
            local col, lin = math.floor((i - 1) / 8), (i - 1) % 8
            local x, y = 40 + col * 500, 315 + lin * 43
            ui.t("texto", x, y, 0.9, string.format("%s: %d/%d  (%d%%)", cat[1], cat[2], cat[3], cat[3] > 0 and math.floor(100 * cat[2] / cat[3]) or 0))
        end
        return
    end
    ui.t("textoSuave", 40, 263, 0.9, "First completions are recorded once per world.")
    ui.t("texto", 580, 225, 0.9, P.TF("Conquerer skill points: %s", e.livres))
    for i, h in ipairs({ { "Revive", "mercy_player" }, { "Pal Revive", "mercy_pal" },
                         { "Cooldown", "cooldown" }, { "Quest Delivery", "quest_delivery" } }) do
        local level = C.nivelHabilidade(h[2])
        local custo = CUSTO[level + 1]
        local y = 495 + (i - 1) * 47
        local extra = ""
        if (h[2] == "mercy_player" or h[2] == "mercy_pal") and level > 0 then
            extra = P.TF("  [%d/%d ready]", C.mercyCargas(h[2]), level)
        elseif h[2] == "quest_delivery" and level > 0 then
            extra = P.TF("  [+%d%% quest time]", level * 33)
        end
        ui.t("texto", 40, y + 7, 0.9, P.TF("%s  %d/3%s", P.T(h[1]), level, extra))
        if custo and IMPLEMENTADAS[h[2]] then
            local id = h[2]
            ui.botao(550, y, 165, 36, P.TF("Buy (%s pt)", custo), false,
                function() C.comprarHabilidade(id) end)
        elseif custo then ui.t("textoSuave", 550, y + 7, 0.8, "In development") end
    end
    ui.botao(270, 300, 200, 38, P.TF("Revive HUD: %s", P.T(P.cfg.reviveHud and "ON" or "OFF")), P.cfg.reviveHud == true, function()
        P.cfg.reviveHud = not P.cfg.reviveHud
        P.salvarCfg()
    end)
    ui.botao(480, 300, 300, 38, P.TF("HUD corner (no map): %s", P.T(P.cfg.reviveHudPos == "direita" and "Bottom right" or "Bottom left")), false, function()
        P.cfg.reviveHudPos = (P.cfg.reviveHudPos == "direita") and "esquerda" or "direita"
        P.salvarCfg()
    end)
end
function P.abaAwakeningMaster(ui)
    ui.t("tituloOuro", 40, 185, 1.1, "AWAKENING")
    local estado = get()
    local quantidade = P.loteTotalItem and (tonumber(P.loteTotalItem(ITEM_AWAKEN)) or 0) or 0
    ui.t("texto", 40, 225, 0.9, P.TF("Character: %s", P.T(estado and estado.awakened and "Awakened" or "Not awakened")))
    ui.t("textoSuave", 40, 260, 0.9, "Doubles all attribute gains per status point. One-time upgrade. Uses 1 Awakening Star.")
    if estado and not estado.awakened and not estado.awakeningPending and quantidade > 0 then
        ui.botao(40, 310, 270, 40, "Awakening", false, function() C.ativarAwakening() end)
    elseif estado and not estado.awakened and not estado.awakeningPending then
        ui.t("textoSuave", 40, 310, 0.9, "Requires 1 Awakening Star in your inventory.")
    end
    if P.cfg.conquererTeste then
        ui.botao(40, 400, 300, 38, "Give 1 Awakening Star (test)", false, function()
            P.noJogo(function()
                local pc = P.controle()
                local inv = P.valid(pc) and P.safe(function() return pc.PlayerState.InventoryData end)
                if P.valid(inv) then
                    local ok, err = pcall(function() inv:AddItem_ServerInternal(FName(ITEM_AWAKEN), 1, false, 0.0, true) end)
                    P.log("conquerer TESTE: Awakening Star entregue (" .. tostring(ok) .. ")" .. (ok and "" or (" " .. tostring(err))))
                end
            end)
        end)
    end
end
-- Experimental client roster: current world's replicated PlayerStates are
-- independent of which PalPlayerCharacter pawns are streamed to this client.
-- Never use another player's save/Conquerer ledger. Read name and, only when
-- its matching current pawn already exposes it, the same level as before.
local rankCache, rankProx, rankWorld, rankGen = {}, 0, nil, nil
local function rankAddress(o)
    if not P.valid(o) then return nil end
    return P.safe(function() return o:GetAddress() end)
end
local function rankText(v)
    local s = type(v) == "string" and v or P.safe(function() return v:ToString() end)
    if type(s) == "string" and s ~= "" and s ~= "None" then return s end
end
local function rankState(a)
    if not P.valid(a) then return nil end
    local ps = P.safe(function() return a.PlayerState end)
    if P.valid(ps) then return ps end
    ps = P.safe(function() return a:GetPlayerState() end)
    if P.valid(ps) then return ps end
end
local function rankActorWorld(a)
    return P.valid(a) and P.safe(function() return a:GetWorld() end) or nil
end
local function rankPawnInfo(ip, isSelf)
    if not P.valid(ip) or P.safe(function() return ip.SaveParameter.IsPlayer end) ~= true then return nil end
    return {
        nome = rankText(P.safe(function() return ip.SaveParameter.NickName end)),
        nivel = P.num(P.safe(function() return ip.SaveParameter.Level end)),
        eu = isSelf == true
    }
end
local function rankSort(list)
    table.sort(list, function(x,y)
        if x.eu ~= y.eu then return x.eu end
        if x.nome ~= y.nome then return x.nome < y.nome end
        return x.order < y.order
    end)
    for _, row in ipairs(list) do row.order = nil end
end
function C.jogadoresMundo()
    local gen = P.geracao
    local now = P.agora()
    if P.carregando then
        rankCache, rankProx, rankWorld, rankGen = {}, 0, nil, gen
        return rankCache
    end
    local myIp, myPawn = P.jogadorIP()
    local pc = P.controle()
    local world = rankActorWorld(pc)
    if not P.valid(world) then world = rankActorWorld(myPawn) end
    local worldKey = rankAddress(world)
    if not worldKey then
        rankCache, rankProx, rankWorld, rankGen = {}, 0, nil, gen
        return rankCache
    end
    if rankWorld == worldKey and rankGen == gen and now < rankProx then return rankCache end
    rankCache, rankProx, rankWorld, rankGen = {}, now + 2, worldKey, gen
    local selfState = rankAddress(rankState(pc)) or rankAddress(rankState(myPawn))
    local selfActor = rankAddress(myPawn)
    local byState, pawns, seenPawns = {}, {}, {}
    local function addPawn(a, ip, isSelf)
        local at = rankAddress(a)
        if not at or seenPawns[at] or rankAddress(rankActorWorld(a)) ~= worldKey then return end
        seenPawns[at] = true
        local ps = rankState(a)
        if P.valid(ps) and (P.safe(function() return ps.bIsInactive end) == true or P.safe(function() return ps.bOnlySpectator end) == true or P.safe(function() return ps.bIsABot end) == true or P.safe(function() return ps:IsABot() end) == true) then return end
        local psWorld = rankActorWorld(ps)
        if P.valid(psWorld) and rankAddress(psWorld) ~= worldKey then return end
        local stateID = rankAddress(ps) or (isSelf and selfState or nil)
        if stateID and byState[stateID] then return end
        local row = rankPawnInfo(ip, isSelf or at == selfActor or (selfState ~= nil and stateID == selfState))
        if not row then return end
        if stateID then byState[stateID] = row end
        row.nome = row.nome or "Игрок"
        row.stateID = stateID
        row.order = #pawns + 1
        pawns[#pawns + 1] = row
    end
    addPawn(myPawn, myIp, true)
    for _, a in ipairs(P.safe(function() return FindAllOf("PalPlayerCharacter") end) or {}) do
        if P.valid(a) then
            local ip = P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter end)
            addPawn(a, ip, false)
        end
    end
    local roster, seenStates, excluded = {}, {}, {}
    local function addState(ps)
        local id = rankAddress(ps)
        if not id or seenStates[id] or excluded[id] then return end
        local sw = rankActorWorld(ps)
        if (P.valid(sw) and rankAddress(sw) ~= worldKey)
            or P.safe(function() return ps.bIsInactive end) == true
            or P.safe(function() return ps.bOnlySpectator end) == true
            or P.safe(function() return ps.bIsABot end) == true
            or P.safe(function() return ps:IsABot() end) == true then
            excluded[id] = true
            return
        end
        local known = byState[id]
        local own = selfState ~= nil and id == selfState
        local nome = rankText(P.safe(function() return ps:GetPlayerName() end))
            or (known and known.nome) or "Игрок"
        local level = known and known.nivel or nil
        if own and not level then
            local ownInfo = rankPawnInfo(myIp, true)
            level = ownInfo and ownInfo.nivel or nil
        end
        seenStates[id] = true
        roster[#roster + 1] = { nome = nome, nivel = level, eu = own or (known and known.eu) or false, order = #roster + 1 }
    end
    local gs = P.safe(function() return world.GameState end)
    if not P.valid(gs) then gs = P.safe(function() return world:GetGameState() end) end
    local gsWorld = rankActorWorld(gs)
    if P.valid(gs) and (not P.valid(gsWorld) or rankAddress(gsWorld) == worldKey) then
        local arr = P.safe(function() return gs.PlayerArray end)
        if arr then
            local ok = pcall(function()
                arr:ForEach(function(_, elem)
                    addState(P.safe(function() return elem:get() end) or elem)
                end)
            end)
            -- UE4SS TArray also exposes 1-based indexing. Preserve already
            -- validated rows if reflection fails midway through iteration.
            if not ok or #roster == 0 then
                local n = P.safe(function() return arr:GetArrayNum() end)
                if type(n) ~= "number" then n = P.safe(function() return #arr end) end
                for i = 1, math.min(1024, math.max(0, tonumber(n) or 0)) do
                    local elem = P.safe(function() return arr[i] end)
                    addState(P.safe(function() return elem:get() end) or elem)
                end
            end
        end
    end
    -- A partial PlayerArray isn't proof that another same-world, currently
    -- replicated pawn is absent. Merge using PlayerState, not display names.
    for _, row in ipairs(pawns) do
        local id = row.stateID
        if (id or row.eu) and not (id and (seenStates[id] or excluded[id]))
            and (not row.eu or not selfState or not seenStates[selfState]) then
            row.order = #roster + 1
            roster[#roster + 1] = row
        end
        row.stateID = nil
    end
    rankCache = roster

    rankSort(rankCache)
    return rankCache
end
function P.abaRank(ui)
    ui.t("tituloOuro", 40, 185, 1.1, "RANK  (experimental)")
    ui.t("textoSuave", 40, 225, 0.85, "Players in this world. Only your own World Conquerer is readable for now; others show \"no data\".")
    local lista = C.jogadoresMundo()
    if #lista == 0 then
        ui.t("textoSuave", 40, 275, 0.9, "No players found (load into a world first).")
        return
    end
    ui.t("textoSuave", 40, 268, 0.8, "Player")
    ui.t("textoSuave", 380, 268, 0.8, "Level")
    ui.t("textoSuave", 480, 268, 0.8, "Conquerer")
    ui.t("textoSuave", 640, 268, 0.8, "World completion")
    ui.t("textoSuave", 840, 268, 0.8, "Awakening")
    for i, j in ipairs(lista) do
        local y = 300 + (i - 1) * 40
        ui.caixa(30, y - 6, ui.U.W - 60, 36, j.eu and "cartao" or "celula", j.eu and "borda" or nil)
        ui.t(j.eu and "tituloOuro" or "texto", 40, y, 0.9, j.nome .. (j.eu and "  (you)" or ""))
        ui.t("texto", 380, y, 0.9, j.nivel and tostring(j.nivel) or "?")
        if j.eu then
            ui.t("texto", 480, y, 0.9, string.format("Lv %d/100", C.nivelReal()))
            ui.t("texto", 640, y, 0.9, string.format("%.1f%%", C.completude()))
            ui.t("texto", 840, y, 0.9, C.awakened() and "Awakened" or "Not awakened")
        else
            ui.t("textoSuave", 480, y, 0.9, "no data")
            ui.t("textoSuave", 640, y, 0.9, "no data")
            ui.t("textoSuave", 840, y, 0.9, "no data")
        end
    end
end
return C
