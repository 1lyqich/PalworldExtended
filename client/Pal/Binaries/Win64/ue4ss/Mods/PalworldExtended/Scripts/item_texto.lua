-- Descricao das passivas dos itens (armaduras, elmos, armas, joias, ferramentas...) na descricao do proprio item.
-- O painel do item so lista o NOME das passivas; aqui a descricao de cada uma, com os valores REAIS da tabela
-- (DT_PassiveSkill_Main, ja com dificuldade/Balanced), e ANEXADA ao texto do item em DT_ItemDescriptionText.
-- Vale para TODOS os itens (jogo base e mod). Desliga com P.cfg.itemTexto = false.
-- Todas as fases rodam em FATIAS (P.fatiar): cada fatia le a tabela ja coletada em memoria e gasta no maximo ~6 ms;
-- antes cada fase varria a tabela inteira de uma vez e travava o jogo por segundos depois de entrar no mundo.
local P = PWE
local MARCA = "Passive effects:"
local MARCAS = { MARCA }                          -- marcas ja gravadas (uma por idioma): acha e refaz um bloco gravado em outro idioma
local CAMPOS = { "TextData", "Text", "Message" }
local CAMINHOS = {
    item = "/Game/Pal/DataTable/Item/DT_ItemDataTable.DT_ItemDataTable",
    passiva = "/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main.DT_PassiveSkill_Main",
    skillTxt = "/Game/Pal/DataTable/Text/DT_SkillDescText.DT_SkillDescText",
    skillTxtC = "/Game/Pal/DataTable/Text/DT_SkillDescText_Common.DT_SkillDescText_Common",
    itemTxt = "/Game/Pal/DataTable/Text/DT_ItemDescriptionText.DT_ItemDescriptionText",
    itemTxtC = "/Game/Pal/DataTable/Text/DT_ItemDescriptionText_Common.DT_ItemDescriptionText_Common",
}
local function tabela(chave)
    local dt = P.safe(function() return StaticFindObject(CAMINHOS[chave]) end)
    return P.valid(dt) and dt or nil
end
-- copia as linhas (nome, row) para uma lista Lua: uma unica passada por ForEachRow; as fatias seguintes leem a lista
local function coletar(dt)
    local rows = {}
    pcall(function() dt:ForEachRow(function(nm, row) rows[#rows + 1] = { nm, row } end) end)
    return rows
end
local function nomeLinha(n)
    return type(n) == "string" and n or P.safe(function() return n:ToString() end)
end
local function texto(row)
    for _, c in ipairs(CAMPOS) do
        local ok, v = pcall(function() return row[c]:ToString() end)
        if ok and type(v) == "string" then return c, v end
    end
end
local function num(v)
    v = P.num(v)
    if not v then return "0" end
    if math.abs(v - math.floor(v + 0.5)) < 0.005 then return string.format("%d", math.floor(v + 0.5)) end
    return (string.format("%.1f", v))
end
local function nome(v)
    if type(v) == "string" then return v end
    return P.safe(function() return v:ToString() end)
end

local okD, DESC_EFEITO = pcall(require, "dados_passivas_desc")
if not okD or type(DESC_EFEITO) ~= "table" then DESC_EFEITO = { pre = {}, tipos = {} } end
local okI, ITENS_MOD = pcall(require, "dados_itens_mod")
if not okI or type(ITENS_MOD) ~= "table" then ITENS_MOD = {} end
local ENUM_EF, ENUM_AL = {}, {}                  -- valor do enum -> nome (tipo de efeito / alvo)
local function lerEnum(caminho, t)
    local en = P.safe(function() return StaticFindObject(caminho) end)
    if P.valid(en) then pcall(function() en:ForEachName(function(nm, val)
        t[P.num(val)] = nm:ToString():gsub("^.*::", "")
    end) end) end
end
local itens, passivas, descs = {}, {}, {}        -- itens[id] = { chave, lista }, passivas[id] = { desc, v }, descs[chave] = texto
local feito = false

-- fase 1: itens com passiva (DT_ItemDataTable + itens do mod)
local function fase1Fatia(st, orcMs)
    if not st.fase then
        local dt = tabela("item")
        if not dt then return "erro" end
        itens, passivas = {}, {}
        st.dt, st.rows, st.i, st.n, st.fase = dt, nil, 0, 0, true
    end
    if not st.rows then st.rows = coletar(st.dt); st.i = 0 end
    local i, t0 = st.i, os.clock()
    while i < #st.rows do
        if (os.clock() - t0) * 1000 > orcMs then st.i = i; return false end
        i = i + 1
        local nm, row = st.rows[i][1], st.rows[i][2]
        local id = nomeLinha(nm)
        if type(id) == "string" then
            local lista = {}
            for _, campo in ipairs({ "PassiveSkillName", "PassiveSkillName2", "PassiveSkillName3", "PassiveSkillName4" }) do
                local p = nome(P.safe(function() return row[campo] end))
                if type(p) == "string" and p ~= "" and p ~= "None" then lista[#lista + 1] = p end
            end
            if #lista > 0 then
                local ov = nome(P.safe(function() return row.OverrideDescription end))
                local chave = (type(ov) == "string" and ov ~= "" and ov ~= "None") and ov or ("ITEM_DESC_" .. id)
                itens[id] = { chave = chave, lista = lista }
                for _, p in ipairs(lista) do passivas[p] = passivas[p] or false end
                st.n = st.n + 1
            end
        end
    end
    st.rows = nil; st.i = 0
    local nm_ = 0
    for id, d in pairs(ITENS_MOD) do                  -- itens do mod: o jogo nao os poe em DT_ItemDataTable
        itens[id] = { chave = d[1], lista = d[2] }
        for _, p in ipairs(d[2]) do passivas[p] = passivas[p] or false end
        nm_ = nm_ + 1
    end
    P.log("item_texto: " .. st.n .. " itens com passiva na tabela + " .. nm_ .. " itens do mod")
    if (st.n + nm_) > 0 then return true end
    return "erro"
end

-- fase 2: valores e chave de descricao das passivas usadas (DT_PassiveSkill_Main)
local function fase2Fatia(st, orcMs)
    if not st.fase then
        local dt = tabela("passiva")
        if not dt then return "erro" end
        lerEnum("/Script/Pal.EPalPassiveSkillEffectType", ENUM_EF)
        lerEnum("/Script/Pal.EPalPassiveSkillEffectTargetType", ENUM_AL)
        local ne = 0; for _ in pairs(ENUM_EF) do ne = ne + 1 end
        P.log("item_texto: enum de efeitos com " .. ne .. " nomes")
        st.dt, st.rows, st.i, st.n, st.fase = dt, nil, 0, 0, true
    end
    if not st.rows then st.rows = coletar(st.dt); st.i = 0 end
    local i, t0 = st.i, os.clock()
    while i < #st.rows do
        if (os.clock() - t0) * 1000 > orcMs then st.i = i; return false end
        i = i + 1
        local nm, row = st.rows[i][1], st.rows[i][2]
        local id = nomeLinha(nm)
        if type(id) == "string" and passivas[id] ~= nil then
            local d = nome(P.safe(function() return row.OverrideDescMsgID end))
            local t, v, a = {}, {}, {}
            for k = 1, 4 do
                local tp = P.safe(function() return row["EffectType" .. k] end)
                t[k] = tp
                local nv = P.num(tp)
                local tpn = nv and ENUM_EF[nv]
                if tpn and tpn ~= "no" and tpn ~= "None" then            -- sem tipo: nao le valor/alvo (metade das leituras)
                    v[k] = P.num(P.safe(function() return row["EffectValue" .. k] end))
                    a[k] = P.safe(function() return row["TargetType" .. k] end)
                end
            end
            passivas[id] = { desc = (type(d) == "string" and d ~= "" and d ~= "None") and d or ("PASSIVE_" .. id .. "_DESC"), v = v, t = t, a = a }
            st.n = st.n + 1
        end
    end
    st.rows = nil; st.i = 0
    if st.n > 0 then return true end
    return "erro"
end

-- fase 3: textos das passivas (tabela principal e _Common)
local function fase3Fatia(st, orcMs)
    if not st.fase then
        st.precisa, st.total = {}, 0
        for _, p in pairs(passivas) do if p then st.precisa[p.desc] = true; st.total = st.total + 1 end end
        st.tabs = { "skillTxt", "skillTxtC" }
        st.ti, st.i, st.n, st.achou = 1, 0, 0, false
        st.fase = true
    end
    while st.ti <= #st.tabs do
        if not st.rows then
            local dt = tabela(st.tabs[st.ti])
            if dt then st.achou = true; st.rows = coletar(dt); st.i = 0 end
        end
        if st.rows then
            local i, t0 = st.i, os.clock()
            while i < #st.rows do
                if (os.clock() - t0) * 1000 > orcMs then st.i = i; return false end
                i = i + 1
                local nm, row = st.rows[i][1], st.rows[i][2]
                local k = nomeLinha(nm)
                if type(k) == "string" and st.precisa[k] and not descs[k] then
                    local _, v = texto(row)
                    if v and v ~= "" and v ~= "en Text" then descs[k] = v; st.n = st.n + 1 end
                end
            end
            st.rows = nil; st.i = 0
        end
        st.ti = st.ti + 1
    end
    local sem = {}
    for pid, p in pairs(passivas) do
        if p and not descs[p.desc] and #sem < 8 then sem[#sem + 1] = pid .. "->" .. p.desc end
    end
    P.log(string.format("item_texto: passivas usadas %d, com texto %d; sem texto (amostra): %s", st.total, st.n, table.concat(sem, ", ")))
    if st.achou and st.n > 0 then return true end
    return "erro"
end

local function enumNome(v, mapa)
    if v == nil then return nil end
    if type(v) == "string" then return (v:gsub("^.*::", "")) end
    local n = P.num(v)
    if n and mapa[n] then return mapa[n] end
    local s = P.safe(function() return v:ToString() end)
    if type(s) == "string" then return (s:gsub("^.*::", "")) end
    if n then return tostring(n) end
end
local diagN = 0
local function gerar(pid, p)                     -- frase montada dos efeitos ATUAIS da passiva (leitura em runtime)
    if not p.t then return nil end
    -- carga de asas/escudos: o valor fixo da passiva vira percentual da carga base (carga.lua): fixo/1000 x base
    if pid:match("^PWE_WingT%d+_Carry$") and p.v and p.v[1] and p.v[1] > 0 then
        return P.TF("Max carry weight +%s%% of base carry", num(p.v[1] / 10))
    end
    local partes = {}
    for i = 1, 4 do
        local nm = enumNome(p.t[i], ENUM_EF)
        if P.DEBUG and diagN < 4 and nm then diagN = diagN + 1; P.log('item_texto: diag ' .. pid .. ' ef=' .. tostring(nm) .. ' tpl=' .. tostring(DESC_EFEITO.tipos[nm])) end
        local tpl = nm and DESC_EFEITO.tipos[nm]
        if tpl and nm ~= "no" then
            local v = p.v[i] or 0
            local pre = P.T(DESC_EFEITO.pre[enumNome(p.a[i], ENUM_AL) or ""] or "")
            partes[#partes + 1] = pre .. (P.T(tpl):gsub("{([%+%-]?)v}", function(sg)
                if sg == "+" then return (v >= 0 and "+" or "-") .. num(math.abs(v)) end
                if sg == "-" then return (v >= 0 and "-" or "+") .. num(math.abs(v)) end
                return num(v)
            end))
        end
    end
    if #partes == 0 then return nil end
    return table.concat(partes, "; ")
end

local function linhaDe(pid)
    local p = passivas[pid]
    if not p then return nil end
    local g = gerar(pid, p)
    if g then return g end
    local t = descs[p.desc]
    if not t then return nil end
    t = t:gsub("{EffectValue(%d)}", function(i) return num(p.v[tonumber(i)]) end)
    t = t:gsub("[\r\n]+", "  ")
    if t:find("<", 1, true) then return nil end
    return t
end

-- fase 4: anexa ao texto do item (tabela principal e a _Common). A varredura so coleta o trabalho; as gravacoes de FText
-- sao feitas depois, em fatias proprias (nao mexe nas linhas enquanto o ForEachRow percorre a tabela).
local function fase4Fatia(st, orcMs)
    if not st.fase then
        st.porChave = {}
        for id, it in pairs(itens) do
            local partes = {}
            for _, pid in ipairs(it.lista) do
                local l = linhaDe(pid)
                if l then partes[#partes + 1] = "- " .. l end
            end
            if #partes > 0 then st.porChave[it.chave] = table.concat(partes, "\r\n") end
        end
        local semL, semN = {}, 0
        for id, it in pairs(itens) do
            if not st.porChave[it.chave] then
                semN = semN + 1
                if #semL < 8 then
                    local pid = it.lista[1]
                    local p = passivas[pid]
                    local d = "nil"
                    if p == false then d = "passiva nao achada na tabela"
                    elseif p then d = "t1=" .. tostring(p.t and p.t[1]) .. " nome=" .. tostring(p.t and enumNome(p.t[1], ENUM_EF)) .. " v1=" .. tostring(p.v[1]) end
                    semL[#semL + 1] = id .. "[" .. tostring(pid) .. " " .. d .. "]"
                end
            end
        end
        if P.DEBUG then P.log("item_texto: itens sem frase " .. semN .. ": " .. table.concat(semL, " ; ")) end
        st.marca = P.T(MARCA)
        local ja = false
        for _, m in ipairs(MARCAS) do if m == st.marca then ja = true end end
        if not ja then MARCAS[#MARCAS + 1] = st.marca end
        st.tabs = { "itemTxt", "itemTxtC" }
        st.ti, st.i, st.n, st.falhas, st.amostra, st.feitos, st.vistos, st.achouTabela, st.linhasTab, st.work = 1, 0, 0, 0, nil, {}, {}, false, {}, {}
        st.fase, st.gravando = true, false
    end
    if not st.gravando then
        -- varredura (somente leitura)
        while st.ti <= #st.tabs do
            local nomeTab = st.tabs[st.ti]
            if not st.rows then
                local dt = tabela(nomeTab)
                if dt then st.achouTabela = true; st.rows = coletar(dt); st.i = 0 end
            end
            if st.rows then
                local i, t0 = st.i, os.clock()
                while i < #st.rows do
                    if (os.clock() - t0) * 1000 > orcMs then st.i = i; st.linhasTab[nomeTab] = (st.linhasTab[nomeTab] or 0) + i; return false end
                    i = i + 1
                    local nm, row = st.rows[i][1], st.rows[i][2]
                    local k = nomeLinha(nm)
                    local extra = type(k) == "string" and st.porChave[k]
                    if extra and not st.feitos[k] and not st.vistos[k] then
                        local campo, base = texto(row)
                        if campo then
                            local pos
                            for _, m in ipairs(MARCAS) do pos = base:find(m, 1, true); if pos then break end end
                            local limpo = pos and (base:sub(1, pos - 1):gsub("[\r\n]+$", "")) or base
                            local novo = limpo .. "\r\n\r\n" .. st.marca .. "\r\n" .. extra
                            if novo == base then st.feitos[k] = true                  -- ja esta (mesmo idioma)
                            else st.vistos[k] = true; st.work[#st.work + 1] = { row = row, campo = campo, novo = novo, k = k } end
                        end
                    end
                end
                st.linhasTab[nomeTab] = (st.linhasTab[nomeTab] or 0) + #st.rows
                st.rows = nil; st.i = 0
            end
            st.ti = st.ti + 1
        end
        st.gravando = true; st.wi = 0
    end
    -- gravacoes (cada uma com conferencia de amostra em amostra: ToString e caro)
    local t0 = os.clock()
    while st.wi < #st.work do
        if (os.clock() - t0) * 1000 > orcMs then return false end
        st.wi = st.wi + 1
        local it = st.work[st.wi]
        local ok = pcall(function() it.row[it.campo] = FText(it.novo) end)
        local bom = ok
        if ok and (st.wi <= 3 or st.wi % 25 == 0) then
            local _, lido = texto(it.row)
            bom = (lido == it.novo)
        end
        if bom then st.n = st.n + 1; st.feitos[it.k] = true; st.amostra = st.amostra or (it.k .. ": " .. it.novo) else st.falhas = st.falhas + 1 end
    end
    st.work = nil
    for _, nomeTab in ipairs(st.tabs) do
        if st.achouTabela and not st.linhasTab[nomeTab] then P.log("item_texto: tabela " .. nomeTab .. " nao encontrada") end
    end
    for _, nomeTab in ipairs(st.tabs) do
        if st.linhasTab[nomeTab] then P.log(string.format("item_texto: tabela %s com %d linhas", nomeTab, st.linhasTab[nomeTab])) end
    end
    local faltam, nf = {}, 0
    for k in pairs(st.porChave) do
        if not st.feitos[k] then nf = nf + 1; if #faltam < 80 then faltam[#faltam + 1] = k end end
    end
    P.log(string.format("item_texto: descricoes de passivas anexadas em %d itens (falhas %d, sem linha de texto %d)", st.n, st.falhas, nf))
    if #faltam > 0 then P.log("item_texto: sem linha de texto: " .. table.concat(faltam, ", ")) end
    for _, tid in ipairs(P.DEBUG and { "Sword_5", "Spear_Meteor", "StealArmorCold", "LaserMiningTool", "CopperHelmet_5", "PlasticHelmet_5", "StealArmorCold_5", "CompoundBow_5" } or {}) do
        local it = itens[tid]
        if not it then P.log("item_texto: diag " .. tid .. " fora da lista de itens com passiva")
        else
            local l = {}
            for _, pid in ipairs(it.lista) do l[#l + 1] = pid .. "=" .. tostring(linhaDe(pid)) end
            P.log("item_texto: diag " .. tid .. " chave=" .. it.chave .. " feito=" .. tostring(st.feitos[it.chave]) .. " :: " .. table.concat(l, " | "))
        end
    end
    if st.amostra then P.log("item_texto: amostra " .. st.amostra:gsub("[\r\n]+", " | "):sub(1, 300)) end
    if st.achouTabela and (st.n > 0 or nf == 0) then return true end
    return "erro"
end

local tentativas, esperas, rodando = 0, 0, false
local ciclo
local function rodarFase(nome, fn, aoFim, aoErro)
    return P.fatiar("item_texto_" .. nome, fn, { orcMs = 6, gapMs = 110, delayMs = 600, fim = aoFim,
        erro = function() if aoErro then aoErro() elseif tentativas < 4 then ExecuteWithDelay(30000, function() ciclo() end) end end })
end
local function fase4avulsa()
    P.fatiar("item_texto_fase4", fase4Fatia, { orcMs = 6, gapMs = 110, delayMs = 0 })
end
ciclo = function()
    if feito or P.cfg.itemTexto == false or rodando then return end
    -- espera o idioma do jogo assentar (o texto base lido da tabela e o idioma que o jogo esta mostrando); no maximo ~2 min
    if P.i18n and P.i18n.assentado and not P.i18n.assentado() and esperas < 24 then esperas = esperas + 1; ExecuteWithDelay(5000, function() ciclo() end); return end
    tentativas = tentativas + 1
    rodando = true
    local fases = { { "fase1", fase1Fatia }, { "fase2", fase2Fatia }, { "fase3", fase3Fatia }, { "fase4", fase4Fatia } }
    local i = 1
    local function proxima()
        if i > #fases then
            rodando = false
            feito = true
            ExecuteWithDelay(60000, fase4avulsa)
            ExecuteWithDelay(240000, fase4avulsa)
            return
        end
        local f = fases[i]; i = i + 1
        if not rodarFase(f[1], f[2], proxima, function() rodando = false; if tentativas < 4 then ExecuteWithDelay(30000, function() ciclo() end) end end) then
            rodando = false
        end
    end
    proxima()
end
ExecuteWithDelay(35000, function() ciclo() end)
-- idioma mudou depois de gravado: refaz as descricoes (o texto base continua o que ja estava na tabela)
if P.i18n and P.i18n.aoMudar then
    P.i18n.aoMudar[#P.i18n.aoMudar + 1] = function()
        if feito then ExecuteWithDelay(1500, fase4avulsa) end
    end
end
P.log("item_texto: ligado")
