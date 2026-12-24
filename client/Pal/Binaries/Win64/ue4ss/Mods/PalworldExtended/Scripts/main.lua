-- PALWORLD EXTENDED (mod proprio, UE4SS Lua)
--   F10  abre/fecha o menu (setas sobe/desce, esquerda/direita/Enter mudam)
--   Funcoes: uso rapido de elixires e gemas (x10/x100), luz sobre pals com as passivas que voce quer,
--            evolucao automatica das passivas do pal invocado, status das armas/armaduras God (antigo PalGodArmas).
--   Configuracao do jogador em ue4ss/Mods/PWE_settings.lua (PWE_config.lua = padroes do pacote); progresso da evolucao em ue4ss/Mods/PWE_evolucao.lua
--   (fora da pasta do mod, para sobreviver a reinstalacoes). Log: PalworldExtended/log.txt
-- Tudo o que mexe no jogo fica dentro de pcall: um erro aqui nunca derruba o jogo nem os outros modulos.

PWE = PWE or {}
local P = PWE
-- medidor de ganchos: cada RegisterHook do mod passa a registrar quantas vezes disparou e quanto tempo gastou (P.hookStat);
-- o monitor de travadas usa isso para mostrar quais ganchos dispararam ao redor de uma mudanca de velocidade (corrida)
if type(RegisterHook) == "function" and not P.hookWrap then
    P.hookWrap = true
    P.hookStat = {}
    local rh0 = RegisterHook
    local function env(nome, f)
        if type(f) ~= "function" then return f end
        return function(...)
            local t0 = os.clock()
            local r = table.pack(f(...))
            local dt = (os.clock() - t0) * 1000
            local s = P.hookStat[nome]
            if not s then s = { n = 0, ms = 0 }; P.hookStat[nome] = s end
            s.n = s.n + 1; s.ms = s.ms + dt
            P.extAcc = (P.extAcc or 0) + dt
            if dt > (P.extTopMs or 0) then P.extTopMs, P.extTopN = dt, "hook:" .. (nome:match("[^/]+$") or nome) end
            return table.unpack(r, 1, r.n)
        end
    end
    RegisterHook = function(caminho, pre, pos, ...) return rh0(caminho, env(caminho, pre), env(caminho, pos), ...) end
end
function P.hookSnap()
    local c = {}
    for k, s in pairs(P.hookStat or {}) do c[k] = { s.n, s.ms } end
    return c
end
function P.hookDelta(a)
    local out = {}
    for k, s in pairs(P.hookStat or {}) do
        local b = a and a[k]
        local dn = s.n - (b and b[1] or 0)
        if dn > 0 then out[#out + 1] = string.format("%s x%d (%.1f ms)", (k:match("[^/]+$") or k), dn, s.ms - (b and b[2] or 0)) end
    end
    return #out > 0 and table.concat(out, "; ") or "nenhum"
end
-- coletor de lixo do Lua em modo GERACIONAL: o mod cria muitos objetos pequenos por segundo (chamadas protegidas,
-- leituras do jogo); no modo padrao o Lua junta tudo e limpa de uma vez a cada poucos segundos (um engasgo). Assim ele
-- limpa um pouco o tempo todo.
pcall(collectgarbage, "generational", 20, 100)
P.MOD = "PalworldExtended"
P.VERSAO = "1.5.3"

-- pastas (caminho absoluto a partir deste arquivo)
do
    local ok, info = pcall(function() return debug.getinfo(1, "S") end)   -- nivel 1 = este arquivo
    local src = (ok and info and info.source) or ""
    local scripts = (src:sub(1, 1) == "@") and src:sub(2):match("^(.*)[/\\][^/\\]+$") or nil
    P.ROOT = (scripts and scripts:match("^(.*)[/\\][^/\\]+$")) or "."
    -- confere se a pasta existe de verdade (procura o enabled.txt); se nao, tenta os caminhos padrao
    local function existe(d) local f = io.open(d .. "/enabled.txt", "r"); if f then f:close(); return true end end
    if not existe(P.ROOT) then
        for _, d in ipairs({ "ue4ss/Mods/PalworldExtended", "Mods/PalworldExtended", "../ue4ss/Mods/PalworldExtended" }) do
            if existe(d) then P.ROOT = d; break end
        end
    end
    P.MODS = P.ROOT:match("^(.*)[/\\][^/\\]+$") or "."
end

-- asas: agora no mod separado ExtendedWings (Mods/ExtendedWings)

-- log da sessao (recomeca a cada vez que o jogo abre, para nao crescer sem fim)
pcall(function()                                    -- guarda o log da sessao anterior (para ver o que rodava antes de um crash)
    local f = io.open(P.ROOT .. "/log.txt", "r")
    if f then
        local txt = f:read("a"); f:close()
        local g = io.open(P.ROOT .. "/log_anterior.txt", "w")
        if g then g:write(txt); g:close() end
    end
    local h = io.open(P.ROOT .. "/log.txt", "w"); if h then h:close() end
end)
function P.log(msg)
    msg = tostring(msg)
    print("[" .. P.MOD .. "] " .. msg .. "\n")
    pcall(function()
        local f = io.open(P.ROOT .. "/log.txt", "a")
        if f then f:write(os.date("%H:%M:%S "), msg, "\n"); f:close() end
    end)
end

-- utilitarios
function P.safe(f) local ok, v = pcall(f); if ok then return v end end
-- idiomas: i18n.lua substitui estas duas (sem idioma carregado P.T devolve o texto e P.TF so formata); aqui ficam como rede de seguranca
P.T = P.T or function(s) return s end
P.TF = P.TF or function(f, ...) local ok, r = pcall(string.format, f, ...); if ok then return r end; return tostring(f) end
-- Geracao do mundo: cada troca de mapa (voltar ao menu, carregar o save) soma 1. Um objeto guardado numa geracao
-- antiga NUNCA e tocado de novo (nem o IsValid: a memoria dele pode ja ter sido liberada, e ler ali derruba o jogo).
-- O codigo que guardou o objeto busca um novo, como faria com um objeto invalido.
P.geracao = 1
P.carregando = false
local vistos = setmetatable({}, { __mode = "k" })
-- tabelas dos modulos que guardam atores/objetos do mundo: esvaziadas em toda troca de mapa
P.tabelasMundo = {}
function P.aoTrocar(...)
    for _, t in ipairs({ ... }) do P.tabelasMundo[#P.tabelasMundo + 1] = t end
end
-- reset do mundo: cada modulo registra aqui o que precisa DEVOLVER/ESQUECER quando o mundo troca (voltar a tela inicial,
-- carregar outro save). Roda uma vez, na primeira batida depois do carregamento (tela inicial inclusa): bonus de estatuas,
-- premios, caches. O mundo novo recalcula tudo do zero.
P.aoNovoMundo_lista = {}
function P.aoNovoMundo(fn) P.aoNovoMundo_lista[#P.aoNovoMundo_lista + 1] = fn end
function P.valid(o)
    if o == nil then return false end
    local g = vistos[o]
    if g and g ~= P.geracao then return false end
    local to = type(o)
    if to ~= "userdata" and to ~= "table" then return false end      -- boolean/number/string: indexar estoura fora do pcall
    local ok, r = pcall(o.IsValid, o)                -- sem criar closure a cada chamada (P.valid roda milhares de vezes por minuto)
    if ok and r == true then
        if not g then pcall(function() vistos[o] = P.geracao end) end
        return true
    end
    return false
end
function P.num(v)
    if type(v) == "number" then return v end
    if type(v) == "userdata" then
        local ok, g = pcall(function() return v:get() end)
        if ok and type(g) == "number" then return g end
    end
end
-- roda na thread do jogo quando possivel (spawn de efeito, escrita de passiva)
P.noLaco = false            -- true enquanto o relogio roda (ja estamos na thread do jogo)
function P.noJogo(fn)
    local function run()
        local ok, e = pcall(fn)
        if not ok then P.log("erro: " .. tostring(e)) end
    end
    if P.noLaco or type(ExecuteInGameThread) ~= "function" then run() else ExecuteInGameThread(run) end
end

-- buscas por caminho: o StaticFindObject do UE4SS custa de 4 a 70 ms (mais caro quando o objeto nao existe).
-- Guarda o que achou (enquanto continuar valido) e, para o que nao achou, espera 5 s ou um LoadAsset antes de
-- procurar de novo. Vale para todos os modulos.
do
    local SFO, LA = StaticFindObject, LoadAsset
    if type(SFO) == "function" then
        local achados, faltas = {}, {}
        StaticFindObject = function(caminho, ...)
            if type(caminho) ~= "string" or select("#", ...) > 0 then return SFO(caminho, ...) end
            local o = achados[caminho]
            if o ~= nil then
                if P.valid(o) then return o end
                achados[caminho] = nil
            end
            local f = faltas[caminho]
            if f and os.clock() - f < 5 then return nil end
            o = SFO(caminho)
            if P.valid(o) then achados[caminho] = o; faltas[caminho] = nil else faltas[caminho] = os.clock() end
            return o
        end
        if type(LA) == "function" then
            LoadAsset = function(caminho, ...)
                if type(caminho) == "string" then
                    for k in pairs(faltas) do if k:find(caminho, 1, true) == 1 then faltas[k] = nil end end
                end
                return LA(caminho, ...)
            end
        end
    end
end

-- relogio do mod em segundos (avanca 0,5 a cada batida). os.clock() conta tempo de CPU, nao serve aqui.
P.t = 0
function P.agora() return P.t end

-- aviso na tela (canto superior esquerdo)
P.toast = nil
do
    local ok, bind = pcall(require, "reborn_alerts")
    if ok and type(bind)=="function" then P.alerts=bind(P) end
end
function P.aviso(texto, segundos, mesmo, meta)
    if P.alerts then P.alerts.push(texto,segundos,mesmo,meta);P.log(texto);return end
    local dur = segundos or 6
    local agora = P.agora()
    local t = tostring(texto)
    local ant = P.toast
    -- 'mesmo' = atualizacao do MESMO aviso (ex.: contagem "меню откроется через N с"): mantem o inicio (fade-in nao
    -- recomeca -> o toast nao pisca), so troca o texto e empurra o fim
    if mesmo and type(ant) == "table" and agora < (ant.ate or 0) then
        ant.t = t
        ant.ate = agora + dur
        ant.dur = math.max(ant.ate - (ant.ini or agora), dur)
        P.log(texto)
        return
    end
    P.toast = { t = t, ate = agora + dur, ini = agora, dur = dur }
    P.log(texto)
end

-- ------------------------------------------------------------------ configuracao
-- PWE_config.lua   = padroes que vem junto com o mod (esta no pacote; o launcher pode sobrescrever nas atualizacoes).
-- PWE_settings.lua = o que o jogador escolheu no F10 (mini-mapa, escala, cursor, elixir...). NAO faz parte do pacote:
--                    o launcher e o arquivo offline nunca tocam nele -> atualizar o mod nao apaga mais a configuracao.
P.CFG_FILE = P.MODS .. "/PWE_config.lua"
P.SETTINGS_FILE = P.MODS .. "/PWE_settings.lua"
P.cfg = { elixir = 0, luz = true, luzGrupos = {}, mimog = true, evolucao = true, evoVel = 1, repetir = true, escala = 1.0, luzTam = 3, olho = true, mundo = true, cerco = true, almaPasso = 1, almaLiga = "off", drops_chefe = true }

local function serial(v, ind)
    ind = ind or ""
    local t = type(v)
    if t == "number" or t == "boolean" then return tostring(v) end
    if t == "string" then return string.format("%q", v) end
    if t == "table" then
        local out, ind2 = { "{" }, ind .. "  "
        local n, total = #v, 0
        for _ in pairs(v) do total = total + 1 end
        if n > 0 and total == n then                       -- lista pura; com buracos (ex.: andar 100) vai por chave
            for i = 1, n do out[#out + 1] = ind2 .. serial(v[i], ind2) .. "," end
        else
            local ks = {}
            for k in pairs(v) do ks[#ks + 1] = k end
            table.sort(ks, function(a, b) return tostring(a) < tostring(b) end)
            for _, k in ipairs(ks) do
                local kk = (type(k) == "string" and k:match("^[%a_][%w_]*$")) and k or ("[" .. serial(k) .. "]")
                out[#out + 1] = ind2 .. kk .. " = " .. serial(v[k], ind2) .. ","
            end
        end
        out[#out + 1] = ind .. "}"
        return table.concat(out, "\n")
    end
    return "nil"
end
P.serial = serial

local function lerUm(caminho)
    local f = io.open(caminho, "r")
    if not f then return nil, false end
    local src = f:read("*a"); f:close()
    local chunk = load(src, "@" .. caminho, "t", {})
    if not chunk then return nil, true end
    local ok, t = pcall(chunk)
    if ok and type(t) == "table" then return t, true end
    return nil, true
end
-- Leitura com recuperacao: se o arquivo principal estiver vazio/cortado (queda no meio da gravacao), usa a copia .bak ou o .tmp.
function P.lerArquivoLua(caminho)
    local t, existe = lerUm(caminho)
    if t then return t end
    for _, ext in ipairs({ ".tmp", ".bak" }) do
        local r = lerUm(caminho .. ext)
        if r then
            if existe then P.log("ARQUIVO CORROMPIDO: " .. caminho .. " -> recuperado de " .. ext) end
            return r
        end
    end
    if existe then P.log("ARQUIVO ILEGIVEL e sem copia: " .. caminho) end
    return nil
end

-- Gravacao segura: escreve num .tmp completo, guarda a versao anterior em .bak (no maximo a cada 5 min) e so entao troca.
local bakEm = {}
function P.gravarArquivoLua(caminho, t)
    local tmp = caminho .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then return false end
    f:write("-- gerado pelo Palworld Extended\nreturn ", serial(t), "\n")
    f:close()
    if not lerUm(tmp) then return false end                      -- o .tmp precisa ler de volta, senao nao troca
    local agora = os.time()
    if not bakEm[caminho] or agora - bakEm[caminho] > 300 then
        local velho = lerUm(caminho)
        if velho then
            local fo = io.open(caminho, "r")
            if fo then
                local src = fo:read("*a"); fo:close()
                local fb = io.open(caminho .. ".bak", "w")
                if fb then fb:write(src); fb:close(); bakEm[caminho] = agora end
            end
        end
    end
    os.remove(caminho)
    if not os.rename(tmp, caminho) then
        local fo = io.open(tmp, "r")
        local fn = fo and io.open(caminho, "w")
        if fo and fn then fn:write(fo:read("*a")); fn:close() end
        if fo then fo:close() end
    end
    return true
end

-- versao anterior salvava na pasta do executavel do jogo (Win64): traz de la uma vez
for _, nome in ipairs({ "PWE_config.lua", "PWE_evolucao.lua" }) do
    local destino = P.MODS .. "/" .. nome
    local f = io.open(destino, "r")
    if f then f:close() else
        local velho = P.lerArquivoLua(nome)
        if velho then P.gravarArquivoLua(destino, velho); P.log("migrado " .. nome .. " para ue4ss/Mods") end
    end
end

local function aplicarCfg(t)
    if type(t) ~= "table" then return end
    for k, v in pairs(t) do
        -- chaves sem padrao aqui (mini-mapa, cerco, baus...) tambem voltam; com padrao, so se o tipo bater
        if P.cfg[k] == nil or type(P.cfg[k]) == type(v) then P.cfg[k] = v end
    end
    -- lista antiga (uma cor so) vira o grupo de prioridade 1
    if type(t.luzLista) == "table" and next(P.cfg.luzGrupos) == nil then
        for _, id in ipairs(t.luzLista) do P.cfg.luzGrupos[id] = 1 end
    end
    if type(t.escala) == "number" and t.escala > 1.3 and t.luzGrupos == nil then P.cfg.escala = 1.0 end
end
do
    local padrao = P.lerArquivoLua(P.CFG_FILE)              -- padroes do pacote (podem ser sobrescritos pela atualizacao)
    if padrao then aplicarCfg(padrao) end
    local pessoal = P.lerArquivoLua(P.SETTINGS_FILE)        -- escolhas do jogador: tem prioridade
    if pessoal then
        aplicarCfg(pessoal)
    else
        local f = io.open(P.SETTINGS_FILE, "r")
        local existe = f ~= nil
        if f then f:close() end
        if not existe and padrao then
            -- primeira vez com o arquivo do jogador: leva para ele a configuracao antiga (que morava no PWE_config.lua)
            if P.gravarArquivoLua(P.SETTINGS_FILE, padrao) then
                P.log("config: PWE_settings.lua criado a partir do PWE_config.lua (ajustes do jogador nao somem mais nas atualizacoes)")
            end
        end
    end
end
function P.salvarCfg() return P.gravarArquivoLua(P.SETTINGS_FILE, P.cfg) end

-- ------------------------------------------------------------------ dados gerados pelo launcher
do
    local ok, d = pcall(require, "dados")
    if ok and type(d) == "table" then P.D = d else P.D = {}; P.log("AVISO: Scripts/dados.lua nao carregou: " .. tostring(d)) end
    for _, k in ipairs({ "rank", "nome", "evo", "divinas", "custo", "legado", "dropexp", "armas", "olho", "pals" }) do P.D[k] = P.D[k] or {} end
end
do
    local ok, d = pcall(require, "dados_mundo")
    if ok and type(d) == "table" then P.M = d else P.M = nil; P.log("dados_mundo.lua ausente: nivel, mundo e cercos desligados") end
    if P.M and type(P.M.dropexp) == "table" and #P.M.dropexp > #P.D.dropexp then P.D.dropexp = P.M.dropexp end
end
function P.nomeDe(id) return P.D.nome[id] or id end
function P.rankDe(id) return P.D.rank[id] end
-- nome do pal em ingles (tira prefixos de chefe/raid: BOSS_, GYM_, RAID_ ...)
function P.nomePal(id)
    if type(id) ~= "string" then return "?" end
    if P.D.pals[id] then return P.D.pals[id] end
    local base = id:gsub("^%u+_", "")
    return P.D.pals[base] or id
end

-- controle e personagem do jogador (guardados enquanto continuam validos: FindFirstOf percorre muitos objetos)
local pcCache, pcTenta = nil, -100
local pcFalhas, pcGer = 0, 0
-- contexto de jogador (servidor multijogador): P.usarJogador({pc=,ip=,pawn=,uid=}) faz P.controle/P.jogadorIP/
-- P.containerJogador responderem por ESTE jogador; P.usarJogador(nil) volta ao comportamento normal (jogador local).
P.ctx = nil
function P.usarJogador(ctx) P.ctx = ctx end
-- uid estavel do jogador ("a-b-c-d" em hex): IndividualId.PlayerUId do pawn (ou PlayerState.PlayerUId)
function P.uidJogador(pc)
    pc = pc or P.controle()
    if not P.valid(pc) then return nil end
    local function guid(g)
        if g == nil then return nil end
        local a = P.num(P.safe(function() return g.A end))
        local b = P.num(P.safe(function() return g.B end))
        local c = P.num(P.safe(function() return g.C end))
        local d = P.num(P.safe(function() return g.D end))
        if not (a and b and c and d) then return nil end
        if a == 0 and b == 0 and c == 0 and d == 0 then return nil end
        return string.format("%x-%x-%x-%x", a, b, c, d)
    end
    local pawn = P.safe(function() return pc.Pawn end)
    local ip = P.valid(pawn) and P.safe(function() return pawn:GetCharacterParameterComponent().IndividualParameter end) or nil
    return guid(P.safe(function() return ip.IndividualId.PlayerUId end))
        or guid(P.safe(function() return ip.SaveParameter.OwnerPlayerUId end))
        or guid(P.safe(function() return pc.PlayerState.PlayerUId end))
        or guid(P.safe(function() return pc.PlayerState:GetPlayerUId() end))
end
-- contexto (pc, ip, pawn, uid) de um jogador ONLINE pelo uid (servidor multijogador): usado para entregar recompensas
-- a um jogador especifico (drops de chefe, pedidos de quest) via P.usarJogador. nil se o jogador nao esta online.
function P.contextoJogador(uid)
    if type(uid) ~= "string" or uid == "" then return nil end
    local pcs = P.safe(function() return FindAllOf("PalPlayerController") end)
    if type(pcs) ~= "table" then return nil end
    for _, pc in ipairs(pcs) do
        if P.valid(pc) and P.uidJogador(pc) == uid then
            local pawn = P.safe(function() return pc.Pawn end)
            local ip = P.valid(pawn) and P.safe(function() return pawn:GetCharacterParameterComponent().IndividualParameter end) or nil
            if P.valid(ip) then return { pc = pc, ip = ip, pawn = pawn, uid = uid } end
        end
    end
    return nil
end
function P.controle()
    if P.ctx and P.valid(P.ctx.pc) then return P.ctx.pc end
    if P.valid(pcCache) then return pcCache end
    if pcGer ~= P.geracao then pcGer, pcFalhas, pcTenta = P.geracao, 0, -100 end   -- troca de mapa: tenta ja
    -- sem controle (tela inicial / carga): a busca custa ~30-60 ms; espera 2 s e vai dobrando ate 8 s enquanto falha
    if P.agora() - pcTenta < math.min(8, 2 * (2 ^ math.min(pcFalhas, 2))) then return nil end
    pcTenta = P.agora()
    pcCache = P.safe(function() return FindFirstOf("PalPlayerController") end)
    if P.valid(pcCache) then pcFalhas = 0 else pcFalhas = pcFalhas + 1 end
    return pcCache
end
-- container de itens do jogador pelo id que o proprio inventario guarda (InventoryInfo.<campo>), achado uma vez:
-- campo = "EssentialContainerId" (itens-chave), "CommonContainerId", "PlayerEquipArmorContainerId"...
local contJog, contTenta, contLogou = {}, {}, false
local function guidTxt(g)
    local function n(c) return P.num(P.safe(function() return g[c] end)) or 0 end
    return string.format("%x-%x-%x-%x", n("A"), n("B"), n("C"), n("D"))
end
function P.containerJogador(campo, espera)
    local ck = ((P.ctx and P.ctx.uid) or "") .. "|" .. campo          -- cache separado por jogador (contexto)
    local c = contJog[ck]
    if P.valid(c) then return c end
    contJog[ck] = nil
    if P.agora() - (contTenta[ck] or -1000) < (espera or 30) then return nil end
    contTenta[ck] = P.agora()
    local pc = P.controle()
    local inv = P.valid(pc) and (P.safe(function() return pc.PlayerState.InventoryData end) or P.safe(function() return pc.PlayerState:GetInventoryData() end))
    if not P.valid(inv) then return nil end
    local alvo = P.safe(function() return guidTxt(inv.MyInventoryInfo[campo].ID) end)
        or P.safe(function() return guidTxt(inv.InventoryInfo[campo].ID) end)
    if not alvo or alvo == "0-0-0-0" then
        if not contLogou then
            contLogou = true
            local t = {}
            pcall(function()                                     -- propriedades do inventario (e campos das structs)
                local c = inv:GetClass()
                while c and c:IsValid() and c:GetFName():ToString() ~= "Object" do
                    c:ForEachProperty(function(p)
                        local nome, tipo = p:GetFName():ToString(), p:GetClass():GetFName():ToString()
                        local sub = {}
                        if tipo == "StructProperty" then
                            pcall(function() p:GetStruct():ForEachProperty(function(q) sub[#sub + 1] = q:GetFName():ToString() end) end)
                        end
                        t[#t + 1] = nome .. ":" .. tipo .. (#sub > 0 and ("{" .. table.concat(sub, ",") .. "}") or "")
                    end)
                    c = c:GetSuperStruct()
                end
            end)
            P.log("container do jogador: campo " .. campo .. " sem id; inventario tem: " .. table.concat(t, " | "))
        end
        return nil
    end
    for _, x in ipairs(P.safe(function() return FindAllOf("PalItemContainer") end) or {}) do
        if P.valid(x) and P.safe(function() return guidTxt(x.ID.ID) end) == alvo then
            contJog[ck] = x
            return x
        end
    end
end
-- parametros do JOGADOR local: o pawn do controle; montado, o pawn e o pal -> usa quem monta
function P.jogadorIP()
    if P.ctx and P.valid(P.ctx.ip) then return P.ctx.ip, P.ctx.pawn end
    local pc = P.controle()
    if not P.valid(pc) then return nil end
    local function ipDe(a)
        if not P.valid(a) then return nil end
        local ip = P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter end)
        if P.valid(ip) and P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return ip, a end
    end
    local ip, a = ipDe(P.safe(function() return pc.Pawn end))
    if ip then return ip, a end
    return ipDe(P.safe(function() return pc:GetRiderCharacter() end))
end
-- ------------------------------------------------------------------ identificacao do save
-- O progresso dos eventos (Torre, Last Gladiator) e por mundo. O nome da pasta do save e lido de uma
-- propriedade de texto do GameInstance / GameState (a primeira que for achada fica guardada).
local saveCaminho, saveValor, saveLido, saveAvisado = nil, nil, -100, false
P.aoNovoMundo_lista = P.aoNovoMundo_lista or {}
local SAVE_NOMES = { "SelectWorldSaveDirectoryName", "WorldSaveDirectoryName", "SaveDirectoryName", "WorldSaveName", "WorldGuid", "WorldName" }
local function texto(obj, campo)
    local v = P.safe(function() return obj[campo] end)
    if v == nil then return nil end
    local s = type(v) == "string" and v or P.safe(function() return v:ToString() end)
    if type(s) == "string" and #s > 0 and s ~= "None" then return s end
end
local function fontesSave()
    local _, a = P.jogadorIP()
    if not P.valid(a) then return nil end
    local w = P.safe(function() return a:GetWorld() end)
    if not P.valid(w) then return nil end
    return { gi = P.safe(function() return w.OwningGameInstance end), gs = P.safe(function() return w.GameState end) }
end
local function descobrirSave(F)
    for _, nm in ipairs(SAVE_NOMES) do
        for _, q in ipairs({ "gi", "gs" }) do
            if P.valid(F[q]) and texto(F[q], nm) then return { q, nm } end
        end
    end
    -- varre as propriedades de texto com "save"/"world"/"dir" no nome
    for _, q in ipairs({ "gi", "gs" }) do
        local o = F[q]
        if P.valid(o) then
            local achado = nil
            local c, prof = P.safe(function() return o:GetClass() end), 0
            while P.valid(c) and prof < 10 and not achado do
                pcall(function()
                    c:ForEachProperty(function(pr)
                        if achado then return end
                        local n = P.safe(function() return pr:GetFName():ToString() end) or ""
                        local nl = n:lower()
                        if nl:find("save") or nl:find("world") or nl:find("dir") then
                            local s = texto(o, n)
                            if s then
                                P.log("save: candidato " .. q .. "." .. n .. " = " .. s)
                                if not achado and (nl:find("save") or nl:find("dir")) then achado = { q, n } end
                            end
                        end
                    end)
                end)
                c = P.safe(function() return c:GetSuperStruct() end)
                prof = prof + 1
            end
            if achado then return achado end
        end
    end
end
function P.saveId()
    if P.agora() - saveLido < 1 then return saveValor end
    saveLido = P.agora()
    local F = fontesSave()
    if not F then saveValor = nil; return nil end
    if not saveCaminho then
        saveCaminho = descobrirSave(F)
        if saveCaminho then P.log("save: id lido de " .. saveCaminho[1] .. "." .. saveCaminho[2])
        elseif not saveAvisado then saveAvisado = true; P.log("save: nenhuma propriedade de nome do mundo achada - progresso unico") end
    end
    local s = saveCaminho and P.valid(F[saveCaminho[1]]) and texto(F[saveCaminho[1]], saveCaminho[2]) or "padrao"
    s = s:gsub("[^%w_%-]", "_"):sub(1, 64)
    if s ~= saveValor then P.log("save: mundo atual " .. s) end
    saveValor = s
    return s
end
P.aoNovoMundo(function() saveValor, saveLido = nil, -100 end)       -- o proximo mundo le o nome do save de novo
-- progresso por save: devolve uma tabela que sempre aponta para o progresso do mundo atual.
-- O arquivo antigo (unico, de antes) vai para o primeiro mundo carregado depois da atualizacao.
function P.progSave(base, normalizar)
    local atual, id = {}, nil
    normalizar(atual)
    local function arq(i) return P.MODS .. "/" .. base .. "_" .. i .. ".lua" end
    local function get()
        local s = P.saveId()
        if s and s ~= id then
            id = s
            local t = P.lerArquivoLua(arq(s))
            if not t then
                local velho = P.MODS .. "/" .. base .. ".lua"
                t = P.lerArquivoLua(velho)
                if t then
                    os.rename(velho, velho .. ".migrado")
                    P.gravarArquivoLua(arq(s), t)
                    P.log(base .. ": progresso antigo passado para o mundo " .. s)
                end
            end
            atual = t or {}
            normalizar(atual)
        end
        return atual
    end
    local prox = setmetatable({}, { __index = function(_, k) return get()[k] end, __newindex = function(_, k, v) get()[k] = v end })
    local function salvar()
        get()
        if id then P.gravarArquivoLua(arq(id), atual) end
    end
    return prox, salvar
end

function P.nivelJogador()
    local ip = P.jogadorIP()
    return ip and P.num(P.safe(function() return ip:GetLevel() end)) or nil
end

-- ------------------------------------------------------------------ pal invocado (o que esta fora da esfera)
local util = nil
function P.invocado()
    if not P.valid(util) then util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end) end
    local _, jogador = P.jogadorIP()                       -- sem FindFirstOf: varrer todos os objetos custa ~60 ms
    if not (P.valid(util) and P.valid(jogador)) then return nil end
    local holder = P.safe(function() return util:GetOtomoHolderComponent(jogador) end)
    if not P.valid(holder) then return nil end
    local h = P.safe(function() return holder:TryGetSpawnedOtomoHandle() end)
    if not P.valid(h) then return nil end
    local ip = P.safe(function() return h:TryGetIndividualParameter() end)
    if not P.valid(ip) then return nil end
    local especie = P.safe(function() return ip:GetCharacterID():ToString() end)
    if type(especie) ~= "string" then return nil end
    return { ip = ip, especie = especie }
end

function P.passivasDe(ip)
    local lista = {}
    local ps = P.safe(function() return ip.SaveParameter.PassiveSkillList end)
    if ps == nil then return lista, nil end
    local n = P.num(P.safe(function() return #ps end)) or 0
    for i = 1, math.min(n, 4) do
        local id = P.safe(function() return ps[i]:ToString() end)
        if type(id) == "string" and id ~= "" and id ~= "None" then lista[#lista + 1] = { slot = i, id = id } end
    end
    return lista, ps
end

-- ------------------------------------------------------------------ personagens que acabaram de carregar
-- luz.lua instala o gancho (PalNPC:OnCompletedInitParam) e chama P.npcNovo; quem quiser saber se inscreve aqui.
P.ouvintesNPC = {}
-- Vida do inimigo acompanha a vida maxima. As passivas/buffs entram na vida MAXIMA com atraso e a vida atual ficava parada (o chefe
-- nascia com 10% da barra). Vale para QUALQUER inimigo que nasce (chefes de torre, masmorra, cerco, raid, alfa, arena...): nos primeiros
-- minutos, toda vez que o maximo sobe e o inimigo NAO levou dano desde a leitura anterior, a vida e enchida. Dano real nunca e curado.
local vgKeys, vgN = {}, 0
function P.vigiarVidaGeral(ator)
    local k = P.safe(function() return ator:GetAddress() end)
    if k then
        -- o endereco de memoria e reaproveitado quando um chefe renasce (mesmo lugar): sozinho ele fazia o chefe novo ser tratado como
        -- "ja vigiado" e nascer com a barra baixa. O nome do ator e unico por spawn.
        local nome = P.safe(function() return ator:GetFName():ToString() end)
        if type(nome) == "string" then k = tostring(k) .. "/" .. nome end
    end
    if not k or vgKeys[k] then return end
    vgN = vgN + 1
    if vgN > 4000 then vgKeys, vgN = {}, 0 end
    vgKeys[k] = true
    local function ler()
        local cp = P.safe(function() return ator:GetCharacterParameterComponent() end)
        if not P.valid(cp) then return nil end
        local ip = P.safe(function() return cp.IndividualParameter end)
        if not P.valid(ip) or P.safe(function() return ip:IsDead() end) == true then return nil end
        if P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return nil end
        if P.num(P.safe(function() return ip:GetGroupType() end)) == 4 then return nil end          -- pals do jogador
        local mx = P.num(P.safe(function() return cp:GetMaxHP().Value end))
        local hp = P.num(P.safe(function() return ip:GetHP().Value end))
        if not (mx and hp and mx > 0) then return nil end
        return mx / 1000, hp / 1000, ip
    end
    local pmx, php = ler()          -- se o chefe ainda nao terminou de carregar, a primeira leitura que der certo vira a base
    -- o inimigo acabou de nascer: nenhum dano possivel ainda. Barra abaixo de 95% agora = efeito do mundo/escala ainda nao assentou: enche ja.
    if pmx and php and (php / pmx) < 0.95 then
        local _, _, ip0 = ler()
        if P.valid(ip0) then pcall(function() ip0:FullRecoveryHP() end) end
    end
    for _, ms in ipairs({ 40, 90, 150, 200, 350, 500, 800, 1200, 1500, 2000, 2500, 3000, 4000, 5000, 6000, 8000, 10000, 13000, 18000, 25000, 35000, 50000, 70000, 100000, 150000, 220000, 300000, 450000, 600000 }) do
        ExecuteInGameThreadWithDelay(ms, function()
            if not P.valid(ator) then return end
            local mx, hp, ip = ler()
            if not mx then return end
            if not pmx then pmx, php = mx, hp end
            local semDano = hp >= php - 0.5                                   -- a vida atual nao caiu desde a leitura anterior
            local subiu = mx > pmx + 0.5
            local presa = ms <= 8000 and (hp / mx) < 0.95 and semDano          -- nasceu com a barra baixa e parada (maximo ja subiu antes da 1a leitura)
            if (subiu and semDano and (hp / mx) < 0.995) or presa then
                if P.valid(ip) then pcall(function() ip:FullRecoveryHP() end) end
                P.vgLog = (P.vgLog or 0) + 1
                if P.vgLog <= 20 then P.log(string.format("vida: maximo %.0f -> %.0f (vida %.0f) apos %.1f s: barra enchida", pmx, mx, hp, ms / 1000)) end
            end
            pmx, php = mx, hp
        end)
    end
end


-- ------------------------------------------------------------------ vida do jogador ao entrar no mundo
-- Os bonus (Despertar, estatuas, passivas...) entram na vida MAXIMA do jogador com atraso depois do carregamento e a vida atual ficava
-- parada (entrava no mundo com menos de 50%). Nos primeiros 150 s do mundo: enche ao entrar e a cada aumento do maximo, desde que
-- o jogador nao tenha levado dano na janela. Nao vale dentro de masmorra (Z < -30000).
local vj = { ger = -1, fim = true }
local function lerJogador()
    local ip, ator = P.jogadorIP()
    if not (ip and P.valid(ator)) then return nil end
    if P.safe(function() return ip:IsDead() end) == true then return nil end
    local cp = P.safe(function() return ator:GetCharacterParameterComponent() end)
    if not P.valid(cp) then return nil end
    local mx = P.num(P.safe(function() return cp:GetMaxHP().Value end))
    local hp = P.num(P.safe(function() return ip:GetHP().Value end))
    if not (mx and hp and mx > 0) then return nil end
    return mx / 1000, hp / 1000, ip, ator
end
local function encherJogador(ip, motivo, mx, hp)
    pcall(function() ip:FullRecoveryHP() end)
    vj.n = (vj.n or 0) + 1
    if vj.n <= 8 then P.log(string.format("vida do jogador: %s (maximo %.0f, vida %.0f) -> barra enchida", motivo, mx, hp)) end
end
function P.vidaEntradaTick()
    if vj.ger == P.geracao and vj.fim then return end
    local agora = P.agora()
    if vj.prox and vj.ger == P.geracao and agora < vj.prox then return end
    local mx, hp, ip, ator = lerJogador()
    if not mx then return end
    if vj.ger ~= P.geracao then
        vj = { ger = P.geracao, t0 = agora, fim = false, dano = false, final = false }
        local z = P.num(P.safe(function() return ator:K2_GetActorLocation().Z end))
        if z and z < -30000 then vj.fim = true; return end
        vj.mx, vj.hp = mx, hp
        if hp / mx < 0.995 then encherJogador(ip, "entrada no mundo", mx, hp) end
        vj.prox = agora + 0.5
        return
    end
    vj.prox = agora + 0.5
    if agora - vj.t0 > 150 then vj.fim = true; return end
    if hp < vj.hp - 0.5 and mx <= vj.mx + 0.5 then vj.dano = true end
    if not vj.dano then
        if mx > vj.mx + 0.5 and hp < mx * 0.995 and hp >= vj.hp - 0.5 then
            encherJogador(ip, string.format("maximo subiu %.0f -> %.0f", vj.mx, mx), mx, hp)
        elseif not vj.final and agora - vj.t0 >= 20 then
            vj.final = true
            if hp < mx * 0.995 then encherJogador(ip, "bonus assentados (20 s)", mx, hp) end
        end
    end
    mx, hp = lerJogador()
    if mx then vj.mx, vj.hp = mx, hp end
end

function P.npcNovo(ator)
    pcall(P.vigiarVidaGeral, ator)
    for _, f in ipairs(P.ouvintesNPC) do pcall(f, ator) end
end
-- ------------------------------------------------------------------ modulos
-- "armas" (status das armas God em tempo de jogo) foi tirado: o PalSchema ja grava exatamente os mesmos valores nos
-- itens, e reescrever os dados estaticos dos itens com o jogo rodando causava engasgos a cada poucos segundos.
local MODULOS = { "hud", "conquerer", "carga", "ui", "elixir", "pontos", "luz", "olho", "nivel", "mundo", "maestrias", "cerco", "coletor", "masmorra", "qol", "estatuas", "almas", "boneco", "acordar", "despertar", "torre", "gladiador", "dificuldade", "bases", "tempo", "estatuas_loja", "alfas", "minimapa", "baus_abrir", "skills_god", "lote", "graus", "controle", "visual_armaduras", "velocidades", "maestrias_gat", "questnet", "quests", "maestria_lab", "maestrias_prod", "ranch_texto", "item_texto", "brilhantes", "sorteio_log", "mesa_limpar", "skin_asa", "busca", "asas", "reviver", "boss_skin", "skins_drop", "penteados", "webbridge", "servcmd" }
-- ExecuteWithDelay roda o callback numa thread SEPARADA do jogo, mexendo no mesmo estado Lua que a thread do jogo usa ao mesmo tempo
-- (o Lua nao e seguro para isso: corrompe memoria e derruba o UE4SS em pontos aleatorios). Tudo passa a rodar na thread do jogo.
if type(ExecuteInGameThreadWithDelay) == "function" and type(ExecuteWithDelay) == "function" then
    P.ExecuteWithDelayOriginal = ExecuteWithDelay
    ExecuteWithDelay = function(ms, f, ...)
        local args = table.pack(...)
        return ExecuteInGameThreadWithDelay(ms, function()
            local t0 = os.clock()
            local r = table.pack(pcall(f, table.unpack(args, 1, args.n)))
            local dt = (os.clock() - t0) * 1000
            P.extAcc = (P.extAcc or 0) + dt
            if dt > (P.extTopMs or 0) then
                local okI, info = pcall(debug.getinfo, f, "Sl")
                P.extTopMs = dt
                P.extTopN = (okI and info) and (tostring(info.short_src or "?") .. ":" .. tostring(info.currentline or 0)) or "?"
            end
            if not r[1] then P.log("callback adiado: erro " .. tostring(r[2])); return end
            return table.unpack(r, 2, r.n)
        end)
    end
    P.log("thread: ExecuteWithDelay agora roda na thread do jogo")
end
for _, m in ipairs(MODULOS) do
    local ok, e = pcall(require, m)
    if not ok then P.log("ERRO ao carregar " .. m .. ".lua: " .. tostring(e)) end
end

-- ------------------------------------------------------------------ fatiador de tarefas pesadas
-- Varreduras pesadas (DataTables enormes, leitura/escrita de FText) travavam o thread do jogo por segundos logo depois de
-- entrar no mundo. P.fatiar roda o trabalho em FATIAS: cada chamada de passo(est, orcMs) gasta no maximo orcMs de tempo e a
-- proxima fatia so roda gapMs depois. passo devolve nil/false (continua), true (terminou) ou "erro" (terminou sem sucesso).
P._fatiasAtivas = P._fatiasAtivas or {}
function P.fatiar(nome, passo, opts)
    opts = opts or {}
    if P._fatiasAtivas[nome] then return false end
    P._fatiasAtivas[nome] = true
    local orcMs = opts.orcMs or 6
    local gapMs = opts.gapMs or 220
    local limiteMs = opts.limiteMs or 600000
    local est = {}
    local t0 = os.clock()
    local n, total, maior = 0, 0, 0
    local function encerrar()
        P._fatiasAtivas[nome] = nil
    end
    local function tick()
        ExecuteInGameThread(function()
            local a = os.clock()
            local ok, fim = pcall(passo, est, orcMs)
            local d = (os.clock() - a) * 1000
            n = n + 1; total = total + d; if d > maior then maior = d end
            if not ok then
                P.log(string.format("fatia %s: ERRO na fatia %d: %s", nome, n, tostring(fim)))
                encerrar(); if opts.erro then opts.erro() end
                return
            end
            if fim == "erro" then
                P.log(string.format("fatia %s: terminou sem sucesso (%d fatias, %.0f ms, maior %.1f ms)", nome, n, total, maior))
                encerrar(); if opts.erro then opts.erro() end
                return
            end
            if fim then
                -- opts.quiet: tarefas que rodam periodicamente sem nada a fazer (1 fatia, ~0 ms) nao poluem o log
                if not (opts.quiet and n == 1 and total < 2) then
                    P.log(string.format("fatia %s: fim em %d fatias, %.0f ms somados, maior fatia %.1f ms", nome, n, total, maior))
                end
                encerrar(); if opts.fim then opts.fim() end
                return
            end
            if (os.clock() - t0) * 1000 > limiteMs then
                P.log(string.format("fatia %s: limite de tempo (%d fatias, %.0f ms)", nome, n, total))
                encerrar(); if opts.erro then opts.erro() end
                return
            end
            ExecuteWithDelay(gapMs, tick)
        end)
    end
    ExecuteWithDelay(opts.delayMs or 0, tick)
    return true
end

-- percorre as linhas de uma DataTable em fatias (orcMs por fatia): chama fn(nome, row) para cada linha ainda nao vista.
-- Devolve false se a fatia acabou antes de terminar (a proxima continua de onde parou) ou true quando terminou.
-- O tempo gasto pulando as linhas ja vistas (ForEachRow sempre recomeca da primeira) NAO conta no orcamento: senao, em
-- tabelas grandes, o proprio pulo ja estourava o orcamento e nenhuma linha nova era processada (tarefa travava para sempre).
-- A primeira linha nova de cada fatia sempre roda, entao ha progresso garantido.
function P.varrerFatia(est, chave, dt, orcMs, fn)
    local s = est[chave]
    if not s then s = { pos = 0, feito = false }; est[chave] = s end
    if s.feito then return true end
    if not P.valid(dt) then s.feito = true; return true end
    local idx, parou, t0 = 0, false, nil
    pcall(function()
        dt:ForEachRow(function(nm, row)
            idx = idx + 1
            if idx <= s.pos then return end
            if parou then return end
            if t0 and (os.clock() - t0) * 1000 > orcMs then parou = true; return end
            if not t0 then t0 = os.clock() end
            s.pos = idx
            fn(nm, row)
        end)
    end)
    if parou then return false end
    s.feito = true
    return true
end

-- ------------------------------------------------------------------ janela (F10) e mouse
P.menu = { aberto = false }
RegisterKeyBind(Key.F10, function()
    if P.overlayAtivo and P.overlayAtivo() then return end
    if not P.ui then return end
    if P.menu.aberto then P.ui.fechar()
    else
        if P.i18n then pcall(P.i18n.revisar, "f10", true) end      -- confere o idioma do jogo antes de montar a janela
        P.ui.abrir()
    end
end)
if Key.ESCAPE then
    RegisterKeyBind(Key.ESCAPE, function()
        if P.menu.aberto and P.ui and P.ui.escFechar then pcall(P.ui.escFechar) end
    end)
end
RegisterKeyBind(Key.LEFT_MOUSE_BUTTON, function()
    if P.menu.aberto and P.ui then P.ui.clicar(P.mouse.x, P.mouse.y); if P.ui.mouseLivre then P.ui.mouseLivre() end end
end)
-- setas esquerda/direita trocam de pagina na lista de passivas
RegisterKeyBind(Key.LEFT_ARROW, function()
    if P.menu.aberto and P.ui and P.ui.aba == 2 then P.ui.pagina = math.max(1, P.ui.pagina - 1); P.ui.montar() end
end)
RegisterKeyBind(Key.RIGHT_ARROW, function()
    if P.menu.aberto and P.ui and P.ui.aba == 2 then P.ui.pagina = P.ui.pagina + 1; P.ui.montar() end
end)
RegisterKeyBind(Key.F8, function()
    if P.mercyAlternar then P.mercyAlternar() end
end)
-- atalhos antigos do PalUsoRapido continuam valendo
RegisterKeyBind(Key.U, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    P.cfg.elixir = (P.cfg.elixir == 10) and 0 or 10; P.salvarCfg()
    P.aviso(P.TF("Quick use: %s", P.cfg.elixir == 0 and P.T("off") or "x10"), 3,false,{kind="settings",phase="result"})
    if P.menu.aberto then P.ui.montar() end
end)
RegisterKeyBind(Key.I, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    P.cfg.elixir = (P.cfg.elixir == 100) and 0 or 100; P.salvarCfg()
    P.aviso(P.TF("Quick use: %s", P.cfg.elixir == 0 and P.T("off") or "x100"), 3,false,{kind="settings",phase="result"})
    if P.menu.aberto then P.ui.montar() end
end)

-- ------------------------------------------------------------------ relogio (4 batidas por segundo, NA THREAD DO JOGO)
-- LoopInGameThreadWithDelay roda na thread do jogo e se rearma sozinho (sem acumular referencias como o
-- ExecuteWithDelay em cadeia, e sem o travamento ao recarregar o mundo que a thread de servico causa).
-- Cada modulo faz pouco por batida; buscas pesadas (FindAllOf) sao raras e espacadas.
local TICK = 250
local batida, aquecer = 0, 12          -- 3 s de folga depois de carregar
local resetPend = false
P.pausa = false          -- (reservado; o atalho Ctrl+R que ativava isso foi removido: o proprio atalho derrubava o jogo no reload)
local PERF = { t = {}, ult = os.clock() }
-- Orcamento por batida: se os modulos ja gastaram mais que isto nesta batida, os que faltam esperam a proxima (as operacoes
-- pesadas logo apos carregar o mundo deixam de se empilhar no mesmo frame). Nenhum modulo e pulado mais de 4 batidas seguidas.
local ORCAMENTO_MS = 60
-- medicao de coisas que rodam FORA do relogio (desenho por frame, laco do controle...): P.perfAdd(nome, ms) entra no "PERF 30s"
function P.perfAdd(n, dt)
    if n ~= "mapa.icones" then P.modAcc = (P.modAcc or 0) + dt; if dt > (P.modTopMs or 0) then P.modTopMs, P.modTopN = dt, n end end   -- mapa.icones e contagem, nao ms
    local r = PERF.t[n]; if not r then r = { tot = 0, max = 0, n = 0 }; PERF.t[n] = r end
    r.tot = r.tot + dt; r.n = r.n + 1; if dt > r.max then r.max = dt end
end
local puladas = setmetatable({}, { __mode = "k" })
local function perfRelatorio()
    if os.clock() - PERF.ult < 30 then return end
    PERF.ult = os.clock()
    local l = {}
    for n, r in pairs(PERF.t) do l[#l + 1] = { n = n, r = r } end
    table.sort(l, function(a, b) return a.r.tot > b.r.tot end)
    local out = {}
    for i = 1, math.min(8, #l) do
        local x = l[i]; out[#out + 1] = string.format("%s tot=%.0fms max=%.1fms med=%.2fms", x.n, x.r.tot, x.r.max, x.r.tot / math.max(1, x.r.n))
    end
    P.log("PERF 30s: " .. table.concat(out, " | "))
    PERF.t = {}
end
-- ------------------------------------------------------------------ monitor de travadas (diagnostico leve)
-- O desenho do HUD chama P.hitchFrame a cada frame. Se o intervalo entre dois frames passa de 100 ms, anota o contexto em
-- diag_travadas.txt (pasta do mod): quanto do intervalo foi trabalho do mod e qual rotina foi a maior, memoria do Lua (queda grande =
-- coleta de lixo), segundos desde o ultimo salvamento, velocidade do personagem e se o menu do mod estava aberto. So grava quando ha travada.
local H = { ult = nil, heap = collectgarbage("count"), frames = 0, soma = 0, n100 = 0, n250 = 0, max = 0, doMod = 0, gcs = 0, jan = os.clock(), linhas = 0, cab = false, ultLinha = 0 }
P.modAcc, P.modTopMs, P.modTopN = 0, 0, nil
local function hitchLinha(txt)
    if H.linhas >= 500 then return end
    H.linhas = H.linhas + 1
    pcall(function()
        if not H.cab then
            H.cab = true
            local o = io.open(P.ROOT .. "/diag_travadas.txt", "r")
            if o then local txtOld = o:read("a"); o:close(); local g = io.open(P.ROOT .. "/diag_travadas_anterior.txt", "w"); if g then g:write(txtOld); g:close() end end
            local w = io.open(P.ROOT .. "/diag_travadas.txt", "w")
            if w then w:write(string.format("sessao %s | versao %s | linha = frame com mais de 50 ms\n", os.date("%Y-%m-%d %H:%M:%S"), tostring(P.VERSAO))); w:close() end
        end
        local f = io.open(P.ROOT .. "/diag_travadas.txt", "a")
        if f then f:write(os.date("%H:%M:%S "), txt, "\n"); f:close() end
    end)
end
function P.hitchFrame(t)
    local ult = H.ult; H.ult = t
    local heap = collectgarbage("count")
    local dHeap = heap - H.heap; H.heap = heap
    local modMs, topMs, topN = P.modAcc or 0, P.modTopMs or 0, P.modTopN
    local extMs, extTopMs, extTopN = P.extAcc or 0, P.extTopMs or 0, P.extTopN
    P.modAcc, P.modTopMs, P.modTopN = 0, 0, nil
    P.extAcc, P.extTopMs, P.extTopN = 0, 0, nil
    if not ult then return end
    local gap = (t - ult) * 1000
    if gap > 5000 or gap < 0 then return end              -- tela de carregamento / pausa: nao e travada
    H.frames = H.frames + 1; H.soma = H.soma + gap
    if dHeap < -20000 then H.gcs = H.gcs + 1 end
    -- marcador de mudanca de velocidade (comecar/parar de correr, pousar...): pior frame e trabalho do mod em 0,6 s ao redor
    local jn = H.jn
    if jn then
        if gap > jn.gap then jn.gap = gap end
        jn.mod = jn.mod + modMs
        if topMs > jn.topMs then jn.topMs, jn.topN = topMs, topN or "-" end
        if t >= jn.fim then
            H.jn = nil
            hitchLinha(string.format("VELOCIDADE %s -> %s: pior frame %.0f ms em 0,6 s | mod %.1f ms (maior %s %.1f) | ganchos: %s", jn.de, jn.para, jn.gap, jn.mod, tostring(jn.topN), jn.topMs, P.hookDelta(jn.snap)))
        end
    end
    if t - (H.velT or 0) >= 0.1 then
        H.velT = t
        local v
        pcall(function()
            local pc = P.controle()
            local pawn = P.valid(pc) and pc.Pawn
            if P.valid(pawn) then local vv = pawn:GetVelocity(); v = math.sqrt(vv.X * vv.X + vv.Y * vv.Y) end
        end)
        if v then
            if H.velV and not H.jn and math.abs(v - H.velV) >= 150 then
                H.jn = { de = string.format("%.0f", H.velV), para = string.format("%.0f", v), fim = t + 0.6, gap = gap, mod = modMs, topMs = topMs, topN = topN or "-", snap = P.hookSnap() }
            end
            H.velV = v
        end
    end
    if gap >= 50 then
        H.n100 = H.n100 + 1; if gap >= 150 then H.n250 = H.n250 + 1 end
        if gap > H.max then H.max = gap end
        if modMs + extMs >= gap * 0.5 then H.doMod = H.doMod + 1 end
        if (t - H.ultLinha) > 0.3 then
            H.ultLinha = t
            local vel = "?"
            pcall(function()
                local pc = P.controle()
                local pawn = P.valid(pc) and pc.Pawn
                if P.valid(pawn) then
                    local v = pawn:GetVelocity()
                    vel = string.format("%.0f", math.sqrt(v.X * v.X + v.Y * v.Y))
                end
            end)
            hitchLinha(string.format("frame %.0f ms | mod %.1f ms (maior %s %.1f) | ext %.0f ms (maior %s %.1f) | lua %.0f MB (%+.1f MB%s) | desde save %s s | vel %s | menu %s | mundo %s s",
                gap, modMs, tostring(topN or "-"), topMs, extMs, tostring(extTopN or "-"), extTopMs, heap / 1024, dHeap / 1024, dHeap < -20000 and ", GC" or "",
                P.saveEm and string.format("%.0f", t - P.saveEm) or "-", vel, (P.menu and P.menu.aberto) and "aberto" or "fechado",
                P.mundoDesde and string.format("%.0f", (P.t or 0) - P.mundoDesde) or "?"))
        end
    end
    if t - H.jan >= 60 then
        if H.n100 > 0 then
            P.log(string.format("TRAVADAS 60s: %d frames, medio %.1f ms; %d acima de 50 ms (%d acima de 150), maior %.0f ms; %d com o mod gastando >= metade; %d coletas de lixo do Lua",
                H.frames, H.soma / math.max(1, H.frames), H.n100, H.n250, H.max, H.doMod, H.gcs))
        end
        H.frames, H.soma, H.n100, H.n250, H.max, H.doMod, H.gcs, H.jan = 0, 0, 0, 0, 0, 0, 0, t
    end
end
local function relogio()
    if P.pausa then return end
    if P.carregando then return end                        -- trocando de mapa: nada roda
    if aquecer > 0 then aquecer = aquecer - 1; return end
    if resetPend then
        resetPend = false
        local n = 0
        for _, fn in ipairs(P.aoNovoMundo_lista) do
            local ok, e = pcall(fn)
            if ok then n = n + 1 else P.log("reset do mundo: " .. tostring(e)) end
        end
        P.log("mundo: estado do mundo anterior descartado (" .. n .. " modulos)")
        return
    end
    batida = batida + 1
    P.t = P.t + TICK / 1000
    P.noLaco = true
    if P.ui and P.ui.sampleOverlay then pcall(P.ui.sampleOverlay) end
    local gastoBatida = 0
    local function chama(f, ...)
        if not f then return end
        if gastoBatida > ORCAMENTO_MS and (puladas[f] or 0) < 4 then puladas[f] = (puladas[f] or 0) + 1; return end
        puladas[f] = 0
        local t0 = os.clock()
        local ok, e = pcall(f, ...)
        if not ok then P.log("relogio: " .. tostring(e)) end
        local dt = (os.clock() - t0) * 1000
        gastoBatida = gastoBatida + dt
        if not PERF.nomes then
            PERF.nomes = {}
            for k, v in pairs(P) do if type(v) == "function" and k:match("Tick$") then PERF.nomes[v] = k end end
            if P.mapa and P.mapa.tick then PERF.nomes[P.mapa.tick] = "mapa.tick" end
            if P.ui and P.ui.montar then PERF.nomes[P.ui.montar] = "ui.montar" end
        end
        local n = PERF.nomes[f] or "?"
        P.modAcc = (P.modAcc or 0) + dt; if dt > (P.modTopMs or 0) then P.modTopMs, P.modTopN = dt, n end
        if dt > 30 then P.log(string.format("PERF pico: %s %.0f ms", n, dt)) end
        local r = PERF.t[n]; if not r then r = { tot = 0, max = 0, n = 0 }; PERF.t[n] = r end
        r.tot = r.tot + dt; r.n = r.n + 1; if dt > r.max then r.max = dt end
    end
    if batida % 2 == 0 then
        local meia = batida // 2                             -- batidas de 0,5 s (como antes)
        chama(P.hudTick)
        chama(P.luzTick, meia)
        if P.menu.aberto and P.ui and meia % 2 == 0 then chama(P.ui.montar) end
    end
    if P.i18nTick then chama(P.i18nTick, batida) end
    chama(P.olhoTick)
    chama(P.mundoTick, batida)
    chama(P.nivelTick, batida)
    chama(P.cercoTick, batida)
    if P.coletorTick then chama(P.coletorTick, batida) end
    chama(P.masmorraTick)
    chama(P.estatuasTick)
    chama(P.almasTick)
    chama(P.torreTick)
    chama(P.gladTick)
    chama(P.despertarTick)
    chama(P.basesTick)
    chama(P.estatuasLojaTick)
    chama(P.alfasTick)
    chama(P.vidaEntradaTick)
    chama(P.brilhantesTick)
    chama(P.sorteioTick)
    if P.questsTick then chama(P.questsTick, batida) end
    if P.servcmdTick then chama(P.servcmdTick, batida) end
    if P.maestriaTick then chama(P.maestriaTick, batida) end
    if P.conquererTick then chama(P.conquererTick) end
    if P.cargaTick then chama(P.cargaTick) end
    if P.skillsGodTick then chama(P.skillsGodTick) end
    if P.loteTick then chama(P.loteTick) end
    if P.loteExecTick then chama(P.loteExecTick) end
    if P.revTick then chama(P.revTick) end
    if P.grausTick then chama(P.grausTick) end
    if P.velocidadesTick then chama(P.velocidadesTick) end
    if P.skinBossTick then chama(P.skinBossTick) end
    if P.mapa then chama(P.mapa.tick) end
    P.noLaco = false
    perfRelatorio()
end
-- troca de mapa (menu inicial <-> save): para tudo, invalida os objetos guardados e espera o mundo novo assentar
local function trocaMapa(fase)
    P.geracao = P.geracao + 1
    if fase == "antes" then
        P.carregando = true
    else
        P.carregando = false
        aquecer = 20                                       -- 5 s de folga no mundo novo
        P.mundoDesde = P.t                                 -- o menu do mod so abre depois de ~25 s de jogo (ver U.abrir)
    end
    for _, t in ipairs(P.tabelasMundo) do
        for k in pairs(t) do t[k] = nil end
    end
    P.rastro = 0                                           -- (60 = registra no log os primeiros modulos do mundo novo)
    if P.i18n then P.i18n.sondaN = 0 end                   -- mundo novo: a conferencia do idioma pelo texto do jogo volta a valer
    if fase ~= "antes" then resetPend = true end
    P.log("mapa: troca (" .. fase .. "), geracao " .. P.geracao .. ", " .. #P.tabelasMundo .. " tabelas limpas")
    if P.menu and P.menu.aberto and P.ui and P.ui.fechar then pcall(P.ui.fechar) end
end
if type(RegisterLoadMapPreHook) == "function" then pcall(RegisterLoadMapPreHook, function() trocaMapa("antes") end) end
if type(RegisterLoadMapPostHook) == "function" then pcall(RegisterLoadMapPostHook, function() trocaMapa("depois") end) end
local modo = "?"
if type(LoopInGameThreadWithDelay) == "function" and pcall(LoopInGameThreadWithDelay, TICK, relogio) then
    P.overlayGameClock = true
    modo = "thread do jogo"
else
    LoopAsync(TICK, function() pcall(relogio); return false end)
    modo = "thread de servico (LoopInGameThreadWithDelay indisponivel)"
end
P.log("relogio: " .. modo .. ", " .. TICK .. " ms")

P.log(string.format("carregado (versao %s). F10 abre o menu. dados: %d passivas, %d evolucoes",
    P.VERSAO, (function() local n = 0; for _ in pairs(P.D.rank) do n = n + 1 end; return n end)(),
    (function() local n = 0; for _ in pairs(P.D.evo) do n = n + 1 end; return n end)()))
