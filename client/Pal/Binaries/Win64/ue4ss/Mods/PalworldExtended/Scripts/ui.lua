-- Janela do Palworld Extended (F10). Desenho proprio: retangulos e texto no HUD do jogo, com mouse.
-- A janela e montada como uma "lista de desenho" (retangulos, textos e areas clicaveis) em coordenadas
-- de projeto (1040 x 700). So e remontada quando algo muda; o desenho por frame so percorre a lista.
local P = PWE
do local okI, eI = pcall(require, "i18n"); if not okI and not P.i18nErroLogado then P.i18nErroLogado = true; P.log("i18n: ERRO ao carregar o modulo (ui): " .. tostring(eI)) end end
local function TT(s) local f = P.T; if f then local ok, r = pcall(f, s); if ok and r ~= nil then return r end end return s end
local U = {}
P.ui = U
U.W, U.H = 1040, 740      -- espaco de projeto do conteudo das abas (todos os modulos de aba desenham nestas coordenadas)
U.WW, U.WH = 1230, 740    -- tamanho real da janela: barra superior + menu lateral + painel de conteudo
U.DX, U.DY = 193, -46     -- deslocamento do projeto das abas para a janela (conteudo visivel em 217..1209 x 78..652)
U.WELL = { x = 202, y = 68, w = 1020, h = 600 }   -- painel do conteudo (fundo um pouco mais claro que a janela)
U.aba = 1                 -- 1 = Geral, 2 = Luz das passivas, 3 = Mundo e Cerco
U.grupo = 1               -- grupo ativo na aba da luz
U.filtro = 1              -- 1..7 (rank 5, 4, 3, 2, 1, negativas, marcadas)
U.pagina = 1
U.lista = {}              -- { tipo("r"/"rr"/"g"/"t"/"tc"), ... }
U.areas = {}              -- { x, y, w, h, acao, oculta, raio }

local NOMES_ABAS = { "General", "Light", "World & Siege", "Bases", "Minimap", "Palbox", "Evolution", "Mastery", "Wardrobe", "SurgeryTable", "PalBoxSearch", "Quests", "Achievements", "Awakening", "Rank", "Collector" }
U.NABAS = #NOMES_ABAS
local NOMES_GRUPO = { "Priority 1", "Priority 2", "Priority 3" }
local CORES_GRUPO = { "g1", "g2", "g3" }
local FILTROS = { "Rank 5", "Rank 4", "Rank 3", "Rank 2", "Rank 1", "Negative", "Marked" }
local POR_PAGINA = 27

-- ------------------------------------------------------------------ primitivas
-- O conteudo das abas e desenhado em coordenadas de projeto (1040 x 740); DXo/DYo levam tudo para o painel da janela.
-- O carcaca (moldura, barra lateral, rodape) e desenhado com DXo = DYo = 0.
local L, A
local DXo, DYo = 0, 0
local function r(cor, x, y, w, h) L[#L + 1] = { "r", cor, x + DXo, y + DYo, w, h } end
local function rr(cor, x, y, w, h, raio) L[#L + 1] = { "rr", cor, x + DXo, y + DYo, w, h, raio or 8 } end
-- degrade vertical: cor no topo -> corBase embaixo
local function g(corTopo, corBase, x, y, w, h, raio) L[#L + 1] = { "g", corTopo, x + DXo, y + DYo, w, h, raio or 8, corBase } end
-- maxw (opcional): largura maxima em unidades da janela; com idioma carregado, o hud encolhe o texto que nao couber
local function t(cor, x, y, esc, txt, maxw) L[#L + 1] = { "t", cor, x + DXo, y + DYo, esc, TT(txt), maxw } end
local function area(x, y, w, h, acao, raio) A[#A + 1] = { x + DXo, y + DYo, w, h, acao, nil, raio } end
-- cartao/controle: borda de 1 px + preenchimento arredondado
local function caixa(x, y, w, h, fundo, borda, raio)
    raio = raio or 10
    if borda then
        rr(borda, x, y, w, h, raio)
        rr(fundo, x + 1, y + 1, w - 2, h - 2, math.max(1, raio - 1))
    else
        rr(fundo, x, y, w, h, raio)
    end
end
local function botao(x, y, w, h, rotulo, ativo, acao, corAtiva)
    local raio = math.min(9, h / 2)
    if ativo then
        if corAtiva then
            rr(corAtiva, x, y, w, h, raio)
            rr("ouroClaro", x + 1, y + 1, w - 2, h - 2, math.max(1, raio - 1))
            rr(corAtiva, x + 2, y + 2, w - 4, h - 4, math.max(1, raio - 2))
        else
            rr("bordaOn", x, y, w, h, raio)
            g("ouro", "botaoOn2", x + 1, y + 1, w - 2, h - 2, math.max(1, raio - 1))
        end
        t("textoEscuro", x + 12, y + (h - 22) / 2, 0.95, rotulo, w - 16)
    else
        caixa(x, y, w, h, "botao", "borda", raio)
        t("texto", x + 12, y + (h - 22) / 2, 0.95, rotulo, w - 16)
    end
    if acao then area(x, y, w, h, acao, raio) end
end
-- interruptor moderno: trilho em pilula + botao deslizante + rotulo ON/OFF
local function pilula(x, y, w, h, ligado, acao)
    local th = math.min(26, h - 8)
    local tw = th * 2
    local ty = y + (h - th) / 2
    if ligado then g("verde", "ouro", x, ty, tw, th, th / 2)
    else
        rr("trilho", x, ty, tw, th, th / 2)
        rr("borda", x, ty, tw, th, th / 2)
        rr("trilho", x + 1, ty + 1, tw - 2, th - 2, th / 2 - 1)
    end
    local kd = th - 6
    local kx = ligado and (x + tw - kd - 3) or (x + 3)
    rr(ligado and "branco" or "textoSuave", kx, ty + 3, kd, kd, kd / 2)
    t(ligado and "verde" or "textoSuave", x + tw + 12, y + (h - 22) / 2, 0.9, ligado and "ON" or "OFF")
    area(x, y, w, h, acao, 10)
end

-- ------------------------------------------------------------------ carcaça: janela, barra superior e menu lateral
-- Texto centralizado na horizontal (o hud.lua mede o texto): { "tc", cor, centroX, y, escala, texto, fonte, alturaAlvo }
local function tc(cor, cx, y, esc, txt, fonte, alvo) L[#L + 1] = { "tc", cor, cx + DXo, y + DYo, esc, TT(txt), fonte, alvo } end
local TITULO_ALTURA = 30     -- altura do titulo em unidades da janela (a fonte do titulo se ajusta a isto)
local function moldura(titulo, sub)
    local W, H = U.WW, U.WH
    -- halo suave + janela arredondada com borda fina
    rr("halo", -9, -9, W + 18, H + 18, 26)
    rr("halo2", -4, -4, W + 8, H + 8, 22)
    rr("bordaJanela", 0, 0, W, H, 18)
    rr("fundo", 1, 1, W - 2, H - 2, 17)
    -- marca (quadrado em degrade com a letra) + nome do mod + titulo da pagina
    g("ouro", "ouro2", 22, 14, 34, 34, 10)
    t("textoEscuro", 33, 20, 1.1, "P")
    t("info", 68, 11, 0.62, "PALWORLD EXTENDED")
    t("texto", 68, 25, 1.1, titulo or "PALWORLD EXTENDED", 620)
    -- chip com a versao (ou subtitulo) e botao de fechar
    if sub and sub ~= "" then
        rr("borda", W - 250, 16, 168, 30, 15)
        rr("chip", W - 249, 17, 166, 28, 14)
        t("info", W - 236, 22, 0.78, sub, 142)
    end
    rr("borda", W - 66, 15, 34, 32, 9)
    rr("botao", W - 65, 16, 32, 30, 8)
    tc("texto", W - 49, 21, 0.95, "X")
    area(W - 66, 15, 34, 32, function() U.fechar() end, 9)
    -- linha divisoria da barra superior
    r("borda", 0, 60, W, 1)
end

-- menu lateral: itens agrupados, item ativo em pilula ciano->azul
local GRUPOS_MENU = {
    { "CORE", 1, 6, "ouro" },
    { "PROGRESSION", 7, 12, "g1" },
    { "TOOLS", 13, 16, "g2" },
}
local function barraLateral()
    local x, y, w, h = 12, 68, 176, 600
    caixa(x, y, w, h, "lateral", "borda", 14)
    local cy = y + 12
    for _, gr in ipairs(GRUPOS_MENU) do
        t("rank", x + 14, cy, 0.66, gr[1], w - 28)
        cy = cy + 20
        for i = gr[2], gr[3] do
            local ativa = (U.aba == i)
            local ix, iw, ih = x + 8, w - 16, 28
            if ativa then
                g("ouro", "botaoOn2", ix, cy, iw, ih, 9)
                rr("textoEscuro", ix + 10, cy + 10, 8, 8, 3)
            else
                rr(gr[4], ix + 10, cy + 10, 8, 8, 3)
            end
            t(ativa and "textoEscuro" or "textoSuave", ix + 26, cy + 4, 0.82, NOMES_ABAS[i], iw - 34)
            area(ix, cy, iw, ih, function()
                if U.aba ~= i then U.rolar[i] = 0 end                  -- aba nova sempre abre no topo
                U.aba = i
                if P.bases then P.bases.digitando = nil end
            end, 9)
            cy = cy + ih + 2
        end
        cy = cy + 8
    end
end

-- ------------------------------------------------------------------ catalogo de passivas (montado uma vez)
local catalogo = nil
local function montarCatalogo()
    catalogo = {}
    local leg = P.D.legado or {}
    local divs = {}
    for _, d in ipairs(P.D.divinas or {}) do divs[d] = true end
    local sups = {}
    for _, d in ipairs(P.D.sup or {}) do sups[d] = true end
    for id, rk in pairs(P.D.rank or {}) do
        local esconder = leg[id] ~= nil or id:find("_G%d$") ~= nil or (id:find("^PX_Divine_") and id ~= "PX_Divine_1")
        if not esconder then
            catalogo[#catalogo + 1] = { id = id, rank = rk, nome = P.nomeDe(id), fam = (P.D.fam or {})[id] or "~", div = divs[id] and 1 or (sups[id] and 0.5 or 0) }
        end
    end
    table.sort(catalogo, function(a, b)           -- por linha: Tier 1 ... Tier 5, depois a Divine da linha
        if a.fam ~= b.fam then return a.fam:lower() < b.fam:lower() end
        if a.div ~= b.div then return a.div < b.div end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.nome:lower() < b.nome:lower()
    end)
end

local function filtrados()
    if not catalogo then montarCatalogo() end
    local out, f = {}, U.filtro
    local comHab, semHab = 0, 0
    for _, c in ipairs(catalogo) do
        local ok
        if f <= 4 then ok = (c.rank == 6 - f) or (f == 1 and c.rank >= 5)
        elseif f == 5 then ok = c.rank == 1 or c.rank == 0
        elseif f == 6 then ok = c.rank < 0
        else ok = P.cfg.luzGrupos[c.id] ~= nil end
        if ok and P.passivaTem and P.busca and next(P.busca.habLuz) then
            if P.passivaTem(c.id, P.busca.habLuz) then comHab = comHab + 1 else ok = false; semHab = semHab + 1 end
        end
        if ok then out[#out + 1] = c end
    end
    if P.busca and P.passivaPontos and next(P.busca.habLuz) then      -- quem tem mais habilidades marcadas vem primeiro
        local pts, sc, max = {}, {}, {}
        for i, c in ipairs(out) do
            pts[c] = P.passivaPontos(c.id, P.busca.habLuz); c.ordem = i
            for tp in pairs(P.busca.habLuz) do
                local v = P.passivaValor(tp, c.id)
                if v > (max[tp] or 0) then max[tp] = v end
            end
        end
        for _, c in ipairs(out) do           -- valor de cada habilidade marcada, relativo ao maior da lista
            local s = 0
            for tp in pairs(P.busca.habLuz) do
                local v = P.passivaValor(tp, c.id)
                if v > 0 and (max[tp] or 0) > 0 then s = s + v / max[tp] end
            end
            sc[c] = s
        end
        table.sort(out, function(a, b)
            if pts[a] ~= pts[b] then return pts[a] > pts[b] end              -- mais habilidades marcadas primeiro
            if sc[a] ~= sc[b] then return sc[a] > sc[b] end                  -- depois os valores mais altos
            return a.ordem < b.ordem
        end)
    end
    if P.busca and next(P.busca.habLuz) then
        local k = tostring(f) .. ":" .. comHab .. ":" .. semHab
        if k ~= U.luzLog then U.luzLog = k; P.log(string.format("luz: filtro de habilidade, rank=%d -> %d passivas com, %d sem (catalogo %d)", f, comHab, semHab, #catalogo)) end
    end
    return out
end

-- ------------------------------------------------------------------ abas
local function abaGeral()
    local y0, passo = 128, 54
    local function linha(i, rotulo, maxw)
        local y = y0 + (i - 1) * passo
        caixa(24, y - 6, U.W - 48, passo - 8, "cartao", "borda", 12)
        g("ouro", "ouro2", 25, y - 1, 3, passo - 18, 1.5)
        t("texto", 40, y + 7, 1.0, rotulo, maxw or 486)
        return y
    end
    local y = linha(1, "Quick use of elixirs and level gems")
    for i, q in ipairs({ 0, 10, 100 }) do
        botao(540 + (i - 1) * 150, y, 140, 38, q == 0 and "Off" or ("x" .. q), P.cfg.elixir == q,
            function() P.cfg.elixir = q end)
    end
    y = linha(2, "Window size")
    botao(800, y, 216, 38, P.cfg.controle == false and "Controller: OFF" or "Controller: ON", P.cfg.controle ~= false,
        function() P.cfg.controle = (P.cfg.controle == false) end)
    botao(540, y, 50, 38, " -", false, function() P.cfg.escala = math.max(0.8, math.floor((P.cfg.escala - 0.1) * 10 + 0.5) / 10) end)
    t("titulo", 606, y + 8, 1.05, string.format("x%.1f", P.cfg.escala))
    botao(680, y, 50, 38, " +", false, function() P.cfg.escala = math.min(2.4, math.floor((P.cfg.escala + 0.1) * 10 + 0.5) / 10) end)
    y = linha(3, "Passive light height")
    for i = 1, 5 do
        botao(540 + (i - 1) * 80, y, 70, 38, tostring(i), (P.cfg.luzTam or 3) == i, function() P.cfg.luzTam = i; P.luzMudou() end)
    end
    y = linha(4, "Seer's Eye (helmet): IVs and passives on aim")
    pilula(540, y, 180, 38, P.cfg.olho ~= false, function() P.cfg.olho = not (P.cfg.olho ~= false) end)
    local al = P.olho and P.olho.alcance or 0
    t(al > 0 and "aviso" or "textoSuave", 740, y + 8, 0.95, al > 0 and string.format("helmet equipped: %d m", al) or "no Seer's Eye helmet")
    y = linha(5, P.dif and P.dif.pendente and "Difficulty (RESTART the game)" or "Difficulty (applies on restart)", 386)
    if P.dif and P.difNiveis then
        local ops = P.dif.semLauncher and {} or { "personalizado" }
        for _, nv in ipairs(P.difNiveis()) do ops[#ops + 1] = nv end
        local curto = { personalizado = "Launcher", muito_facil = "V. Easy", facil = "Easy", normal = "Normal", dificil = "Hard", muito_dificil = "V. Hard" }
        for i, nv in ipairs(ops) do
            botao(440 + (i - 1) * 96, y, 92, 38, curto[nv] or nv, P.dif.atual == nv, function() P.difAplicar(nv) end)
        end
    else
        t("textoSuave", 440, y + 8, 0.95, "generate again in the launcher to choose here")
    end
    y = linha(6, "Statue of Power: step / link", 386)
    for i, q in ipairs({ 1, 10, 100, 200 }) do
        botao(440 + (i - 1) * 74, y, 68, 38, q == 200 and "Max" or ("x" .. q), (P.cfg.almaPasso or 1) == q, function() P.cfg.almaPasso = q end)
    end
    local ligas = { { "off", "Single" }, { "combat", "Combat" }, { "all", "All 4" } }
    for i, o in ipairs(ligas) do
        botao(746 + (i - 1) * 92, y, 86, 38, o[2], (P.cfg.almaLiga or "off") == o[1], function() P.cfg.almaLiga = o[1] end)
    end
    y = linha(7, "Mouse cursor (pick Game if the Mod one looks wrong)")
    botao(540, y, 150, 38, "Mod cursor", P.cfg.cursor ~= "jogo", function() P.cfg.cursor = "mod"; U.cursorAplicar() end)
    botao(700, y, 150, 38, "Game cursor", P.cfg.cursor == "jogo", function() P.cfg.cursor = "jogo"; U.cursorAplicar() end)
    t("textoSuave", 862, y + 8, 0.8, "Mod = smart cursor")
    y = linha(8, "Status points: + / - buttons add in bulk (Ctrl+Shift+P)")
    for i, q in ipairs({ 0, 10, 100 }) do
        botao(540 + (i - 1) * 150, y, 140, 38, q == 0 and "Off" or ("x" .. q), (tonumber(P.cfg.pontosLote) or 0) == q,
            function() P.cfg.pontosLote = q end)
    end
    -- idioma: Auto = o do jogo (re-lido a cada poucos segundos); ou um idioma fixo. Nomes proprios nao passam pela traducao.
    local I = P.i18n
    if I and I.IDIOMAS then
        y = linha(9, P.TF("Language (in use: %s)", I.carregado or "en"), 306)
        local escolhido = (type(P.cfg.idioma) == "string" and P.cfg.idioma ~= "") and P.cfg.idioma or "auto"
        local X0 = 360                                                   -- os botoes comecam depois do rotulo (que muda de tamanho com o idioma)
        local x = X0
        local function opcao(cod, nome, w)
            if x + w > U.W - 28 then y = linha(10, ""); x = X0 end        -- nao cabe mais na linha: segue na proxima
            botao(x, y, w, 38, nome, escolhido == cod, function() P.cfg.idioma = cod; if P.salvarCfg then pcall(P.salvarCfg) end; I.revisar("selecao", true) end)
            x = x + w + 8
        end
        local LARG = { auto = 72, en = 92, ["pt-BR"] = 118, es = 98, de = 98, fr = 100, ru = 104, ja = 96, ko = 96, ["zh-Hans"] = 112, ["zh-Hant"] = 112 }
        opcao("auto", "Auto", LARG.auto)
        for _, o in ipairs(I.IDIOMAS) do opcao(o[1], o[2], LARG[o[1]] or 120) end
    end
end

local function abaLuz()
    if P.buscaMenu and P.buscaMenu({ t = t, botao = botao, caixa = caixa, U = U }) then return end
    -- linha 1: luz geral e Mimog (cartao)
    caixa(24, 118, U.W - 48, 50, "cartao", "borda", 12)
    g("ouro", "ouro2", 25, 123, 3, 40, 1.5)
    t("texto", 40, 132, 1.0, "Light")
    pilula(112, 124, 150, 38, P.cfg.luz, function() P.cfg.luz = not P.cfg.luz; P.luzMudou() end)
    botao(270, 124, 140, 38, P.TF("Mimog: %s", P.T(P.cfg.mimog and "ON" or "OFF")), P.cfg.mimog, function() P.cfg.mimog = not P.cfg.mimog; P.luzMudou() end)
    botao(416, 124, 130, 38, P.TF("Pink: %s", P.T(P.cfg.luzGod ~= false and "ON" or "OFF")), P.cfg.luzGod ~= false, function() P.cfg.luzGod = (P.cfg.luzGod == false); P.luzMudou() end)
    botao(552, 124, 150, 38, P.TF("Rainbow: %s", P.T(P.cfg.luzDivine ~= false and "ON" or "OFF")), P.cfg.luzDivine ~= false, function() P.cfg.luzDivine = (P.cfg.luzDivine == false); P.luzMudou() end)
    botao(708, 124, 160, 38, "+ summoned Pal", false, function() P.luzAdicionarDoInvocado(U.grupo) end)
    botao(874, 124, 142, 38, "Clear group", false, function()
        for id, g in pairs(P.cfg.luzGrupos) do if g == U.grupo then P.cfg.luzGrupos[id] = nil end end
        P.luzMudou()
    end)
    -- linha 2: grupos
    local cont = { 0, 0, 0 }
    for _, g in pairs(P.cfg.luzGrupos) do if cont[g] then cont[g] = cont[g] + 1 end end
    for g = 1, 3 do
        local x = 24 + (g - 1) * 336
        local ativo = (U.grupo == g)
        caixa(x, 176, 320, 40, ativo and CORES_GRUPO[g] or "botao", ativo and "ouroClaro" or "borda", 12)
        rr(ativo and "textoEscuro" or CORES_GRUPO[g], x + 14, 186, 8, 20, 4)
        t(ativo and "textoEscuro" or "texto", x + 32, 185, 0.95,
            P.TF("%s  (%d)%s", TT(NOMES_GRUPO[g]), cont[g], ativo and P.T("  - marking") or ""))
        area(x, 176, 320, 40, function() U.grupo = g end)
    end
    -- linha 3: filtro por rank + paginas
    for i, nome in ipairs(FILTROS) do
        botao(24 + (i - 1) * 112, 228, 106, 34, nome, U.filtro == i, function() U.filtro = i; U.pagina = 1 end)
    end
    -- linha 4: filtro por habilidade das passivas (mesmo menu da PalBoxSearch)
    local hl = P.busca and P.busca.habLuz
    if hl and P.buscaAbrir then
        local n = P.buscaContar(hl)
        botao(24, 270, 300, 34, string.format("Passive skills (%d)", n), n > 0, function() P.buscaAbrir(hl); U.pagina = 1 end)
        if n > 0 then
            t("textoSuave", 336, 278, 0.8, P.buscaResumo(hl):sub(1, 70))
            botao(U.W - 174, 270, 150, 34, "Clear", false, function() for k in pairs(hl) do hl[k] = nil end; U.pagina = 1 end)
        else
            t("textoSuave", 336, 278, 0.8, "Pick abilities to list only passives that have them")
        end
    end
    local itens = filtrados()
    local paginas = math.max(1, math.ceil(#itens / POR_PAGINA))
    if U.pagina > paginas then U.pagina = paginas end
    botao(822, 228, 44, 34, " <", false, function() U.pagina = math.max(1, U.pagina - 1) end)
    t("texto", 876, 234, 0.95, string.format("%d / %d", U.pagina, paginas))
    botao(972, 228, 44, 34, " >", false, function() U.pagina = math.min(paginas, U.pagina + 1) end)
    -- grade de passivas: clique marca no grupo ativo (de novo = desmarca)
    local col_w, lin_h = 324, 36
    for i = 1, POR_PAGINA do
        local c = itens[(U.pagina - 1) * POR_PAGINA + i]
        if not c then break end
        local col = (i - 1) % 3
        local lin = math.floor((i - 1) / 3)
        local x, y = 24 + col * (col_w + 8), 316 + lin * (lin_h + 4)
        local g = P.cfg.luzGrupos[c.id]
        caixa(x, y, col_w, lin_h, g and "celulaMarcada" or "celula", g and CORES_GRUPO[g] or nil, 9)
        if g then rr(CORES_GRUPO[g], x, y + 7, 4, lin_h - 14, 2) end
        local nome = c.nome
        if #nome > 26 then nome = nome:sub(1, 25) .. "." end
        t(g and "texto" or "textoSuave", x + 18, y + 8, 0.88, nome)
        local rot = c.rank < 0 and tostring(c.rank) or ("T" .. c.rank)
        if c.div == 1 then rot = "T5\194\179" elseif c.div == 0.5 then rot = "T5\194\178" end          -- T5^2 = God, T5^3 = Divine
        t("rank", x + col_w - 52, y + 8, 0.82, rot)
        local id = c.id
        area(x, y, col_w, lin_h, function()
            if P.cfg.luzGrupos[id] == U.grupo then P.cfg.luzGrupos[id] = nil else P.cfg.luzGrupos[id] = U.grupo end
            P.luzMudou()
        end)
    end
    if #itens == 0 then t("textoSuave", 40, 330, 1.0, U.filtro == 7 and "No passives marked yet." or "Nothing here.") end
end

-- ------------------------------------------------------------------ aba 3: nivel, mundo e cercos
local function abaMundo()
    local y0, passo = 132, 58
    local function linha(i, rotulo, maxw)
        local y = y0 + (i - 1) * passo
        caixa(24, y - 6, U.W - 48, passo - 8, "cartao", "borda", 12)
        g("ouro", "ouro2", 25, y - 1, 3, passo - 18, 1.5)
        t("texto", 40, y + 8, 1.0, rotulo, maxw or 486)
        return y
    end
    local W, S, N = P.mundo, P.cerco, P.nivel
    local y = linha(1, "World scaling (enemies at your level)")
    pilula(540, y, 180, 38, P.cfg.mundo ~= false, function() P.cfg.mundo = not (P.cfg.mundo ~= false) end)
    if W then t("textoSuave", 740, y + 8, 0.85, string.format("%d adjusted", W.escalados)) end
    y = linha(2, "Automatic base sieges")
    pilula(540, y, 180, 38, P.cfg.cerco ~= false, function() P.cfg.cerco = not (P.cfg.cerco ~= false) end)
    if P.devCerco then                           -- teste: invasores ignoram o jogador quando ele esta longe da base
        t("textoSuave", 700, y + 8, 0.85, "Ignore far player (test)")
        pilula(880, y, 130, 38, P.cfg.cercoAlvoBase ~= false, function() P.cfg.cercoAlvoBase = not (P.cfg.cercoAlvoBase ~= false) end)
    end
    y = linha(3, "Siege in progress")
    botao(540, y, 160, 38, "Cancel siege", false, function() if P.cercoCancelar then P.cercoCancelar() end end)
    local av = P.cercoAviso and P.cercoAviso()
    if P.devCerco and not av then                -- modo teste: comecar o cerco quando quiser
        botao(710, y, 140, 38, "Start siege", false, function() if P.cercoChamar then P.cercoChamar() end end, "vermelho")
        botao(860, y, 150, 38, "Bosses only", false, function() if P.cercoChefes then P.cercoChefes() end end, "vermelho")
    end
    if av then                                   -- a invasao vem ai (aviso de 5 min): comecar ja ou pagar clemencia
        botao(710, y, 150, 38, "Start now", false, function() if P.cercoJa then P.cercoJa() end end, "vermelho")
        botao(870, y, 190, 38, string.format("Clemency (%s)", string.format("%d", av.custo):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")), false, function() if P.cercoClemencia then P.cercoClemencia() end end)
    end
    y = linha(4, "Time of day (Ctrl+Shift+N switches)")
    local Tm = P.tempo
    if Tm then
        botao(540, y, 140, 38, "Day", false, function() Tm.dia() end)
        botao(690, y, 140, 38, "Night", false, function() Tm.noite() end)
        botao(840, y, 176, 38, "Switch", false, function() Tm.trocar() end)
    end
    y = linha(5, "Mercy Hit: you and your Pal leave enemies at 1 HP (F8)")
    pilula(540, y, 180, 38, P.cfg.mercy == true, function() if P.mercyAlternar then P.mercyAlternar() end end)
    y = linha(6, "Fast travel without the long loading screen")
    pilula(540, y, 180, 38, P.cfg.qol_viagem ~= false, function() P.cfg.qol_viagem = not (P.cfg.qol_viagem ~= false) end)
    -- cartao de estado
    local cy = y0 + 6 * passo + 6
    caixa(24, cy, U.W - 48, 300, "cartao", "borda")
    t("titulo", 40, cy + 10, 1.05, "Status")
    local linhas = {}
    local M = P.M
    if not M then
        linhas[#linhas + 1] = "dados_mundo.lua not found: generate the files in the launcher"
    else
        linhas[#linhas + 1] = P.TF("Level: %s    your level: %s", TT((N and N.msg) or "-"), tostring(P.nivelJogador and P.nivelJogador() or "?"))
        local C = M.config or {}
        linhas[#linhas + 1] = P.TF("World: enemies %+d to %+d of your level, bosses +%d, ultra raid level %d", -(C.abaixo or 0), C.acima or 0, C.chefe or 0, C.raidUltra or 0)
        if W and W.ultimo ~= "" then linhas[#linhas + 1] = P.TF("   last adjustment: %s", W.ultimo) end
        if S then
            linhas[#linhas + 1] = P.TF("Siege: %s", TT(S.msg or "-"))
            local tiers = M.cerco and M.cerco.tiers or {}
            local Pl = P.nivelJogador and P.nivelJogador() or 1
            local ti = 1
            for i, x in ipairs(tiers) do if Pl >= x.min then ti = i end end
            if tiers[ti] then
                local nt = #(tiers[ti].temas or {})
                linhas[#linhas + 1] = P.TF("   your tier: %d of %d (%d theme%s, enemies level %d)", ti, #tiers, nt, nt == 1 and "" or "s",
                    math.min(tiers[ti].max or 200, Pl + (tiers[ti].bonus or 0)))
            end
            if S.ativo and S.tema then linhas[#linhas + 1] = P.TF("   in progress: %s - invasion %d/%d (level %s)", TT(S.tema.nome), S.i or 1, #(S.etapas or {}), tostring(S.nivel)) end
        end
    end
    for i, l in ipairs(linhas) do t("info", 40, cy + 14 + i * 34, 0.92, l) end
end

-- ------------------------------------------------------------------ aba Base Profiles
U.pagBase = 1
U.apagarArmado = nil
-- ------------------------------------------------------------------ Revive dead (abas Bases e Palbox)
local function confirmaRev()
    local c = P.rev.confirma
    local y = 132
    caixa(24, y - 6, U.W - 48, U.H - y - 20, "faixa", "ouro")
    t("titulo", 44, y + 8, 1.1, P.TF("Confirm: revive dead Pals - %s", c.onde))
    botao(U.W - 500, y - 2, 220, 40, "< Back", false, function() P.rev.cancelar() end)
    botao(U.W - 260, y - 2, 220, 40, "Confirm (Y)", c.vai > 0, function() P.rev.confirmar() end)
    t("texto", 44, y + 56, 1.0, string.format("Dead Pals found: %d", #c.lista))
    t(c.tem < #c.lista and "aviso" or "texto", 44, y + 92, 1.0, string.format("Revive Potions you have: %d", c.tem))
    t("texto", 44, y + 128, 1.0, P.TF("Will be used: %d (1 per Pal)%s", c.vai, c.tem < #c.lista and P.T(" - not enough for all, the first ones are revived") or ""))
    local yy = y + 176
    for i, p in ipairs(c.lista) do
        if i > 12 then t("textoSuave", 64, yy, 0.9, string.format("... and %d more", #c.lista - 12)); break end
        t(i <= c.vai and "texto" or "textoSuave", 64, yy, 0.9, p.nome)
        yy = yy + 28
    end
end

local function abaBases()
    local B = P.bases
    if not B then t("info", 40, 140, 1.0, "bases.lua not loaded"); return end
    if P.rev and P.rev.confirma then confirmaRev(); return end
    local a = B.atual()
    caixa(24, 124, U.W - 48, 50, "cartao", "borda")
    if a then
        t("texto", 40, 136, 1.0, string.format("Nearest base: %s   -   %d / %d Pals working", a.nome, a.pals, a.max))
        botao(U.W - 186, 130, 150, 38, "Rename base", false, function() B.digitando = { alvo = "base", id = a.id, texto = a.nome } end)
    else t("textoSuave", 40, 136, 1.0, "No base nearby: stand inside a base to save or load a profile") end
    -- nome + salvar
    local d = B.digitando
    local novo = d and d.alvo == "novo"
    caixa(24, 186, 520, 42, novo and "faixa" or "botao", novo and "ouro" or "borda")
    t(novo and "texto" or "textoSuave", 38, 196, 0.95, novo and (d.texto .. "_") or "Click to name the new profile (optional)")
    area(24, 186, 520, 42, function() B.digitando = { alvo = "novo", texto = "" } end)
    botao(556, 186, 260, 42, "Save base as profile", false, function()
        local nome = (B.digitando and B.digitando.alvo == "novo") and B.digitando.texto or nil
        B.digitando = nil
        P.noJogo(function() B.salvarNovo(nome) end)
    end)
    if P.rev then botao(826, 186, 190, 42, "Revive dead", P.rev.ativo, function() P.rev.pedir("base") end) end
    -- lista
    local lista = B.perfis()
    local POR = 8
    local pags = math.max(1, math.ceil(#lista / POR))
    U.pagBase = math.min(math.max(1, U.pagBase), pags)
    if #lista == 0 then t("textoSuave", 40, 260, 0.95, "No profiles yet. Fill the base the way you like and click 'Save base as profile'.") end
    for k = 1, POR do
        local i = (U.pagBase - 1) * POR + k
        local p = lista[i]
        if not p then break end
        local y = 244 + (k - 1) * 52
        r("faixa", 24, y, U.W - 48, 46)
        local ren = d and d.alvo == i
        t(ren and "titulo" or "texto", 40, y + 11, 1.0, ren and (d.texto .. "_") or B.textoSeguro(p.nome, "Profile " .. i))
        local nf = 0
        for _, x in ipairs(p.pals) do if x.fixo then nf = nf + 1 end end
        local aqui = a and (p.baseId == nil or p.baseId == a.id)
        t(aqui and "info" or "textoSuave", 270, y + 13, 0.85, string.format("%d Pals, %d fixed  -  %s", #p.pals, nf,
            (a and p.baseId == a.id) and P.T("this base") or B.nomeDeId(p.baseId, p.base)))
        if aqui then
            botao(560, y + 4, 100, 38, "Load", false, function() P.noJogo(function() B.carregar(i) end) end)
        else
            botao(516, y + 4, 144, 38, "Clone Formation", false, function() P.noJogo(function() B.clonar(i) end) end)
        end
        botao(668, y + 4, 110, 38, "Update", false, function() P.noJogo(function() B.atualizar(i) end) end)
        botao(786, y + 4, 110, 38, ren and "OK" or "Rename", ren, function()
            if ren then B.renomear(i, d.texto); B.digitando = nil else B.digitando = { alvo = i, texto = p.nome } end
        end)
        local arm = U.apagarArmado == i
        botao(904, y + 4, 112, 38, arm and "Confirm" or "Delete", arm, function()
            if arm then U.apagarArmado = nil; B.apagar(i) else U.apagarArmado = i end
        end, "vermelho")
    end
    if pags > 1 then
        botao(24, 662, 60, 34, " <", false, function() U.pagBase = U.pagBase - 1 end)
        t("texto", 96, 668, 0.9, U.pagBase .. " / " .. pags)
        botao(160, 662, 60, 34, " >", false, function() U.pagBase = U.pagBase + 1 end)
    end
    if B.msg ~= "" then t("info", 240, 668, 0.9, B.msg) end
    if d then U.teclado() end
end

function U.teclado()
    local B = P.bases
    local d = B and B.digitando
    if d then
        local x0, y0 = 150, 418
        caixa(x0 - 16, y0, 772, 282, "cartao", "ouro")
        area(x0 - 16, y0, 772, 282, function() end)            -- clique fora das teclas nao atinge a lista
        t("titulo", x0, y0 + 10, 1.0, TT(d.alvo == "novo" and "New profile name: " or d.alvo == "base" and "Base name: " or "Rename: ") .. d.texto .. "_")
        local linhas = { "1234567890", "QWERTYUIOP", "ASDFGHJKL-", "ZXCVBNM_.#" }
        for li, ln in ipairs(linhas) do
            for ci = 1, #ln do
                local ch = ln:sub(ci, ci)
                local rot = ch:match("%a") and (B.maiusc and ch or ch:lower()) or ch
                botao(x0 + (ci - 1) * 74, y0 + 46 + (li - 1) * 46, 68, 40, " " .. rot, false, function() B.tecla(ch) end)
            end
        end
        local yb = y0 + 46 + 4 * 46
        botao(x0, yb, 110, 40, B.maiusc and "ABC" or "abc", B.maiusc, function() B.maiusc = not B.maiusc end)
        botao(x0 + 118, yb, 250, 40, "Space", false, function() B.tecla(" ") end)
        botao(x0 + 376, yb, 110, 40, "Delete", false, function() B.tecla("\b") end)
        botao(x0 + 494, yb, 110, 40, "Cancel", false, function() B.tecla("\27") end)
        botao(x0 + 612, yb, 128, 40, "OK", true, function() B.tecla("\n") end)
    end
end

-- ------------------------------------------------------------------ janela da Torre (aberta so pelo NPC)
U.torre = false
U.andar = nil
local function janelaTorre()
    local lib = P.torreLiberado and P.torreLiberado() or 1
    U.andar = math.max(1, math.min(lib, U.andar or lib))
    t("textoSuave", 24, 72, 0.9, string.format("Clear a stage to unlock the next one. Unlocked: %d / 100", lib))
    for n = 1, 100 do
        local col, lin = (n - 1) % 10, math.floor((n - 1) / 10)
        local x, y = 24 + col * 100, 104 + lin * 40
        local aberto = n <= lib
        local feito = (P.torreVitorias and P.torreVitorias(n) or 0) > 0
        if aberto then
            local sel = (U.andar == n)
            caixa(x, y, 94, 34, sel and "botaoOn" or (feito and "celulaMarcada" or "botao"), sel and "bordaOn" or "borda")
            t(sel and "textoEscuro" or (feito and "texto" or "aviso"), x + 12, y + 6, 0.9, string.format("%3d%s", n, n % 10 == 0 and " *" or ""))
            area(x, y, 94, 34, function() U.andar = n end)
        else
            caixa(x, y, 94, 34, "celula", nil)
            t("textoSuave", x + 12, y + 6, 0.9, string.format("%3d", n))
        end
    end
    local n = U.andar
    local cy = 520
    caixa(24, cy, U.W - 48, 150, "cartao", "borda")
    t("titulo", 40, cy + 10, 1.1, string.format("Stage %d", n))
    local primeira = (P.torreVitorias and P.torreVitorias(n) or 0) == 0
    local premio = {}
    for _, it in ipairs(P.torrePremio(n, primeira)) do premio[#premio + 1] = string.format("%d %s", it[2], P.torreNomeItem(it[1])) end
    t("info", 40, cy + 46, 0.92, string.format("Enemy level %d  -  3 waves of 30 elite Pals%s  -  10 minutes  -  vanilla EXP", P.torreNivel(n),
        n % 10 == 0 and P.T(" + Raid Boss") or ""))
    t("info", 40, cy + 78, 0.92, P.TF("Reward: %s%s", table.concat(premio, " + "), primeira and P.T("  (first clear x3)") or ""))
    t("textoSuave", 40, cy + 110, 0.85, "Lose if you die or time runs out. The Pals of the event vanish.")
    botao(U.W - 280, cy + 86, 230, 44, string.format("Start stage %d", n), true, function() P.torreIniciar(n) end, "verde")
    r("faixa", 0, U.H - 40, U.W, 40)
    r("ouroEscuro", 0, U.H - 41, U.W, 1)
    r("ouro", U.W / 2 - 46, U.H - 41, 92, 1)
    t("textoSuave", 24, U.H - 31, 0.85, "* = Raid Boss stage (Gold reward)    Click a stage, then Start")
end
function U.abrirTorre()
    if not U.pronto() then return end
    U.torre = true
    U.glad = false
    P.menu.aberto = true
    U.montar()
    if U.modoEntrada then U.modoEntrada(true) end
end


-- ------------------------------------------------------------------ janela do Last Gladiator (aberta so pelo NPC)
U.glad = false
U.gladSel = nil
local function janelaGlad()
    local NV = P.gladNiveis and P.gladNiveis() or {}
    local lib = P.gladLiberado and P.gladLiberado() or 1
    U.gladSel = math.max(1, math.min(lib, U.gladSel or lib))
    t("textoSuave", 24, 72, 0.9, string.format("Defeat a champion to challenge the next one. Unlocked: %d / %d", lib, #NV))
    for n, nv in ipairs(NV) do
        local y = 104 + (n - 1) * 62
        local aberto = n <= lib
        local feito = (P.gladVitorias and P.gladVitorias(n) or 0) > 0
        local sel = (U.gladSel == n)
        if aberto then
            caixa(24, y, U.W - 48, 54, sel and "botaoOn" or (feito and "celulaMarcada" or "botao"), sel and "bordaOn" or "borda")
            t(sel and "textoEscuro" or "texto", 40, y + 6, 1.0, string.format("%s  %s", ({ "I", "II", "III", "IV", "V", "VI", "VII" })[n] or tostring(n), nv.nome))
            t(sel and "textoEscuro" or "textoSuave", 40, y + 30, 0.82, P.TF("%s  -  Level %d%s", nv.titulo or "", nv.nivel, feito and P.T("  -  defeated") or ""))
            area(24, y, U.W - 48, 54, function() U.gladSel = n end)
        else
            caixa(24, y, U.W - 48, 54, "celula", nil)
            t("textoSuave", 40, y + 16, 0.95, string.format("%s  ???  -  Level %d", ({ "I", "II", "III", "IV", "V", "VI", "VII" })[n] or tostring(n), nv.nivel))
        end
    end
    local n = U.gladSel
    local nv = NV[n]
    if not nv then return end
    local cy = 104 + #NV * 62 + 16
    caixa(24, cy, U.W - 48, 150, "cartao", "borda")
    t("titulo", 40, cy + 10, 1.1, nv.nome)
    t("info", 40, cy + 46, 0.92, string.format("Level %d champion with raid power  -  10 minutes  -  vanilla EXP", nv.nivel))
    t("info", 40, cy + 78, 0.92, string.format("Reward: 1 Legendary jewel schematic + %s%% chance of a God ring schematic", tostring(((package.loaded["dados_gladiador"] or {}).chanceGod or {})[n] or "?")))
    t("textoSuave", 40, cy + 110, 0.85, "Lose if you die or time runs out.")
    botao(U.W - 280, cy + 86, 230, 44, "Enter the arena", true, function() P.gladIniciar(n) end, "verde")
    r("cabecalho", 0, U.H - 40, U.W, 40)
    t("textoSuave", 24, U.H - 31, 0.85, "Click a champion, then Enter the arena")
end
function U.abrirGlad()
    if not U.pronto() then return end
    U.glad = true
    U.torre = false
    P.menu.aberto = true
    U.montar()
    if U.modoEntrada then U.modoEntrada(true) end
end

-- ------------------------------------------------------------------ aba Palbox (lote)
local function milhar(n)
    local s = tostring(math.floor(n or 0))
    local r2 = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r2:gsub("^,", ""))
end

local function confirmaPalbox(Lt)
    local c = Lt.confirma
    local y = 132
    caixa(24, y - 6, U.W - 48, U.H - y - 20, "faixa", "ouro")
    t("titulo", 44, y + 8, 1.1, P.TF("Confirm: %s", c.titulo))
    botao(U.W - 500, y - 2, 220, 40, "< Back", false, function() P.loteCancelar() end)
    botao(U.W - 260, y - 2, 220, 40, "Confirm (Y)", false, function() P.loteConfirmar() end)
    t("texto", 44, y + 48, 0.95, string.format("Pals that will change: %d. Items that will be spent (you have):", c.pals))
    local yy = y + 88
    if #c.linhas == 0 then t("textoSuave", 64, yy, 0.95, "Nothing to spend - every Pal on this page is already done."); yy = yy + 34 end
    for i, l in ipairs(c.linhas) do
        if i > 11 then t("textoSuave", 64, yy, 0.9, "..."); yy = yy + 30; break end
        if l.texto then t("texto", 64, yy, 0.9, l.texto); yy = yy + 32; goto proxima end
        t(l.falta and "aviso" or "texto", 64, yy, 0.95, string.format("%s: %s  (%s)%s", l.nome, milhar(l.qtd),
            milhar(l.tem), l.falta and P.T(" - not enough, goes as far as it can") or ""))
        yy = yy + 32
        ::proxima::
    end
    if c.extra then t("textoSuave", 64, yy, 0.85, c.extra); yy = yy + 30 end
    local by = U.H - 90
    botao(U.W / 2 - 250, by, 220, 46, "Confirm (Y)", false, function() P.loteConfirmar() end)
    botao(U.W / 2 + 30, by, 220, 46, "< Back", false, function() P.loteCancelar() end)
end

local function abaPalbox()
    local Lt = P.lote
    if not Lt then t("texto", 40, 140, 1.0, "Palbox batch not loaded"); return end
    if P.rev and P.rev.confirma then confirmaRev(); return end
    if Lt.confirma then confirmaPalbox(Lt); return end
    if P.grausPicker and P.grausPicker({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U }) then return end
    local ini = function(tp, a) return function() P.lotePedir(tp, a) end end
    local pag = Lt.fonte ~= "equipe"
    local y = 128
    -- quem: pagina da Palbox ou equipe, e quantos (os N primeiros)
    r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Pals")
    botao(130, y, 110, 38, "Palbox", pag, function() Lt.fonte = "pagina" end)
    botao(248, y, 110, 38, "Party", not pag, function() Lt.fonte = "equipe" end)
    if pag then
        botao(372, y, 50, 38, " <", false, function() Lt.pagina = math.max(1, Lt.pagina - 1) end)
        t("titulo", 432, y + 8, 1.05, "p" .. tostring(Lt.pagina))
        botao(486, y, 50, 38, " >", false, function() Lt.pagina = math.min(32, Lt.pagina + 1) end)
    end
    t("texto", 556, y + 8, 0.95, "How many")
    botao(676, y, 50, 38, " -", false, function() Lt.qtd = math.max(0, (Lt.qtd or 0) - 1) end)
    t("titulo", 734, y + 8, 1.0, (Lt.qtd or 0) > 0 and tostring(Lt.qtd) or "All")
    botao(784, y, 50, 38, " +", false, function() Lt.qtd = math.min(pag and 60 or 5, (Lt.qtd or 0) + 1) end)
    botao(842, y, 70, 38, "All", (Lt.qtd or 0) == 0, function() Lt.qtd = 0 end)
    y = y + 58
    r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Level (crystals)")
    for i, lv in ipairs({ 50, 80, 100, 150, 255 }) do botao(400 + (i - 1) * 120, y, 110, 38, P.TF("Lv %d", lv), false, ini("nivel", lv)) end
    y = y + 58
    r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Stars, trust, IVs, awaken")
    botao(400, y, 140, 38, "4 stars", false, ini("estrelas", 5))
    botao(548, y, 150, 38, "Max trust", false, ini("confianca"))
    botao(706, y, 140, 38, "Max IVs", false, ini("iv"))
    botao(854, y, 140, 38, "Awaken", false, ini("despertar"))
    y = y + 58
    r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Passive grades (all)")
    botao(400, y, 200, 38, "+1 grade", false, ini("graus"))
    botao(610, y, 240, 38, "Up to grade IV", false, ini("grausMax"))
    if P.rev then botao(866, y, 150, 38, "Revive dead", P.rev.ativo, function() P.rev.pedir("palbox") end) end
    if P.grausAlvosTodos then
        y = y + 58
        r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Reroll until")
        local alvo = Lt.rerollAlvo
        botao(400, y, 330, 38, alvo and P.grausNome(alvo):sub(1, 26) or "Pick the passive", false, function()
            P.grausAbrirPicker("Reroll target: every passive of the same rank becomes it", P.grausAlvosTodos(), 0, function(x) Lt.rerollAlvo = x end,
                function(x) return string.format("%s (R%s)", P.grausNome(x), tostring(P.grausRankDe(x) or "?")) end)
        end)
        if alvo then botao(740, y, 250, 38, "Reroll the page", false, ini("reroll")) end
        y = y + 58
        r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Reroll: which slots")
        Lt.rerollSlots = Lt.rerollSlots or { true, true, true, true }
        for i = 1, 4 do
            botao(400 + (i - 1) * 100, y, 92, 38, P.TF("Slot %d", i), Lt.rerollSlots[i], function() Lt.rerollSlots[i] = not Lt.rerollSlots[i] end)
        end
        botao(810, y, 180, 38, "All 4", false, function() Lt.rerollSlots = { true, true, true, true } end)
        y = y + 58
        r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Surgery table")
        local sel = Lt.cirurgia or {}
        botao(400, y, 200, 38, string.format("Pick (%d/4)", #sel), false, function()
            P.grausAbrirPicker("Surgery: pick 1 to 4 passives (slots 1-4, in order)", P.grausMesaLista(), 4, function(l) Lt.cirurgia = l end,
                function(x) return string.format("%s  %s G", P.grausNome(x), milhar(P.grausMesa[x] or 0)) end, true)
        end)
        if #sel > 0 then
            t("texto", 612, y + 8, 0.9, P.TF("%s G / Pal", milhar(P.grausPrecoCirurgia(sel))))
            botao(840, y, 150, 38, "Apply", false, ini("cirurgia"))
        end
        y = y + 58
        r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Remove passives")
        Lt.remSlots = Lt.remSlots or {}
        for i = 1, 4 do
            botao(400 + (i - 1) * 78, y, 72, 38, "S" .. i, Lt.remSlots[i], function() Lt.remSlots[i] = not Lt.remSlots[i] end)
        end
        if Lt.remSlots[1] or Lt.remSlots[2] or Lt.remSlots[3] or Lt.remSlots[4] then
            t("texto", 724, y + 8, 0.85, "500,000 G / Pal")
            botao(860, y, 130, 38, "Remove", false, ini("remover"))
        end
    end
    y = y + 58
    r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Statue: levels to add")
    for i, n in ipairs({ 0, 5, 10, 20, 50, 100 }) do
        botao(400 + (i - 1) * 100, y, 92, 38, n == 0 and "Max" or ("+" .. n), (Lt.estPasso or 0) == n, function() Lt.estPasso = n end)
    end
    y = y + 58
    r("faixa", 24, y - 6, U.W - 48, 50); t("texto", 40, y + 8, 1.0, "Statue of Power")
    botao(400, y, 140, 38, "Combat (all 3)", false, ini("combate"))
    botao(546, y, 70, 38, "HP", false, ini("hp"))
    botao(622, y, 84, 38, "Attack", false, ini("atk"))
    botao(712, y, 84, 38, "Defense", false, ini("def"))
    botao(802, y, 70, 38, "Work", false, ini("trabalho"))
    botao(878, y, 114, 38, "All 4", false, ini("todos"))
    y = y + 56
    t(Lt.ativo and "aviso" or "textoSuave", 40, y, 0.95, Lt.msg ~= "" and Lt.msg or P.TF("Target: %s. You confirm the cost before anything is spent.", P.loteOnde and P.loteOnde() or ""))
    if Lt.ativo then botao(U.W - 230, y - 8, 180, 38, "Stop", false, function() if P.loteParar then P.loteParar() end end) end
    t("textoSuave", 40, y + 32, 0.8, "Awaken/Statue move each Palbox Pal to the party for a moment - keep one party slot free.")
end

-- ------------------------------------------------------------------ janela
local function abaMapa()
    local Mp = P.mapa
    if not Mp then t("texto", 40, 140, 1.0, "Minimap module not loaded"); return end
    local c = P.cfg
    local y = 128
    r("faixa", 24, y - 6, U.W - 48, 48); t("texto", 40, y + 6, 1.0, "Minimap")
    pilula(300, y, 140, 36, c.mapa ~= false, function() c.mapa = not (c.mapa ~= false) end)
    botao(460, y, 200, 36, "Hide collected", c.mapaEsconder ~= false, function() c.mapaEsconder = not (c.mapaEsconder ~= false); Mp.refazer() end)
    t("textoSuave", 40, y + 34, 0.7, Mp.info())
    y = y + 46
    r("faixa", 24, y - 6, U.W - 48, 48); t("texto", 40, y + 6, 1.0, "Zoom (radius)")
    for i, z in ipairs({ 100, 150, 250, 400, 600, 1000 }) do
        botao(300 + (i - 1) * 96, y, 88, 36, z .. " m", c.mapaZoom == z, function() c.mapaZoom = z; Mp.refazer() end)
    end
    y = y + 46
    r("faixa", 24, y - 6, U.W - 48, 48); t("texto", 40, y + 6, 1.0, "Size")
    for i, z in ipairs({ 200, 260, 300, 360, 440 }) do
        botao(300 + (i - 1) * 96, y, 88, 36, tostring(z), c.mapaTam == z, function() c.mapaTam = z end)
    end
    botao(790, y, 104, 36, "Left", c.mapaLado ~= "direita", function() c.mapaLado = "esquerda" end)
    botao(900, y, 104, 36, "Right", c.mapaLado == "direita", function() c.mapaLado = "direita" end)
    y = y + 46
    r("faixa", 24, y - 6, U.W - 48, 48); t("texto", 40, y + 6, 1.0, "Height on screen")
    for i, z in ipairs({ { 0, "Top" }, { 0.2, "20%" }, { 0.4, "40%" }, { 0.6, "60%" }, { 0.8, "80%" } }) do
        botao(300 + (i - 1) * 96, y, 88, 36, z[2], (c.mapaAltura or 0) == z[1], function() c.mapaAltura = z[1] end)
    end
    y = y + 46
    r("faixa", 24, y - 6, U.W - 48, 48); t("texto", 40, y + 6, 1.0, "Refresh every")
    for i, z in ipairs({ 0.5, 1, 2, 5 }) do
        botao(300 + (i - 1) * 96, y, 88, 36, tostring(z) .. " s", c.mapaIntervalo == z, function() c.mapaIntervalo = z; Mp.refazer() end)
    end
    y = y + 46
    t("titulo", 40, y, 1.0, "Markers")
    y = y + 30
    local col, lin = 0, 0
    for _, cat in ipairs(Mp.CATS) do
        local x = 32 + col * 246
        local yy = y + lin * 36
        local on = Mp.catLigada(cat[1], cat[4])
        caixa(x, yy, 238, 32, on and "celulaMarcada" or "celula", on and "bordaOn" or "borda")
        t(on and "titulo" or "textoSuave", x + 8, yy + 6, 0.78, (on and "[x] " or "[  ] ") .. TT(cat[2]))
        area(x, yy, 238, 32, function() c.mapaCats = c.mapaCats or {}; c.mapaCats[cat[1]] = not on; Mp.refazer() end)
        col = col + 1
        if col == 4 then col = 0; lin = lin + 1 end
    end
end


-- ------------------------------------------------------------------ rolagem do conteudo das abas
-- O conteudo da aba (abaixo das abas, acima do rodape) rola quando passa do rodape: roda do mouse, PageUp/PageDown,
-- analogico direito e navegacao do controle (o destaque puxa a rolagem). Areas fora da vista ficam com a[6] = true.
local WL = U.WELL
local TOPO, BASE = WL.y + 10, WL.y + WL.h - 16      -- area visivel do conteudo na janela (78 .. 652)
U.TOPO, U.BASE = TOPO, BASE
U.rolar = {}
function U.rolarDelta(d) U.rolar[U.aba] = (U.rolar[U.aba] or 0) + d end
local function aplicarRolagem(i0, a0)
    local ext = 0
    for i = i0 + 1, #L do
        local e = L[i]
        local b
        if e[1] == "r" or e[1] == "rr" or e[1] == "g" then b = e[4] + e[6] else b = e[4] + 22 * e[5] end
        if b > ext then ext = b end
    end
    local maxR = 0
    if ext > BASE then maxR = math.floor(ext + 10 - BASE) end
    U.maxRolar = maxR
    U.barra = nil
    if maxR <= 0 then U.rolar[U.aba] = 0; return end
    local off = math.min(math.max(U.rolar[U.aba] or 0, 0), maxR)
    U.rolar[U.aba] = off
    local novo = {}
    for i = 1, i0 do novo[i] = L[i] end
    for i = i0 + 1, #L do
        local e = L[i]
        local y, tp = e[4] - off, e[1]
        if tp == "r" or tp == "rr" or tp == "g" then
            local y2, b = math.max(y, TOPO), math.min(y + e[6], BASE)
            if b > y2 then
                if tp == "rr" then novo[#novo + 1] = { "rr", e[2], e[3], y2, e[5], b - y2, e[7] }
                elseif tp == "g" then novo[#novo + 1] = { "g", e[2], e[3], y2, e[5], b - y2, e[7], e[8] }
                else novo[#novo + 1] = { "r", e[2], e[3], y2, e[5], b - y2 } end
            end
        elseif y >= TOPO - 2 and y + 22 * e[5] <= BASE then
            novo[#novo + 1] = { "t", e[2], e[3], y, e[5], e[6], e[7] }
        end
    end
    local viewH = BASE - TOPO
    local thumbH = math.max(30, viewH * viewH / (viewH + maxR))
    -- sombras nas bordas indicam que ha mais conteudo para cima / para baixo
    if off > 0 then
        novo[#novo + 1] = { "r", "sombra1", WL.x, TOPO, WL.w, 8 }
        novo[#novo + 1] = { "r", "sombra2", WL.x, TOPO + 8, WL.w, 8 }
    end
    if off < maxR then
        novo[#novo + 1] = { "r", "sombra1", WL.x, BASE - 8, WL.w, 8 }
        novo[#novo + 1] = { "r", "sombra2", WL.x, BASE - 16, WL.w, 8 }
    end
    local thumbY = TOPO + (viewH - thumbH) * off / maxR
    local bx = WL.x + WL.w - 10
    novo[#novo + 1] = { "rr", "trilho", bx, TOPO, 6, viewH, 3 }
    novo[#novo + 1] = { "rr", off > 0 and off < maxR and "ouro" or "bordaOn", bx, thumbY, 6, thumbH, 3 }
    U.barra = { x = bx, y = TOPO, w = 6, h = viewH, th = thumbH, max = maxR, off = off }
    L = novo
    for i = a0 + 1, #A do
        local a = A[i]
        a[2] = a[2] - off
        if a[2] < TOPO or a[2] + a[4] > BASE then a[6] = true end
    end
end

function U.montar()
    L, A = {}, {}
    DXo, DYo = 0, 0
    if U.torre then
        moldura("ENDLESS GAUNTLET", "Palworld Extended")
        DXo, DYo = 95, 0
        janelaTorre()
        DXo, DYo = 0, 0
        U.lista, U.areas = L, A; return
    end
    if U.glad then
        moldura("THE LAST GLADIATOR", "Palworld Extended")
        DXo, DYo = 95, 0
        janelaGlad()
        DXo, DYo = 0, 0
        U.lista, U.areas = L, A; return
    end
    -- carcaça: janela + barra superior (titulo da pagina) + menu lateral + painel de conteudo
    moldura(TT(NOMES_ABAS[U.aba] or "PALWORLD EXTENDED"), P.TF("version %s", P.VERSAO))
    barraLateral()
    rr("fundo2", WL.x, WL.y, WL.w, WL.h, 14)
    -- conteudo da aba: o projeto (1040 x 740) e deslocado para dentro do painel
    DXo, DYo = U.DX, U.DY
    local i0, a0 = #L, #A
    U.nCab = a0
    if U.aba == 1 then abaGeral() elseif U.aba == 2 then abaLuz() elseif U.aba == 3 then abaMundo()
    elseif U.aba == 4 then abaBases() elseif U.aba == 5 then abaMapa() elseif U.aba == 6 then abaPalbox()
    elseif U.aba == 8 and P.abaMaestrias then P.abaMaestrias({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 9 and P.abaAsas then P.abaAsas({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 7 and P.abaEvolucao then P.abaEvolucao({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 10 and P.abaCirurgia then P.abaCirurgia({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 11 and P.abaBusca then P.abaBusca({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 12 and P.abaQuests then P.abaQuests({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 13 and P.abaConquerer then P.abaConquerer({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 14 and P.abaAwakeningMaster then P.abaAwakeningMaster({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 15 and P.abaRank then P.abaRank({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    elseif U.aba == 16 and P.abaColetor then P.abaColetor({ t = t, r = r, botao = botao, caixa = caixa, area = area, U = U })
    else t("texto", 40, 140, 1.0, "Passive grades not loaded (generate again in the launcher)") end
    DXo, DYo = 0, 0
    aplicarRolagem(i0, a0)
    -- rodape
    r("borda", WL.x, 682, WL.w, 1)
    local Cc = P.controleUI
    if Cc and Cc.visivel then
        if U.aba == 9 then
            t("textoSuave", WL.x + 14, 700, 0.82, "D-pad move   A select   X favorite   B back   LB RB tabs   R-stick scroll   LT RT page")
        else
            t("textoSuave", WL.x + 14, 700, 0.82, "D-pad / L-stick move    A select    B back    LB RB tabs    R-stick scroll    LT RT page    Y confirm")
        end
    else
        t("textoSuave", WL.x + 14, 700, 0.82, U.aba == 9 and "F10 closes    Click to select    Right-click or F: favorite    Wheel or drag the bar to scroll" or "F10 closes    Click to select    Wheel or drag the bar to scroll    Home End PgUp PgDn")
    end
    if U.barra then
        t("info", WL.x + WL.w - 150, 700, 0.82, string.format("Scroll %d%%", math.floor(100 * U.barra.off / U.barra.max + 0.5)))
    end
    U.lista, U.areas = L, A
end

function U.clicar(mx, my)
    for i = #U.areas, 1, -1 do
        local a = U.areas[i]
        if not a[6] and mx >= a[1] and mx <= a[1] + a[3] and my >= a[2] and my <= a[2] + a[4] then
            local ok, e = pcall(a[5])
            if not ok then P.log("clique: " .. tostring(e)) end
            P.salvarCfg()
            U.montar()
            return true
        end
    end
    return false
end

-- ------------------------------------------------------------------ abrir / fechar (mouse livre, jogo parado de mirar)
local function controle()
    local c = P.controle and P.controle()
    if P.valid(c) then return c end
    return P.safe(function()
        local pc = FindFirstOf("PalPlayerController")
        if P.valid(pc) then return pc end
        return FindFirstOf("PlayerController")
    end)
end
-- a interface do jogo (UMG) e desenhada por cima do nosso canvas: com o menu aberto ela fica invisivel
local layoutHUD = nil
local function hudDoJogo(visivel)
    if not P.valid(layoutHUD) then
        layoutHUD = P.safe(function() return FindFirstOf("WBP_PalHUDLayout_C") end)
    end
    if P.valid(layoutHUD) then pcall(function() layoutHUD:SetRenderOpacity(visivel and 1.0 or 0.0) end) end
end
-- cursor: no modo "Mod" o cursor do jogo fica invisivel (CurrentMouseCursor = None, o mouse continua capturado) e o
-- hud.lua desenha o do mod no mesmo ponto em que o clique e lido, entao ele nunca some. No modo "Game" nada e mexido.
local function cursorModo(pc, abrindo)
    local esconder = abrindo and P.cfg.cursor ~= "jogo"
    if esconder then
        local cur = P.num(P.safe(function() return pc.CurrentMouseCursor end))
        if not U._cur and cur and cur ~= 0 then
            U._cur = { cur = cur, def = P.num(P.safe(function() return pc.DefaultMouseCursor end)) }
        end
        pcall(function() pc.CurrentMouseCursor = 0 end)
        pcall(function() pc.DefaultMouseCursor = 0 end)
        if not U._cursorLog then
            U._cursorLog = true
            local lido = P.num(P.safe(function() return pc.CurrentMouseCursor end))
            P.log("cursor: cursor do jogo " .. (lido == 0 and "escondido (o mod desenha o seu)" or ("nao escondeu (lido " .. tostring(lido) .. "); os dois ficam visiveis")))
        end
    else
        local o = U._cur
        pcall(function() pc.CurrentMouseCursor = (o and o.cur and o.cur ~= 0) and o.cur or 1 end)
        pcall(function() pc.DefaultMouseCursor = (o and o.def and o.def ~= 0) and o.def or 1 end)
        if not abrindo then U._cur = nil end
    end
end
-- tudo que o mod trava no jogo enquanto uma janela dele (F10, Endless Gauntlet, The Last Gladiator) esta aberta:
-- cursor, travas de movimento/camera (contadas), entrada do controlador e do personagem, HUD do jogo escondido.
-- Fica aqui para a liberacao desfazer EXATAMENTE o que foi aplicado, uma vez so, e o vigia do controle.lua conferir.
local E = { ativa = false, pawn = nil, move = 0, look = 0, hud = false, cursor = false, ics = {}, overlay = false }
U.entrada = E
-- O jogo ja caiu (ACCESS_VIOLATION) dentro do DisableInput ao abrir o menu. Antes das duas chamadas grava-se um marcador e logo
-- depois ele e apagado; se sobrou na sessao seguinte, o jogo caiu ali: o mod passa a NAO usar DisableInput (config
-- semDisableInput; as travas de movimento, camera e interacao continuam). Para voltar a usar: apagar a linha do PWE_settings.lua.
local MARCA_ENTRADA = tostring(P.ROOT or ".") .. "/entrada_marca.txt"
local function marcaEntrada(ligar)
    if ligar then
        pcall(function()
            local f = io.open(MARCA_ENTRADA, "w")
            if f then f:write(os.date("%Y-%m-%d %H:%M:%S"), "\n"); f:close() end
        end)
    else
        pcall(os.remove, MARCA_ENTRADA)
    end
end
do
    local okM, f = pcall(io.open, MARCA_ENTRADA, "r")
    if okM and f then
        f:close()
        pcall(os.remove, MARCA_ENTRADA)
        if P.cfg then P.cfg.semDisableInput = true; pcall(P.salvarCfg) end
        P.log("entrada: o jogo caiu no DisableInput na sessao anterior; DisableInput DESLIGADO (semDisableInput=true no PWE_settings.lua)")
    end
end
-- interacao com estruturas/objetos do jogo ("aperte B/Y"): o proprio jogo tem uma trava por NOME no PalInteractComponent do
-- personagem (SetEnableInteractByFlagName); so a nossa trava e posta/tirada, as do jogo ficam como estao.
local FLAG_INTERACAO = "PWE_Menu"
local function travarInteracao(pawn)
    if not P.valid(pawn) then return false end
    local ic = P.safe(function() return pawn.InteractComponent end)
    if not P.valid(ic) then return false end
    local ok = pcall(function() ic:SetEnableInteractByFlagName(FName(FLAG_INTERACAO), false, false) end)
    if ok then
        local ja = false
        for _, x in ipairs(E.ics) do if x == ic then ja = true end end
        if not ja then E.ics[#E.ics + 1] = ic end
    end
    return ok
end
local function destravarInteracao(pawn)
    local feitos = {}
    local function um(ic)
        if P.valid(ic) and not feitos[ic] then
            feitos[ic] = true
            pcall(function() ic:SetEnableInteractByFlagName(FName(FLAG_INTERACAO), true, false) end)
        end
    end
    for _, ic in ipairs(E.ics) do um(ic) end
    E.ics = {}
    if P.valid(pawn) then um(P.safe(function() return pawn.InteractComponent end)) end
end
function U.cursorAplicar()                                     -- troca de modo com o menu aberto
    if not P.menu.aberto then return end
    P.noJogo(function()
        local pc = controle()
        if P.valid(pc) then cursorModo(pc, true) end
    end)
end
-- chamada ~1x/s pelo controle com o menu aberto: outro mod pode ter escondido o cursor ou devolvido o do jogo
function U.cursorGarantir()
    local pc = controle()
    if not P.valid(pc) then return end
    local corrigiu
    if P.safe(function() return pc.bShowMouseCursor end) ~= true then pcall(function() pc.bShowMouseCursor = true end); corrigiu = "cursor" end
    -- o jogo (uma tela dele abrindo/fechando, ex.: Start) zera por baixo do menu as travas do personagem: sem isto o
    -- personagem anda/gira com o menu aberto e o jogo volta a tratar direcional e botoes como seus
    if P.safe(function() return pc:IsMoveInputIgnored() end) == false then if pcall(function() pc:SetIgnoreMoveInput(true) end) then E.move = E.move + 1 end; corrigiu = (corrigiu and corrigiu .. "+" or "") .. "movimento" end
    if P.safe(function() return pc:IsLookInputIgnored() end) == false then if pcall(function() pc:SetIgnoreLookInput(true) end) then E.look = E.look + 1 end; corrigiu = (corrigiu and corrigiu .. "+" or "") .. "camera" end
    do   -- a interacao com estruturas voltou (personagem novo / o jogo mexeu): trava de novo
        local pawn = P.safe(function() return pc.Pawn end)
        local ic = P.valid(pawn) and P.safe(function() return pawn.InteractComponent end) or nil
        if P.valid(ic) and P.safe(function() return ic:IsEnableInteract() end) == true and travarInteracao(pawn) and not U._logInteracao then
            U._logInteracao = true
            P.log("entrada: interacao com estruturas estava liberada com o menu aberto (travada de novo)")
        end
    end
    if corrigiu then
        U.corrigidoEm = os.clock()
        if P.devCerco then P.log("entrada: o jogo mexeu na entrada com o menu aberto (" .. corrigiu .. "); reaplicado") end
    end
    if P.cfg.cursor ~= "jogo" and P.num(P.safe(function() return pc.CurrentMouseCursor end)) ~= 0 then
        pcall(function() pc.CurrentMouseCursor = 0 end)
    end
end

-- devolve o mouse livre: reaplicar o modo de entrada (sem limpar as teclas) solta a captura do mouse do jogo
local function modoUIlivre(pc)
    local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    if P.valid(wbl) and not pcall(function() wbl:SetInputMode_GameAndUIEx(pc, nil, 0, false, false) end) then
        pcall(function() wbl:SetInputMode_GameAndUIEx(pc, nil, 0, false) end)
    end
end
-- o clique do mouse faz o jogo capturar o mouse (cursor escondido): o cursor fica preso/volta ao ponto do clique.
-- Reaplicar o modo de entrada (sem limpar as teclas) devolve o mouse livre; chamada ao clicar, ao soltar e 1x/s.
-- Vale tambem com o overlay aberto (E.overlay): ao minimizar/restaurar a janela o jogo captura o mouse de novo e o
-- cursor do overlay fica preso no centro.
function U.mouseLivre()
    if not (P.menu.aberto or E.overlay) then return end
    P.noJogo(function()
        local pc = controle()
        if P.valid(pc) then modoUIlivre(pc) end
    end)
end

-- tecla de direcao "presa" (o jogo perdeu o soltar): reaplicar o modo de entrada COM limpeza das teclas apertadas
function U.soltarTeclas()
    if not P.menu.aberto then return end
    P.noJogo(function()
        local pc = controle()
        if not P.valid(pc) then return end
        local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        if P.valid(wbl) and not pcall(function() wbl:SetInputMode_GameAndUIEx(pc, nil, 0, false, true) end) then
            pcall(function() wbl:SetInputMode_GameAndUIEx(pc, nil, 0, false) end)
        end
    end)
end

-- menu aberto: o personagem para (sem andar, mirar, atacar ou abrir menus do jogo), o cursor aparece e o controle
-- continua sendo lido pelo mod. Vale para teclado, mouse e controle, nao importa como o menu foi aberto.
-- A trava vale SO enquanto a janela esta aberta: liberarEntrada() desfaz tudo, uma vez, e e chamada ao fechar E pelo vigia
-- do controle.lua a cada ciclo (~33 ms) se por qualquer motivo sobrar trava com a janela fechada.
-- Early access is only for the native overlay. Never call DisableInput early.
local WAIT_INPUT = 25
local probe = {}
local function identity()
    local pc = P.controle()
    if not P.valid(pc) then return end
    local ip, pawn = P.jogadorIP()
    if not P.valid(ip) or not P.valid(pawn) or not P.valid(pc.Pawn) then return end
    local a,b = pc:GetAddress(), pawn:GetAddress()
    if not a or a==0 or not b or b==0 or pc.Pawn:GetAddress()~=b then return end
    if not P.valid(pawn.InputComponent) then return end
    return tostring(a).."/"..tostring(b)
end
function U.sampleOverlay()
    if not P.overlayGameClock or P.carregando or not P.mundoDesde then probe={}; return end
    local age = P.t-P.mundoDesde
    if age>=WAIT_INPUT then return end
    if age<2 then probe={}; return end
    local key = P.safe(identity)
    if not key then probe={}; return end
    if probe.gen~=P.geracao or probe.key~=key then
        probe={gen=P.geracao,key=key,since=P.t}
    end
    probe.last=P.t
    if not probe.ready and P.t-probe.since>=2 then
        probe.ready=true
        P.log(string.format("StartupV1 F10 stable at %.2fs after warmup",age))
    end
end
local function aplicarEntrada()
    if not (P.menu.aberto or E.overlay) then return end         -- fechou antes de a chamada atrasada rodar: nada a travar
    local pc = controle()
    if not P.valid(pc) then return end
    hudDoJogo(false); E.hud = true
    pcall(function() pc.bShowMouseCursor = true end); E.cursor = true
    cursorModo(pc, true)
    if E.ativa then return end                                   -- ja travado (abriu de novo sem fechar): so cursor e HUD
    local pawn = P.safe(function() return pc.Pawn end)
    local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
    travarInteracao(pawn)
    if pcall(function() pc:SetIgnoreLookInput(true) end) then E.look = E.look + 1 end
    if pcall(function() pc:SetIgnoreMoveInput(true) end) then E.move = E.move + 1 end
    if P.valid(wbl) and not pcall(function() wbl:SetInputMode_GameAndUIEx(pc, nil, 0, false) end) then
        pcall(function() wbl:SetInputMode_GameAndUIEx(pc, nil, 0) end)
    end
    if E.overlay and (not P.mundoDesde or P.t-P.mundoDesde<WAIT_INPUT) then
        P.log("StartupV1 early overlay: skip DisableInput")
    elseif P.cfg and P.cfg.semDisableInput then
        if not U._logSemDI then U._logSemDI = true; P.log("entrada: DisableInput desligado (o jogo caiu nele antes); ficam as travas de movimento, camera e interacao") end
    else
        marcaEntrada(true)
        E.inputOff = true
        P.log("entrada: DisableInput do controlador")
        pcall(function() pc:DisableInput(pc) end)
        -- so mexe no personagem se ele ainda tem componente de entrada valido (um ponteiro velho derruba o jogo aqui)
        local icPawn = P.valid(pawn) and P.safe(function() return pawn.InputComponent end) or nil
        if P.valid(icPawn) then
            P.log("entrada: DisableInput do personagem")
            pcall(function() pawn:DisableInput(pc) end)
            E.pawn = pawn
        else
            P.log("entrada: personagem sem componente de entrada valido; DisableInput dele pulado")
        end
        marcaEntrada(false)
    end
    E.ativa = true
end
local function liberarEntrada(motivo, forcar)
    if P.menu.aberto then return end                             -- abriu de novo: quem manda e o aplicarEntrada
    if not (E.ativa or E.hud or E.cursor or E.move > 0 or E.look > 0 or #E.ics > 0) then return end
    -- Esc: o jogo abre a tela dele no mesmo instante. A liberacao espera esse tempo (so a chamada atrasada da propria Esc passa)
    if U.escLiberaEm and os.clock() < U.escLiberaEm and not forcar then return end
    local porEsc = forcar and motivo == "esc"
    local pc = controle()
    if E.hud then hudDoJogo(true); E.hud = false end
    if not P.valid(pc) then return end                           -- sem controlador (carregando mapa): o vigia tenta de novo
    destravarInteracao(P.safe(function() return pc.Pawn end))
    local function cursorFora(esconder)
        if E.cursor then
            if esconder then pcall(function() pc.bShowMouseCursor = false end) end
            cursorModo(pc, false)
            E.cursor = false
        end
    end
    if not porEsc then cursorFora(true) end
    for _ = 1, E.look do pcall(function() pc:SetIgnoreLookInput(false) end) end
    for _ = 1, E.move do pcall(function() pc:SetIgnoreMoveInput(false) end) end
    E.look, E.move = 0, 0
    local telaDoJogo = false
    if porEsc then
        -- se ainda sobra trava de movimento depois de soltar as do mod, o jogo abriu uma tela dele: cursor e modo de entrada ficam com ele
        telaDoJogo = P.safe(function() return pc:IsMoveInputIgnored() end) == true
        cursorFora(not telaDoJogo)
        P.log("entrada: Esc fechou o menu do mod" .. (telaDoJogo and " (o jogo abriu uma tela dele: cursor e modo de entrada ficam com ele)" or ""))
    end
    if E.ativa then
        local wbl = StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        if P.valid(wbl) and not telaDoJogo then pcall(function() wbl:SetInputMode_GameOnly(pc, true) end) end
        if E.inputOff then                                       -- so desfaz o DisableInput se ele foi aplicado
            pcall(function() pc:EnableInput(pc) end)
            local pawn = P.safe(function() return pc.Pawn end)
            if P.valid(E.pawn) then pcall(function() E.pawn:EnableInput(pc) end) end
            if E.pawn and P.valid(pawn) and pawn ~= E.pawn then pcall(function() pawn:EnableInput(pc) end) end
            E.inputOff = false
        end
        E.ativa, E.pawn = false, nil
    end
    if motivo then P.log("entrada: travas do menu do mod liberadas (" .. motivo .. ")") end
end
U.liberarEntrada = liberarEntrada

-- Restaura o HUD do jogo (WBP_PalHUDLayout_C) depois de um Revive direto do mod (conquerer.lua): no estado de morte o
-- jogo esconde o HUD (opacidade/visibilidade) e so o mostra de volta no fluxo normal de respawn, que o Revive direto
-- nao passa. Nao mexe se o menu do mod ou o overlay estiverem abertos (ai o HUD fica escondido de proposito).
-- Diagnostico: na primeira chamada registra as funcoes do PalHUDService e tenta ShowHUD/SetHUDVisible se existirem.
local hudSvcNomes = nil
function U.hudJogoRestaurar(rotulo)
    if P.menu.aberto or E.overlay then return false end
    local mudou = false
    if not P.valid(layoutHUD) then layoutHUD = P.safe(function() return FindFirstOf("WBP_PalHUDLayout_C") end) end
    local w = layoutHUD
    if not P.valid(w) then
        for _, o in ipairs(P.safe(function() return FindAllOf("WBP_PalHUDLayout_C") end) or {}) do
            local nm = tostring(P.safe(function() return o:GetFullName() end) or "")
            if P.valid(o) and not nm:find("Default__", 1, true) then layoutHUD = o; w = o; break end
        end
    end
    local antes, depois = "sem widget", "sem widget"
    if P.valid(w) then
        local function est()
            return string.format("op=%s vis=%s", tostring(P.num(P.safe(function() return w:GetRenderOpacity() end))),
                tostring(P.num(P.safe(function() return w:GetVisibility() end))))
        end
        antes = est()
        local op = P.num(P.safe(function() return w:GetRenderOpacity() end))
        local vis = P.num(P.safe(function() return w:GetVisibility() end))
        if op and op < 0.999 then pcall(function() w:SetRenderOpacity(1.0) end); mudou = true end
        if vis == 1 or vis == 2 then pcall(function() w:SetVisibility(4) end); mudou = true end   -- Collapsed/Hidden -> SelfHitTestInvisible
        depois = est()
    end
    E.hud = false
    local svcInfo = "nao encontrado"
    local svc = P.safe(function() return FindFirstOf("PalHUDService") end)
    if P.valid(svc) then
        if not hudSvcNomes then
            local nomes = {}
            pcall(function() svc:GetClass():ForEachFunction(function(f) if #nomes < 90 then nomes[#nomes + 1] = f:GetFName():ToString() end end) end)
            hudSvcNomes = table.concat(nomes, ",")
            P.log("entrada: PalHUDService funcoes: " .. (hudSvcNomes ~= "" and hudSvcNomes or "(nenhuma lida)"))
        end
        local tem = {}
        for nm in string.gmatch(hudSvcNomes or "", "[^,]+") do tem[nm] = true end
        local feito = {}
        for _, nm in ipairs({ "ShowHUD", "ShowHud", "SetHUDVisible", "SetHudVisible" }) do
            if tem[nm] then
                local okc = pcall(function() if nm:find("Show") then svc[nm](svc) else svc[nm](svc, true) end end)
                feito[#feito + 1] = nm .. "=" .. tostring(okc)
                if okc then mudou = true end
            end
        end
        svcInfo = #feito > 0 and table.concat(feito, " ") or "sem ShowHUD/SetHUDVisible"
    end
    if mudou or rotulo then
        P.log(string.format("entrada: HUD do jogo restaurado (%s): %s -> %s; servico: %s", tostring(rotulo or "?"), antes, depois, svcInfo))
    end
    return mudou
end

local function modoEntrada(abrindo, overlay)
    if overlay then
        -- menu do overlay ImGui: as mesmas travas do menu do mod (camera, movimento, cursor, HUD), sem abrir a janela em canvas
        P.log("entrada: overlay " .. (abrindo and "aberto" or "fechado") .. " (travas de camera/movimento/cursor)")
        P.noJogo(function()
            if abrindo then
                local ja = E.overlay
                E.overlay = true; aplicarEntrada()
                -- overlay ja estava aberto e o C++ reenviou o pedido (janela restaurada do minimizado): o jogo pode ter
                -- capturado o mouse de novo; reaplicar o modo de entrada devolve o cursor ao jogador
                if ja then local pc = controle(); if P.valid(pc) then modoUIlivre(pc) end end
            else E.overlay = false; liberarEntrada("overlay") end
        end)
        return
    end
    P.log("entrada: menu do mod " .. (abrindo and "aberto" or "fechado") .. " (o mod so mexe no cursor aqui)")
    if not abrindo and U.escLiberaEm and os.clock() < U.escLiberaEm and type(ExecuteWithDelay) == "function" then
        ExecuteWithDelay(750, function() P.noJogo(function() liberarEntrada("esc", true) end) end)
        return
    end
    P.noJogo(function()
        if abrindo then aplicarEntrada() else liberarEntrada() end
    end)
end

U.modoEntrada = modoEntrada
-- O jogo caiu (ACCESS_VIOLATION no DisableInput do personagem) duas vezes ao abrir o menu poucos segundos depois de carregar o mundo:
-- o personagem ainda esta sendo criado/possuido. O menu so abre depois de 25 s de jogo no mundo.
local ESPERA_MENU = WAIT_INPUT
function U.pronto(overlay)
    if P.carregando then return false end
    if overlay then
        if not P.mundoDesde then return false end
        if P.t-P.mundoDesde>=WAIT_INPUT then return true end
        return probe.gen==P.geracao and probe.ready==true and P.t-probe.last<=0.5
    end
    local desde = P.mundoDesde
    if desde and (P.t - desde) < ESPERA_MENU then
        local sec=math.ceil(ESPERA_MENU - (P.t - desde))
        local m={kind="system",phase="load",key="loading_world"}
        local lang=P.i18n and P.i18n.carregado
        if lang=="ru" then m.title="Загрузка мира";m.body="Меню откроется через";m.timer=sec.." с"
        elseif lang=="en" then m.title="Loading the world";m.body="Menu opens in";m.timer=sec.." s" end
        pcall(P.aviso, P.TF("Loading the world... menu opens in %d s", sec), 3, true,m)
        return false
    end
    return true
end
function U.abrir()
    if not U.pronto() then return end
    U.torre = false
    U.glad = false
    P.menu.aberto = true
    pcall(U.montar)
    U.modoEntrada(true)
end
-- Esc com o menu aberto: fecha o menu do mod e deixa o jogo tratar a Esc dele sem o mod brigar pela entrada (a liberacao espera 0,75 s)
function U.escFechar()
    if not P.menu.aberto then return end
    U.escEm = os.clock(); U.escLiberaEm = U.escEm + 0.7
    U.fechar()
end
function U.fechar()
    if P.bases then P.bases.digitando = nil end
    P.menu.aberto = false
    U.torre = false
    U.glad = false
    U.modoEntrada(false)
end
