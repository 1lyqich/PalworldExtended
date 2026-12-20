-- Soul Statue (Estatua do Poder): avancos em lote, como o uso rapido dos elixires.
-- Configurado no F10 (aba geral):
--   passo  - cada "+" que voce aperta numa linha vira 1 / 10 / 100 / 200 niveis (P.cfg.almaPasso)
--   ligar  - "+" numa linha de combate (HP/ATK/DEF) sobe as 3 juntas, ou "+" em qualquer linha sobe as 4 (P.cfg.almaLiga)
-- Para nos niveis que as almas do inventario pagam (custos lidos da propria tabela do jogo). Se o inventario
-- nao puder ser lido, aplica o passo inteiro e o jogo bloqueia o Enhance se faltar alma.
-- So muda a previa da tela: quem cobra e grava e o botao Enhance do proprio jogo.
local P = PWE
local CLASSE = "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/Buildup/WBP_Buildup_Pal_Status.WBP_Buildup_Pal_Status_C"
local STAT = { Attack = 1, Defence = 2, HP = 3, WorkSpeed = 4 }
if P.cfg.almaPasso == nil then P.cfg.almaPasso = 1 end
if P.cfg.almaLiga == nil then P.cfg.almaLiga = "off" end
local custos, maxRank = nil, 200
local tela = nil                       -- a tela de fortalecer (capturada quando o jogo cria)
local visto = {}                       -- stat -> ultimo TargetRank conhecido
local palVisto = nil
local avisouInv = false

local function un(v)
    local ok, r = pcall(function() return v:get() end)
    if ok and r ~= nil then return r end
    return v
end
local function numero(v) return P.num(un(v)) end
local function endereco(o) return P.safe(function() return o:GetAddress() end) end
local function statDe(v)
    v = un(v)
    local n = tonumber(v)
    if n then return n end
    return STAT[(tostring(v):gsub("^EPalCharacterStatusOperationName::", ""))]
end


local function lerCustos()
    if custos then return custos end
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Character/DT_CharacterUpgradeMasterDataTable.DT_CharacterUpgradeMasterDataTable") end)
    if not P.valid(dt) then return nil end
    local t, maior = {}, 0
    pcall(function()
        dt:ForEachRow(function(_, row)
            local r = P.num(P.safe(function() return row.Rank end))
            local it = P.safe(function() return row.RequiredStaticItemId:ToString() end)
            local q = P.num(P.safe(function() return row.RequiredItemNum end))
            if r and it and q then t[r] = { it, q }; if r > maior then maior = r end end
        end)
    end)
    if maior == 0 then return nil end
    custos, maxRank = t, maior
    P.log("almas: " .. maior .. " niveis de custo lidos")
    return custos
end

pcall(NotifyOnNewObject, CLASSE, function(w) tela = w end)

local ALMAS4 = { "PalUpgradeStone", "PalUpgradeStone2", "PalUpgradeStone3", "PalUpgradeStone4" }
local TELA_RANKUP = "/Game/Pal/Blueprint/UI/UserInterface/IngameMenu/Buildup/WBP_Buildup_Pal.WBP_Buildup_Pal_C"
local NOME4 = { PalUpgradeStone = "pequena", PalUpgradeStone2 = "media", PalUpgradeStone3 = "grande", PalUpgradeStone4 = "suprema" }
local telasBuildup = {}
pcall(NotifyOnNewObject, TELA_RANKUP, function(w) telasBuildup[#telasBuildup + 1] = w end)
local function snapshotAlmas()
    local s = {}
    for _, id in ipairs(ALMAS4) do
        local n = 0
        for _, campo in ipairs({ "CommonContainerId", "EssentialContainerId" }) do
            local c = P.containerJogador and P.containerJogador(campo, 1)
            local arr = P.valid(c) and P.safe(function() return c.ItemSlotArray end)
            local total = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
            for i = 1, total do
                local sl = P.safe(function() return arr[i] end)
                local sid_ = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
                if sid_ and string.lower(sid_) == string.lower(id) then
                    n = n + (P.num(P.safe(function() return sl:GetStackCount() end)) or 0)
                end
            end
        end
        s[id] = n
    end
    return s
end
-- almas no inventario: tenta funcoes de contagem do inventario do jogador
local METODOS = { "GetItemCountByStaticId", "CountItemNumByStaticId", "GetItemNum", "CountItemNum", "GetItemCount", "TryGetItemNum" }
local metodoBom = nil
local function saldoInventario()
    local pc = P.controle()
    if not P.valid(pc) then return nil end
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end) or nil
    if not P.valid(inv) then inv = P.safe(function() return pc.PlayerState:GetInventoryData() end) end
    if not P.valid(inv) then return nil end
    local cache = {}
    return function(item)
        if cache[item] ~= nil then return cache[item] end
        for _, m in ipairs(metodoBom and { metodoBom } or METODOS) do
            local ok, v = pcall(function() return inv[m](inv, FName(item)) end)
            v = ok and P.num(un(v)) or nil
            if v and v >= 0 then
                if not metodoBom then metodoBom = m; P.log("almas: inventario contado por " .. m) end
                cache[item] = v
                return v
            end
        end
        cache[item] = false
        return false
    end
end

local function linhas(w)
    local out = {}
    pcall(function()
        w.StatusContents:ForEach(function(_, v)
            local r = un(v)
            if P.valid(r) then out[#out + 1] = r end
        end)
    end)
    return out
end

-- sobe as linhas do grupo ate "desejado" (de 1 em 1, a mais baixa primeiro), parando no que as almas pagam
local function aplicar(w, ind, L, grupo, desejado)
    lerCustos()
    local saldo = custos and saldoInventario() or nil
    local resto = {}
    local semConta = not (custos and saldo)
    if not semConta then                         -- desconta o que as outras linhas ja tem marcado na previa
        for _, l in ipairs(L) do
            if not grupo[l.s] then
                for r = l.atual + 1, l.alvo do
                    local c = custos[r]
                    if c then
                        if resto[c[1]] == nil then resto[c[1]] = saldo(c[1]) end
                        if resto[c[1]] == false then semConta = true else resto[c[1]] = resto[c[1]] - c[2] end
                    end
                end
            end
        end
    end
    local alvos = {}
    for _, l in ipairs(L) do
        if grupo[l.s] then
            l.novo = l.atual                    -- recalcula do nivel atual (o custo da previa do grupo e refeito)
            alvos[#alvos + 1] = l
        end
    end
    if semConta then
        if not avisouInv then avisouInv = true; P.log("almas: inventario nao lido - o passo vai inteiro (o jogo confere no Enhance)") end
        for _, l in ipairs(alvos) do l.novo = math.min(maxRank, math.max(l.atual, desejado[l.s])) end
    else
        while true do
            table.sort(alvos, function(a, b) return a.novo < b.novo end)
            local subiu = false
            for _, l in ipairs(alvos) do
                local c = l.novo < math.min(maxRank, desejado[l.s]) and custos[l.novo + 1]
                if c then
                    if resto[c[1]] == nil then resto[c[1]] = saldo(c[1]) end
                    local s = resto[c[1]]
                    if s == false then s = math.huge end
                    if s >= c[2] then
                        resto[c[1]] = s - c[2]
                        l.novo = l.novo + 1
                        subiu = true
                        break
                    end
                end
            end
            if not subiu then break end
        end
    end
    for _, l in ipairs(alvos) do
        pcall(function() l.row:SetInfo(ind, l.novo) end)
        pcall(function() w["Predict Status"](w, P.safe(function() return l.row.Status end), l.novo) end)
        visto[l.s] = l.novo
    end
    pcall(function() w:UpdateRequiredItemSufficiency() end)
    pcall(function() w["Update Confirm Button State"](w) end)
end

local COMBATE = { [1] = true, [2] = true, [3] = true }
local TODOS = { [1] = true, [2] = true, [3] = true, [4] = true }
local batidas = 0

-- patch 0023: a tela nativa monta UpgradeItemIds fora de ordem (ex.: pequena, suprema, media, grande) e mostra a
-- contagem de cada alma pela posicao dessa lista, mas os icones/slots seguem a ordem pequena, media, grande, suprema.
-- Aqui corrigimos o NUMERO de cada slot para a alma que o slot realmente representa.
local function fmtNum(n)
    return string.format("%d", math.floor(n))   -- a tela nativa mostra sem separador de milhar
end
local ultCont, nLog = 0, 0
local ORDEM_OK = { "PalUpgradeStone", "PalUpgradeStone2", "PalUpgradeStone3", "PalUpgradeStone4" }
local function corrigirUma(w, cont)
    if P.safe(function() return w:IsVisible() end) ~= true then return end
    -- (a) na fonte: reordena a lista de IDs para pequena, media, grande, suprema
    local ids = P.safe(function() return w.UpgradeItemIds end)
    if ids then
        for i, id in ipairs(ORDEM_OK) do
            local v = P.safe(function() return ids[i]:ToString() end)
            if v and v ~= id then
                local ok, err = pcall(function() ids[i] = FName(id) end)
                if nLog < 6 then P.log(string.format("almas: UpgradeItemIds[%d] %s -> %s ok=%s %s", i, tostring(v), id, tostring(ok), ok and "" or tostring(err))) ; nLog = nLog + 1 end
            end
        end
    end
    -- (b) no texto: forca o numero de cada slot
    local itens = P.safe(function() return w.UpgradeItems end)
    if not itens then return end
    for i, id in ipairs(ALMAS4) do
        local it = P.safe(function() return itens[i] end)
        local txt = P.valid(it) and P.safe(function() return it.Text_HaveNum end)
        if P.valid(txt) then
            local alvo = fmtNum(cont[id] or 0)
            local atual = P.safe(function() return txt:GetText():ToString() end)
            if atual ~= alvo then
                pcall(function() txt:SetText(FText(alvo)) end)
                if nLog < 12 then
                    local depois = P.safe(function() return txt:GetText():ToString() end)
                    P.log(string.format("almas: slot %d (%s) '%s' -> '%s' (leitura apos: '%s')", i, NOME4[id], tostring(atual), alvo, tostring(depois))); nLog = nLog + 1
                end
            end
        end
    end
end
local function corrigirContagem()
    local agora = os.clock()
    if agora - ultCont < 0.3 or #telasBuildup == 0 then return end
    ultCont = agora
    local cont
    for i = #telasBuildup, 1, -1 do
        local w = telasBuildup[i]
        if not P.valid(w) then
            table.remove(telasBuildup, i)
        else
            cont = cont or snapshotAlmas()
            corrigirUma(w, cont)
        end
    end
end

function P.almasTick()
    batidas = batidas + 1
    pcall(corrigirContagem)
    local passo, liga = P.cfg.almaPasso or 1, P.cfg.almaLiga or "off"
    if passo <= 1 and liga == "off" then return end
    if not P.valid(tela) or P.safe(function() return tela:IsVisible() end) ~= true then visto, palVisto = {}, nil; return end
    if un(P.safe(function() return tela["Is Upgrade"] end)) == false then return end
    local ind = P.safe(function() return tela.CurrentIndividualParam end)
    if not P.valid(ind) then return end
    local pal = endereco(ind)
    local L = {}
    for _, row in ipairs(linhas(tela)) do
        local s = statDe(P.safe(function() return row.Status end))
        local atual = numero(P.safe(function() return row["Current Rank"] end))
        local alvo = numero(P.safe(function() return row.TargetRank end))
        if s and atual and alvo then L[#L + 1] = { row = row, s = s, atual = atual, alvo = alvo } end
    end
    if #L == 0 then return end
    if pal ~= palVisto then                      -- outro pal (ou tela reaberta): so registra
        palVisto, visto = pal, {}
        for _, l in ipairs(L) do visto[l.s] = l.alvo end
        return
    end
    local mexida = nil
    for _, l in ipairs(L) do
        local ant = visto[l.s]
        if ant and l.alvo == ant + 1 then mexida = l break end
    end
    if not mexida then
        for _, l in ipairs(L) do visto[l.s] = l.alvo end   -- "-", Enhance, reset: acompanha sem mexer
        return
    end
    local grupo = { [mexida.s] = true }
    if liga == "all" then grupo = TODOS
    elseif liga == "combat" and COMBATE[mexida.s] then grupo = COMBATE end
    local desejado = {}
    for _, l in ipairs(L) do
        if grupo[l.s] then desejado[l.s] = (visto[l.s] or l.alvo) + math.max(1, passo) end
    end
    aplicar(tela, ind, L, grupo, desejado)
end
