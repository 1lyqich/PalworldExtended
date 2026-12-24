-- reviver.lua: botao "Revive dead" nas abas Palbox e Bases do F10.
-- Le os pals MORTOS (Palbox inteira ou a base mais proxima), mostra a quantidade e quantas pocoes de reviver voce tem;
-- ao confirmar, usa 1 pocao por pal (o mesmo pedido que a tela do jogo faz: PalItemSlot:RequestUseToCharacter). O jogo confere e gasta o item.
local P = PWE
local R = { fonte = nil, confirma = nil, ativo = false }
P.rev = R

local ITEM = "palrevive"                                          -- id do item "Revive Potion" (minusculas)
local function ehPocao(id)
    id = string.lower(id or "")
    return id == ITEM or (id:find("revive", 1, true) ~= nil and id:find("^pwe_") == nil)
end

-- ------------------------------------------------------------------ pocoes no inventario
local function pocoes()
    local tot, slots = 0, {}
    for _, campo in ipairs({ "CommonContainerId", "EssentialContainerId" }) do
        local c = P.containerJogador(campo, 1)
        local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
        local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, n do
            local sl = P.safe(function() return arr[i] end)
            local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            if id and ehPocao(id) then
                local q = P.num(P.safe(function() return sl:GetStackCount() end)) or 0
                if q > 0 then tot = tot + q; slots[#slots + 1] = sl end
            end
        end
    end
    return tot, slots
end

-- ------------------------------------------------------------------ pals mortos
local function morto(ip)
    if not P.valid(ip) then return false end
    if P.safe(function() return ip:IsDead() end) == true then return true end
    return false
end
local function nomeDe(ip)
    local nick = P.safe(function() return ip.SaveParameter.NickName:ToString() end)
    if nick and nick ~= "" and not nick:find("[\128-\255]") then return nick end
    return P.nomePal(P.safe(function() return ip.SaveParameter.CharacterID:ToString() end) or "?")
end
local function daSlot(sl)
    local h = P.valid(sl) and P.safe(function() return sl:GetHandle() end)
    local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
    local id = P.valid(h) and P.safe(function() return h:GetIndividualID() end)
    if P.valid(ip) and id then return { ip = ip, id = id, nome = nomeDe(ip) } end
end

local function mortosPalbox()
    if not P.lotePalsPagina then return nil, "Palbox module not loaded" end
    local out, vistos = {}, 0
    for pg = 1, 32 do
        local lista = P.safe(function() return P.lotePalsPagina(pg) end)
        if lista then
            for _, p in ipairs(lista) do
                vistos = vistos + 1
                if morto(p.ip) then out[#out + 1] = { ip = p.ip, id = p.id, nome = p.nome } end
            end
        end
    end
    if vistos == 0 then return nil, "Palbox not found" end
    return out, nil, vistos
end

local function mortosBase()
    local B = P.bases
    if not (B and B.contexto) then return nil, "Bases module not loaded" end
    local c, erro = B.contexto()
    if not c then return nil, erro or "stay inside your base" end
    local out, vistos = {}, 0
    pcall(function()
        c.base.SlotArray:ForEach(function(_, e)
            local d = daSlot(e:get())
            if d then
                vistos = vistos + 1
                if morto(d.ip) then out[#out + 1] = d end
            end
        end)
    end)
    return out, nil, vistos, c.nome
end

local function onde(fonte, nomeBase)
    return fonte == "base" and ("base " .. tostring(nomeBase or "")) or "Palbox"
end

-- ------------------------------------------------------------------ pedido -> confirmacao -> execucao
function R.pedir(fonte)
    if R.ativo then return end
    P.noJogo(function()
        local lista, err, vistos, nomeBase
        if fonte == "base" then lista, err, vistos, nomeBase = mortosBase() else lista, err, vistos = mortosPalbox() end
        if not lista then P.aviso(P.TF("[Revive] %s", P.T(tostring(err))), 4,false,{kind="revive",phase="error"}); return end
        local tem = pocoes()
        if #lista == 0 then
            P.aviso(string.format("[Revive] No dead Pals in the %s (%d checked).", onde(fonte, nomeBase), vistos or 0), 4,false,{kind="revive",phase="result"})
            if P.ui and P.ui.montar then P.ui.montar() end
            return
        end
        R.confirma = { fonte = fonte, lista = lista, tem = tem, vai = math.min(#lista, tem), onde = onde(fonte, nomeBase) }
        if P.ui and P.ui.montar then P.ui.montar() end
    end)
end
function R.cancelar() R.confirma = nil end
function R.confirmar()
    local c = R.confirma
    R.confirma = nil
    if not c then return end
    if c.vai < 1 then P.aviso("[Revive] You have no Revive Potions.", 4,false,{kind="revive",phase="error"}); return end
    R.fila, R.pend, R.res = {}, {}, { ok = 0, falhou = 0, usadas = 0, total = c.vai, onde = c.onde }
    for i = 1, c.vai do R.fila[#R.fila + 1] = c.lista[i] end
    R.ativo = true
    P.aviso(string.format("[Revive] Reviving %d Pal(s) in the %s...", c.vai, c.onde), 4,false,{kind="revive",phase="progress"})
end

local function usarPocao(id)
    local tot, slots = pocoes()
    local sl = slots[1]
    if not sl then return false end
    local ok = pcall(function() sl:RequestUseToCharacter(id, 1) end)
    if not ok then
        ok = pcall(function() sl:RequestUseToCharacter({ PlayerUId = id.PlayerUId, InstanceId = id.InstanceId, DebugName = id.DebugName }, 1) end)
    end
    return ok
end

-- uma batida do relogio (4 por segundo): manda ate 2 pedidos e confere os anteriores
local ESPERA = 8                                                  -- batidas esperando o jogo aplicar antes de contar como recusado
function R.tick()
    if not R.ativo then return end
    local resto = {}
    for _, t in ipairs(R.pend) do                                 -- confere
        if not P.valid(t.ip) or not morto(t.ip) then R.res.ok = R.res.ok + 1; if R.encher then R.encher(t.ip, "F10") end
        else
            t.esp = t.esp + 1
            if t.esp >= ESPERA then R.res.falhou = R.res.falhou + 1; P.log("revive: " .. t.nome .. " continua morto (recusado)") else resto[#resto + 1] = t end
        end
    end
    R.pend = resto
    for _ = 1, 2 do
        local t = R.fila[1]
        if not t then break end
        table.remove(R.fila, 1)
        if not P.valid(t.ip) or not morto(t.ip) then R.res.ok = R.res.ok + 1        -- ja vivo
        elseif usarPocao(t.id) then R.res.usadas = R.res.usadas + 1; t.esp = 0; R.pend[#R.pend + 1] = t
        else R.res.falhou = R.res.falhou + 1; P.log("revive: pedido falhou para " .. t.nome); end
    end
    if #R.fila == 0 and #R.pend == 0 then
        R.ativo = false
        P.aviso(string.format("[Revive] Done: %d revived, %d failed (%d potion(s) used) - %s.", R.res.ok, R.res.falhou, R.res.usadas, R.res.onde), 8,false,{kind="revive",phase=(R.res.ok>0 and R.res.falhou==0) and "success" or "result"})
        if P.ui and P.ui.montar then P.ui.montar() end
    end
end
P.revTick = R.tick

-- ------------------------------------------------------------------ vida e saciedade CHEIAS
-- A pocao do jogo revive com 1 de vida e fome zerada; o ovo das quests Special nasce com Hp 0 (Pal morto + timer de 10 min).
-- Aqui: (1) apos reviver, enche vida e saciedade; (2) apos chocar um ovo (ou ao carregar o save), Pals nivel 1 do jogador
-- mortos ou com menos de 2% de vida sao curados e saciados.
local function guid(g)
    if g == nil then return nil end
    local function n(c) return P.num(P.safe(function() return g[c] end)) or 0 end
    return string.format("%d:%d:%d:%d", n("A"), n("B"), n("C"), n("D"))
end
local function guidUsado(g)
    local k = guid(g)
    return k ~= nil and k ~= "0:0:0:0"
end

function R.encher(ip, motivo)
    if not P.valid(ip) then return false end
    pcall(function() ip.SaveParameter.PalReviveTimer = 0 end)
    pcall(function() ip:FullRecoveryHP() end)
    local mx = P.num(P.safe(function() return ip:GetMaxFullStomach() end))
    if mx and mx > 0 then pcall(function() ip:SetFullStomach(mx) end) end
    local nome = nomeDe(ip)
    local vivo = P.safe(function() return ip:IsDead() end) ~= true
    P.log(string.format("revive: %s -> vida/saciedade cheias (%s) vivo=%s fome=%s", tostring(nome), tostring(motivo), tostring(vivo), tostring(mx)))
    return vivo
end

-- Pals do jogador no nivel 1 mortos ou quase mortos (recem-chocados de ovo)
function R.varrerFilhotes(motivo)
    local n = 0
    for _, ip in ipairs(P.safe(function() return FindAllOf("PalIndividualCharacterParameter") end) or {}) do
        if P.valid(ip) and guidUsado(P.safe(function() return ip.SaveParameter.OwnerPlayerUId end))
            and P.safe(function() return ip.SaveParameter.IsPlayer end) ~= true
            and P.num(P.safe(function() return ip.SaveParameter.Level end)) == 1 then
            local morto = P.safe(function() return ip:IsDead() end) == true
            local mx = P.num(P.safe(function() return ip:GetMaxHP().Value end))
            local hp = P.num(P.safe(function() return ip:GetHP().Value end))
            if morto or (mx and mx > 0 and hp and hp / mx < 0.02) then
                if R.encher(ip, motivo) then n = n + 1 end
            end
        end
    end
    if n > 0 then P.log("revive: " .. n .. " filhote(s) curado(s) (" .. tostring(motivo) .. ")") end
    return n
end
local function varrerDepois(motivo)
    for _, ms in ipairs({ 1500, 4000, 9000 }) do
        ExecuteInGameThreadWithDelay(ms, function() pcall(R.varrerFilhotes, motivo) end)
    end
end

-- pocao usada pela tela do jogo (Palbox/equipe): acha o alvo pelo InstanceId e enche quando ele ficar vivo
local function alvoDaPocao(self, alvo)
    local slot = P.safe(function() return self:get() end)
    local id = slot and P.safe(function() return slot:GetItemId().StaticId:ToString() end)
    if not (id and ehPocao(id)) then return nil end
    local idv = P.safe(function() return alvo:get() end) or alvo
    return guid(P.safe(function() return idv.InstanceId end))
end
local function acharPorInstancia(k)
    for _, ip in ipairs(P.safe(function() return FindAllOf("PalIndividualCharacterParameter") end) or {}) do
        local g = guid(P.safe(function() return ip.IndividualId.InstanceId end) or P.safe(function() return ip:GetIndividualID().InstanceId end))
        if g == k then return ip end
    end
end
pcall(RegisterHook, "/Script/Pal.PalItemSlot:RequestUseToCharacter", function(self, alvo, usenum)
    if R.ativo then return end                                   -- o lote do F10 enche por conta propria
    local ok, k = pcall(alvoDaPocao, self, alvo)
    if not (ok and k) then return end
    local ip = acharPorInstancia(k)
    if not (P.valid(ip) and P.safe(function() return ip:IsDead() end) == true) then return end
    for _, ms in ipairs({ 500, 1200, 2500, 5000 }) do
        ExecuteInGameThreadWithDelay(ms, function()
            if R.cheio and R.cheio[k] then return end
            if P.valid(ip) and P.safe(function() return ip:IsDead() end) ~= true then
                R.cheio = R.cheio or {}; R.cheio[k] = true
                R.encher(ip, "pocao")
                ExecuteInGameThreadWithDelay(8000, function() if R.cheio then R.cheio[k] = nil end end)
            end
        end)
    end
end)

-- ovo chocado: os ganchos sao instalados quando a classe existir
local GANCHOS = {
    "/Script/Pal.PalMapObjectHatchingEggModelBase:RequestObtainSingleHatchedCharacter",
    "/Script/Pal.PalMapObjectHatchingEggModelBase:RequestObtainAllHatchedCharacter",
    "/Script/Pal.PalMapObjectHatchingEggModelBase:ObtainHatchedCharacter_ServerInternal",
    "/Script/Pal.PalMapObjectHatchingEggModel:ObtainHatchedCharacter_ServerInternal",
}
local ganchoOk, tentativas, proxGancho = {}, 0, 0
local function instalarGanchos()
    tentativas = tentativas + 1
    for _, c in ipairs(GANCHOS) do
        if not ganchoOk[c] then
            ganchoOk[c] = pcall(RegisterHook, c, function() end, function() varrerDepois("ovo chocado") end)
        end
    end
end

local tickBase = R.tick
local cargaEm, cargaFeita, saveVisto = nil, false, nil
function R.tick()
    local agora = P.agora()
    local sid = P.saveId()
    if sid ~= saveVisto then saveVisto, cargaEm, cargaFeita = sid, sid and (agora + 30) or nil, false end
    if cargaEm and not cargaFeita and agora >= cargaEm then
        cargaFeita = true
        pcall(R.varrerFilhotes, "ao carregar o save")
    end
    if tentativas < 12 and agora >= proxGancho then proxGancho = agora + 10; pcall(instalarGanchos) end
    tickBase()
end
P.revTick = R.tick
