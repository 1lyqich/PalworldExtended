-- Coletor da Palbox (mecanica acoplada a Palbox por script, nao e um item construido).
-- A cada 3 s recolhe os itens soltos no chao da base (drops de minerio, arvore, mining/logging site...) e o produto guardado nos
-- sites de producao (PalMapObjectMultiProductModel) e envia tudo para os armazenamentos da base, por grupo de item:
-- bau mais proximo da Palbox, bau da guilda, so baus comuns ou caixa de alimento dos pals (escolha na aba Collector do F10).
-- Os 10 niveis do coletor sao COMPRADOS com ouro (aba Collector do F10), um por vez, e valem para o mundo (sem ligacao com o World Conquerer).
-- Nivel 0 = nao comprado: o coletor fica parado. Preco, itens por rodada (por base) e alcance:
--   1: 50k, 25 | 2: 250k, 100 | 3: 750k, 500 | 4: 3M, 3.000 | 5: 15M, 20.000 | 6: 40M, 60.000 (alcance x1,10)
--   7: 150M, sem limite (x1,15) | 8: 300M (x1,20) | 9: 500M (x1,25) | 10: 900M (x1,30)
-- A cota vale POR BASE e "itens" sao unidades (uma pilha de 40 madeiras conta 40). Pilha maior que a cota e dividida.
--
-- Seguranca:
--  * Modelo descartado: GetTransform/GetActor num modelo ja destruido e erro FATAL do jogo (crash 20/11 18:40). Todo acesso passa por
--    registrado() (o PalMapObjectManager ainda conhece o modelo).
--  * Nunca duplica: o drop/site so e esvaziado depois de o jogo confirmar (bDisposed / leitura de volta); so entao o bau recebe.
--    Toda escrita no bau e conferida de volta (id e quantidade); falha vira AVISO no log.
--  * 4 falhas seguidas ao remover drops desligam o coletor ate reiniciar o jogo (log "coletor: DESLIGADO").
local P = PWE
local C = {}
P.coletor = C

local INF = math.huge
local registrado, gerenteObj                -- registrado(): definido abaixo (usado antes por containerDe)

-- ------------------------------------------------------------ configuracao
local FAIXAS = {                            -- indice = nivel do coletor: { nivel, itens por rodada (por base), multiplicador do alcance, preco em ouro }
    { 1, 25, 1.00, 50000 }, { 2, 100, 1.00, 250000 }, { 3, 500, 1.00, 750000 }, { 4, 3000, 1.00, 3000000 }, { 5, 20000, 1.00, 15000000 },
    { 6, 60000, 1.10, 40000000 }, { 7, INF, 1.15, 150000000 }, { 8, INF, 1.20, 300000000 }, { 9, INF, 1.25, 500000000 }, { 10, INF, 1.30, 900000000 },
}
C.FAIXAS = FAIXAS
local INTERVALO = 12                        -- batidas de 250 ms = 3 s
local ALCANCE_PADRAO = 3500                 -- cm (se o jogo nao informar o alcance da base)
local ORCAMENTO_MS = 30                     -- tempo maximo de uma rodada (o que sobrar vai na proxima, 1 s depois)
local CLASSIFICAR_MS = 6                    -- parte do orcamento para classificar drops
local INDEXAR_MS = 8                        -- parte do orcamento para indexar os slots dos baus
local FATIA = 100                           -- drops classificados por rodada na varredura completa
local ESPERA_MUNDO = 40                     -- s depois de carregar o mundo
local MAX_FALHAS = 4
local RELISTAR_DROPS = 300                  -- s entre varreduras completas (drops novos entram na hora por NotifyOnNewObject)
local RELISTAR_SITES = 300                 -- (sites novos entram por NotifyOnNewObject)
local RELISTAR_BAUS = 600                  -- (baus novos entram por NotifyOnNewObject; os desmontados saem pela revalidacao a cada rodada)
local TTL_POS = 30                          -- s que a posicao de um objeto fica em cache
local TTL_FORA = 120                        -- s que um drop fora do alcance fica sem ser reavaliado

-- grupos de itens (por EPalItemTypeB) e destinos
C.GRUPOS = {
    { id = "food",    nome = "Food",                 desc = "Meat, vegetables, fish, cooked dishes, processed food" },
    { id = "raw",     nome = "Raw materials",        desc = "Ore, stone, wood, monster drops, Pal eggs" },
    { id = "proc",    nome = "Processed materials",  desc = "Ingots, jewelry, processed materials" },
    { id = "consume", nome = "Consumables",          desc = "Seeds, bandages, medicine, tech books, Pal boosters" },
    { id = "ammo",    nome = "Ammo and spheres",     desc = "Bullets, arrows, Pal Spheres, traps, bait" },
    { id = "equip",   nome = "Equipment",            desc = "Weapons, armor, accessories, shields, gliders" },
    { id = "key",     nome = "Key items",            desc = "Pal Souls and other key items: go straight to your key items bag" },
    { id = "other",   nome = "Everything else",      desc = "Schematics, gold and any other type" },
}
C.DESTINOS = { "nearest", "guild", "chest", "feed", "player", "off" }
C.DESTINO_NOME = { nearest = "Nearest chest", guild = "Guild chest", chest = "Chests only", feed = "Pal feed box", player = "Your inventory", off = "Off (leave it)" }
local TIPOB = { [0] = "None", "WeaponMelee", "WeaponBow", "WeaponCrossbow", "WeaponHandgun", "WeaponAssaultRifle", "WeaponSniperRifle",
    "WeaponRocketLauncher", "WeaponShotgun", "WeaponFlameThrower", "WeaponGatlingGun", "WeaponCollectionTool", "WeaponThrowObject",
    "WeaponGrapplingGun", "WeaponMetalDetector", "WeaponFishingRod", "SPWeaponCaptureBall", "SPWeaponDamageTrap", "SPWeaponCaptureTrap",
    "SPWeaponCaptureRope", "ArmorHead", "ArmorBody", "Accessory", "MaterialOre", "MaterialJewelry", "MaterialIngot", "MaterialWood",
    "MaterialStone", "MaterialProccessing", "MaterialMonster", "MaterialPalEgg", "ConsumeBandage", "ConsumeSeed", "ConsumeBullet",
    "ConsumeWazaMachine", "ConsumeTechnologyBook", "ConsumeAncientTechnologyBook", "ConsumeOther", "ConsumeGainStatusPoints",
    "ConsumePalLevelUp", "ConsumePalGainExp", "ConsumePalTalentUp", "ConsumePalRankUp", "ConsumePalRevive", "ConsumePalWorkSuitabilityUp",
    "ConsumePalGainFriendshipPoint", "ConsumeFishingBait", "FoodMeat", "FoodVegetable", "FoodFish", "FoodDishMeat", "FoodDishVegetable",
    "FoodDishFish", "FoodProcessed", "Essential", "Essential_UnlockPlayerFuture", "Essential_BossReward", "Glider", "Shield", "Money",
    "Medicine", "Drug", "MonsterEquipWeapon", "Blueprint", "ReturnToBaseCamp", "Essential_PalGear", "Essential_AdditionalInventory",
    "CaptureItemModifier", "ConsumeTreasureMap", "Essential_Lamp", "Essential_PassiveSkillChange", "ConsumePalAwakening",
    "ConsumePassiveSkillChange", "ConsumeWorldTreeHolyWater" }
local RAW = { MaterialOre = 1, MaterialStone = 1, MaterialWood = 1, MaterialMonster = 1, MaterialPalEgg = 1 }
local PROC = { MaterialJewelry = 1, MaterialIngot = 1, MaterialProccessing = 1 }
local AMMO = { ConsumeBullet = 1, WeaponThrowObject = 1, ConsumeFishingBait = 1, CaptureItemModifier = 1 }
local EQUIP = { ArmorHead = 1, ArmorBody = 1, Accessory = 1, Shield = 1, MonsterEquipWeapon = 1 }
local function grupoDeTipo(nome)
    if not nome then return "other" end
    if nome:find("^Food") then return "food" end
    if RAW[nome] then return "raw" end
    if PROC[nome] then return "proc" end
    if AMMO[nome] or nome:find("^SPWeapon") then return "ammo" end
    if nome:find("^Essential") or nome == "Glider" then return (nome == "Glider") and "equip" or "key" end
    if EQUIP[nome] or nome:find("^Weapon") then return "equip" end
    if nome:find("^Consume") or nome == "Medicine" or nome == "Drug" or nome == "ReturnToBaseCamp" then return "consume" end
    return "other"
end
function C.padrao(grupo) return grupo == "key" and "player" or "nearest" end      -- itens-chave vao para a bolsa de itens-chave do jogador
if P.cfg.coletorDestV ~= 2 then                          -- v2: itens-chave passam a ir para o inventario do jogador por padrao (antes cabiam "guild" sem querer)
    if type(P.cfg.coletorDest) == "table" then P.cfg.coletorDest.key = nil end
    P.cfg.coletorDestV = 2
end
function C.destino(grupo)
    local d = type(P.cfg.coletorDest) == "table" and P.cfg.coletorDest[grupo] or nil
    return d or C.padrao(grupo)
end
function C.destinoExibicao(grupo)
    local sc=P.servcmd
    if sc and sc.autoridade and sc.autoridade()~=true then
        local p=sc.rotasConfirmadas and sc.rotasConfirmadas()
        if p then return p.routes[grupo] end
        return P.cfg.idioma=="ru" and "Сервер не подтвердил" or "Not confirmed by server"
    end
    return C.destino(grupo)
end
function C.editarRotaRemota(acao)
    local sc=P.servcmd
    if sc and sc.autoridade and sc.autoridade()~=true then
        if sc.editarRotas then sc.editarRotas(acao) end
        return true
    end
    return false
end
function C.ciclarDestino(grupo)
    if C.editarRotaRemota(grupo) then return end
    if type(P.cfg.coletorDest) ~= "table" then P.cfg.coletorDest = {} end
    local atual, prox = C.destino(grupo), 1
    for i, d in ipairs(C.DESTINOS) do if d == atual then prox = i % #C.DESTINOS + 1 end end
    P.cfg.coletorDest[grupo] = C.DESTINOS[prox]
end
function C.restaurarDestinos() if not C.editarRotaRemota("reset") then P.cfg.coletorDest = {} end end
function C.ligado() return P.cfg.coletor ~= false end
function C.alternar() P.cfg.coletor = not C.ligado() end
function C.faixa(nivel)
    nivel = math.min(#FAIXAS, math.max(0, math.floor(tonumber(nivel) or 0)))
    if nivel < 1 then return 0, 1.00 end
    return FAIXAS[nivel][2], FAIXAS[nivel][3]
end

-- ------------------------------------------------------------ nivel comprado (um arquivo por mundo, com espelho)
-- O nivel e comprado no cliente (F10 > Coletor) e chega ao servidor pelo servcmd ("coletor nivel N"), que grava o
-- arquivo no Mods do servidor. Por isso o arquivo e RELIDO de tempos em tempos (2 s): no servidor dedicado o tick
-- pode ter lido o arquivo antes da compra (nivel 0) e, com o cache so por id do mundo, ficaria com o valor velho
-- ate reiniciar (foi o que aconteceu em 20.12: nivel 1 comprado as 22:01 e o servidor seguiu em 0).
local nivelId, nivelValor, nivelSeq, nivelBloqueado = nil, 0, 0, false
local nivelLidoEm = -100
local INTERVALO_NIVEL = 2
local function caminhoNivel(id) return P.MODS .. "/PWE_coletor_" .. id .. ".lua" end
local function existeArq(c)
    local f = io.open(c, "r")
    if f then f:close(); return true end
    return false
end
local function limparNivel(v) return math.min(#FAIXAS, math.max(0, math.floor(tonumber(v) or 0))) end
local function lerNivel(id)
    local base = caminhoNivel(id)
    local a, b = P.lerArquivoLua(base), P.lerArquivoLua(base .. ".mirror")
    if not a and not b and (existeArq(base) or existeArq(base .. ".mirror")) then
        if not nivelBloqueado then P.log("coletor: NIVEL BLOQUEADO: arquivo do mundo ilegivel, arquivos preservados " .. id) end
        nivelBloqueado = true                                             -- arquivos ilegiveis: nao compra por cima
        return
    end
    nivelBloqueado = false
    local v = a
    if b and (not a or (tonumber(b.seq) or 0) > (tonumber(a.seq) or 0)) then v = b end
    local novo, seq = 0, 0
    if v then novo, seq = limparNivel(v.nivel), tonumber(v.seq) or 0 end
    if nivelId == id and novo ~= nivelValor then
        P.log(string.format("coletor: nivel do mundo mudou %d -> %d (arquivo relido)", nivelValor, novo))
    end
    nivelValor, nivelSeq = novo, seq
end
function C.nivel(forcar)
    local id = P.saveId()
    if not id then return 0 end
    local agora = P.agora and P.agora() or os.time()
    if id ~= nivelId then
        nivelId, nivelValor, nivelSeq, nivelBloqueado, nivelLidoEm = nil, 0, 0, false, agora
        lerNivel(id)
        nivelId = id
    elseif forcar or (agora - nivelLidoEm) >= INTERVALO_NIVEL then
        nivelLidoEm = agora
        lerNivel(id)
    end
    return nivelValor
end
function C.recarregar() nivelLidoEm = -100 end                             -- forca a releitura na proxima chamada (servcmd depois de gravar)
local function gravarNivel(novo)
    if not nivelId or nivelBloqueado then return false end
    local seq = nivelSeq + 1
    local base = caminhoNivel(nivelId)
    local dado = { nivel = novo, seq = seq }
    local a = P.gravarArquivoLua(base, dado)
    local b = P.gravarArquivoLua(base .. ".mirror", dado)
    local la, lb = a and P.lerArquivoLua(base), b and P.lerArquivoLua(base .. ".mirror")
    a = la and la.seq == seq and la.nivel == novo
    b = lb and lb.seq == seq and lb.nivel == novo
    if not (a and b) then return false end
    nivelSeq, nivelValor = seq, novo
    nivelLidoEm = P.agora and P.agora() or os.time()
    return true
end
local function milhar(n)
    local r = tostring(math.floor(n or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r:gsub("^,", ""))
end
-- Compra o proximo nivel: grava o nivel novo (conferido), cobra o ouro e, se a cobranca falhar, devolve o nivel antigo.
function C.comprar()
    if P.servcmd and P.servcmd.souDono and not P.servcmd.souDono() then P.aviso(P.T("Only the host can do that"), 4,false,{kind="collector",phase="error"}); return end
    -- marcas passo a passo no log (cada linha e gravada na hora): se o jogo cair no meio da compra, a ultima "compra:" mostra onde
    local function cp(msg)
        P.log(string.format("compra: %s | lua %.0f MB | desde save %s s | menu %s", msg, collectgarbage("count") / 1024,
            P.saveEm and string.format("%.0f", os.clock() - P.saveEm) or "-", (P.menu and P.menu.aberto) and "aberto" or "fechado"))
    end
    cp("clique")
    P.noJogo(function()
        cp("na thread do jogo")
        local n = C.nivel()
        if nivelBloqueado or not nivelId then P.aviso("The Collector level cannot be saved right now", 5,false,{kind="collector",phase="error"}); cp("recusada: nivel bloqueado/sem mundo"); return end
        if n >= #FAIXAS then P.aviso("The Collector is already at the top level", 4,false,{kind="collector",phase="result"}); return end
        local preco = FAIXAS[n + 1][4]
        if not (P.itemContar and P.itemTirar) then P.aviso("Buying is not available right now", 5,false,{kind="collector",phase="error"}); cp("recusada: sem funcoes de item"); return end
        cp(string.format("nivel %d -> %d, preco %d: contando ouro", n, n + 1, preco))
        local tem = (P.itemContar({ Money = true }) or {}).Money or 0
        cp(string.format("ouro no inventario %d", tem))
        if tem < preco then P.aviso(P.TF("Not enough gold: level %d costs %s", n + 1, milhar(preco)), 6,false,{kind="collector",phase="error"}); cp("recusada: ouro insuficiente"); return end
        cp("gravando o nivel novo")
        if not gravarNivel(n + 1) then P.aviso("The Collector level could not be saved", 5,false,{kind="collector",phase="error"}); P.log("coletor: ERRO ao gravar o nivel " .. (n + 1)); return end
        cp("nivel gravado; cobrando o ouro")
        P.diagCompra = true
        local okT, pago = pcall(P.itemTirar, "Money", preco)
        P.diagCompra = false
        cp("cobranca terminou: " .. tostring(okT) .. " " .. tostring(pago))
        if not (okT and pago) then
            gravarNivel(n)
            P.aviso("The payment failed", 5,false,{kind="collector",phase="error"})
            P.log("coletor: pagamento falhou, nivel mantido em " .. n)
            return
        end
        P.aviso(P.TF("Level %d", n + 1), 6,false,{kind="collector",phase="result"})
        P.log(string.format("coletor: nivel %d comprado por %d de ouro (mundo %s)", n + 1, preco, tostring(nivelId)))
        cp("fim")
    end)
end

-- ------------------------------------------------------------ estado e estatisticas (a aba do F10 le C.stats)
local falhas, desligado, nLog, nDiag, nDest, nSite, nPerf = 0, false, 0, 0, 0, 0, 0
local filtroAviso = false
local fallbackAviso, permAviso = {}, {}
C.stats = { rodadas = 0, itens = 0, ultimoMs = 0, maxMs = 0, ultimoItens = 0, grupos = {}, ids = {}, bases = 0, baus = 0, candidatos = 0, desligado = false }
local function logF(msg) P.log("coletor: " .. msg) end                 -- sem limite (resumo, erros, avisos)
local function log(msg)
    nLog = nLog + 1
    if nLog <= 60 or nLog % 20 == 0 then P.log("coletor: " .. msg) end
end

-- ------------------------------------------------------------ leitura de slots
local function idDe(sl) return P.safe(function() return sl:GetItemId().StaticId:ToString() end) end
local function qtdDe(sl) return P.num(P.safe(function() return sl:GetStackCount() end)) or P.num(P.safe(function() return sl.StackCount end)) or 0 end
local function dinamico(sl)                       -- arma/armadura com durabilidade propria: fora desta versao
    local d = P.safe(function() return sl:GetItemId().DynamicId.LocalIdInCreatedWorld end)
    if not d then return false end
    for _, k in ipairs({ "A", "B", "C", "D" }) do
        local v = P.num(P.safe(function() return d[k] end))
        if v and v ~= 0 then return true end
    end
    return false
end
local function escrever(sl, id, qtd, cont)
    P.emEscrita = true
    local nomeF = FName(id)
    pcall(function() sl.ItemId.StaticId = nomeF end)
    local lido = idDe(sl)
    if lido ~= id then
        pcall(function() local din = sl.ItemId.DynamicId; sl.ItemId = { StaticId = nomeF, DynamicId = din } end)
        lido = idDe(sl)
    end
    pcall(function() sl.StackCount = qtd end)
    pcall(function() sl:OnRep_ItemId() end)
    pcall(function() sl:OnRep_StackCount() end)
    -- OnRep_* nao fazem nada no servidor: quem avisa o container (e, por ele, o modelo do bau e o salvamento) e OnUpdateSlotContent
    if cont then pcall(function() cont:OnUpdateSlotContent(sl) end) end
    P.emEscrita = false
    return lido == id
end
local function slots(cont)
    if not cont then return nil, 0 end
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    return arr, n
end

-- ------------------------------------------------------------ registro dos modelos (evita o crash do GetTransform)
registrado = function(modelo)
    if not P.valid(modelo) then return false end
    if P.safe(function() return modelo.bDisposed end) == true then return false end
    if not P.valid(gerenteObj) then
        gerenteObj = P.safe(function() return FindFirstOf("PalMapObjectManager") end)
        if not P.valid(gerenteObj) then return false end
    end
    local id = P.safe(function() return modelo.ModelInstanceId end)
    if not id then return false end
    return P.valid(P.safe(function() return gerenteObj:FindModel(id) end))
end
local function containerDe(modelo)
    if not registrado(modelo) then return nil end
    local cm = P.safe(function() return modelo:GetItemContainerModule() end)
    local c = cm and (P.safe(function() return cm:GetContainer() end) or P.safe(function() return cm.TargetContainer end))
    return P.valid(c) and c or nil
end
local function posDe(modelo)
    if not registrado(modelo) then return nil end
    local tr = P.safe(function() return modelo:GetTransform() end)
    local t = tr and P.safe(function() return tr.Translation end)
    local x, y = t and P.num(t.X), t and P.num(t.Y)
    if x and y then return x, y end
end
local posCache = {}                                -- posicao dos objetos parados no chao: evita ~4 chamadas por objeto a cada rodada
local function posCache_(m, k, t0, limMs, ttl)
    local c = posCache[k]
    if c and (P.t - c.t) < (ttl or TTL_POS) then return c.x, c.y end
    if limMs and (os.clock() - t0) * 1000 > limMs then return c and c.x, c and c.y end   -- sem tempo: usa o antigo/ignora ate a proxima rodada
    local x, y = posDe(m)
    if x then posCache[k] = { x = x, y = y, t = P.t } end
    return x, y
end
local function chaveDe(m) return P.safe(function() return m:GetAddress() end) or tostring(m) end

-- ------------------------------------------------------------ tipo do item -> grupo
local grupoCache = {}
local idm_
local nTipoLog = 0
local function dadoItem(id, sl)                    -- dados estaticos do item: PalItemIDManager (o mesmo caminho usado pelo resto do mod)
    if not P.valid(idm_) then idm_ = P.safe(function() return FindFirstOf("PalItemIDManager") end) end
    local d = P.valid(idm_) and P.safe(function() return idm_:GetStaticItemData(FName(id)) end)
    if P.valid(d) then return d end
    d = P.safe(function() return sl:TryGetStaticItemData() end)
    if P.valid(d) then return d end
end
local function valorTipo(v)                        -- enum pode vir como numero, texto "EPalItemTypeB::X" ou objeto
    local n = P.num(v)
    if n then return TIPOB[n], n end
    local txt = type(v) == "string" and v or P.safe(function() return v:ToString() end) or P.safe(function() return tostring(v) end)
    if txt then txt = txt:gsub("^.*::", ""); return txt, nil end
end
local function infoItem(id, sl)                    -- grupo, TypeA, TypeB (numero)
    local d = dadoItem(id, sl)
    if not d then return nil end
    local ta = P.num(P.safe(function() return d.TypeA end))
    local bruto = P.safe(function() return d.TypeB end)
    local nome, nb = valorTipo(bruto)
    if nTipoLog < 80 then
        nTipoLog = nTipoLog + 1
        log(string.format("tipo de %s: TypeA=%s TypeB bruto=%s (%s) -> %s", id, tostring(ta), tostring(bruto), tostring(nome), ta == 9 and "key" or grupoDeTipo(nome)))
    end
    if ta == 9 then return "key", ta, nb, nome end               -- EPalItemTypeA::Essential: o jogo guarda na bolsa de itens-chave
    return grupoDeTipo(nome), ta, nb, nome
end
local function grupoDe(id, sl)
    local g = grupoCache[id]
    if g then return g.g, g.a, g.b end
    local gr, a, b, nome = infoItem(id, sl)
    if not gr then log("tipo de " .. id .. ": dados do item indisponiveis (grupo 'other')"); gr = "other" end
    grupoCache[id] = { g = gr, a = a, b = b }
    if gr == "key" then log(string.format("tipo de %s: TypeA=%s TypeB=%s -> grupo key", id, tostring(a), tostring(b))) end
    return gr, a, b
end

-- ------------------------------------------------------------ o bau aceita este item? (filtro de coleta automatica + permissao do slot)
local function listaDe(arr)
    local out = {}
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    for i = 1, n do
        local v = P.safe(function() return arr[i] end)
        out[#out + 1] = P.num(v) or tostring(P.safe(function() return v:ToString() end) or v)
    end
    return out
end
local function filtroAceita(cont, ta, tb)
    local off = P.safe(function() return cont:GetFilterOffList() end)
    local offArr = off and (P.safe(function() return off.FilterOffList end) or off)
    local nOff = offArr and (P.num(P.safe(function() return #offArr end)) or 0) or 0
    if nOff == 0 then return true end
    local pref = P.safe(function() return cont:GetFilterPreference() end)
    local mapa = pref and P.safe(function() return pref.PreferenceMap end)
    if not (tb and mapa) then
        if not filtroAviso then filtroAviso = true; log("filtro do bau nao pode ser lido: aceitando tudo") end
        return true
    end
    for i = 1, nOff do
        local chave = P.safe(function() return offArr[i] end)
        local item = chave and P.safe(function() return mapa:Find(chave) end)
        item = item and P.safe(function() return item:get() end) or item
        if item then
            local A, B, E = listaDe(P.safe(function() return item.TypeA end)), listaDe(P.safe(function() return item.TypeB end)), listaDe(P.safe(function() return item.TypeB_Except end))
            local noA, noB, noE = false, false, false
            for _, v in ipairs(A) do if ta and v == ta then noA = true end end
            for _, v in ipairs(B) do if v == tb then noB = true end end
            for _, v in ipairs(E) do if v == tb then noE = true end end
            if (noA or noB) and not noE then return false end
        end
    end
    return true
end
local function permissaoAceita(b, id, ta, tb)      -- PalItemPermission do container: lista vazia = sem restricao; com itens = so esses
    local ix = b.ix
    if not ix.perm then
        local pm = P.safe(function() return b.cont:GetPermission() end)
        local A = pm and listaDe(P.safe(function() return pm.PermissionTypeA end)) or {}
        local B = pm and listaDe(P.safe(function() return pm.PermissionTypeB end)) or {}
        local I = pm and listaDe(P.safe(function() return pm.PermissionItemStaticIds end)) or {}
        ix.perm = { A = A, B = B, I = I, vazio = (#A + #B + #I) == 0 }
        if not permAviso[b.tipo] then
            permAviso[b.tipo] = true
            log(string.format("permissao do container (%s): TypeA=[%s] TypeB=[%s] ids=%d", b.tipo, table.concat(A, ","), table.concat(B, ","), #I))
        end
    end
    local p = ix.perm
    if p.vazio then return true end
    for _, v in ipairs(p.I) do if v == id then return true end end
    for _, v in ipairs(p.A) do if ta and v == ta then return true end end
    for _, v in ipairs(p.B) do if tb and v == tb then return true end end
    return false
end

-- ------------------------------------------------------------ baus da base
local CLASSES_BAU = { "PalMapObjectItemChestModel", "PalMapObjectGuildChestModel", "PalMapObjectPalFoodBoxModel" }
local function tipoDeBau(nome)
    nome = tostring(nome)
    if nome:find("GuildChest") then return "guild" end
    if nome:find("FoodBox") then return "feed" end
    return "chest"
end
-- O bau da guilda nao tem container proprio: o conteudo fica em PalGuildItemStorage.ItemContainer (um por guilda, compartilhado por todos os baus da guilda)
local guildaCont, guildaT = nil, -1000
local guildaObj = nil
local function containerGuilda()
    if P.valid(guildaCont) and (P.t - guildaT) < 600 then return guildaCont end
    guildaCont = nil
    local arr = P.safe(function() return FindAllOf("PalGuildItemStorage") end) or {}
    for _, g in ipairs(arr) do
        if P.valid(g) and not tostring(P.safe(function() return g:GetFullName() end) or ""):find("Default__") then
            local c = P.safe(function() return g.ItemContainer end)
            if P.valid(c) then guildaCont, guildaT = c; guildaT = P.t; guildaObj = g; break end
        end
    end
    return guildaCont
end
-- Maquinas de producao nao sao baus: escrever direto nos slots delas faz o item sumir. A varredura por classe pode devolver subclasses, entao
-- qualquer modelo que seja (ou herde de) PalMapObjectConvertItemModel fica fora da lista de destinos.
local classesVistas, nClasseLog = {}, 0
local function ehMaquina(m, classe)
    local nome = P.safe(function() return m:GetClass():GetFName():ToString() end) or classe
    local maq = P.safe(function() return m:IsA("/Script/Pal.PalMapObjectConvertItemModel") end) == true or tostring(nome):find("Convert") ~= nil
    if nClasseLog < 12 and not classesVistas[nome] then
        classesVistas[nome] = true; nClasseLog = nClasseLog + 1
        logF("destino candidato: classe " .. tostring(nome) .. (maq and " (MAQUINA: fora dos destinos)" or " (bau)"))
    end
    return maq
end
-- Copias do container da guilda: varios PalItemContainer podem ter o mesmo ContainerId (a copia que o jogo salva e outra). Achadas por varredura,
-- com cache de 10 min (a varredura e pesada, por isso so roda quando a lista de baus e refeita).
local guildaSemCopia = nil
local gemCache, nDiagGem = {}, 0
local function guidTxt(g)
    if not g then return nil end
    local function n(f) local v = P.num(P.safe(f)); return v and string.format("%08X", math.floor(v) % 4294967296) or "?" end
    return n(function() return g.A end) .. n(function() return g.B end) .. n(function() return g.C end) .. n(function() return g.D end)
end
local function idDoContainer(c)
    local s1 = P.safe(function() return c.ItemSlotArray[1] end)
    return s1 and guidTxt(P.safe(function() return s1.ContainerId.ID end)) or nil
end
local function gemelosDe(cont)
    local id = idDoContainer(cont)
    if not id then return {} end
    local e = gemCache[id]
    if e and (P.t - e.t) < 600 then
        local vivo = true
        for _, c in ipairs(e.l) do if not P.valid(c) then vivo = false end end
        if vivo then return e.l end
    end
    local proprio = chaveDe(cont)
    local out, total = {}, 0
    for _, c in ipairs(P.safe(function() return FindAllOf("PalItemContainer") end) or {}) do
        if P.valid(c) then
            total = total + 1
            if chaveDe(c) ~= proprio and idDoContainer(c) == id then out[#out + 1] = c end
        end
    end
    local viaGerente = nil
    if nDiagGem < 3 then                                                       -- diagnostico: o gerente de containers devolve qual objeto?
        local mgr = P.safe(function() return FindFirstOf("PalItemContainerManager") end)
        local s1 = P.safe(function() return cont.ItemSlotArray[1] end)
        local cid = s1 and P.safe(function() return s1.ContainerId end)
        if P.valid(mgr) and cid then
            local ok, r = pcall(function() return mgr:GetContainer(cid) end)
            local rv = ok and P.valid(r) and r or nil
            if rv and chaveDe(rv) ~= proprio then
                local ja = false
                for _, c in ipairs(out) do if chaveDe(c) == chaveDe(rv) then ja = true end end
                if not ja then out[#out + 1] = rv; viaGerente = chaveDe(rv) end
            end
            logF(string.format("guilda: GetContainer do gerente ok=%s valido=%s igual_ao_da_guilda=%s", tostring(ok), tostring(rv ~= nil), tostring(rv ~= nil and chaveDe(rv) == proprio)))
        else
            logF("guilda: gerente de containers indisponivel para o teste")
        end
    end
    if nDiagGem < 3 then
        nDiagGem = nDiagGem + 1
        local desc = {}
        for _, c in ipairs(out) do desc[#desc + 1] = tostring(chaveDe(c)) end
        logF(string.format("guilda: container %s (%s) | %d PalItemContainer no mundo | copias com o mesmo ID: %d [%s]%s", id, tostring(proprio), total, #out, table.concat(desc, ","), viaGerente and (" (uma achada so pelo gerente: " .. viaGerente .. ")") or ""))
    end
    gemCache[id] = { t = P.t, l = out }
    return out
end
local scanBaus = {}                                 -- FindAllOf custa ~80 ms: uma varredura por classe serve a todas as bases da mesma atualizacao
local function varrer(classe)
    local e = scanBaus[classe]
    if e and (P.t - e.t) < 20 then return e.arr end
    local arr = P.safe(function() return FindAllOf(classe) end) or {}
    scanBaus[classe] = { t = P.t, arr = arr }
    return arr
end
local function baus(cx, cy, raio)
    local lista_, vistos = {}, {}
    local st = { achados = 0, noAlcance = 0, semContainer = 0, maisPerto = nil, porClasse = {} }
    for _, classe in ipairs(CLASSES_BAU) do
        local arr = varrer(classe)
        st.porClasse[#st.porClasse + 1] = (classe:gsub("PalMapObject", "")) .. "=" .. #arr
        for _, m in ipairs(arr) do
            if P.valid(m) and not tostring(P.safe(function() return m:GetFullName() end) or ""):find("Default__") then
                local k = chaveDe(m)
                if not vistos[k] and P.safe(function() return m.bDisposed end) ~= true and not ehMaquina(m, classe) then
                    vistos[k] = true
                    st.achados = st.achados + 1
                    local x, y = posCache_(m, k, os.clock(), nil, 600)         -- baus nao andam: posicao vale 10 min
                    if x then
                        local d = math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
                        if not st.maisPerto or d < st.maisPerto then st.maisPerto = d end
                        if d <= raio then
                            st.noAlcance = st.noAlcance + 1
                            local cont = containerDe(m)
                            local gem = nil
                            if not cont and tipoDeBau(classe) == "guild" and registrado(m) then
                                -- O container da guilda nao tem modelo proprio: vem de PalGuildItemStorage. O jogo so regrava esse container no save quando o marca como alterado,
                                -- entao depois de escrever o Lua avisa o jogo (sinalizarGuilda).
                                cont = containerGuilda()
                            end
                            if cont then
                                local nome = P.safe(function() return m:GetClass():GetFName():ToString() end) or classe
                                lista_[#lista_ + 1] = { m = m, k = chaveDe(cont), cont = cont, d = d, nome = nome, tipo = tipoDeBau(nome), gem = gem }
                            else st.semContainer = st.semContainer + 1; st.semNomes = (st.semNomes or "") .. classe:gsub("PalMapObject", "") .. " " end
                        end
                    end
                end
            end
        end
    end
    table.sort(lista_, function(a, b) return a.d < b.d end)
    local unicos, vistoCont = {}, {}                      -- varios baus da guilda = um container so: fica o mais perto
    for _, b in ipairs(lista_) do
        if not vistoCont[b.k] then vistoCont[b.k] = true; unicos[#unicos + 1] = b end
    end
    return unicos, st
end

-- Indice dos slots de cada bau (montado aos poucos, dentro do orcamento): pilhas por item e slots vazios. As quantidades sao relidas na
-- hora de escrever (o jogador pode mexer nos baus). Um indice por bau, compartilhado entre as bases (duas bases que enxergam o mesmo bau
-- nao podem usar o mesmo slot vazio duas vezes). Quando envelhece (IDX_VIDA) um novo e montado ao lado, sem parar a coleta.
local IDX_VIDA = 300
local ixPorBau, ixBuild = {}, {}
local function novoIx(b)
    local arr, n = slots(b.cont)
    return { arr = arr, n = n, i = 1, parciais = {}, vazios = {}, pronto = (not arr) or n == 0, aceita = {}, t = P.t }
end
local function indexar(b, limiteMs, t0)
    local k = b.k
    local cur, bd = ixPorBau[k], ixBuild[k]
    if not bd and (not cur or (P.t - cur.t) > IDX_VIDA) then bd = novoIx(b); ixBuild[k] = bd end
    if bd then
        while not bd.pronto do
            if (os.clock() - t0) * 1000 > limiteMs then break end
            local sl = P.safe(function() return bd.arr[bd.i] end)
            bd.i = bd.i + 1
            if sl then
                local id = idDe(sl)
                if id == "None" or id == "" or id == nil then bd.vazios[#bd.vazios + 1] = sl
                else local l = bd.parciais[id]; if not l then l = {}; bd.parciais[id] = l end; l[#l + 1] = sl end
            end
            if bd.i > bd.n then
                bd.pronto = true
                -- table.remove(ix.vazios) tira o ULTIMO: a lista fica do maior indice para o menor, e o slot vazio de MENOR indice sai primeiro (como o jogo faz)
                local v, n = bd.vazios, #bd.vazios
                for x = 1, n // 2 do v[x], v[n - x + 1] = v[n - x + 1], v[x] end
            end
        end
        if bd.pronto then
            if cur then bd.perm = cur.perm end
            ixPorBau[k], ixBuild[k], cur = bd, nil, bd
        end
    end
    b.ix = cur
    return cur ~= nil
end

-- baus de um tipo de destino (memoizado na propria lista; a lista e refeita a cada 60 s)
local function listaDestino(listaBaus, dest)
    listaBaus.memo = listaBaus.memo or {}
    local m = listaBaus.memo[dest]
    if m then return m end
    m = {}
    for _, b in ipairs(listaBaus) do
        local ok
        if dest == "nearest" then ok = b.tipo ~= "feed"
        elseif dest == "chest" then ok = b.tipo == "chest"
        else ok = b.tipo == dest end
        if ok then m[#m + 1] = b end
    end
    listaBaus.memo[dest] = m
    return m
end

local function aceita(b, id, ta, tb, srcCont)
    local ix = b.ix
    if not ix then return false end
    local v = ix.aceita[id]
    if v == nil then
        v = filtroAceita(b.cont, ta, tb) and permissaoAceita(b, id, ta, tb)
        ix.aceita[id] = v
    end
    return v
end

-- inventario do jogador local: AddItem_ServerInternal escolhe sozinho a bolsa certa (itens-chave vao para a de itens-chave)
local function inventarioJogador()
    local pc = P.controle()
    if not P.valid(pc) then return nil end
    local inv = P.safe(function() return pc.PlayerState.InventoryData end) or P.safe(function() return pc.PlayerState:GetInventoryData() end)
    return P.valid(inv) and inv or nil
end
local function contarJogador(id)
    local n = 0
    for _, campo in ipairs({ "CommonContainerId", "EssentialContainerId" }) do
        local c = P.containerJogador and P.containerJogador(campo, 1)
        local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
        local total = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
        for i = 1, total do
            local sl = P.safe(function() return arr[i] end)
            if sl and idDe(sl) == id then n = n + qtdDe(sl) end
        end
    end
    return n
end
local nJog = 0

-- guarda ate `qtd` unidades nos baus (primeiro completando pilhas iguais, depois slots vazios); devolve quanto coube, o plano e o grupo
local function guardar(listaBaus, id, qtd, srcSlot, rz)
    local grupo, ta, tb = grupoDe(id, srcSlot)
    local dest = C.destino(grupo)
    if dest == "off" then rz.off = rz.off + 1; return 0, nil, grupo end
    if dest == "player" then
        local inv = inventarioJogador()
        if inv then
            local antes = contarJogador(id)                         -- sempre: a auditoria confere o que entrou no inventario
            return qtd, { { jogador = true, inv = inv, id = id, qtd = qtd, antes = antes } }, grupo
        end
        if not fallbackAviso.player then fallbackAviso.player = true; log("inventario do jogador indisponivel: usando o bau mais proximo") end
        dest = "nearest"
    end
    local alvo = listaDestino(listaBaus, dest)
    if #alvo == 0 and dest ~= "nearest" then                         -- nao ha esse tipo de armazenamento na base: cai no bau mais proximo
        if not fallbackAviso[dest] then fallbackAviso[dest] = true; log("nenhum destino '" .. dest .. "' no alcance da base: usando o bau mais proximo") end
        alvo = listaDestino(listaBaus, "nearest")
    end
    local maxP = P.num(P.safe(function() return srcSlot:GetMaxStack() end)) or 9999
    local plano, resta = {}, qtd
    for _, b in ipairs(alvo) do                                     -- 1) completa pilhas do mesmo item (so empilhaveis)
        if resta <= 0 then break end
        local ix = b.ix
        local l = ix and ix.parciais[id]
        if l and maxP > 1 and aceita(b, id, ta, tb) then
            for _, sl in ipairs(l) do
                if resta <= 0 then break end
                if idDe(sl) == id then
                    local c = qtdDe(sl)
                    local cabe = math.min(resta, maxP - c)
                    if cabe > 0 then plano[#plano + 1] = { sl = sl, id = id, novo = c + cabe, antes = c, bau = b }; resta = resta - cabe end
                end
            end
        end
    end
    for _, b in ipairs(alvo) do                                     -- 2) slots vazios
        if resta <= 0 then break end
        local ix = b.ix
        if ix and #ix.vazios > 0 and aceita(b, id, ta, tb) then
            while resta > 0 and #ix.vazios > 0 do
                local sl = table.remove(ix.vazios)
                if idDe(sl) == "None" then
                    local cabe = math.min(resta, maxP)
                    plano[#plano + 1] = { sl = sl, id = id, novo = cabe, antes = 0, bau = b, novoSlot = true }; resta = resta - cabe
                end
            end
        end
    end
    return qtd - resta, plano, grupo
end

-- ------------------------------------------------------------ AUDITORIA: livro-razao do coletor
-- Cada entrega (drop do chao, saida de maquina, estoque de sitio) e uma TRANSACAO: origem -> destino(s). Para cada uma o coletor mede, lendo de
-- volta do jogo: o que saiu da origem, o que entrou em cada slot de destino (e a contagem nativa do container), e se tudo pertence a MESMA base
-- (origem dentro do alcance da base X e destino na lista de baus da base X). O que nao bate e DIVERGENCIA (arquivo coletor_auditoria.txt e log).
-- Antes de escrever, o destino precisa estar exatamente como foi planejado (senao a escrita e BLOQUEADA, nada se perde). Inventario do jogador
-- cheio ou que nao aceitou tudo = falha: desfaz. 3 divergencias na sessao desligam o coletor para proteger os itens.
local chaveAtual = "?"                                                    -- base do candidato em processamento
local baseAtual, distAtual = nil, nil
local AUD = { n = 0, ok = 0, bloq = 0, desf = 0, div = 0, aviso = 0, bytes = 0, buf = {}, bases = {}, ult = {}, nult = 0, tx = nil, prox = 0, pre = nil }
P.coletorAuditoria = AUD
local ARQ_AUD = P.MODS .. "/coletor_auditoria.txt"
pcall(function()
    local f = io.open(ARQ_AUD, "r")
    if f then
        local tam = f:seek("end"); f:close()
        if tam and tam > 4000000 then os.rename(ARQ_AUD, P.MODS .. "/coletor_auditoria_" .. os.date("%Y%m%d_%H%M%S") .. ".txt") end
    end
end)
local function audEmitir(l)
    if AUD.bytes > 6000000 and not l:find("DIVERGENCIA", 1, true) and not l:find("BASE ", 1, true) then return end
    AUD.buf[#AUD.buf + 1] = l; AUD.bytes = AUD.bytes + #l + 1
end
function AUD.flush()
    if #AUD.buf == 0 then return end
    local buf = AUD.buf
    AUD.buf = {}
    pcall(function()
        local f = io.open(ARQ_AUD, "a")
        if not f then return end
        f:write(table.concat(buf, "\n"), "\n")
        f:close()
    end)
end
audEmitir("=== SESSAO " .. os.date("%Y-%m-%d %H:%M:%S") .. " ===")
local function audGuid(g)
    local a, b, c, d = P.num(P.safe(function() return g.A end)), P.num(P.safe(function() return g.B end)), P.num(P.safe(function() return g.C end)), P.num(P.safe(function() return g.D end))
    if a == nil then return "?" end
    return string.format("%08X-%08X-%08X-%08X", a % 4294967296, (b or 0) % 4294967296, (c or 0) % 4294967296, (d or 0) % 4294967296)
end
local function audNativo(cont, id)
    if not cont then return nil end
    return P.num(P.safe(function() return cont:GetItemStackCount(FName(id)) end))
end
local function vazioId(x) return x == nil or x == "" or x == "None" end

function AUD.ini(origem, srcK, id, total, quero)
    AUD.tx = { origem = origem, src = tostring(srcK), chave = chaveAtual, raio = baseAtual and baseAtual.raio, dist = distAtual,
        id = id, total = total, quero = quero, dest = {}, hora = os.date("%H:%M:%S") }
end
function AUD.plano(cabe) if AUD.tx then AUD.tx.cabe = cabe end end
function AUD.descartar() AUD.tx = nil end
local audIni, audPlano = AUD.ini, AUD.plano
AUD.ini = function(...) local ok = pcall(audIni, ...); if not ok then AUD.tx = nil end end
AUD.plano = function(...) pcall(audPlano, ...) end
function AUD.bloqueio(msg)
    AUD.bloq = AUD.bloq + 1
    local tx = AUD.tx
    audEmitir(string.format("BLOQUEADO %s base=%s item=%s :: %s", os.date("%H:%M:%S"), tostring(chaveAtual), tostring(tx and tx.id), msg))
    if AUD.bloq <= 20 then logF("AVISO: escrita bloqueada pela auditoria (nada foi escrito): " .. msg) end
end
-- o destino pertence a base que esta coletando e esta EXATAMENTE como foi planejado? So entao escreve.
function AUD.podeEscrever(p)
    local bau = p.bau
    local a = baseAtual
    if a and bau and a.baus then
        if a.audSetDe ~= a.baus then
            a.audSet = {}
            for _, b in ipairs(a.baus) do a.audSet[b.k] = true end
            a.audSetDe = a.baus
        end
        if not a.audSet[bau.k] then AUD.bloqueio("destino fora da base " .. tostring(chaveAtual)); return false end
    end
    local cont = bau and bau.cont
    local pre = { id = idDe(p.sl), q = qtdDe(p.sl), nat = audNativo(cont, p.id) }
    local idEsp = p.novoSlot and "None" or p.id
    local qEsp = p.antes or 0
    local idLido = vazioId(pre.id) and "None" or pre.id
    if idLido ~= idEsp or (pre.q or 0) ~= qEsp then
        AUD.bloqueio(string.format("slot mudou entre o plano e a escrita (esperado %s x%d, lido %s x%s)", idEsp, qEsp, tostring(idLido), tostring(pre.q)))
        return false
    end
    AUD.pre = pre
    return true
end
local audPode = AUD.podeEscrever
AUD.podeEscrever = function(p)                                           -- erro da propria auditoria nao trava o coletor
    local ok, r = pcall(audPode, p)
    if not ok then
        AUD.erros = (AUD.erros or 0) + 1
        if AUD.erros <= 5 then logF("ERRO interno da auditoria (escrita liberada): " .. tostring(r)) end
        AUD.pre = nil
        return true
    end
    return r
end
function AUD.dest(p, lidoId, lidoQ)
    local tx = AUD.tx; if not tx then return end
    local cont = p.bau and p.bau.cont
    tx.dest[#tx.dest + 1] = { p = p, sl = p.sl, g = audGuid(P.safe(function() return p.sl.ContainerId.ID end)), slot = P.num(P.safe(function() return p.sl.SlotIndex end)),
        id = p.id, planAntes = p.antes or 0, planNovo = p.novo, pre = AUD.pre or { q = 0 }, lidoId = lidoId, lidoQ = lidoQ, nat1 = audNativo(cont, p.id), novoSlot = p.novoSlot }
end
function AUD.destJog(p, depois)
    local tx = AUD.tx; if not tx then return end
    tx.dest[#tx.dest + 1] = { jog = true, p = p, id = p.id, planAntes = p.antes or 0, qtd = p.qtd, depois = depois }
end
function AUD.rev(p)                                                      -- leitura depois de desfazer
    local tx = AUD.tx; if not tx then return end
    for _, d in ipairs(tx.dest) do
        if d.p == p then
            if d.jog then d.revJog = contarJogador(p.id) else d.rev = { id = idDe(p.sl), q = qtdDe(p.sl) } end
        end
    end
end
function AUD.contab(chave, id, n)                                        -- o que o coletor DIZ que moveu (contabilizar)
    local b = AUD.bases[chave]
    if not b then b = { n = 0, ret = 0, guard = 0, jog = 0, contab = 0, ids = {} }; AUD.bases[chave] = b end
    b.contab = b.contab + n
end
function AUD.guardarUlt(d)
    local k = d.g .. ":" .. tostring(d.slot)
    if not AUD.ult[k] then
        if AUD.nult >= 600 then return end
        AUD.nult = AUD.nult + 1
    end
    AUD.ult[k] = { sl = d.sl, id = d.id, esperado = d.lidoQ, pre = d.pre.q or 0, t = P.t, g = d.g, slot = d.slot }
end
function AUD.fim(estado, srcAntes, srcDepois)
    local tx = AUD.tx; AUD.tx = nil
    if not tx or #tx.dest == 0 then return end
    AUD.n = AUD.n + 1
    local commit = (estado == "OK")
    local probs, avisos, partes = {}, {}, {}
    local somaBau, somaJog, somaJogPlan = 0, 0, 0
    local porCont = {}
    for _, d in ipairs(tx.dest) do
        if d.jog then
            local delta = (d.depois or 0) - (d.planAntes or 0)
            if commit then
                somaJog = somaJog + delta; somaJogPlan = somaJogPlan + (d.qtd or 0)
                if delta ~= d.qtd then avisos[#avisos + 1] = string.format("inventario: entrou %d, esperado %d", delta, d.qtd) end
            elseif d.revJog ~= nil and d.revJog ~= d.planAntes then
                probs[#probs + 1] = string.format("inventario: reversao incompleta (%s, devia voltar a %s)", tostring(d.revJog), tostring(d.planAntes))
            end
            partes[#partes + 1] = string.format("jogador %s->%s", tostring(d.planAntes), tostring(d.depois))
        else
            local delta = (d.lidoQ or 0) - (d.pre.q or 0)
            local previsto = (d.planNovo or 0) - (d.planAntes or 0)
            local c = porCont[d.g]
            if not c then c = { nat0 = d.pre.nat, soma = 0 }; porCont[d.g] = c end
            c.nat1 = d.nat1; c.soma = c.soma + delta
            if commit then
                somaBau = somaBau + delta
                if d.lidoId ~= d.id or delta ~= previsto then
                    probs[#probs + 1] = string.format("slot %s do container %s: entrou %d de %s, previsto %d (%s)", tostring(d.slot), d.g:sub(1, 8), delta, tostring(d.lidoId), previsto, tostring(d.id))
                end
            elseif d.rev then
                local idOk = (vazioId(d.rev.id) and vazioId(d.pre.id)) or d.rev.id == d.pre.id
                if not idOk or (d.rev.q or 0) ~= (d.pre.q or 0) then
                    probs[#probs + 1] = string.format("slot %s do container %s: reversao incompleta (%s x%s, devia voltar a %s x%s)", tostring(d.slot), d.g:sub(1, 8), tostring(d.rev.id), tostring(d.rev.q), tostring(d.pre.id), tostring(d.pre.q))
                end
            end
            partes[#partes + 1] = string.format("%s:%s %d->%d", d.g:sub(1, 8), tostring(d.slot), d.pre.q or 0, d.lidoQ or 0)
        end
    end
    if commit then
        for g, c in pairs(porCont) do
            if c.nat0 and c.nat1 and (c.nat1 - c.nat0) ~= c.soma then
                avisos[#avisos + 1] = string.format("contagem nativa do container %s: +%d, slots +%d", g:sub(1, 8), c.nat1 - c.nat0, c.soma)
            end
        end
        if tx.cabe and somaBau + somaJogPlan ~= tx.cabe then
            probs[#probs + 1] = string.format("destino recebeu %d (+%d no inventario), era para guardar %d", somaBau, somaJogPlan, tx.cabe)
        end
    end
    local retirado = tx.cabe or 0
    if commit and srcAntes ~= nil and srcDepois ~= nil then
        retirado = srcAntes - srcDepois
        if retirado ~= tx.cabe then probs[#probs + 1] = string.format("a origem perdeu %d e o destino recebeu %s", retirado, tostring(tx.cabe)) end
    end
    if commit and tx.dist and tx.raio and tx.dist > tx.raio + 1 then
        avisos[#avisos + 1] = string.format("origem a %.0f cm da Palbox, alcance da base %.0f cm", tx.dist, tx.raio)
    end
    if commit and #probs == 0 then
        local b = AUD.bases[tx.chave]
        if not b then b = { n = 0, ret = 0, guard = 0, jog = 0, contab = 0, ids = {} }; AUD.bases[tx.chave] = b end
        local it = b.ids[tx.id]
        if not it then it = { ret = 0, guard = 0, jog = 0 }; b.ids[tx.id] = it end
        b.n = b.n + 1; b.ret = b.ret + retirado; b.guard = b.guard + somaBau; b.jog = b.jog + somaJog
        it.ret = it.ret + retirado; it.guard = it.guard + somaBau; it.jog = it.jog + somaJog
        for _, d in ipairs(tx.dest) do if not d.jog then AUD.guardarUlt(d) end end
    end
    local linha = string.format("T%d %s base=%s %s src=%s item=%s qtd=%s d=%s raio=%s srcAntes=%s srcDepois=%s dest=[%s] estado=%s",
        AUD.n, tx.hora, tostring(tx.chave), tx.origem, tx.src:sub(-8), tostring(tx.id), tostring(tx.cabe), tx.dist and string.format("%.0f", tx.dist) or "?", tx.raio and string.format("%.0f", tx.raio) or "?",
        tostring(srcAntes), tostring(srcDepois), table.concat(partes, "; "), estado)
    if #probs > 0 then
        AUD.div = AUD.div + 1
        audEmitir("DIVERGENCIA " .. linha .. " :: " .. table.concat(probs, " | "))
        logF("AUDITORIA DIVERGENCIA #" .. AUD.div .. " (" .. tostring(tx.id) .. " x" .. tostring(tx.cabe) .. ", " .. estado .. "): " .. table.concat(probs, " | "))
        if AUD.div >= 3 and not desligado then
            desligado = true
            C.stats.desligado = true
            logF("DESLIGADO pela auditoria: 3 divergencias na sessao. Veja coletor_auditoria.txt")
        end
    elseif #avisos > 0 then
        AUD.aviso = AUD.aviso + 1
        audEmitir("AVISO " .. linha .. " :: " .. table.concat(avisos, " | "))
    else
        if commit then AUD.ok = AUD.ok + 1 else AUD.desf = AUD.desf + 1 end
        if commit or AUD.desf <= 200 then audEmitir(linha) end
    end
end
-- resumo e fechamento de contas por base (a cada 120 s e ao trocar de mundo) + releitura dos slots escritos
function AUD.resumoSe(force)
    if not force and P.t < AUD.prox then return end
    AUD.prox = P.t + 120
    local n, ig, men, mai, volt, outro, inv = 0, 0, 0, 0, 0, 0, 0
    for k, e in pairs(AUD.ult) do
        if (P.t - e.t) > 900 or not P.valid(e.sl) then
            AUD.ult[k] = nil; AUD.nult = AUD.nult - 1; if not P.valid(e.sl) then inv = inv + 1 end
        else
            n = n + 1
            local id, q = idDe(e.sl), qtdDe(e.sl)
            if id == e.id and q == e.esperado then ig = ig + 1
            elseif id == e.id and q > e.esperado then mai = mai + 1; e.esperado = q
            elseif id == e.id and q < e.esperado then
                if e.pre > 0 and q == e.pre then
                    volt = volt + 1
                    audEmitir(string.format("REVERSAO? %s slot %s do container %s voltou ao valor de ANTES da escrita (%d); escrito %d", tostring(id), tostring(e.slot), tostring(e.g):sub(1, 8), q, e.esperado))
                    logF(string.format("AUDITORIA: %s no slot %s voltou ao valor anterior a escrita (%d, era %d): possivel reversao pelo jogo", tostring(id), tostring(e.slot), q, e.esperado))
                else men = men + 1 end
                e.esperado = q
            else outro = outro + 1; AUD.ult[k] = nil; AUD.nult = AUD.nult - 1 end
        end
    end
    local linhas = {}
    local totRet, totDest = 0, 0
    for chave, b in pairs(AUD.bases) do
        local bate = (b.ret == b.guard + b.jog) and (b.contab == b.guard + b.jog)
        totRet = totRet + b.ret; totDest = totDest + b.guard + b.jog
        local l = {}
        for id, it in pairs(b.ids) do l[#l + 1] = { id, it } end
        table.sort(l, function(x, y) return x[2].ret > y[2].ret end)
        local t = {}
        for i, e in ipairs(l) do if i <= 12 then t[#t + 1] = string.format("%s ret=%d dest=%d%s", e[1], e[2].ret, e[2].guard, e[2].jog > 0 and (" inv=" .. e[2].jog) or "") end end
        local txt = string.format("BASE %s: %d entregas | saiu da origem %d | entrou nos baus %d + inventario %d | coletor contabilizou %d | %s",
            chave, b.n, b.ret, b.guard, b.jog, b.contab, bate and "BATE" or "NAO BATE")
        audEmitir(os.date("%H:%M:%S") .. " " .. txt)
        audEmitir("    " .. table.concat(t, ", "))
        linhas[#linhas + 1] = txt
        if not bate then logF("AUDITORIA " .. txt) end
    end
    if #linhas > 0 or n > 0 then
        local tot = string.format("TOTAL sessao: %d transacoes (%d ok, %d desfeitas, %d com aviso, %d DIVERGENCIAS, %d escritas bloqueadas) | saiu %d, entrou %d | releitura de %d slots: %d iguais, %d menores (jogador/Pal usou), %d maiores, %d voltaram ao valor anterior, %d trocados",
            AUD.n, AUD.ok, AUD.desf, AUD.aviso, AUD.div, AUD.bloq, totRet, totDest, n, ig, men, mai, volt, outro)
        audEmitir(os.date("%H:%M:%S") .. " " .. tot)
        logF("AUDITORIA " .. tot)
    end
end
P.aoNovoMundo(function() pcall(AUD.resumoSe, true); AUD.flush(); AUD.ult, AUD.nult, AUD.bases, AUD.tx = {}, 0, {}, nil end)

-- o bau do plano ainda existe no jogo? (indice de slots dura ate 5 min; um bau desmontado nesse tempo engolia o item)
local function bauVivo(bau)
    return not bau or registrado(bau.m)
end
-- O container da guilda so e regravado no save quando o proprio jogo o marca como alterado: no teste de 23/11 nem a saida pelo menu gravou o conteudo escrito
-- pelo Lua (o save trouxe um instantaneo antigo). Escrever nos slots nao marca. Aqui o Lua avisa por todos os caminhos de notificacao que o jogo tem;
-- cada um e registrado uma vez no log (ok/falhou).
local sinaisVistos, modulosItens, modulosT = {}, nil, -1000
local function sinal(nome, f)
    local ok, err = pcall(f)
    if not sinaisVistos[nome] then sinaisVistos[nome] = true; logF("guilda: sinal " .. nome .. (ok and " ok" or (" falhou: " .. tostring(err)))) end
end
local function sinalizarGuilda(bau)
    local m, cont, g = bau.m, bau.cont, guildaObj
    sinal("OnUpdateItemContainerContents", function() m:OnUpdateItemContainerContents(cont) end)
    if P.valid(g) then
        sinal("OnUpdateItemContainerInGuildItemStorage", function() m:OnUpdateItemContainerInGuildItemStorage(g) end)
        sinal("OnRep_ItemContainer", function() g:OnRep_ItemContainer() end)
        sinal("Broadcast OnUpdateItemContainerDelegate", function() g.OnUpdateItemContainerDelegate:Broadcast(g) end)
    end
    sinal("Broadcast OnUpdateContentsDelegate", function() cont.OnUpdateContentsDelegate:Broadcast(cont) end)
    if (P.t - modulosT) > 120 then
        modulosT = P.t
        modulosItens = P.safe(function() return FindAllOf("PalBaseCampModuleItemStorage") end) or {}
    end
    for _, mod in ipairs(modulosItens or {}) do
        if P.valid(mod) then sinal("PalBaseCampModuleItemStorage:OnUpdateItemContainer", function() mod:OnUpdateItemContainer(cont) end) end
    end
end
local function marcarSujo(sl)
    sinal("DirtyMap:Add", function() for k = 0, 3 do sl.DirtyMap:Add(k, true) end end)
end
-- Teste de 23/11 (18:42-18:51): numa sessao em que o jogador fez uma troca NATIVA no bau da guilda (mover itens / ordenar), as escritas do coletor ate o
-- ultimo segundo antes da saida pelo menu foram salvas (ex.: Wood 59265 gravado em 18:49:22 voltou 59265). Nas sessoes SEM nenhuma troca nativa elas se
-- perdiam. Entao o coletor pede ao jogo a mesma coisa que o botao "ordenar" do bau faz (RequestSortContainer, sem parametros), no maximo a cada 4 min
-- enquanto entrega na guilda. Num bau ja ordenado a ordenacao nao muda nada; so reorganiza quando entra um item novo.
local ordenarT, ordenarVia = -1000, nil
local function ordenarGuilda(bau)
    if (P.t - ordenarT) < 240 then return end
    ordenarT = P.t
    local via, ok, err
    local cm = P.safe(function() return bau.m:GetItemContainerModule() end)
    if P.valid(cm) then via = "modulo:RequestSortContainer"; ok, err = pcall(function() cm:RequestSortContainer() end) end
    if not ok then
        local acc = P.safe(function() return bau.m:GetItemContainerAccess() end)
        if P.valid(acc) then via = "acesso:RequestSortContainer_ItemContainerAccessInterface"; ok, err = pcall(function() acc:RequestSortContainer_ItemContainerAccessInterface() end) end
    end
    if bau.k then ixPorBau[bau.k] = nil; ixBuild[bau.k] = nil end            -- os slots mudam de conteudo: indice refeito
    if ordenarVia ~= via or not ok then ordenarVia = via; logF("guilda: ordenacao nativa via " .. tostring(via) .. (ok and " ok" or (" FALHOU: " .. tostring(err)))) end
end
-- avisa o modelo do bau (e o modulo de itens dele) que o conteudo mudou: sem isso o jogo nao marca o bau como alterado para o salvamento
local function notificarBau(bau)
    if not bau or not registrado(bau.m) then return end
    P.emEscrita = true
    local cm = P.safe(function() return bau.m:GetItemContainerModule() end)
    if P.valid(cm) then pcall(function() cm:OnUpdateContents(bau.cont) end) end
    if bau.tipo == "guild" then pcall(sinalizarGuilda, bau); pcall(ordenarGuilda, bau) end
    P.emEscrita = false
end
-- Replica o slot escrito nas outras copias do container (guilda): ver gemelosDe
local nEsp = 0
local function espelhar(p, id, qtd)
    local gem = p.bau and p.bau.gem
    if not gem or #gem == 0 then return end
    local idx = P.num(P.safe(function() return p.sl.SlotIndex end))
    if not idx then return end
    for _, c2 in ipairs(gem) do
        if P.valid(c2) then
            local sl2 = P.safe(function() return c2.ItemSlotArray[idx + 1] end)
            if P.valid(sl2) then
                escrever(sl2, id, qtd, c2)
                if nEsp < 6 and (idDe(sl2) ~= id or qtdDe(sl2) ~= qtd) then
                    nEsp = nEsp + 1
                    logF(string.format("AVISO: a copia do container da guilda nao aceitou %s x%d no slot %d (lido %s x%s)", tostring(id), qtd, idx, tostring(idDe(sl2)), tostring(qtdDe(sl2))))
                end
            end
        end
    end
end
-- desfaz um plano ja escrito (a retirada da origem falhou): o item nunca pode sumir
local function desfazerPlano(plano)
    local tocados = {}
    for _, p in ipairs(plano) do
        if p.jogador then
            local desfaz = p.adicionado or p.qtd                 -- so tira o que realmente entrou no inventario
            if desfaz > 0 then pcall(function() p.inv:AddItem_ServerInternal(FName(p.id), -desfaz, false, 0.0, true) end) end
            pcall(AUD.rev, p)
        elseif P.valid(p.sl) and bauVivo(p.bau) then
            local cont = p.bau and p.bau.cont
            if p.novoSlot or (p.antes or 0) <= 0 then escrever(p.sl, "None", 0, cont); espelhar(p, "None", 0) else escrever(p.sl, p.id, p.antes, cont); espelhar(p, p.id, p.antes) end
            if p.bau and p.bau.tipo == "guild" then marcarSujo(p.sl) end
            if p.bau then tocados[p.bau] = true end
            pcall(AUD.rev, p)
        end
    end
    for bau in pairs(tocados) do notificarBau(bau) end
end
-- escreve o plano e confere cada slot lendo de volta
-- DIARIO DE ENTREGAS (23-25/11): o jogo so grava no save o que o Coletor escreveu num bau alguns segundos DEPOIS da escrita. Quem sai do mundo logo apos
-- uma entrega perde o item (a origem ja foi esvaziada e salva: o item some de vez). Teste 25/11: Grass x1 entregue 4 s antes de sair -> total 0 no bau;
-- Ice x1 entregue 8 s antes -> ficou. Entao o Coletor anota as entregas dos ultimos 75 s (arquivo diario_entregas.txt, regravado ate 1x/s e ao sair do mapa)
-- e, na proxima carga do mundo, repoe o que faltar: so quando o TOTAL do item no container esta menor do que o anotado e o slot esta vazio ou com o valor antigo.
local ARQ_DIARIO = P.ROOT .. "/diario_entregas.txt"
local JOR_JANELA, JOR_VALIDADE = 75, 1800
local jor, jorSujo, jorGravouT, jorPend = {}, false, -10, nil
local function jorMundo() local m = P.saveId and P.saveId() or nil; return m and tostring(m) or "?" end
local function jorTotal(cont, id)
    if not P.valid(cont) then return nil end
    local arr, n = slots(cont)
    if not arr or n == 0 then return nil end
    local tot = 0
    for i = 1, n do
        local sl = P.safe(function() return arr[i] end)
        if sl and idDe(sl) == id then tot = tot + qtdDe(sl) end
    end
    return tot
end
local function jorRegistrar(p)
    if not (p and p.bau and P.valid(p.sl)) then return end
    local idx = P.num(P.safe(function() return p.sl.SlotIndex end))
    local g = audGuid(P.safe(function() return p.sl.ContainerId.ID end))
    if not idx or not g or g == "?" then return end
    local k = g .. ":" .. idx
    local e = jor[k]
    if e and e.id == p.id then e.novo = p.novo; e.t = os.time(); e.cont = p.bau.cont; e.sujo = true
    else jor[k] = { g = g, i = idx, id = p.id, antes = p.antes or 0, novo = p.novo, t = os.time(), m = jorMundo(), cont = p.bau.cont, sujo = true } end
    jorSujo = true
end
local function jorLinha(e) return table.concat({ e.m or "?", e.g, e.i, e.id, e.antes, e.novo, e.t, e.tot or -1 }, "|") end
local function jorEscrever(lista)
    local l = {}
    for _, e in ipairs(lista) do l[#l + 1] = jorLinha(e) end
    pcall(function() local f = io.open(ARQ_DIARIO, "w"); if f then f:write(table.concat(l, "\n"), #l > 0 and "\n" or ""); f:close() end end)
end
local function jorGravar(forca)
    local agora = os.time()
    local podou = false
    for k, e in pairs(jor) do if agora - e.t > JOR_JANELA then jor[k] = nil; podou = true end end
    if not (jorSujo or podou) then return end
    if not forca and (os.clock() - jorGravouT) < 1 then return end
    jorGravouT = os.clock(); jorSujo = false
    local totais, lista = {}, {}
    for _, e in pairs(jor) do
        if e.sujo then
            local kt = e.g .. "|" .. e.id
            if totais[kt] == nil then totais[kt] = jorTotal(e.cont, e.id) or false end
        end
    end
    for _, e in pairs(jor) do
        local kt = e.g .. "|" .. e.id
        if e.sujo and totais[kt] then e.tot = totais[kt]; e.sujo = false end
        lista[#lista + 1] = e
    end
    if jorPend then for _, e in ipairs(jorPend) do lista[#lista + 1] = e end end
    jorEscrever(lista)
end
-- ao sair do mapa: o que foi entregue nos ultimos 75 s fica pendente ate o mundo certo carregar
local function jorSair()
    for _, e in pairs(jor) do e.sujo = true end                       -- total relido na hora de sair: inclui o que o jogador tirou/pos depois da ultima entrega
    jorSujo = true
    pcall(jorGravar, true)
    local agora = os.time()
    local nova = {}
    for _, e in pairs(jor) do if agora - e.t <= JOR_JANELA then nova[#nova + 1] = { m = e.m, g = e.g, i = e.i, id = e.id, antes = e.antes, novo = e.novo, t = e.t, tot = e.tot } end end
    if #nova > 0 then
        jorPend = jorPend or {}
        for _, e in ipairs(nova) do jorPend[#jorPend + 1] = e end
        logF(string.format("diario: %d entregas dos ultimos %d s guardadas ao sair do mundo (conferidas na proxima carga)", #nova, JOR_JANELA))
    end
    jor = {}
    jorEscrever(jorPend or {})
end
if type(RegisterLoadMapPreHook) == "function" then pcall(RegisterLoadMapPreHook, function() pcall(jorSair) end) end
do  -- fechou/travou sem passar pelo menu: le o que o diario deixou
    local f = io.open(ARQ_DIARIO, "r")
    if f then
        local txt = f:read("a"); f:close()
        local agora = os.time()
        for l in txt:gmatch("[^\r\n]+") do
            local m, g, i, id, a, n, tt, tot = l:match("^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)$")
            if m and tonumber(i) and tonumber(tt) and agora - tonumber(tt) <= JOR_VALIDADE then
                jorPend = jorPend or {}
                jorPend[#jorPend + 1] = { m = m, g = g, i = tonumber(i), id = id, antes = tonumber(a) or 0, novo = tonumber(n) or 0, t = tonumber(tt), tot = (tonumber(tot) or -1) >= 0 and tonumber(tot) or nil }
            end
        end
        if jorPend then logF(string.format("diario: %d entregas pendentes lidas do arquivo (jogo fechado logo apos entregar)", #jorPend)) end
    end
end
local function jorRestaurar(ativas)
    if not jorPend then return end
    local mundo = jorMundo()
    if mundo == "?" then return end
    local agora = os.time()
    local porG = {}
    for _, a in ipairs(ativas) do
        for _, b in ipairs(a.baus) do
            if b.guidJor == nil then
                local s1 = P.safe(function() return b.cont.ItemSlotArray[1] end)
                b.guidJor = s1 and audGuid(P.safe(function() return s1.ContainerId.ID end)) or false
            end
            if b.guidJor then porG[b.guidJor] = b end
        end
    end
    local resto, grupos, ordem = {}, {}, {}
    for _, e in ipairs(jorPend) do
        if agora - e.t > JOR_VALIDADE then logF("diario: entrada vencida descartada: " .. e.id)
        elseif e.m ~= mundo then resto[#resto + 1] = e
        elseif not porG[e.g] then
            if (P.t - (P.mundoDesde or 0)) < 240 then resto[#resto + 1] = e else logF(string.format("diario: container %s nao encontrado; %s x%d no slot %d nao conferido", e.g:sub(1, 8), e.id, e.novo, e.i)) end
        else
            local kg = e.g .. "|" .. e.id
            if not grupos[kg] then grupos[kg] = { b = porG[e.g], id = e.id, tot = e.tot, es = {} }; ordem[#ordem + 1] = kg end
            local gp = grupos[kg]
            if e.tot and (not gp.tot or e.tot > gp.tot) then gp.tot = e.tot end
            gp.es[#gp.es + 1] = e
        end
    end
    for _, kg in ipairs(ordem) do
        local gp = grupos[kg]
        local b = gp.b
        local atual = jorTotal(b.cont, gp.id)
        if not atual or not gp.tot then
            logF(string.format("diario: %s no container %s: total desconhecido (anotado %s, atual %s); nada restaurado", gp.id, tostring(b.guidJor):sub(1, 8), tostring(gp.tot), tostring(atual)))
        else
            local falta = gp.tot - atual
            if falta <= 0 then
                logF(string.format("diario: %s no container %s ok (anotado %d, agora %d)", gp.id, tostring(b.guidJor):sub(1, 8), gp.tot, atual))
            else
                logF(string.format("diario: %s no container %s FALTAM %d (anotado %d, agora %d): restaurando", gp.id, tostring(b.guidJor):sub(1, 8), falta, gp.tot, atual))
                local tocou = false
                for _, e in ipairs(gp.es) do
                    if falta <= 0 then break end
                    local sl = P.safe(function() return b.cont.ItemSlotArray[e.i + 1] end)
                    if sl and P.valid(sl) then
                        local id, q = idDe(sl), qtdDe(sl)
                        local vazio = vazioId(id)
                        local base = vazio and 0 or ((id == e.id and q >= e.antes and q < e.novo) and q or nil)
                        if base then
                            local w = math.min(falta, e.novo - base)
                            if w > 0 then
                                escrever(sl, e.id, base + w, b.cont)
                                espelhar({ sl = sl, bau = b }, e.id, base + w)
                                if b.tipo == "guild" then marcarSujo(sl) end
                                falta = falta - w; tocou = true
                                logF(string.format("diario: RESTAURADO %s x%d no slot %d (%s): estava %s x%s, ficou %s x%s", e.id, w, e.i, tostring(b.tipo), tostring(id), tostring(q), tostring(idDe(sl)), tostring(qtdDe(sl))))
                            end
                        else
                            logF(string.format("diario: slot %d ja tem %s x%s (esperado %s x%d): nao mexi", e.i, tostring(id), tostring(q), e.id, e.novo))
                        end
                    end
                end
                if tocou then notificarBau(b); if b.tipo == "guild" then pcall(sinalizarGuilda, b) end end
            end
        end
    end
    jorPend = #resto > 0 and resto or nil
    jorEscrever(jorPend or {})
end
local function aplicarPlano(plano)
    local ok = true
    local tocados = {}
    for _, p in ipairs(plano) do
      if p.jogador then
        local fez = pcall(function() p.inv:AddItem_ServerInternal(FName(p.id), p.qtd, false, 0.0, true) end)
        if not fez then ok = false end
        if p.antes then
            local depois = contarJogador(p.id)
            p.adicionado = depois - p.antes
            pcall(AUD.destJog, p, depois)
            if depois < p.antes + p.qtd then ok = false end        -- inventario cheio ou que nao aceitou tudo: falha (desfaz; o item nao sai da origem)
            if nJog < 6 then
                nJog = nJog + 1
                logF(string.format("jogador: %d x %s -> inventario (antes %d, depois %d)%s", p.qtd, p.id, p.antes, depois, depois >= p.antes + p.qtd and "" or "  FALHA: o inventario nao aceitou tudo"))
            end
        end
      elseif not (P.valid(p.sl) and bauVivo(p.bau)) then
        ok = false
        logF("AVISO: destino indisponivel (bau desmontado ou slot invalido): nada foi escrito")
      elseif not AUD.podeEscrever(p) then
        ok = false
      else
        local contB = p.bau and p.bau.cont
        escrever(p.sl, p.id, p.novo, contB)
        if p.bau then tocados[p.bau] = true end
        local lidoId, lidoQ = idDe(p.sl), qtdDe(p.sl)
        if lidoId ~= p.id or lidoQ ~= p.novo then                   -- uma segunda tentativa; se falhar, avisa
            escrever(p.sl, p.id, p.novo, contB)
            lidoId, lidoQ = idDe(p.sl), qtdDe(p.sl)
        end
        if lidoId == p.id and lidoQ == p.novo then espelhar(p, p.id, p.novo) end
        if p.bau and p.bau.tipo == "guild" then marcarSujo(p.sl) end
        if P.detector then pcall(P.detector.escrita, p, lidoId, lidoQ) end
        if lidoId == p.id and lidoQ == p.novo then pcall(jorRegistrar, p) end
        pcall(AUD.dest, p, lidoId, lidoQ)
        if lidoId ~= p.id or lidoQ ~= p.novo then
            ok = false
            logF(string.format("AVISO: o bau nao guardou %s (esperado %d, lido %s x%s)", p.id, p.novo, tostring(lidoId), tostring(lidoQ)))
        elseif p.novoSlot and p.bau and p.bau.ix then
            local l = p.bau.ix.parciais[p.id]; if not l then l = {}; p.bau.ix.parciais[p.id] = l end
            l[#l + 1] = p.sl
        end
        if nDest < 8 then
            nDest = nDest + 1
            log(string.format("destino %s (%s) a %.0f cm da Palbox: slot %s %s %d -> %d (lido: %s x%s)", tostring(p.bau and p.bau.nome), tostring(p.bau and p.bau.tipo), p.bau and p.bau.d or -1,
                tostring(P.safe(function() return p.sl.SlotIndex end)), p.id, p.antes or 0, p.novo, tostring(lidoId), tostring(lidoQ)))
        end
      end
    end
    for bau in pairs(tocados) do notificarBau(bau) end
    return ok
end
local janela, janelaT = { grupos = {}, ids = {}, n = 0, bases = {} }, 0
local function contabilizar(id, grupo, n)
    janela.n = janela.n + n
    pcall(AUD.contab, chaveAtual, id, n)
    local jb = janela.bases[chaveAtual]
    if not jb then jb = { n = 0, ids = {} }; janela.bases[chaveAtual] = jb end
    jb.n = jb.n + n; jb.ids[id] = (jb.ids[id] or 0) + n
    janela.grupos[grupo] = (janela.grupos[grupo] or 0) + n
    janela.ids[id] = (janela.ids[id] or 0) + n
    local s = C.stats
    s.itens = s.itens + n
    s.grupos[grupo] = (s.grupos[grupo] or 0) + n
    s.ids[id] = (s.ids[id] or 0) + n
end

-- ------------------------------------------------------------ remover o drop do chao (com confirmacao do jogo)
local function removido(modelo)
    if not P.valid(modelo) then return true end
    return P.safe(function() return modelo.bDisposed end) == true
end
local function retirar(modelo, cont, sl, id, total, retirada)
    -- retirada < total: so diminui a pilha; retirada == total: consome o drop
    if retirada < total then
        pcall(function() sl.StackCount = total - retirada end)
        pcall(function() sl:OnRep_StackCount() end)
        pcall(function() cont:OnUpdateSlotContent(sl) end)
        return (qtdDe(sl) == total - retirada)
    end
    pcall(function() sl.StackCount = 0 end)
    pcall(function() sl:OnRep_StackCount() end)
    pcall(function() cont:OnUpdateSlotContent(sl) end)
    pcall(function() modelo:OnUpdateItemContainerContentInServer(cont) end)     -- o proprio jogo descarta o drop vazio
    if removido(modelo) then return true end
    local ator = registrado(modelo) and P.safe(function() return modelo:GetActor() end)
    if P.valid(ator) then pcall(function() ator:DisposeSelf_ServerInternal() end) end
    if removido(modelo) then return true end
    escrever(sl, id, total, cont)                                                -- nao saiu: devolve a pilha e nao guarda nada
    return false
end

-- ------------------------------------------------------------ sites de producao (mineracao, corte...): PalMapObjectMultiProductModel
-- O produto fica no container do site (nao e um drop): tira a quantidade do slot (equivale a "pegar" do jogo) e guarda no bau.
-- Maquinas de producao (bancadas, forjas, fornos, panelas...): PalMapObjectConvertItemModel. O container mistura entrada e saida; cada slot tem um
-- atributo (AllSlotAttribute): 1 = Input (materiais, NUNCA mexer), 2 = PublicOutput (produto pronto). So os slots 2 sao coletados; sem atributos legiveis
-- a maquina e ignorada.
local attrCache, nMaqAviso = {}, 0
local nMaqDiag, nMaqDin = 0, 0
local function atributosDe(m, k)
    local a = attrCache[k]
    if a ~= nil then return a or nil end
    local cm = registrado(m) and P.safe(function() return m:GetItemContainerModule() end)
    local t, fonte = nil, nil
    local cont = P.valid(cm) and (P.safe(function() return cm:GetContainer() end) or P.safe(function() return cm.TargetContainer end))
    local _, nSlots = slots(cont)
    -- 1) AllSlotAttribute: um valor por slot
    local arr = P.valid(cm) and P.safe(function() return cm.AllSlotAttribute end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    if n > 0 then
        t = {}
        for i = 1, n do t[i] = P.num(P.safe(function() return arr[i] end)) or 0 end
        fonte = "AllSlotAttribute"
    end
    -- 2) SlotAttributeIndexes: lista de { Attribute, Indexes } (indices a partir de 0)
    local arr2 = P.valid(cm) and P.safe(function() return cm.SlotAttributeIndexes end)
    local n2 = arr2 and (P.num(P.safe(function() return #arr2 end)) or 0) or 0
    if not t and n2 > 0 and nSlots > 0 then
        t = {}
        for i = 1, nSlots do t[i] = 0 end
        for j = 1, n2 do
            local e = P.safe(function() return arr2[j] end)
            local at = e and P.num(P.safe(function() return e.Attribute end))
            local idx = e and P.safe(function() return e.Indexes end)
            local ni = idx and (P.num(P.safe(function() return #idx end)) or 0) or 0
            for q = 1, ni do
                local v = P.num(P.safe(function() return idx[q] end))
                if v and at and v + 1 >= 1 and v + 1 <= nSlots then t[v + 1] = at end
            end
        end
        fonte = "SlotAttributeIndexes"
    end
    if nMaqDiag < 4 then                                                   -- diagnostico: o que o jogo mostra desta maquina
        nMaqDiag = nMaqDiag + 1
        local conteudo = {}
        local sl_ = slots(cont)
        for i = 1, nSlots do
            local sl = P.safe(function() return sl_[i] end)
            local id = sl and idDe(sl)
            conteudo[#conteudo + 1] = string.format("%d=%s", i, (id and id ~= "None" and id ~= "") and (id .. "x" .. qtdDe(sl)) or "-")
        end
        logF(string.format("maquina %s: modulo=%s container=%s slots=%d AllSlotAttribute=%d SlotAttributeIndexes=%d fonte=%s | %s", tostring(P.safe(function() return m:GetClass():GetFName():ToString() end)),
            tostring(P.valid(cm)), tostring(P.valid(cont)), nSlots, n, n2, tostring(fonte), table.concat(conteudo, " ")))
        if t then
            local txt = {}
            for i = 1, #t do txt[#txt + 1] = tostring(t[i]) end
            logF("maquina atributos por slot (1=entrada 2=saida): [" .. table.concat(txt, ",") .. "]")
        end
    end
    attrCache[k] = t or false
    return t
end
local function moverSite(m, cont, baus_, restante, rz, maquina, k)
    local arr, n = slots(cont)
    if not arr or n == 0 then return 0 end
    local attrs
    if maquina then
        attrs = atributosDe(m, k)
        if not attrs then
            if nMaqAviso < 3 then nMaqAviso = nMaqAviso + 1; logF("maquina sem atributos de slot legiveis: ignorada (nao mexo em materiais)") end
            return 0
        end
    end
    local movido = 0
    for i = 1, n do
        if restante - movido <= 0 then break end
        local sl = (not attrs or attrs[i] == 2 or (attrs[i] == 4 and i == n)) and P.safe(function() return arr[i] end) or nil   -- saida: 2 (PublicOutput) ou o ultimo slot "CannotTransport" (produto que o pal nao leva: forja de equipamento)
        local id = sl and idDe(sl)
        local total = sl and qtdDe(sl) or 0
        if sl and id and id ~= "None" and id ~= "" and total > 0 then
            if dinamico(sl) then
                rz.dinamico = rz.dinamico + 1
                if maquina and nMaqDin < 6 then nMaqDin = nMaqDin + 1; logF("maquina: " .. id .. " x" .. total .. " tem durabilidade propria: fica na saida") end
            else
                local quero = math.min(total, restante - movido)
                AUD.ini(maquina and "maquina" or "site", k, id, total, quero)
                local cabe, plano, grupo = guardar(baus_, id, quero, sl, rz)
                if cabe <= 0 then
                    AUD.descartar()
                    if plano then rz.semEspaco = rz.semEspaco + 1 end
                else
                    AUD.plano(cabe)
                    local novo = total - cabe
                    if not aplicarPlano(plano) then                          -- 1o o destino (conferido); so depois sai da origem
                        desfazerPlano(plano)
                        pcall(AUD.fim, "REVERTIDO_DESTINO_FALHOU", total, total)
                        rz.escritaFalhou = rz.escritaFalhou + 1
                    else
                        if novo > 0 then pcall(function() sl.StackCount = novo end) else escrever(sl, "None", 0, cont) end
                        pcall(function() sl:OnRep_StackCount() end)
                        pcall(function() cont:OnUpdateSlotContent(sl) end)
                        local okLeitura = (novo > 0 and qtdDe(sl) == novo) or (novo == 0 and qtdDe(sl) == 0)
                        if okLeitura then
                            movido = movido + cabe
                            contabilizar(id, grupo, cabe)
                            pcall(AUD.fim, "OK", total, qtdDe(sl))
                            if nSite < 12 then nSite = nSite + 1; logF(string.format("%s: %d x %s tirados %s (slot %d, restam %d) -> %s", maquina and "maquina" or "site", cabe, id, maquina and "da saida da maquina" or "do site", i, novo, grupo)) end
                        else
                            escrever(sl, id, total, cont)                    -- a origem nao aceitou: devolve e desfaz o destino
                            desfazerPlano(plano)
                            pcall(AUD.fim, "REVERTIDO_ORIGEM_NAO_ACEITOU", total, qtdDe(sl))
                            rz.retirarFalhou = rz.retirarFalhou + 1
                        end
                    end
                end
            end
        end
    end
    if movido > 0 then
        pcall(function() m:OnUpdateContainerContent(cont) end)
        if maquina then pcall(function() m:OnUpdateContainerContentInServer(cont) end) end
    end
    return movido
end

-- ------------------------------------------------------------ rodada
local novos = {}                                                                 -- drops criados desde a ultima rodada (NotifyOnNewObject)
local lista, listaT, cursor = nil, -1000, 1                                      -- varredura completa dos drops
local listaSites, listaSitesT = nil, -1000
local listaMaq, listaMaqT = nil, -1000
local rodadaN = 0
local cand = {}                                                                  -- [k] = { m, d, chave, site }
local fora = {}                                                                  -- [k] = hora em que o drop foi visto fora do alcance
local bloq = {}                                                                  -- drops que nao da para mover agora: pula por 60 s
local bausCache = {}                                                             -- [chave da base] = { t, lista, raio }
local basesCache, basesCacheT = nil, -1000
local pendente = false                                                           -- sobrou trabalho: a proxima rodada vem em 1 s (nao 3 s)
P.aoTrocar(cand, bausCache, bloq, fora, posCache, novos, grupoCache, ixPorBau, ixBuild, scanBaus, attrCache)
P.aoNovoMundo(function() guildaCont = nil end)
P.aoNovoMundo(function() lista, listaT, cursor, listaSites, listaSitesT, basesCache, basesCacheT = nil, -1000, 1, nil, -1000, nil, -1000; listaMaq, listaMaqT = nil, -1000 end)

local notificados = 0
local sujoBases, sujoBaus, sujoSites, sujoMaq = false, false, false, false          -- algo novo foi construido: refaz a lista (FindAllOf custa ~80 ms cada)
for _, cl in ipairs({ "PalBaseCampModel" }) do pcall(NotifyOnNewObject, "/Script/Pal." .. cl, function() sujoBases = true end) end
for _, cl in ipairs({ "PalMapObjectItemChestModel", "PalMapObjectGuildChestModel", "PalMapObjectPalFoodBoxModel" }) do
    pcall(NotifyOnNewObject, "/Script/Pal." .. cl, function() sujoBaus = true end)
end
pcall(NotifyOnNewObject, "/Script/Pal.PalMapObjectMultiProductModel", function() sujoSites = true end)
pcall(NotifyOnNewObject, "/Script/Pal.PalMapObjectConvertItemModel", function() sujoMaq = true end)
pcall(NotifyOnNewObject, "/Script/Pal.PalMapObjectDropItemModel", function(o)
    notificados = notificados + 1
    if #novos < 4000 then novos[#novos + 1] = { m = o, t = P.t } end             -- so guarda: o objeto ainda nao esta pronto para ser lido
end)

local function listarBases()
    if basesCache and (P.t - basesCacheT) < 120 and not sujoBases then return basesCache end
    sujoBases = false
    local out = {}
    local bases = P.safe(function() return FindAllOf("PalBaseCampModel") end)
    for _, camp in ipairs(bases or {}) do
        if P.valid(camp) and P.safe(function() return camp.bDisposed end) ~= true
            and not tostring(P.safe(function() return camp:GetFullName() end) or ""):find("Default__") then
            local tr = P.safe(function() return camp:GetTransform() end)
            local t = tr and P.safe(function() return tr.Translation end)
            local cx, cy = t and P.num(t.X), t and P.num(t.Y)
            if cx then
                out[#out + 1] = { cx = cx, cy = cy, raioBase = P.num(P.safe(function() return camp:GetRange() end)) or ALCANCE_PADRAO, chave = string.format("%.0f:%.0f", cx, cy) }
            end
        end
    end
    basesCache, basesCacheT = out, P.t
    return out
end

local function classificar(m, k, ativas, t0)
    local x, y = posCache_(m, k, t0, ORCAMENTO_MS)
    if not x then return nil, false end
    local melhor
    for _, a in ipairs(ativas) do
        local d = math.sqrt((x - a.cx) ^ 2 + (y - a.cy) ^ 2)
        if d <= a.raio and (not melhor or d < melhor.d) then melhor = { m = m, d = d, chave = a.chave } end
    end
    return melhor, true
end

local function rodada()
    local tIni = os.clock()
    local t0 = tIni
    local function gasto() return (os.clock() - t0) * 1000 end
    local fase = {}
    local function marca(nome) fase[#fase + 1] = string.format("%s=%.0f", nome, gasto()); end
    local nivel = C.nivel()
    if nivel < 1 then pendente = false; return end                               -- nivel 0: ainda nao comprado
    local limite, multAlcance = C.faixa(nivel)
    pendente = false
    local bases = listarBases()
    C.stats.bases = #bases
    if #bases == 0 then return end                                               -- sem base nao ha o que fazer (e perguntar ao jogo derruba)
    marca("bases")

    -- 1) bases com armazenamento no alcance (a lista de baus e refeita a cada 60 s, uma base por rodada)
    local ativas, refeitas, nBaus = {}, 0, 0
    if sujoBaus then sujoBaus = false; for _, bc in pairs(bausCache) do bc.t = -1e9 end; for k in pairs(scanBaus) do scanBaus[k] = nil end end
    for _, base in ipairs(bases) do
        local raio = base.raioBase * multAlcance
        local bc = bausCache[base.chave]
        if not bc or (P.t - bc.t) > RELISTAR_BAUS or bc.raio ~= raio then
            if refeitas < 1 then
                refeitas = refeitas + 1
                local lb, st = baus(base.cx, base.cy, raio)
                bc = { t = P.t, lista = lb, raio = raio, st = st }
                bausCache[base.chave] = bc
                if nDiag < 10 then
                    nDiag = nDiag + 1
                    local nomes = {}
                    for i, b in ipairs(lb) do if i <= 14 then nomes[#nomes + 1] = string.format("%s:%s@%.0f", b.tipo, (tostring(b.nome):gsub("PalMapObject", ""):gsub("Model", "")), b.d) end end
                    log(string.format("base %s: alcance %.0f cm; %d baus no alcance de %d achados [%s] sem container: %d %s | %s", base.chave, raio, #lb, st.achados, table.concat(st.porClasse, ", "), st.semContainer, st.semNomes or "", table.concat(nomes, ", ")))
                end
            end
        end
        if bc and bc.lista then
            local viva, mudou = {}, false
            for _, b in ipairs(bc.lista) do                                       -- baus desmontados desde a ultima lista saem agora
                if registrado(b.m) then viva[#viva + 1] = b else mudou = true end
            end
            if mudou then bc.lista = viva end
            if #bc.lista > 0 then
                ativas[#ativas + 1] = { cx = base.cx, cy = base.cy, raio = raio, baus = bc.lista, chave = base.chave }
                nBaus = nBaus + #bc.lista
            end
        end
    end
    C.stats.baus = nBaus
    marca("baus")
    if #ativas == 0 then return end
    pcall(jorRestaurar, ativas)

    -- 2) drops novos (NotifyOnNewObject) e varredura completa (a cada 60 s, em fatias)
    do
        local resto = {}
        for _, e in ipairs(novos) do
            if gasto() > CLASSIFICAR_MS then resto[#resto + 1] = e
            elseif P.valid(e.m) then
                if registrado(e.m) then
                    local k = chaveDe(e.m)
                    local c = classificar(e.m, k, ativas, t0)
                    cand[k] = c
                    if not c then fora[k] = P.t end
                elseif (P.t - e.t) < 30 then resto[#resto + 1] = e end           -- ainda nao registrado: tenta de novo
            end
        end
        for i = #novos, 1, -1 do novos[i] = nil end
        for _, e in ipairs(resto) do novos[#novos + 1] = e end
    end
    if not lista or (P.t - listaT) > (notificados > 0 and RELISTAR_DROPS or 30) then
        local tf = os.clock()
        lista = P.safe(function() return FindAllOf("PalMapObjectDropItemModel") end) or {}
        listaT, cursor = P.t, 1
        if nDiag < 14 then nDiag = nDiag + 1; log(string.format("%d drops no mundo (lista em %.0f ms), %d base(s) com armazenamento no alcance, %d avisos de drop novo", #lista, (os.clock() - tf) * 1000, #ativas, notificados)) end
        marca("lista")
    end
    local feitos = 0
    local limClass = gasto() + CLASSIFICAR_MS
    while cursor <= #lista and feitos < FATIA and gasto() < limClass do
        local m = lista[cursor]
        cursor = cursor + 1
        if P.valid(m) then
            local k = chaveDe(m)
            if not (fora[k] and (P.t - fora[k]) < TTL_FORA) and not cand[k] then
                feitos = feitos + 1
                local c, ok = classificar(m, k, ativas, t0)
                if ok then
                    if bloq[k] and (P.t - bloq[k]) < 60 then c = nil end
                    cand[k] = c
                    if not c then fora[k] = P.t end
                end
            end
        end
    end
    marca("classif")

    -- 2b) sites de producao no alcance (poucos: classificados inteiros)
    if not listaSites or sujoSites or (P.t - listaSitesT) > RELISTAR_SITES then
        listaSites = P.safe(function() return FindAllOf("PalMapObjectMultiProductModel") end) or {}
        listaSitesT = P.t
        sujoSites = false
    end
    for _, m in ipairs(listaSites) do
        if P.valid(m) then
            local k = chaveDe(m)
            local c, ok = classificar(m, k, ativas, t0)
            if ok then
                if c then c.site = true end
                if bloq[k] and (P.t - bloq[k]) < 20 then c = nil end
                cand[k] = c
            end
        end
    end
    -- 2c) maquinas de producao (bancadas, forjas...): so as de producao, a cada 2 rodadas (6 s)
    rodadaN = rodadaN + 1
    if not listaMaq or sujoMaq or (P.t - listaMaqT) > RELISTAR_SITES then
        listaMaq = P.safe(function() return FindAllOf("PalMapObjectConvertItemModel") end) or {}
        listaMaqT = P.t
        sujoMaq = false
    end
    for _, m in ipairs(listaMaq) do
        if P.valid(m) then
            local k = chaveDe(m)
            local c, ok = classificar(m, k, ativas, t0)
            if ok then
                if c then c.site = true; c.maquina = true end
                if bloq[k] and (P.t - bloq[k]) < 8 then c = nil end
                cand[k] = c
            end
        end
    end
    marca("sites")

    -- 3) indice dos slots dos baus; so move quando todos os baus ativos estao indexados
    local indexado = true
    local limIdx = gasto() + INDEXAR_MS
    for _, a in ipairs(ativas) do
        for _, b in ipairs(a.baus) do
            if not indexar(b, limIdx, t0) then indexado = false; break end
        end
        if not indexado then break end
    end
    marca("indice")
    if not indexado then pendente = true; return end

    -- 4) move os candidatos (mais perto da Palbox primeiro), com cota por base
    local ord = {}
    for k, c in pairs(cand) do ord[#ord + 1] = { k = k, c = c } end
    table.sort(ord, function(a, b) return a.c.d < b.c.d end)
    C.stats.candidatos = #ord
    local usado, movidos, nDrops, tentados = {}, 0, 0, 0
    local rz = { semContainer = 0, semSlot = 0, dinamico = 0, semEspaco = 0, retirarFalhou = 0, escritaFalhou = 0, off = 0 }
    local restou = false
    for _, e in ipairs(ord) do
        local chave = e.c.chave
        chaveAtual = chave
        local cota = limite - (usado[chave] or 0)
        if cota > 0 then
            if gasto() > ORCAMENTO_MS then restou = true; break end
            local m = e.c.m
            if not P.valid(m) or P.safe(function() return m.bDisposed end) == true then
                cand[e.k] = nil
            else
                local baus_, aBase
                for _, a in ipairs(ativas) do if a.chave == chave then baus_ = a.baus; aBase = a; break end end
                baseAtual, distAtual = aBase, e.c.d
                if baus_ then
                    tentados = tentados + 1
                    local cont = containerDe(m)
                    if not cont then
                        rz.semContainer = rz.semContainer + 1
                        cand[e.k] = nil
                    elseif e.c.maquina and rodadaN % 2 == 1 then
                        -- maquinas so nas rodadas pares (a cada 6 s); fica para a proxima
                    elseif e.c.site then
                        local mv = moverSite(m, cont, baus_, cota, rz, e.c.maquina, e.k)
                        if mv > 0 then usado[chave] = (usado[chave] or 0) + mv; movidos = movidos + mv; nDrops = nDrops + 1
                        else bloq[e.k] = P.t end                     -- sem espaco para o que ele tem: nao insiste por 20 s
                    else
                        local arr, n = slots(cont)
                        local sl = arr and n > 0 and P.safe(function() return arr[1] end)
                        local id = sl and idDe(sl)
                        local total = sl and qtdDe(sl) or 0
                        if not (sl and id and id ~= "None" and id ~= "" and total > 0) then
                            rz.semSlot = rz.semSlot + 1
                            cand[e.k] = nil; bloq[e.k] = P.t
                        elseif dinamico(sl) then
                            rz.dinamico = rz.dinamico + 1
                            cand[e.k] = nil; bloq[e.k] = P.t
                        else
                            local quero = math.min(total, cota)
                            AUD.ini("drop", e.k, id, total, quero)
                            local cabe, plano, grupo = guardar(baus_, id, quero, sl, rz)
                            AUD.plano(cabe)
                            if cabe <= 0 then
                                AUD.descartar()
                                if plano then rz.semEspaco = rz.semEspaco + 1 end
                                cand[e.k] = nil; bloq[e.k] = P.t
                            elseif not aplicarPlano(plano) then                 -- 1o o destino (conferido); so depois some com o drop
                                desfazerPlano(plano)
                                pcall(AUD.fim, "REVERTIDO_DESTINO_FALHOU", total, total)
                                rz.escritaFalhou = rz.escritaFalhou + 1
                                bloq[e.k] = P.t
                            elseif retirar(m, cont, sl, id, total, cabe) then
                                falhas = 0
                                usado[chave] = (usado[chave] or 0) + cabe
                                movidos = movidos + cabe; nDrops = nDrops + 1
                                contabilizar(id, grupo, cabe)
                                pcall(AUD.fim, "OK", total, cabe >= total and 0 or qtdDe(sl))
                                if cabe >= total then cand[e.k] = nil end
                            else
                                desfazerPlano(plano)                                -- o drop nao saiu do chao: o destino volta ao que era
                                pcall(AUD.fim, "REVERTIDO_DROP_NAO_SAIU", total, total)
                                falhas = falhas + 1
                                rz.retirarFalhou = rz.retirarFalhou + 1
                                log(string.format("o jogo nao removeu o drop de %s (falha %d/%d)", id, falhas, MAX_FALHAS))
                                if falhas >= MAX_FALHAS then
                                    desligado = true
                                    C.stats.desligado = true
                                    log("DESLIGADO: nao consegui remover drops do chao com seguranca")
                                    return
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    marca("mover")
    pendente = restou or #novos > 0
    local ms = (os.clock() - tIni) * 1000
    local s = C.stats
    s.rodadas, s.ultimoMs, s.ultimoItens = s.rodadas + 1, ms, movidos
    if ms > s.maxMs then s.maxMs = ms end
    s.nivel, s.limite, s.alcance = nivel, limite, multAlcance
    if movidos > 0 then
        log(string.format("%d itens (%d drops/sites) guardados | Conquerer Lv %d: limite %s por base, alcance x%.2f | %.0f ms | restam %d candidatos (semEspaco=%d dinamico=%d semSlot=%d off=%d)",
            movidos, nDrops, nivel, limite == INF and "sem limite" or tostring(limite), multAlcance, ms, math.max(0, #ord - nDrops), rz.semEspaco, rz.dinamico, rz.semSlot, rz.off))
    end
    if janela.n > 0 and (P.t - janelaT) >= 60 then                      -- resumo a cada 60 s: o que foi coletado e para onde (grupo -> destino)
        local g, l = {}, {}
        for gid, q in pairs(janela.grupos) do g[#g + 1] = string.format("%s=%d->%s", gid, q, C.destino(gid)) end
        for id, q in pairs(janela.ids) do l[#l + 1] = { id, q } end
        table.sort(l, function(a, b) return a[2] > b[2] end)
        local t = {}
        for i, e in ipairs(l) do if i <= 16 then t[#t + 1] = e[1] .. "=" .. e[2] end end
        logF("resumo 60s: " .. table.concat(g, " ") .. " | itens: " .. table.concat(t, ", "))
        for chave, jb in pairs(janela.bases) do
            local li = {}
            for id, q in pairs(jb.ids) do li[#li + 1] = { id, q } end
            table.sort(li, function(a, b) return a[2] > b[2] end)
            local tt = {}
            for i, e in ipairs(li) do if i <= 8 then tt[#tt + 1] = e[1] .. "=" .. e[2] end end
            logF(string.format("  base %s: %d itens | %s", chave, jb.n, table.concat(tt, ", ")))
        end
        janela, janelaT = { grupos = {}, ids = {}, n = 0, bases = {} }, P.t
    elseif janelaT == 0 then janelaT = P.t end
    if ms > 40 and nPerf < 12 then
        nPerf = nPerf + 1
        log(string.format("PERF rodada %.0f ms: %s", ms, table.concat(fase, " ")))
    end
end

local nErro = 0

-- Pausa durante salvamentos: o jogo serializa os baus e os modelos de objetos de mapa nessa hora; mexer neles em paralelo e o ponto em que
-- o crash do primeiro autosave apareceu. O gancho so grava um numero (nenhuma chamada a objeto do jogo).
local pausaAte = 0
for _, h in ipairs({
    { "/Script/Pal.PalSaveGameManager:StartWorldDataAutoSave", 14 },
    { "/Script/Pal.PalSaveGameManager:StartLocalWorldDataAutoSave", 14 },
    { "/Script/Pal.PalCloudSaveManager:EventOnWorldAutoSaveStart", 7 },
}) do
    pcall(RegisterHook, h[1], function() P.saveEm = os.clock(); local t = os.clock() + h[2]; if t > pausaAte then pausaAte = t end end)
end
-- No cliente de servidor dedicado quem coleta e o servidor: os numeros da aba Coletor vem do estado que ele publica
-- em srv_state.txt (colbases, colbaus, colcand, colitens, colu, colms, colrod, coloff). Antes a aba ficava toda em 0
-- no cliente mesmo com o coletor rodando no servidor.
function C.espelharSrv()
    local SC = P.servcmd
    local e = SC and SC.estadoSrv and SC.estadoSrv()
    if type(e) ~= "table" then return end
    local s = C.stats
    local function n(k, campo) local v = tonumber(e[campo]); if v then s[k] = v end end
    n("bases", "colbases"); n("baus", "colbaus"); n("candidatos", "colcand"); n("itens", "colitens")
    n("ultimoItens", "colu"); n("ultimoMs", "colms"); n("rodadas", "colrod")
    s.desligado = (e.coloff == "1")
end

function P.coletorTick(b)
    pcall(jorGravar)
    if desligado or not C.ligado() then return end
    -- Cliente de servidor dedicado: quem coleta e o SERVIDOR (ele recebe o nivel comprado pelo "coletor nivel N" do
    -- servcmd e mexe nos baus/drops de verdade). No cliente a rodada so alteraria copias locais (replicadas) dos baus.
    if P.servcmd and P.servcmd.clienteRemoto then
        local okr, remoto = pcall(P.servcmd.clienteRemoto)
        if okr and remoto == true then pcall(C.espelharSrv); return end
    end
    if os.clock() < pausaAte then return end
    if pendente then if (b or 0) % 4 ~= 3 then return end elseif (b or 0) % INTERVALO ~= 7 then return end   -- com trabalho acumulado: a cada 1 s
    if P.mundoDesde and (P.t - P.mundoDesde) < ESPERA_MUNDO then return end
    if C.nivel() < 1 then return end
    local ok, e = pcall(rodada)
    if not ok and nErro < 10 then nErro = nErro + 1; logF("ERRO na rodada: " .. tostring(e)) end
    AUD.tx = nil
    pcall(AUD.resumoSe)
    pcall(AUD.flush)
end

-- ------------------------------------------------------------ aba do F10
local function fmt(n)
    if n == INF then return "no limit" end
    if n >= 1000000 then return string.format("%.1fM", n / 1000000) end
    if n >= 10000 then return string.format("%dk", math.floor(n / 1000)) end
    local s = tostring(math.floor(n))
    return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end
function P.abaColetor(ui)
    local W = ui.U.W
    local nivel = C.nivel()
    local limite, mult = C.faixa(nivel)
    local s = C.stats
    ui.t("tituloOuro", 40, 185, 1.1, "COLLECTOR")
    ui.botao(W - 250, 176, 210, 40, C.ligado() and "Collector: ON" or "Collector: OFF", C.ligado(), function() C.alternar() end, C.ligado() and "verde" or "vermelho")
    ui.t("textoSuave", 40, 224, 0.8, "Built into your Palbox. Every 3 seconds it gathers the loose items on the ground of your base (ore, wood, drops,")
    ui.t("textoSuave", 40, 248, 0.8, "mining and logging sites) plus the stock piled up inside production sites, and stores them in your chests.")
    ui.t("textoSuave", 40, 272, 0.8, "Buy its levels with gold, one at a time. Each level raises the limit and the reach.")
    ui.t("textoSuave", 40, 296, 0.8, "The limit counts units (40 wood = 40) and applies to each base.")
    if nivel < 1 then
        ui.t("texto", 40, 330, 0.9, "Your level: 0     Locked: buy level 1 to turn the Collector on")
    else
        if limite == INF then
            ui.t("texto", 40, 330, 0.9, P.TF("Your level: %d of %d     Limit: none     Reach: x%.2f of the base area", nivel, #C.FAIXAS, mult))
        else
            ui.t("texto", 40, 330, 0.9, P.TF("Your level: %d of %d     Limit: %s per round     Reach: x%.2f of the base area", nivel, #C.FAIXAS, fmt(limite), mult))
        end
    end

    local y = 370
    ui.t("tituloOuro", 40, y, 0.95, "Levels")
    y = y + 32
    local tem = (P.itemContar and (P.itemContar({ Money = true }) or {}).Money) or 0
    for i, f in ipairs(C.FAIXAS) do
        local atual = (i == nivel)
        local comprado, proximo = i <= nivel, i == nivel + 1
        ui.caixa(30, y - 4, W - 60, 34, atual and "cartao" or "celula", atual and "borda" or nil)
        local cor = atual and "tituloOuro" or (comprado and "texto" or "textoSuave")
        ui.t(cor, 44, y + 2, 0.85, P.TF("Level %d", f[1]))
        ui.t(cor, 190, y + 2, 0.85, f[2] == INF and "No limit per round" or P.TF("%s items per round", fmt(f[2])))
        ui.t(cor, 470, y + 2, 0.85, P.TF("Base area x%.2f", f[3]))
        ui.t(cor, 640, y + 2, 0.85, P.TF("Price: %s Gold", milhar(f[4])))
        if comprado then
            ui.t(cor, W - 290, y + 2, 0.85, "Owned")
        elseif proximo then
            local pedindo = (C.confirma == i and P.t < (C.confirmaAte or 0))
            local lbl = pedindo and "Click again to confirm" or (tem >= f[4] and "Buy" or "Not enough gold")
            local idx = i
            ui.botao(W - 300, y - 2, 250, 30, lbl, pedindo or tem >= f[4], function()
                if C.confirma == idx and P.t < (C.confirmaAte or 0) then
                    C.confirma = nil
                    C.comprar()
                else
                    C.confirma, C.confirmaAte = idx, P.t + 8
                end
            end, pedindo and "vermelho" or nil)
        else
            ui.t(cor, W - 290, y + 2, 0.85, "Locked")
        end
        y = y + 38
    end

    y = y + 16
    ui.t("tituloOuro", 40, y, 0.95, "Where each kind of item goes")
    y = y + 30
    ui.t("textoSuave", 40, y, 0.8, "Click a button to change it. Without that kind of storage in reach, the item goes to the nearest chest.")
    y = y + 24
    ui.t("textoSuave", 40, y, 0.8, "Items with durability (weapons, armor) stay on the ground. Machines and production buildings are never touched.")
    y = y + 36
    for _, g in ipairs(C.GRUPOS) do
        local dest = C.destinoExibicao(g.id)
        ui.caixa(30, y - 6, W - 60, 56, "celula", nil)
        ui.t("texto", 44, y, 0.9, g.nome)
        ui.t("textoSuave", 44, y + 26, 0.72, g.desc)
        local gid = g.id
        ui.botao(W - 300, y - 1, 250, 40, C.DESTINO_NOME[dest] or dest, dest ~= C.padrao(g.id), function() C.ciclarDestino(gid) end, dest == "off" and "vermelho" or nil)
        local tot = s.grupos[g.id]
        if tot and tot > 0 then ui.t("info", W - 400, y + 8, 0.8, fmt(tot)) end
        y = y + 62
    end
    ui.botao(40, y + 4, 300, 38, "Reset all to default", false, function() C.restaurarDestinos() end)
    y = y + 62

    ui.t("tituloOuro", 40, y, 0.95, "Status")
    y = y + 32
    ui.t("texto", 40, y, 0.85, string.format("Bases: %d     Storages in reach: %d     Waiting: %d     Collected this session: %s", s.bases, s.baus, s.candidatos, fmt(s.itens)))
    y = y + 28
    ui.t("textoSuave", 40, y, 0.8, P.TF("Last round: %s items in %.0f ms     Slowest: %.0f ms%s", fmt(s.ultimoItens), s.ultimoMs, s.maxMs, s.desligado and P.T("     STOPPED (see log)") or ""))
end

P.log("coletor: carregado (grupos de itens, destinos, cota por base)")
return C
