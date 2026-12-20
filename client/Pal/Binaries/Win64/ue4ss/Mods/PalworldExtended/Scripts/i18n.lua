-- i18n.lua - sistema de IDIOMAS do Palworld Extended. Idiomas fornecidos: pt-BR, es, de, fr, ko, ja, ru, zh-Hans, zh-Hant (Scripts/idiomas/<codigo>.lua); os demais caem no ingles.
-- Texto na tela passa por P.T(texto_em_ingles); sem arquivo de idioma carregado, P.T devolve o proprio texto (custo zero, comportamento identico).
--   Arquivo de idioma: Scripts/idiomas/<codigo>.lua  ->  return { ["@nome"] = "Portugues (Brasil)", ["Quick use"] = "Uso rapido", ... }
--   Codigo: o do jogo/PalSchema (pt-BR, es, fr, de, ja, ko, zh-Hans, zh-Hant, ru, ...). Procura "pt-BR" e, se nao houver, "pt".
--   Escolha: P.cfg.idioma = "auto" (padrao: idioma do jogo) ou um codigo; P.i18n.definir("pt-BR") em tempo de execucao.
--   Textos com formato (%d %s %.1f): a chave e o texto com os marcadores; a traducao mantem os marcadores na mesma ordem
--   (ou usa {1} {2} para reordenar). P.T casa o texto JA formatado ("Dead Pals found: 3") com o modelo da chave.
--   Texto montado por concatenacao ("a" .. x .. "b") nao casa: usar P.TF("Modelo %s", x) no ponto de uso (veja docs/I18N_SISTEMA.md).
--   Diagnostico: P.cfg.i18nLog = true grava em PWE_i18n_faltando.txt os textos que chegaram em P.T sem traducao.
local P = PWE
local I = {}
P.i18n = I
I.codigo = "en"; I.tabela = nil; I.modelos = nil; I.memo = {}; I.nmemo = 0; I.faltando = {}; I.nome = "English"

local function seguro(f, ...) local ok, a = pcall(f, ...); if ok then return a end end

-- "Dead Pals found: %d" -> padrao Lua "^Dead Pals found: (%-?%d+)$" + lista de especificadores
local function compilar(chave)
    local specs, pat, i, n, lit = {}, {"^"}, 1, #chave, 0
    while i <= n do
        local c = chave:sub(i, i)
        if c == "%" then
            local spec = chave:match("^%%[%-%+ 0#]*%d*%.?%d*[sdifgxXc]", i)
            if spec then
                local t = spec:sub(-1); specs[#specs + 1] = spec
                pat[#pat + 1] = (t == "s" or t == "c") and "(.-)" or ((t == "d" or t == "i" or t == "x" or t == "X") and "([%-%+]?%d+)" or "([%-%+]?[%d%.]+)")
                i = i + #spec
            elseif chave:sub(i + 1, i + 1) == "%" then pat[#pat + 1] = "%%"; i = i + 2; lit = lit + 1
            else pat[#pat + 1] = "%%"; i = i + 1; lit = lit + 1 end
        elseif c:match("[%^%$%(%)%.%[%]%*%+%-%?]") then pat[#pat + 1] = "%" .. c; i = i + 1; lit = lit + 1
        else pat[#pat + 1] = c; i = i + 1; lit = lit + 1 end
    end
    pat[#pat + 1] = "$"
    return table.concat(pat), specs, lit
end

-- traducao -> funcao(capturas) que monta o texto (marcadores na ordem, ou {1} {2} posicionais)
local function montador(trad, specs)
    -- varre a traducao: "%%" vira "%" literal, "%d/%s/..." vira {k}; qualquer outro "%" fica como esta
    -- (um gsub direto confundiria "%% de" com o especificador "% d")
    local k, i, n, partes = 0, 1, #trad, {}
    while i <= n do
        local c = trad:sub(i, i)
        if c == "%" then
            if trad:sub(i + 1, i + 1) == "%" then partes[#partes + 1] = "%"; i = i + 2
            else
                local spec = trad:match("^%%[%-%+ 0#]*%d*%.?%d*[sdifgxXc]", i)
                if spec then k = k + 1; if not spec:find("%.0s$") then partes[#partes + 1] = "{" .. k .. "}" end; i = i + #spec    -- "%.0s": consome o argumento sem escrevê-lo (plural de idiomas sem plural)
                else partes[#partes + 1] = "%"; i = i + 1 end
            end
        else partes[#partes + 1] = c; i = i + 1 end
    end
    local base = table.concat(partes)
    return function(caps) return (base:gsub("{(%d+)}", function(m) return caps[tonumber(m)] or "" end)) end
end

local function indexar(tab)
    local mod = {}
    for chave, trad in pairs(tab) do
        if type(chave) == "string" and type(trad) == "string" and trad ~= "" and chave:sub(1, 1) ~= "@" and chave:find("%%[%-%+ 0#]*%d*%.?%d*[sdifgxXc]") then
            local ok, pat, specs, lit = pcall(compilar, chave)
            if ok then mod[#mod + 1] = { pat = pat, mk = montador(trad, specs), lit = lit } end
        end
    end
    -- mais especificos primeiro: mais caracteres literais (um modelo generico como "%s: %s" nunca ganha de "Work: %s")
    table.sort(mod, function(a, b) if a.lit ~= b.lit then return a.lit > b.lit end return #a.pat > #b.pat end)
    return mod
end

-- idiomas oferecidos no seletor do F10 (codigo, nome proprio); acrescentar uma linha quando entrar um novo arquivo em idiomas/
I.IDIOMAS = { { "en", "English" }, { "pt-BR", "Português" }, { "es", "Español" }, { "de", "Deutsch" }, { "fr", "Français" },
              { "ru", "Русский" }, { "ja", "日本語" }, { "ko", "한국어" }, { "zh-Hans", "简体中文" }, { "zh-Hant", "繁體中文" } }
local ALIAS = { pt = "pt-BR", ["pt-PT"] = "pt-BR",     -- codigo sem regiao / regiao vizinha usa o arquivo mais proximo
                zh = "zh-Hans", ["zh-CN"] = "zh-Hans", ["zh-SG"] = "zh-Hans", ["zh-Hans-CN"] = "zh-Hans", ["zh-Hans-SG"] = "zh-Hans",
                ["zh-TW"] = "zh-Hant", ["zh-HK"] = "zh-Hant", ["zh-MO"] = "zh-Hant", ["zh-Hant-TW"] = "zh-Hant", ["zh-Hant-HK"] = "zh-Hant", ["zh-Hant-MO"] = "zh-Hant" }

function I.carregar(codigo)
    I.tabela, I.modelos, I.memo, I.nmemo = nil, nil, {}, 0
    I.codigo = codigo or "en"; I.pedido = I.codigo; I.nome = "English"; I.carregado = nil
    if I.codigo == "en" or I.codigo == "" then I.aviso(); return false end
    local tentativas, vistos = {}, {}
    local function add(c) if c and not vistos[c] then vistos[c] = true; tentativas[#tentativas + 1] = c end end
    local base = I.codigo:match("^(%a+)[%-_]")
    add(I.codigo); add(ALIAS[I.codigo])
    if not I.codigo:find("Hant") and not I.codigo:find("%-TW") and not I.codigo:find("%-HK") and not I.codigo:find("%-MO") then   -- chines tradicional nao usa o simplificado
        add(base); add(base and ALIAS[base])
    end
    for _, c in ipairs(tentativas) do
        local ok, tab = pcall(require, "idiomas." .. c)
        if ok and type(tab) == "table" then
            I.tabela = tab; I.modelos = indexar(tab); I.nome = tab["@nome"] or c; I.carregado = c
            local n = 0; for _ in pairs(tab) do n = n + 1 end
            P.log(string.format("i18n: idioma %s (%s) carregado: %d entradas, %d modelos com formato", c, I.nome, n, #I.modelos))
            I.aviso()
            return true
        end
    end
    P.log("i18n: sem arquivo de idioma para '" .. I.codigo .. "' (usando ingles)")
    I.aviso()
    return false
end

-- quem escreve texto dentro do jogo (descricoes de item, rancho...) se cadastra aqui para refazer o texto quando o idioma muda
I.aoMudar = {}
function I.aviso()
    for _, fn in ipairs(I.aoMudar) do
        local ok, e = pcall(fn)
        if not ok then P.log("i18n: ERRO em aoMudar: " .. tostring(e)) end
    end
end

-- ---- idioma do jogo -----------------------------------------------------------------------------------------------
-- A cultura do Unreal so e ajustada pelo jogo DEPOIS que o mod carrega; por isso a deteccao se repete (I.revisar, chamada
-- pelo relogio do main e ao abrir o F10) em vez de valer uma unica vez no carregamento.
local function textoUE(v)
    if type(v) == "string" then return v end
    if v == nil then return nil end
    local s = seguro(function() return v:ToString() end)
    if type(s) == "string" then return s end
    s = seguro(function() local g = v:get(); if type(g) == "string" then return g end; return g:ToString() end)
    if type(s) == "string" then return s end
end

local function normalizar(c)
    c = tostring(c):gsub("[@%.].*$", ""):gsub("_", "-")
    return c
end

-- (lingua, cultura, locale) como o Unreal informa; nil se a biblioteca nao esta disponivel
local function lerCultura()
    local lib = seguro(function()
        local l = StaticFindObject("/Script/Engine.Default__KismetInternationalizationLibrary")
        if l and l:IsValid() then return l end
    end)
    if not lib then return nil end
    local r = {}
    for campo, fn in pairs({ lang = "GetCurrentLanguage", cult = "GetCurrentCulture", loc = "GetCurrentLocale" }) do
        local v = textoUE(seguro(function() return lib[fn](lib) end))
        if type(v) == "string" and v ~= "" then r[campo] = v end
    end
    return r
end

-- Sonda: uma linha de texto oficial do jogo que muda de idioma para idioma. Responde "o que o jogo esta MOSTRANDO",
-- independente da API acima (que pode ainda nao estar ajustada, ou falhar). Valores: texto da linha -> codigo.
local SONDA = { tabela = "DT_BuildObjectCategoryText", linha = "CATEGORY_TYPE_A_Product", linha2 = "CATEGORY_TYPE_A_Storage",
                valores = { ["Production"] = "en", ["Produção"] = "pt-BR", ["Producción"] = "es", ["Produktion"] = "de", ["生产"] = "zh-Hans",
                            ["生產"] = "zh-Hant", ["Производство"] = "ru", ["生産"] = "ja", ["생산"] = "ko" },
                -- "Production" e igual em ingles e frances: a segunda linha desempata ("Storage" x "Stockage")
                valores2 = { ["Stockage"] = "fr" } }
I.sondaN = 0
local function lerSonda(linha)
    local dt = seguro(function()
        local o = StaticFindObject("/Game/Pal/DataTable/Text/" .. SONDA.tabela .. "." .. SONDA.tabela)
        if o and o:IsValid() then return o end
    end)
    if not dt then return nil end
    local achado
    seguro(function()
        dt:ForEachRow(function(nm, row)
            if achado then return end
            local k = type(nm) == "string" and nm or seguro(function() return nm:ToString() end)
            if k ~= linha then return end
            for _, campo in ipairs({ "TextData", "Text", "Message" }) do
                local v = textoUE(seguro(function() return row[campo] end))
                if type(v) == "string" then achado = v; return end
            end
        end)
    end)
    return achado
end

-- devolve (codigo pedido, descricao para o log)
function I.detectar(forcar)
    local c = P.cfg and P.cfg.idioma
    if type(c) == "string" and c ~= "" and c ~= "auto" then return c, "escolhido no menu: " .. c end
    if forcar then I.sondaN = 0 end
    local u = lerCultura()
    local base = u and (u.lang or u.cult or u.loc)
    local desc = u and string.format("language=%s culture=%s locale=%s", tostring(u.lang), tostring(u.cult), tostring(u.loc)) or "API de cultura indisponivel"
    local cod = base and normalizar(base) or "en"
    if cod:match("^en") and I.sondaN < 6 then            -- a API diz ingles (ou nao respondeu): confere no texto que o jogo mostra
        local s = lerSonda(SONDA.linha)
        local v = s and SONDA.valores[s]
        if v == "en" then                                  -- "Production": ingles ou frances
            local s2 = lerSonda(SONDA.linha2)
            if s2 and SONDA.valores2[s2] then v = SONDA.valores2[s2]; s = s .. "/" .. s2 end
        end
        desc = desc .. " | sonda=" .. tostring(s)
        if v and not v:match("^en") then cod = v; I.sondaN = 0
        elseif v then I.sondaN = I.sondaN + 1                 -- confirmado: o jogo mostra ingles
        else I.sondaN = I.sondaN + 2 end                       -- nao leu (tabela ainda nao carregada): poucas tentativas, StaticFindObject que falha custa caro
    end
    return cod, desc
end

-- compara o idioma atual do jogo com o carregado; recarrega se mudou. Registra no log cada mudanca da leitura.
function I.revisar(motivo, forcar)
    local cod, desc = I.detectar(forcar)
    I.leituras = (I.leituras or 0) + 1
    if desc ~= I.descAnterior then
        I.descAnterior = desc; I.mudouEm = P.t or 0
        P.log(string.format("i18n: leitura do idioma [%s, %.0fs]: %s -> %s", motivo or "?", P.t or 0, desc, cod))
    end
    if cod ~= I.pedido then I.carregar(cod); if P.ui and P.ui.montar and P.menu and P.menu.aberto then pcall(P.ui.montar) end end
    return cod
end

-- true quando a leitura do idioma ja se repetiu e esta estavel ha alguns segundos (quem grava texto no jogo espera por isto)
function I.assentado() return (I.leituras or 0) >= 3 and (P.t or 0) - (I.mudouEm or 0) >= 8 end

function I.definir(codigo)
    if P.cfg then P.cfg.idioma = codigo end
    I.revisar("selecao", true)
end

-- chamado pelo relogio (batidas de 0,25 s): a cada 5 s nos primeiros 10 min, depois a cada minuto
function P.i18nTick(batida)
    if batida % ((P.t or 0) < 600 and 20 or 240) == 0 then I.revisar("relogio") end
end

local function registrarFalta(s)
    if not (P.cfg and P.cfg.i18nLog) or I.faltando[s] or not s:find("%a%a") then return end
    I.faltando[s] = true
    seguro(function()
        local f = io.open((P.MODS or ".") .. "/PWE_i18n_faltando.txt", "a")
        if f then f:write(s:gsub("\n", "\\n"), "\n"); f:close() end
    end)
end

-- P.T(texto): traduz (exato; depois por modelo de formato); sem traducao devolve o proprio texto
function P.T(s)
    if not I.tabela or type(s) ~= "string" or s == "" then return s end
    local m = I.memo[s]; if m then return m end
    local t = I.tabela[s]
    if type(t) == "string" and t ~= "" then I.memo[s] = t; return t end
    if I.modelos and #I.modelos > 0 then
        for _, md in ipairs(I.modelos) do
            local caps = { s:match(md.pat) }
            if #caps > 0 then
                local okm, r = pcall(md.mk, caps)
                if okm and r then
                    if I.nmemo > 1500 then I.memo, I.nmemo = {}, 0 end   -- textos com numero mudam muito: memo limitada
                    I.memo[s] = r; I.nmemo = I.nmemo + 1; return r
                end
            end
        end
    end
    registrarFalta(s)
    return s
end

-- P.TF("Modelo %d de %s", a, b): traduz o MODELO e depois formata (use onde o texto e montado com string.format/concatenacao)
function P.TF(fmt, ...)
    local f = fmt
    if I.tabela then local t = I.tabela[fmt]; if type(t) == "string" and t ~= "" then f = t end end
    local ok, r = pcall(string.format, f, ...)
    if ok then return r end
    local ok2, r2 = pcall(string.format, fmt, ...)
    return ok2 and r2 or tostring(fmt)
end

-- carrega o idioma escolhido; depois do config (que e lido no main antes dos modulos)
local ok, e = pcall(I.revisar, "carga")
if not ok then P.log("i18n: ERRO ao carregar: " .. tostring(e)) end
return I
