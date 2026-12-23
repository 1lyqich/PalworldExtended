-- Descricao dos drops de fazenda (Ranching) na descricao da habilidade de parceiro (DT_PalFirstActivatedInfoText).
-- O texto original de cada pal nao esta no projeto, entao o launcher so manda o trecho novo (dados_ranch.lua) e aqui ele
-- e ANEXADO ao texto original, lido do proprio jogo. God: a linha PAL_FIRST_SPAWN_DESC_<pal>_God e criada pelo
-- launcher (texto provisorio) e aqui vira o original do pal + o trecho do God.
-- Roda em FATIAS (P.fatiar): a varredura da tabela + as ~550 gravacoes de FText levavam ~4 s de uma vez so na thread do jogo.
local P = PWE
local ok, D = pcall(require, "dados_ranch")
if not ok or type(D) ~= "table" then return end
local CAMPOS = { "TextData", "Text", "Message" }
local MARCA = "\r\n\r\nRANCH"     -- o bloco anexado comeca assim em qualquer idioma ("RANCH:" / "RANCHO:"); serve para achar e refazer
local function limpar(base)             -- texto original do pal, sem o bloco de rancho que o mod ja tenha anexado
    local i = base:find(MARCA, 1, true)
    return i and base:sub(1, i - 1) or base
end

local function achar()
    local dt = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Text/DT_PalFirstActivatedInfoText.DT_PalFirstActivatedInfoText") end)
    if P.valid(dt) then return dt end
    pcall(function()
        for _, t in ipairs(FindAllOf("DataTable") or {}) do
            if P.safe(function() return t:GetFName():ToString() end) == "DT_PalFirstActivatedInfoText" then dt = t; break end
        end
    end)
    return P.valid(dt) and dt or nil
end

local function ler(row)
    for _, c in ipairs(CAMPOS) do
        local ok1, v = pcall(function() return row[c]:ToString() end)
        if ok1 and type(v) == "string" then return c, v end
    end
end

local function aplicarFatia(st, orcMs)
    if P.carregando then return false end
    if st.gen~=P.geracao then
        for key in pairs(st) do st[key]=nil end
        st.gen=P.geracao
    end
    if not st.fase then
        local dt = achar()
        if not dt then P.log("ranch_texto: DT_PalFirstActivatedInfoText nao encontrada"); return "erro" end
        st.dt, st.fase, st.pos = dt, "scan", 0
        st.originais, st.linhas, st.campo = {}, {}, nil
    end
    if st.fase == "scan" then
        local parou, idx, t0 = false, 0, os.clock()
        pcall(function()
            st.dt:ForEachRow(function(nome, row)
                idx = idx + 1
                if idx <= st.pos or parou then return end
                if (os.clock() - t0) * 1000 > orcMs then parou = true; return end
                st.pos = idx
                local s = type(nome) == "string" and nome or P.safe(function() return nome:ToString() end)
                if type(s) ~= "string" or not s:find("^PAL_FIRST_SPAWN_DESC_") then return end
                local c, v = ler(row)
                if c then st.campo = c; st.originais[s] = v; st.linhas[s] = row end
            end)
        end)
        if parou then return false end
        if not st.campo then P.log("ranch_texto: nao achei o campo de texto das linhas (campos tentados: " .. table.concat(CAMPOS, ",") .. ")"); return "erro" end
        -- monta a lista de gravacoes (God primeiro: precisa do original do pal ANTES de ele receber o trecho comum)
        st.work = {}
        st.nNormal, st.nGod, st.falhas, st.amostra = 0, 0, 0, nil
        st.fase = "god"
        return false
    end
    if st.fase=="god" or st.fase=="normal" then
        local god=st.fase=="god"
        local entries=D[st.fase] or {}
        local start=os.clock()
        for n=1,16 do
            local pid,extra=next(entries,st.prev)
            st.prev=pid
            if pid==nil then
                st.fase,st.wi=god and "normal" or "write",0
                return false
            end
            local key="PAL_FIRST_SPAWN_DESC_"..pid
            local base=st.originais[key]
            if god then key=key.."_God" end
            if base and st.linhas[key] then
                local novo=limpar(base)..P.T(extra)
                if st.originais[key]~=novo then
                    st.work[#st.work+1]={chave=key,novo=novo,god=god}
                elseif god then st.nGod=st.nGod+1
                else st.nNormal=st.nNormal+1 end
            end
            if (os.clock()-start)*1000>=orcMs then return false end
        end
        return false
    end
    -- gravacao fatiada: a releitura de conferencia (ToString caro) e feita so nas primeiras e de amostra em amostra
    local t0 = os.clock()
    while st.wi < #st.work do
        if (os.clock() - t0) * 1000 > orcMs then return false end
        st.wi = st.wi + 1
        local it = st.work[st.wi]
        local row = st.linhas[it.chave]
        local ok1 = pcall(function() row[st.campo] = FText(it.novo) end)
        local bom = ok1
        if ok1 and (st.wi <= 3 or st.wi % 25 == 0) then
            local _, lido = ler(row)
            bom = (lido == it.novo)
        end
        if bom then
            if it.god then st.nGod = st.nGod + 1; st.amostra = st.amostra or it.novo else st.nNormal = st.nNormal + 1 end
        else st.falhas = st.falhas + 1 end
    end
    P.log(string.format("ranch_texto: campo %s; descricoes com drops de fazenda: %d pals, %d Gods; falhas ao gravar: %d", st.campo, st.nNormal, st.nGod, st.falhas))
    if st.amostra then P.log("ranch_texto: amostra God: " .. st.amostra:gsub("[\r\n]+", " | "):sub(1, 300)) end
    if (st.nNormal + st.nGod) > 0 then return true end
    return "erro"
end

local tentativas, esperas, aplicado, rodando = 0, 0, false, false
local ciclo
local function disparar(fim)
    return P.fatiar("ranch_texto", aplicarFatia, { orcMs = 4, gapMs = 65, delayMs = 400,
        fim = fim,
        erro = function() rodando = false; if tentativas < 4 then ExecuteWithDelay(30000, function() ciclo() end) end end })
end
ciclo = function()
    -- espera o idioma do jogo assentar (o texto base e lido da tabela de textos do jogo); no maximo ~2 min
    if P.i18n and P.i18n.assentado and not P.i18n.assentado() and esperas < 24 then esperas = esperas + 1; ExecuteWithDelay(5000, function() ciclo() end); return end
    if rodando then return end
    rodando = true
    tentativas = tentativas + 1
    if not disparar(function()
        rodando = false
        aplicado = true
    end) then rodando = false end
end
ExecuteWithDelay(25000, function() ciclo() end)
-- idioma mudou depois de gravado: refaz o trecho de rancho no novo idioma
if P.i18n and P.i18n.aoMudar then
    P.i18n.aoMudar[#P.i18n.aoMudar + 1] = function()
        if aplicado then ExecuteWithDelay(1500, function() disparar(nil) end) end
    end
end
P.log("ranch_texto: ligado")
