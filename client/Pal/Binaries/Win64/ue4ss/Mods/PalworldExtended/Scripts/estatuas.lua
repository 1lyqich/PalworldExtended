-- Estatuas (reliquias) com bonus extras, lidos do nivel que o proprio jogo grava. Nada vai para o save: tudo e
-- recalculado ao carregar e quando um nivel muda.
--   Sphere Tracking : +1,5% de chance de pal brilhante por nivel
--   EXP Bonus       : +1,5% de chance de pal predador por nivel
--   Rainbow Fortune : +5% de drop dos predadores por nivel
--   Swim Speed      : +2,5% de drop dos inimigos (para o jogador) por nivel
-- Bencao (3 passivas invisiveis no SEU personagem, colocadas uma vez; os valores sao reescritos aqui a cada mudanca):
--   Climbing -5% dano de queda | Status +10% machado em arvores | Endurance +10% picareta em pedras
--   Satiety +1000 de carga | Movement Speed +2% ataque seu e +2% do pal do time
--   Capture +1% ataque, Food Preservation +4% defesa, Jump +4% HP, Flighty +4% trabalho dos pals da base
local P = PWE
local okE, E = pcall(require, "dados_estatuas")
if not okE or type(E) ~= "table" then E = {} end
local TIPO = { CapturePower = 0, HungerReduction = 1, SwimSpeed = 2, FoodDecayReduction = 3, JumpPower = 4, GliderSpeed = 5,
               ClimbSpeed = 6, StatusAilmentResist = 7, StaminaReduction = 8, SphereHoming = 9, ExpBonus = 10,
               RainbowPassiveRate = 11, MoveSpeed = 12 }
P.estatuas = { niveis = {}, aplicado = nil }
local S = P.estatuas

local function registro()
    local pc = P.controle()
    local ps = P.valid(pc) and P.safe(function() return pc.PlayerState end)
    if not P.valid(ps) then return nil end
    local rd = P.safe(function() return ps:GetRecordData() end) or P.safe(function() return ps.RecordData end)
    return P.valid(rd) and rd or nil
end
local function nivel(rd, nome)
    return P.num(P.safe(function() return rd:GetRelicLevelByType(TIPO[nome]) end)) or 0
end

-- tabela de drops: guarda o valor original de cada linha uma vez e reaplica o multiplicador
local originais = {}
local function lerOriginais(row, o)             -- le Rate/min/Max de ate 10 posicoes (para no primeiro campo que nao existe)
    for i = 1, 10 do
        local r = row["Rate" .. i]
        if type(r) ~= "number" then r = P.num(r) end
        if r == nil then return end
        local mn, mx = row["min" .. i], row["Max" .. i]
        if type(mn) ~= "number" then mn = P.num(mn) end
        if type(mx) ~= "number" then mx = P.num(mx) end
        o[i] = { r, mn or 0, mx or 0 }
    end
end
local function escreverRate(row, i, nr, mn, mx)
    row["Rate" .. i] = nr
    row["min" .. i] = mn
    row["Max" .. i] = mx
end
local dropEst = nil          -- estado da gravacao em fatias: { mG, mP, pos, n }
local function drops(mGeral, mPredador, orcMs)
    -- sem estatuas (multiplicadores 1.0) e sem nada alterado antes: a tabela ja esta como o jogo a fez, nao precisa percorrer
    if mGeral == 1.0 and mPredador == 1.0 and next(originais) == nil then return 0, true end
    local est = dropEst
    if not est or est.mG ~= mGeral or est.mP ~= mPredador then est = { mG = mGeral, mP = mPredador, pos = 0, n = 0 }; dropEst = est end
    local idx, parou, t0 = 0, false, os.clock()
    for _, caminho in ipairs({ "/Game/Pal/DataTable/Character/DT_PalDropItem.DT_PalDropItem",
                              "/Game/Pal/DataTable/Character/DT_PalDropItem_Common.DT_PalDropItem_Common" }) do
        local dt = P.safe(function() return StaticFindObject(caminho) end)
        if P.valid(dt) then
            pcall(function()
                dt:ForEachRow(function(nome, row)
                    idx = idx + 1
                    if idx <= est.pos or parou then return end
                    if orcMs and (os.clock() - t0) * 1000 > orcMs then parou = true; return end
                    est.pos = idx
                    local s = type(nome) == "string" and nome or select(2, pcall(nome.ToString, nome))
                    local k = caminho .. "|" .. tostring(s)
                    local o = originais[k]
                    if not o then
                        o = {}
                        pcall(lerOriginais, row, o)
                        local cid = row.CharacterID
                        local okC, cs = pcall(function() return cid:ToString() end)
                        o.pred = okC and type(cs) == "string" and (cs:find("^PREDATOR_") ~= nil or cs:find("^SIEGEC_PREDATOR_") ~= nil)
                        originais[k] = o
                    end
                    local m = mGeral * (o.pred and mPredador or 1.0)
                    for i, v in ipairs(o) do
                        local r, mn, mx = v[1], v[2], v[3]
                        if r > 0 and mx > 0 then
                            local alvo = r * m
                            local nr = math.min(100.0, alvo)
                            local q = alvo / nr                              -- o que passa de 100% vira quantidade
                            pcall(escreverRate, row, i, nr, math.max(mn, math.floor(mn * q + 0.5)), math.max(mx, math.floor(mx * q + 0.5)))
                        end
                    end
                    est.n = est.n + 1
                end)
            end)
        end
    end
    if parou then return est.n, false end
    dropEst = nil
    return est.n, true
end

local gsCache, dropsUlt, dropsN = nil, nil, 0
local dropsPend, dropsChain = nil, false
local function dropsContinuar()
    dropsChain = false
    local p = dropsPend
    if not p then return end
    if P.carregando then dropsChain = true; ExecuteWithDelay(2000, function() ExecuteInGameThread(dropsContinuar) end); return end
    local ok, nn, fim = pcall(drops, p[1], p[2], 15)
    if not ok then P.log("estatuas: erro nos drops: " .. tostring(nn)); dropsPend = nil; return end
    dropsN = nn
    if fim then
        dropsUlt = p[1] .. "|" .. p[2]; dropsPend = nil
        P.log(string.format("estatuas: drops gravados (%d linhas)", nn))
    else
        dropsChain = true
        ExecuteWithDelay(250, function() ExecuteInGameThread(dropsContinuar) end)
    end
end
local function aplicar(nv)
    if not P.valid(gsCache) then gsCache = P.safe(function() return FindFirstOf("PalGameSetting") end) end
    local gs = gsCache
    if P.valid(gs) then
        pcall(function() gs.RarePal_AppearanceProbability = (E.brilhante or 0.4) + 1.5 * nv.SphereHoming end)
        pcall(function() gs.PredatorPal_AppearanceProbability = (E.predador or 10.0) + 1.5 * nv.ExpBonus end)
    end
    local mG, mP = 1 + 0.025 * nv.SwimSpeed, 1 + 0.05 * nv.RainbowPassiveRate
    if dropsUlt ~= mG .. "|" .. mP then                      -- reescrever ~9000 linhas so quando o multiplicador mudou
        dropsPend = { mG, mP }
        if not dropsChain then dropsContinuar() end          -- 1a fatia agora; o resto em segundo plano (15 ms por passo)
    end
    local n = dropsN
    P.log(string.format("estatuas: brilhante +%.1f%%, predador +%.1f%%, drop x%.2f, drop de predador x%.2f (%d linhas)",
        1.5 * nv.SphereHoming, 1.5 * nv.ExpBonus, 1 + 0.025 * nv.SwimSpeed, 1 + 0.05 * nv.RainbowPassiveRate, n))
end

-- valores das passivas PX_Relic_* (EffectValue1..4) pelo nivel de cada estatua
local function valoresBencao(nv)
    return {
        PX_Relic_A = { 5.0 * nv.ClimbSpeed, 10.0 * nv.StatusAilmentResist, 10.0 * nv.StaminaReduction, 1000.0 * nv.HungerReduction },
        PX_Relic_B = { 2.0 * nv.MoveSpeed, 0.0 },              -- o do pal vai direto nele (PX_Relic_P, abaixo)
        PX_Relic_P = { 2.0 * nv.MoveSpeed },
        PX_Relic_M = (function()                                  -- maestrias: velocidade (corte/mineracao) e quantidade (media das duas)
            local a, m = P.maestria and P.maestria.bonus("arvores") or 0, P.maestria and P.maestria.bonus("mineracao") or 0
            return { a, m, (a + m) / 2 }
        end)(),
        PX_Relic_C = { 1.0 * nv.CapturePower, 4.0 * nv.FoodDecayReduction, 4.0 * nv.JumpPower, 4.0 * nv.GliderSpeed },
        PX_Conquer_CD = { ({ 0, 15, 30, 75 })[(P.conquerer and P.conquerer.nivelHabilidade("cooldown") or 0) + 1] or 0 },
    }
end
local function bencao(nv)
    local V = valoresBencao(nv)
    local n = 0
    -- as 2 tabelas de passivas (milhares de linhas) so sao reescritas quando algum valor das 5 passivas PX_Relic_* mudou
    local ks, pv = {}, {}
    for k in pairs(V) do ks[#ks + 1] = k end
    table.sort(ks)
    for _, k in ipairs(ks) do
        local t = {}
        for i, x in ipairs(V[k]) do t[i] = tostring(x) end
        pv[#pv + 1] = k .. ":" .. table.concat(t, ",")
    end
    local vk = table.concat(pv, ";")
    local pularV = (vk == S.vkGravado)
    if pularV then n = S.nBencao or 0 end
    for _, caminho in ipairs(pularV and {} or { "/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main.DT_PassiveSkill_Main",
                              "/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main_Common.DT_PassiveSkill_Main_Common" }) do
        local dt = P.safe(function() return StaticFindObject(caminho) end)
        if P.valid(dt) then
            pcall(function()
                dt:ForEachRow(function(nome, row)
                    local k = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
                    local v = k and V[k]
                    if v then
                        for i, x in ipairs(v) do pcall(function() row["EffectValue" .. i] = x end) end
                        n = n + 1
                    end
                end)
            end)
        end
    end
    if not pularV then S.vkGravado, S.nBencao = vk, n end
    -- coloca (ou renova) as passivas direto no componente de passivas do SEU personagem (como o jogo faz com as
    -- passivas de equipamento). Nada vai para o save: o "dono" e o PlayerState, limpo e refeito a cada mudanca.
    local ip, ator = P.jogadorIP()
    if not P.valid(ator) then return false end
    for _, pid in ipairs({ "PX_Relic_A", "PX_Relic_B", "PX_Relic_C", "PX_Relic_M" }) do         -- versao antiga: tirava do save
        if P.valid(ip) then pcall(function() ip:RemovePassiveSkill(FName(pid)) end) end
    end
    local comp = P.safe(function() return ator.PassiveSkillComponent end)
    local dono = P.safe(function() return P.controle().PlayerState end)
    if not (P.valid(comp) and P.valid(dono)) then return false end
pcall(function() comp:ClearSkill(dono) end)
    local lista = { FName("PX_Relic_A"), FName("PX_Relic_B"), FName("PX_Relic_C"), FName("PX_Relic_M") }
    if P.conquerer and P.conquerer.nivelHabilidade("cooldown") > 0 then lista[#lista + 1] = FName("PX_Conquer_CD") end
    if P.cfg.mercy then lista[#lista + 1] = FName("NonKilling") end           -- Mercy Hit (F8)
local okA = pcall(function() comp:AddSkillFromSelf(dono, lista) end)
    S.ator = P.safe(function() return ator:GetAddress() end)
    P.log("estatuas: passivas no componente -> " .. tostring(okA))
    P.log(string.format("estatuas: maestria corte +%.1f%%, mineracao +%.1f%%, coleta +%.1f%%", V.PX_Relic_M[1], V.PX_Relic_M[2], V.PX_Relic_M[3]))
    P.log(string.format("estatuas: bencao aplicada (%d linhas) queda -%d%%, machado +%d%%, picareta +%d%%, carga +%d, ataque +%d%%, base %d/%d/%d/%d%%",
        n, V.PX_Relic_A[1], V.PX_Relic_A[2], V.PX_Relic_A[3], V.PX_Relic_A[4], V.PX_Relic_B[1],
        V.PX_Relic_C[1], V.PX_Relic_C[2], V.PX_Relic_C[3], V.PX_Relic_C[4]))
    return true
end

-- o pal invocado: a passiva vai no componente de passivas DELE (some quando ele volta pra esfera; nada no save)
local palVisto, palPend = nil, nil

local function reaplicarEquip(comp, dono)
    -- o jogo concede o equipamento ao pal via PalPlayerEquipPassiveSkill:OnUpdateEquipmentSlot; apos Palbox -> grupo ele nao
    -- dispara. Se o pal veio sem o granter do equipamento (so o proprio + estatua), repete a chamada do jogo, slot a slot.
    local nInfos = P.num(P.safe(function() return #comp:GetSkillInfos() end)) or 0
    if nInfos >= 3 then P.log("estatuas: equipamento ja concedido (granters=" .. nInfos .. ")"); return end
    local inst
    for _, o in ipairs(P.safe(function() return FindAllOf("PalPlayerEquipPassiveSkill") end) or {}) do
        if P.valid(o) and not tostring(P.safe(function() return o:GetFullName() end) or ""):find("Default__") then inst = o; break end
    end
    local cont = P.containerJogador and P.containerJogador("PlayerEquipArmorContainerId", 4)
    if not (P.valid(inst) and P.valid(cont)) then P.log("estatuas: equipamento: sem aplicador/container"); return end
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    local feitos = 0
    for i = 1, n do
        local sl = P.safe(function() return arr[i] end)
        local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
        if id and id ~= "" and id ~= "None" then
            if pcall(function() inst:OnUpdateEquipmentSlot(sl, i - 1) end) then feitos = feitos + 1 end
        end
    end
    P.log(string.format("estatuas: equipamento reaplicado pelo jogo: %d slots (granters antes=%d, depois=%d)", feitos, nInfos,
        P.num(P.safe(function() return #comp:GetSkillInfos() end)) or -1))
end
-- Mercy Hit no PAL: o jogo le as passivas do Pal na lista salva (SaveParameter.PassiveSkillList) — pals selvagens com
-- NonKilling funcionam por ela; so o componente de passivas nao aplicava o efeito no dano do Pal. Colocamos/triramos
-- NonKilling na lista do pal invocado conforme P.cfg.mercy (lembrando quem recebeu para limpar ao desligar).
local palMercyLista = {}
local function mercyNaListaDoPal(ip, ligar)
    if not P.valid(ip) then return end
    local addr = P.safe(function() return ip:GetAddress() end)
    if addr == nil then return end
    local tem = false
    pcall(function()
        local arr = ip.SaveParameter.PassiveSkillList
        for i = 1, #arr do if arr[i]:ToString() == "NonKilling" then tem = true; break end end
    end)
    if ligar then
        if not tem then
            local ok = pcall(function() ip:AddPassiveSkill(FName("NonKilling"), FName("None")) end)
            if ok then palMercyLista[addr] = true; P.log("estatuas: mercy NonKilling na lista do pal (AddPassiveSkill)") end
        end
    elseif tem and palMercyLista[addr] then
        pcall(function() ip:RemovePassiveSkill(FName("NonKilling")) end)
        palMercyLista[addr] = nil
        P.log("estatuas: mercy NonKilling removido da lista do pal")
    end
end
local function palAtor()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local _, eu = P.jogadorIP()
    if not (P.valid(util) and P.valid(eu)) then return nil end
    local holder = P.safe(function() return util:GetOtomoHolderComponent(eu) end)
    local h = P.valid(holder) and P.safe(function() return holder:TryGetSpawnedOtomoHandle() end)
    if not P.valid(h) then return nil end
    local a = P.safe(function() return h:TryGetIndividualActor() end)
    return P.valid(a) and a or nil
end
local function palTick()
    local a = palAtor()
    local k = a and P.safe(function() return a:GetAddress() end) or nil
    if k and P.despertado then                                   -- despertou com ele na mao: reaplica
        local ipA = P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter end)
        k = tostring(k) .. (P.despertado(ipA) and "|D" or "")
    end
    if k == palVisto then palPend = nil; return end
    if k and palPend ~= k then palPend = k; return end        -- espera mais um ciclo (0,5 s) com o mesmo pal na mao: nao age durante a invocacao
    palPend = nil
    palVisto = k
    if not a then return end
    local comp = P.safe(function() return a.PassiveSkillComponent end)
    local dono = P.safe(function() return P.controle().PlayerState end)
    if not (P.valid(comp) and P.valid(dono)) then P.log("estatuas: pal invocado sem componente de passivas"); return end
pcall(function() comp:ClearSkill(dono) end)
    local lista = { FName("PX_Relic_P") }
    local ip = P.safe(function() return a:GetCharacterParameterComponent().IndividualParameter end)
    if P.despertado and P.despertado(ip) then lista[#lista + 1] = FName("PX_Awaken_Work") end   -- ClearSkill tiraria a do despertar
    if P.cfg.mercy then lista[#lista + 1] = FName("NonKilling") end           -- Mercy Hit (F8)
    pcall(mercyNaListaDoPal, ip, P.cfg.mercy == true)
local ok = pcall(function() comp:AddSkillFromSelf(dono, lista) end)
    P.log(string.format("estatuas: pal invocado +%d%% ataque -> %s", 2 * ((S.niveis or {}).MoveSpeed or 0), tostring(ok)))
    pcall(reaplicarEquip, comp, dono)
end

-- Mercy Hit: liga/desliga (F8 ou F10); a proxima batida reaplica no jogador e no pal
function P.mercyAlternar()
    if P.servcmd and P.servcmd.souDono and not P.servcmd.souDono() then P.aviso(P.T("Only the host can do that"), 4,false,{kind="settings",phase="error"}); return end
    P.cfg.mercy = not P.cfg.mercy
    S.forcar = true
    if P.salvarCfg then P.salvarCfg() end
    if P.servcmd and P.servcmd.enviar then pcall(P.servcmd.enviar, "mercy " .. (P.cfg.mercy and "on" or "off")) end
    P.aviso(P.TF("Mercy Hit: %s", P.T(P.cfg.mercy and "ON (you and your Pal leave enemies at 1 HP)" or "OFF")), 4,false,{kind="settings",phase="result"})
end

-- mundo trocado (inclusive a tela inicial): devolve tudo que as estatuas mudaram nas tabelas do jogo e esquece o que foi aplicado
P.aoNovoMundo(function()
    if next(originais) ~= nil then pcall(drops, 1.0, 1.0) end           -- drops de volta ao valor do jogo
    dropsUlt, dropsN = nil, 0
    local gs = P.valid(gsCache) and gsCache or P.safe(function() return FindFirstOf("PalGameSetting") end)
    if P.valid(gs) then
        pcall(function() gs.RarePal_AppearanceProbability = E.brilhante or 0.4 end)
        pcall(function() gs.PredatorPal_AppearanceProbability = E.predador or 10.0 end)
    end
    local zero = setmetatable({}, { __index = function() return 0 end })
    local V = valoresBencao(zero)
    V.PX_Relic_M = { 0, 0, 0 }
    V.PX_Conquer_CD = { 0 }
    for _, caminho in ipairs({ "/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main.DT_PassiveSkill_Main",
                              "/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main_Common.DT_PassiveSkill_Main_Common" }) do
        local dt = P.safe(function() return StaticFindObject(caminho) end)
        if P.valid(dt) then
            pcall(function()
                dt:ForEachRow(function(nome, row)
                    local k = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
                    local v = k and V[k]
                    if v then for i, x in ipairs(v) do pcall(function() row["EffectValue" .. i] = x end) end end
                end)
            end)
        end
    end
    S.niveis, S.aplicado, S.ator, S.forcar = {}, nil, nil, nil
    S.vkGravado = nil                                          -- as linhas acabaram de voltar a zero: a proxima bencao regrava
    palVisto, palPend = nil, nil
    P.log("estatuas: bonus zerados (mundo trocado)")
end)

local batidas = 0
function P.estatuasTick()
    batidas = batidas + 1
    local forcar = S.forcar
    if forcar then                                               -- so o Mercy mudou: refaz as passivas, sem mexer nas tabelas
        S.forcar = nil
        palVisto = nil
        pcall(palTick)
        if S.niveis then pcall(bencao, S.niveis) end
        return
    end
    if batidas % 2 == 0 then pcall(palTick) end                  -- a cada 0,5 s: pal novo na mao (aplica a estatua em ~1 s)
    if batidas % 12 ~= 1 and (S.aplicado or batidas % 4 ~= 0) then return end   -- a cada 3 s (era 10); enquanto nada foi aplicado, a cada 1 s
    local rd = registro()
    if not rd then return end
    local nv, partes = {}, {}
    for k in pairs(TIPO) do nv[k] = nivel(rd, k) end
    for _, k in ipairs({ "CapturePower", "HungerReduction", "SwimSpeed", "FoodDecayReduction", "JumpPower", "GliderSpeed", "ClimbSpeed",
                         "StatusAilmentResist", "StaminaReduction", "SphereHoming", "ExpBonus", "RainbowPassiveRate", "MoveSpeed" }) do
        partes[#partes + 1] = tostring(nv[k])
    end
    local _, ator = P.jogadorIP()
    local addr = P.valid(ator) and P.safe(function() return ator:GetAddress() end) or nil
    partes[#partes + 1] = tostring(P.maestria and (P.maestria.bonus("arvores") .. "+" .. P.maestria.bonus("mineracao")) or "")
    local chave = table.concat(partes, "/") .. "|" .. tostring(addr)
    if chave == S.aplicado then return end
    S.niveis = nv
    palVisto = nil                                               -- reaplica no pal com os valores novos
    aplicar(nv)
    if bencao(nv) then S.aplicado = chave end
end

-- ------------------------------------------------------------------ bonus de XP do jogador (usado pelas quests)
-- Estatua "EXP Bonus": +% por nivel (tabela DT_PlayerStatusRankMasterDataTable do mod). Comida: buff Exp_Increase lido do jogador.
-- Os dois somam em % e viram um multiplicador (1 + %/100) que as quests aplicam junto com a rate do mundo.
local TAB_XP = (type(E.xpEstatua) == "table" and E.xpEstatua) or { 100, 250, 400, 600 }
local cacheXP = { t = -99, v = 1, est = 0, com = 0, lv = 0, raw = nil }
local function comidaPct(r)                                      -- o retorno pode vir como 10 (%), 0.1 (fracao) ou 1.1 (multiplicador)
    if not r or r <= 0 then return 0 end
    if r < 1 then return r * 100 end
    if r <= 3 then return (r - 1) * 100 end
    return r
end
-- comida ativa: SaveParameter.FoodWithStatusEffect (nome da linha) + Tiemr_FoodWithStatusEffect (segundos restantes);
-- o valor de Exp_Increase vem da tabela DT_StatusEffectFood (ja com os valores do mod), em qualquer um dos dois efeitos
local mapaComida, mapaTent = nil, -99
local function carregarComidas()
    local m, n = {}, 0
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Item/DT_StatusEffectFood.DT_StatusEffectFood") end)
    if P.valid(dt) then
        pcall(function()
            dt:ForEachRow(function(nome, row)
                local s = type(nome) == "string" and nome or select(2, pcall(nome.ToString, nome))
                local tot = 0
                for k = 1, 2 do
                    local t = P.safe(function() return row["EffectType" .. k] end)
                    local v = P.num(P.safe(function() return row["EffectValue" .. k] end)) or 0
                    if P.num(t) == 8 or tostring(t):find("Exp_Increase", 1, true) then tot = tot + v end
                end
                n = n + 1
                if tot > 0 then m[tostring(s)] = tot end
            end)
        end)
    end
    if n > 0 then P.log(string.format("xp bonus: tabela de comidas lida (%d linhas, %d com Exp_Increase)", n, (function() local c = 0; for _ in pairs(m) do c = c + 1 end; return c end)())) end
    return n > 0 and m or nil
end
local function comidaAtiva(ip)                                   -- -> % de XP das comidas ativas, nome(s), segundos restantes
    if not mapaComida and P.agora() - mapaTent > 30 then mapaTent = P.agora(); mapaComida = carregarComidas() end
    local sp = P.safe(function() return ip.SaveParameter end)
    if not sp then return 0 end
    -- o jogo guarda a comida em dois espacos: o efeito principal (FoodWithStatusEffect) e o de saciedade
    -- (FoodWithFullStomachKeep, onde os bolos ficam). As duas contam, cada comida uma vez.
    local tot, nomes, maxResta, vistos = 0, {}, 0, {}
    for _, par in ipairs({ { "FoodWithStatusEffect", "Tiemr_FoodWithStatusEffect" }, { "FoodWithFullStomachKeep", "Tiemr_FoodWithFullStomachKeep" } }) do
        local nome = P.safe(function() return sp[par[1]]:ToString() end)
        local resta = P.num(P.safe(function() return sp[par[2]] end)) or 0
        if type(nome) == "string" and nome ~= "None" and resta > 0 then
            nomes[#nomes + 1] = nome
            if resta > maxResta then maxResta = resta end
            if mapaComida and not vistos[nome] then tot = tot + (mapaComida[nome] or 0) end
            vistos[nome] = true
        end
    end
    return tot, #nomes > 0 and table.concat(nomes, "+") or "None", maxResta
end
function P.xpBonusDetalhe(forcar)
    if not forcar and P.agora() - cacheXP.t < 2 then return cacheXP end
    cacheXP.t = P.agora()
    local rd = registro()
    local lv = rd and nivel(rd, "ExpBonus") or ((S.niveis or {}).ExpBonus or 0)
    local est = lv > 0 and (TAB_XP[math.min(lv, #TAB_XP)] or 0) or 0
    local raw, com, nome, resta = nil, 0, nil, 0
    local ip = P.jogadorIP()
    if P.valid(ip) then
        com, nome, resta = comidaAtiva(ip)
        if com == 0 then                                         -- sem comida reconhecida: tenta a leitura direta do jogo
            raw = P.num(P.safe(function() return ip:GetFoodStatusRate(8) end))
            com = comidaPct(raw)
        end
    end
    local v = 1 + (est + com) / 100
    local chave = tostring(nome) .. "|" .. tostring(resta > 0)
    if lv ~= cacheXP.lv or com ~= cacheXP.com or raw ~= cacheXP.raw or chave ~= cacheXP.chave then
        P.log(string.format("xp bonus: estatua nivel %d = +%g%%; comida(s) ativa(s) %s (%ds restantes, leitura direta %s) = +%g%% => x%.3f", lv, est, tostring(nome), resta, tostring(raw), com, v))
    end
    cacheXP.v, cacheXP.est, cacheXP.com, cacheXP.lv, cacheXP.raw, cacheXP.chave = v, est, com, lv, raw, chave
    return cacheXP
end
function P.xpBonusJogador() return P.xpBonusDetalhe().v end
