-- Acordar: os pals/humanos dos eventos (Torre, Last Gladiator) as vezes nascem dormindo a noite.
-- O jogo nao expoe uma funcao conhecida de "acordar", entao este modulo procura pela reflexao da Unreal
-- (no personagem, no controlador e nos componentes dele) funcoes sem parametros com nome de acordar
-- (WakeUp, Awake, CancelSleep, EndSleep...) e chama todas. Na primeira vez, tudo que tiver "sleep"/"wake" no
-- nome vai para o log, para refinar depois.
local P = PWE
local PADRAO_VER = { "sleep", "wake", "awake", "nap", "rest" }
local PADRAO_CHAMAR = { "wakeup", "awake", "cancelsleep", "endsleep", "stopsleep", "finishsleep", "breaksleep", "forcewake" }
local ruim = { "^is", "^get", "^can", "^on", "^should", "^bp_on", "^k2_on", "^has", "^receive" }
local porClasse = {}            -- nome completo da classe -> { funcoes para chamar }
local registrado = {}
local chamadas = 0

local function nomeDe(o) return P.safe(function() return o:GetFName():ToString() end) or "?" end
local function tem(n, lista)
    for _, x in ipairs(lista) do if n:find(x, 1, true) then return true end end
    return false
end
local function evitar(n)
    for _, x in ipairs(ruim) do if n:find(x) then return true end end
    return false
end

-- percorre a classe e as superclasses: anota o que tem "sleep" e separa as funcoes de acordar sem parametro
local function analisar(obj, rotulo)
    local cls = P.safe(function() return obj:GetClass() end)
    if not P.valid(cls) then return {} end
    local chave = P.safe(function() return cls:GetFullName() end) or nomeDe(cls)
    if porClasse[chave] then return porClasse[chave] end
    local chamar, visto = {}, {}
    local c, prof = cls, 0
    while P.valid(c) and prof < 12 do
        local cn = nomeDe(c)
        pcall(function()
            c:ForEachFunction(function(fn)
                local n = nomeDe(fn)
                local nl = n:lower()
                if tem(nl, PADRAO_VER) and not visto[n] then
                    visto[n] = true
                    local np = 0
                    pcall(function() fn:ForEachProperty(function() np = np + 1 end) end)
                    if not registrado[cn .. ":" .. n] then
                        registrado[cn .. ":" .. n] = true
                        P.log(string.format("acordar: [%s] %s.%s() params=%d", rotulo, cn, n, np))
                    end
                    if np == 0 and tem(nl, PADRAO_CHAMAR) and not evitar(nl) then chamar[#chamar + 1] = n end
                end
            end)
        end)
        pcall(function()
            c:ForEachProperty(function(pr)
                local n = nomeDe(pr)
                if tem(n:lower(), PADRAO_VER) and not registrado[cn .. "." .. n] then
                    registrado[cn .. "." .. n] = true
                    P.log(string.format("acordar: [%s] %s.%s (propriedade)", rotulo, cn, n))
                end
            end)
        end)
        c = P.safe(function() return c:GetSuperStruct() end)
        prof = prof + 1
    end
    porClasse[chave] = chamar
    if #chamar > 0 then P.log("acordar: " .. chave .. " -> " .. table.concat(chamar, ", ")) end
    return chamar
end

local compCls = nil
local function alvos(ator)
    local t = { { ator, "ator" } }
    local c = P.safe(function() return ator:GetController() end) or P.safe(function() return ator.Controller end)
    if P.valid(c) then
        t[#t + 1] = { c, "controle" }
        local br = P.safe(function() return c.BrainComponent end)
        if P.valid(br) then t[#t + 1] = { br, "cerebro" } end
    end
    if not P.valid(compCls) then compCls = P.safe(function() return StaticFindObject("/Script/Engine.ActorComponent") end) end
    if P.valid(compCls) then
        local lista = P.safe(function() return ator:K2_GetComponentsByClass(compCls) end)
        if lista then
            pcall(function()
                for i = 1, #lista do
                    local co = lista[i]
                    if P.valid(co) then t[#t + 1] = { co, "comp" } end
                end
            end)
        end
    end
    return t
end

local avisouNS = false
function P.acordar(ator)
    if not P.valid(ator) then return end
    -- o controle dos pals selvagens tem a chave "IsNotSleepWildLife": ligada, o pal nunca dorme
    local ctl = P.safe(function() return ator:GetController() end) or P.safe(function() return ator.Controller end)
    if P.valid(ctl) then
        local ok = pcall(function() ctl.IsNotSleepWildLife = true end)
        if not avisouNS then avisouNS = true; P.log("acordar: IsNotSleepWildLife -> " .. tostring(ok)) end
    end
    for _, par in ipairs(alvos(ator)) do
        local obj, rot = par[1], par[2]
        for _, fn in ipairs(analisar(obj, rot)) do
            local ok = pcall(function() obj[fn](obj) end)
            chamadas = chamadas + 1
            if chamadas <= 10 then P.log("acordar: " .. rot .. ":" .. fn .. "() -> " .. tostring(ok)) end
        end
    end
end
