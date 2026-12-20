-- questnet.lua: transporte do estado das quests entre o servidor e os clientes.
--   * servidor (quests.lua modo "servidor"): publica bridge/qstate_<uid>.txt para cada jogador online
--   * cliente na MESMA maquina do servidor (dono): le o arquivo publicado direto (P.servcmd.bridge)
--   * cliente REMOTO (amigos): o PalboxUI.dll leva bridge/netout.txt por TCP ate o PWEnetSrv.exe no servidor, e o que
--     chega do servidor e gravado em bridge/netin.txt como linhas "<uid>\t<estado>". Os pedidos vao por netout.txt
--     como "quest <uid> deliver <n>" (o PWEnetSrv anexa ao srvcmd.txt do servidor com o horario).
local P = PWE
if type(P) ~= "table" then return end
local QN = {}
P.questnet = QN
local function sc() return P.servcmd end               -- servcmd.lua carrega por ultimo: consultar so em tempo de execucao

local function brLocal() return P.ROOT and (P.ROOT .. "/bridge/") or nil end
local function ler(caminho)
    local f = io.open(caminho, "r")
    if not f then return nil end
    local ok, s = pcall(f.read, f, "*a")
    f:close()
    return ok and s or nil
end
local function gravar(caminho, s)
    local f = io.open(caminho, "w")
    if not f then return false end
    local ok = pcall(f.write, f, s)
    f:close()
    return ok
end
local function anexar(caminho, s)
    local f = io.open(caminho, "a")
    if not f then return false end
    local ok = pcall(f.write, f, s)
    f:close()
    return ok
end
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

QN.uid = nil
local remotoLinha, remotoT = nil, -100
local uidGravado, cfgGravado = nil, nil

-- endereco do ultimo servidor que o jogador digitou na tela de entrada do jogo (InputIPAddress no GameUserSettings.ini):
-- e o mesmo IP que ele usa para entrar no servidor; com "servidorNet = auto" a porta do mod (27100) usa esse host
local function hostDoJogo()
    local base = os.getenv("LOCALAPPDATA")
    if not base or base == "" then return nil end
    local f = io.open(base .. "\\Pal\\Saved\\Config\\Windows\\GameUserSettings.ini", "r")
    if not f then return nil end
    local ok, s = pcall(f.read, f, "*a")
    f:close()
    if not ok or type(s) ~= "string" then return nil end
    local addr = s:match("InputIPAddress%s*=%s*([^\r\n]+)")
    addr = trim(addr)
    if addr == "" then return nil end
    local host = addr:match("^([^:]+)") or ""
    host = trim(host)
    if host == "" or host == "0.0.0.0" or host == "localhost" then return nil end
    return host
end

-- mantem bridge/net.txt (host:porta) e bridge/netuid.txt (uid) para o PalboxUI.dll saber onde conectar e quem e
function QN.configurar(uid)
    local b = brLocal()
    if not b then return end
    if uid and uid ~= "" and uid ~= uidGravado then
        uidGravado = uid
        gravar(b .. "netuid.txt", uid)
    end
    local cfgNet = trim(P.cfg and P.cfg.servidorNet or "")
    if cfgNet == "" or cfgNet == "auto" then
        local host = hostDoJogo()
        cfgNet = host and (host .. ":27100") or ""
    end
    if cfgNet ~= "" and cfgNet ~= "off" and cfgNet ~= cfgGravado then
        cfgGravado = cfgNet
        gravar(b .. "net.txt", cfgNet)
        P.log("questnet: endereco do servidor para a ponte: " .. cfgNet)
    end
end

-- le o estado mais recente do proprio jogador publicado pelo servidor (ou nil se nao ha servidor acessivel)
function QN.lerEstado(uid)
    if not uid or uid == "" then return nil end
    -- 1) servidor na mesma maquina: arquivo publicado direto na pasta bridge do servidor
    local sc0 = sc()
    if sc0 and sc0.bridge then
        local s = ler(sc0.bridge .. "qstate_" .. uid .. ".txt")
        if s and s ~= "" then return trim(s) end
    end
    -- 2) ponte de rede (cliente remoto): linhas "<uid>\t<estado>" em bridge/netin.txt
    local b = brLocal()
    if not b then return nil end
    local s = ler(b .. "netin.txt")
    if s and s ~= "" then
        gravar(b .. "netin.txt", "")
        for linha in s:gmatch("[^\r\n]+") do
            local u, payload = linha:match("^([^\t]+)\t(.+)$")
            if u == uid and payload and payload ~= "" then remotoLinha = payload; remotoT = os.time() end
        end
    end
    if remotoLinha and (os.time() - remotoT) <= 12 then return remotoLinha end
    return nil
end

-- manda um pedido ao servidor ("quest <uid> deliver <n>"). Mesma maquina: arquivo srvcmd.txt; remoto: netout.txt -> TCP
function QN.pedido(linha)
    linha = tostring(linha or ""):gsub("[\r\n]", " ")
    if linha == "" then return false end
    local sc0 = sc()
    if sc0 and sc0.enviar and sc0.enviar(linha) then return true end
    local b = brLocal()
    if not b then return false end
    return anexar(b .. "netout.txt", linha .. "\n")
end

-- ha algum canal para o servidor? "local" (arquivo do servidor na mesma maquina), "rede" (net.txt) ou nil
function QN.canal()
    local sc0 = sc()
    if sc0 and sc0.bridge and ler(sc0.bridge .. "srv_alive.txt") then return "local" end
    local b = brLocal()
    if b and ler(b .. "net.txt") then return "rede" end
    return nil
end
P.log("questnet: carregado")
