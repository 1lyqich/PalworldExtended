-- servcmd.lua: canal de comandos do cliente para o servidor dedicado (e estado do cerco do servidor de volta para o cliente).
-- O servidor (PalServer) nao tem o overlay: o webbridge so roda no cliente. Aqui o cliente grava as acoes que precisam
-- rodar no processo autoritativo (tempo, cerco, mercy, cfg, nivel do coletor) em <servidor>/bridge/srvcmd.txt e o servidor
-- le esse arquivo no proprio relogio. O servidor publica bridge/srv_alive.txt (batida) e bridge/srv_state.txt (estado do cerco).
-- Funciona quando o servidor esta na MESMA maquina do cliente (pasta PalServer ao lado de Palworld). Em cliente remoto
-- nada e enviado e tudo continua como antes (local). Config opcional: P.cfg.servidorMods = "caminho da pasta do mod no servidor".
local P = PWE
if type(P) ~= "table" then return end
local SC = {}
P.servcmd = SC

local function ler(caminho)
    if not caminho then return nil end
    local f = io.open(caminho, "r")
    if not f then return nil end
    local ok, s = pcall(f.read, f, "*a")
    f:close()
    return ok and s or nil
end
local function gravar(caminho, s)
    if not caminho then return false end
    local f = io.open(caminho, "w")
    if not f then return false end
    local ok = pcall(f.write, f, s)
    f:close()
    return ok
end
local function anexar(caminho, s)
    if not caminho then return false end
    local f = io.open(caminho, "a")
    if not f then return false end
    local ok = pcall(f.write, f, s)
    f:close()
    return ok
end

-- este processo e o servidor dedicado? (a pasta do mod fica em .../PalServer/...)
-- dedicado = a pasta e do PalServer (processo PalServer de verdade); ehServidor tambem aceita cfg.souServidor (host/single
-- forcado a se comportar como servidor: nesse caso os ganchos de cliente rodam no proprio processo e contam localmente)
SC.dedicado = (type(P.ROOT) == "string" and P.ROOT:find("[/\\]PalServer[/\\]", 1) ~= nil)
SC.ehServidor = SC.dedicado or P.cfg.souServidor == true

-- pasta do mod no servidor: no servidor e a propria; no cliente e a mesma trocando Palworld -> PalServer
local raizSrv = nil
if SC.ehServidor then
    raizSrv = P.ROOT
elseif type(P.ROOT) == "string" then
    local trocada, n = P.ROOT:gsub("([/\\])[Pp]al[Ww]orld([/\\])", "%1PalServer%2", 1)
    if n > 0 then raizSrv = trocada end
end
if type(P.cfg.servidorMods) == "string" and P.cfg.servidorMods ~= "" then raizSrv = P.cfg.servidorMods end
SC.raizSrv = raizSrv

local BR = raizSrv and (raizSrv .. "/bridge/") or nil
SC.bridge = BR                      -- pasta bridge do servidor (no servidor = a propria; no cliente = a do PalServer na mesma maquina)
local CMD_SRV = BR and (BR .. "srvcmd.txt") or nil
local ALIVE = BR and (BR .. "srv_alive.txt") or nil
local ESTADO = BR and (BR .. "srv_state.txt") or nil

-- chaves de configuracao que tambem valem no servidor (as demais sao so do cliente: tela, mapa, idioma...)
SC.cfgServidor = { mundo = true, cerco = true, coletor = true, mercy = true, qol_viagem = true, qol_base = true, mimog = true,
    olho = true, drops_chefe = true, almaPasso = true, almaLiga = true, elixir = true, evolucao = true, evoVel = true, repetir = true }

-- quem pode mudar o servidor (cfg, mercy, tempo, cerco): escrita direta no srvcmd.txt (mesma maquina -> origem nil) ou
-- uid permitido em cfg.donoUid (string) / cfg.donos (lista). Linhas que chegam pela ponte (PWEnetSrv) vem com
-- "from=<uid>": amigos sem permissao sao recusados e o log do servidor registra quem tentou.
function SC.ehDono(origem)
    if origem == nil or origem == "" then return true end
    if origem == "!" then return false end
    local d = P.cfg and P.cfg.donoUid
    if type(d) == "string" and d ~= "" and d == origem then return true end
    local lista = P.cfg and P.cfg.donos
    if type(lista) == "table" then for _, u in ipairs(lista) do if u == origem then return true end end end
    return false
end
-- Parametros do MUNDO/SERVIDOR: so o dono (host) muda. Os demais jogadores (amigos no servidor dedicado) nao podem
-- alterar (a UI mostra "so o host" e o servidor tambem recusa cfg/mercy/tempo/cerco de uid remoto).
SC.soDonoChaves = { cerco = true, qol_base = true, coletor = true, mundo = true, mercy = true, drops_chefe = true }
-- Este cliente pode mudar o servidor? Sim em single-player/host local, para o cliente na MESMA maquina do servidor
-- (canal direto srvcmd.txt) e para uid autorizado em cfg.donoUid/cfg.donos. Cliente remoto sem permissao -> false.
function SC.souDono()
    if SC.ehServidor then return true end
    if SC.clienteRemoto and SC.clienteRemoto() ~= true then return true end
    if CMD_SRV and SC.servidorVivo() then return true end
    local uid = P.uidJogador and P.uidJogador() or nil
    return uid ~= nil and SC.ehDono(uid)
end

-- o servidor esta rodando agora? (batida em srv_alive.txt, escrita por ele a cada 1 s)
local vivoCache, vivoT = false, -100
function SC.servidorVivo()
    if SC.ehServidor then return true end
    if not ALIVE then return false end
    local agora = os.time()
    if agora - vivoT < 1 then return vivoCache end
    vivoT = agora
    local ts = tonumber(ler(ALIVE) or "")
    vivoCache = (ts ~= nil and (agora - ts) <= 6)
    return vivoCache
end

-- envia um comando para o servidor (linha "<hora> <comando>"). Devolve true se foi gravado.
-- 1) servidor na MESMA maquina: anexa direto em <PalServer>/bridge/srvcmd.txt
-- 2) cliente REMOTO (amigo): grava em bridge/netout.txt; o PalboxUI.dll leva por TCP ate o PWEnetSrv.exe, que anexa a
--    linha com o horario em srvcmd.txt do servidor (o servidor le o mesmo formato) -> comandos do menu funcionam para amigos
function SC.enviar(cmd)
    if SC.ehServidor then return false end
    if type(cmd) ~= "string" or cmd == "" then return false end
    cmd = cmd:gsub("[\r\n]", " ")
    if CMD_SRV and SC.servidorVivo() then
        return anexar(CMD_SRV, string.format("%d %s\n", os.time(), cmd))
    end
    local b = P.ROOT and (P.ROOT .. "/bridge/") or nil
    if b and ler(b .. "net.txt") then
        return anexar(b .. "netout.txt", cmd .. "\n")
    end
    return false
end

-- este processo e autoritativo para o mundo? (servidor dedicado, host ou single-player: true; cliente de servidor: false; sem resposta: nil)
-- usa o GameMode do mundo: no cliente remoto ele nao existe; no servidor/host/single-player existe.
local autCache, autGer, autT = nil, -1, -100
function SC.autoridade()
    if SC.ehServidor then return true end
    local agora = P.agora and P.agora() or os.time()
    if autGer == P.geracao and (autCache ~= nil or (agora - autT) < 2) then return autCache end
    autGer, autT, autCache = P.geracao, agora, nil
    local _, eu = P.jogadorIP()
    local w = eu and P.safe(function() return eu:GetWorld() end)
    if not P.valid(w) then return nil end
    local gs = P.safe(function() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end)
    if not P.valid(gs) then return nil end
    local ok, gm = pcall(function() return gs:GetGameMode(w) end)
    if not ok then return nil end                     -- funcao indisponivel: nao da para saber, segue o comportamento antigo
    autCache = (gm ~= nil and P.valid(gm) == true)
    return autCache
end
function SC.clienteRemoto()
    if SC.ehServidor then return false end
    return SC.autoridade() == false
end

-- estado do cerco publicado pelo servidor (msg, ativo, aviso, falta, custo, painel). nil se o servidor nao esta na mesma maquina/parado.
local estCache, estT = nil, -100
function SC.estadoSrv()
    if SC.ehServidor or not ESTADO then return nil end
    local agora = P.agora and P.agora() or os.time()
    if agora - estT < 0.5 then return estCache end
    estT = agora
    local s = ler(ESTADO)
    if not s or s == "" then estCache = nil; return nil end
    local t = {}
    for linha in s:gmatch("[^\r\n]+") do
        local k, v = linha:match("^(%w+)=(.*)$")
        if k then t[k] = v end
    end
    local ts = tonumber(t.t)
    if not ts or os.time() - ts > 6 then estCache = nil; return nil end
    estCache = t
    return t
end

local function conv(v)
    if v == "true" then return true end
    if v == "false" then return false end
    local n = tonumber(v)
    if n then return n end
    return v
end

-- ------------------------------------------------------------ lado do servidor
local function negado(cmd, origem)
    P.log("servcmd: " .. tostring(cmd) .. " negado para uid " .. tostring(origem or "?") .. " (nao e o dono; use cfg.donoUid no servidor)")
    return "negado"
end
local function executar(cmd, resto, origem)
    resto = tostring(resto or "")
    -- comandos que mudam o estado do servidor: so o dono (mesma maquina) ou uid autorizado em cfg.donoUid/cfg.donos
    if (cmd == "tempo" or cmd == "cerco" or cmd == "mercy" or cmd == "cfg" or cmd == "coletor") and not SC.ehDono(origem) then
        return negado(cmd, origem)
    end
    if cmd == "tempo" then
        local T = P.tempo
        local f = T and T[resto]
        if not f then return "tempo invalido: " .. resto end
        pcall(f)
        P.log("servcmd: tempo " .. resto)
        return "ok"
    elseif cmd == "cerco" then
        local mapa = { start = "cercoChamar", cancel = "cercoCancelar", clemencia = "cercoClemencia", boss = "cercoChefes", ja = "cercoJa" }
        local fn = mapa[resto]
        if not (fn and P[fn]) then return "cerco invalido: " .. resto end
        pcall(P[fn])
        P.log("servcmd: cerco " .. resto)
        return "ok"
    elseif cmd == "mercy" then
        local on = (resto == "on" or resto == "true")
        P.cfg.mercy = on
        if P.estatuas then P.estatuas.forcar = true end
        if P.salvarCfg then pcall(P.salvarCfg) end
        P.log("servcmd: mercy " .. (on and "on" or "off"))
        return "ok"
    elseif cmd == "cfg" then
        local k, v = resto:match("^(%S+)%s*(.-)%s*$")
        if not (k and SC.cfgServidor[k]) then return "cfg invalido: " .. resto end
        P.cfg[k] = conv(v)
        if k == "mercy" and P.estatuas then P.estatuas.forcar = true end
        if k == "qol_base" and P.qolBaseDefinir then pcall(P.qolBaseDefinir, P.cfg[k] == true) end   -- renomeia o json do PalSchema e ajusta as bases vivas no servidor
        if P.salvarCfg then pcall(P.salvarCfg) end
        P.log("servcmd: cfg " .. k .. " = " .. tostring(P.cfg[k]))
        return "ok"
    elseif cmd == "coletor" then
        local sub, n = resto:match("^(%S+)%s*(%S*)")
        if sub ~= "nivel" or not P.saveId then return "coletor invalido: " .. resto end
        local id = P.saveId()
        local num = math.floor(tonumber(n) or 0)
        if not id or num < 0 then return "coletor: sem mundo" end
        local base = P.MODS .. "/PWE_coletor_" .. id .. ".lua"
        local atual = P.lerArquivoLua(base) or P.lerArquivoLua(base .. ".mirror") or {}
        local velho = tonumber(atual.nivel) or 0
        if num <= velho then return "coletor ja em " .. velho end
        local dado = { nivel = num, seq = (tonumber(atual.seq) or 0) + 1 }
        P.gravarArquivoLua(base, dado)
        P.gravarArquivoLua(base .. ".mirror", dado)
        -- o tick do coletor no servidor le o arquivo pelo cache do mundo: manda reler agora (senao so pegaria no restart)
        if P.coletor and P.coletor.recarregar then pcall(P.coletor.recarregar) end
        P.log("servcmd: coletor nivel " .. num .. " (mundo " .. id .. ")")
        return "ok"
    elseif cmd == "revive" then
        -- "revive <uid>": o cliente que tem a carga do Revive pede ao servidor para levantar o pawn dele tambem (o
        -- revive local do cliente sobe so a copia local; o servidor ficava com o jogador morto e o glider puxava de volta)
        local uid = resto:match("^(%S+)")
        if not uid or uid == "" then return "revive invalido: " .. resto end
        if origem and origem ~= "!" and origem ~= uid then
            P.log("servcmd: revive negado (from=" .. tostring(origem) .. " uid=" .. tostring(uid) .. ")")
            return "negado"
        end
        if not (P.conquerer and P.conquerer.reviverServidor) then return "conquerer desligado" end
        local r = P.conquerer.reviverServidor(uid)
        P.log("servcmd: revive " .. tostring(uid) .. " -> " .. tostring(r))
        return r and "ok" or "falhou"
    elseif cmd == "quest" then
        -- "quest <uid> deliver <n>" / "quest <uid> abandon <n>": pedido do cliente para as quests do servidor (quests.lua)
        local uid, acao, arg = resto:match("^(%S+)%s+(%S+)%s*(%S*)")
        if not (uid and acao) then return "quest invalido: " .. resto end
        if origem and origem ~= "!" and origem ~= uid then
            P.log("servcmd: quest negado (from=" .. tostring(origem) .. " uid=" .. tostring(uid) .. ")")
            return "negado"
        end
        if P.questsPedido then pcall(P.questsPedido, uid, acao, arg) else return "quests desligadas" end
        P.log("servcmd: quest " .. tostring(uid) .. " " .. tostring(acao) .. " " .. tostring(arg or ""))
        return "ok"
    elseif cmd == "drop" then
        -- "drop <uid> <tier>": o cliente avisa que o chefe da masmorra DELE morreu; o servidor valida (gate de transicao
        -- vista pelo servidor) e entrega as recompensas no contexto desse jogador (masmorra.lua: P.dropConceder)
        local uid, t = resto:match("^(%S+)%s+(%S+)")
        t = math.floor(tonumber(t) or 0)
        if not uid or t < 1 then return "drop invalido: " .. resto end
        if origem and origem ~= "!" and origem ~= uid then
            P.log("servcmd: drop negado (from=" .. tostring(origem) .. " uid=" .. tostring(uid) .. ")")
            return "negado"
        end
        if not P.dropConceder then return "drops desligados" end
        if P.dropPendente and not P.dropPendente(t) then
            P.log("servcmd: drop ignorado (sem chefe derrotado recente) uid=" .. tostring(uid) .. " tier=" .. tostring(t))
            return "sem chefe"
        end
        local r = P.dropConceder(t, uid)
        P.log("servcmd: drop " .. tostring(uid) .. " tier " .. tostring(t) .. " -> " .. tostring(r))
        return r and "ok" or "falhou"
    elseif cmd == "maestria" then
        -- "maestria <uid> xp <id> <motivo>" | "maestria <uid> uso <id> <n>" | "maestria <uid> import <id> <xp>"
        -- cliente de servidor dedicado: o progresso das maestrias do mundo fica no arquivo do SERVIDOR; o cliente manda
        -- para ca os eventos que so ele ve (golpes em arvore/pedra, Gauntlet, Last Gladiator, arena...) e espelha o estado
        local uid, acao, id, arg = resto:match("^(%S+)%s+(%S+)%s+(%S+)%s*(.-)%s*$")
        if not (uid and acao and id) then return "maestria invalido: " .. resto end
        if origem and origem ~= "!" and origem ~= uid then
            P.log("servcmd: maestria negado (from=" .. tostring(origem) .. " uid=" .. tostring(uid) .. ")")
            return "negado"
        end
        if not P.maestriaRemoto then return "maestrias desligadas" end
        local r = P.maestriaRemoto(uid, acao, id, arg)
        if r ~= "ok" then P.log("servcmd: maestria " .. tostring(acao) .. " " .. tostring(id) .. " de " .. tostring(uid) .. " -> " .. tostring(r)) end
        return r
    end
    return "comando desconhecido: " .. cmd
end

-- Collector route writes are deliberately excluded from the network servcmd dispatcher.
-- Only this direct same-PC filesystem channel can change the world policy.
local COL_LOCAL = BR and (BR .. "colroute_host.txt") or nil
local colGrupos = { "food", "raw", "proc", "consume", "ammo", "equip", "key", "other" }
local colPermitido = { nearest=true, guild=true, chest=true, feed=true, player=true, off=true }
local colRemote, colPending, colReply
local colSeq = 0
local function colWorld()
    local x = P.saveId and P.saveId()
    if type(x) == "string" and x ~= "padrao" and #x <= 64 and x:match("^[%w_%-]+$") then return x end
end
local function colText(en, ru)
    return P.cfg and P.cfg.idioma == "ru" and ru or en
end
local function colNotice(en, ru)
    if P.aviso then pcall(P.aviso,colText(en,ru),4) end
end
local function colEncode(p)
    local seq = {}
    for i, g in ipairs(colGrupos) do seq[i] = p.routes[g] end
    return table.concat({p.version,p.world,p.rev,table.concat(seq,",")},":")
end
local function colDecode(s)
    if type(s) ~= "string" or #s > 220 then return nil end
    local world, revStr, text = s:match("^1:([%w_%-]+):(%d+):([%w,]+)$")
    local rev = tonumber(revStr)
    if not world or #world > 64 or not rev or math.type(rev) ~= "integer" or rev > 2147483647 then return nil end
    local p, n = {version=1,world=world,rev=rev,routes={}},0
    for d in text:gmatch("[^,]+") do
        n=n+1
        if not colGrupos[n] or not colPermitido[d] then return nil end
        p.routes[colGrupos[n]]=d
    end
    if n ~= #colGrupos or colEncode(p) ~= s then return nil end
    return p
end
local function colFresh(t)
    return math.type(t) == "integer" and math.abs(os.time()-t) <= 8
end
function SC.publicarRotas()
    if not SC.dedicado then return nil end
    local c = P.coletor
    local p = c and c.perfilRotasServidor and c.perfilRotasServidor()
    return p and colEncode(p) or nil
end
function SC.receberRotas(payload, t)
    if SC.dedicado or SC.autoridade() ~= false or not colFresh(t) then return end
    local p = colDecode(payload)
    if not p or p.world ~= colWorld() then colRemote=nil;return end
    if colRemote and colRemote.gen==P.geracao and (t<colRemote.t or p.rev<colRemote.p.rev) then return end
    colRemote={p=p,t=t,gen=P.geracao}
end
function SC.rotasConfirmadas()
    if SC.autoridade() ~= false then return nil end
    local w=colWorld()
    if not w then return nil end
    if COL_LOCAL and SC.servidorVivo() then
        local state=SC.estadoSrv()
        local direct=state and colDecode(state.colroutes)
        if direct and direct.world==w and colFresh(tonumber(state.t)) then return direct, true, state.colrouteack, tonumber(state.t) end
    end
    local c=colRemote
    if c and c.gen==P.geracao and colFresh(c.t) and c.p.world==w then return c.p, false, nil, c.t end
    return nil
end
-- UI snapshot only; never authorizes or sends a command. No extra reads per group.
local colUiSeen
function SC.estadoRotasUI()
    local authority=SC.autoridade()
    if authority==true then colUiSeen=nil;return {mode="local",stamp=os.time()} end
    if authority~=false then colUiSeen=nil;return {mode="waiting"} end
    local w=colWorld()
    if not w then colUiSeen=nil;return {mode="waiting"} end
    if colUiSeen and (colUiSeen.w~=w or colUiSeen.gen~=P.geracao) then colUiSeen=nil end
    local p, direct, _, t=SC.rotasConfirmadas()
    if not p or not colFresh(t) then return {mode=colUiSeen and "stale" or "waiting"} end
    colUiSeen={w=w,gen=P.geracao}
    local mode="guest"
    if direct and COL_LOCAL and SC.souDono() then
        local q=colPending
        mode=q and q.world==w and q.gen==P.geracao and os.time()-q.t<=10 and "pending" or "host"
    end
    return {mode=mode,stamp=t,routes=p.routes}
end
function SC.editarRotas(grupo)
    local p, direct = SC.rotasConfirmadas()
    if not p then
        colNotice("Server has not confirmed support for collector routes.","Сервер не подтвердил поддержку маршрутов Коллекционера.")
        return false
    end
    if not direct or not SC.souDono() or not COL_LOCAL then
        colNotice("Read only: routes are set by the host on the server computer.","Только просмотр: маршруты меняет хозяин на компьютере сервера.")
        return false
    end
    if colPending and colPending.gen==P.geracao and os.time()-colPending.t<=10 then return false end
    if ler(COL_LOCAL) ~= nil then
        colNotice("Waiting for the previous request.","Ждём ответ на предыдущий запрос.")
        return false
    end
    local dest="-"
    if grupo~="reset" then
        local d={ "nearest","guild","chest","feed","off" }; local atual=p.routes[grupo]
        if not atual then return false end
        dest=d[1]
        for i,k in ipairs(d) do if k==atual then dest=d[i%#d+1];break end end
    end
    local t=os.time()
    colSeq=colSeq+1
    local id=("%d-%d-%d"):format(t, math.floor(os.clock()*1000000),colSeq)
    local content=table.concat({t,id,p.world,p.rev,grupo,dest}," ").."\n"
    local tmp=COL_LOCAL..".tmp"
    local f=io.open(tmp,"wb")
    if not f then colNotice("Host route channel unavailable.","Канал хозяина для маршрутов недоступен.");return false end
    local ok=f:write(content)
    local closed=f:close()
    if not ok or not closed or not os.rename(tmp,COL_LOCAL) then
        colNotice("Host route request could not be sent.","Не удалось отправить запрос хозяина.")
        return false
    end
    colPending={id=id,t=t,gen=P.geracao,world=p.world}
    colNotice("Request sent; waiting for server confirmation.","Запрос отправлен; ждём подтверждения сервера.")
    return true
end
local function colTickClient()
    local q=colPending
    if not q then return end
    if q.gen~=P.geracao or q.world~=colWorld() then colPending=nil;return end
    local p,direct,ack=SC.rotasConfirmadas()
    local id,status
    if type(ack)=="string" then id,status=ack:match("^([%d%-]+):(%a+)$") end
    if p and direct and id==q.id then
        colPending=nil
        if status=="applied" or status=="unchanged" then
            colNotice("Collector routes confirmed by server.","Сервер подтвердил маршруты Коллекционера.")
        else colNotice("Server declined the change; no success confirmed.","Сервер не подтвердил изменение маршрута.") end
    elseif os.time()-q.t>10 then
        colPending=nil
        colNotice("No server confirmation. Check the displayed routes before trying again.","Сервер не ответил. Сначала проверьте показанные маршруты.")
    end
end
local function colTickServer()
    if not SC.dedicado or not COL_LOCAL then return end
    local f=io.open(COL_LOCAL,"rb")
    if not f then return end
    local raw=f:read(321)
    f:close()
    if not os.remove(COL_LOCAL) or type(raw)~="string" or #raw>320 then return end
    local t,id,w,r,g,d=raw:match("^(%d+) ([%d%-]+) ([%w_%-]+) (%d+) ([%w_]+) ([%w%-]+)\n$")
    t=tonumber(t)
    if not id or not id:match("^%d+%-%d+%-%d+$") or #id>60 or not colFresh(t)
        or not w or #w>64 or not P.coletor or not P.coletor.alterarRotasServidor then return end
    local target=d; if target=="-" then target=nil end
    local status=P.coletor.alterarRotasServidor(w,tonumber(r),g,target)
    colReply={data=id..":"..tostring(status),t=os.time()}
end

local ultimoHb = 0
local function publicarEstado()
    local C = P.cerco
    if not C or not ESTADO then return end
    local av = P.safe(function() return P.cercoAviso and P.cercoAviso() end)
    local pn = P.safe(function() return P.cercoPainel and P.cercoPainel() end)
    local linhas = {}
    linhas[#linhas + 1] = "t=" .. tostring(os.time())
    linhas[#linhas + 1] = "msg=" .. tostring(C.msg or ""):gsub("[\r\n]", " ")
    linhas[#linhas + 1] = "ativo=" .. (C.ativo and "1" or "0")
    linhas[#linhas + 1] = "aviso=" .. (av and "1" or "0")
    linhas[#linhas + 1] = "falta=" .. tostring(av and math.floor(av.falta or 0) or 0)
    linhas[#linhas + 1] = "custo=" .. tostring(av and math.floor(av.custo or 0) or 0)
    local ptxt = ""
    if type(pn) == "table" and #pn > 0 then
        local ps = {}
        for i = 1, #pn do ps[#ps + 1] = (tostring(pn[i]):gsub("[\r\n|]", " ")) end
        ptxt = table.concat(ps, "|")
    end
    linhas[#linhas + 1] = "painel=" .. ptxt
    -- numeros do coletor do servidor (o cliente de servidor dedicado nao roda rodadas: a aba F10 le estes campos)
    do
        local cs = P.coletor and P.coletor.stats
        if type(cs) == "table" then
            local function iv(v) v = tonumber(v) or 0; if v < 0 then v = 0 end; return math.floor(v) end
            linhas[#linhas + 1] = "colbases=" .. iv(cs.bases)
            linhas[#linhas + 1] = "colbaus=" .. iv(cs.baus)
            linhas[#linhas + 1] = "colcand=" .. iv(cs.candidatos)
            linhas[#linhas + 1] = "colitens=" .. iv(cs.itens)
            linhas[#linhas + 1] = "colu=" .. iv(cs.ultimoItens)
            linhas[#linhas + 1] = "colms=" .. iv(cs.ultimoMs)
            linhas[#linhas + 1] = "colrod=" .. iv(cs.rodadas)
            linhas[#linhas + 1] = "coloff=" .. ((cs.desligado and "1") or "0")
        end
    end
    local rotas=SC.publicarRotas()
    if rotas then linhas[#linhas+1]="colroutes="..rotas end
    if colReply and os.time()-colReply.t<=12 then linhas[#linhas+1]="colrouteack="..colReply.data end
    local tmp = ESTADO .. ".tmp"
    if gravar(tmp, table.concat(linhas, "\n") .. "\n") then
        os.remove(ESTADO)
        os.rename(tmp, ESTADO)
    end
end

local function tickServidor()
    colTickServer()
    local agora = os.time()
    if agora ~= ultimoHb then
        ultimoHb = agora
        gravar(ALIVE, tostring(agora))
        pcall(publicarEstado)
    end
    if not CMD_SRV then return end
    local s = ler(CMD_SRV)
    if not s or s == "" then return end
    gravar(CMD_SRV, "")
    for linha in s:gmatch("[^\r\n]+") do
        local ts, cmd, resto = linha:match("^(%d+)%s+(%S+)%s*(.-)%s*$")
        if cmd then
            local origem = nil
            if cmd:sub(1, 5) == "from=" then          -- linha veio da ponte (cliente remoto): "from=<uid> <comando> ..."
                origem = cmd:sub(6)
                if origem == "" then origem = "!" end
                cmd, resto = tostring(resto):match("^(%S+)%s*(.-)%s*$")
            end
            if not cmd then
                P.log("servcmd: linha malformada: " .. linha)
            elseif os.time() - (tonumber(ts) or 0) > 30 then
                P.log("servcmd: ignorado (velho): " .. linha)
            else
                local ok, r = pcall(executar, cmd, resto or "", origem)
                if not ok then P.log("servcmd: erro em '" .. linha .. "': " .. tostring(r)) end
            end
        end
    end
end

-- no cliente: manda ao servidor o nivel do coletor comprado aqui (o arquivo do nivel e local de cada processo)
-- Dono na mesma maquina: reenvia ao servidor as chaves de SC.cfgServidor quando o servidor esta no ar (e quando mudam).
-- Sem isso cliente e servidor podiam ficar com valores diferentes (ex.: "cerco" OFF na tela do host e ON no servidor,
-- se o toggle foi feito com o servidor desligado) — a IA de assedio continuava rodando "desligada".
local cfgEnviado, cfgSrvVisto = {}, false
local function sincronizarCfg()
    if not (SC.souDono and SC.souDono()) then return end
    local vivo = SC.servidorVivo()
    if not vivo then cfgSrvVisto = false; return end
    if not cfgSrvVisto then cfgSrvVisto = true; cfgEnviado = {} end
    for k in pairs(SC.cfgServidor) do
        local v = P.cfg and P.cfg[k]
        if k == "qol_viagem" or k == "qol_base" then v = (v ~= false) end
        if v ~= nil then
            local sv = tostring(v)
            if cfgEnviado[k] ~= sv then
                if SC.enviar("cfg " .. k .. " " .. sv) then cfgEnviado[k] = sv end
            end
        end
    end
end
local function tickCliente(b)
    if b % 4 == 0 then colTickClient() end
    if not SC.uidLogado and P.uidJogador then
        local ok, u = pcall(P.uidJogador)
        if ok and u then SC.uidLogado = true; P.log("servcmd: uid do cliente = " .. tostring(u)) end
    end
    if b % 16 ~= 0 then return end
    pcall(sincronizarCfg)
    if not (P.coletor and P.saveId) then return end
    local ok, n = pcall(P.coletor.nivel)
    if not ok or type(n) ~= "number" then return end
    if n > (SC.nivelEnviado or -1) then
        if SC.enviar("coletor nivel " .. math.floor(n)) then SC.nivelEnviado = math.floor(n) end
    end
end

function P.servcmdTick(b)
    if SC.ehServidor then pcall(tickServidor) else pcall(tickCliente, b) end
end
P.log("servcmd: " .. (SC.ehServidor and "servidor" or "cliente") .. ", servidor em " .. tostring(raizSrv or "?"))
if SC.ehServidor then P.log("servcmd: dono remoto (cfg.donoUid) = " .. tostring((P.cfg and P.cfg.donoUid) or "(nao definido: so a mesma maquina)")) end
