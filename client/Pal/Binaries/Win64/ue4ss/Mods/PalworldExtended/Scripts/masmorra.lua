-- Masmorras e oil rigs: as recompensas seguem o SEU nivel.
-- O launcher grava cada uma no tier do nivel base (garantido mesmo sem este arquivo) e gera dados_masmorra.lua com os
-- tiers. Aqui: com um chefe (BOSS_*) perto, as linhas PWE_DG_*_B/E (bau do chefe e bau especial de TODAS as masmorras)
-- sao reescritas para o tier do jogador; as PWE_DG_*_O (bau final dos oil rigs) seguem o seu nivel. So reescreve quando o
-- tier muda; busca de 2 em 2 s, so nos chefes ja registrados (nada de FindAllOf). Baus do mundo (PWE_DG_*_W, de
-- dados_baus.lua) tambem seguem o seu nivel.
local P = PWE
local ok, D = pcall(require, "dados_masmorra")
if not ok or type(D) ~= "table" or type(D.tiers) ~= "table" then return end
local okB, DB = pcall(require, "dados_baus")                 -- baus do mundo (tiers pelo seu nivel)
if not okB or type(DB) ~= "table" or type(DB.tiers) ~= "table" then DB = nil end

P.masmorra = { tier = nil, nivel = nil, linhas = 0, tierOil = nil, tierBau = nil }
local Mz = P.masmorra
local chefes = {}
P.aoTrocar(chefes)
local PERTO = 12000          -- 120 m

P.ouvintesNPC[#P.ouvintesNPC + 1] = function(ator)
    local id = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter.SaveParameter.CharacterID:ToString() end)
    if type(id) == "string" and id:find("^BOSS_") then
        chefes[P.safe(function() return ator:GetAddress() end) or tostring(ator)] = ator
    end
end

local function tierDe(nivel, lims)
    lims = lims or D.limites
    for i, lim in ipairs(lims) do
        if nivel <= lim then return i end
    end
    return #lims
end

local function mmMasm() return (P.maestria and P.maestria.mult and P.maestria.mult("masmorra")) or 1 end
local MM_ITENS = { Money = true, DogCoin = true, LvUP_01 = true }
local DG_RECOMPENSA = D.recompensa or 3      -- bau do chefe e bau especial das masmorras: 3x o que o launcher grava (oil rig nao)
-- uma escrita por linha (antes: 4 pcall com closure por linha, milhares de linhas por troca de tier) e FName guardado por item
local fnomes = {}
local function escreverLinha(row, item, mn, mx, peso)
    local fn = fnomes[item]
    if not fn then fn = FName(item); fnomes[item] = fn end
    row.StaticItemId = fn
    row.MinNum = mn
    row.MaxNum = mx
    row.WeightInSlot = peso
end
-- Only plain keys survive callbacks. Never retain UE row pointers.
-- Keep only immutable names and a numeric identity, never UE objects or tier values.
local catalog
local lottery = {}
P.aoTrocar(lottery)
function P.startupRanchKeys(address)
    if address and address~=0 and lottery.address==address and lottery.world==P.geracao
       and lottery.keys and #lottery.keys.R>0 then return lottery.keys.R end
end
local function scanLottery(dt,tipos,write)
    local keys={W={},S={},B={},E={},O={},R={}}
    local okL=pcall(function()
        dt:ForEachRow(function(nome,row)
            local key=nome
            if type(key)~="string" then
                local okN,r=pcall(nome.ToString,nome)
                if not okN or type(r)~="string" then return end
                key=r
            end
            local prefix=key:sub(1,7)
            if prefix=="PWE_RS_" then keys.R[#keys.R+1]=key
            elseif prefix=="PWE_DG_" then
                local tipo,idx=key:match("^PWE_DG_.-_([BEOWS])_(%d+)$")
                if tipo then
                    local group=keys[tipo]
                    group[#group+1]=key
                    if tipos[tipo] then write(key,row,tipo,idx) end
                end
            end
        end)
    end)
    return okL,keys
end
-- Prepare names only, while waiting for the save identity. Never postpone tier writes.
local function reuseCatalog(dt,address)
    if not catalog or catalog.address~=address then return false end
    for _,group in pairs(catalog.keys) do
        if #group>0 then
            if not dt:FindRow(group[1]) or not dt:FindRow(group[#group]) then return false end
        end
    end
    lottery.keys,lottery.address,lottery.world=catalog.keys,address,P.geracao
    P.log("StartupV4 lottery reused "..#lottery.keys.R)
    return true
end
local function warmLottery()
    if lottery.tried or lottery.keys or P.carregando or not P.mundoDesde then return end
    local age=P.t-P.mundoDesde
    if age<1.5 or age>4 then return end
    lottery.tried=true
    local dt=StaticFindObject("/Game/Pal/DataTable/Item/DT_ItemLotteryDataTable.DT_ItemLotteryDataTable")
    if not P.valid(dt) then return end
    local address=dt:GetAddress()
    if not address or address==0 then return end
    local okReuse,reused=pcall(reuseCatalog,dt,address)
    if okReuse and reused then return end
    catalog=nil
    local start=os.clock()
    local ok,keys=scanLottery(dt,{})
    if ok and #keys.W>0 and #keys.B>0 and #keys.O>0 and #keys.R>0 then
        lottery.keys,lottery.address,lottery.world=keys,address,P.geracao
        catalog={keys=keys,address=address}
        P.log(string.format("StartupV4 lottery ready %.1f ms",1000*(os.clock()-start)))
    end
end
local function aplicarOriginal(t, tipos, fonte)
    local mm = mmMasm()
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Item/DT_ItemLotteryDataTable.DT_ItemLotteryDataTable") end)
    if not P.valid(dt) then return false end
    local T = (fonte or D).tiers[t]
    local n = 0
    local function write(s,row,tipo,idx)
            local v = tipo and tipos[tipo] and T[tipo] and T[tipo][tonumber(idx)]
            if v then
                local item, mn, mx, peso = v[1], v[2], v[3], v[4]
                if fonte == DB then
                    local campo = s:match("^PWE_DG_(.-)_Grade%d+_[WS]_%d+$") or s:match("^PWE_DG_(.-)_[WS]_%d+$")
                    if DB.chao and DB.chao[campo] then
                        if v[5] == 1 then item, mn, mx = T.W[1][1], DB.esferaChao, DB.esferaChao
                        else item, mn, mx, peso = "None", 0, 0, 0 end
                    elseif tipo == "W" then
                        local grau = tonumber(s:match("_Grade(%d+)_W_")) or 1
                        local mult = (DB.elemental or {})[campo] or (DB.multiplicador or {})[grau] or 1
                        local camp, tes = (DB.acampamento or {})[campo], (DB.tesouro or {})[campo]
                        if item:find("^Blueprint_") then                       -- diagrama: sem multiplicador; chance por grau/dificuldade
                            local c = (DB.esqChance or {})[(DB.elemental or {})[campo] and 6 or grau] or 100
                            peso = peso * c / 100
                        elseif tes then                                        -- drop do mapa do tesouro: N baus do mundo (inclusive as esferas)
                            mn, mx = mn * tes, mx * tes
                        elseif not item:find("^PalSphere") then
                            if camp then mult = (item == "Money" or item == "DogCoin") and camp or 1 end   -- acampamento: gold/dog coins = 5x
                            mn, mx = mn * mult, mx * mult
                            if item == "Money" and v[5] >= 5 and v[5] <= 7 then   -- filler dos slots de diagrama: completa o sorteio
                                local c = (DB.esqChance or {})[(DB.elemental or {})[campo] and 6 or grau] or 100
                                peso = 100 - c
                            end
                        end
                    end
                elseif (tipo == "B" or tipo == "E") and DB then
                    local WT = DB.tiers[P.bauTier or 1]
                    if WT and ((tipo == "B" and (v[5] == 6 or v[5] == 7)) or tipo == "E") then
                        for _, e in ipairs(WT.W or {}) do
                            if e[1] == item and (e[5] == 3 or e[5] == 4) then mn, mx = e[2] * 7, e[3] * 7; break end
                        end
                    end
                end
                if not fonte and MM_ITENS[item] and (tipo == "B" or tipo == "E" or tipo == "O") then
                    local f = mm * ((tipo == "B" or tipo == "E") and DG_RECOMPENSA or 1)
                    if f ~= 1 then
                        mn = math.min(2100000000, math.floor(mn * f + 0.5))          -- maestria Dungeon Master tambem vale no bau do chefe / oil rig
                        mx = math.min(2100000000, math.floor(mx * f + 0.5))
                    end
                end
                -- nunca passa da pilha do item: slot acima disso derruba o jogo ao criar o bau ("FailedContainerOverflowItemsInSlot")
                local topo = (item == "Money" or item == "DogCoin") and 999999999 or 999999
                if mn > topo then mn = topo end
                if mx > topo then mx = topo end
                pcall(escreverLinha, row, item, mn, mx, peso)
                n = n + 1
            end
    end
    local address=P.safe(function()return dt:GetAddress()end)
    if not lottery.keys and address and address~=0 then pcall(reuseCatalog,dt,address) end
    local keys=lottery.keys
    if address and address~=0 and keys and lottery.address==address and lottery.world==P.geracao then
        local ok=pcall(function()
            for tipo,on in pairs(tipos) do
                if on and #keys[tipo]==0 then error("missing group") end
                if on then
                    for _,key in ipairs(keys[tipo]) do
                        local row=dt:FindRow(key)
                        if not row then error("missing row") end
                        write(key,row,tipo,key:match("_(%d+)$"))
                    end
                end
            end
        end)
        if ok and n>0 then
            Mz.linhas=n
            P.log("StartupV2 dungeon indexed "..n)
            return true
        end
        -- A full replay is safe: writes derive from tier data, not current values.
        catalog=nil
        lottery.keys=nil
        n=0
    end
    local okL
    okL,keys=scanLottery(dt,tipos,write)
    if okL and n>0 then
        lottery.keys,lottery.address,lottery.world=keys,address,P.geracao
        if address and address~=0 and #keys.R>0 then catalog={keys=keys,address=address} end
        P.log("StartupV2 lottery scan ranch="..#keys.R)
    end
    Mz.linhas = n
    return okL and n > 0
end

-- Only the existing B/E tier transition is eligible. Oil rig and world
-- phases are literally unchanged. UE4SS FindRow is read/weight-write scoped.
local dgRegionalOk,dgRegional=pcall(require,"dungeon-regional-runtime")
local dgRegionalLast
local function dgRegionalName(v)
    if type(v)=="string" then return v end
    return P.safe(function()return v.Key:ToString()end) or P.safe(function()return v:ToString()end)
end
local function aplicar(t,tipos,fonte)
    if fonte or not tipos.B or not dgRegionalOk or type(dgRegional)~="table" then return aplicarOriginal(t,tipos,fonte) end
    local dt=P.safe(function()return StaticFindObject("/Game/Pal/DataTable/Item/DT_ItemLotteryDataTable.DT_ItemLotteryDataTable")end)
    if not P.valid(dt) then return aplicarOriginal(t,tipos,fonte) end
    local grades={}
    local en=P.safe(function()return StaticFindObject("/Script/Pal.EPalMapObjectTreasureGradeType")end)
    if P.valid(en) then pcall(function()en:ForEachName(function(n,v)
        local g=n:ToString():match("Grade%d+$"); if g and type(v)=="number" then grades[v]=g end
    end)end)end
    local gates=P.safe(function()return StaticFindObject("/Game/Pal/DataTable/Common/DT_FieldLotteryNameDataTable.DT_FieldLotteryNameDataTable")end)
    -- Native DataTables may be recreated on a world reload independently of the Lua module.
    local address=P.safe(function()return dt:GetAddress() end)
    local io={tableKey=type(address)=="number" and address>0 and address%1==0 and address or nil}
    function io.gate(field)
        if not P.valid(gates) then return false end
        local row=P.safe(function()return gates:FindRow(field)end)
        return row~=nil and P.safe(function()return P.num(row.ItemSlot1_ProbabilityPercent)==60 and P.num(row.ItemSlot2_ProbabilityPercent)==60 end)==true
    end
    function io.read(key)
        local row=P.safe(function()return dt:FindRow(key)end)
        if row==nil then return end
        return P.safe(function()
            local v=row.TreasureBoxGrade
            local grade=grades[P.num(v)] or (dgRegionalName(v) or ""):match("Grade%d+$")
            return {field=dgRegionalName(row.FieldName),grade=grade,slot=P.num(row.SlotNo),
                item=dgRegionalName(row.StaticItemId),min=P.num(row.MinNum),max=P.num(row.MaxNum),weight=P.num(row.WeightInSlot)}
        end)
    end
    function io.write(key,w)
        local row=dt:FindRow(key)
        if row==nil then error("regional_row_missing") end
        row.WeightInSlot=w
    end
    local yes,status=dgRegional.run(io,D.tiers[t],t,function()return aplicarOriginal(t,tipos,fonte)end)
    if status~=dgRegionalLast then
        dgRegionalLast=status
        P.log("masmorra: regional B "..tostring(status))
    end
    return yes
end

local function vetor(a)
    local v = P.safe(function() return a:K2_GetActorLocation() end)
    if not v then return nil end
    return P.num(P.safe(function() return v.X end)), P.num(P.safe(function() return v.Y end)), P.num(P.safe(function() return v.Z end))
end

local batidas = 0
-- tier dos baus da ultima sessao: aplicado logo na primeira batida, antes do nivel do jogador ser lido, para os baus que
-- aparecem nos primeiros segundos ja nascerem com o loot certo (antes ficavam com o tier 1 do pak ate o mod ler o nivel)
-- POR SAVE (antes era um arquivo unico: abrir o jogo em outro mundo gerava as esferas/baus do chao com o tier do mundo anterior)
local salvo, salvoId, cedoFeito, ARQ_TIER = {}, nil, false, nil
local function carregarSalvo()
    local id = P.saveId and P.saveId()
    if not id then return false end
    if salvoId ~= id then
        salvoId = id
        ARQ_TIER = P.MODS .. "/PWE_baus_tier_" .. id .. ".lua"
        salvo = P.lerArquivoLua(ARQ_TIER) or {}
        cedoFeito = false
        Mz.tierBau = nil               -- outro mundo: o tier aplicado ate aqui era do mundo anterior
    end
    return true
end
function P.masmorraTick()
    batidas = batidas + 1
    local okSave,hasSave=pcall(carregarSalvo)
    if okSave and not hasSave and not lottery.keys and not lottery.tried then pcall(warmLottery) end
    if not cedoFeito and DB and salvoId and tonumber(salvo.tier) then
        cedoFeito = true
        if aplicar(tonumber(salvo.tier), { W = true, S = true }, DB) then
            Mz.tierBau = tonumber(salvo.tier)
            P.bauTier = Mz.tierBau
            P.log("masmorra: baus no tier " .. salvo.tier .. " da ultima sessao (antes de ler o nivel)")
        end
    end
    if P.cfg and P.cfg.drops_chefe == true and batidas % 40 == 10 and P.dgSkinTick then pcall(P.dgSkinTick) end   -- DESLIGADO por padrao (suspeito de crash): P.cfg.drops_chefe = true liga      -- a cada 10 s: chefe derrotado -> chance de diagrama de skin
    if batidas % 120 == 20 and P.dgTempoTick then pcall(P.dgTempoTick) end   -- a cada 30 s (percorre todas as masmorras)
    if batidas % 8 ~= 0 then return end                                -- a cada 2 s
    -- oil rigs: pelo SEU nivel
    local Pl = P.nivelJogador()
    if Pl then
        local to = tierDe(Pl)
        if to ~= Mz.tierOil or Mz.mmOil ~= mmMasm() then
            Mz.tierOil = to
            Mz.mmOil = mmMasm()
            if aplicar(to, { O = true }) then P.log(string.format("masmorra: oil rigs no tier %d (seu nivel %d)", to, Pl)) end
        end
        if DB then
            local tb = tierDe(Pl, DB.limites)
            if tb ~= Mz.tierBau then
                Mz.tierBau = tb
                P.bauTier = tb
                if aplicar(tb, { W = true, S = true }, DB) then
                    P.log(string.format("masmorra: baus do mundo no tier %d (seu nivel %d)", tb, Pl))
                    salvo.tier = tb
                    if ARQ_TIER then pcall(P.gravarArquivoLua, ARQ_TIER, salvo) end
                end
            end
        end
    end
    local pc = P.controle()
    local eu = pc and P.safe(function() return pc.Pawn end)
    local x, y, z = nil, nil, nil
    if P.valid(eu) then x, y, z = vetor(eu) end
    if not x then return end
    local melhor, dist = nil, PERTO * PERTO
    for k, a in pairs(chefes) do
        if not P.valid(a) then
            chefes[k] = nil
        else
            local ax, ay, az = vetor(a)
            if ax then
                local d = (ax - x) ^ 2 + (ay - y) ^ 2 + (az - z) ^ 2
                if d < dist then melhor, dist = a, d end
            end
        end
    end
    local Pl = P.nivelJogador() or 0
    local nivel
    if melhor then
        if Pl <= 0 then return end
        nivel = Pl                                          -- recompensa pelo nivel do jogador, independente do chefe
    elseif Pl > 0 and z < -30000 then
        nivel = Pl                                           -- dentro de uma masmorra sem chefe registrado: segue o SEU nivel
    else
        return
    end
    local t = tierDe(nivel)
    Mz.nivel = nivel
    if t == Mz.tier and Mz.moedaTier == P.bauTier and Mz.mmBoss == mmMasm() then Mz.baixarEm = nil; return end
    -- reescrever a tabela de loteria inteira e pesado (milhares de linhas): sobe de tier na hora, mas so desce depois
    -- de 60 s sem chefe de tier maior por perto (evita reescrever a cada 2 s quando ha chefes de tiers diferentes)
    if Mz.tier and t < Mz.tier then
        if not Mz.baixarEm then Mz.baixarEm = P.agora() + 60; return end
        if P.agora() < Mz.baixarEm then return end
    end
    Mz.baixarEm = nil
    if aplicar(t, { B = true, E = true }) then
        Mz.moedaTier = P.bauTier
        Mz.mmBoss = mmMasm()
        Mz.tier = t
        P.log(string.format("masmorra: jogador nivel %d -> recompensas tier %d (%d linhas)", nivel, t, Mz.linhas))
        P.aviso(string.format("Boss reward tier %d (player level %d)", t, nivel), 4,false,{kind="loot",phase="result"})
    else
        P.log("masmorra: nao consegui reescrever a tabela de loteria (tier " .. t .. ")")
        Mz.tier = t                                                    -- nao insiste a cada 2 s
    end
end

-- ===================================================================== masmorras sempre abertas
-- Todo ponto de masmorra passa a abrir sempre (chance 100%), a masmorra nao some enquanto o chefe estiver vivo e,
-- depois que ela some (chefe derrotado), volta em D.reset segundos reais. Os intervalos do jogo sao em tempo do
-- jogo; a conversao para segundos reais e medida ao vivo (primeira masmorra nova que aparecer).
local RESET = tonumber(D.reset) or 0
local DG = { fator = 60.0, calibrado = false, vistos = {}, carga = true, marcadores = 0, estendidas = 0, ticksSeg = nil }
Mz.dg = DG
local GRANDE = 10000000.0
local cdoModelo = nil
local function restante(m, pc)
    if not P.valid(cdoModelo) then cdoModelo = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalDungeonInstanceModel") end) end
    if not P.valid(cdoModelo) then return nil end
    return P.num(P.safe(function() return cdoModelo:CalcDisappearRemainSeconds(pc, m:GetDisappearTimeAt()) end))
end
local function guidTxt(g)
    return table.concat({ tostring(P.num(P.safe(function() return g.A end)) or 0), tostring(P.num(P.safe(function() return g.B end)) or 0),
        tostring(P.num(P.safe(function() return g.C end)) or 0), tostring(P.num(P.safe(function() return g.D end)) or 0) }, "-")
end
-- So as masmorras TEMPORARIAS (as que somem sozinhas: DisappearInterval original > 0) viram "sempre abertas".
-- As fixas (Sealed Realms) tem outro comportamento no jogo (nunca somem; sem chefe, ficam vazias) e mexer nos
-- intervalos delas fazia a entrada sumir do mundo. Os valores originais sao lidos uma vez, antes de qualquer ajuste.
DG.origMarc = DG.origMarc or {}
DG.vistosAd = DG.vistosAd or {}
local logouMarc = false
local marcEst = nil           -- gravacao em fatias: { pos, n, fixos, resumo }
local function ajustarMarcadores(sub, orcMs)
    local est = marcEst
    if not est then est = { pos = 0, n = 0, fixos = 0, resumo = {} }; marcEst = est end
    local resumo = est.resumo
    local idx, parou, t0 = 0, false, os.clock()
    pcall(function()
        sub.MarkerPointDataMap:ForEach(function(k, v)
            idx = idx + 1
            if idx <= est.pos or parou then return end
            if orcMs and (os.clock() - t0) * 1000 > orcMs then parou = true; return end
            est.pos = idx
            local d = v:get()
            local sp = d.SpawnParameter
            local kk = tostring(P.safe(function() local x = k:get(); return x.ToString and x:ToString() or guidTxt(x) end) or k)
            local o = DG.origMarc[kk]
            if not o then
                o = { di = P.num(P.safe(function() return sp.DisappearInterval end)) or 0,
                      ri = P.num(P.safe(function() return sp.RespawnInterval end)) or 0,
                      rp = P.num(P.safe(function() return sp.RespawnProbability end)) or 0 }
                DG.origMarc[kk] = o
                local r = string.format("%g/%g/%g", o.rp, o.di, o.ri)
                resumo[r] = (resumo[r] or 0) + 1
            end
            if o.di > 0 and o.di < GRANDE then
                sp.RespawnProbability = 100.0
                sp.DisappearInterval = GRANDE
                if RESET > 0 then sp.RespawnInterval = math.max(0.01, RESET / DG.fator) end
                est.n = est.n + 1
            else
                est.fixos = est.fixos + 1
            end
        end)
    end)
    if parou then return false end
    marcEst = nil
    local n, fixos = est.n, est.fixos
    DG.marcadores = n
    if not logouMarc and (n + fixos) > 0 then
        logouMarc = true
        local t = {}
        for r, c in pairs(resumo) do t[#t + 1] = c .. "x " .. r end
        P.log(string.format("masmorra: %d marcadores ajustados, %d fixos intocados (originais chance/some/volta: %s)", n, fixos, table.concat(t, ", ")))
    end
    return true
end
local function estender(m, pc, r)
    local t = P.safe(function() return m.DisappearTimeAt end)
    if t == nil then return end
    local ticks = P.num(P.safe(function() return t.Ticks end))
    -- sem hora de sumir (0) = masmorra fixa / Sealed Realm: nao mexe (somar tempo a 0 criava uma hora de sumir no
    -- passado e a entrada desaparecia do mundo)
    if not ticks or ticks <= 0 then return end
    if not DG.ticksSeg then                                   -- mede quantos ticks valem 1 s real
        local teste = 36000000000
        if not pcall(function() t.Ticks = ticks + teste end) then return end
        local r2 = restante(m, pc)
        if r2 and r and r2 > r then DG.ticksSeg = teste / (r2 - r) end
        return
    end
    pcall(function() t.Ticks = ticks + math.floor(DG.ticksSeg * 7200) end)   -- +2 h reais
    DG.estendidas = DG.estendidas + 1
end
local subCache = nil
local marcPend, marcChain = false, false
local function marcContinuar()
    marcChain = false
    if not marcPend then return end
    if P.carregando then marcChain = true; ExecuteWithDelay(2000, function() ExecuteInGameThread(marcContinuar) end); return end
    if not P.valid(subCache) then marcPend = false; marcEst = nil; return end
    local ok, fim = pcall(ajustarMarcadores, subCache, 15)
    if not ok then P.log("masmorra: erro nos marcadores: " .. tostring(fim)); marcPend = false; marcEst = nil; return end
    if fim then marcPend = false
    else marcChain = true; ExecuteWithDelay(250, function() ExecuteInGameThread(marcContinuar) end) end
end
P.aoNovoMundo(function() marcEst = nil; marcPend = false end)
function P.dgTempoTick()
    if not P.valid(subCache) then
        if P.agora() < (DG.subTenta or 0) then return end
        DG.subTenta = P.agora() + 60
        subCache = P.safe(function() return FindFirstOf("PalDungeonWorldSubsystem") end)
    end
    local sub = subCache
    local pc = P.controle()
    if not (P.valid(sub) and P.valid(pc)) then return end
    if DG.carga and not DG.orig then                             -- intervalo original do jogo (antes de mexer)
        pcall(function()
            sub.MarkerPointDataMap:ForEach(function(_, v)
                if DG.orig then return end
                local x = P.num(P.safe(function() return v:get().SpawnParameter.DisappearInterval end))
                if x and x > 0 and x < GRANDE then DG.orig = x end
            end)
        end)
        -- unidade do intervalo: medida pelo tempo restante das masmorras que ja existem (no jogo base: minutos reais).
        local maior = 0
        pcall(function()
            sub.InstanceModelMap:ForEach(function(_, v)
                local m = v:get()
                if P.valid(m) and P.num(P.safe(function() return m:GetBossState() end)) == 0 then
                    local r = restante(m, pc)
                    if r and r > maior then maior = r end
                end
            end)
        end)
        if maior > GRANDE * 0.5 then                            -- masmorra criada com o nosso intervalo grande: conversao exata
            DG.fator = maior / GRANDE
            DG.calibrado = true
        elseif DG.orig and maior > 0 then                        -- senao: minutos reais (padrao), segundos ou minutos do jogo
            for _, u in ipairs({ 60.0 / 45.0, 60.0 }) do
                if maior <= DG.orig * u * 1.1 then DG.fator = u; break end
            end
        end
        P.log(string.format("masmorra: intervalo original %s, maior tempo restante %.0f s -> 1 unidade = %.3f s reais",
            tostring(DG.orig), maior, DG.fator))
    end
    local t0, nMod, nExt = os.clock(), 0, 0
    pcall(function()
        sub.InstanceModelMap:ForEach(function(_, v)
            local m = v:get()
            if not P.valid(m) then return end
            nMod = nMod + 1
            local r = restante(m, pc)
            -- o id so serve para calibrar a conversao de tempo; depois de calibrado (ou sem tempo) nao precisa montar o texto
            local ad = (not DG.calibrado) and P.safe(function() return m:GetAddress() end)
            if ad and not DG.vistosAd[ad] then
                DG.vistosAd[ad] = true
                local id = guidTxt(P.safe(function() return m.DungeonInstanceId end) or {})
                if not DG.vistos[id] then
                    DG.vistos[id] = true
                    -- masmorra criada depois do ajuste: o tempo dela (GRANDE em unidades do jogo) revela a conversao
                    if not DG.carga and r and r > 1000 then
                        DG.fator = r / GRANDE
                        DG.calibrado = true
                        P.log(string.format("masmorra: 1 unidade de tempo do jogo = %.4f s reais", DG.fator))
                    end
                end
            end
            -- so pergunta o estado do chefe das que estao perto de sumir (as demais ja estao "sempre abertas")
            if r and r > 0 and r < 1800 and P.num(P.safe(function() return m:GetBossState() end)) == 0 then estender(m, pc, r) end
        end)
    end)
    DG.passes = (DG.passes or 0) + 1
    local t1 = os.clock()
    local nMarc = P.num(P.safe(function() return sub.MarkerPointDataMap:Num() end))
    local mudouMarc = nMarc ~= nil and nMarc ~= DG.nMarcAntes
    DG.nMarcAntes = nMarc
    local ciclo = nMarc ~= nil and 20 or 20                     -- sem contagem confiavel: a cada 4 min
    -- marcadores: na carga, quando a quantidade muda, ou a cada 10 min (a passada custa ~270 ms)
    if DG.carga or mudouMarc or DG.passes % ciclo == 0 then marcPend = true; marcEst = nil end   -- agora em fatias de 15 ms (antes ~240 ms de uma vez)
    if marcPend and not marcChain then marcContinuar() end   -- marcadores: na carga e a cada 5 min (a passada custa ~270 ms)
    DG.carga = false
end

-- ===================================================================== diagrama de skin ao derrotar o chefe
-- Chefe da masmorra passa de vivo (0) a derrotado (!=0) enquanto o jogo roda: rola 20% + 3% por tier e entrega 1 diagrama aleatorio.
local okS, SK = pcall(require, "dados_skins_bp")
do   -- diagramas das skins so existem com o mod "Palworld Extended Wings" instalado
    local f = io.open("ue4ss/Mods/PalSchema/mods/PWE_amethystarrayU/items/pwe_amethystarrayu_blueprint.json", "r")
    if f then f:close() else okS = false end
end
local estados = {}
local DROPS, salvarDrops = P.progSave("PWE_skins_drops", function(t) t.ids = t.ids or {} end)
math.randomseed(os.time()); math.random(); math.random()
local subSk = nil
-- ---------------------------------------------------------------- drops de chefe (servidor autoritativo)
-- A deteccao da transicao do chefe (0 -> !=0) roda em todo processo, mas QUEM ENTREGA e sempre o processo autoritativo:
--  - single-player / host local: entrega direto ao jogador local;
--  - cliente remoto (amigo): pede ao servidor "drop <uid> <tier>" pela ponte (SC.enviar -> PalboxUI/PWEnetSrv);
--  - servidor dedicado: registra a transicao (gate) e entrega quando o pedido do cliente chega (servcmd "drop"),
--    no contexto DESTE jogador (P.usarJogador) -> AddItem_ServerInternal roda no servidor, como nas recompensas de quest.
local DROP_PEND = {}      -- tier -> hora da transicao vista pelo servidor
local dropViu = false     -- o servidor ja viu alguma transicao? (se nunca ve, aceita o pedido do cliente sem gate)
local ESC_CH = { "PWE_ShieldT1", "PWE_ShieldT2", "PWE_ShieldT3", "PWE_ShieldT4", "Shield_07",
    "Shield_07_God2", "Shield_07_God3", "Shield_07_God4", "Shield_07_God5", "Shield_07_God6", "Shield_07_God7", "Shield_07_God8", "Shield_07_God" }

function P.dropRegistrar(t)
    dropViu = true
    DROP_PEND[math.max(1, math.floor(tonumber(t) or 1))] = os.time()
end

-- o servidor viu um chefe desse tier ser derrotado ha pouco? (consome o registro: 1 pedido por chefe)
function P.dropPendente(t)
    t = math.floor(tonumber(t) or 0)
    local ts = DROP_PEND[t]
    if ts and os.time() - ts <= 30 then DROP_PEND[t] = nil; return true end
    if not dropViu then return true end      -- subsistema de masmorra nao visto no servidor: aceita o pedido do cliente
    return false
end

-- entrega as recompensas de chefe derrotado no tier t para o jogador uid (nil = jogador local / contexto atual)
function P.dropConceder(t, uid)
    t = math.max(1, math.min(#D.tiers, math.floor(tonumber(t) or 1)))
    local antes = P.ctx
    if uid ~= nil then
        local ctx = P.contextoJogador and P.contextoJogador(uid)
        if not ctx then P.log("masmorra: drop para jogador offline: " .. tostring(uid)); return false end
        P.usarJogador(ctx)
    end
    local ok, erro = pcall(function()
        local chance = math.min(100, 20 + 3 * (t - 1))
        local sorte = math.random() * 100 < chance
        -- escudo lendario: tier 1..13 acompanha o tier da masmorra; chance 3% por degrau (3% no 1, 39% no 13)
        local te = math.max(1, math.min(13, math.ceil(t * 13 / #D.tiers)))
        -- diagrama da Plasma Multicutter do tier (1..8 = God, God2..God8); mesma regra de chance dos escudos
        do
            local tm = math.max(1, math.min(8, math.ceil(t * 8 / #D.tiers)))
            if math.random() * 100 < 3 * tm then
                local invm = P.safe(function() return P.controle().PlayerState.InventoryData end)
                local idm = "Blueprint_LaserMiningTool_God" .. (tm == 1 and "" or tostring(tm))
                if P.valid(invm) and pcall(function() invm:AddItem_ServerInternal(FName(idm), 1, false, 0.0, true) end) then
                    P.log("masmorra: diagrama entregue: " .. idm)
                end
            end
        end
        -- asa Skywing do mesmo tier, mesma chance; nao repete (por save)
        if math.random() * 100 < 3 * te then
            local chave = "PWE_SkywingT" .. te
            local ids = DROPS.ids or {}
            local inv1 = P.safe(function() return P.controle().PlayerState.InventoryData end)
            if not ids[chave] and P.valid(inv1) and pcall(function() inv1:AddItem_ServerInternal(FName(chave), 1, false, 0.0, true) end) then
                ids[chave] = true; DROPS.ids = ids; salvarDrops()
                P.log("masmorra: asa entregue: " .. chave)
            end
        end
        if math.random() * 100 < 3 * te then
            local inv0 = P.safe(function() return P.controle().PlayerState.InventoryData end)
            if P.valid(inv0) and pcall(function() inv0:AddItem_ServerInternal(FName(ESC_CH[te]), 1, false, 0.0, true) end) then
                P.log("masmorra: escudo entregue: " .. ESC_CH[te])
            end
        end
        P.log(string.format("masmorra: chefe derrotado (tier %d) -> diagrama de skin %s (%.0f%%)", t, sorte and "SIM" or "nao", chance))
        if P.skinPool then   -- pacote opcional de skins: skin inteira, sem repetir; substitui os diagramas
            if sorte then P.skinPool.masmorra() end
            return
        end
        local extrasMW = {}   -- asas de outros mods detectadas
        if sorte and ((okS and type(SK) == "table" and #SK > 0) or #extrasMW > 0) then
            local inv = P.safe(function() return P.controle().PlayerState.InventoryData end)
            if P.valid(inv) then
                local ids = DROPS.ids or {}
                local livres = {}
                if okS and type(SK) == "table" then for _, nome in ipairs(SK) do if not ids[nome] then livres[#livres + 1] = nome end end end   -- nunca repete
                for _, nome in ipairs(extrasMW) do if not ids[nome] then livres[#livres + 1] = nome end end
                if #livres == 0 then
                    P.log("masmorra: todos os diagramas de skin ja foram entregues neste save")
                else
                    local item = livres[math.random(#livres)]
                    if pcall(function() inv:AddItem_ServerInternal(FName(item), 1, false, 0.0, true) end) then
                        ids[item] = true; DROPS.ids = ids; salvarDrops()
                        P.log("masmorra: diagrama entregue: " .. item .. " (" .. (#livres - 1) .. " restantes)")
                    end
                end
            end
        end
    end)
    if uid ~= nil then P.usarJogador(antes) end
    if not ok then P.log("masmorra: erro ao entregar drop: " .. tostring(erro)) end
    return ok
end

-- chamado quando o chefe da masmorra morre (transicao 0 -> !=0): decide QUEM entrega
function P.dropChefe(t)
    local SC = P.servcmd
    if SC and SC.ehServidor then
        P.dropRegistrar(t)
        P.log("masmorra: chefe derrotado no servidor (tier " .. tostring(t) .. "), aguardando pedido do cliente")
        return
    end
    if SC and SC.clienteRemoto and SC.clienteRemoto() then
        local uid = P.uidJogador and P.uidJogador()
        if uid and SC.enviar and SC.enviar("drop " .. uid .. " " .. math.max(1, math.floor(tonumber(t) or 1))) then
            P.log("masmorra: pedido de drop enviado ao servidor (tier " .. tostring(t) .. ")")
        end
        return
    end
    P.dropConceder(t, nil)
end

local dgDiag = 0
function P.dgSkinTick()
    if not P.valid(subSk) then subSk = P.safe(function() return FindFirstOf("PalDungeonWorldSubsystem") end) end
    if not P.valid(subSk) then
        if dgDiag < 2 then dgDiag = dgDiag + 1; P.log("masmorra: dgSkinTick sem PalDungeonWorldSubsystem (drops de chefe nao detectados neste processo)") end
        return
    end
    if dgDiag < 3 then dgDiag = dgDiag + 1; P.log("masmorra: dgSkinTick ativo (drops_chefe=true)") end
    pcall(function()
        subSk.InstanceModelMap:ForEach(function(_, v)
            local m = v:get()
            if not P.valid(m) then return end
            local ad = P.safe(function() return m:GetAddress() end)
            local est = P.num(P.safe(function() return m:GetBossState() end))
            if not ad or est == nil then return end
            local ant = estados[ad]
            estados[ad] = est
            if ant == 0 and est ~= 0 then
                -- World Conquerer: o gancho OnDeadBoss nao dispara de forma confiavel; esta transicao do estado do chefe e o sinal valido
                if P.dungeonConcluidaDoModelo then pcall(P.dungeonConcluidaDoModelo, m, "derrotado (estado do chefe)") end
                pcall(P.dropChefe, Mz.tier or 1)
            end
        end)
    end)
end

P.log("masmorra: " .. #D.tiers .. " tiers carregados; reaparecem em " .. RESET .. " s")
