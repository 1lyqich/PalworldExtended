-- Baus do mundo no tier ATUAL: o jogo sorteia o conteudo de um bau quando ele nasce e grava no save, entao um bau que
-- nasceu antes (ou antes de voce subir de tier) guardava loot velho. Na hora em que voce abre, antes de os itens
-- cairem, o mod sorteia de novo pela tabela do seu tier (dados_baus.lua, a mesma que reescreve a tabela do jogo) e
-- troca os itens dos slots do bau. Custo zero enquanto ninguem abre bau.
local P = PWE
local okB, DB = pcall(require, "dados_baus")
if not okB or type(DB) ~= "table" or type(DB.tiers) ~= "table" then
    P.log("baus: dados_baus.lua ausente, troca ao abrir desligada")
    return
end
local okL, DL = pcall(require, "dados_lixo")      -- loot das pilhas de lixo (Junk) por tier do jogador
if not okL or type(DL) ~= "table" or type(DL.tiers) ~= "table" then DL = nil end

local nLog = 0
local feitos = {}                 -- modelo -> momento (o mesmo bau pode passar por dois ganchos)
P.aoTrocar(feitos)
-- O ConcreteModel e generico: a identidade elemental esta no ator associado.
-- Guardar somente a marca por endereco, sem reter atores entre mundos.
local elementais = {}
P.aoTrocar(elementais)
local classesElementais = {
    BP_MapObject_TreasureBox_ElementalLockBase_C = true,
    BP_MapObject_TreasureBox_ElementalLock_Fire_C = true,
    BP_MapObject_TreasureBox_ElementalLock_Water_C = true,
    BP_MapObject_TreasureBox_ElementalLock_Electric_C = true,
}
local idsElementais = { TreasureBox_Fire = true, TreasureBox_Water = true, TreasureBox_Electric = true }
local function atorElemental(o)
    local cls = P.safe(function() return o:GetClass() end)
    for _ = 1, 8 do
        if not P.valid(cls) then break end
        local nm = P.safe(function() return cls:GetFName():ToString() end)
        if classesElementais[nm] then return true end
        cls = P.safe(function() return cls:GetSuperStruct() end)
    end
    return false
end
local associadoLigado = false
local associacaoPath = "/Game/Pal/Blueprint/MapObject/Object/TreasureBox/ElementalLock/BP_MapObject_TreasureBox_ElementalLockBase.BP_MapObject_TreasureBox_ElementalLockBase_C:BP_OnSetConcreteModel"
local function observarElemental(o)
    if associadoLigado or not atorElemental(o) then return end
    -- A notificacao so chega com a classe carregada: nenhuma busca global ou polling.
    local ok, pre = pcall(RegisterHook, associacaoPath, function(self, modelo)
        pcall(function()
            local a, m = self:get(), modelo:get()
            if not P.valid(m) or not atorElemental(a) then return end
            local k = P.safe(function() return m:GetAddress() end)
            if k then elementais[k] = true end
        end)
        -- Retorno nil: preservar o resultado do evento do jogo.
    end)
    associadoLigado = ok and pre ~= nil
    if associadoLigado then P.log("baus: identificacao elemental pelo ator/modelo ligada") end
end
pcall(NotifyOnNewObject, "/Script/Pal.PalMapObjectTreasureBox", function(o)
    pcall(observarElemental, o)
end)

-- so mexe em bau do MUNDO: todo item dentro dele tem que existir em algum tier da tabela dos baus do mundo.
-- Bau do chefe da masmorra (elixires, almas, esquemas Ancient/joias), caixas de acampamento etc. ficam como estao.
local doMundo = { None = true }
for _, T in ipairs(DB.tiers) do
    for _, e in ipairs(T.W or {}) do doMundo[e[1]] = true end
end
for id in pairs(DB.originais or {}) do doMundo[id] = true end
for _, m in ipairs(DB.mapas or {}) do doMundo[m[1]] = true end                  -- mapa do tesouro dos acampamentos
for _, e in pairs(DB.tesouroExtra or {}) do doMundo[e[1]] = true end                -- passivas do tesouro raro/lendario
local nIgn = 0
local function ehBauDoMundo(arr)
    local n = P.num(P.safe(function() return #arr end)) or 0
    for i = 1, n do
        local id = P.safe(function() return arr[i]:GetItemId().StaticId:ToString() end)
        if id and not doMundo[id] then return false, id end
    end
    return true
end

local function nome(v)
    if type(v) == "string" then return v end
    return P.safe(function() return v.Key:ToString() end) or P.safe(function() return v:ToString() end)
end
local grausEnum
local function grauNumero(v)
    local s = nome(v)
    local n = s and tonumber(s:match("Grade(%d+)"))
    if n then return n end
    if not grausEnum then
        local en = P.safe(function() return StaticFindObject("/Script/Pal.EPalMapObjectTreasureGradeType") end)
        local t = {}
        if P.valid(en) then pcall(function() en:ForEachName(function(nm, val)
            local g = tonumber(nm:ToString():match("Grade(%d+)")); if g then t[val] = g end
        end) end) end
        if next(t) then grausEnum = t end
    end
    return grausEnum and grausEnum[P.num(v)]
end
local function identidade(modelo, ator)
    local campo, grau, visivel, elemental
    local function ler(o, cls, prof)
        if not o or not cls or prof > 2 then return end
        local passos = 0
        while P.valid(cls) and passos < 8 do
            pcall(function() cls:ForEachProperty(function(pr)
                local nm = pr:GetFName():ToString()
                local baixo = nm:lower()
                if baixo:find("lottery", 1, true) then
                    local s = nome(P.safe(function() return o[nm] end))
                    if s and DB.campos and DB.campos[s] then campo = s end
                elseif baixo:find("grade", 1, true) then
                    local v = P.safe(function() return o[nm] end)
                    local n = grauNumero(v)
                    if n and n >= 1 and n <= 6 then grau = n end
                elseif baixo:find("mapobjectid", 1, true) then
                    local s = nome(P.safe(function() return o[nm] end)) or ""
                    if s:find("VisibleContent", 1, true) then visivel = true end
                    if idsElementais[s] then elemental = true end
                end
                local tipo = pr:GetClass():GetFName():ToString()
                if tipo == "StructProperty" and (baixo:find("parameter") or baixo:find("save") or baixo:find("init") or baixo:find("treasure")) then
                    ler(P.safe(function() return o[nm] end), P.safe(function() return pr:GetStruct() end), prof + 1)
                end
            end) end)
            cls = P.safe(function() return cls:GetSuperStruct() end)
            passos = passos + 1
        end
    end
    for _, o in ipairs({ modelo, ator or modelo }) do
        local cn = P.safe(function() return o:GetClass():GetFName():ToString() end) or ""
        if cn:find("VisibleContent", 1, true) then visivel = true end
        if atorElemental(o) then elemental = true end
        ler(o, P.safe(function() return o:GetClass() end), 0)
    end
    if elemental then return "W", 6, campo, true end
    if campo and (DB.campos[campo] ~= "W" or grau) then return DB.campos[campo], grau or 1, campo end
    if visivel then return "P", 1, "VisibleContent" end
    return nil, grau
end

-- grupos por slot do tier atual
local cacheTier, grupos = nil, nil
local function gruposDo(t)
    if cacheTier == t and grupos then return grupos end
    local W = DB.tiers[t] and DB.tiers[t].W
    if not W then return nil end
    local g, ordem = {}, {}
    for i, e in ipairs(W) do
        local slot = e[5]
        if not slot then                                   -- arquivo antigo sem o slot: 1-4 e depois blocos iguais
            if i <= 4 then slot = i else slot = 5 + math.floor((i - 5) / math.max(1, math.floor((#W - 4) / 3))) end
        end
        if not g[slot] then g[slot] = {}; ordem[#ordem + 1] = slot end
        local l = g[slot]
        l[#l + 1] = e
    end
    table.sort(ordem)
    grupos = { g = g, ordem = ordem }
    cacheTier = t
    return grupos
end

local function sortearSlot(lista)
    local tot = 0
    for _, e in ipairs(lista) do tot = tot + (tonumber(e[4]) or 0) end
    if tot <= 0 then return nil end
    local r = math.random() * tot
    for _, e in ipairs(lista) do
        r = r - (tonumber(e[4]) or 0)
        if r <= 0 then return e end
    end
    return lista[#lista]
end

-- prioridade quando o bau tem menos slots que o loot: esquema > esferas > ouro > dog coins > o resto
local function prioridade(slot, id)
    if slot >= 5 and id ~= "Money" then return 1 end
    if slot == 1 then return 2 end
    if slot == 3 then return 3 end
    if slot == 4 then return 4 end
    if slot == 2 then return 5 end
    return 6
end

local function conteudo(cont)
    local t = {}
    pcall(function()
        local arr = cont.ItemSlotArray
        for i = 1, #arr do
            local sl = arr[i]
            local id = P.safe(function() return sl:GetItemId().StaticId:ToString() end) or "?"
            t[#t + 1] = id .. " x" .. tostring(P.safe(function() return sl:GetStackCount() end))
        end
    end)
    return table.concat(t, ", ")
end

local function escreverSlot(sl, id, qtd)
    local nomeF = FName(id)
    local ok = pcall(function() sl.ItemId.StaticId = nomeF end)
    local lido = P.safe(function() return sl:GetItemId().StaticId:ToString() end)
    if lido ~= id then                                      -- reserva: troca a struct inteira
        pcall(function()
            local din = sl.ItemId.DynamicId
            sl.ItemId = { StaticId = nomeF, DynamicId = din }
        end)
        lido = P.safe(function() return sl:GetItemId().StaticId:ToString() end)
    end
    pcall(function() sl.StackCount = qtd end)
    pcall(function() sl:OnRep_ItemId() end)
    pcall(function() sl:OnRep_StackCount() end)
    return lido == id
end

-- Maestria Dungeon Master: XP por bau aberto. +1 em bau comum, +5 em bau de masmorra (loteria/id com "Dungeon" ou
-- interior da masmorra em Z < -30000, o mesmo corte do maestrias_gat). Roda no servidor (ganchos de abertura), 1x por
-- bau (trava feitos[k] logo abaixo); nao depende do sorteio de loot (bauTier) nem de o loot ser "do mundo".
local DENTRO_Z_BAU = -30000
local function txtBau(v)
    if type(v) == "string" then return v end
    return P.safe(function() return v.Key:ToString() end) or P.safe(function() return v:ToString() end)
end
local function loteriaDoBau(o)
    local achado
    local function ler(obj, cls, prof)
        if achado or not obj or not cls or prof > 2 then return end
        local passos = 0
        while P.valid(cls) and passos < 8 and not achado do
            pcall(function() cls:ForEachProperty(function(pr)
                if achado then return end
                local nm = pr:GetFName():ToString()
                local baixo = nm:lower()
                if baixo:find("lottery", 1, true) then
                    local sv = txtBau(P.safe(function() return obj[nm] end))
                    if type(sv) == "string" and sv ~= "" and sv ~= "None" then achado = sv end
                end
                local tipo = pr:GetClass():GetFName():ToString()
                if tipo == "StructProperty" and (baixo:find("parameter") or baixo:find("save") or baixo:find("init") or baixo:find("treasure")) then
                    ler(P.safe(function() return obj[nm] end), P.safe(function() return pr:GetStruct() end), prof + 1)
                end
            end) end)
            cls = P.safe(function() return cls:GetSuperStruct() end)
            passos = passos + 1
        end
    end
    ler(o, P.safe(function() return o:GetClass() end), 0)
    return achado
end
local function zDoBau(modelo, ator)
    for _, o in ipairs({ modelo, ator }) do
        if P.valid(o) then
            local tr = P.safe(function() return o:GetTransform() end)
            local t = tr and P.safe(function() return tr.Translation end)
            local z = t and P.num(P.safe(function() return t.Z end))
            if z then return z end
            local l = P.safe(function() return o:K2_GetActorLocation() end)
            z = l and P.num(P.safe(function() return l.Z end))
            if z then return z end
        end
    end
end
local function bauDeMasmorra(modelo, ator)
    for _, o in ipairs({ modelo, ator }) do
        if P.valid(o) then
            local lot = loteriaDoBau(o)
            if type(lot) == "string" and lot:find("Dungeon", 1, true) then return true end
            local c = P.safe(function() return o.CachedFieldLotteryName:ToString() end)
            if type(c) == "string" and c:find("Dungeon", 1, true) then return true end
            local mid = P.safe(function() return o:GetMapObjectId():ToString() end)
            if type(mid) == "string" and mid:find("Dungeon", 1, true) then return true end
        end
    end
    local z = zDoBau(modelo, ator)
    return z ~= nil and z < DENTRO_Z_BAU
end
-- Server-only open-time region identity. The old reflection's first lottery hit is
-- not authority; use explicit exact fields and reject conflicts. No map guessing.
local function regiaoDoBau(modelo, ator, lot, campo, tipo, grau, elemental, camp, tes)
    if elemental or camp or tes or (tipo and tipo ~= "W") or not grau or grau < 1 or grau > 6 then return end
    local mid = txtBau(P.safe(function()return modelo:GetMapObjectId()end))
    if mid ~= "TreasureBox" and mid ~= "TreasureBox_RequiredLongHold" then return end
    local z = zDoBau(modelo, ator)
    if not z or z < DENTRO_Z_BAU or bauDeMasmorra(modelo, ator) then return end
    local original,current
    if P.mundo and type(P.mundo.chestOriginalLottery)=="function" then
        local authOk,tag,after,rejected=pcall(P.mundo.chestOriginalLottery,modelo,ator)
        if not authOk or rejected then return end -- do not fall back on a known conflicting tag
        original,current=tag,after
    end
    if original and not DB.regionalW6[original] then return end
    local key
    local function agree(v)
        if v==nil or v=="" or v=="None" then return true end
        if original then return v==original or v==current end
        if not DB.regionalW6[v] or (key and key~=v) then return false end
        key=v
        return true
    end
    for _,obj in ipairs({modelo, ator or modelo}) do
        if P.valid(obj) then
            if not agree(txtBau(P.safe(function()return obj.CachedFieldLotteryName end))) then return end
            if not agree(txtBau(P.safe(function()return obj.FieldLotteryName end))) then return end
        end
    end
    -- Do not promote the existing fuzzy reflection alone into a trusted region.
    if not original and not key then return end
    if not agree(lot) or not agree(campo) then return end
    key=original or key
    local cfg=DB.regionalW6[key]
    -- These terminal names are also outputs of mundo.lua's endgame remapper.
    -- No verified original-spawner association exists yet. Leave them unchanged
    -- whenever that remapper can run; do not infer geography from the final key.
    if cfg[3] and not original then
        local limit=tonumber(P.M and P.M.config and P.M.config.endgame)
        if not limit or limit<255 then return end
    end
    return cfg
end

-- Evaluate the actual table used for this opening, not only the draft-generation snapshot.
local function equivalentSlots(g)
    local a,b=g[5],g[6]
    if type(a)~="table" or type(b)~="table" or #a==0 or #a~=#b then return false end
    local hasBP=false
    for i,x in ipairs(a) do
        local y=b[i]
        if type(x)~="table" or type(y)~="table" or x[5]~=5 or y[5]~=6 then return false end
        for j=1,4 do if x[j]~=y[j] then return false end end
        if type(x[1])~="string" or type(x[4])~="number" or x[4]<0 or x[4]~=x[4] then return false end
        if x[4]>0 then
            if not x[1]:find("^Blueprint_") then return false end
            hasBP=true
        end
    end
    return hasBP
end
-- Original blueprint gate, currencies and slot priority are resolved first.
-- If an item was already finalized for slot 6, this can only replace that one.
local function regionalW6Pick(entry, nSlots, nPlanned, cfg, grau, rng)
    if not entry or nSlots<nPlanned or not cfg or type(entry.id)~="string"
        or not entry.id:find("^Blueprint_") then return end
    local list = DB.regionalW6Items[cfg[1]]
    if not list then return end
    if rng() >= 0.25 then return end
    local k = rng()*100
    local high=cfg[2]==2 or grau>=4
    for _,v in ipairs(list) do
        k=k-v[2]
        if k<0 then return v[1],rng(high and v[5] or v[3], high and v[6] or v[4]) end
    end
end
local function xpBau(modelo, ator)
    local M = P.maestria
    if not (M and M.xp) then return end
    local uid
    if M.uidDeAtor then uid = M.uidDeAtor(ator) end
    if not uid and M.uidPerto then uid = M.uidPerto(modelo) end
    local masm = bauDeMasmorra(modelo, ator)
    P.noJogo(function() M.xp("masmorra", masm and 5 or 1, masm and "bau de masmorra" or "bau aberto", uid) end)
end

-- ---------------------------------------------------------------- pilhas de lixo (Junkyard / Junk)
-- O jogo sorteia o loot da pilha quando ela nasce (tabelas Junk_* por regiao; o zz_PWE_Gold.json do pacote dava 10x
-- menos ouro nos mapas iniciais). Aqui, ao abrir, o loot e refeito pelo TIER do jogador (o mesmo dos baus do mundo):
-- ouro garantido + Dog Coin garantido + 1 item (2 itens se a pilha tiver 4 slots). A pilha NAO entra no sorteio de
-- bau (antes podia virar um bau inteiro, porque Money/DogCoin/Sphere estao em originais).
local function refazerLixo(modelo, ator, lot, origem)
    if not DL then return end
    local cm = P.safe(function() return modelo:GetItemContainerModule() end)
    local cont = cm and (P.safe(function() return cm:GetContainer() end) or P.safe(function() return cm.TargetContainer end))
    if not P.valid(cont) then return end
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local nSlots = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    if nSlots == 0 then return end
    local t = math.max(1, math.min(#DL.tiers, P.bauTier or 1))
    local T = DL.tiers[t]
    if type(T) ~= "table" then return end
    local function sorteio(a, b) a, b = tonumber(a) or 1, tonumber(b) or 1; return (b > a) and math.random(a, b) or a end
    local function pick(lista)
        local tot = 0
        for _, e in ipairs(lista or {}) do tot = tot + (tonumber(e[4]) or 0) end
        if tot <= 0 then return nil end
        local r = math.random() * tot
        for _, e in ipairs(lista) do
            r = r - (tonumber(e[4]) or 0)
            if r <= 0 then return e end
        end
        return lista[#lista]
    end
    local res = {}
    if T.ouro then res[#res + 1] = { "Money", sorteio(T.ouro[1], T.ouro[2]) } end
    if T.dog then res[#res + 1] = { "DogCoin", sorteio(T.dog[1], T.dog[2]) } end
    local e1 = pick(T.itens); if e1 then res[#res + 1] = { e1[1], sorteio(e1[2], e1[3]) } end
    if nSlots >= 4 then local e2 = pick(T.itens); if e2 then res[#res + 1] = { e2[1], sorteio(e2[2], e2[3]) } end end
    local antes = nLog < 6 and conteudo(cont) or nil
    local ok = true
    for i = 1, nSlots do
        local sl = P.safe(function() return arr[i] end)
        if sl then
            local r = res[i]
            if r then ok = escreverSlot(sl, r[1], r[2]) and ok else ok = escreverSlot(sl, "None", 0) and ok end
        end
    end
    if antes then
        nLog = nLog + 1
        P.log(string.format("lixo: (%s) %s tier %d, %d slots: [%s] -> [%s] %s", tostring(origem), tostring(lot), t, nSlots, antes, conteudo(cont), ok and "" or "(escrita falhou)"))
    end
end

local function refazer(modelo, origem, ator)
    if not P.valid(modelo) then return end
    local k = P.safe(function() return modelo:GetAddress() end)
    if k and feitos[k] and P.agora() - feitos[k] < 5 then return end
    if k then feitos[k] = P.agora() end
    if P.safe(function() return modelo.bOpened end) == true then return end
    pcall(xpBau, modelo, ator)                               -- +1/+5 XP de Dungeon Master por bau aberto
    -- pilha de lixo (Junk): rework proprio; ponto de lixo da pesca (Salvage/FishingJunkSpot): loot do jogo, sem troca por bau
    local lot = loteriaDoBau(modelo)
    if not lot and P.valid(ator) then lot = loteriaDoBau(ator) end
    local cls = P.valid(ator) and (P.safe(function() return ator:GetClass():GetFName():ToString() end) or "") or ""
    local clsM = P.safe(function() return modelo:GetClass():GetFName():ToString() end) or ""
    local ehJunkCls = tostring(cls):find("RequiredLongHold_Junk", 1, true) ~= nil or tostring(clsM):find("RequiredLongHold_Junk", 1, true) ~= nil
    if (type(lot) == "string" and lot:find("^Junk_")) or ehJunkCls then
        pcall(refazerLixo, modelo, ator, lot or "Junk_?", origem)
        return
    end
    if (type(lot) == "string" and (lot:find("^Salvage_") or lot:find("FishingJunk", 1, true)))
        or tostring(cls):find("FishingJunkSpot", 1, true) then
        return
    end
    if P.cfg.bauTier == false then return end
    -- Dungeon rewards have their own tier/economy. Ordinary items, even all of them,
    -- do not establish that this is a world chest. Use native names, not coordinates.
    local function namedDungeon(v) return type(v)=="string" and v:find("Dungeon",1,true)~=nil end
    if namedDungeon(lot) then return end
    for _,obj in ipairs({modelo,ator}) do
        if P.valid(obj) and (namedDungeon(txtBau(P.safe(function()return obj.CachedFieldLotteryName end)))
            or namedDungeon(txtBau(P.safe(function()return obj.FieldLotteryName end)))
            or namedDungeon(txtBau(P.safe(function()return obj:GetMapObjectId()end)))) then return end
    end
    local t = P.bauTier or 1
    local G = gruposDo(t)
    if not G then return end
    local cm = P.safe(function() return modelo:GetItemContainerModule() end)
    local cont = cm and (P.safe(function() return cm:GetContainer() end) or P.safe(function() return cm.TargetContainer end))
    if not P.valid(cont) then return end
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local nSlots = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    if nSlots == 0 then return end
    local mundo, estranho = ehBauDoMundo(arr)
    if not mundo then
        if nIgn < 5 then nIgn = nIgn + 1; P.log("baus: (" .. origem .. ") nao e bau do mundo (" .. tostring(estranho) .. "), loot original mantido") end
        return
    end
    local tipo, grau, campo, elemental = identidade(modelo, ator)
    elemental = elemental or (k and elementais[k])
    if elemental then grau = 6 end
    local mult = (DB.elemental or {})[campo] or (DB.multiplicador or {})[grau] or 1
    local camp, tes = (DB.acampamento or {})[campo], (DB.tesouro or {})[campo]
    if camp then mult = camp end                                          -- acampamento: gold/dog coins = 5x um bau do mundo do tier
    if tes then mult = 1 end                                              -- tesouro: N baus do mundo (abaixo)
    local mestre = 1                                                       -- maestria Dungeon Master (do jogador que abriu o bau)
    if P.maestria then
        local uid
        if P.maestria.uidDeAtor then uid = P.maestria.uidDeAtor(ator) end
        if not uid and P.maestria.uidPerto then uid = P.maestria.uidPerto(modelo) end
        mestre = (P.maestria.multDe and P.maestria.multDe(uid, "masmorra")) or (P.maestria.mult and P.maestria.mult("masmorra")) or 1
    end
    mult = mult * mestre
    if k then elementais[k] = nil end
    local soEsferas, temEsfera = true, false
    for i = 1, nSlots do
        local id = P.safe(function() return arr[i]:GetItemId().StaticId:ToString() end)
        if id and id:find("^PalSphere") then temEsfera = true
        elseif id and id ~= "None" then soEsferas = false end
    end
    if tipo == "P" or (soEsferas and temEsfera) then
        for _, e in ipairs((DB.tiers[t] or {}).W or {}) do
            if e[5] == 1 and e[1]:find("^PalSphere") then
                escreverSlot(arr[1], e[1], DB.esferaChao or e[2])
                for i = 2, nSlots do escreverSlot(arr[i], "None", 0) end
                return
            end
        end
    end
    local antes = nLog < 6 and conteudo(cont) or nil
    -- sorteio de cada slot da tabela
    local res = {}
    local regionalEntry
    for _, slot in ipairs(G.ordem) do
        local e = sortearSlot(G.g[slot])
        if e and slot >= 5 and e[1]:find("^Blueprint_") then      -- diagrama lendario: chance pelo grau do bau e pela dificuldade
            local c = (DB.esqChance or {})[tonumber(grau) or 1] or 100
            if math.random() * 100 >= c then
                e = nil
                for _, x in ipairs(G.g[slot] or {}) do if x[1] == "Money" then e = x; break end end
            end
        end
        if e then
            local mn, mx = tonumber(e[2]) or 1, tonumber(e[3]) or 1
            local q = (mx > mn) and math.random(mn, mx) or mn
            local m = (e[1]:find("^PalSphere") or e[1]:find("^Blueprint_")) and 1 or mult
            if camp and not (e[1] == "Money" or e[1] == "DogCoin") then m = 1 end
            if tes and not e[1]:find("^Blueprint_") then m = tes * ((e[1] == "Money" or e[1] == "DogCoin") and mestre or 1) end   -- inclusive esferas
            local pr = prioridade(slot, e[1])
            if camp then                                                   -- bau de acampamento tem so 4 slots: mapa, gold, dog coin e um item
                if e[1] == "Money" and slot == 3 then pr = 1
                elseif e[1] == "DogCoin" then pr = 2
                elseif pr == 1 then pr = 3
                elseif pr == 2 then pr = 4 end
            end
            res[#res + 1] = { id = e[1], q = math.max(1, math.floor(q * m + 0.5)), p = pr }
            if slot == 6 and e[1]:find("^Blueprint_") then regionalEntry=res[#res] end
        end
    end
    if camp and DB.mapas then                                              -- acampamento: sempre vem um mapa do tesouro (lendario +1% por tier)
        local lend = 10 + (DB.mapaLendarioPorTier or 1) * (t - 1)
        local outros = (100 - lend) / math.max(1, #DB.mapas - 1)
        local r, mapa = math.random() * 100, DB.mapas[1][1]
        for i, mp in ipairs(DB.mapas) do
            local peso = (i == #DB.mapas) and lend or outros
            r = r - peso
            if r <= 0 then mapa = mp[1]; break end
        end
        res[#res + 1] = { id = mapa, q = 1, p = 0 }
    end
    local ex = tes and (DB.tesouroExtra or {})[campo]
    if ex then res[#res + 1] = { id = ex[1], q = ex[2], p = 0 } end        -- raro: passive reroll; lendario: passive enhancer
    table.sort(res, function(a, b) return a.p < b.p end)
    local regionalItem, regionalCount
    if regionalEntry and nSlots>=#res and equivalentSlots(G.g) then
        local rok, reg = pcall(regiaoDoBau,modelo,ator,lot,campo,tipo,grau,elemental,camp,tes)
        if rok and reg then regionalItem,regionalCount=regionalW6Pick(regionalEntry,nSlots,#res,reg,grau,math.random) end
    end
    local ok = true
    for i = 1, math.min(nSlots, #res) do
        local sl = P.safe(function() return arr[i] end)
        if sl then
            local wrote
            if regionalItem and res[i]==regionalEntry then
                -- No currency/mastery multiplier on materials. Preserve the stock blueprint
                -- if the native setter rejects the regional item; every other slot is unchanged.
                local completed, accepted=pcall(escreverSlot,sl,regionalItem,regionalCount)
                wrote=completed and accepted and P.num(P.safe(function() return sl:GetStackCount() end))==regionalCount
            end
            if not wrote then wrote=escreverSlot(sl,res[i].id,res[i].q) end
            ok=wrote and ok
        end
    end
    if antes then
        nLog = nLog + 1
        P.log(string.format("baus: (%s) tier %d, %d slots, campo=%s grau=%s elemental=%s mult=%s: [%s] -> [%s] %s", origem, t, nSlots, tostring(campo), tostring(grau), tostring(elemental == true), tostring(mult), antes, conteudo(cont), ok and "" or "(escrita falhou)"))
    end
end
P.bauRefazer = refazer

-- gancho: o pedido de abrir chega no modelo do bau (servidor = voce, em single player). Reserva: o ator do bau.
pcall(RegisterHook, "/Script/Pal.PalMapObjectTreasureBoxModel:RequestOpen_ServerInternal", function(self)
    pcall(refazer, self:get(), "abrir")
end)
local camposMapa = {}
if P.mapa and P.mapa.paraCada then P.mapa.paraCada(function(x, y, cat)
    if cat[1] == "enemy_camp" then camposMapa[#camposMapa + 1] = { x, y } end
end) end
pcall(RegisterHook, "/Script/Pal.PalMapObjectTreasureBox:OnReceiveOpenInServer", function(self, modelo)
    pcall(function() refazer(modelo:get(), "ator", self:get()) end)
    pcall(function()
        local ator, m = self:get(), modelo:get()
        local _, _, campo = identidade(m, ator)
        if not (campo and DB.acampamento and DB.acampamento[campo] and P.conquerer) then return end
        local pos = ator:K2_GetActorLocation()
        local x, y = (P.num(pos.X) or 0) / 100, (P.num(pos.Y) or 0) / 100
        local melhor, dist = nil, 120 * 120
        for _, p in ipairs(camposMapa) do
            local d = (p[1] - x)^2 + (p[2] - y)^2
            if d < dist then melhor, dist = p, d end
        end
        if melhor then P.conquerer.registrar("enemy_camp", string.format("%d:%d", melhor[1], melhor[2]), 2) end
    end)
end)
P.log("baus: troca de loot ao abrir ligada (" .. #DB.tiers .. " tiers)")
