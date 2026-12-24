-- Desenho na tela: a janela (ui.lua) e os avisos. Usa o ReceiveDrawHUD do HUD do jogo.
-- Fora do menu e sem aviso o callback sai na primeira linha (custo zero na pratica).
-- Cores e fonte sao preparadas UMA vez; a janela e uma lista pronta (ui.lua), o frame so percorre a lista.
local P = PWE
do local okI, eI = pcall(require, "i18n"); if not okI then P.log("i18n: ERRO ao carregar o modulo: " .. tostring(eI)) end end   -- idiomas (Scripts/idiomas/<codigo>.lua): sem arquivo de idioma P.T devolve o proprio texto (nada muda)
local function TT(s) local f = P.T; if f then local ok, r = pcall(f, s); if ok and r ~= nil then return r end end return s end
local HOOK = "/Game/Pal/Blueprint/UI/BP_PalHUD_InGame.BP_PalHUD_InGame_C:ReceiveDrawHUD"

local preId, postId = nil, nil
local avisoHook = false
local tentativa = -100
local ultimaBatida = 0
local relogioHud = 0
local fonte, cor = nil, nil
local VW, VH = nil, nil
local S, OX, OY = 1, 0, 0           -- escala e canto da janela na tela (pixels)
local wll = nil
P.mouse = { x = -1, y = -1 }        -- mouse em coordenadas da janela

-- Fonte da interface. Latim/cirilico: Roboto da engine. Chines/japones/coreano: a Roboto nao tem os ideogramas, entao se procura entre as
-- fontes carregadas do jogo uma que cubra o idioma (nomes que lembram CJK); sem achar, mantem a Roboto (a engine ainda pode
-- completar com a fonte de reserva dela). A escolha fica no log (ui: fonte ...) para ajustar a lista abaixo se preciso.
local CJK_PADROES = {
    ["zh-Hans"] = { "hans", "schinese", "simplified", "cjksc", "notosanssc", "sourcehansanssc", "yahei", "heiti", "chinese", "cjk" },
    ["ja"]      = { "japan", "cjkjp", "notosansjp", "sourcehansansjp", "gothic", "kosugi", "meiryo", "cjk" },
    ["ko"]      = { "korea", "hangul", "cjkkr", "notosanskr", "sourcehansanskr", "malgun", "nanum", "gothic", "cjk" },
    ["zh-Hant"] = { "hant", "tchinese", "traditional", "cjktc", "notosanstc", "sourcehansanstc", "jhenghei", "mingliu", "chinese", "cjk" },
}
local CJK_CAMINHOS = {
    ["zh-Hans"] = { "/Game/Pal/Font/NotoSansSC-Regular_Font.NotoSansSC-Regular_Font", "/Game/Pal/Font/Ft_PalDefaultFont_SC.Ft_PalDefaultFont_SC" },
    ["ja"]      = { "/Game/Pal/Font/NotoSansJP-Regular_Font.NotoSansJP-Regular_Font", "/Game/Pal/Font/Ft_PalDefaultFont_JA.Ft_PalDefaultFont_JA" },
    ["ko"]      = { "/Game/Pal/Font/NotoSansKR-Regular_Font.NotoSansKR-Regular_Font", "/Game/Pal/Font/Ft_PalDefaultFont_KO.Ft_PalDefaultFont_KO" },
    ["zh-Hant"] = { "/Game/Pal/Font/NotoSansTC-Regular_Font.NotoSansTC-Regular_Font", "/Game/Pal/Font/Ft_PalDefaultFont_TC.Ft_PalDefaultFont_TC" },
}
local fonteIdioma, fonteIdiomaDe, fonteTent = nil, nil, 0
local function acharFonteCJK(cod)
    local pads = CJK_PADROES[cod]
    if not pads then return nil end
    local lista = P.safe(function() return FindAllOf("Font") end)
    local nomes, escolhida = {}, nil
    if type(lista) == "table" then
        for _, f in ipairs(lista) do
            if P.valid(f) then
                local nm = P.safe(function() return f:GetFullName() end)
                nm = type(nm) == "string" and nm or tostring(nm)
                nomes[#nomes + 1] = nm
                local baixo = nm:lower():gsub("[^%a%d]", "")
                if not escolhida then
                    for _, pd in ipairs(pads) do if baixo:find(pd, 1, true) then escolhida = f; break end end
                end
            end
        end
    end
    if not escolhida and type(LoadAsset) == "function" then
        for _, caminho in ipairs(CJK_CAMINHOS[cod] or {}) do
            pcall(LoadAsset, caminho)
            local f = P.safe(function() return StaticFindObject(caminho) end)
            if P.valid(f) then escolhida = f; break end
        end
    end
    if not P.cfg or P.cfg.i18nLog or fonteTent <= 1 then
        P.log("ui: fontes carregadas (" .. #nomes .. "): " .. table.concat(nomes, " | "):sub(1, 1800))
    end
    return escolhida
end

-- As fontes (Roboto, Anton, CJK) ficam guardadas, mas o objeto de fonte pode deixar de existir quando o mundo e recarregado
-- (a Anton e carregada por LoadAsset e o coletor de lixo do jogo a libera). Desenhar texto com o ponteiro velho derruba o jogo
-- (ACCESS_VIOLATION dentro de HUD:DrawText, no primeiro menu aberto depois de reentrar no mundo). Por isso toda troca de mundo
-- esquece as fontes e, a cada uso, a fonte guardada e conferida antes de ser entregue ao DrawText.
local fonteTitulo, tentativasTitulo = nil, 0
local geracaoFontes = nil
local function renovarFontes()
    if geracaoFontes == P.geracao then return end
    geracaoFontes = P.geracao
    fonte, fonteIdioma, fonteTent = nil, nil, 0
    fonteTitulo, tentativasTitulo = nil, 0
end

local function pegarFonte()
    renovarFontes()
    local I = P.i18n
    local cod = I and I.carregado or "en"
    if cod ~= fonteIdiomaDe then
        fonteIdiomaDe, fonteIdioma, fonteTent = cod, nil, 0
    end
    if CJK_PADROES[cod] then
        if fonteIdioma and P.valid(fonteIdioma) then return fonteIdioma end
        fonteIdioma = nil
        if fonteTent < 3 then
            fonteTent = fonteTent + 1
            local f = acharFonteCJK(cod)
            if f then fonteIdioma = f; P.log("ui: fonte para " .. cod .. " = " .. tostring(P.safe(function() return f:GetFullName() end))); return f end
            if fonteTent == 3 then P.log("ui: nenhuma fonte CJK achada para " .. cod .. "; usando Roboto") end
        end
    end
    if fonte and P.valid(fonte) then return fonte end
    fonte = nil
    for _, caminho in ipairs({ "/Engine/EngineFonts/Roboto.Roboto", "/Game/Pal/Font/Ft_PalDefaultFont.Ft_PalDefaultFont" }) do
        local f = P.safe(function() return StaticFindObject(caminho) end)
        if P.valid(f) then fonte = f; return f end
    end
end

-- fonte de destaque do titulo: a Anton do proprio jogo (condensada, alta); se nao achar, a fonte comum
local function pegarFonteTitulo(padrao)
    renovarFontes()
    local cod = P.i18n and P.i18n.carregado or "en"
    if cod == "ru" or cod == "ja" or cod == "zh-Hans" or cod == "zh-Hant" or cod == "ko" then return padrao end   -- a Anton nao tem cirilico nem ideogramas
    if fonteTitulo and P.valid(fonteTitulo) then return fonteTitulo end
    if fonteTitulo then fonteTitulo, tentativasTitulo = nil, 0 end        -- a guardada sumiu: procura de novo
    if tentativasTitulo < 4 then
        tentativasTitulo = tentativasTitulo + 1
        local caminho = "/Game/Pal/Font/Anton-Regular_Font.Anton-Regular_Font"
        local f = P.safe(function() return StaticFindObject(caminho) end)
        if not P.valid(f) and type(LoadAsset) == "function" then
            pcall(LoadAsset, caminho)
            f = P.safe(function() return StaticFindObject(caminho) end)
        end
        if P.valid(f) then fonteTitulo = f; P.log("ui: fonte do titulo = Anton"); return f end
    end
    return padrao
end

-- estimativa de largura em pixels quando o GetTextSize nao funciona (nesta versao do UE4SS ele falha no parametro Out):
-- Roboto a escala 1.0 tem ~13.2 px; pesos aproximados por caractere (latinos, cirilicos e ideogramas)
local LARGOS = { ["m"] = 0.86, ["w"] = 0.74, ["M"] = 0.84, ["W"] = 0.92, ["\208\150"] = 0.86, ["\208\168"] = 0.84, ["\208\169"] = 0.88, ["\208\174"] = 0.82 }
local ESTREITOS = { ["i"] = 0.26, ["l"] = 0.26, ["j"] = 0.28, ["t"] = 0.34, ["f"] = 0.32, ["r"] = 0.36, ["."] = 0.28, [","] = 0.28, [":"] = 0.28, [";"] = 0.28,
    ["'"] = 0.2, ["!"] = 0.28, ["|"] = 0.28, ["("] = 0.32, [")"] = 0.32, [" "] = 0.28, ["-"] = 0.34, ["I"] = 0.28, ["/"] = 0.36 }
local function estLargura(txt, esc)
    local soma, i, n = 0, 1, #txt
    while i <= n do
        local b = txt:byte(i)
        local l = b < 0x80 and 1 or (b < 0xE0 and 2 or (b < 0xF0 and 3 or 4))
        local ch = txt:sub(i, i + l - 1)
        local w
        if l == 1 then
            if LARGOS[ch] then w = LARGOS[ch] elseif ESTREITOS[ch] then w = ESTREITOS[ch]
            elseif b >= 48 and b <= 57 then w = 0.5 elseif b >= 65 and b <= 90 then w = 0.62 else w = 0.5 end
        elseif l == 2 then w = 0.54 else w = 1.0 end           -- cirilico ~0.54 em; CJK ~1.0 em
        soma = soma + w
        i = i + l
    end
    return soma * 13.2 * esc
end

-- largura/altura de um texto em pixels (AHUD::GetTextSize); em cache. nil se a leitura nao funcionar neste jogo.
local medidas, medirLog = {}, 0
local geracaoMedidas = nil
local function medir(hud, txt, f, esc)
    if geracaoMedidas ~= P.geracao then geracaoMedidas = P.geracao; medidas = {} end      -- a chave usa o endereco da fonte: mundo novo, cache novo
    local ch = txt .. "|" .. tostring(f) .. "|" .. string.format("%.3f", esc)
    local m = medidas[ch]
    if m ~= nil then return m[1], m[2] end
    local ok, a, b = pcall(function() return hud:GetTextSize(txt, 0.0, 0.0, f, esc) end)
    local w, h = nil, nil
    if ok then w, h = P.num(a), P.num(b) end
    if medirLog < 3 then
        medirLog = medirLog + 1
        P.log("ui: GetTextSize('" .. txt .. "', esc " .. string.format("%.2f", esc) .. ") ok=" .. tostring(ok) .. " -> " .. tostring(w) .. " x " .. tostring(h) .. (ok and "" or (" (" .. tostring(a) .. ")")))
    end
    if w and h and w > 0 and h > 0 then medidas[ch] = { w, h } else medidas[ch] = { false, false } end
    local r = medidas[ch]
    return r[1] or nil, r[2] or nil
end

-- texto centralizado: { "tc", cor, centroX, y, escala, texto, "titulo"|nil, alturaAlvo }
local function desenharCentrado(hud, e, fPadrao, c)
    local f = (e[7] == "titulo") and pegarFonteTitulo(fPadrao) or fPadrao
    local esc = e[5] * S
    local w, h = nil, nil
    if e[8] then
        local w1, h1 = medir(hud, e[6], f, 1.0)             -- tamanho natural: ajusta a escala para a altura pedida
        if w1 and h1 then esc = (e[8] * S) / h1 end
    end
    w, h = medir(hud, e[6], f, esc)
    if not w then w = estLargura(e[6], esc) end             -- sem medicao do jogo: estimativa pela largura dos caracteres
    hud:DrawText(e[6], c, OX + e[3] * S - w / 2, OY + e[4] * S, f, esc, false)
end

-- paleta "Aurora": fundo azul-noite, cartoes mais claros, acento ciano -> violeta. Todas as cores ficam em numero
-- (corNum) para gerar os degrades; os objetos Color do jogo sao criados uma vez em prepararCores.
local mkColor, corNum = nil, nil
local gradCache = {}
local function corGrad(a, b, t)          -- cor intermediaria entre duas cores da paleta (cache por par)
    local k = a .. ">" .. b
    local lista = gradCache[k]
    if not lista then
        local ca, cb = corNum and corNum[a], corNum and corNum[b]
        if not ca or not cb or not mkColor then return nil end
        lista = {}
        for i = 0, 8 do
            local f = i / 8
            lista[i] = mkColor(ca[1] + (cb[1] - ca[1]) * f, ca[2] + (cb[2] - ca[2]) * f, ca[3] + (cb[3] - ca[3]) * f, (ca[4] or 1) + ((cb[4] or 1) - (ca[4] or 1)) * f)
        end
        gradCache[k] = lista
    end
    return lista[math.floor(t * 8 + 0.5)]
end

local function prepararCores()
    local m = P.safe(function() return StaticFindObject("/Script/Engine.Default__KismetMathLibrary") end)
    if not P.valid(m) then return end
    local function c(r, g, b, a) return P.safe(function() return m:MakeColor(r, g, b, a or 1.0) end) end
    local defs = {
        fundo = { 0.027, 0.043, 0.086, 0.985 }, fundo2 = { 0.043, 0.071, 0.133, 0.94 }, lateral = { 0.047, 0.078, 0.149, 0.97 },
        cabecalho = { 0.039, 0.063, 0.125, 1.0 }, cabecalho2 = { 0.047, 0.078, 0.157, 1.0 }, cabecalho3 = { 0.039, 0.067, 0.133, 1.0 }, cabecalho4 = { 0.031, 0.051, 0.102, 1.0 },
        faixa = { 0.055, 0.090, 0.161, 1.0 }, cartao = { 0.063, 0.102, 0.188, 1.0 }, cartao2 = { 0.086, 0.137, 0.247, 1.0 },
        ouro = { 0.208, 0.886, 1.0, 1.0 }, ouro2 = { 0.608, 0.482, 1.0, 1.0 }, borda = { 0.133, 0.188, 0.310, 1.0 }, bordaOn = { 0.208, 0.886, 1.0, 1.0 },
        bordaJanela = { 0.165, 0.227, 0.373, 1.0 }, ouroEscuro = { 0.114, 0.310, 0.420, 1.0 }, ouroClaro = { 0.722, 0.945, 1.0, 1.0 }, tituloOuro = { 0.918, 0.988, 1.0, 1.0 },
        sombraTxt = { 0.0, 0.0, 0.0, 0.75 }, botao = { 0.071, 0.114, 0.212, 1.0 }, botao2 = { 0.094, 0.157, 0.290, 1.0 }, botaoOn = { 0.208, 0.886, 1.0, 1.0 }, botaoOn2 = { 0.357, 0.549, 1.0, 1.0 },
        abaOn = { 0.086, 0.137, 0.247, 1.0 }, hover = { 0.208, 0.886, 1.0, 0.09 }, trilho = { 0.106, 0.153, 0.251, 1.0 },
        titulo = { 0.624, 0.914, 1.0, 1.0 }, texto = { 0.949, 0.957, 1.0, 1.0 }, textoSuave = { 0.553, 0.608, 0.780, 1.0 }, textoEscuro = { 0.024, 0.063, 0.122, 1.0 },
        info = { 0.561, 0.706, 1.0, 1.0 }, rank = { 0.486, 0.545, 0.710, 1.0 }, aviso = { 0.616, 0.961, 0.769, 1.0 },
        verde = { 0.435, 0.941, 0.671, 1.0 }, vermelho = { 1.0, 0.424, 0.522, 1.0 }, azul = { 0.349, 0.722, 1.0, 1.0 },
        g1 = { 0.608, 0.482, 1.0, 1.0 }, g2 = { 1.0, 0.706, 0.333, 1.0 }, g3 = { 0.435, 0.941, 0.671, 1.0 },
        celula = { 0.051, 0.086, 0.149, 1.0 }, celulaMarcada = { 0.082, 0.161, 0.290, 1.0 },
        preto = { 0.0, 0.0, 0.0, 1.0 }, branco = { 1.0, 1.0, 1.0, 1.0 }, glow = { 0.208, 0.886, 1.0, 0.30 }, foco = { 0.208, 0.886, 1.0, 0.12 },
        sombra1 = { 0.027, 0.043, 0.086, 0.88 }, sombra2 = { 0.027, 0.043, 0.086, 0.45 },
        halo = { 0.208, 0.886, 1.0, 0.035 }, halo2 = { 0.208, 0.886, 1.0, 0.06 }, chip = { 0.063, 0.102, 0.188, 0.95 },
    }
    local t = {}
    for k, v in pairs(defs) do
        local col = c(v[1], v[2], v[3], v[4])
        if col == nil then return end
        t[k] = col
    end
    mkColor = c; corNum = defs; gradCache = {}
    cor = t
end

-- retangulo arredondado solido: cantos em degraus (poucos DrawRect por caixa) e faixa central cheia
local function rrFill(hud, c, x, y, w, h, raio)
    local X, Y, W, H = OX + x * S, OY + y * S, w * S, h * S
    if W <= 0 or H <= 0 then return end
    local R = math.min((raio or 0) * S, W / 2, H / 2)
    if R < 0.8 then hud:DrawRect(c, X, Y, W, H); return end
    local nb = R <= 10 and 3 or (R <= 18 and 4 or 5)
    local bh = R / nb
    if H - 2 * R > 0 then hud:DrawRect(c, X, Y + R, W, H - 2 * R) end
    for i = 0, nb - 1 do
        local d = (i + 1) * bh
        local inset = R - math.sqrt(math.max(0, R * R - (R - d) * (R - d)))
        hud:DrawRect(c, X + inset, Y + i * bh, W - 2 * inset, bh + 0.5)
        hud:DrawRect(c, X + inset, Y + H - (i + 1) * bh, W - 2 * inset, bh + 0.5)
    end
end

-- retangulo arredondado com degrade vertical entre duas cores da paleta (faixas horizontais)
local function rrGrad(hud, nomeA, nomeB, x, y, w, h, raio)
    local X, Y, W, H = OX + x * S, OY + y * S, w * S, h * S
    if W <= 0 or H <= 0 then return end
    local R = math.min((raio or 0) * S, W / 2, H / 2)
    local n = H < 10 * S and 3 or 6
    for j = 0, n - 1 do
        local y0, y1 = j * H / n, (j + 1) * H / n
        local c = corGrad(nomeA, nomeB, (j + 0.5) / n) or cor[nomeA] or cor.ouro
        local inset = 0
        if R >= 0.8 then
            local cy = (y0 + y1) / 2
            local dy = math.max(0, R - cy, R - (H - cy))
            if dy > 0 then inset = R - math.sqrt(math.max(0, R * R - dy * dy)) end
        end
        hud:DrawRect(c, X + inset, Y + y0, W - 2 * inset, (y1 - y0) + 0.5)
    end
end

-- mouse: posicao no viewport (unidades do Slate) x escala do viewport = pixels da tela
local function lerMouse()
    local pc = P.controle()
    if not P.valid(pc) then return end
    if not P.valid(wll) then wll = P.safe(function() return StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary") end) end
    if not P.valid(wll) then return end
    local v = P.safe(function() return wll:GetMousePositionOnViewport(pc) end)
    local esc = P.num(P.safe(function() return wll:GetViewportScale(pc) end)) or 1.0
    local x, y = v and P.num(P.safe(function() return v.X end)), v and P.num(P.safe(function() return v.Y end))
    if x and y then
        P.mouse.x, P.mouse.y = (x * esc - OX) / S, (y * esc - OY) / S
        P.mouse.ok = true
    end
end

-- seta do cursor: { deslocamento x, largura } por linha, ponta em (0,0)
local CURSOR = {}
for i = 0, 11 do CURSOR[#CURSOR + 1] = { 0, math.floor(i * 0.72) + 1 } end
for _ = 1, 5 do CURSOR[#CURSOR + 1] = { 1, 3 } end

local function desenharJanela(hud, f)
    local U = P.ui
    local base = (VH and VH > 0) and (VH / 1080) or 1.0
    S = base * (P.cfg.escala or 1.0)
    local WW, WH = U.WW or U.W, U.WH or U.H          -- tamanho real da janela (o conteudo das abas usa U.W x U.H como projeto)
    if VW and WW * S > VW - 20 then S = (VW - 20) / WW end
    if VH and WH * S > VH - 20 then S = math.min(S, (VH - 20) / WH) end
    OX = VW and (VW - WW * S) / 2 or 40
    OY = VH and (VH - WH * S) / 2 or 40
    local lista = U.lista
    for i = 1, #lista do
        local e = lista[i]
        local tp = e[1]
        if tp == "r" then
            hud:DrawRect(cor[e[2]] or cor.texto, OX + e[3] * S, OY + e[4] * S, e[5] * S, e[6] * S)
        elseif tp == "rr" then
            rrFill(hud, cor[e[2]] or cor.texto, e[3], e[4], e[5], e[6], e[7])
        elseif tp == "g" then
            rrGrad(hud, e[2], e[8] or e[2], e[3], e[4], e[5], e[6], e[7])
        elseif tp == "tc" then
            local c = cor[e[2]] or cor.texto
            desenharCentrado(hud, e, f, c)
        else
            local c = cor[e[2]] or cor.texto
            local esc = e[5] * S
            if e[7] and P.i18n and P.i18n.tabela then
                -- idioma carregado: texto mais largo que o botao/aba encolhe para caber (minimo 60%); calculado uma vez por texto e escala
                if e[8] ~= S then
                    e[8], e[9] = S, esc
                    local w1 = medir(hud, e[6], f, esc)
                    if not w1 then w1 = estLargura(e[6], esc) end
                    if w1 and w1 > e[7] * S then e[9] = math.max(esc * (e[7] * S) / w1, esc * 0.6) end
                end
                esc = e[9]
            end
            hud:DrawText(e[6], c, OX + e[3] * S, OY + e[4] * S, f, esc, false)
        end
    end
    -- destaque sob o mouse + cursor do mod (so no modo mouse: com o controle em uso o destaque dourado e o cursor)
    lerMouse()
    local mx, my, areas = P.mouse.x, P.mouse.y, U.areas
    local Cc = P.controleUI
    local modoPad = Cc and Cc.visivel
    local sobre = false
    for i = #areas, 1, -1 do
        local a = areas[i]
        if not a[6] and mx >= a[1] and mx <= a[1] + a[3] and my >= a[2] and my <= a[2] + a[4] then
            if not modoPad then
                if a[7] and a[7] > 0 then rrFill(hud, cor.hover, a[1], a[2], a[3], a[4], a[7])
                else hud:DrawRect(cor.hover, OX + a[1] * S, OY + a[2] * S, a[3] * S, a[4] * S) end
            end
            sobre = true
            break
        end
    end
    if P.cfg.cursor ~= "jogo" and P.mouse.ok and not modoPad then
        local u = math.max(1.2, base * 1.5)
        local sx, sy = OX + mx * S, OY + my * S
        for i = 1, #CURSOR do                           -- contorno preto
            local w = CURSOR[i]
            hud:DrawRect(cor.preto, sx + (w[1] - 1) * u, sy + (i - 2) * u, (w[2] + 2) * u, 3 * u)
        end
        local miolo = sobre and cor.ouro or cor.branco
        for i = 1, #CURSOR do
            local w = CURSOR[i]
            hud:DrawRect(miolo, sx + w[1] * u, sy + (i - 1) * u, w[2] * u, u + 0.5)
        end
    end
end

-- painel do Seer's Eye (elmo): a direita da mira
local CORES_RANK = { [5] = "ouro", [4] = "g1", [3] = "info", [2] = "verde", [1] = "texto" }
local function corIV(v)
    if v >= 100 then return "ouro" elseif v >= 70 then return "verde" elseif v >= 50 then return "info" end
    return "vermelho"
end
local function desenharOlho(hud, f, a)
    local s = ((VH and VH > 0) and (VH / 1080) or 1.0) * (P.cfg.escala or 1.0)
    local w = 420 * s
    local h = (142 + math.max(1, #a.passivas) * 30) * s
    local x = (VW and VW / 2 or 640) + 70 * s
    local y = (VH and VH / 2 or 360) - h / 2
    hud:DrawRect(cor.ouro, x - 2 * s, y - 2 * s, w + 4 * s, h + 4 * s)
    hud:DrawRect(cor.fundo, x, y, w, h)
    hud:DrawText(string.format("%s  Lv %d   (%d m)", a.especie, a.nivel, a.metros), cor.titulo, x + 14 * s, y + 10 * s, f, 1.0 * s, false)
    -- status reais (nivel + IV + alfa + passivas), como o pal tem em combate
    local function milhar(v)
        local n = math.floor((v or 0) + 0.5)
        local str = tostring(n)
        while true do
            local novo, k = str:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
            str = novo
            if k == 0 then break end
        end
        return str
    end
    if a.hpReal or a.atkReal or a.defReal then
        local reais = { { "HP", a.hpReal }, { "ATK", a.atkReal }, { "DEF", a.defReal } }
        for i, r in ipairs(reais) do
            hud:DrawText(string.format("%s %s", r[1], r[2] and milhar(r[2]) or "?"), cor.texto, x + (14 + (i - 1) * 132) * s, y + 44 * s, f, 1.0 * s, false)
        end
    end
    local ivs = { { "IV HP", a.hp }, { "ATK", a.atk }, { "DEF", a.def } }
    for i, iv in ipairs(ivs) do
        hud:DrawText(string.format("%s %d", iv[1], iv[2]), cor[corIV(iv[2])], x + (14 + (i - 1) * 132) * s, y + 76 * s, f, 0.85 * s, false)
    end
    if #a.passivas == 0 then
        hud:DrawText(TT("(no passives)"), cor.textoSuave, x + 14 * s, y + 114 * s, f, 0.9 * s, false)
    end
    for i, p in ipairs(a.passivas) do
        hud:DrawText(p.nome, cor[CORES_RANK[p.rank] or "vermelho"], x + 14 * s, y + (84 + i * 30) * s, f, 0.95 * s, false)
    end
end

-- ------------------------------------------------------------------ HUD Aurora: placa de vidro arredondada com brilho parcial
-- Mesmo desenho do overlay (EdgeGlow): cantos arredondados em faixas (DrawRect), contorno fino e brilho na borda
-- esquerda -> canto superior esquerdo -> topo sumindo. Cores em tabela { R, G, B, A } para variar o alfa por faixa.
-- cor com alfa de verdade (FLinearColor via MakeColor, em cache; tabela Lua {R,G,B,A} perde o alfa no DrawLine/DrawRect do HUD)
local hCorCache = {}
local function hRgba(r, g, b, a)
    a = a or 1
    local aq = math.floor(a * 100 + 0.5) / 100
    if not mkColor then return { R = r, G = g, B = b, A = aq } end
    local k = string.format("%.3f_%.3f_%.3f_%.2f", r, g, b, aq)
    local c = hCorCache[k]
    if c then return c end
    c = mkColor(r, g, b, aq)
    if not c then return { R = r, G = g, B = b, A = aq } end
    hCorCache[k] = c
    return c
end
-- cores sRGB (0..255, como no overlay/menu) -> linear: o HUD do jogo desenha em espaco linear (MakeColor converte p/ sRGB)
local function s2l(v) if v <= 0.04045 then return v / 12.92 end return ((v + 0.055) / 1.055) ^ 2.4 end
local function hRgb(r, g, b, a) return hRgba(s2l(r / 255), s2l(g / 255), s2l(b / 255), a) end
local hTemLinha = nil
local function hPodeLinha(hud)
    if hTemLinha == nil then
        local ok, v = pcall(function() return hud.DrawLine end)
        hTemLinha = ok and v ~= nil
    end
    return hTemLinha
end
local function hLinha(hud, x1, y1, x2, y2, c, th)
    if not hPodeLinha(hud) then return end
    pcall(hud.DrawLine, hud, x1, y1, x2, y2, c, th or 1)
end
local function hRrFill(hud, c, x, y, w, h, r)
    if w <= 0 or h <= 0 then return end
    r = math.max(0, math.min(r or 0, w * 0.5, h * 0.5))
    if r < 1 then hud:DrawRect(c, x, y, w, h); return end
    -- faixas de ~1 px; cada faixa usa o encosto mais largo (<1 px alem da curva, escondido sob a linha do contorno)
    local n = math.max(1, math.ceil(r))
    local st = r / n
    if h - 2 * r > 0.01 then hud:DrawRect(c, x, y + r, w, h - 2 * r) end
    for i = 0, n - 1 do
        local dy = (i + 1) * st
        local ins = r - math.sqrt(math.max(0, r * r - (r - dy) * (r - dy)))
        hud:DrawRect(c, x + ins, y + i * st, w - 2 * ins, st + 0.6)
        hud:DrawRect(c, x + ins, y + h - (i + 1) * st, w - 2 * ins, st + 0.6)
    end
end
-- contorno arredondado num unico passe: base fraca em toda a volta + brilho parcial (esquerda -> canto sup. esq. -> topo sumindo)
local function hRrFrame(hud, x, y, w, h, r, R, G, B, aBase, aGlow, span, th, nc)
    if not hPodeLinha(hud) then return end
    r = math.max(0, math.min(r or 0, w * 0.5, h * 0.5))
    nc = nc or 2
    local function seg(x1, y1, x2, y2, ag)
        local a = math.max(aBase, aGlow * ag)
        if a > 0.004 then hLinha(hud, x1, y1, x2, y2, hRgba(R, G, B, a), th) end
    end
    local yT, yB = y + r, y + h * 0.62
    if yB > yT + 1 then
        local ym = (yT + yB) * 0.5
        seg(x, yB, x, ym, 0.2125)
        seg(x, ym, x, yT, 0.6375)
    end
    local px, py = x, y + r
    for i = 0, nc - 1 do
        local a0 = math.pi + (i / nc) * math.pi * 0.5
        local a1 = math.pi + ((i + 1) / nc) * math.pi * 0.5
        local qx, qy = x + r + math.cos(a1) * r, y + r + math.sin(a1) * r
        seg(px, py, qx, qy, 0.85 + 0.15 * ((i + 0.5) / nc))
        px, py = qx, qy
    end
    local full = math.max(0, math.min(1, span or 0.55))
    local x1 = x + r + (w - r) * full
    local xa = x + r
    if x1 > x + r + 0.5 then
        local xm = x + r + (x1 - (x + r)) * 0.5
        seg(x + r, y, xm, y, 0.925)
        seg(xm, y, x1, y, 0.425)
        xa = x1
    end
    if x + w - r > xa + 0.5 then seg(xa, y, x + w - r, y, 0) end
    local function arc(cx, cy, a0)
        local ax, ay = cx + math.cos(a0) * r, cy + math.sin(a0) * r
        for i = 1, nc do
            local an = a0 + (math.pi * 0.5) * (i / nc)
            local bx, by = cx + math.cos(an) * r, cy + math.sin(an) * r
            seg(ax, ay, bx, by, 0)
            ax, ay = bx, by
        end
    end
    arc(x + w - r, y + r, -math.pi * 0.5)
    if y + h - r > y + r + 0.5 then seg(x + w, y + r, x + w, y + h - r, 0) end
    arc(x + w - r, y + h - r, 0)
    if x + w - r > x + r + 0.5 then seg(x + w - r, y + h, x + r, y + h, 0) end
    arc(x + r, y + h - r, math.pi * 0.5)
    if y + h - r > yB + 0.5 then seg(x, y + h - r, x, yB, 0) end
end

-- Icone "faisca Aurora" dos avisos: selo quadrado arredondado com degrade ciano -> violeta (linhas com recorte
-- arredondado) e uma estrela de 4 pontas branca no centro (cantos concavos, como a marca do painel).
local function hIconeAurora(hud, x, y, sz, a)
    local r = sz * 0.30
    local rows = math.max(8, math.ceil(sz / 1.6))
    local rh = sz / rows
    for i = 0, rows - 1 do
        local k = (i + 0.5) / rows
        local cy = (i + 0.5) * rh
        local dy = math.max(0, r - cy, r - (sz - cy))
        local ins = dy > 0 and (r - math.sqrt(math.max(0, r * r - dy * dy))) or 0
        hud:DrawRect(hRgb(53 + (155 - 53) * k, 226 + (123 - 226) * k, 255, 0.97 * a), x + ins, y + i * rh, sz - 2 * ins, rh + 0.6)
    end
    -- estrela: largura por linha = sw * (1 - |t|)^2 -> pontas finas em cima/baixo/esquerda/direita
    local cx, cy = x + sz * 0.5, y + sz * 0.5
    local sw, sh = sz * 0.66, sz * 0.66
    local n = math.max(10, math.ceil(sh / 1.4))
    local sth = sh / n
    for i = 0, n - 1 do
        local t = ((i + 0.5) / n) * 2 - 1
        local f = 1 - math.abs(t)
        local w = sw * f * f
        if w > 0.5 then
            hud:DrawRect(hRgb(255, 255, 255, 0.98 * a), cx - w * 0.5, cy - sh * 0.5 + i * sth, w, sth + 0.5)
        end
    end
    -- nucleo brilhante
    local c = sz * 0.13
    hRrFill(hud, hRgb(255, 255, 255, 0.98 * a), cx - c, cy - c, c * 2, c * 2, c)
end

-- ------------------------------------------------------------------ HUD "nucleo do dragao": avisos
-- Placa chanfrada (clip-path octogonal), aro em gradiente ouro -> teal, losango dourado com faisca escura,
-- brilho que varre a placa e barra de vida no rodape. O canvas do HUD so tem retangulo/linha/texto:
-- as formas saem de faixas horizontais (DrawRect) e o contorno de 8 seguimentos (DrawLine).
local function hChamferFill(hud, x, y, w, h, cut, c0, c1, a, step)
    if w <= 0 or h <= 0 then return end
    cut = math.max(0, math.min(cut or 0, w * 0.5, h * 0.5))
    step = step or 1.5
    local yy = 0
    while yy < h - 0.01 do
        local y1 = math.min(h, yy + step)
        local ym = (yy + y1) * 0.5
        local ins = 0
        if cut > 0 then
            if ym < cut then ins = cut - ym
            elseif ym > h - cut then ins = cut - (h - ym) end
        end
        local t = ym / h
        local c = hRgb(c0[1] + (c1[1] - c0[1]) * t, c0[2] + (c1[2] - c0[2]) * t, c0[3] + (c1[3] - c0[3]) * t, a)
        if w - 2 * ins > 0.5 then hud:DrawRect(c, x + ins, y + yy, w - 2 * ins, (y1 - yy) + 0.6) end
        yy = y1
    end
end

local function hChamferRim(hud, x, y, w, h, cut, a, th)
    if not hPodeLinha(hud) then return end
    local p = {
        { x + cut, y }, { x + w - cut, y }, { x + w, y + cut }, { x + w, y + h - cut },
        { x + w - cut, y + h }, { x + cut, y + h }, { x, y + h - cut }, { x, y + cut },
    }
    local col = {
        { 253, 230, 138, 0.85 }, { 251, 191, 36, 0.62 }, { 251, 191, 36, 0.55 }, { 45, 212, 191, 0.50 },
        { 45, 212, 191, 0.45 }, { 251, 191, 36, 0.50 }, { 251, 191, 36, 0.58 }, { 253, 230, 138, 0.85 },
    }
    for i = 1, 8 do
        local j = (i % 8) + 1
        local a0, a1 = col[i], col[j]
        local c = hRgb((a0[1] + a1[1]) * 0.5, (a0[2] + a1[2]) * 0.5, (a0[3] + a1[3]) * 0.5, ((a0[4] + a1[4]) * 0.5) * a)
        hLinha(hud, p[i][1], p[i][2], p[j][1], p[j][2], c, th)
    end
end

-- losango (quadrado girado 45 graus) preenchido em faixas, degrade vertical cTop -> cBot
local function hDiamondFill(hud, cx, cy, r, cTop, cBot, a, step)
    if r <= 0 then return end
    step = step or 1.6
    local y = -r
    while y < r - 0.001 do
        local y1 = math.min(r, y + step)
        local ym = (y + y1) * 0.5
        local hw = r - math.abs(ym)
        if hw > 0.4 then
            local t = (ym + r) / (2 * r)
            local c = hRgb(cTop[1] + (cBot[1] - cTop[1]) * t, cTop[2] + (cBot[2] - cTop[2]) * t, cTop[3] + (cBot[3] - cTop[3]) * t, a)
            hud:DrawRect(c, cx - hw, cy + y, hw * 2, (y1 - y) + 0.6)
        end
        y = y1
    end
end

-- faisca de 4 pontas (cantos concavos): largura por linha = size * (1 - |t|)^2
local function hSparkFill(hud, cx, cy, size, r, g, b, a)
    local n = 11
    local sth = size / n
    for i = 0, n - 1 do
        local t = ((i + 0.5) / n) * 2 - 1
        local f = 1 - math.abs(t)
        local w = size * f * f * 0.9
        if w > 0.5 then
            hud:DrawRect(hRgb(r, g, b, a), cx - w * 0.5, cy - size * 0.5 + i * sth, w, sth + 0.6)
        end
    end
end

local atlasSprites={
    frame={0,0,512,432},
    compass={520,0,94,71},
    wing={623,0,63,57},
    corner={700,1,17,17},
    siege={725,0,62,59},
    banner={520,80,395,65},
    revive={520,155,181,30},
    palrev={520,198,237,28},
    player={770,155,80,28},
    pals={879,155,73,23},
    raidtitle={520,248,317,36},
    raidruntime={520,363,317,36},
    ch0={520,305,28,24},
    ch1={553,305,21,23},
    ch2={586,305,26,23},
    ch3={619,305,26,29},
    ch4={652,305,26,29},
    ch5={685,305,25,28},
    ch6={718,305,26,29},
    ch7={751,305,23,28},
    ch8={784,305,27,29},
    ch9={817,305,26,29},
    ch10={850,305,20,37},
    ch11={883,305,17,21},
    ch12={916,305,29,21},
    ch13={949,305,34,21},
}

-- One cooked client-only UTexture2D. No disk reads, texture loads or UObject lookup in the draw loop.
local AA={tex=nil};P.atlasHudArt=AA
local white={R=1,G=1,B=1,A=1};local pivot={X=0,Y=0}
function AA.begin()
    AA.tex,AA.height=nil,512
    if P.mapa and P.mapa.atlasAsset then AA.tex,AA.height=P.mapa.atlasAsset();AA.height=AA.height or 512 end
end
function AA.slice(hud,k,x,y,w,h,ax,ay,aw,ah,c)
    local r=atlasSprites[k];if not AA.tex or not r or w<=0 or h<=0 then return false end
    -- Half-texel inset on exterior edges keeps adjacent sprites out under bilinear filtering.
    local u,v=(r[1]+ax+.22)/1024,(r[2]+ay+.22)/AA.height
    local ok=pcall(hud.DrawTexture,hud,AA.tex,x,y,w,h,u,v,(aw-.44)/1024,(ah-.44)/AA.height,c or white,2,1.0,false,0,pivot)
    if not ok then AA.tex=nil end
    return ok
end
function AA.image(hud,k,x,y,w,h,c)
    local r=atlasSprites[k];return r and AA.slice(hud,k,x,y,w,h,0,0,r[3],r[4],c)
end
function AA.w(k,h)local r=atlasSprites[k];return h*r[3]/r[4] end
function AA.frame(hud,x,y,w,h)
    local k=w/497
    local X=x-7*k;local Y=y-8*k
    local W=w+15*k;local H=h+16*k
    local a,b=80,36;local sx={0,a,512-b,512};local sy={0,a,432-b,432}
    local dx={X,X+a*k,X+W-b*k,X+W};local dy={Y,Y+a*k,Y+H-b*k,Y+H}
    for yy=1,3 do for xx=1,3 do if xx~=2 or yy~=2 then
        AA.slice(hud,"frame",dx[xx],dy[yy],dx[xx+1]-dx[xx],dy[yy+1]-dy[yy],sx[xx],sy[yy],sx[xx+1]-sx[xx],sy[yy+1]-sy[yy])
    end end end
end
function AA.banner(hud,x,y,w,h,c)
    local k=math.min(h/51,w/140);local xx=x-5*k;local yy=y-6*k;local ww=w+10*k;local hh=h+13*k
    local px=37*k
    AA.slice(hud,"banner",xx,yy,px,hh,0,0,37,65,c)
    AA.slice(hud,"banner",xx+px,yy,ww-2*px,hh,37,0,321,65,c)
    AA.slice(hud,"banner",xx+ww-px,yy,px,hh,358,0,37,65,c)
end
-- Current charge and timer stay real data. Only the portrayal of their glyphs comes from the atlas.
local achars={["/"]=10,[":"]=11,["м"]=12,m=13}
function AA.number(hud,str,x,cy,fs,col,measure)
    local pos=0
    for ch in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if ch==" " then pos=pos+7*fs else
            local idx=tonumber(ch) or achars[ch];if not idx then return nil end
            local key="ch"..idx;local q=atlasSprites[key];local sw,sh=q[3]*fs,q[4]*fs
            if not measure then AA.image(hud,key,x+pos,cy-sh*.5,sw,sh,col) end
            pos=pos+sw-2.0*fs
        end
    end
    return pos
end


-- Atlas client HUD: only presentation. Keep P.toast, siege events, charge/cooldown data and native anchors.
local function aWidth(hud,t,f,k)
    local a=medir(hud,t,f,k)
    return a or estLargura(t,k)*1.32
end
local function atlasBanner(hud,x,y,w,h,s,a,warn)
    if AA.tex then AA.banner(hud,x,y,w,h,hRgb(255,255,255,a));return end
    -- Not a full-panel glow. Fixed number of primitives independent of resolution.
    local cut=8*s;local ink=hRgb(13,28,40,.95*a)
    hud:DrawRect(ink,x+cut,y,w-2*cut,h)
    for i=0,3 do
        local d=(i+.5)*cut/4
        hud:DrawRect(ink,x+cut-d,y+i*h/8,d+.5*s,h/8+.2*s)
        hud:DrawRect(ink,x+cut-d,y+h-(i+1)*h/8,d+.5*s,h/8+.2*s)
        hud:DrawRect(ink,x+w-cut,y+i*h/8,d+.5*s,h/8+.2*s)
        hud:DrawRect(ink,x+w-cut,y+h-(i+1)*h/8,d+.5*s,h/8+.2*s)
    end
    local rim=warn and hRgb(221,183,113,.94*a) or hRgb(174,157,122,.78*a)
    hud:DrawRect(rim,x+cut,y,w-2*cut,math.max(.8,s))
    hud:DrawRect(rim,x+cut,y+h-s,w-2*cut,math.max(.8,s))
    hLinha(hud,x,y+h/2,x+cut,y,rim,s);hLinha(hud,x,y+h/2,x+cut,y+h,rim,s)
    hLinha(hud,x+w,y+h/2,x+w-cut,y,rim,s);hLinha(hud,x+w,y+h/2,x+w-cut,y+h,rim,s)
end
local function atlasFlag(hud,x,y,s,c,warning)
    -- Tilted pennant for siege; small diamond compass rose for ordinary notifications.
    if warning then
        hLinha(hud,x-5*s,y+8*s,x-3*s,y-9*s,c,1.8*s)
        hLinha(hud,x-3*s,y-8*s,x+8*s,y-5*s,c,1.7*s)
        hLinha(hud,x+8*s,y-5*s,x-4*s,y-2*s,c,1.5*s)
    else
        hLinha(hud,x,y-8*s,x+5*s,y,c,1.5*s);hLinha(hud,x+5*s,y,x,y+8*s,c,1.5*s)
        hLinha(hud,x,y+8*s,x-5*s,y,c,1.5*s);hLinha(hud,x-5*s,y,x,y-8*s,c,1.5*s)
        hud:DrawRect(c,x-s,y-s,2*s,2*s)
    end
end
local arts3={loading={2,515,280,41,137.875,3.5,20},opens={287,515,329,31,162.664,2.5,15},incoming={2,562,405,42,200.5,3.0,20},quest={412,562,387,39,191.609,3.5,20},reward={2,610,262,31,128.953,2.5,15},start={269,610,367,32,181.445,2.0,15},radius={641,610,106,31,51.039,2.5,15},rev={752,610,209,34,102.68,2.5,16},revpal={2,650,293,34,144.562,2.5,16},plr={300,650,94,34,44.992,2.5,16},pals={399,650,88,27,42.109,2.5,16},dig0={492,650,22,27,9.094,2.5,16},dig1={519,650,22,27,9.094,2.5,16},dig2={546,650,22,27,9.094,2.5,16},dig3={573,650,22,27,9.094,2.5,16},dig4={600,650,22,27,9.094,2.5,16},dig5={627,650,22,27,9.094,2.5,16},dig6={654,650,22,27,9.094,2.5,16},dig7={681,650,22,27,9.094,2.5,16},dig8={708,650,22,27,9.094,2.5,16},dig9={735,650,22,27,9.094,2.5,16},dig10={762,650,12,22,4.242,5.0,16},dig11={779,650,21,21,8.375,5.5,16},dig12={805,650,17,29,6.328,2.5,16},dig13={827,650,28,21,12.023,5.5,16},dig14={860,650,32,21,13.922,5.5,16}}
local adv3={["0"]=0.563,["1"]=0.563,["2"]=0.563,["3"]=0.563,["4"]=0.563,["5"]=0.563,["6"]=0.563,["7"]=0.563,["8"]=0.563,["9"]=0.563,["a"]=0.5498,["b"]=0.5684,["c"]=0.5234,["d"]=0.5684,["e"]=0.5234,["f"]=0.3291,["g"]=0.5684,["h"]=0.5684,["i"]=0.252,["j"]=0.2588,["k"]=0.5127,["l"]=0.252,["m"]=0.874,["n"]=0.5684,["o"]=0.5684,["p"]=0.5684,["q"]=0.5684,["r"]=0.3501,["s"]=0.5229,["t"]=0.3369,["u"]=0.5684,["v"]=0.5029,["w"]=0.7568,["x"]=0.5029,["y"]=0.5029,["z"]=0.5029,["A"]=0.6323,["B"]=0.6357,["C"]=0.6333,["D"]=0.6772,["E"]=0.5518,["F"]=0.5518,["G"]=0.6772,["H"]=0.7036,["I"]=0.2827,["J"]=0.5483,["K"]=0.6357,["L"]=0.5498,["M"]=0.8687,["N"]=0.7041,["O"]=0.6816,["P"]=0.6357,["Q"]=0.6968,["R"]=0.6362,["S"]=0.6113,["T"]=0.5981,["U"]=0.6768,["V"]=0.6323,["W"]=0.8608,["X"]=0.6323,["Y"]=0.6323,["Z"]=0.5981,["!"]=0.2632,["\""]=0.3579,["#"]=0.623,["$"]=0.5825,["%"]=0.7314,["&"]=0.623,["'"]=0.2173,["("]=0.3315,[")"]=0.3354,["*"]=0.4316,["+"]=0.5674,[","]=0.1973,["-"]=0.4507,["."]=0.2676,["/"]=0.415,[":"]=0.2524,[";"]=0.2563,["<"]=0.5078,["="]=0.563,[">"]=0.5234,["?"]=0.4756,["@"]=0.895,["["]=0.2695,["\\"]=0.4131,["]"]=0.2695,["^"]=0.418,["_"]=0.4546,["`"]=0.313,["{"]=0.3398,["|"]=0.2476,["}"]=0.3398,["~"]=0.6792,[" "]=0.2485,["А"]=0.6323,["Б"]=0.6309,["В"]=0.6357,["Г"]=0.5483,["Д"]=0.769,["Е"]=0.5518,["Ё"]=0.5518,["Ж"]=0.8237,["З"]=0.6763,["И"]=0.7031,["Й"]=0.7031,["К"]=0.6357,["Л"]=0.7026,["М"]=0.8687,["Н"]=0.7036,["О"]=0.6816,["П"]=0.7026,["Р"]=0.6357,["С"]=0.6333,["Т"]=0.5981,["У"]=0.6333,["Ф"]=0.7026,["Х"]=0.6323,["Ц"]=0.7485,["Ч"]=0.6821,["Ш"]=1.0151,["Щ"]=1.0488,["Ъ"]=0.7119,["Ы"]=0.854,["Ь"]=0.6299,["Э"]=0.6763,["Ю"]=0.8911,["Я"]=0.5913,["а"]=0.5498,["б"]=0.5532,["в"]=0.5684,["г"]=0.4146,["д"]=0.6333,["е"]=0.5234,["ё"]=0.5234,["ж"]=0.7192,["з"]=0.5386,["и"]=0.5684,["й"]=0.5684,["к"]=0.5469,["л"]=0.5532,["м"]=0.7461,["н"]=0.5684,["о"]=0.5684,["п"]=0.5684,["р"]=0.5684,["с"]=0.5234,["т"]=0.5117,["у"]=0.5029,["ф"]=0.8916,["х"]=0.5029,["ц"]=0.5947,["ч"]=0.5522,["ш"]=0.8032,["щ"]=0.8457,["ъ"]=0.6221,["ы"]=0.7896,["ь"]=0.5435,["э"]=0.5381,["ю"]=0.8159,["я"]=0.5679,["—"]=0.8105,["–"]=0.6914,["«"]=0.4717,["»"]=0.4717,["…"]=0.6738,["·"]=0.2637,["×"]=0.5352}

-- Actual glyph advances for the Roboto fallback. Avoid the broken scalar Out params of GetTextSize here.
local function normWidth3(str,px)
    local n=0
    for ch in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n=n+(adv3[ch] or 1.0) end
    return n*px
end
local known3={["Загрузка мира"]="loading",["Меню откроется через"]="opens",["Приближается осада"]="incoming",["Задание выполнено"]="quest",["Награда получена"]="reward",["F10 > Мир: Начать сейчас"]="start"}
known3["Воскрешение"]="rev";known3["Воскрешение Пала"]="revpal";known3["Игрок"]="plr";known3["Палы"]="pals"
local clock3={["0"]=0,["1"]=1,["2"]=2,["3"]=3,["4"]=4,["5"]=5,["6"]=6,["7"]=7,["8"]=8,["9"]=9,[":"]=10,["с"]=11,["/"]=12}
clock3["м"]=13;clock3.m=14
local function runW3(str,px)
    local rec=arts3[known3[str]];if rec then return rec[5]*px/rec[7] end
    return normWidth3(str,px)
end
local function run3(hud,str,x,y,px,f,col)
    local rec=arts3[known3[str]]
    if rec and AA.height==1024 and AA.tex then
        local k=px/rec[7];local h=rec[4]*k*.5;local w=rec[3]*k*.5
        local ok=pcall(hud.DrawTexture,hud,AA.tex,x-k,y+rec[6]*k,w,h,(rec[1]+.25)/1024,(rec[2]+.25)/1024,(rec[3]-.5)/1024,(rec[4]-.5)/1024,col,2,1.0,false,0,pivot)
        if ok then return end
    end
    -- Snap the baseline in screen space; don't squeeze or horizontally stretch individual native letters.
    hud:DrawText(str,col,math.floor(x+.5),math.floor(y+.5),f,px/14.0,false)
end
local function clockRun3(hud,str,x,y,px,f,col)
    if AA.height~=1024 or not AA.tex then run3(hud,str,x,y,px,f,col);return end
    local xx=x
    for ch in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if ch==" " then xx=xx+px*.26 else
            local ind=clock3[ch];local r=ind and arts3["dig"..ind]
            if not r then run3(hud,str,x,y,px,f,col);return end
            local k=px/r[7]
            local ok=pcall(hud.DrawTexture,hud,AA.tex,xx-k,y+r[6]*k,r[3]*k*.5,r[4]*k*.5,(r[1]+.25)/1024,(r[2]+.25)/1024,(r[3]-.5)/1024,(r[4]-.5)/1024,col,2,1.0,false,0,pivot)
            if not ok then run3(hud,str,xx,y,px,f,col);return end
            xx=xx+r[5]*k
        end
    end
end
local function wrap3(str,px,lim)
    local lines={};local current=""
    for word in str:gmatch("%S+") do
        if current~="" and runW3(current.." "..word,px)>lim then lines[#lines+1]=current;current="" end
        if runW3(word,px)>lim then
            for ch in word:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
                if current~="" and runW3(current..ch,px)>lim then lines[#lines+1]=current;current="" end
                current=current..ch
            end
        else current=current=="" and word or current.." "..word end
    end
    if current~="" then lines[#lines+1]=current end
    return lines
end
-- Atlas event treatments; semantic phase comes exclusively from source metadata.
-- No title-string classifier. Art is optional and its absence does not alter text.
local alertArt4
do
    local ok,mod=pcall(require,"reborn_alert_art")
    if ok and type(mod)=="table" and mod.new then alertArt4=mod.new(P) end
end
local shades4={
 siege={226,150,95},quest={236,195,112},mastery={104,218,206},
 revive={111,229,211},loot={250,199,112},collector={224,196,131},
 wardrobe={202,164,218},awakening={165,196,248},arena={229,157,126},
 base={144,199,173},lab={133,191,213},effigy={185,179,156},
 settings={151,181,190},system={123,197,205},notice={141,171,184}
}
local illustrations4={siege={8,8},quest={216,8},mastery={424,8},
                      revive={8,152},loot={216,152},collector={424,152}}
local function alertGlyph4(hud,k,phase,cx,cy,s,c)
    -- Symbol silhouettes use the same underlying primitives as existing Atlas.
    local function l(x,y,u,v,t) hLinha(hud,cx+x*s,cy+y*s,cx+u*s,cy+v*s,c,t or 1.55*s) end
    local function r(x,y,w,h) hud:DrawRect(c,cx+x*s,cy+y*s,w*s,h*s) end
    if not hPodeLinha(hud) then r(-2,-6,4,12);return end
    if phase=="error" then l(-7,-6,7,6);l(7,-6,-7,6);l(-9,-9,9,-9,s);return end
    if k=="siege" then atlasFlag(hud,cx,cy,s,c,true)
    elseif k=="quest" then
        l(-7,-8,6,-8);l(-7,-8,-7,8);l(-7,8,7,8);l(7,8,7,-4)
        l(-3,-1,4,-1,s);l(-3,3,2,3,s)
        if phase=="success" or phase=="ready" then l(-2,-4,1,-1);l(1,-1,8,-8) end
    elseif k=="mastery" then
        l(-9,6,6,-7,2.1*s);l(-9,-3,-5,-9);l(-5,-9,5,-10);l(5,-10,10,-4)
        l(-9,-3,1,-6);l(1,-6,10,-4)
    elseif k=="revive" then
        l(-9,9,7,-7);l(-5,5,-8,-2);l(-8,-2,2,-9);l(2,-9,8,-7)
        l(7,-7,5,3);l(5,3,-4,7)
    elseif k=="loot" then
        l(0,-10,8,-1);l(8,-1,0,9);l(0,9,-8,-1);l(-8,-1,0,-10)
        l(-8,-1,8,-1);l(0,-10,0,9,s)
    elseif k=="collector" then
        l(-8,-4,8,-4);l(-8,-4,-8,7);l(8,-4,8,7);l(-8,7,8,7)
        l(-8,-4,-4,-8);l(-4,-8,4,-8);l(4,-8,8,-4);r(-2,-1,4,3)
    elseif k=="wardrobe" then
        l(0,-9,3,-7);l(3,-7,0,-4);l(0,-4,0,-2);l(0,-2,-9,5)
        l(-9,5,9,5);l(9,5,0,-2)
    elseif k=="awakening" then
        l(0,-10,3,-2);l(3,-2,10,0);l(10,0,3,3);l(3,3,0,10)
        l(0,10,-3,3);l(-3,3,-10,0);l(-10,0,-3,-2);l(-3,-2,0,-10)
    elseif k=="arena" then
        l(-8,8,-8,-7);l(8,8,8,-7);l(-8,-7,0,-10);l(0,-10,8,-7)
        l(-4,8,-4,-2);l(4,8,4,-2);l(-4,-2,4,-2)
    elseif k=="base" then
        l(-9,-2,0,-9);l(0,-9,9,-2);l(-7,-3,-7,8);l(7,-3,7,8)
        l(-7,8,7,8);l(-2,8,-2,2);l(-2,2,2,2);l(2,2,2,8)
    elseif k=="lab" then
        l(-3,-9,3,-9);l(-2,-9,-2,-1);l(2,-9,2,-1)
        l(-2,-1,-8,8);l(2,-1,8,8);l(-8,8,8,8);l(-5,3,5,3)
    elseif k=="effigy" then
        l(-7,8,7,8);l(-5,8,-5,2);l(5,8,5,2);l(-5,2,5,2)
        l(0,-8,-5,-3);l(-5,-3,0,2);l(0,2,5,-3);l(5,-3,0,-8)
    elseif k=="settings" then
        l(-8,-6,8,-6,s);l(-8,0,8,0,s);l(-8,6,8,6,s)
        r(-3,-8,3,4);r(3,-2,3,4);r(-5,4,3,4)
    elseif phase=="load" then
        l(-5,-8,5,-8);l(-5,8,5,8);l(-5,-8,5,8);l(5,-8,-5,8)
    else r(-1,-7,2,2);r(-1,-2,2,9) end
end
local function alertCaption4(toast)
    local text=TT(tostring(toast.t or ""))
    local m=toast.meta
    if type(m)=="table" and m.title then return TT(m.title),m.body and TT(m.body) or nil,m.timer end
    -- Layout delimiter only; a colon or localized word is never a type.
    local j=text:find(" · ",1,true)
    if j then return text:sub(1,j-1),text:sub(j+#" · ") end
    return text
end
-- Bounded 6 edge strips, not the old per-pixel gradient loop.
local function cardFill4(hud,x,y,w,h,cut,col)
    if not hPodeLinha(hud) then hud:DrawRect(col,x,y,w,h);return end
    hud:DrawRect(col,x,y+cut,w,h-2*cut)
    for i=0,2 do
       local yy=i*cut/3;local dh=cut/3+.15;local pad=cut-(yy+cut/6)
       hud:DrawRect(col,x+pad,y+yy,w-2*pad,dh)
       hud:DrawRect(col,x+pad,y+h-yy-dh,w-2*pad,dh)
    end
end
local function cardRim4(hud,x,y,w,h,cut,s,col)
    if not hPodeLinha(hud) then
       hud:DrawRect(col,x,y,w,math.max(1,s));hud:DrawRect(col,x,y+h-s,w,math.max(1,s));return
    end
    local points={{x+cut,y},{x+w-cut,y},{x+w,y+cut},{x+w,y+h-cut},{x+w-cut,y+h},{x+cut,y+h},{x,y+h-cut},{x,y+cut}}
    for i=1,8 do local a,b=points[i],points[i%8+1]
       hLinha(hud,a[1],a[2],b[1],b[2],col,math.max(1.0,1.75*s))
    end
end
local function crest4(hud,k,x,y,s,c,brass)
    local function l(x1,y1,x2,y2,t)hLinha(hud,x+x1*s,y+y1*s,x+x2*s,y+y2*s,c,t or 2.2*s)end
    local function r(x1,y1,w,h)hud:DrawRect(c,x+x1*s,y+y1*s,w*s,h*s)end
    if not hPodeLinha(hud) then return end
    if k=="siege" then
       r(0,0,66,2.1);for i=0,4 do r(3+i*12,2,7,3.8) end
    elseif k=="quest" then
       l(0,8,2,3);l(2,3,7,0);l(7,0,21,0);l(21,0,28,2);l(28,2,65,2,1.3*s)
       l(7,0,3,5,1.25*s);l(3,5,9,6,1.25*s)
    elseif k=="mastery" then
       l(0,12,12,0,3*s);l(8,12,20,0,3*s);l(16,12,28,0,3*s);l(28,0,64,0,1.5*s)
    elseif k=="revive" then
       l(0,14,12,6);l(12,6,35,0);l(35,0,13,1,1.5*s);l(13,1,5,8,1.5*s)
       l(10,8,20,8,1.5*s);l(17,4,26,4,1.5*s)
    elseif k=="loot" then
       l(10,0,10,16);l(0,8,22,8);l(4,2,16,14,1.4*s);l(16,2,4,14,1.4*s);l(22,8,65,1,1*s)
    elseif k=="collector" then
       l(0,9,10,0,3*s);l(10,0,20,9,3*s);l(6,14,16,5,2.5*s);l(16,5,26,14,2.5*s);l(26,0,62,0,1.5*s)
    else l(0,0,25,0,2.2*s);l(25,0,33,3,1.3*s);l(33,3,54,3,1.3*s) end
end
local function artBleed4(hud,tex,asset,x,y,w,h,cut,a)
    -- Baked alpha fade + 7 right-edge slices. Draw within the chamfer contour
    -- itself; no thumbnail border, no gradient made of per-pixel rectangles.
    -- Crop the texture vertically to preserve its proportions at the card edge.
    local u0,v0=asset[1]+.5,asset[2]+.5
    local us,vs=191,127
    local ratio=w/h
    if ratio>us/vs then local nv=us/ratio;v0=v0+(vs-nv)*.5;vs=nv
    else local nu=vs*ratio;u0=u0+(us-nu)*.5;us=nu end
    local function draw(dx,dy,dw,dh,opacity)
       if dw<=.2 or dh<=.2 then return true end
       return pcall(hud.DrawTexture,hud,tex,x+dx,y+dy,dw,dh,(u0+us*dx/w)/1024,(v0+vs*dy/h)/512,us*dw/w/1024,vs*dh/h/512,hRgb(255,255,255,a*opacity),2,1.0,false,0,pivot)
    end
    local ok=draw(0,cut,w,h-2*cut,1)
    for i=0,2 do
        local dy=i*cut/3;local dh=cut/3;local inset=cut-(dy+cut/6)
        ok=draw(0,dy,w-inset,dh,1) and ok
        ok=draw(0,h-dy-dh,w-inset,dh,1) and ok
    end
    return ok
end
local function noticeLayout4(m,t,b,e,timer,s,artReady)
    local wide=(m and m.kind=="siege") or artReady
    local maxw=math.max(100,math.min((VW or 1280)-38*s,(wide and 430 or 365)*s))
    local top=math.max(12,18*s);local body=math.max(10,14*s)
    local pad=13*s;local left=58*s
    local badge=timer and math.min(runW3(timer,body)+17*s,maxw*.29) or 0
    local gap=8*s
    local artW=artReady and 166*s or 0
    local function pack(aw)
        local avail=math.max(60,maxw-left-pad-(timer and (badge+gap) or 0)-(aw>0 and aw+gap or 0))
        local rows,width,yy={},0,11*s
        local pieces={t,b,e}
        for i=1,3 do local elem=pieces[i]
            if elem and elem~="" then
                local sz=i==1 and top or body
                if #rows>0 then yy=yy+2*s end
                for _,line in ipairs(wrap3(elem,sz,avail)) do
                    rows[#rows+1]={line,sz,yy,i==1};width=math.max(width,runW3(line,sz));yy=yy+sz*1.14
                end
            end
        end
        return rows,width,yy
    end
    local rows,width,yy=pack(artW)
    if artW>0 and #rows>6 then artW=0;rows,width,yy=pack(0) end
    local h=math.ceil(yy+8*s)
    -- Preserve all ordinary title/body text; pathological payloads are bounded to
    -- 6 lines with an explicit ellipsis and full original text remains in P.log.
    local maxRows=m and m.priority==1 and 8 or ((VH or 1080)<900 and 5 or 6)
    if #rows>maxRows then
       local tail=rows[#rows][1];while #rows>maxRows do table.remove(rows) end
       rows[maxRows-1][1]="…";local last=rows[#rows];last[1]=tail;h=math.ceil(last[3]+last[2]*1.14+8*s)
    end
    if artW>0 then h=math.max(h,math.ceil(89*s)) end
    local ww=left+width+pad+(timer and (badge+gap) or 0)+(artW>0 and artW+gap or 0)
    if artW>0 then ww=maxw end
    return {w=math.ceil(math.min(maxw,math.max(ww,205*s))),h=h,rows=rows,left=left,badge=badge,body=body,pad=pad,artW=artW,gap=gap}
end
-- Per slot cache keyed by actual text, scale, viewport, semantic state and asset availability.
local caches4={}
local function nativeNotice4(hud,f,m,t,b,e,timer,a,channel,yOverride,allowArt,portion)
    local k=m and m.kind or "notice";local phase=m and m.phase
    local ui=((VH and VH>0) and VH/1080 or 1)
    local s=ui*math.max(.86,math.min(1.48,(P.cfg.escala or 1)^.64))
    local asset=allowArt and (VH or 1080)>=900 and m and m.art and illustrations4[m.art]
    local tex=asset and alertArt4 and alertArt4.texture()
    local key=table.concat({k,phase or "",t or "",b or "",e or "",timer or "",tostring(s),tostring(VW),tostring(VH),tex and "1" or "0"},"\31")
    local cache=caches4[channel]
    if not cache or cache.key~=key then
       cache=noticeLayout4(m,t,b,e,timer,s,tex~=nil and tex~=false)
       cache.key=key;caches4[channel]=cache
    end
    local w,h=cache.w,cache.h
    local native=ui*(P.cfg.escala or 1)
    local x,y
    if channel=="siege" then x,y=24*native,64*native
    else x,y=((VW or 1280)-w)/2,yOverride or (VH or 1080)*.105 end
    local pad=cache.pad
    local rgb=phase=="error" and {237,139,112} or phase=="warning" and {235,174,104} or shades4[k] or shades4.notice
    local accent=hRgb(rgb[1],rgb[2],rgb[3],a)
    local rim=(k=="siege" or phase=="error") and accent or hRgb(226,192,132,.95*a)
    local ink=hRgb(14,28,40,.965*a)
    local cut=10*s
    cardFill4(hud,x+1*s,y+2*s,w,h,cut,hRgb(3,10,17,.34*a))
    cardFill4(hud,x,y,w,h,cut,ink)
    local artW=cache.artW
    if artW>0 and tex and asset then
       -- Art bleeds all the way to the brass outline on the right, with a
       -- dark fade toward the readable text column on the left.
       local ok=artBleed4(hud,tex,asset,x+w-artW-.6*s,y+.6*s,artW,h-1.2*s,cut,a)
       if not ok and alertArt4 then alertArt4.disable() end
    end
    cardRim4(hud,x,y,w,h,cut,s,rim)
    crest4(hud,k,x+cut,y+.4*s,s,accent,rim)
    local cx=x+27*s;local cy=y+h*.5
    alertGlyph4(hud,k,phase,cx,cy,1.35*s,accent)
    hLinha(hud,x+48*s,y+h*.24,x+48*s,y+h*.76,hRgb(204,173,116,.7*a),math.max(.8,s))
    local centerShift=math.max(0,(h-(cache.rows[#cache.rows] and cache.rows[#cache.rows][3]+cache.rows[#cache.rows][2]*1.14+8*s or h))*.5)
    for _,r in ipairs(cache.rows) do
        local color=r[4] and hRgb(248,245,232,a) or hRgb(198,213,218,a)
        run3(hud,r[1],x+cache.left,y+r[3]+centerShift,r[2],f,color)
    end
    if timer then
       local bx=x+w-pad-cache.badge-(artW>0 and artW+cache.gap or 0)
       local bh=cache.body+8*s
       hud:DrawRect(hRgb(k=="siege" and 61 or 25,k=="siege" and 46 or 57,k=="siege" and 29 or 60,.97*a),bx,cy-bh*.5,cache.badge,bh)
       local fs=cache.body*math.min(1,math.max(.35,(cache.badge-12*s)/math.max(1,runW3(timer,cache.body))))
       clockRun3(hud,timer,bx+6*s,cy-fs*.58,fs,f,accent)
    end
    if portion and portion>0 then hud:DrawRect(hRgb(rgb[1],rgb[2],rgb[3],.58*a),x+cut,y+h-2*s,(w-2*cut)*portion,math.max(.7,s)) end
    return x,y,w,h,s
end

-- Palette and screen position are supplied by the actual game HUD, with no new hooks.
local plateV3, siegeBottomV3
do
 local ok,v=pcall(require,"reborn_alert_plate")
 if ok and type(v)=="function" then plateV3=v({art=alertArt4,P=P,view=function() return VW,VH end,wrap=wrap3,rgb=hRgb,pivot=pivot}) end
end
local function showNotice4(hud,f,m,t,b,e,timer,a,channel,yOverride,allowArt,portion)
 if plateV3 then
   local ok,x,y,w,h,s=pcall(plateV3,hud,f,m,t,b,e,timer,a,channel,yOverride,allowArt,portion)
   if ok and x then
     if channel=="siege" then siegeBottomV3=y+h+5*s end
     return x,y,w,h,s
   end
 end
 -- If V3 fails, use native dynamic text, never sample V2 UVs from a V3 atlas.
 if channel=="siege" then siegeBottomV3=nil end
 return nativeNotice4(hud,f,m,t,b,e,timer,a,channel,yOverride,false,portion)
end
local function desenharAvisos4(hud,f,events,painel,status)
    local now=P.agora();local y=painel and siegeBottomV3 or nil
    if status then
       local t,b,timer=alertCaption4(status)
       local _,yy,_,h,s=showNotice4(hud,f,status.meta,t,b,nil,timer,1,"arena_status",y,false,nil)
       y=yy+h+5*s
    end
    for i,toast in ipairs(events) do
       local left=toast.ate-now
       local age=now-(toast.ini or toast.ate-4.6)
       local a=math.min(1,math.max(0,left/.45))*math.min(1,math.max(0,age/.16))
       if a>=.01 then
          local t,b,timer=alertCaption4(toast)
          local portion=math.min(1,math.max(0,left/math.max(.01,toast.dur or 4.6)))
          local _,yy,_,h,s=showNotice4(hud,f,toast.meta,t,b,nil,timer,a,"event"..i,y,i==1 and not painel,portion)
          y=yy+h+5*s
       end
    end
end
local function desenharPainel(hud,f,painel,meta)
    local function tr(k)local z=painel[k];return z and TT(tostring(z)) or nil end
    local t,b,e=tr(1),tr(2),tr(3)
    if not t and not b and not e then return end
    local m=(P.alerts and P.alerts.clean(meta)) or {kind="siege",phase="active",priority=1}
    -- Do not infer phases from translated panel text. The original title/time
    -- remains intact for old servers; typed producers can supply separate title.
    showNotice4(hud,f,m,m.title or t,b,e,m.timer,1,"siege",nil,m.art~=nil,nil)
end

local function nativeRail3(hud,txt,val,time,left,right,cy,rh,s,f,fg,amber)
    local p=math.min(18*s,rh*.52);local pw=runW3(txt,p);local nv=p*1.03
    local nw=normWidth3(val,nv);local nw2=time and normWidth3(time,p) or 0
    local gap=math.max(3.5*s,rh*.21)
    local available=math.max(1,right-left)
    local k=math.min(1,available/(pw+gap+nw+(time and nw2+gap*1.9 or 0)))
    local th=p*k;local nx=left+pw*k+gap*k
    run3(hud,txt,left,cy-th*.58,th,f,fg)
    clockRun3(hud,val,nx,cy-nv*k*.58,nv*k,f,fg)
    if time then
        local sep=nx+nw*k+gap*.8*k
        hud:DrawRect(hRgb(102,128,134,.8),sep,cy-rh*.22,math.max(.65,s*.85),rh*.44)
        clockRun3(hud,time,sep+gap*k,cy-th*.58,th,f,amber)
    end
end
function AA.radius3(hud,txt,x,cy,px,f,gold)
    local w=normWidth3(txt,px);if x then clockRun3(hud,txt,x,cy-px*.58,px,f,gold) end;return w
end


local function atlasWing(hud,x,y,s,c,full)
    hLinha(hud,x-7*s,y+6*s,x-3*s,y-3*s,c,1.45*s)
    hLinha(hud,x-3*s,y-3*s,x+8*s,y-8*s,c,1.45*s)
    hLinha(hud,x+8*s,y-8*s,x+3*s,y+1*s,c,1.45*s)
    hLinha(hud,x+3*s,y+1*s,x-7*s,y+6*s,c,1.45*s)
    if full then hLinha(hud,x-4*s,y+2*s,x+4*s,y-4*s,c,1.6*s) end
end
local function desenharReviveHud(hud,f,linhas,mapa)
    local n=#linhas;if n==0 then return end
    local native=((VH and VH>0) and VH/1080 or 1)
    local ui=native*(P.cfg.escala or 1)
    local x,y,w,rh,s,res
    if mapa and P.mapa.atlasRail then x,y,w,rh,s,res=P.mapa.atlasRail(VW,VH) end
    local integrated=x~=nil
    if not integrated then
        s=native;rh=math.max(35*s,33*ui);w=math.min(330*ui,(VW or 1280)-48*s)
        x=P.cfg.reviveHudPos=="direita" and (VW or 1280)-w-24*s or 24*s
        y=(VH or 1080)-rh*n-24*s;res=0
        hud:DrawRect(hRgb(12,27,42,.96),x,y,w,rh*n);hud:DrawRect(hRgb(231,197,135,1),x,y,w,math.max(1.2,s*1.6))
    end
    for i=1,n do
        local row=linhas[i];local count,cap=row[2] or 0,row[3] or 0;local yy=y+(i-1)*rh
        if i>1 then hud:DrawRect(hRgb(108,124,134,.86),x+5*s,yy,w-10*s,math.max(.9,s)) end
        local full=count>=cap and cap>0;local fg=hRgb(251,241,222,1);local amber=hRgb(255,194,88,1)
        local txt=TT(row[1]);local key=row[1]=="Revive" and "revive" or (row[1]=="Pal Revive" and "palrev" or nil)
        if integrated and n>1 and w<335*s and AA.tex then
            if row[1]=="Revive" then txt,key=TT("Player"),"player" elseif row[1]=="Pal Revive" then txt,key=TT("Pals"),"pals" end
        end
        local val=string.format("%d/%d",count,cap);local time
        if row[4]~=nil then local t=math.max(0,math.ceil(row[4]));time=string.format("%d:%02d",math.floor(t/60),t%60) end
        local cy=yy+rh*.5;local ix=x+math.max(8*s,w*.021);local ih=rh*.69
        if AA.tex then AA.image(hud,"wing",ix,cy-ih*.5,AA.w("wing",ih),ih,full and hRgb(207,239,222,1) or fg)
        else atlasWing(hud,ix+ih*.49,cy,ih/20,fg,full) end
        local left=ix+ih*1.16+4*s;local right=x+w-8*s-(i==1 and res or 0)
        if AA.tex and AA.height==1024 then nativeRail3(hud,txt,val,time,left,right,cy,rh,s,f,fg,amber) else
        local lh=math.min(23*ui,rh*.45,w*.044);local num=math.min(rh*.42,18*ui,w*.037)/29
        if res==0 then lh=math.min(23*ui,rh*.53);num=math.min(18*ui,rh*.55)/29 end
        local nativeFont=math.min(1.14*ui,rh/23)
        local art=AA.tex and key and P.i18n and P.i18n.carregado=="ru"
        local wt=art and AA.w(key,lh) or normWidth3(txt,nativeFont*14)
        local wn=AA.tex and AA.number(hud,val,0,0,num,fg,true) or normWidth3(val,nativeFont*14)
        local wm=time and (AA.tex and AA.number(hud,time,0,0,num,amber,true) or normWidth3(time,nativeFont*14)) or 0
        local gap=math.max(6*s,rh*.18);local gaps=time and 3.2*gap or gap
        local k=math.min(1,math.max(.01,(right-left-gaps)/math.max(1,wt+wn+wm)))
        if art then AA.image(hud,key,left,cy-lh*k*.5,wt*k,lh*k,fg)
        else hud:DrawText(txt,fg,left,cy-11*nativeFont*k,f,nativeFont*k,false) end
        if time then
            local zx=right-wm*k
            if AA.tex then AA.number(hud,time,zx,cy,num*k,amber) else hud:DrawText(time,amber,zx,cy-11*nativeFont*k,f,nativeFont*k,false) end
            local bar=zx-gap;hud:DrawRect(hRgb(134,148,153,.95),bar,yy+rh*.22,math.max(.85,s),rh*.56);right=bar-gap
        end
        if not time and integrated and res>0 then right=math.min(right,left+wt*k+math.max(gap,14*s)+wn*k) end
        if AA.tex then AA.number(hud,val,right-wn*k,cy,num*k,fg)
        else hud:DrawText(val,fg,right-wn*k,cy-11*nativeFont*k,f,nativeFont*k,false) end
        end
    end
end


local function desenhar(self, sx, sy)
    ultimaBatida = relogioHud
    local events=P.alerts and P.alerts.snapshot() or ((P.toast and P.agora()<P.toast.ate) and {P.toast} or {})
    local arenaStatus=P.alerts and P.alerts.getStatus() or nil
    local temAviso=#events>0 or arenaStatus~=nil
    local alvo = P.olho and P.olho.alvo
    local mapa = P.mapa and P.mapa.ativo and P.mapa.ativo()
    local painel,panelMeta
    if P.cercoPainel then painel,panelMeta=P.cercoPainel() end
    local rvHud = (not P.menu.aberto) and P.reviveHudLinhas or nil
    if not P.menu.aberto and not temAviso and not alvo and not mapa and not painel and not rvHud then return end
    local hud = self:get()
    if hud == nil then return end
    if not VW then
        local w, h = P.num(sx), P.num(sy)
        if w and h and w >= 640 and h >= 480 then VW, VH = w, h end
    else
        -- resolucao pode mudar em jogo (janela redimensionada / tela cheia): acompanha para o HUD nao sair da tela
        local w, h = P.num(sx), P.num(sy)
        if w and h and w >= 640 and h >= 480 and (w ~= VW or h ~= VH) then
            P.log("tela: resolucao " .. tostring(VW) .. "x" .. tostring(VH) .. " -> " .. tostring(w) .. "x" .. tostring(h))
            VW, VH = w, h
        end
    end
    if not cor then prepararCores(); if not cor then return end end
    local f = pegarFonte()
    if not f then return end
    AA.begin()
    if mapa then
        local t0 = os.clock()
        local ok, e = pcall(P.mapa.desenhar, hud, VW, VH, cor, f)
        if not ok and not P.mapaErro then P.mapaErro = true; P.log("mapa: erro no desenho: " .. tostring(e)) end
    end
    if alvo and not P.menu.aberto then desenharOlho(hud, f, alvo) end
    if P.menu.aberto and P.ui then desenharJanela(hud, f) end
    if painel then desenharPainel(hud, f, painel, panelMeta) end
    if rvHud and #rvHud > 0 then desenharReviveHud(hud, f, rvHud, mapa) end
    if temAviso then desenharAvisos4(hud, f, events, painel, arenaStatus) end
end

local function armar()
    tentativa = relogioHud
    if preId then pcall(function() UnregisterHook(HOOK, preId, postId) end); preId, postId = nil, nil end
    local ok, a, b = pcall(RegisterHook, HOOK, function(self, sx, sy)
        if P.carregando then return end
        local t0 = os.clock()
        if P.hitchFrame then pcall(P.hitchFrame, t0) end
        pcall(desenhar, self, sx, sy)
        if P.perfAdd then P.perfAdd("hud.frame", (os.clock() - t0) * 1000) end
    end)
    if ok and type(a) == "number" then
        preId, postId = a, b
        ultimaBatida = relogioHud
        P.log("tela: desenho ligado")
    end
end

-- chamado 2x por segundo pelo relogio do main.lua
function P.hudTick()
    relogioHud = relogioHud + 1
    if alertArt4 then alertArt4.tick() end
    if not preId then
        -- a classe do HUD so existe depois que o mundo carrega: tenta a cada 5 s ate conseguir
        if relogioHud - tentativa >= 10 then armar() end
    elseif (P.menu.aberto or P.toast or (P.alerts and P.alerts.has()) or P.reviveHudLinhas or (P.mapa and P.mapa.ativo and P.mapa.ativo())) and relogioHud - ultimaBatida > 6 and relogioHud - tentativa >= 20 then
        -- o HUD foi recriado (troca de mapa / volta do menu principal): rearma
        armar()
    end
    if P.toast and P.agora() >= P.toast.ate then P.toast = nil end
    -- diagnostico: ha aviso para mostrar mas o desenho do HUD nao esta rodando (gancho nao armou ou nao dispara)
    if preId and relogioHud - ultimaBatida <= 4 then avisoHook = false end   -- HUD desenhando normalmente: pode avisar de novo depois
    if P.toast and not avisoHook then
        if not preId then
            avisoHook = true
            P.log("tela: aviso ativo mas o gancho do HUD (ReceiveDrawHUD) nao esta ligado")
        elseif relogioHud - ultimaBatida > 4 then
            avisoHook = true
            P.log("tela: aviso ativo mas o HUD do jogo nao chamou o desenho (gancho inativo)")
        end
    end
    -- linhas do HUD de Revive (opcional): calculadas aqui 2x/s, o frame so desenha
    local linhas
    if P.cfg.reviveHud and not P.carregando and P.conquerer and P.conquerer.mercyHudInfo then
        local ok, r = pcall(P.conquerer.mercyHudInfo)
        if ok and type(r) == "table" and #r > 0 then linhas = r end
    end
    P.reviveHudLinhas = linhas
end
