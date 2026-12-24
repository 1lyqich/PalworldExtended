-- Hora do dia: pula para o dia (08:00) ou para a noite (22:00). Botoes na aba World & Siege e Ctrl+Shift+N (alterna).
-- Usa o PalTimeManager do jogo. Na primeira vez, grava no log as funcoes de tempo que ele tem (diagnostico).
local P = PWE
local T = {}
P.tempo = T
T.DIA, T.NOITE = 8, 22
T.msg = ""

local listado = false
local function listar(tm)
    if listado then return end
    listado = true
    local fs = {}
    pcall(function() tm:GetClass():ForEachFunction(function(f)
        local n = f:GetFName():ToString()
        if n:find("Time") or n:find("Hour") or n:find("Day") or n:find("Night") then fs[#fs + 1] = n end
    end) end)
    P.log("tempo: funcoes do PalTimeManager: " .. table.concat(fs, ", "))
end

local function gerente()
    local tm = P.safe(function() return FindFirstOf("PalTimeManager") end)
    if P.valid(tm) then listar(tm) end
    return P.valid(tm) and tm or nil
end

-- hora atual (0-23) ou nil
function T.hora()
    local tm = gerente()
    if not tm then return nil end
    for _, f in ipairs({ "GetCurrentPalWorldTime_Hour", "GetCurrentHour", "GetHour" }) do
        local h = P.num(P.safe(function() return tm[f](tm) end))
        if h then return math.floor(h) % 24 end
    end
    for _, c in ipairs({ "CurrentHour", "Hour" }) do
        local h = P.num(P.safe(function() return tm[c] end))
        if h then return math.floor(h) % 24 end
    end
    local noite = P.safe(function() return tm:IsNight() end)
    if noite == true then return T.NOITE elseif noite == false then return T.DIA end
    return nil
end
function T.ehDia()
    local h = T.hora()
    if not h then return nil end
    return h >= 6 and h < 19
end

local function mudar(h)
    local tm = gerente()
    if not tm then P.aviso("[Time] time system not found", 3,false,{kind="settings",phase="error"}); return false end
    local tentativas = {
        function() tm:SetGameTime_FixDay(h) end,
        function() tm:SetGameTime_NextDay_FixHour(h) end,
        function() tm:SetGameTime(h) end,
        function() tm:SetTime(h) end,
    }
    for i, f in ipairs(tentativas) do
        if pcall(f) then
            P.log("tempo: hora -> " .. h .. " (metodo " .. i .. ")")
            return true
        end
    end
    -- plano B: comando de trapaca do jogo
    local cm = P.safe(function() return FindFirstOf("PalCheatManager") end)
    if P.valid(cm) and pcall(function() cm:SetTime(h) end) then P.log("tempo: hora -> " .. h .. " (cheat)"); return true end
    P.log("tempo: nenhum metodo de mudar a hora funcionou (veja a lista de funcoes acima)")
    P.aviso("[Time] could not change the time (see log)", 4,false,{kind="settings",phase="error"})
    return false
end

-- no cliente com servidor dedicado na mesma maquina a hora quem muda e o servidor (servcmd.lua); sem servidor, muda aqui mesmo
local function aoServidor(cmd)
    if P.servcmd and P.servcmd.souDono and not P.servcmd.souDono() then P.aviso(P.T("Only the host can do that"), 4,false,{kind="settings",phase="error"}); return true end
    if P.servcmd and P.servcmd.enviar(cmd) then return true end
    if P.servcmd and P.servcmd.clienteRemoto() then P.aviso(P.T("Only the server can do that"), 4,false,{kind="settings",phase="error"}); return true end
    return false
end
function T.dia()
    if aoServidor("tempo dia") then T.msg = "day (08:00)"; P.aviso("[Time] Day - 08:00", 3,false,{kind="settings",phase="request"}); return end
    P.noJogo(function() if mudar(T.DIA) then T.msg = "day (08:00)"; P.aviso("[Time] Day - 08:00", 3,false,{kind="settings",phase="result"}) end end)
end
function T.noite()
    if aoServidor("tempo noite") then T.msg = "night (22:00)"; P.aviso("[Time] Night - 22:00", 3,false,{kind="settings",phase="request"}); return end
    P.noJogo(function() if mudar(T.NOITE) then T.msg = "night (22:00)"; P.aviso("[Time] Night - 22:00", 3,false,{kind="settings",phase="result"}) end end)
end
function T.trocar()
    P.noJogo(function()
        local dia = T.ehDia()
        if dia == false then T.dia() else T.noite() end
    end)
end

RegisterKeyBind(Key.N, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function() T.trocar() end)
