-- Pal brilhante (passiva Lucky/Rare) morto -> cai o cristal de nivel (LvUP_01), na quantidade da suprema do predador da mesma faixa.
local P = PWE
local seguidos, lista, proximo = {}, {}, 0
local function qtd(nivel)
    local k = math.min(25, math.max(0, math.floor(((nivel or 1) - 1) / 10)))
    local gra = (k == 0) and 2 or 3 * k
    return (k == 0) and 1 or math.floor(0.75 * gra)
end
local function nivelDe(ip)
    local a = P.num(P.safe(function() return ip.SaveParameter.Level end)) or 1
    local b = P.num(P.safe(function() return ip:GetLevel() end)) or 1
    return math.max(a, b)
end
function P.brilhanteVisto(ator, ip, k)
    if seguidos[k] then return end
    local ehRaro = P.safe(function() return ip.SaveParameter.IsRarePal end) == true
    if not ehRaro then
        for _, ps in ipairs(P.passivasDe(ip)) do if ps.id == "Rare" then ehRaro = true end end
    end
    if not ehRaro then return end
    seguidos[k] = true
    pcall(function() local sp = ip.SaveParameter; sp.Rank = 5; sp.Talent_HP = 100; sp.Talent_Shot = 100; sp.Talent_Defense = 100 end)   -- lucky: 4 estrelas, IV 100
    lista[#lista + 1] = { ator = ator, ip = ip, nv = nivelDe(ip) }
end
function P.brilhantesTick()
    if #lista == 0 then return end
    local agora = P.agora()
    if agora < proximo then return end
    proximo = agora + 0.5
    local resto = {}
    for _, b in ipairs(lista) do
        if P.valid(b.ator) and P.valid(b.ip) then
            local morto = P.safe(function() return b.ip:IsDead() end) == true
            if not morto then
                local hp = P.num(P.safe(function() return b.ip:GetHP().Value end))
                morto = hp ~= nil and hp <= 0
            end
            if morto then
                b.nv = math.max(b.nv, nivelDe(b.ip)); local q = qtd(b.nv) * 10
                local inv = P.safe(function() return P.controle().PlayerState.InventoryData end)
                if P.valid(inv) then pcall(function() inv:AddItem_ServerInternal(FName("LvUP_01"), q, false, 0.0, true) end) end
                P.log("brilhantes: morto (nv " .. b.nv .. ") -> " .. q .. "x LvUP_01")
            else
                resto[#resto + 1] = b
            end
        end
    end
    lista = resto
end
