-- Estatuas compradas na loja: a estatua do Poder le um contador no registro do jogador (RelicPossessNumArray, um por
-- tipo); pegar uma estatua no mapa soma no contador E poe o item nos itens-chave, mas comprar so poe o item.
-- A cada segundo o mod compara quantos itens de cada estatua voce tem com o contador: se o item subiu mais que o
-- contador, a diferenca foi comprada e e somada ao contador (estatua pega no mapa nunca conta em dobro).
local P = PWE
local ITENS = { Relic = "CapturePower", Relic_01 = "HungerReduction", Relic_02 = "SwimSpeed", Relic_03 = "FoodDecayReduction",
                Relic_04 = "JumpPower", Relic_05 = "GliderSpeed", Relic_06 = "ClimbSpeed", Relic_07 = "StatusAilmentResist",
                Relic_08 = "StaminaReduction",
                Relic_09 = "*", Relic_10 = "*", Relic_11 = "*" }   -- raras: o tipo exato nao e conhecido; "*" = soma dos 4 tipos raros (9-12)
local E = {}
P.estatuasLoja = E
local tipos = nil          -- nome do tipo -> valor do enum EPalRelicType


local function lerTipos()
    if tipos then return tipos end
    local en = P.safe(function() return StaticFindObject("/Script/Pal.EPalRelicType") end)
    if not P.valid(en) then return nil end
    local t = {}
    pcall(function() en:ForEachName(function(nome, valor)
        local n = nome:ToString():gsub("^.*::", "")
        t[n] = valor
    end) end)
    if next(t) then
        tipos = t
        local partes = {}
        for k, v in pairs(t) do partes[#partes + 1] = k .. "=" .. tostring(v) end
        P.log("estatuas loja: tipos " .. table.concat(partes, ", "))
    end
    return tipos
end

local function registro()
    local pc = P.controle()
    local ps = P.valid(pc) and P.safe(function() return pc.PlayerState end)   -- FindFirstOf varre tudo (~50 ms)
    return ps and (P.safe(function() return ps:GetRecordData() end) or P.safe(function() return ps.RecordData end))
end

-- quantos itens de cada estatua o jogador tem: so no container de itens-chave dele, achado uma vez e guardado
-- (percorrer todos os containers do mundo a cada segundo causava engasgos)
local container, procuraEm = nil, 0
local nomes = {}
local function lerSlots(c, n)
    local arr = P.safe(function() return c.ItemSlotArray end)
    local tot = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    local achou = false
    for i = 1, tot do
        local sl = P.safe(function() return arr[i] end)
        local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
        if id and n[id] then
            achou = true
            local q = P.num(P.safe(function() return sl:GetStackCount() end)) or P.num(P.safe(function() return sl.StackCount end)) or 0
            n[id] = n[id] + q
        end
    end
    return achou
end
local esperaBusca = nil
local contarItens
function contarItens()
    local n = {}
    for id in pairs(ITENS) do n[id] = 0 end
    if P.valid(container) then
        -- contagem nativa do jogo: 1 chamada por estatua (ler os slots um a um levava ~50 ms)
        local ok = pcall(function()
            for id in pairs(ITENS) do
                nomes[id] = nomes[id] or FName(id)
                n[id] = P.num(container:GetItemStackCount(nomes[id])) or 0
            end
        end)
        if not ok then lerSlots(container, n) end
        return n
    end
    container = nil
    local c0 = P.containerJogador and P.containerJogador("EssentialContainerId", 30)
    if P.valid(c0) then container = c0; P.log("estatuas loja: container de itens-chave pelo id do inventario"); return contarItens() end
    if P.agora() < procuraEm then return nil end
    esperaBusca = math.min(600, (esperaBusca or 15) * 2)           -- procura pesada: 30 s, 60 s, ... ate 10 min
    procuraEm = P.agora() + esperaBusca
    for _, c in ipairs(P.safe(function() return FindAllOf("PalItemContainer") end) or {}) do
        if P.valid(c) then
            local m = {}
            for id in pairs(ITENS) do m[id] = 0 end
            if lerSlots(c, m) then container = c; P.log("estatuas loja: container de itens-chave encontrado"); return m end
        end
    end
    return nil
end

-- O contador da estatua do Poder so e alterado pelo codigo nativo do jogo (a quantidade fica numa struct sem campos
-- expostos). Entao cada estatua comprada vira uma estatua de verdade do jogo, criada na sua frente: voce pega ela
-- como pega uma do mapa e o jogo soma no contador sozinho. Uma por vez; ao pegar, aparece a proxima.
local PASTA = "/Game/Pal/Blueprint/MapObject/Object/LevelObject/"
local BP = { Relic = "BP_LevelObject_Relic", Relic_01 = "BP_LevelObject_Relic_SheepBall", Relic_02 = "BP_LevelObject_Relic_Penguin",
             Relic_03 = "BP_LevelObject_Relic_IceCrocodile", Relic_04 = "BP_LevelObject_Relic_FlameBambi",
             Relic_05 = "BP_LevelObject_Relic_LeafMomonga", Relic_06 = "BP_LevelObject_Relic_Monkey",
             Relic_07 = "BP_LevelObject_Relic_NegativeKoala", Relic_08 = "BP_LevelObject_Relic_PinkCat",
             Relic_09 = "BP_LevelObject_Relic_Mutant", Relic_10 = "BP_LevelObject_Relic_LazyDragon", Relic_11 = "BP_LevelObject_Relic_GuardianDog" }
local ORDEM = { "Relic", "Relic_01", "Relic_02", "Relic_03", "Relic_04", "Relic_05", "Relic_06", "Relic_07", "Relic_08", "Relic_09", "Relic_10", "Relic_11" }

local clsCache = {}
local function classe(id)
    if P.valid(clsCache[id]) then return clsCache[id] end
    local pkg = PASTA .. BP[id]
    local nome = pkg .. "." .. BP[id] .. "_C"
    local c = P.safe(function() return StaticFindObject(nome) end)
    if not P.valid(c) and type(LoadAsset) == "function" then
        pcall(LoadAsset, pkg); c = P.safe(function() return StaticFindObject(nome) end)
        if not P.valid(c) then pcall(LoadAsset, nome); c = P.safe(function() return StaticFindObject(nome) end) end
    end
    clsCache[id] = P.valid(c) and c or nil
    return clsCache[id]
end

local function contador(rec, tipo)
    if tipo == "*" then
        local soma = 0
        for _, nm in ipairs({ "SphereHoming", "ExpBonus", "RainbowPassiveRate", "MoveSpeed" }) do
            local v = tipos and tipos[nm]
            if v then soma = soma + (P.num(P.safe(function() return rec:GetRelicPossessNumByType(v) end)) or 0) end
        end
        return soma
    end
    return P.num(P.safe(function() return rec:GetRelicPossessNumByType(tipo) end)) or 0
end

-- da um id novo para a estatua criada (o jogo marca quais estatuas do mapa voce ja pegou pelo id dela)
local logouProps = false
local function idNovo(a)
    local partes = {}
    pcall(function()
        local cls = a:GetClass()
        while P.valid(cls) do
            local cn = cls:GetFName():ToString()
            if cn == "Actor" then break end
            cls:ForEachProperty(function(p)
                local n, t = p:GetFName():ToString(), p:GetClass():GetFName():ToString()
                local v = P.safe(function() return tostring(a[n]) end)
                if t == "StructProperty" then
                    local sn = P.safe(function() return p:GetStruct():GetFName():ToString() end) or "?"
                    t = t .. "<" .. sn .. ">"
                    if sn == "Guid" then
                        pcall(function()
                            a[n] = { A = math.random(1, 0x7fffffff), B = math.random(1, 0x7fffffff),
                                     C = math.random(1, 0x7fffffff), D = math.random(1, 0x7fffffff) }
                        end)
                        t = t .. " (id novo)"
                    end
                end
                partes[#partes + 1] = cn .. "." .. n .. ":" .. t .. "=" .. tostring(v)
            end)
            cls = cls:GetSuperStruct()
        end
    end)
    if not logouProps then logouProps = true; P.log("estatuas loja: propriedades da estatua criada: " .. table.concat(partes, " | ")) end
end

-- ---------------------------------------------------------------- coleta automatica
-- A estatua e "pega" por um pedido do jogador ao servidor (o OnTriggerInteract da propria estatua so aciona o visual).
-- Na primeira vez, o mod procura nos componentes do jogador e no PalUtility as funcoes com Obtain/LevelObject/Relic
-- no nome e testa uma por vez (estatua no parametro do objeto, voce no do jogador); a que fizer o contador subir fica.
local candidatas, funcionou, nLogPegar = nil, nil, 0
local ONDE = {
    { "/Script/Pal.PalNetworkPlayerComponent", function() return P.safe(function() return FindFirstOf("PalNetworkPlayerComponent") end) end },
    { "/Script/Pal.PalNetworkMapObjectComponent", function() return P.safe(function() return FindFirstOf("PalNetworkMapObjectComponent") end) end },
    { "/Script/Pal.PalPlayerController", function() return P.controle() end },
    { "/Script/Pal.PalPlayerCharacter", function() local _, a = P.jogadorIP(); return a end },
    { "/Script/Pal.PalPlayerState", function() local pc = P.controle(); return pc and P.safe(function() return pc.PlayerState end) end },
    { "/Script/Pal.PalInteractComponent", function() local _, a = P.jogadorIP(); return a and P.safe(function() return a:GetComponentByClass(StaticFindObject("/Script/Pal.PalInteractComponent")) end) end },
    { "/Script/Pal.PalUtility", function() return P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end) end },
}
local function descobrir()
    if candidatas then return candidatas end
    candidatas = {}
    for _, o in ipairs(ONDE) do
        local cls = P.safe(function() return StaticFindObject(o[1]) end)
        if P.valid(cls) then
            pcall(function() cls:ForEachFunction(function(fn)
                local n = fn:GetFName():ToString()
                local b = n:lower()
                if (b:find("obtain") or b:find("levelobject") or b:find("relic") or b:find("pickup"))
                    and not b:find("delegate") and not b:find("^is") and not b:find("^can") and not b:find("^get") and not b:find("^on") then
                    local ps, ok = {}, true
                    pcall(function() fn:ForEachProperty(function(p)
                        local pn = p:GetFName():ToString()
                        if pn ~= "ReturnValue" then ps[#ps + 1] = { pn, p:GetClass():GetFName():ToString() } end
                    end) end)
                    local temObj = false
                    for _, p in ipairs(ps) do
                        if p[2] == "ObjectProperty" then temObj = true
                        elseif p[2] ~= "BoolProperty" and p[2] ~= "EnumProperty" and p[2] ~= "ByteProperty" then ok = false end
                    end
                    if ok and temObj then candidatas[#candidatas + 1] = { nome = n, params = ps, onde = o[2], classe = o[1] } end
                end
            end) end)
        end
    end
    local l = {}
    for _, c in ipairs(candidatas) do
        local ps = {}
        for _, p in ipairs(c.params) do ps[#ps + 1] = p[1] .. ":" .. p[2] end
        l[#l + 1] = c.classe:match("%.(.+)$") .. ":" .. c.nome .. "(" .. table.concat(ps, ", ") .. ")"
    end
    P.log("estatuas loja: pedidos de pegar: " .. (#l > 0 and table.concat(l, " | ") or "nenhum"))
    return candidatas
end
local function argumentos(c, ator)
    local pc = P.controle()
    local _, euA = P.jogadorIP()
    local args, usouEstatua = {}, false
    for _, p in ipairs(c.params) do
        local n, t = p[1]:lower(), p[2]
        if t == "ObjectProperty" then
            if n:find("controller") then args[#args + 1] = pc
            elseif n:find("player") or n:find("character") or n:find("instigator") or n:find("trainer") or n:find("worldcontext") then args[#args + 1] = euA
            else args[#args + 1] = ator; usouEstatua = true end
        elseif t == "BoolProperty" then args[#args + 1] = true
        else args[#args + 1] = 0 end
    end
    if not usouEstatua then return nil end
    return args
end
local function autoPegar(a)
    if P.cfg.estatuaAuto == false or not P.valid(a.ator) then return end
    local lista = funcionou and { funcionou } or descobrir()
    if #lista == 0 then return end
    a.tentou = (a.tentou or 0) + 1
    local c = lista[((a.tentou - 1) % #lista) + 1]
    if not P.valid(c.inst) then c.inst = c.onde() end              -- guarda (FindFirstOf a cada tentativa pesava)
    local alvo = c.inst
    local args = argumentos(c, a.ator)
    if not (P.valid(alvo) and args) then return end
    local ok, e = pcall(function() alvo[c.nome](alvo, table.unpack(args)) end)
    a.ultima = c
    if nLogPegar < 30 then nLogPegar = nLogPegar + 1; P.log("estatuas loja: tentando " .. c.nome .. " -> " .. tostring(ok) .. (ok and "" or (" " .. tostring(e)))) end
end

local GS
local function criar(id, ang)
    local cls = classe(id)
    local _, euA = P.jogadorIP()
    if not (cls and P.valid(euA)) then P.log("estatuas loja: sem classe/jogador para " .. id); return nil end
    local w = P.safe(function() return euA:GetWorld() end)
    local loc = P.safe(function() return euA:K2_GetActorLocation() end)
    local rot = P.safe(function() return euA:K2_GetActorRotation() end)
    if not (P.valid(w) and loc) then return nil end
    local yaw = math.rad((P.num(rot and rot.Yaw) or 0) + (ang or 0))
    local x, y, z = loc.X + math.cos(yaw) * 300, loc.Y + math.sin(yaw) * 300, loc.Z
    local tr = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = x, Y = y, Z = z }, Scale3D = { X = 1, Y = 1, Z = 1 } }
    GS = P.valid(GS) and GS or P.safe(function() return StaticFindObject("/Script/Engine.Default__GameplayStatics") end)
    local a = P.valid(GS) and P.safe(function() return GS:BeginDeferredActorSpawnFromClass(w, cls, tr, 1, nil) end)
    if P.valid(a) then
        idNovo(a)
        pcall(function() GS:FinishSpawningActor(a, tr) end)
    else
        a = P.safe(function() return w:SpawnActor(cls, tr.Translation, { Pitch = 0, Yaw = 0, Roll = 0 }) end)
        if P.valid(a) then idNovo(a) end
    end
    if not P.valid(a) then P.log("estatuas loja: nao criou a estatua " .. id); return nil end
    return a, { X = x, Y = y, Z = z }
end

-- quantos de cada item ja foram convertidos em contador (por save). Estatua pega no mapa vai direto para o contador
-- e nao vira item (no log: captura com 0 itens e contador 1), entao todo item de estatua no inventario e compra.
local prog, salvar = P.progSave("PWE_estatuas_loja3", function(p) p.convertidos = p.convertidos or {} end)
local proximo = 0
local geracaoVista, mundoDesde, baixoDesde = nil, 0, {}
local MAX_ATIVAS = 5                                           -- quantas aparecem juntas (em leque na sua frente)
local ANGULOS = { 0, -25, 25, -50, 50 }
local ativas = {}                                              -- { id, tipo, ator, pos, slot }
P.aoTrocar(ativas)
local base = {}                                                -- tipo -> contador na ultima leitura
local falhas = 0
local function pendentes(itens)
    local tot = 0
    for _, id in ipairs(ORDEM) do tot = tot + math.max(0, (itens[id] or 0) - (prog.convertidos[id] or 0)) end
    return tot
end
local function pegou(a)
    return not P.valid(a.ator) or P.safe(function() return a.ator.bPickedInClient end) == true
end
local function destruir(a)
    if P.valid(a.ator) then pcall(function() a.ator:K2_DestroyActor() end) end
end
function P.estatuasLojaTick()
    if P.agora() < proximo then return end
    proximo = P.agora() + ((#ativas > 0) and 0.5 or 3)          -- sem estatua na tela: confere so a cada 5 s
    local t = lerTipos()
    local rec = registro()
    if not (t and P.valid(rec)) then return end
    -- mundo recem-carregado: o inventario chega aos poucos (contagem baixa por alguns segundos). Espera 20 s antes de
    -- entregar qualquer coisa, para nao confundir "ainda carregando" com "estatua comprada".
    if geracaoVista ~= P.geracao then geracaoVista, mundoDesde = P.geracao, P.agora(); baixoDesde = {} end
    if P.agora() - mundoDesde < 20 then return end
    local itens = contarItens()
    if not itens then
        return
    end
    local conv = prog.convertidos
    for _, id in ipairs(ORDEM) do                                  -- itens sairam do inventario: acompanha sem descontar,
        if (itens[id] or 0) < (conv[id] or 0) then                 -- mas so se a contagem menor durar 60 s seguidos
            baixoDesde[id] = baixoDesde[id] or P.agora()
            if P.agora() - baixoDesde[id] >= 60 then conv[id] = itens[id] or 0; baixoDesde[id] = nil; salvar() end
        else
            baixoDesde[id] = nil
        end
    end
    for _, id in ipairs(ORDEM) do if baixoDesde[id] then return end end   -- contagem em duvida: nao entrega nada agora
    -- pegas: o jogo somou no contador do tipo
    local mudou = false
    local porTipo = {}
    for _, a in ipairs(ativas) do porTipo[a.tipo] = true end
    for tipo in pairs(porTipo) do
        local agora = contador(rec, tipo)
        local d = agora - (base[tipo] or agora)
        if d > 0 then
            local marcadas, resto = {}, {}
            for _, a in ipairs(ativas) do
                if a.tipo == tipo and pegou(a) then marcadas[#marcadas + 1] = a end
            end
            local n = (#marcadas > 0) and math.min(d, #marcadas) or d   -- sem marca: confia no contador
            local tiradas = 0
            for _, a in ipairs(ativas) do
                local tirar = a.tipo == tipo and tiradas < n and (#marcadas == 0 or pegou(a))
                if tirar then
                    if a.ultima and not funcionou and P.safe(function() return a.ator.bPickedInClient end) ~= true then
                        funcionou = a.ultima; P.log("estatuas loja: coleta automatica com " .. a.ultima.nome)
                    end
                    tiradas = tiradas + 1
                    conv[a.id] = (conv[a.id] or 0) + 1
                    destruir(a)
                else
                    resto[#resto + 1] = a
                end
            end
            ativas = resto
            mudou = true
            falhas = 0
        end
        base[tipo] = agora
    end
    if mudou then
        prog.convertidos = conv; salvar()
        local r = pendentes(itens)
        if r > 0 then P.aviso(string.format("[Effigies] %d bought Effigies left to collect", r), 2,false,{kind="effigy",phase="result"})
        else P.aviso("[Effigies] all bought Effigies collected", 3,false,{kind="effigy",phase="result"}) end
    end
    -- longe ou sumiu sem contar: recria perto
    local _, euA = P.jogadorIP()
    local loc = euA and P.safe(function() return euA:K2_GetActorLocation() end)
    local resto = {}
    for _, a in ipairs(ativas) do
        local longe = loc and a.pos and ((loc.X - a.pos.X) ^ 2 + (loc.Y - a.pos.Y) ^ 2) > 3000 ^ 2
        if longe then destruir(a)
        elseif not P.valid(a.ator) then
            falhas = falhas + 1
            P.log("estatuas loja: estatua " .. a.id .. " sumiu sem somar no contador (" .. falhas .. ")")
        else resto[#resto + 1] = a end
    end
    ativas = resto
    if falhas >= 3 then
        for _, a in ipairs(ativas) do destruir(a) end
        ativas = {}
        proximo = P.agora() + 1e9; P.aviso("[Effigies] conversion failed, see log", 5,false,{kind="effigy",phase="error"}); return
    end
    for _, a in ipairs(ativas) do if (a.tentou or 0) < 20 then pcall(autoPegar, a) end end
    -- completa ate MAX_ATIVAS
    if #ativas >= MAX_ATIVAS then return end
    local usados, emCampo = {}, {}
    for _, a in ipairs(ativas) do usados[a.slot] = true; emCampo[a.id] = (emCampo[a.id] or 0) + 1 end
    local novas = 0
    for _, id in ipairs(ORDEM) do
        local tipo = (ITENS[id] == "*") and "*" or t[ITENS[id]]
        local falta = (itens[id] or 0) - (conv[id] or 0) - (emCampo[id] or 0)
        while tipo and falta > 0 and #ativas < MAX_ATIVAS do
            local slot
            for k = 1, MAX_ATIVAS do if not usados[k] then slot = k; break end end
            if not slot then break end
            local a, pos = criar(id, ANGULOS[slot])
            if not a then proximo = P.agora() + 30; return end
            if (emCampo[id] or 0) == 0 then base[tipo] = contador(rec, tipo) end   -- primeira desse tipo: le o contador agora
            emCampo[id] = (emCampo[id] or 0) + 1
            ativas[#ativas + 1] = { id = id, tipo = tipo, ator = a, pos = pos, slot = slot }
            usados[slot] = true
            falta = falta - 1
            novas = novas + 1
        end
    end
    if novas > 0 then
        P.aviso(string.format("[Effigies] Bought Effigies in front of you - collecting (%d left)", pendentes(itens)), 3,false,{kind="effigy",phase="result"})
    end
end
