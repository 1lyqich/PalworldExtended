-- Wardrobe (guarda-roupa): troca o visual de elmo, traje, armas e asas. Persistido em ExtendedWings/guarda_roupa.txt ("grupo id" por linha).
-- Asas/armas: troca o actorClass (userdata copiado, nunca string). Elmo/traje: troca ItemBaseName (FName) = chave da linha de modelo.
-- NUNCA ler nome de propriedade inexistente (derruba o jogo).
local P = PWE
local ARQ = "ue4ss/Mods/ExtendedWings/guarda_roupa.txt"
local LISTA = (function() local ok, l = pcall(dofile, "ue4ss/Mods/PalworldExtended/Scripts/asas_skin_lista.lua"); return ok and l or {} end)()
-- mod separado "Palworld Extended Wings": sem ele (pasta das skins ausente) so as Skywing aparecem na lista de asas
do
    local f = io.open("ue4ss/Mods/PalSchema/mods/PWE_amethystarrayU/items/pwe_amethystarrayu_blueprint.json", "r")
    if f then f:close(); P.temMW = true else
        local so = {}
        for _, e in ipairs(LISTA) do if e[1]:find("^PWE_SkywingT") then so[#so + 1] = e end end
        LISTA = so
    end
end
-- pacote opcional de skins: asas vanilla (dados_skins_van.lua = lista { id, nome })
do
    local okV, V = pcall(require, "dados_skins_van")
    if okV and type(V) == "table" then for _, e in ipairs(V) do LISTA[#LISTA + 1] = e end end
end
-- asas geradas na forja (wings_host.register grava dados_skins_forja.lua = lista { id, nome })
do
    local okF, F = pcall(dofile, "ue4ss/Mods/PalworldExtended/Scripts/dados_skins_forja.lua")
    if okF and type(F) == "table" then
        local ja = {}
        for _, e in ipairs(LISTA) do ja[e[1]] = true end
        for _, e in ipairs(F) do if not ja[e[1]] and (e[3] == nil or e[3] == "asas") then LISTA[#LISTA + 1] = { e[1], e[2] } end end
    end
end
local S = { lista = LISTA, sel = {}, ORIG = {}, feito = {}, auto_reequipar = false }
P.skinAsa = S
S.func = {}

local function tiers(prefixo, rotulo)   -- Original, God (_God), Tier 1..7 (_God2.._God8)
    local t = { { prefixo, "Original" }, { prefixo .. "_God", "God" } }
    for i = 2, 8 do t[#t + 1] = { prefixo .. "_God" .. i, "Tier " .. (i - 1) } end
    for _, e in ipairs(t) do S.func[e[1]] = true end        -- visual de item funcional: nao entra em drop/compra
    return t
end
local function armadura(base, god, meteor, rotulo)
    local t = { { base, "Ancient" }, { god, "God" } }
    for i = 2, 8 do t[#t + 1] = { god .. i, "Tier " .. (i - 1) } end
    t[#t + 1] = { meteor, "Meteor" }
    for _, e in ipairs(t) do S.func[e[1]] = true end
    return t
end
local function membros(skins, extra) local m = {}; for _, e in ipairs(skins) do m[#m + 1] = e[1] end; for _, x in ipairs(extra or {}) do m[#m + 1] = x end; return m end

-- grupos: campo = propriedade trocada; skins = {id/chave, nome}
local function limpar(n)
    n = n:gsub("%s*%((%a+)%)%s*$", "")
    n = n:gsub("^GYM Head ", "Gym ")
    n = n:gsub("^Yakushima Head Equip 0*(%d+)", "Yakushima %1")
    n = n:gsub("^Yakushima Armor 0*(%d+)", "Yakushima %1")
    n = n:gsub("^Head Equip 0*(%d+)", "Head %1")
    n = n:gsub("^Octavia 0*(%d+)", "Octavia %1")
    n = n:gsub("^SFArmor", "SF"):gsub("^SFHelmet", "SF")
    n = n:gsub(" Helmet", ""):gsub(" Armor", ""):gsub(" Clothing", "")
    n = n:gsub(" purple", " Purple")
    return n
end
S.grupos = {
    capacete = { nome = "Helmet", campo = "ItemBaseName", armadura = "Helmet", atraso = 20000,
        skins = armadura("AncientHelmet", "AncientHelmet_God", "Helmet_Meteor", "Helmet") },
    traje = { nome = "Outfit", campo = "ItemBaseName", armadura = "Armor", atraso = 20000,
        skins = armadura("AncientArmor", "AncientArmor_God", "Armor_Meteor", "Outfit") },
    asas = { nome = "Wings", campo = "actorClass", atraso = 8000, skins = LISTA, membros = membros(LISTA), recriar = true },
    -- Full Skin: skins de corpo inteiro dos bosses da torre (linhas GYM_Head_* / HeadEquip048-049 do PalSchema). Quando ativa, elmo e traje
    -- usam esta linha (as escolhas deles ficam guardadas e voltam ao escolher None aqui)
    fullskin = { nome = "Full Skin", campo = "ItemBaseName", atraso = 20000, skins = {
        { "GYM_Head_Grass", "Zoe" }, { "GYM_Head_Forest", "Lily" }, { "GYM_Head_Desert", "Marcus" }, { "GYM_Head_Electric", "Axel" },
        { "GYM_Head_Snow", "Victor" }, { "GYM_Head_Sakurajima", "Saya" },
        { "HeadEquip048", "Auri" }, { "HeadEquip049", "Zenara" } } },
}
-- extensao opcional "Extended Skins": dados_skins_ext.lua (lista { id, nome }) acrescenta recolors de corpo inteiro a aba Full Skin
do
    local okX, X = pcall(require, "dados_skins_ext")
    if okX and type(X) == "table" then
        local sk = S.grupos.fullskin.skins
        for _, e in ipairs(X) do sk[#sk + 1] = e end
    end
end
-- todos os elmos e trajes do jogo base (dados_vestuario.lua, gerado da tabela de itens): chave = modelo (IconName); libera ao ter qualquer item dele
-- cabelo original dos bosses (como no vanilla, com fisica): linha PWE_Hair_<nome>, liberada ao ter a skin de corpo inteiro correspondente
S.cabeloDe = { GYM_Head_Grass = "Zoe", GYM_Head_Forest = "Lily", GYM_Head_Desert = "Marcus", GYM_Head_Electric = "Axel",
    GYM_Head_Snow = "Victor", GYM_Head_Sakurajima = "Saya", HeadEquip048 = "Auri", HeadEquip049 = "Zenara" }
S.hairExt = {}
do
    local okH, Hh = pcall(require, "dados_skins_hair")
    if okH and type(Hh) == "table" then for _, e in ipairs(Hh) do S.hairExt[e[1]] = e[2] end end
end
S.donos = {}
for k, n in pairs(S.hairExt) do
    S.grupos.capacete.skins[#S.grupos.capacete.skins + 1] = { k, n }
    S.donos[k] = { (k:gsub("^PWE_Hair_", "PWE_")) }
end
for _, c in ipairs({ "GYM_Head_Grass", "GYM_Head_Forest", "GYM_Head_Desert", "GYM_Head_Electric", "GYM_Head_Snow", "GYM_Head_Sakurajima", "HeadEquip048", "HeadEquip049" }) do
    local n = S.cabeloDe[c]
    S.grupos.capacete.skins[#S.grupos.capacete.skins + 1] = { "PWE_Hair_" .. n, n .. " Hair" }
    S.donos["PWE_Hair_" .. n] = { c }
end
do
    local okV, V = pcall(require, "dados_vestuario")
    if okV and type(V) == "table" then
        for gn, lista in pairs(V) do
            local g = S.grupos[gn]
            if g then
                local ja = {}
                for _, e in ipairs(g.skins) do ja[e[1]] = true end
                for _, e in ipairs(lista) do
                    if gn == "capacete" and S.cabeloDe[e[1]] then
                        -- linhas GYM_Head_*/HeadEquip048-049 viraram corpo inteiro (aba Full Skin); aqui entra o cabelo original (PWE_Hair_*)
                    elseif not ja[e[1]] then
                        g.skins[#g.skins + 1] = { e[1], limpar(e[2]) }
                        S.donos[e[1]] = e[3]
                    end
                end
            end
        end
    end
end
-- Ancient (elmo/traje) nao passa pela lista de vestuario (entra por armadura()), entao nao ganhava os "donos": neste mod o item vem como _2.._5
for _, b in ipairs({ "AncientHelmet", "AncientArmor" }) do
    S.donos[b] = { b .. "_2", b .. "_3", b .. "_4", b .. "_5" }
end
local ARMAS = {
    { "plasma", "Plasma Rifle", "ElectricArcAssaultRifle" },
    { "scatter", "Beam Scatter", "WidePenetrateShotgun" },
    { "launcher", "Beam Launcher", "BeamLauncher" },
    { "drone", "Drone Launcher", "DroneLauncher" },
    { "multicutter", "Plasma Multicutter", "LaserMiningTool" },
}
S.armas = ARMAS
for _, a in ipairs(ARMAS) do
    local sk = tiers(a[3], a[2])
    S.grupos["arma_" .. a[1]] = { nome = a[2], campo = "actorClass", atraso = 8000, skins = sk, membros = membros(sk, { a[3] .. "_5" }) }
end
-- Plasma Multicutter: adicionar aqui quando os recolors existirem (mesmo formato de ARMAS)
-- skins de elmo / traje / arma geradas na forja (dados_skins_forja.lua = { id, nome, grupo })
do
    local okF, F = pcall(dofile, "ue4ss/Mods/PalworldExtended/Scripts/dados_skins_forja.lua")
    if okF and type(F) == "table" then
        for _, e in ipairs(F) do
            local g = e[3] and S.grupos[e[3]]
            if g then
                local ja = false
                for _, sk in ipairs(g.skins) do if sk[1] == e[1] then ja = true end end
                if not ja then
                    g.skins[#g.skins + 1] = { e[1], e[2] }
                    if g.membros then g.membros[#g.membros + 1] = e[1] end
                    if e[3] == "capacete" or e[3] == "traje" then S.donos[e[1]] = { e[1] } end
                end
            end
        end
    end
end

local CACHE, IDM = {}, nil
local function dado_de(id)
    local c = CACHE[id]
    if c and P.valid(c) then return c end
    if not (IDM and P.valid(IDM)) then IDM = P.safe(function() return FindFirstOf("PalItemIDManager") end) end
    if not P.valid(IDM) then return nil end
    local d = P.safe(function() return IDM:GetStaticItemData(FName(id)) end)
    if not P.valid(d) then return nil end
    CACHE[id] = d
    return d
end
local function str(v) return P.safe(function() return type(v) == "userdata" and v:ToString() or tostring(v) end) end
local okMW, MW = pcall(require, "mw_auto")
if okMW and type(MW)=="table" then pcall(MW.ligar, S, dado_de) else MW = nil end

local function arqAtual()      -- escolhas de skin POR SAVE (antes era um arquivo unico e vazava para outros mundos)
    local id = P.saveId()
    if not id then return nil end
    return "ue4ss/Mods/PWE_guarda_roupa_" .. id .. ".txt"
end
local function arqLegado()     -- local antigo (versoes anteriores); lido so se o novo nao existir
    local id = P.saveId()
    if not id then return nil end
    return "ue4ss/Mods/ExtendedWings/guarda_roupa_" .. id .. ".txt"
end
local function salvar()
    if S.pausaSalvar then return end
    local arq = arqAtual(); if not arq then return end
    local authority=P.servcmd and P.safe(function()return P.servcmd.autoridade()end)
    local preserveFullskin=authority~=true
    local savedFullskin
    if preserveFullskin then
        local old,_,code=io.open(arq,"r")
        if not old and code==2 then
            local legacy=arqLegado()
            if legacy then old,_,code=io.open(legacy,"r") end
        end
        if not old and code~=2 then return end
        if old then
            local prior,err=old:read(16385);old:close()
            if err or (prior and #prior>16384) then return end
            for line in (prior or ""):gmatch("[^\r\n]+") do
                local id=line:match("^fullskin%s+([A-Za-z0-9_]+)%s*$")
                if line:match("^fullskin%s") then
                    if not id or #id>96 or savedFullskin then return end
                    savedFullskin=id
                end
            end
        end
    end
    local f = io.open(arq, "w"); if not f then return end
    for g, id in pairs(S.sel) do
        if not preserveFullskin or g~="fullskin" then f:write(g, " ", id, "\n") end
    end
    if preserveFullskin and savedFullskin then f:write("fullskin ",savedFullskin,"\n") end
    f:close()
end

-- forca o jogo a recriar o ator da asa ja equipada (sem desequipar)
function S.recriar()
    local c = P.safe(function() return FindFirstOf("PalGliderComponent") end)
    if not P.valid(c) then P.log("guarda_roupa: PalGliderComponent nao encontrado"); return end
    local ok, e = pcall(function() c:RequestCheckAndUpdateCurrentGlider_ToAll() end)
    P.log("guarda_roupa: recriar asa ok=" .. tostring(ok) .. " " .. tostring(e or ""))
end

-- Sequencia que o jogo executa ao equipar (rastro_equip): OnUpdateEquipmentSlot_ForServer(slot) -> OnUpdateEquipmentSlot(slot) -> OnEquipSlotChanged(slot, tipo).
-- Reenvia isso para a peca ja equipada (sem tirar da mochila): o personagem refaz o modelo a partir da linha (ja trocada) da tabela.
local function refrescarArmadura(filtro, tent)
    tent = tent or 1
    local tipo = (filtro == "Helmet") and 0 or 1
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(pc) and P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end)
    if not P.valid(inv) then
        P.log("guarda_roupa: refresh armadura: sem inventario (tent " .. tent .. ")")
        if tent < 30 then ExecuteWithDelay(3000, function() ExecuteInGameThread(function() refrescarArmadura(filtro, tent + 1) end) end) end
        return
    end
    local cont = P.containerJogador and P.containerJogador("PlayerEquipArmorContainerId", 0)
    if not P.valid(cont) then
        P.log("guarda_roupa: refresh armadura: sem container (tent " .. tent .. ")")
        if tent < 30 then ExecuteWithDelay(3000, function() ExecuteInGameThread(function() refrescarArmadura(filtro, tent + 1) end) end) end
        return
    end
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    for i = 1, n do
        local sl = P.safe(function() return arr[i] end)
        local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
        if type(id) == "string" and id:find(filtro, 1, true) then
            local ok1, e1 = pcall(function() inv:OnUpdateEquipmentSlot_ForServer(sl) end)
            local ok2, e2 = pcall(function() inv:OnUpdateEquipmentSlot(sl) end)
            local ok3, e3 = pcall(function() inv:OnEquipSlotChanged(sl, tipo) end)
            P.log(string.format("guarda_roupa: refresh armadura %s: ForServer=%s Update=%s Changed=%s %s%s%s", id, tostring(ok1), tostring(ok2), tostring(ok3), tostring(e1 or ""), tostring(e2 or ""), tostring(e3 or "")))
        end
    end
end
local function refrescarArma(g, tent)
    tent = tent or 1
    -- o jogo so respawna o ator da arma quando o slot do loadout esvazia e enche (rastro: TryRemoveEquipment -> TryEquipSlot).
    -- Faz isso uma arma por vez, rapido, pelas funcoes do proprio inventario, e devolve a selecao para a arma que estava na mao.
    local pc = P.controle()
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(pc) and P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end)
    local c = P.safe(function() return FindFirstOf("PalLoadoutSelectorComponent") end)
    local cont = P.containerJogador and P.containerJogador("WeaponLoadOutContainerId", 0)
    if not (P.valid(inv) and P.valid(c) and P.valid(cont)) then P.log("guarda_roupa: refresh arma: sem componentes"); return end
    if S.armaOcupada and S.armaOcupadaT and os.clock() - S.armaOcupadaT > 40 then S.armaOcupada = false end   -- travada por erro no meio do ciclo
    if S.armaOcupada then
        -- outra arma esta sendo recriada: espera na fila (antes era descartado, e so a 1a arma recebia a skin ao abrir o jogo)
        if tent < 30 then ExecuteWithDelay(1500, function() ExecuteInGameThread(function() pcall(refrescarArma, g, tent + 1) end) end) end
        return
    end
    local m = {}; for _, id in ipairs(g.membros) do m[id] = true end
    local fila = {}
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    for i = 1, n do
        local sl = P.safe(function() return arr[i] end)
        local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
        if type(id) == "string" and m[id] then fila[#fila + 1] = { i - 1, id } end
    end
    if #fila == 0 then P.log("guarda_roupa: refresh arma " .. tostring(g.nome) .. ": nenhum item da familia no loadout (slots lidos " .. n .. ")"); return end
    local atual = P.num(P.safe(function() return c.currentItemSlotIndex end))
    S.armaOcupada = true; S.armaOcupadaT = os.clock()
    local function passo(k)
        if k > #fila then
            -- passa a mao por cada arma recriada (como trocar de arma na mao: equip normal) e volta para a que estava; so assim o ator
            -- recriado entra no fluxo normal (sobreaquecimento/municao da Beam Launcher ficavam travados ate desequipar e reequipar)
            local ciclo = {}; for _, f in ipairs(fila) do ciclo[#ciclo + 1] = f[1] end
            local function volta(j)
                if j > #ciclo then
                    if atual then pcall(function() c:OnEquipItem(3, atual) end) end
                    S.armaOcupada = false
                    P.log("guarda_roupa: refresh arma concluido, selecao " .. tostring(atual))
                    -- diagnostico dos atores desligado (ligar: ExecuteWithDelay(1500, ... pcall(diagAtoresArma, g.nome))); o log mostrou classes certas
                    return
                end
                pcall(function() c:OnEquipItem(3, ciclo[j]) end)
                ExecuteWithDelay(400, function() ExecuteInGameThread(function() volta(j + 1) end) end)
            end
            ExecuteWithDelay(250, function() ExecuteInGameThread(function() volta(1) end) end)
            return
        end
        local idx, id = fila[k][1], fila[k][2]
        local cont2 = P.containerJogador("WeaponLoadOutContainerId", 0)
        local a1 = P.valid(cont2) and P.safe(function() return cont2.ItemSlotArray end)
        local sl = a1 and P.safe(function() return a1[idx + 1] end)
        local ok, r = pcall(function() return inv:TryRemoveEquipment(sl) end)
        P.log("guarda_roupa: arma remove " .. id .. " slot " .. idx .. " ok=" .. tostring(ok) .. " ret=" .. tostring(r))
        ExecuteWithDelay(200, function() ExecuteInGameThread(function()
            local comum = P.containerJogador("CommonContainerId", 0)
            local a2 = P.valid(comum) and P.safe(function() return comum.ItemSlotArray end)
            local n2 = a2 and (P.num(P.safe(function() return #a2 end)) or 0) or 0
            for i = 1, n2 do
                local s2 = P.safe(function() return a2[i] end)
                local x = s2 and P.safe(function() return s2:GetItemId().StaticId:ToString() end)
                if x == id then
                    local ok2, r2 = pcall(function() return inv:TryEquipSlot(s2) end)
                    P.log("guarda_roupa: arma equipa " .. id .. " ok=" .. tostring(ok2) .. " ret=" .. tostring(r2))
                    break
                end
            end
            ExecuteWithDelay(200, function() ExecuteInGameThread(function() passo(k + 1) end) end)
        end) end)
    end
    passo(1)
end

-- ELMO/TRAJE: o jogo acha o modelo pela linha da tabela com o id do proprio item (ou ItemBaseName). Em vez de trocar o nome,
-- troca o CONTEUDO das linhas dos itens do grupo pelo da linha escolhida (TMap Add com valores copiados). Originais ficam em S.bkp.
local DT_EQ = "/Game/Pal/DataTable/CharacteCreation/DT_CharacterCreationMeshPresetTable_Equipments.DT_CharacterCreationMeshPresetTable_Equipments"
S.bkp = S.bkp or {}
local MAPAS = { "SkeletalMeshMap", "ABPAssetMap", "HairAttachSocketNameMap" }
local function lerMapa(m)
    local out = {}
    pcall(function() m:ForEach(function(k, v) out[#out + 1] = { k:get():ToString(), v:get() } end) end)
    return out
end
local function lerLinha(row)
    local t = { escalar = P.safe(function() return row.IsHairAttachAccessory end) }
    for _, nm in ipairs(MAPAS) do t[nm] = lerMapa(row[nm]) end
    return t
end
local function escreverLinha(row, t)
    local n = 0
    for _, nm in ipairs(MAPAS) do
        for _, e in ipairs(t[nm]) do
            if pcall(function() row[nm]:Add(FName(e[1]), e[2]) end) then n = n + 1 end
        end
    end
    if t.escalar ~= nil then pcall(function() row.IsHairAttachAccessory = t.escalar end) end
    return n
end
local NONE = "__NONE__"      -- escolha "None" (elmo/traje): linha de modelo esvaziada = nada desenhado
S.NONE = NONE
local function limparMapa(m)
    if pcall(function() m:Empty() end) then return true end
    local ks = {}
    pcall(function() m:ForEach(function(k, v) ks[#ks + 1] = k:get():ToString() end) end)
    local ok = false
    for _, k in ipairs(ks) do if pcall(function() m:Remove(FName(k)) end) then ok = true end end
    return ok
end
local function limparLinha(row)
    local n = 0
    for _, nm in ipairs(MAPAS) do if limparMapa(row[nm]) then n = n + 1 end end
    return n
end
-- "None" do traje: o corpo do personagem E a malha do traje (CharacterMesh0), e uma linha de modelo vazia o jogo ignora (a malha antiga fica).
-- Entao o None do traje usa a linha de modelo "sem armadura" da tabela. Procura por nome (heuristica) e despeja todas as linhas em
-- ue4ss/Mods/PWE_diag_equip_rows.txt (uma vez por sessao) para conferir qual e a certa.
local PADRAO_PADROES = { "^outfit_?default", "^default", "default", "^naked", "underwear", "^basic", "^none$", "^outfit_?000", "^outfit_?00$", "^armor_?000", "^body_?000", "^nude" }
function S.padraoTraje()
    if S.padraoLn ~= nil then return S.padraoLn or nil end
    local dt = P.safe(function() return StaticFindObject(DT_EQ) end)
    if not P.valid(dt) then return nil end
    local nomes, linhas = {}, {}
    pcall(function() dt:ForEachRow(function(nome, row)
        local k = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
        if k then
            nomes[#nomes + 1] = k
            local m = lerMapa(row.SkeletalMeshMap)
            local cam = m[1] and (P.safe(function() return m[1][2]:GetFullName() end) or tostring(m[1][2])) or "-"
            linhas[#linhas + 1] = k .. "\t" .. tostring(cam)
        end
    end) end)
    pcall(function()
        local f = io.open("ue4ss/Mods/PWE_diag_equip_rows.txt", "w")
        if f then f:write(table.concat(linhas, "\n"), "\n"); f:close() end
    end)
    local achado
    for _, pat in ipairs(PADRAO_PADROES) do
        for _, k in ipairs(nomes) do
            if k:lower():find(pat) then achado = k; break end
        end
        if achado then break end
    end
    S.padraoLn = achado or false
    P.log("guarda_roupa: linhas na tabela de modelos: " .. #nomes .. "; linha 'sem traje' escolhida: " .. tostring(achado))
    return achado
end
local function aplicarLinhas(g, lst, sel, nenhum)
    local dt = P.safe(function() return StaticFindObject(DT_EQ) end)
    if not P.valid(dt) then P.log("guarda_roupa: tabela de modelos nao encontrada"); return 0 end
    local alvosN = {}
    for _, a in ipairs(lst) do
        alvosN[a[1]] = true
        local b = S.ORIG[g.chave] and S.ORIG[g.chave][a[1]]
        if b then alvosN[b] = true end
    end
    local fonte
    if sel then
        if S.bkp[sel] then fonte = S.bkp[sel]
        else pcall(function() dt:ForEachRow(function(nome, row)
            local k = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
            if k == sel then fonte = lerLinha(row) end
        end) end) end
        if not fonte then P.log("guarda_roupa: linha fonte '" .. sel .. "' nao achada"); return 0 end
    end
    local feitos, adds = 0, 0
    pcall(function() dt:ForEachRow(function(nome, row)
        local k = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
        if k and alvosN[k] and k ~= sel then
            if not S.bkp[k] then S.bkp[k] = lerLinha(row) end                -- original, uma vez
            if nenhum then
                adds = adds + limparLinha(row); feitos = feitos + 1
            else
                local origem = sel and fonte or S.bkp[k]
                if sel or true then adds = adds + escreverLinha(row, origem); feitos = feitos + 1 end
            end
        end
    end) end)
    P.log(string.format("guarda_roupa: linhas trocadas %d (entradas %d)", feitos, adds))
    return feitos
end

-- alvos de um grupo: lista {id, objeto}
local function alvos(g)
    local r = {}
    if g.armadura then
        local lista = P.safe(function() return FindAllOf("PalStaticArmorItemData") end) or {}
        for _, o in ipairs(lista) do
            if P.valid(o) then
                local id = str(P.safe(function() return o.ID end))
                if id and id:find(g.armadura, 1, true) then r[#r + 1] = { id, o } end
            end
        end
    else
        for _, id in ipairs(g.membros) do local d = dado_de(id); if d then r[#r + 1] = { id, d } end end
    end
    return r
end

-- pre-carrega (no mundo ja aberto, logo antes de usar) os BPs das armas das skins e as animacoes da personagem; o carregamento feito no menu
-- se perde quando o mundo abre, e a classe so carregada pela 1a vez em campo nasce incompleta (branco/recolor, arma no rosto) ate ser equipada uma vez
local PRE_ANIM = { "BeamLauncher", "LaserGatlingGun", "DroneLauncher", "ElectricArcAssaultRifle", "WidePenetrateShotgun" }
-- BPs de TODAS as armas das skins (dados_armas_bp.lua, gerado pela forja): item -> { BP do ator, BP do modelo do item }
local okBP, BPARMAS = pcall(require, "dados_armas_bp")
if not (okBP and type(BPARMAS) == "table") then BPARMAS = {} end
-- carrega "pacote.objeto" (BP) e confere a classe "_C"; devolve asset_ok, classe_ok
local function carregarBP(p)
    local pkg = p:match("^(.-)%.")
    local cls = p .. "_C"
    local function achou(x) return P.valid(P.safe(function() return StaticFindObject(x) end)) end
    if achou(cls) then return true, true end
    for _, t in ipairs({ p, pkg, cls }) do
        if t then pcall(LoadAsset, t) end
        if achou(cls) then return true, true end
    end
    return achou(p), false
end
-- O LoadAsset do UE4SS nao enxerga os BPs dos paks de mod (pak sem AssetRegistry). O que carrega e o proprio carregador do jogo:
-- o ponteiro soft do actorClass do item da skin (GetActorClass) vai para KismetSystemLibrary:LoadClassAsset_Blocking.
local KSL
local function carregarClasseItem(id)
    local d = dado_de(id)
    if not d then return false, "sem dado do item" end
    local ok, soft = pcall(function() return d:GetActorClass() end)
    if not ok then return false, "GetActorClass: " .. tostring(soft) end
    if not P.valid(KSL) then KSL = P.safe(function() return StaticFindObject("/Script/Engine.Default__KismetSystemLibrary") end) end
    if not P.valid(KSL) then return false, "sem KismetSystemLibrary" end
    local ok2, cls = pcall(function() return KSL:LoadClassAsset_Blocking(soft) end)
    if not ok2 then return false, "LoadClassAsset_Blocking: " .. tostring(cls) end
    if P.valid(cls) then return true, "ok" end
    return false, "retornou nulo"
end
-- antes de trocar a classe de uma arma para a da skin, garante (na hora) que a classe dela esta carregada
local function carregarSkinArma(id)
    if not (id and BPARMAS[id]) then return end
    local ok, r = carregarClasseItem(id)
    S.cargaLog = S.cargaLog or {}
    if not S.cargaLog[id] then
        S.cargaLog[id] = true
        P.log("guarda_roupa: carga da classe de " .. id .. ": " .. tostring(ok) .. " " .. tostring(r))
    end
end
local function precarregarArmas()
    local agora = os.clock()
    if S.preFila or (S.preArmaT and agora - S.preArmaT < 120) then return end
    S.preArmaT = agora
    -- animacoes da personagem (vanilla): na hora
    local animOk = 0
    for _, n in ipairs(PRE_ANIM) do
        local c = "/Game/Pal/Blueprint/Character/Player/Female/ShooterAnimeBP/BP_Player_Female_ShooterAnime_" .. n
        local a, k = carregarBP(c .. "." .. c:match("[^/]+$"))
        if k then animOk = animOk + 1 end
    end
    -- classes de TODAS as armas das skins, em fatias de 3 a cada 150 ms
    local fila = {}
    for id in pairs(BPARMAS) do fila[#fila + 1] = id end
    table.sort(fila)
    S.preFila = true
    local i, vivos, falhas = 1, 0, {}
    local function passo()
        local fim = math.min(i + 2, #fila)
        for k = i, fim do
            local ok, r = carregarClasseItem(fila[k])
            if ok then vivos = vivos + 1 else falhas[#falhas + 1] = fila[k] .. " (" .. tostring(r) .. ")" end
        end
        i = fim + 1
        if i <= #fila then
            ExecuteWithDelay(150, function() ExecuteInGameThread(passo) end)
        else
            S.preFila = nil
            local lista = {}; for k = 1, math.min(4, #falhas) do lista[#lista + 1] = falhas[k] end
            P.log(string.format("guarda_roupa: pre-carga de armas no mundo: animacoes %d/%d, classes de armas carregadas %d/%d%s",
                animOk, #PRE_ANIM, vivos, #fila, #lista > 0 and (" | falhas: " .. table.concat(lista, " ; ")) or ""))
        end
    end
    ExecuteWithDelay(50, function() ExecuteInGameThread(passo) end)
end

-- Local F10 cosmetic. Does not change equipment, inventory or global item rows.
-- Native full-body meshes, verified against both PalSchema body types and stock mesh sections.
local baseFullskins={
    GYM_Head_Grass={mesh="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassBoss001/SK_NPC_Outfit_GrassBoss001_ALL.SK_NPC_Outfit_GrassBoss001_ALL",slots={{i=6,slot="MI_NPC_GrassBossEye001",original="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_GrassBossHead001/MI_NPC_GrassBossEye001.MI_NPC_GrassBossEye001"}}},
    GYM_Head_Forest={mesh="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestBoss001.SK_NPC_ForestBoss001",slots={{i=6,slot="MI_NPC_ForestBossEye001",original="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestBossHead001/MI_NPC_ForestBossEye001.MI_NPC_ForestBossEye001"}}},
    GYM_Head_Desert={mesh="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertBoss001.SK_NPC_DesertBoss001",slots={{i=3,slot="MI_NPC_DesertBossEye001",original="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertBossHead001/MI_NPC_DesertBossEye001.MI_NPC_DesertBossEye001"}}},
    GYM_Head_Electric={mesh="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricBoss001.SK_NPC_ElectricBoss001",slots={{i=7,slot="MI_NPC_ElectricBossHair001",original="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricBossHead001/MI_NPC_ElectricBossEye001.MI_NPC_ElectricBossEye001"}}},
    GYM_Head_Snow={mesh="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowBoss001.SK_NPC_SnowBoss001",slots={{i=4,slot="T_NPC_SnowBossEye001",original="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowBossHead001/MI_NPC_SnowBossEye001.MI_NPC_SnowBossEye001"}}},
    GYM_Head_Sakurajima={mesh="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaBoss001.SK_NPC_SakurajimaBoss001",slots={{i=4,slot="MI_NPC_SakurajimaBossEye001",original="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/MI_NPC_SakurajimaBossEye001.MI_NPC_SakurajimaBossEye001"}}},
    HeadEquip048={mesh="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaBoss001.SK_NPC_SorajimaBoss001",slots={{i=1,slot="MI_NPC_SorajimaBossEye001",original="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/MI_NPC_SorajimaBossEye001.MI_NPC_SorajimaBossEye001"}}},
    HeadEquip049={mesh="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeBoss001.SK_NPC_WorldTreeBoss001",slots={{i=5,slot="MI_NPC_WorldTreeBossEye001",original="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/MI_NPC_WorldTreeBossEye001.MI_NPC_WorldTreeBossEye001"}}},
}
local wardrobeModels={
    PWE_ZoeGold="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassGold001/SK_NPC_Outfit_GrassGold001_ALL.SK_NPC_Outfit_GrassGold001_ALL",
    PWE_ZoePearlGold="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassVarA001/SK_NPC_Outfit_GrassVarA001_ALL.SK_NPC_Outfit_GrassVarA001_ALL",
    PWE_ZoeObsidianGold="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassVarB001/SK_NPC_Outfit_GrassVarB001_ALL.SK_NPC_Outfit_GrassVarB001_ALL",
    PWE_LilySilver="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestSilv001.SK_NPC_ForestSilv001",
    PWE_LilyGold="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestGold001.SK_NPC_ForestGold001",
    PWE_LilyPearlGold="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarA001.SK_NPC_ForestVarA001",
    PWE_LilyVioletSilver="/Game/Pal/Model/Character/NPC/Boss/ForestBoss/SK_NPC_ForestVarB001.SK_NPC_ForestVarB001",
    PWE_MarcusSilver="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertSilv001.SK_NPC_DesertSilv001",
    PWE_MarcusGold="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertGold001.SK_NPC_DesertGold001",
    PWE_MarcusIvoryObsidian="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarA001.SK_NPC_DesertVarA001",
    PWE_MarcusCrimsonObsidian="/Game/Pal/Model/Character/NPC/Boss/DesertBoss/SK_NPC_DesertVarB001.SK_NPC_DesertVarB001",
    PWE_AxelSilver="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricSilv001.SK_NPC_ElectricSilv001",
    PWE_AxelGold="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricGold001.SK_NPC_ElectricGold001",
    PWE_AxelPearlGold="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarA001.SK_NPC_ElectricVarA001",
    PWE_AxelObsidianGold="/Game/Pal/Model/Character/NPC/Boss/ElectricBoss/SK_NPC_ElectricVarB001.SK_NPC_ElectricVarB001",
    PWE_VictorSilver="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowSilv001.SK_NPC_SnowSilv001",
    PWE_VictorGold="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowGold001.SK_NPC_SnowGold001",
    PWE_VictorPearlGold="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarA001.SK_NPC_SnowVarA001",
    PWE_VictorGlacier="/Game/Pal/Model/Character/NPC/Boss/SnowBoss/SK_NPC_SnowVarB001.SK_NPC_SnowVarB001",
    PWE_SayaSilver="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaSilv001.SK_NPC_SakurajimaSilv001",
    PWE_SayaGold="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaGold001.SK_NPC_SakurajimaGold001",
    PWE_SayaPearlGold="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaVarA001.SK_NPC_SakurajimaVarA001",
    PWE_SayaObsidianGold="/Game/Pal/Model/Character/NPC/Boss/SakurajimaBoss/SK_NPC_SakurajimaVarB001.SK_NPC_SakurajimaVarB001",
    PWE_AuriSilver="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaSilv001.SK_NPC_SorajimaSilv001",
    PWE_AuriGold="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaGold001.SK_NPC_SorajimaGold001",
    PWE_AuriPearlGold="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaVarA001.SK_NPC_SorajimaVarA001",
    PWE_AuriObsidianGold="/Game/Pal/Model/Character/NPC/Boss/Sorajimaboss/SK_NPC_SorajimaVarB001.SK_NPC_SorajimaVarB001",
    PWE_ZenaraSilver="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeSilv001.SK_NPC_WorldTreeSilv001",
    PWE_ZenaraGold="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeGold001.SK_NPC_WorldTreeGold001",
    PWE_ZenaraPearlGold="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeVarA001.SK_NPC_WorldTreeVarA001",
    PWE_ZenaraObsidianGold="/Game/Pal/Model/Character/NPC/Boss/WorldTreeBoss/SK_NPC_WorldTreeVarB001.SK_NPC_WorldTreeVarB001",
    PWE_ZoeSilver="/Game/Pal/Model/Character/NPC/Boss/GrassBoss/SK_NPC_Outfit_GrassSilv001/SK_NPC_Outfit_GrassSilv001_ALL.SK_NPC_Outfit_GrassSilv001_ALL",

}
for id,spec in pairs(baseFullskins) do wardrobeModels[id]=spec.mesh end
local worn
local samePawnCapture, inventoryClone, inventoryBinding
local function removeVisual()
    if samePawnCapture then pcall(samePawnCapture.close) end
    if inventoryClone then pcall(inventoryClone.close) end
    local old=worn
    worn=nil
    if not old then return end
    if old.eyeLease then pcall(old.eyeLease.release,"remove") end
    for _,c in pairs(old.hidden) do
        if P.valid(c) then pcall(function() c:SetRenderInMainPass(true) end) end
    end
    if P.valid(old.c) then
        pcall(function() old.c:SetVisibility(false,false) end)
        pcall(function() old.c:K2_DestroyComponent(old.c) end)
    end
end
local function address(o)
    return P.valid(o) and P.safe(function() return o:GetAddress() end) or nil
end
-- Only the own, newly created overlay receives a compatible eye material.
local hasExpandedEyeMap,expandedEyeMap=pcall(require,"f10_inventory_eye_map")
if not hasExpandedEyeMap or type(expandedEyeMap)~="table" then expandedEyeMap={} end
-- Instantiate on the actual rendering component, including BP_Player_ForUI.
-- Never share a transient material or keep a reference to another actor.
local eyeNotes={}
local function applyCostumeEyes(actor,body,mesh,id,kind)
    local spec=expandedEyeMap[id] or baseFullskins[id]
    local e=spec and spec.slots[1]
    if not e then return false end
    local function same(a,b)
        local k=address(a)
        return k and k~=0 and k==address(b)
    end
    local ownWorld=kind=="world"
    local observer=kind=="peer"
    local missingPeerAsset=false
    local function exact(a,cls,path)
        if not P.valid(a) then return false end
        local got=a:GetFullName();local want=cls.." "..path
        if got==want then return true end
        -- UE FNames on the exact mesh/material paths ignore case. Keep preview unchanged.
        return (ownWorld or observer) and type(got)=="string" and got:lower()==want:lower()
    end
    local function scoped()
        return same(body:GetOwner(),actor) and same(body:GetSkeletalMeshAsset(),mesh)
            and exact(mesh,"SkeletalMesh",spec.mesh)
            and body:GetMaterialIndex(FName(e.slot))==e.i and e.i<body:GetNumMaterials()
    end
    local old,started,mid
    local cold=false
    local cache={} -- only for this apply call; never retain a UE object across frames.
    local function resolve(cls,path)
        if cache[path] then return cache[path] end
        local found=StaticFindObject(path)
        if not P.valid(found) and observer then missingPeerAsset=true end
        if P.valid(found) or not ownWorld then return found end
        -- Only paths from the verified recipe. Never a path coming from a save, player or UI.
        if type(path)~="string" or not path:match("^/Game/Pal/Model/Character/NPC/Boss/") then return nil end
        local permitted=cls=="MaterialInstanceConstant" and path==(e.parent or e.original)
        if cls=="Texture2D" then
            for _,p in pairs(e.textures or {}) do if path==p then permitted=true;break end end
        end
        if not permitted or not scoped() or not same(body:GetMaterial(e.i),old) then return nil end
        cold=true
        local k=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
        if not P.valid(k) then return nil end
        local soft=k:MakeSoftObjectPath(path)
        if not soft then return nil end
        local ref=k:Conv_SoftObjPathToSoftObjRef(soft)
        if not ref then return nil end
        found=k:LoadAsset_Blocking(ref)
        if not exact(found,cls,path) then return nil end
        cache[path]=found;return found
    end
    local phase="scope"
    local ok=pcall(function()
        assert(scoped())
        old=body:GetMaterial(e.i)
        -- Reject foreign/missing world material before any synchronous asset load.
        if ownWorld or observer then
            phase="original-slot"
            assert(exact(old,"MaterialInstanceConstant",e.original))
        end
        phase="parent"
        local parent=resolve("MaterialInstanceConstant",e.parent or e.original)
        assert(exact(parent,"MaterialInstanceConstant",e.parent or e.original))
        if not ownWorld and kind~="preview" then
            assert(exact(old,"MaterialInstanceConstant",e.original))
        end
        local params={}
        phase="textures"
        for name,path in pairs(e.textures or {}) do
            local tex=resolve("Texture2D",path)
            assert(exact(tex,"Texture2D",path))
            params[#params+1]={FName(name),tex}
        end
        phase="create"
        assert(scoped() and (not ownWorld or same(body:GetMaterial(e.i),old)))
        started=true
        mid=body:CreateDynamicMaterialInstance(e.i,parent,FName("None"))
        assert(P.valid(mid) and same(mid:GetOuter(),body) and same(mid.Parent,parent))
        phase="palette"
        for _,pair in ipairs(params) do
            if cold then assert(P.valid(mid:K2_GetTextureParameterValue(pair[1]))) end
            mid:SetTextureParameterValue(pair[1],pair[2])
            assert(same(mid:K2_GetTextureParameterValue(pair[1]),pair[2]))
        end
        phase="binding"
        assert(scoped() and same(body:GetMaterial(e.i),mid))
        phase="bound"
    end)
    if not ok and started then
        local restored=pcall(function()
            assert(scoped())
            body:SetMaterial(e.i,old)
            assert(same(body:GetMaterial(e.i),old))
        end)
        if not restored then return false,"discard_new_overlay" end
    end
    if ownWorld and cold then
        local mark="cold "..id.." "..phase
        if not eyeNotes[mark] then eyeNotes[mark]=true;pcall(P.log,"F10 EyesV45 world "..mark) end
    end
    local msg=kind.." "..id.." "..phase
    if not eyeNotes[msg] then eyeNotes[msg]=true;pcall(P.log,"F10 EyesV2 "..msg) end
    return ok,ok and address(mid) or nil,e.i,not ok and missingPeerAsset
end


local function initNativeEyes(pw,base,overlay,cls,id)
    local function get(f) return P.safe(f) end
    local function eyeSlots(c)
        local names=get(function() return c:GetMaterialSlotNames() end)
        local n=get(function() return c:GetNumMaterials() end) or get(function() return #names end) or 0
        local found={}
        for i=1,math.min(n,128) do
            local raw=get(function()return names[i] end)
            local name=get(function()return raw:get():ToString()end) or get(function()return raw:ToString()end) or ""
            local mat=get(function()return c:GetMaterial(i-1)end)
            local parent=get(function()return mat.Parent end)
            local label=(name.." "..(get(function()return mat:GetName()end) or "").." "..(get(function()return parent:GetName()end) or "")):lower()
            local clean=label:gsub("eye[_ ]*brow",""):gsub("eye[_ ]*lash",""):gsub("eye[_ ]*line",""):gsub("eye[_ ]*shadow",""):gsub("eye[_ ]*white","")
            if clean:find("eye") or clean:find("iris") or clean:find("pupil") then
                found[#found+1]={index=i-1,name=name,mat=mat,shader=address(parent)}
            end
        end
        return found
    end
    local spec=expandedEyeMap[id] or (baseFullskins and baseFullskins[id])
    local dst
    if spec then
        local mesh=get(function()return overlay:GetSkeletalMeshAsset()end)
        if not P.valid(mesh) or get(function()return mesh:GetFullName()end)~="SkeletalMesh "..spec.mesh then return false end
        local count=get(function()return overlay:GetNumMaterials()end)
        if type(count)~="number" or count<1 or count>128 then return false end
        dst={}
        for _,e in ipairs(spec.slots) do
            local index=e.i
            if type(index)~="number" or index<0 or index>=count
             or get(function()return overlay:GetMaterialIndex(FName(e.slot))end)~=index then return false end
            local mat=get(function()return overlay:GetMaterial(index)end)
            if not P.valid(mat) or get(function()return mat:GetFullName()end)~="MaterialInstanceConstant "..e.original then return false end
            local parent=get(function()return mat.Parent end)
            dst[#dst+1]={index=index,name=e.slot,mat=mat,shader=address(parent)}
        end
    else
        dst=eyeSlots(overlay)
    end
    if #dst==0 then return false end
    local sources,seen={},{}
    local function add(c)
        local k=address(c)
        if not k or k==0 or seen[k] or k==address(overlay) then return end
        if address(get(function() return c:GetOwner() end))~=address(pw) then return end
        seen[k]=true
        for _,s in ipairs(eyeSlots(c)) do sources[#sources+1]=s end
    end
    add(base)
    local list=get(function()return pw:K2_GetComponentsByClass(cls)end)
    local n=list and get(function()return #list end) or 0
    if type(n)~="number" or n>96 then return false end
    for i=1,n do
        local raw=list[i]
        add(get(function()return raw:get()end) or raw)
    end
    local planned={}
    for _,d in ipairs(dst) do
        local src,ambiguous
        for _,s in ipairs(sources) do
            if P.valid(s.mat) and (#sources==1 or (s.name~="" and s.name==d.name) or (s.shader and s.shader==d.shader)) then
                if src and address(src)~=address(s.mat) then ambiguous=true end
                src=s.mat
            end
        end
        if not ambiguous and P.valid(src) and address(src)~=address(d.mat) then
            planned[#planned+1]={old=d.mat,new=src,index=d.index}
        end
    end
    for _,s in ipairs(planned) do
        local ok=pcall(function()
            overlay:SetMaterial(s.index,s.new)
            assert(address(overlay:GetMaterial(s.index))==address(s.new))
        end)
        if not ok then
            for _,a in ipairs(planned) do
                pcall(function()overlay:SetMaterial(a.index,a.old)end)
                if a==s then break end
            end
            return false
        end
    end
    return #planned>0
end

local function updatePieces(pw,base,cls)
    local function hide(c)
        local ad=address(c)
        if not ad or ad==address(worn.c) or worn.hidden[ad] then return end
        local path=P.safe(function()return c:GetSkeletalMeshAsset():GetFullName()end) or ""
        if ad~=address(base) and not path:find("/Character/Player/",1,true) then return end
        if P.safe(function()return c.bRenderInMainPass end)==false then return end
        if pcall(function()c:SetRenderInMainPass(false)end) then worn.hidden[ad]=c end
    end
    hide(base)
    local list=P.safe(function()return pw:K2_GetComponentsByClass(cls)end)
    local count=list and P.safe(function()return #list end) or 0
    for i=1,count do
        local c=list[i]
        hide(P.safe(function()return c:get()end) or c)
    end
end
local remoteConfirmed, remoteIntent, remoteSerial = nil,nil,0
local function authorityMode()
    return P.servcmd and P.safe(function()return P.servcmd.autoridade()end)
end
local function selectedFullskin()
    local mode=authorityMode()
    if mode==false then return remoteConfirmed end
    if mode==true then return S.sel.fullskin end
end
function S.rebornSelectedFullskin() return selectedFullskin() end
function S.rebornRemoteGetIntent()
    return remoteIntent,remoteSerial
end
function S.rebornRemoteConfirm(id)
    if id~=nil and authorityMode()~=false then return end
    if remoteConfirmed~=id then removeVisual();remoteConfirmed=id end
end
local function createOutfitBody(pawn,generic,transform)
    -- Same component class as the working inventory display. Use the
    -- generic class for enumeration so ordinary attachments are still hidden.
    local native=P.safe(function()return StaticFindObject("/Script/Pal.PalSkeletalMeshComponent")end)
    local pal=P.valid(native)
    local body=pawn:AddComponentByClass(pal and native or generic,true,transform,false)
    if pal and not P.valid(body) then
        pal=false
        body=pawn:AddComponentByClass(generic,true,transform,false)
    end
    if P.valid(body) then pcall(P.log,"F10 EyesV3 component "..(pal and "Pal" or "Engine")) end
    return body
end
local stagedWorld
local function wearVisual(id,stage)
    local path=wardrobeModels[id]
    local mode=authorityMode()
    if not path or (mode==false and remoteConfirmed~=id) or
        (mode~=false and (mode~=true or not S.liberada(id))) then return false end
    local _,pw=P.jogadorIP()
    local base=P.valid(pw) and P.safe(function()return pw.Mesh end)
    local cls=P.safe(function()return StaticFindObject("/Script/Engine.SkeletalMeshComponent")end)
    if not address(base) or not P.valid(cls) then P.log("F10 outfit: no mesh");return false end
    if worn and worn.id==id and worn.base==address(base) and address(worn.c) then
        if worn.eyeLease and not worn.eyeLease.live() then removeVisual();return wearVisual(id) end
        if worn.eyeIndex and worn.checks<3 then
            worn.checks=worn.checks+1
            local body=worn.c
            local current=P.safe(function()return body:GetMaterial(worn.eyeIndex)end)
            if address(current)~=worn.eyeMID then
                local mesh=P.safe(function()return body:GetSkeletalMeshAsset()end)
                local ok,new=applyCostumeEyes(pw,body,mesh,id,"world")
                if ok then worn.eyeMID=new
                elseif new=="discard_new_overlay" then removeVisual();return false end
            elseif worn.checks==1 then pcall(P.log,"F10 EyesV3 world retained "..id) end
        end
        updatePieces(pw,base,cls)
        return true
    end
    local asset=P.safe(function()return StaticFindObject(path)end)
    local cold=not P.valid(asset)
    local nativeSpec=baseFullskins[id]
    -- Do not resolve native full-body SKUs via legacy mutable equipment rows.
    local step=nativeSpec and "native path" or "table"
    if not P.valid(asset) and not nativeSpec then
        local ok,err=pcall(function()
            local k=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            local dt=StaticFindObject(DT_EQ)
            local ref=P.safe(function()
                local row=dt:FindRow(id)
                if not row then return end
                local m=lerMapa(row.SkeletalMeshMap)
                return m[1] and m[1][2]
            end)
            if ref then
                step="direct"
            else
                dt:ForEachRow(function(n,row)
                    if (type(n)=="string" and n or n:ToString())==id then
                        step="row"
                        local m=lerMapa(row.SkeletalMeshMap)
                        ref=m[1] and m[1][2]
                    end
                end)
            end
            if ref then
                step=(step=="direct" and "direct " or "soft ")..type(ref)
                asset=k:LoadAsset_Blocking(ref)
            end
        end)
        if not ok then P.log("F10 outfit "..step.." "..tostring(err):sub(1,180)) end
    end
    if not P.valid(asset) then
        local ok,r=pcall(function()
            local k=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
            return k:LoadAsset_Blocking(k:Conv_SoftObjectPathToSoftObjectReference(k:MakeSoftObjectPath(path)))
        end)
        if ok then asset=r else P.log("F10 outfit path "..tostring(r):sub(1,180)) end
    end
    if not P.valid(asset) and type(LoadAsset)=="function" then
        local ok,r=pcall(LoadAsset,path)
        if ok and P.valid(r) then asset=r end
    end
    if not P.valid(asset) then asset=P.safe(function()return StaticFindObject(path)end) end
    if not P.valid(asset) then P.log("F10 outfit: asset unavailable "..id.." "..step);return false end
    if nativeSpec and P.safe(function()return asset:GetFullName()end)~="SkeletalMesh "..path then
        P.log("F10 outfit: native mesh mismatch "..id);return false
    end
    -- Only separate a cold initial restore. Next tick repeats all owner,
    -- selection and mesh checks. Do not retain native objects here.
    if stage and cold and not worn and stagedWorld~=P.geracao then
        stagedWorld=P.geracao
        P.log("StartupV3 outfit staged "..id)
        return "staged"
    end
    P.log("F10 outfit loaded "..id.." "..step)
    removeVisual()
    local c
    local eyeMID,eyeIndex,eyeLease
    local phase="component"
    local ok,err=pcall(function()
        local function makeHiddenBody()
         c=createOutfitBody(pw,cls,{Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}})
         assert(address(c))
         c:SetVisibility(false,false)
         c:SetCollisionEnabled(0)
         c:SetGenerateOverlapEvents(false)
         phase="attach"
         assert(c:K2_AttachToComponent(base,FName("None"),0,0,0,false)~=false)
         phase="mesh"
         c:SetSkeletalMeshAsset(asset)
         assert(address(c:GetSkeletalMeshAsset())==address(asset))
         phase="pose"
        end
        makeHiddenBody()
        local use,dirty,why=false,false,"helper-unavailable"
        local loaded,pose=pcall(require,"f10_world_eye_pose")
        if loaded and type(pose)=="table" and type(pose.try)=="function" then use,dirty,why,eyeLease=pose.try(P,pw,base,c,asset,true) end
        if not use then
         if dirty then
          -- Only this new hidden presentation body; never destroy the original source or owner.
          assert(address(c) and address(c)~=address(base) and address(c:GetOwner())==address(pw))
          c:K2_DestroyComponent(pw);assert(not P.valid(c) or c:IsBeingDestroyed());c=nil
          makeHiddenBody()
         end
         if not pcall(function() c:SetLeaderPoseComponent(base,true,false) end) then
             c:SetMasterPoseComponent(base,true)
         end
        end
        if id:match("^PWE_Zoe") or id:match("^PWE_Lily") or id:match("^PWE_Marcus") or id:match("^PWE_Axel") or id:match("^PWE_Victor") then
            phase="material repair"
            local modOK,mod=pcall(require,"f10_native_materials")
            if modOK then
                local result=mod.apply(P,id,pw,c,asset)
                P.log("F10 outfit native materials "..id.." "..tostring(result))
                assert(result~="discard_new_overlay")
            end
        end
        phase="eyes"
        local eyes,status,slot=applyCostumeEyes(pw,c,asset,id,"world")
        if eyes then eyeMID,eyeIndex=status,slot end
        assert(status~="discard_new_overlay")
        -- On a known full-costume recipe keep its authored material on failure.
        -- Never borrow eyes from a different face and claim that as a repair.
        if not eyes and not expandedEyeMap[id] and not baseFullskins[id] then pcall(initNativeEyes,pw,base,c,cls,id) end
        phase="render"
        c:SetVisibility(true,false)
        assert(c:IsVisible())
        pcall(P.log,"F10 EyePoseV41 world "..id.." "..(use and why or ("leader:"..tostring(why))))
    end)
    if not ok then
        if eyeLease then pcall(eyeLease.release,"render-failed") end
        if P.valid(c) then pcall(function()c:K2_DestroyComponent(c)end) end
        P.log("F10 outfit failed "..phase.." "..tostring(err):sub(1,150))
        return false
    end
    worn={id=id,c=c,base=address(base),hidden={},eyeMID=eyeMID,eyeIndex=eyeIndex,checks=0,eyeLease=eyeLease}
    updatePieces(pw,base,cls)
    P.log("F10 outfit attached "..id)
    return true
end
-- Network observer reads ONLY an already applied local appearance, never client purchase claims.
function S.rebornCurrentConfirmedLookV2(p)
 if not worn then return false end
 if S.sel.fullskin~=worn.id or S.liberada(worn.id)~=true or not P.valid(worn.c) or address(p)~=address(worn.c:GetOwner()) then return nil end
 return worn.id
end
-- Observer setup never blocks on package I/O. Called by the existing throttled SKU
-- loader, with canonical paths taken only from our shipped eye recipe, never a packet.
function S.rebornRemotePreloadEyesV46(id)
 local spec=expandedEyeMap[id] or baseFullskins[id]
 local e=spec and spec.slots[1]
 if not e or not wardrobeModels[id] or P.carregando or not P.servcmd or P.servcmd.autoridade()~=false then return false end
 local function exact(a,cls,path)
  if not P.valid(a) then return false end
  local n=a:GetFullName();return type(n)=="string" and n:lower()==(cls.." "..path):lower()
 end
 local mesh=StaticFindObject(spec.mesh)
 if not exact(mesh,"SkeletalMesh",spec.mesh) then return false end
 local k,visited=nil,{}
 local function resolve(cls,path)
  if type(path)~="string" or not path:match("^/Game/Pal/Model/Character/NPC/Boss/") then return false end
  if visited[path] then return true end
  local a=StaticFindObject(path)
  if not P.valid(a) then
   k=k or StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
   if not P.valid(k) then return false end
   local q=k:MakeSoftObjectPath(path);if not q then return false end
   local r=k:Conv_SoftObjPathToSoftObjRef(q);if not r then return false end
   a=k:LoadAsset_Blocking(r)
  end
  if not exact(a,cls,path) then return false end
  visited[path]=true;return true
 end
 if not resolve("MaterialInstanceConstant",e.parent or e.original) then return false end
 for _,path in pairs(e.textures or {})do if not resolve("Texture2D",path) then return false end end
 return true
end
function S.rebornRemoteLookMaterialsV2(p,b,c,cls,id,obj)
 if not wardrobeModels[id] or address(p)~=address(c:GetOwner()) or address(p)~=address(b:GetOwner()) or address(obj)~=address(c:GetSkeletalMeshAsset()) or p:IsLocallyControlled()~=false or p:GetLocalRole()~=1 then return false end
 local eyes,status,slot,missing=applyCostumeEyes(p,c,obj,id,"peer")
 if status=="discard_new_overlay" then return false end
 if not eyes and not expandedEyeMap[id] and not baseFullskins[id] then pcall(initNativeEyes,p,b,c,cls,id) end
 return true,missing==true
end
local checkAt=0
local previewAt=0
local function syncInventoryPreview()
    local t=P.agora()
    if t<previewAt then return end
    previewAt=t+0.5
    local id=worn and worn.id
    if not id or selectedFullskin()~=id or (authorityMode()~=false and S.liberada(id)~=true) then
        if samePawnCapture then samePawnCapture.close() end
        if inventoryClone then inventoryClone.close() end
        return
    end
    local _, realPawn=P.jogadorIP()
    local base=P.valid(realPawn) and realPawn.Mesh
    if not samePawnCapture then
        samePawnCapture=require("f10_same_pawn_capture").make(P,function()
            local current=worn
            if current and selectedFullskin()==current.id and (authorityMode()==false or S.liberada(current.id)==true) and P.valid(current.c) then
                return current.id,current.c
            end
        end,applyCostumeEyes)
    end
    samePawnCapture.update()
end
function S.tickLocalOutfit()
    if authorityMode()==false then
        if not remoteConfirmed then if worn then removeVisual() end
        elseif not worn and P.agora()>=checkAt then
            checkAt=P.agora()+1
            if wearVisual(remoteConfirmed,true)=="staged" then
                checkAt=P.agora()
                return true
            end
        end
    end
    pcall(syncInventoryPreview)
    if not worn then return false end
    if selectedFullskin()~=worn.id then removeVisual();return false end
    if P.agora()>=checkAt then
        checkAt=P.agora()+1
        wearVisual(worn.id)
    end
    return worn~=nil
end
P.aoNovoMundo(function() if worn and worn.eyeLease then pcall(worn.eyeLease.release,"world-change") end; if samePawnCapture then pcall(samePawnCapture.close) end; if inventoryClone then pcall(inventoryClone.close) end; worn=nil;remoteConfirmed=nil;remoteIntent=nil;remoteSerial=remoteSerial+1;checkAt=0;previewAt=0 end)

local aplicar
function aplicar(gn, sel)
    local g = S.grupos[gn]; if not g then return 0 end
    if gn:find("^arma_") then pcall(precarregarArmas) end
    if gn == "fullskin" then
        local mode=authorityMode()
        if mode==false then
            local choice=wardrobeModels[sel] and sel or false
            if sel and not choice and sel~=NONE then return 0 end
            remoteIntent=choice;remoteSerial=remoteSerial+1
            if not choice then S.rebornRemoteConfirm(nil) end
            return 1
        elseif mode~=true then return 0 end
        if wardrobeModels[sel] then
            if not wearVisual(sel) then return 0 end
            S.sel.fullskin=sel
            salvar()
            return 1
        end
        removeVisual()
        S.sel.fullskin = sel
        pcall(aplicar, "traje", S.sel.traje)
        pcall(aplicar, "capacete", S.sel.capacete)
        salvar()
        P.log("guarda_roupa: fullskin=" .. tostring(sel or "None"))
        return 1
    end
    g.chave = gn
    local escolhido = sel
    if gn:find("^arma_") and sel then pcall(carregarSkinArma, sel) end
    local nenhum = false
    if sel == NONE then
        if gn == "capacete" or gn == "traje" then nenhum = true else escolhido = nil end
        sel = nil
    end
    if (gn == "capacete" or gn == "traje") and S.sel.fullskin and not wardrobeModels[S.sel.fullskin] then
        nenhum = false
        sel = S.sel.fullskin
        if gn == "capacete" then   -- o elmo vira o cabelo do boss (com fisica) e boss_skin.lua esconde o cabelo estatico da malha (Zenara fica sem: o cabelo com fisica atravessa a roupa)
            local k = sel
            local nome = S.cabeloDe[k]
            if nome and nome ~= "Zenara" then sel = "PWE_Hair_" .. nome
            elseif k:find("^PWE_") then
                local h = k:gsub("^PWE_", "PWE_Hair_")
                if S.hairExt[h] then sel = h end
            end
        end
    end
    S.sel[gn] = escolhido
    local orig = S.ORIG[gn] or {}; S.ORIG[gn] = orig
    local feito = S.feito[gn] or {}; S.feito[gn] = feito
    local lst = alvos(g)
    for _, a in ipairs(lst) do                                  -- originais antes de qualquer troca
        if orig[a[1]] == nil then
            local v = P.safe(function() return a[2][g.campo] end)
            orig[a[1]] = (g.campo == "ItemBaseName") and str(v) or v
        end
    end
    if nenhum and gn == "traje" then
        local pad = S.padraoTraje()
        if pad then sel = pad; nenhum = false end
    end
    local alvo = sel and ("s:" .. sel) or "o"
    local src
    if sel then
        if g.campo == "ItemBaseName" then src = sel
        else src = orig[sel] end        -- SEMPRE o original guardado (o item da skin tambem e membro e ja pode ter sido trocado)
    end
    local n, falhas = 0, 0
    for _, a in ipairs(lst) do
        if feito[a[1]] ~= alvo then
            local v = sel and src or orig[a[1]]
            if v ~= nil then
                local ok = pcall(function() a[2][g.campo] = (g.campo == "ItemBaseName") and FName(v) or v end)
                if ok then feito[a[1]] = alvo; n = n + 1 else falhas = falhas + 1 end
            end
        end
    end
    if g.armadura then
        local alvoLn = nenhum and "L:NONE" or sel and ("L:" .. sel) or "oL"
        if S.feitoL ~= nil and S.feitoL[gn] == alvoLn then salvar(); return n end
        S.feitoL = S.feitoL or {}
        local ok, nl = pcall(aplicarLinhas, g, lst, sel, nenhum)
        if ok and nl and nl > 0 then S.feitoL[gn] = alvoLn; n = n + nl end
    end
    S.sel[gn] = escolhido
    salvar()
    if gn == "asas" then                       -- avisa o host de asas: a skin escolhida e o "item" para efeitos/drivers
        pcall(function()
            ModRef:SetSharedVariable("PWE_WARDROBE_ASA", sel or "")
            local t = { "|" }; for _, m in ipairs(g.membros or {}) do t[#t + 1] = m .. "|" end
            ModRef:SetSharedVariable("PWE_WARDROBE_ASA_ITENS", table.concat(t))
        end)
    end
    if n > 0 then
        if g.recriar then S.recriar()
        elseif g.armadura then refrescarArmadura(g.armadura)
        elseif gn:find("^arma_") then
            refrescarArma(g)
            -- a 1a vez que a classe de uma skin nasce na sessao o modelo sai incompleto (branco/recolor); equipar uma vez ja resolvia.
            -- Entao a 1a troca de cada skin e repetida logo depois (o ator e recriado com tudo ja carregado).
            S.aquecida = S.aquecida or {}
            if sel and not S.aquecida[sel] then
                S.aquecida[sel] = true
                ExecuteWithDelay(6000, function() ExecuteInGameThread(function()
                    if S.sel[gn] == escolhido then pcall(refrescarArma, g); P.log("guarda_roupa: [aquecimento] segundo ciclo de " .. gn .. "=" .. tostring(sel)) end
                end) end)
            end
        end
    end
    if gn:find("^arma_") and n > 0 then   -- diagnostico: classe real de cada linha depois da troca
        local t = {}
        for _, a in ipairs(lst) do
            local cn = P.safe(function() local c = a[2][g.campo]; return c and c:GetFullName() end)
            t[#t + 1] = a[1] .. "=" .. tostring(cn):gsub("^%S+%s+", ""):gsub("^.*/", "")
        end
        P.log("guarda_roupa: [diag] " .. gn .. " sel=" .. tostring(sel) .. " classes: " .. table.concat(t, " ; "))
    end
    P.log(string.format("guarda_roupa: %s=%s aplicado em %d itens (%d falhas)", gn, nenhum and "None(vazio)" or sel or "Equipped Item", n, falhas))
    return n
end

function S.escolher(gn, sel) ExecuteInGameThread(function() local ok,e=pcall(aplicar, gn, sel);if not ok then P.log("F10 outfit error "..tostring(e):sub(1,160)) end end) end

-- ao iniciar: reaplica as escolhas salvas (com tentativas)
local function inicio(gn, sel, tent, esp)
    local g = S.grupos[gn]; if not g then return end
    if gn~="fullskin" or authorityMode()==true then S.sel[gn] = sel end
    esp = esp or 0
    local t0 = S.tok
    -- esp: 0 = espera normal; 1..999 = ainda sem mundo carregado (tenta a cada 5 s); 1000 = mundo apareceu, espera 15 s e aplica
    local d = (esp >= 1000) and (g.armadura and 5000 or 2500) or (esp > 0) and 5000 or (tent == 1 and g.atraso or 15000)
    ExecuteWithDelay(d, function()
        ExecuteInGameThread(function()
            if S.tok ~= t0 then return end                  -- trocou de mundo no meio: este pedido e do mundo anterior
            if esp < 1000 and not P.saveId() then          -- ainda no menu/carregando: nao decide nada ainda (antes descartava a skin em silencio)
                if esp < 720 then inicio(gn, sel, tent, esp + 1) end
                return
            end
            if esp > 0 and esp < 1000 then inicio(gn, sel, tent, 1000); return end
            if gn=="fullskin" and authorityMode()==false then return end -- never restore a remote look from local files
            if MW then pcall(MW.escanear) end
            if sel and not S.liberada(sel) then S.sel[gn] = nil; return end   -- skin de outro save
            local ok, n = pcall(aplicar, gn, sel)
            if (not ok or n == 0) and tent < 4 and not (S.feito[gn] and next(S.feito[gn])) then inicio(gn, sel, tent + 1) end
        end)
    end)
end
S.tok = 0
local function carregarSalvas(tok, n)
    n = n or 0
    ExecuteWithDelay(n == 0 and 1500 or 5000, function() ExecuteInGameThread(function()
        if S.tok ~= tok then return end
        local id = P.saveId()
        if not id then if n < 720 then carregarSalvas(tok, n + 1) end; return end
        local f = io.open(arqAtual(), "r")
        if not f then local lg = arqLegado(); f = lg and io.open(lg, "r") end
        if f then
            local nl = 0
            for l in f:lines() do local g, sid = l:match("^(%S+)%s+(%S+)"); if g then nl = nl + 1; inicio(g, sid, 1, 1000) end end
            f:close()
            P.log("guarda_roupa: carregando " .. nl .. " escolha(s) do save " .. tostring(id))
        else
            P.log("guarda_roupa: sem arquivo de escolhas para o save " .. tostring(id))
        end
    end) end)
end
carregarSalvas(S.tok)
-- trocou de mundo: desfaz as skins do mundo anterior (a troca mexe nos dados globais do jogo) e carrega as deste save
P.aoNovoMundo(function()
    S.tok = S.tok + 1
    local tok = S.tok
    local tinha = next(S.sel) ~= nil
    if tinha then
        ExecuteInGameThread(function()
            S.pausaSalvar = true
            local gs = {}; for gn in pairs(S.sel) do gs[#gs + 1] = gn end
            for _, gn in ipairs(gs) do pcall(aplicar, gn, nil) end
            S.sel = {}
            S.pausaSalvar = false
        end)
    end
    carregarSalvas(tok)
end)

-- PRESETS: guarda/carrega o conjunto de skins (todos os grupos) em ate NP espacos. Arquivo: "n grupo id".
local NP = 6
-- presets por save (nao vazam entre personagens): PWE_skins_presets_<mundo>.lua
local PR, salvarPR = P.progSave("PWE_skins_presets", function(t) t.p = t.p or {}; t.n = t.n or {} end)
S.presets = setmetatable({}, { __index = function(_, k) return PR.p[tostring(k)] end, __newindex = function(_, k, v) PR.p[tostring(k)] = v end })
S.presetNome = setmetatable({}, { __index = function(_, k) return PR.n[tostring(k)] end, __newindex = function(_, k, v) PR.n[tostring(k)] = v end })
S.digPre = nil
S.maiuscPre = true
local function salvarPresets() salvarPR() end
function S.nomePreset(n) return S.presetNome[n] or (P.T and P.T("Preset " .. n) or ("Preset " .. n)) end
function S.teclaPre(ch)
    local d = S.digPre; if not d then return end
    if ch == "\b" then d.texto = d.texto:sub(1, -2)
    elseif ch == "\n" then
        local tx = d.texto:gsub("^%s+", ""):gsub("%s+$", "")
        S.presetNome[d.alvo] = (tx ~= "") and tx or nil
        salvarPresets(); S.digPre = nil
    elseif ch == "\27" then S.digPre = nil
    elseif #d.texto < 24 then
        if S.maiuscPre and ch:match("%a") then ch = ch:upper() elseif ch:match("%a") then ch = ch:lower() end
        d.texto = d.texto .. ch
    end
end
function S.salvarPreset(n)
    local t = {}
    for g, id in pairs(S.sel) do if id then t[g] = id end end
    S.presets[n] = t
    salvarPresets()
    P.log("guarda_roupa: preset " .. n .. " salvo")
    pcall(function() P.aviso(P.TF("%s saved", S.nomePreset(n)), 3,false,{kind="wardrobe",phase="result"}) end)
end
function S.carregarPreset(n)
    local pr = S.presets[n]; if not pr then return end
    local ordem = { "fullskin", "capacete", "traje", "asas", "arma_plasma", "arma_scatter", "arma_launcher", "arma_drone" }
    local t = 0
    for _, gn in ipairs(ordem) do
        if S.grupos[gn] then
            local alvo = pr[gn]
            if alvo and not S.liberada(alvo) then alvo = nil end   -- skin que este save ainda nao liberou
            if S.sel[gn] ~= alvo then
                local atraso = t
                ExecuteWithDelay(atraso, function() ExecuteInGameThread(function() pcall(aplicar, gn, alvo) end) end)
                t = t + (gn:find("^arma_") and 2500 or 800)
            end
        end
    end
    P.log("guarda_roupa: preset " .. n .. " carregando")
    pcall(function() P.aviso(P.TF("Loading %s...", S.nomePreset(n)), 3,false,{kind="wardrobe",phase="request"}) end)
end
local function resumoPreset(n)
    local pr = S.presets[n]; if not pr then return "empty" end
    local c = 0; for _ in pairs(pr) do c = c + 1 end
    return c .. " skin(s)"
end

-- LIBERACAO UNICA: uma skin so aparece depois que o item correspondente ja esteve (>=1 unidade) no inventario deste save.
-- Guardado por mundo em PWE_skins_liberadas_<mundo>.lua; jogar o item fora nao bloqueia de novo.
local LIB, salvarLib = P.progSave("PWE_skins_liberadas", function(t) t.ids = t.ids or {}; t.teste = t.teste or {} end)
function S.liberada(id)
    if id == NONE then return true end
    local ids = LIB.ids
    return ids and ids[id] == true
end
local function liberar(id)
    local ids = LIB.ids
    if ids and not ids[id] then ids[id] = true; salvarLib(); P.log("wardrobe: skin liberada " .. id) end
end
-- libera todos os penteados de boss (PWE_Hair_*); usado ao derrotar um boss Hard (penteados.lua)
function S.liberarPenteados()
    local n = 0
    for _, e in ipairs(S.grupos.capacete.skins) do
        if type(e[1]) == "string" and e[1]:find("^PWE_Hair_") and not S.liberada(e[1]) then liberar(e[1]); n = n + 1 end
    end
    return n
end

-- ============================================================ DESBLOQUEIO DIRETO / AVISO / FAVORITOS / LOJA
-- Skins nao entram mais na mochila: drops de masmorra e raid, e a compra na loja do Wardrobe, so liberam a skin (S.desbloquear) e mostram
-- "1x skin Unlocked: <Categoria> > <Nome>". Uma skin liberada (por drop, compra ou posse) nunca mais cai.
S.PRECO_RANDOM, S.PRECO_SKIN = 500000, 2500000
math.randomseed(os.time() + 29); math.random(); math.random()
local function milhar(n)
    local r = tostring(math.floor(tonumber(n) or 0)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r:gsub("^,", ""))
end
S.milhar = milhar
local ROTULO_GRUPO = { capacete = "Helmet", traje = "Outfit", asas = "Wings", fullskin = "Full Skin" }
local PALAVRAS_ARMA = { Plasma = 1, Rifle = 1, Scatter = 1, Launcher = 1, Drone = 1, Multicutter = 1, Beam = 1, Cutter = 1 }
local SUFIXO = { capacete = { " Helmet", " Helm" }, traje = { " Armor", " Outfit" }, asas = { " Wings", " Wing" } }
local function nomeCurto(gn, nome)
    local n = tostring(nome)
    if gn:find("^arma_") then
        while true do
            local ini, w = n:match("^(.*)%s+(%S+)$")
            if ini and ini ~= "" and PALAVRAS_ARMA[w] then n = ini else break end
        end
    elseif SUFIXO[gn] then
        for _, suf in ipairs(SUFIXO[gn]) do
            if #n > #suf and n:sub(-#suf) == suf then n = n:sub(1, #n - #suf); break end
        end
    end
    return n
end
function S.achar(id)          -- grupo, nome, tabela do grupo
    for gn, g in pairs(S.grupos) do
        for _, e in ipairs(g.skins) do if e[1] == id then return gn, e[2], g end end
    end
end
function S.rotuloSkin(id)
    local gn, nome, g = S.achar(id)
    if not gn then return tostring(id) end
    local cur = nomeCurto(gn, nome)
    if gn:find("^arma_") then return "Weapon > " .. tostring(g.nome) .. " > " .. cur end
    return (ROTULO_GRUPO[gn] or gn) .. " > " .. cur
end
-- fila de avisos (um por vez, 4 s cada) para varias skins liberadas ao mesmo tempo
S.fila, S.mostrando = {}, false
local function proxAviso()
    local tx = table.remove(S.fila, 1)
    if not tx then S.mostrando = false; return end
    S.mostrando = true
    pcall(function() P.aviso(tx, 4,false,{kind="wardrobe",phase="success"}) end)
    ExecuteWithDelay(4300, proxAviso)
end
function S.avisarSkin(id)
    S.fila[#S.fila + 1] = "1x skin Unlocked: " .. S.rotuloSkin(id)
    if not S.mostrando then proxAviso() end
end
function S.desbloquear(id)
    if S.liberada(id) then return false end
    liberar(id)
    if not S.liberada(id) then return false end
    pcall(S.avisarSkin, id)
    return true
end
-- skins cosmeticas (as que caem / se compram): pool do pacote + skins da forja + extensao + asas vanilla, sem os visuais de itens funcionais
function S.cosmeticas()
    if S.cosCache then return S.cosCache end
    local set = {}
    local function add(lista)
        if type(lista) ~= "table" then return end
        for _, e in ipairs(lista) do
            local id = type(e) == "table" and e[1] or e
            if type(id) == "string" then set[id] = true end
        end
    end
    local okP, POOL = pcall(require, "dados_skins_pool"); if okP then add(POOL) end
    local okF, F = pcall(dofile, "ue4ss/Mods/PalworldExtended/Scripts/dados_skins_forja.lua"); if okF then add(F) end
    local okX, X = pcall(require, "dados_skins_ext"); if okX then add(X) end
    local okV, V = pcall(require, "dados_skins_van"); if okV then add(V) end
    local out = {}
    for gn, g in pairs(S.grupos) do
        for _, e in ipairs(g.skins) do
            if set[e[1]] and not S.func[e[1]] and not e[1]:find("^PWE_Hair_") then out[#out + 1] = { e[1], gn, e[2] } end
        end
    end
    table.sort(out, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end; return tostring(a[3]) < tostring(b[3]) end)
    S.cosCache = out
    return out
end
function S.bloqueadas(gn)     -- skins cosmeticas ainda nao liberadas (de um grupo, ou todas)
    local r = {}
    for _, e in ipairs(S.cosmeticas()) do
        if (gn == nil or e[2] == gn) and not S.liberada(e[1]) then r[#r + 1] = e end
    end
    return r
end
-- favoritos (por save): ficam no topo da lista, com estrela
local FAV, salvarFav = P.progSave("PWE_skins_fav", function(t) t.ids = t.ids or {} end)
function S.favorita(id)
    local ids = FAV.ids
    return ids ~= nil and ids[id] == true
end
function S.favoritar(id)
    local ids = FAV.ids
    if not ids then return end
    if ids[id] then ids[id] = nil else ids[id] = true end
    salvarFav()
    P.log("wardrobe: favorito " .. tostring(id) .. " = " .. tostring(ids[id] == true))
end
-- ouro e compra
function S.ouro()
    if not P.itemContar then return nil end
    return P.safe(function() return P.itemContar({ Money = true }).Money end)
end
local function purchaseLocalRole()
    local sc = P.servcmd
    if not sc or sc.ehServidor or not sc.autoridade then return nil end
    return P.safe(function() return sc.autoridade() end)
end
local function rememberConfirmedPurchase(world, id)
    if P.saveId() ~= world then return false end
    -- The native function already verified the canonical file; mirror it
    -- in the same-world old cache, without performing another write.
    local ids = LIB.ids
    if type(ids) ~= "table" then return false end
    ids[id] = true
    return true
end
function S.comprar(c)
    local tem = S.ouro()
    if not tem then return false, "Could not read your gold." end
    if tem < c.preco then return false, P.TF("Not enough gold: you have %s, you need %s.", milhar(tem), milhar(c.preco)) end
    local id = c.id
    if c.tipo == "random" then
        local l = S.bloqueadas(c.gn)       -- so o slot onde o botao foi clicado (capacete, traje, tipo de arma, asas, full skin)
        if #l == 0 then
            local g = c.gn and S.grupos[c.gn]
            return false, g and P.TF("You already unlocked every skin for %s.", g.nome) or P.T("You already unlocked every skin.")
        end
        id = l[math.random(#l)][1]
    end
    if not id or S.liberada(id) then return false, "You already own this skin." end
    local role = purchaseLocalRole()
    if role == true then
        local prepare, finish = _G.PWE_WardrobeFilePrepare, _G.PWE_WardrobeFileFinish
        if type(prepare) ~= "function" or type(finish) ~= "function" or not P.itemTirar then return false, nil, "unavailable" end
        local world, generation = P.saveId(), P.geracao
        if not world or P.carregando then return false, nil, "unavailable" end
        -- LIB may still contain recovered rights while the canonical file
        -- is missing. A nonempty or unreadable cache is never a clean world.
        local cacheRead, cache = pcall(function()
            local ids = LIB.ids
            if type(ids) ~= "table" then return nil end
            local owned = {}
            for key, yes in pairs(ids) do
                if yes == true then
                    if type(key)~="string" or not key:match("^[%w_%-]+$") or #key>128 or #owned>=8192 then return nil end
                    owned[#owned+1] = key
                end
            end
            table.sort(owned)
            return table.concat(owned,"\n")
        end)
        if not cacheRead or not cache then return false,nil,"recovery" end
        local randomCategory = ""
        if c.tipo == "random" then
            randomCategory = c.gn
            if type(randomCategory)~="string" or not randomCategory:match("^[%w_%-]+$") or #randomCategory>128 then
                return false,nil,"unavailable"
            end
        end
        local called, response = pcall(prepare, world, id, cache, randomCategory)
        if response == "recovery" then return false, nil, "recovery" end
        if not called or response == "pending" then return false, nil, "pending" end
        if response == "owned" then
            -- Do not attempt another debit even if a stale display offered it.
            pcall(rememberConfirmedPurchase, world, id)
            return false, nil, "owned"
        end
        local ticket = type(response) == "string" and response:match("^ready:(%d+)$")
        if not ticket then return false, nil, "unavailable" end
        if P.carregando or P.geracao ~= generation or P.saveId() ~= world or purchaseLocalRole() ~= true then
            pcall(finish,ticket,"uncertain")
            return false, nil, "pending"
        end
        local readOk, debited = pcall(P.itemTirar, "Money", c.preco)
        local confirmedDebit = readOk and debited == true and not P.carregando
            and P.geracao == generation and P.saveId() == world and purchaseLocalRole() == true
        local closed, status = pcall(finish,ticket,confirmedDebit and "verified" or "uncertain")
        if not confirmedDebit or not closed or status ~= "confirmed" then return false, nil, "pending" end
        local cached, merged = pcall(rememberConfirmedPurchase,world,id)
        if not cached or not merged then return false, nil, "reopen" end
        pcall(S.avisarSkin,id)
        return true, "Unlocked: " .. S.rotuloSkin(id)
    end
    -- An online purchase is accepted only through the dedicated authoritative shop adapter.
    -- Never debit or unlock on the client when that route is unavailable.
    return false, nil, "unavailable"
end

local METODOS_LIB = { "GetItemCountByStaticId", "CountItemNumByStaticId", "GetItemNum", "CountItemNum", "GetItemCount", "TryGetItemNum" }
local metodoLib = nil
local function inventario()
    local pc = P.controle()
    if not P.valid(pc) then return nil end
    local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
    local inv = P.valid(util) and P.safe(function() return util:GetLocalInventoryData(pc) end) or nil
    if not P.valid(inv) then inv = P.safe(function() return pc.PlayerState:GetInventoryData() end) end
    return P.valid(inv) and inv or nil
end
local function contar(inv, id)
    for _, m in ipairs(metodoLib and { metodoLib } or METODOS_LIB) do
        local ok, v = pcall(function() return inv[m](inv, FName(id)) end)
        v = ok and P.num(type(v) == "userdata" and P.safe(function() return v:get() end) or v) or nil
        if v and v >= 0 then metodoLib = m; return v end
    end
    return nil
end
local function varrerLiberacao()
    if not P.saveId() then return end
    local inv = inventario()
    if not inv then S.semInv = (S.semInv or 0) + 1; if S.semInv == 3 then P.log("wardrobe: liberacao sem inventario (3 varreduras)") end; return end
    if not S.logLib then
        contar(inv, "Money")
        S.logLib = true
        P.log("wardrobe: liberacao por inventario, metodo de contagem = " .. tostring(metodoLib))
    end
    -- itens EQUIPADOS (armadura, armas, asas) nao entram na contagem da mochila: le tambem os containers de equipamento
    local tenho = {}
    for _, campo in ipairs({ "CommonContainerId", "EssentialContainerId", "PlayerEquipArmorContainerId", "WeaponLoadOutContainerId" }) do
        local cont = P.containerJogador and P.safe(function() return P.containerJogador(campo, 5) end)
        if P.valid(cont) then
            local arr = P.safe(function() return cont.ItemSlotArray end)
            local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
            for i = 1, n do
                local sl = P.safe(function() return arr[i] end)
                local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
                if type(id) == "string" then tenho[id] = true end
            end
        end
    end
    for _, g in pairs(S.grupos) do
        for _, e in ipairs(g.skins) do
            if not S.liberada(e[1]) then
                local n = contar(inv, e[1])
                if tenho[e[1]] then liberar(e[1])
                elseif n and n > 0 then liberar(e[1])
                elseif S.donos[e[1]] then
                    for _, oid in ipairs(S.donos[e[1]]) do
                        local m = contar(inv, oid)
                        if tenho[oid] or (m and m > 0) then liberar(e[1]); break end
                    end
                end
            end
        end
    end
end
-- laco na thread do jogo (o mesmo tipo que o asas.lua usa e que sobrevive a troca de mundo); antes era LoopAsync e so liberava ao reiniciar
pcall(LoopInGameThreadWithDelay, 8000, function() if MW then pcall(MW.escanear) end; pcall(varrerLiberacao) end)

-- Ctrl+Shift+B: libera TODAS as skins (asas, helmets, outfits, full skins, penteados) neste save
function S.liberarTudo()
    if not P.saveId() or not LIB.ids then return 0 end
    local n = 0
    for _, g in pairs(S.grupos) do
        for _, e in ipairs(g.skins) do
            if not LIB.ids[e[1]] then LIB.ids[e[1]] = true; n = n + 1 end
        end
    end
    if n > 0 then pcall(salvarLib) end
    if n > 0 then P.log("wardrobe: Ctrl+Shift+B unlocked " .. n .. " skin(s)") end
    return n
end

pcall(RegisterKeyBind, Key.B, { ModifierKey.CONTROL, ModifierKey.SHIFT }, function()
    ExecuteInGameThread(function()
        local ok, n = pcall(S.liberarTudo)
        n = ok and n or 0
        pcall(function() P.aviso(n > 0 and ("Wardrobe: " .. n .. " skins unlocked") or "Wardrobe: all skins already unlocked", 4,false,{kind="wardrobe",phase="result"}) end)
    end)
end)

-- WARDROBE = SO VISUAL: a skin de asa troca o actorClass (BP da asa), e o BP da skin traz a velocidade/combustivel DELA.
-- Ao surgir o objeto da asa, copia do BP ORIGINAL do item equipado (ORIG) as propriedades numericas de voo para a asa em uso.
-- (nomes das propriedades = os mesmos que os blueprints/*_parity.json ja gravam em cada BP de asa, portanto existem na classe)
local PROPS_VOO = { "GliderMaxSpeed", "JetpackFuelConsumptionPerSecond", "JetpackBoostFuelConsumptionPerSecond", "JetpackMaxSpeedAscend",
    "JetpackAscendableSpeed", "JetpackPitchRate", "JetpackStartPitchInputDisableTime", "JetpackBoostMaxSpeedAscend",
    "JetpackBoostMaxSpeedDescend", "JetpackBoostAcceleration", "JetpackInitialSpeed", "JetpackMaxSpeedDescend" }
local nVelLog = 0
local function asaEquipadaId()
    local g = S.grupos.asas
    if not g or not g.membros then return nil end
    local set = {}; for _, m in ipairs(g.membros) do set[m] = true end
    local cont = P.containerJogador and P.safe(function() return P.containerJogador("PlayerEquipArmorContainerId", 5) end)
    if not P.valid(cont) then return nil end
    local arr = P.safe(function() return cont.ItemSlotArray end)
    local n = arr and (P.num(P.safe(function() return #arr end)) or 0) or 0
    for i = 1, n do
        local sl = P.safe(function() return arr[i] end)
        local id = sl and P.safe(function() return sl:GetItemId().StaticId:ToString() end)
        if type(id) == "string" and set[id] then return id end
    end
    return nil
end
local function classeOriginal(id)   -- asas da fabrica: tabela; asas de outros mods: o actorClass guardado antes da primeira troca
    local okC, C = pcall(require, "dados_asa_classes")
    if okC and type(C) == "table" and C[id] then return C[id] end
    local o = S.ORIG.asas and S.ORIG.asas[id]
    return o
end
local function cdoDaClasse(cls)
    local nome = type(cls) == "string" and cls or P.safe(function() return cls:GetFullName() end)
    if type(nome) ~= "string" then nome = P.safe(function() return cls:ToString() end) end
    if type(nome) ~= "string" then return nil, nil end
    local caminho = nome:match("(/%S+)%s*$") or nome
    local pkg, obj = caminho:match("^(.-)%.([^%.]+_C)$")
    if not pkg then return nil, caminho end
    local cdo = P.safe(function() return StaticFindObject(pkg .. ".Default__" .. obj) end)
    if not P.valid(cdo) then                                   -- a classe original pode nao estar carregada (so a da skin esta)
        pcall(LoadAsset, pkg .. "." .. obj:gsub("_C$", ""))
        cdo = P.safe(function() return StaticFindObject(pkg .. ".Default__" .. obj) end)
    end
    return P.valid(cdo) and cdo or nil, caminho
end
-- COMBUSTIVEL: o natural do ITEM equipado (o do BP original dele), nao o da skin escolhida
local nCombLog = 0
function S.manterCombustivel(ator)
    if not P.valid(ator) or not S.sel.asas then return end
    local id = asaEquipadaId()
    local clsO = id and classeOriginal(id)
    if not clsO then return end
    local cdo = cdoDaClasse(clsO)
    if not cdo then
        if nCombLog < 8 then nCombLog = nCombLog + 1; P.log("wardrobe: combustivel: BP original de " .. tostring(id) .. " nao achado") end
        return
    end
    local v = P.safe(function() return cdo.JetpackFuelItemId end)
    local nome = v and P.safe(function() return v:ToString() end)
    if nome == "Money" then v = FName("WingGlider_Fuel"); nome = "WingGlider_Fuel (era Money)" end     -- nenhuma asa gasta ouro
    local ok = v ~= nil and pcall(function() ator.JetpackFuelItemId = v end)
    if nCombLog < 8 then nCombLog = nCombLog + 1; P.log("wardrobe: combustivel de " .. tostring(id) .. " = " .. tostring(nome) .. " ok=" .. tostring(ok)) end
end
function S.manterVelocidade(ator)
    if not P.valid(ator) or not S.sel.asas then return true end      -- nada a fazer (true = nao precisa repetir)
    pcall(S.manterCombustivel, ator)
    local fz = io.open("ue4ss/Mods/PWE_sem_velocidade.txt", "r")      -- TESTE A/B: com este arquivo a copia de velocidade fica desligada
    local fzOff = false
    if fz then local c = fz:read("*l"); fz:close(); fzOff = (c == "off"); fz = fzOff and true or nil end
    if fz then if nVelLog < 3 then nVelLog = nVelLog + 1; P.log("wardrobe: velocidade: copia DESLIGADA (PWE_sem_velocidade.txt)") end; return true end
    local id = asaEquipadaId()
    local cam0 = id and classeOriginal(id)
    if not cam0 then
        if id and nVelLog < 6 then nVelLog = nVelLog + 1; P.log("wardrobe: velocidade: sem classe original conhecida para " .. tostring(id)) end
        return
    end
    local orig = cam0
    local cdo, cam = cdoDaClasse(orig)
    if not cdo then
        if nVelLog < 6 then nVelLog = nVelLog + 1; P.log("wardrobe: velocidade: BP original de " .. tostring(id) .. " nao achado (" .. tostring(cam) .. ")") end
        return
    end
    local n, txt = 0, {}
    for _, nomeP in ipairs(PROPS_VOO) do
        local v = P.safe(function() return cdo[nomeP] end)
        if type(v) == "number" then
            if pcall(function() ator[nomeP] = v end) then n = n + 1; if #txt < 3 then txt[#txt + 1] = nomeP .. "=" .. tostring(v) end end
        end
    end
    if nVelLog < 12 then nVelLog = nVelLog + 1; P.log("wardrobe: velocidade mantida do item " .. tostring(id) .. " (" .. n .. " prop) " .. table.concat(txt, " ")) end
    return n > 0
end
-- a copia roda ~1 s depois que a asa surge; se o inventario/BP original ainda nao esta pronto (comum logo ao abrir o jogo), repete ate dar certo
local function agendarVelocidade(ator, tent)
    tent = tent or 1
    ExecuteWithDelay(tent == 1 and 900 or 2000, function() ExecuteInGameThread(function()
        if not P.valid(ator) then return end
        local ok, feito = pcall(S.manterVelocidade, ator)
        if not (ok and feito) and tent < 10 then agendarVelocidade(ator, tent + 1) end
    end) end)
end
-- pre-carrega os 13 BPs das Skywing: o tooltip do item le a velocidade do BP e mostrava 100 enquanto a classe nao estava carregada
ExecuteWithDelay(25000, function() ExecuteInGameThread(function()
    local ok = 0
    for _, c in ipairs({
        "/Game/Pal/Blueprint/Equipment/Glider/Eagle/BP_Glider_Eagle_Tier0",
        "/Game/Pal/Blueprint/Equipment/Glider/Eagle/BP_Glider_Eagle_Tier1",
        "/Game/Pal/Blueprint/Equipment/Glider/Eagle/BP_Glider_Eagle_Tier2",
        "/Game/Pal/Blueprint/Equipment/Glider/Eagle/BP_Glider_Eagle_Tier3",
        "/Game/Pal/Blueprint/Equipment/Glider/Eagle/BP_Glider_Eagle_Tier4",
        "/Game/Pal/Blueprint/Equipment/Glider/FlyingManta/BP_Glider_FlyingManta_Tier0",
        "/Game/Pal/Blueprint/Equipment/Glider/FlyingManta/BP_Glider_FlyingManta_Tier1",
        "/Game/Pal/Blueprint/Equipment/Glider/FlyingManta/BP_Glider_FlyingManta_Tier2",
        "/Game/Pal/Blueprint/Equipment/Glider/FlyingManta/BP_Glider_FlyingManta_Tier3",
        "/Game/Pal/Blueprint/Equipment/Glider/FlyingManta/BP_Glider_FlyingManta_Tier4",
        "/Game/Pal/Blueprint/Equipment/Glider/WindChimes/BP_Glider_WindChimes_Tier1",
        "/Game/Pal/Blueprint/Equipment/Glider/WindChimes/BP_Glider_WindChimes_Tier2",
        "/Game/Pal/Blueprint/Equipment/Glider/WindChimes/BP_Glider_WindChimes_Tier3",
    }) do
        if pcall(LoadAsset, c .. "." .. c:match("[^/]+$")) then ok = ok + 1 end
    end
    P.log("wardrobe: BPs das Skywing pre-carregados: " .. ok .. "/13")
end) end)
-- pre-carrega os BPs das armas das skins (Smoked Lances + Ruby): a skin do wardrobe troca o actorClass das linhas God para estas classes;
-- se a classe ainda nao esta carregada na hora de criar o ator, o modelo nasce com texturas/materiais incompletos (branco com as luzes)
ExecuteWithDelay(27000, function() ExecuteInGameThread(function()
    local ok, tot = 0, 0
    for _, n in ipairs({ "BeamLauncW02", "BeamLauncW17", "DroneLauncW01", "DroneLauncW16", "ElectricArcAssaultRiW04", "ElectricArcAssaultRiW19",
                         "LaserMiningTW18", "WidePenetrateShotW05", "WidePenetrateShotW20" }) do
        tot = tot + 1
        local c = "/Game/Pal/Blueprint/Weapon/BP_" .. n
        if pcall(LoadAsset, c .. "." .. c:match("[^/]+$")) then ok = ok + 1 end
    end
    P.log("wardrobe: BPs das armas das skins pre-carregados: " .. ok .. "/" .. tot)
end) end)
pcall(NotifyOnNewObject, "/Script/Pal.PalGliderObject", function(ator)
    agendarVelocidade(ator, 1)
end)
pcall(RegisterHook, "/Script/Pal.PalGliderObject:OnEquipJetpack", function() end, function(ctx)
    local ator = ctx:get()
    agendarVelocidade(ator, 1)
end)

-- apos escolher uma skin o foco/rolagem voltam ao botao da categoria (troca rapida); o B sobe do conteudo para a categoria antes de ir para a aba
local CATIDX = { capacete = 1, traje = 2, arma = 3, asas = 4, presets = 5, fullskin = 6 }     -- ordem dos botoes de categoria (as primeiras areas da aba)
local NBUY = 2               -- "Buy a Skin" e "Buy a Random Skin": 2 areas logo depois das 6 de categoria (nao existem em Presets)
local ARMA_OFF = 100      -- rolagem das armas: botoes de arma ainda visiveis e a pagina inteira (7 linhas + paginador) na vista
local function idxArma()
    for i, a in ipairs(ARMAS) do if a[1] == S.arma then return i end end
    return 1
end
function S.voltarCategoria()
    local U = S.D and S.D.U
    if not U then return end
    local C = P.controleUI
    if S.cat == "arma" then          -- skin de arma escolhida: o foco volta ao botao da arma escolhida e a lista rola para mostrar a pagina toda
        if C then C.foco = (U.nCab or 13) + 6 + NBUY + idxArma() end
        if U.rolar then U.rolar[U.aba] = ARMA_OFF end
        return
    end
    if C then C.foco = (U.nCab or 13) + (CATIDX[S.cat] or 1) end
    if U.rolar then U.rolar[U.aba] = 0 end
end
local function focoNaCompra()    -- painel de confirmacao aberto: o foco cai em Cancel (a ultima area), nunca em Confirm
    local U = S.D and S.D.U
    local C = P.controleUI
    if C and U and U.areas then C.foco = #U.areas end
end
function P.asasVoltar(C)                                  -- true se o B foi usado para subir uma camada dentro do conteudo
    local U = S.D and S.D.U
    if not (U and C and CATIDX[S.cat]) then return false end
    local base = U.nCab or 13
    if S.compra then                                       -- confirmacao de compra: cancela
        S.compra = nil
        C.foco = base + 6 + NBUY
        if U.rolar then U.rolar[U.aba] = 0 end
        return true
    end
    if S.loja and C.foco > base + 6 + NBUY then            -- da lista da loja para o botao "Buy a Skin" (sai da loja)
        S.loja, S.msgLoja = false, nil
        C.foco = base + 7
        if U.rolar then U.rolar[U.aba] = 0 end
        return true
    end
    if S.cat == "arma" and C.foco > base + 6 + NBUY + #ARMAS then      -- das skins para o botao da arma; de la, outro B sobe para a categoria
        C.foco = base + 6 + NBUY + idxArma()
        if U.rolar then U.rolar[U.aba] = math.min(U.rolar[U.aba] or 0, ARMA_OFF) end
        return true
    end
    if C.foco > base + 6 then C.foco = base + CATIDX[S.cat]; if U.rolar then U.rolar[U.aba] = 0 end; return true end
    return false
end
-- aba do menu F10
S.cat, S.arma = S.cat or "capacete", S.arma or "plasma"
local COLS, LW, LH = 4, 220, 44
-- botao de skin: o "fav" no callable deixa o controle (X / F / botao direito do mouse) marcar a skin como favorita
local function acaoSkin(id, fn) return setmetatable({ fav = id }, { __call = function() fn() end }) end
local ESTRELA = { "....X....", "....X....", "...XXX...", "XXXXXXXXX", ".XXXXXXX.", "..XXXXX..", "..XXXXX..", ".XXX.XXX.", ".XX...XX." }
local function estrela(D, x, y)
    for ry, ln in ipairs(ESTRELA) do
        local c = 1
        while c <= #ln do
            if ln:sub(c, c) == "X" then
                local e = c
                while e < #ln and ln:sub(e + 1, e + 1) == "X" do e = e + 1 end
                D.r("ouro", x + (c - 1) * 2, y + (ry - 1) * 2, (e - c + 1) * 2, 2)
                c = e + 1
            else c = c + 1 end
        end
    end
end
-- loja: lista as skins ainda bloqueadas do grupo (28 espacos: "Back" + 27 skins por pagina)
local function listaLoja(D, gn, g, y0)
    local t, botao, U = D.t, D.botao, D.U
    local tem = S.ouro()
    t("aviso", 40, y0 + 4, 0.9, P.TF("Skin Shop - %s  |  %s Gold each", tostring(g.nome), milhar(S.PRECO_SKIN)))
    t("textoSuave", 40, y0 + 30, 0.85, P.TF("Your gold: %s", tem and milhar(tem) or "?"))
    if S.msgLoja then t("aviso", 300, y0 + 30, 0.85, S.msgLoja) end
    y0 = y0 + 60
    botao(24, y0, LW, LH, "< Back to Wardrobe", false, function() S.loja, S.msgLoja = false, nil; U.rolar[U.aba] = 0; U.montar() end)
    local lista = S.bloqueadas(gn)
    S.pagL = S.pagL or {}
    local PS = 27
    local np = math.max(1, math.ceil(#lista / PS))
    S.pagL[gn] = math.min(math.max(S.pagL[gn] or 1, 1), np)
    local function pager(y, h)
        local px = 24 + 3 * (LW + 8)
        botao(px, y, 100, h, "<", false, function() S.pagL[gn] = (S.pagL[gn] - 2) % np + 1; U.montar() end)
        t("aviso", px + 112, y + (h - 22) / 2 + 1, 0.9, S.pagL[gn] .. "/" .. np)
        botao(px + 170, y, 100, h, ">", false, function() S.pagL[gn] = S.pagL[gn] % np + 1; U.montar() end)
    end
    if np > 1 then pager(y0 - 40, 32) end
    local k, n = 1, 0
    for i = (S.pagL[gn] - 1) * PS + 1, math.min(#lista, S.pagL[gn] * PS) do
        local e = lista[i]
        n = n + 1
        local c, rw = k % COLS, math.floor(k / COLS)
        local label = tostring(e[3])
        if #label > 24 then label = label:sub(1, 23) .. "." end
        botao(24 + c * (LW + 8), y0 + rw * (LH + 8), LW, LH, label, false, function()
            S.compra = { tipo = "skin", id = e[1], gn = gn, preco = S.PRECO_SKIN }
            S.msgLoja = nil
            U.rolar[U.aba] = 0
            U.montar(); focoNaCompra()
        end)
        k = k + 1
    end
    if np > 1 and n > 0 then pager(y0 + math.ceil(k / COLS) * (LH + 8), LH) end
    if #lista == 0 then t("aviso", 40, y0 + LH + 16, 0.9, "You already unlocked every skin in this category.") end
end
-- confirmacao da compra (preco e saldo sempre a vista)
local function painelCompra(D, y)
    local t, botao, U = D.t, D.botao, D.U
    local c = S.compra
    local tem = S.ouro()
    D.caixa(24, y, 992, 270, "cartao", "ouro")
    if c.tipo == "random" then
        t("titulo", 48, y + 16, 1.1, "Buy a Random Skin?")
        local g = c.gn and S.grupos[c.gn]
        t("texto", 48, y + 62, 0.95, P.TF("You get ONE random skin you have not unlocked yet, only from: %s.", g and g.nome or P.T("this slot")))
    else
        t("titulo", 48, y + 16, 1.1, "Buy this skin?")
        t("tituloOuro", 48, y + 62, 1.0, S.rotuloSkin(c.id))
    end
    t("tituloOuro", 48, y + 104, 1.0, P.TF("Price: %s Gold", milhar(c.preco)))
    t("texto", 48, y + 140, 0.95, P.TF("Your gold: %s", tem and milhar(tem) or "?"))
    if tem and tem < c.preco then t("vermelho", 48, y + 172, 0.95, "Not enough gold for this purchase.") end
    if S.msgLoja then t("vermelho", 48, y + 172, 0.95, S.msgLoja) end
    t("textoSuave", 48, y + 204, 0.8, "The gold is taken from your backpack and the skin is unlocked in the Wardrobe.")
    local base = U.nCab or 13
    local function fim(ok, msg)
        S.msgLoja = nil
        if ok then S.compra = nil; S.msgLoja = msg elseif msg then S.msgLoja = msg end
        U.rolar[U.aba] = 0
        U.montar()
        local C2 = P.controleUI
        if C2 then
            local destino = base + 6 + NBUY                                   -- botao "Buy a Random Skin"
            if S.loja then destino = base + 6 + NBUY + (S.cat == "arma" and #ARMAS or 0) + 2 end   -- loja: primeira skin da lista
            C2.foco = S.compra and #U.areas or math.min(destino, #U.areas)    -- compra recusada: painel continua, foco em Cancel
        end
    end
    botao(756, y + 214, 240, 44, "Confirm purchase", true, function()
        local ok, msg, status = S.comprar(c)
        if status=="pending" then msg="Р РµР·СѓР»СЊС‚Р°С‚ РЅРµ РїРѕРґС‚РІРµСЂР¶РґС‘РЅ. РќРµ РїРѕРІС‚РѕСЂСЏР№С‚Рµ РїРѕРєСѓРїРєСѓ." end
        if status=="unavailable" then msg="РЎРѕС…СЂР°РЅРµРЅРёРµ РїРѕРєСѓРїРєРё РЅРµРґРѕСЃС‚СѓРїРЅРѕ." end
        if status=="recovery" then msg="РќСѓР¶РЅР° РїСЂРѕРІРµСЂРєР° СЃРѕС…СЂР°РЅС‘РЅРЅС‹С… СЃРєРёРЅРѕРІ. Р—РѕР»РѕС‚Рѕ РЅРµ СЃРїРёСЃР°РЅРѕ." end
        if status=="owned" then msg="Р­С‚РѕС‚ СЃРєРёРЅ СѓР¶Рµ РѕС‚РєСЂС‹С‚." end
        if status=="reopen" then msg="РЎРєРёРЅ Р·Р°РїРёСЃР°РЅ. РЎРїРёСЃРѕРє РїРѕРєР° РЅРµ РѕР±РЅРѕРІРёР»СЃСЏ." end
        fim(ok, msg)
    end, "azul")
    botao(48, y + 214, 200, 44, "Cancel", false, function() S.compra = nil; fim(false, nil) end)
end
function P.abaAsas(D)
    local t, botao, U = D.t, D.botao, D.U
    S.D = D
    local cats = { { "capacete", "Helmet" }, { "traje", "Outfit" }, { "arma", "Weapons" }, { "asas", "Wings" }, { "presets", "Presets" } }
    for i, c in ipairs(cats) do
        botao(24 + (i - 1) * 186, 122, 180, 40, c[2], S.cat == c[1], function() S.cat = c[1]; S.digPre = nil; S.loja, S.compra, S.msgLoja = false, nil, nil; U.montar() end)
    end
    botao(24, 168, 180, 40, "Full Skin", S.cat == "fullskin", function() S.cat = "fullskin"; S.digPre = nil; S.loja, S.compra, S.msgLoja = false, nil, nil; U.montar() end)
    local lojaOn = S.cat ~= "presets"
    if not lojaOn then S.loja, S.compra = false, nil end
    if lojaOn then       -- loja: no canto direito da fileira das categorias (separada das abas)
        local function btnLoja(x, rot, ativo, fn)
            D.caixa(x, 168, 250, 40, ativo and "botaoOn" or "faixa", "ouro")
            t(ativo and "textoEscuro" or "tituloOuro", x + 12, 168 + 9, 0.95, rot)
            D.area(x, 168, 250, 40, fn)
        end
        btnLoja(U.W - 24 - 2 * 250 - 8, "Buy a Skin", S.loja, function()
            S.loja = not S.loja; S.compra, S.msgLoja = nil, nil; U.rolar[U.aba] = 0; U.montar()
        end)
        btnLoja(U.W - 24 - 250, "Buy a Random Skin", false, function()
            S.compra = { tipo = "random", preco = S.PRECO_RANDOM, gn = (S.cat == "arma") and ("arma_" .. S.arma) or S.cat }; S.msgLoja = nil; U.rolar[U.aba] = 0; U.montar(); focoNaCompra()
        end)
    end
    if lojaOn and S.compra then painelCompra(D, 232); return end
    local y0 = 222
    local gn = S.cat
    if S.cat == "presets" then
        local d = S.digPre
        t("aviso", 40, y0 + 4, 0.9, "Save the current skins (helmet, outfit, wings, weapons) and load them with one click.")
        for n = 1, NP do
            local y = y0 + 40 + (n - 1) * 56
            local ren = d and d.alvo == n
            D.caixa(24, y, 480, 44, ren and "faixa" or "botao", ren and "ouro" or "borda")
            t(ren and "titulo" or "texto", 38, y + 11, 0.95, ren and (d.texto .. "_") or (S.nomePreset(n) .. "  -  " .. resumoPreset(n)))
            botao(516, y, 150, 44, ren and "OK" or "Rename", ren, function()
                if ren then S.teclaPre("\n") else S.digPre = { alvo = n, texto = S.presetNome[n] or "" } end
                U.montar()
            end)
            botao(676, y, 170, 44, "Save current", false, function() S.salvarPreset(n); U.montar() end)
            botao(856, y, 150, 44, "Load", false, function() S.carregarPreset(n) end)
        end
        if d then
            local x0, yk = 150, 418
            D.caixa(x0 - 16, yk, 772, 282, "cartao", "ouro")
            D.area(x0 - 16, yk, 772, 282, function() end)
            t("titulo", x0, yk + 10, 1.0, P.TF("Preset name: %s_", d.texto))
            local linhas = { "1234567890", "QWERTYUIOP", "ASDFGHJKL-", "ZXCVBNM_.#" }
            for li, ln in ipairs(linhas) do
                for ci = 1, #ln do
                    local ch = ln:sub(ci, ci)
                    local rot = ch:match("%a") and (S.maiuscPre and ch or ch:lower()) or ch
                    botao(x0 + (ci - 1) * 74, yk + 46 + (li - 1) * 46, 68, 40, " " .. rot, false, function() S.teclaPre(ch); U.montar() end)
                end
            end
            local yb = yk + 46 + 4 * 46
            botao(x0, yb, 110, 40, S.maiuscPre and "ABC" or "abc", S.maiuscPre, function() S.maiuscPre = not S.maiuscPre; U.montar() end)
            botao(x0 + 118, yb, 250, 40, "Space", false, function() S.teclaPre(" "); U.montar() end)
            botao(x0 + 376, yb, 110, 40, "Delete", false, function() S.teclaPre("\b"); U.montar() end)
            botao(x0 + 494, yb, 110, 40, "Cancel", false, function() S.teclaPre("\27"); U.montar() end)
            botao(x0 + 612, yb, 128, 40, "OK", true, function() S.teclaPre("\n"); U.montar() end)
        end
        return
    end
    if S.cat == "arma" then
        for i, a in ipairs(ARMAS) do
            botao(24 + ((i - 1) % 4) * 232, y0 + math.floor((i - 1) / 4) * 52, 224, 40, a[2], S.arma == a[1], function() S.arma = a[1]; U.rolar[U.aba] = ARMA_OFF; U.montar() end)
        end
        gn = "arma_" .. S.arma
        y0 = y0 + 52 * math.ceil(#ARMAS / 4)
        t("aviso", 40, y0 + 4, 0.9, "Weapons: keep 1 free backpack slot - the weapon is unequipped and re-equipped to show the new skin.")
        y0 = y0 + 30
    end
    local g = S.grupos[gn]
    if not g then return end
    if S.loja then listaLoja(D, gn, g, y0); return end
    local atual, nm = S.sel[gn], "Equipped Item (its own look)"
    local temNone = (gn == "capacete" or gn == "traje")
    if atual == NONE then nm = "None (nothing shown)"
    elseif atual then for _, e in ipairs(g.skins) do if e[1] == atual then nm = e[2] end end end
    local yHeader = y0
    t("aviso", 40, y0 + 4, 0.9, P.TF("%s: %s", P.T(g.nome), P.T(nm)))
    y0 = y0 + 34
    if gn == "fullskin" then
        t("aviso", 40, y0 + 4, 0.9, "Overrides the Helmet and Outfit skins with the boss's full-body look (wear any outfit). Pick Equipped Item to go back.")
        y0 = y0 + 30
    elseif (gn == "capacete" or gn == "traje") and S.sel.fullskin then
        t("aviso", 40, y0 + 4, 0.9, "A Full Skin is active: this choice is saved but only applies when Full Skin is Equipped Item.")
        y0 = y0 + 30
    end
    -- 28 espacos por pagina (7 linhas x 4): "Equipped Item" (+ "None" so em elmo/traje) em toda pagina, o resto sao skins
    local PG = 28
    local fixos = temNone and 2 or 1
    local PS = PG - fixos
    botao(24, y0, LW, LH, "Equipped Item", atual == nil, function() S.escolher(gn, nil); S.voltarCategoria(); U.montar() end)
    if temNone then
        botao(24 + (LW + 8), y0, LW, LH, "None", atual == NONE, function() S.escolher(gn, NONE); S.voltarCategoria(); U.montar() end)
    end
    local lista = {}
    local favs, resto = {}, {}
    for _, e in ipairs(g.skins) do
        if S.liberada(e[1]) or atual == e[1] then
            if S.favorita(e[1]) then favs[#favs + 1] = e else resto[#resto + 1] = e end
        end
    end
    for _, e in ipairs(favs) do lista[#lista + 1] = e end
    for _, e in ipairs(resto) do lista[#lista + 1] = e end
    S.pag = S.pag or {}
    local np = math.max(1, math.ceil(#lista / PS))
    S.pag[gn] = math.min(math.max(S.pag[gn] or 1, 1), np)
    local function pager(y, h)
        botao(24 + 2 * (LW + 8), y, 100, h, "<", false, function() S.pag[gn] = (S.pag[gn] - 2) % np + 1; U.montar() end)
        t("aviso", 24 + 2 * (LW + 8) + 112, y + (h - 22) / 2 + 1, 0.9, S.pag[gn] .. "/" .. np)
        botao(24 + 2 * (LW + 8) + 170, y, 100, h, ">", false, function() S.pag[gn] = S.pag[gn] % np + 1; U.montar() end)
    end
    if np > 1 then pager(yHeader - 2, 32) end
    local nl = {}
    for i = (S.pag[gn] - 1) * PS + 1, math.min(#lista, S.pag[gn] * PS) do nl[#nl + 1] = lista[i] end
    local k, nLib = fixos, 0
    for _, e in ipairs(nl) do
        nLib = nLib + 1
        local c, rw = k % COLS, math.floor(k / COLS)
        local label = e[2]
        local fav = S.favorita(e[1])
        local lim = fav and 19 or 24
        if #label > lim then label = label:sub(1, lim - 1) .. "." end
        local bx, by = 24 + c * (LW + 8), y0 + rw * (LH + 8)
        botao(bx, by, LW, LH, label, atual == e[1], acaoSkin(e[1], function() S.escolher(gn, e[1]); S.voltarCategoria(); U.montar() end))
        if fav then estrela(D, bx + LW - 28, by + (LH - 18) / 2) end
        k = k + 1
    end
    if np > 1 and nLib > 0 then pager(y0 + math.ceil(k / COLS) * (LH + 8), LH) end
    if nLib == 0 then t("aviso", 40, y0 + LH + 16, 0.9, "No skins unlocked yet - win them from dungeons and raids, or buy them with the Buy buttons.") end
end
