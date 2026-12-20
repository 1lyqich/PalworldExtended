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

local function desenharAviso(hud, f)
    local s = ((VH and VH > 0) and (VH / 1080) or 1.0) * (P.cfg.escala or 1.0)
    local bruto = TT(P.toast.t)
    -- "titulo · subtitulo" (mesmo formato dos avisos do overlay); sem separador fica so o titulo
    local SEP = " \194\183 "
    local sp = bruto:find(SEP, 1, true)
    local titulo, sub = bruto, nil
    if sp then titulo = bruto:sub(1, sp - 1); sub = bruto:sub(sp + #SEP) end
    local agora = P.agora()
    local ate = P.toast.ate
    local ini = P.toast.ini or (ate - 4.6)
    local dur = P.toast.dur or math.max(0.5, ate - ini)
    local rest = ate - agora
    local age = agora - ini
    local a = math.max(0, math.min(1, rest / 0.45)) * math.max(0, math.min(1, age / 0.16))
    if a <= 0.01 then return end
    local ease = math.max(0, math.min(1, age / 0.24))
    ease = 1 - (1 - ease) * (1 - ease) * (1 - ease)
    local fT, fS = 1.06 * s, 0.80 * s
    local tw, thT = medir(hud, titulo, f, fT)
    if not tw then tw = estLargura(titulo, fT); thT = 22 * fT end
    local sw2, thS = 0, 0
    if sub then
        sw2, thS = medir(hud, sub, f, fS)
        if not sw2 then sw2 = estLargura(sub, fS); thS = 22 * fS end
    end
    local padL, padR = 68 * s, 20 * s
    local w = math.max(260 * s, math.min(470 * s, math.max(tw, sw2) + padL + padR))
    if VW and w > VW - 32 * s then w = VW - 32 * s end
    local h = 58 * s
    local cut = 13 * s
    local x = VW and (VW - w) * 0.5 or 40
    local y = (VH and VH * 0.105 or 100) - (1 - ease) * 12 * s

    -- placa chanfrada (verde-noite -> azul-noite) + aro em gradiente
    hChamferFill(hud, x, y, w, h, cut, { 7, 26, 22 }, { 6, 10, 24 }, 0.96 * a)
    hChamferRim(hud, x, y, w, h, cut, a, 1.4 * s)

    -- brilho dourado que varre a placa (3,6 s)
    do
        local ph = (age % 3.6) / 3.6
        local bx = x + (ph * 1.7 - 0.35) * w
        local bw = 64 * s
        local n = 12
        for i = 0, n - 1 do
            local t = (i + 0.5) / n
            local al = math.sin(t * math.pi) * 0.10 * a
            local sx0 = bx - bw + t * bw * 2
            local xx0 = math.max(x + cut, sx0)
            local xx1 = math.min(x + w - cut, sx0 + (bw * 2) / n + 0.6)
            if xx1 > xx0 then hud:DrawRect(hRgb(253, 230, 138, al), xx0, y + cut, xx1 - xx0, h - 2 * cut) end
        end
    end

    -- losango dourado (brilho + corpo) com faisca escura no centro
    do
        local cx, cy = x + 13 * s + 24 * s, y + h * 0.5 - 1 * s
        local r = 24 * s
        hDiamondFill(hud, cx, cy, r + 5 * s, { 251, 191, 36 }, { 251, 191, 36 }, 0.13 * a, 2.2 * s)
        hDiamondFill(hud, cx, cy, r, { 254, 243, 199 }, { 245, 158, 11 }, a, 1.6 * s)
        hSparkFill(hud, cx, cy, 15 * s, 26, 18, 4, a)
    end

    -- texto: encolhe se nao couber na faixa
    local disp = w - padL - padR
    local mx = math.max(tw, sw2)
    local k = (mx > disp and mx > 0) and (disp / mx) or 1
    local tx = x + padL
    if sub then
        hud:DrawText(titulo, hRgb(255, 248, 225, a), tx, y + 11 * s, f, fT * k, false)
        hud:DrawText(sub, hRgb(184, 198, 214, a), tx, y + 31 * s, f, fS * k, false)
    else
        local th2 = thT or (22 * fT)
        hud:DrawText(titulo, hRgb(255, 248, 225, a), tx, y + (h - th2) * 0.5 + th2 * 0.16, f, fT * k, false)
    end

    -- barra de vida no rodape: ouro -> ouro escuro -> esmeralda, encolhe com o tempo
    do
        local pr = math.max(0, math.min(1, rest / dur))
        local bx0, bx1 = x + cut, x + w - cut
        local by, bh = y + h - 2.8 * s, 2.4 * s
        local full = bx1 - bx0
        hud:DrawRect(hRgb(255, 255, 255, 0.10 * a), bx0, by, full, bh)
        local fw = full * pr
        local n = 10
        for i = 0, n - 1 do
            local x0 = (i / n) * full
            if x0 < fw - 0.01 then
                local tt = ((i + 0.5) / n)
                local r, g, b
                if tt < 0.5 then
                    local q = tt / 0.5
                    r, g, b = 253 + (245 - 253) * q, 230 + (158 - 230) * q, 138 + (11 - 138) * q
                else
                    local q = (tt - 0.5) / 0.5
                    r, g, b = 245 + (52 - 245) * q, 158 + (211 - 158) * q, 11 + (153 - 11) * q
                end
                local xa = bx0 + x0
                local xb = math.min(bx0 + fw, bx0 + ((i + 1) / n) * full)
                if xb > xa then hud:DrawRect(hRgb(r, g, b, a), xa, by, xb - xa, bh) end
            end
        end
    end
end

-- ------------------------------------------------------------------ avisos no estilo "nucleo do dragao" (conceito B)
-- A mesma familia visual do toast (desenharAviso), do painel F10 e do overlay Aurora: placa chanfrada verde-noite ->
-- azul-noite, aro em gradiente ouro -> teal, losango-icone com faisca escura e barra fina no rodape. O painel de
-- cerco/invasao e o HUD de Revive (opcional) usam estes helpers; antes eram caixas retas com barra colorida.
local function hSombraPlaca(hud, x, y, w, h, cut, s, a)
    hChamferFill(hud, x + 2 * s, y + 4 * s, w, h, cut, { 0, 0, 0 }, { 0, 0, 0 }, 0.28 * (a or 1), 3 * s)
    hChamferFill(hud, x + 1 * s, y + 2 * s, w, h, cut, { 0, 0, 0 }, { 0, 0, 0 }, 0.20 * (a or 1), 3 * s)
end

-- aro ciano (como no aviso de Revive da imagem de referencia): ciano claro #7ef1ff, mais forte a esquerda/topo
local function hChamferRimCiano(hud, x, y, w, h, cut, a, th)
    if not hPodeLinha(hud) then return end
    local p = {
        { x + cut, y }, { x + w - cut, y }, { x + w, y + cut }, { x + w, y + h - cut },
        { x + w - cut, y + h }, { x + cut, y + h }, { x, y + h - cut }, { x, y + cut },
    }
    local al = { 0.98, 0.78, 0.60, 0.48, 0.40, 0.48, 0.66, 0.92 }
    for i = 1, 8 do
        local j = (i % 8) + 1
        hLinha(hud, p[i][1], p[i][2], p[j][1], p[j][2], hRgb(126, 241, 255, ((al[i] + al[j]) * 0.5) * (a or 1)), th or 1.3)
    end
end

-- losango-icone: halo + corpo em degrade vertical + faisca escura de 4 pontas no centro (como no toast)
local function hLosangoIcone(hud, cx, cy, r, s, a, cT, cB, cS)
    cT = cT or { 254, 243, 199 }
    cB = cB or { 245, 158, 11 }
    cS = cS or { 26, 18, 4 }
    hDiamondFill(hud, cx, cy, r + 5 * s, cT, cB, 0.15 * (a or 1), 2.2 * s)
    hDiamondFill(hud, cx, cy, r, cT, cB, a or 1, 1.6 * s)
    hSparkFill(hud, cx, cy, r * 0.62, cS[1], cS[2], cS[3], a or 1)
end

-- Painel do cerco/invasao (P.cercoPainel): 3 linhas (titulo + 2 linhas de acao/estado). Tom quente (rosa) quando e o
-- aviso "a osada se aproxima" (da para chamar agora ou pagar clemencia); ouro/teal quando a invasao ja esta rodando.
local function desenharPainel(hud, f, painel)
    local s = ((VH and VH > 0) and (VH / 1080) or 1.0) * (P.cfg.escala or 1.0)
    local l1 = painel[1] and TT(tostring(painel[1])) or ""
    local l2 = painel[2] and TT(tostring(painel[2])) or nil
    local l3 = painel[3] and TT(tostring(painel[3])) or nil
    if l1 == "" and not l2 then return end
    local alerta = false
    if P.cercoAviso then local ok, av = pcall(P.cercoAviso); alerta = ok and av ~= nil end
    local fT, fS = 1.02 * s, 0.80 * s
    local function larg(txt, esc)                       -- medir() quase sempre devolve nil aqui; estLargura erra ~10% para baixo
        local m = medir(hud, txt, f, esc)
        return m or (estLargura(txt, esc) * 1.12)
    end
    local tw = larg(l1, fT)
    local w2 = 0; if l2 then w2 = larg(l2, fS) end
    local w3 = 0; if l3 then w3 = larg(l3, fS) end
    local linhas = 1 + (l2 and 1 or 0) + (l3 and 1 or 0)
    local padL, padR = 68 * s, 24 * s
    local w = math.max(tw, w2, w3) + padL + padR
    w = math.max(280 * s, math.min(560 * s, w))
    if VW and w > VW - 32 * s then w = VW - 32 * s end
    local h = (48 + 15 * (linhas - 1)) * s
    local cut = 12 * s
    local x, y = 24 * s, 64 * s

    hSombraPlaca(hud, x, y, w, h, cut, s, 1)
    hChamferFill(hud, x, y, w, h, cut, { 7, 26, 22 }, { 6, 10, 24 }, 0.96)
    hChamferRim(hud, x, y, w, h, cut, 1, 1.4 * s)

    -- losango-icone: rosa no aviso de cerco, ouro na invasao em andamento
    local cx, cy = x + 13 * s + 24 * s, y + h * 0.5 - 1 * s
    if alerta then hLosangoIcone(hud, cx, cy, 23 * s, s, 1, { 254, 205, 211 }, { 244, 63, 94 }, { 46, 8, 16 })
    else hLosangoIcone(hud, cx, cy, 23 * s, s, 1) end

    -- texto (encolhe se nao couber na faixa)
    local disp = w - padL - padR
    local mx = math.max(tw, w2, w3)
    local k = (mx > disp and mx > 0) and (disp / mx) or 1
    local tx = x + padL
    if not l2 and not l3 then
        local th2 = 22 * fT
        hud:DrawText(l1, hRgb(255, 248, 225, 1), tx, y + (h - th2) * 0.5 + th2 * 0.14, f, fT * k, false)
    else
        hud:DrawText(l1, hRgb(255, 248, 225, 1), tx, y + 7 * s, f, fT * k, false)
        if l2 then hud:DrawText(l2, hRgb(246, 241, 228, 1), tx, y + 30 * s, f, fS * k, false) end
        if l3 then hud:DrawText(l3, hRgb(184, 198, 214, 1), tx, y + 48 * s, f, fS * k, false) end
    end

    -- barra inferior: gradiente do tom (rosa -> ambar no aviso; ouro -> esmeralda na invasao) + brilho que varre
    do
        local bx0, bx1 = x + cut, x + w - cut
        local by, bh = y + h - 2.8 * s, 2.4 * s
        local full = bx1 - bx0
        local agora = (P.agora and P.agora()) or 0
        hud:DrawRect(hRgb(255, 255, 255, 0.10), bx0, by, full, bh)
        local n = 12
        local pul = 0.60 + 0.40 * (0.5 + 0.5 * math.sin(agora * 4.0))
        for i = 0, n - 1 do
            local t = (i + 0.5) / n
            local r, g, b
            if alerta then
                r, g, b = 251, 113 + (191 - 113) * t, 133 + (36 - 133) * t
            elseif t < 0.5 then
                local q = t / 0.5
                r, g, b = 253 + (245 - 253) * q, 230 + (158 - 230) * q, 138 + (11 - 138) * q
            else
                local q = (t - 0.5) / 0.5
                r, g, b = 245 + (52 - 245) * q, 158 + (211 - 158) * q, 11 + (153 - 11) * q
            end
            hud:DrawRect(hRgb(r, g, b, pul), bx0 + (i / n) * full, by, full / n + 0.6, bh)
        end
        local ph = (agora % 2.4) / 2.4
        local sw = full * 0.16
        local sx = bx0 + (full + sw) * ph - sw
        local a0, a1 = math.max(bx0, sx), math.min(bx1, sx + sw)
        if a1 > a0 then hud:DrawRect(hRgb(255, 255, 255, 0.22), a0, by, a1 - a0, bh) end
    end
end

-- HUD de Revive (opcional): um chip por habilidade, logo abaixo do mini-mapa (ou no canto). Placa chanfrada azul-noite
-- com aro ciano, losango-emblema (ciano = cheio, ouro = parcial, rosa = vazio/0), "Revive 2/3", tempo da proxima carga
-- a direita e barra de cargas no rodape. Substitui a caixa reta com moldura dourada; a largura e dividida entre as
-- fatias na proporcao do texto de cada uma (todas ficam com a mesma fonte, sem encolher uma so).
local function desenharReviveHud(hud, f, linhas, mapa)
    local s = ((VH and VH > 0) and (VH / 1080) or 1.0) * (P.cfg.escala or 1.0)
    local n = #linhas
    if n < 1 then return end
    local x, y, w
    local h = 36 * s
    local gap = 6 * s
    if mapa and P.mapa.retangulo then
        local mx, my, mw, mh, ms = P.mapa.retangulo(VW, VH)
        x, w = mx - 2 * ms, mw + 4 * ms
        y = my + mh + 2 * ms + 6 * ms
        if y + h > (VH or 1080) - 6 * ms then y = my - 2 * ms - 6 * ms - h end   -- mini-mapa colado embaixo: vai para cima dele
    else
        w = 300 * s
        x = (P.cfg.reviveHudPos == "direita") and ((VW or 1280) - w - 24 * s) or (24 * s)
        y = (VH or 720) - h - 24 * s
    end
    local cut = 9 * s
    local pad = 8 * s
    local fixo = cut + 4 * s + 9 * s + 4 * s + pad          -- losango + folgas + recorte + margem (em px)
    local dados, totalNeed = {}, 0
    for i, l in ipairs(linhas) do
        local cargas, nivel = l[2] or 0, l[3] or 0
        local label = string.format("%s %d/%d", TT(l[1]), cargas, nivel)
        local tempo
        if l[4] then
            local sg = math.ceil(l[4])
            tempo = string.format("%d:%02d", math.floor(sg / 60), sg % 60)
        end
        local function larg(txt)                        -- medir() devolve nil neste UE4SS: estimativa + 12% de folga
            return medir(hud, txt, f, 1.0) or (estLargura(txt, 1.0) * 1.12)
        end
        local wl, hl = larg(label), 24
        local wt = 0
        if tempo then wt = math.max(larg(tempo), larg("8:88")) end
        local need = wl + (tempo and (wt + 8 * s) or 0) + fixo
        dados[i] = { label = label, tempo = tempo, wl = wl, hl = hl, wt = wt, need = need, cargas = cargas, nivel = nivel }
        totalNeed = totalNeed + need
    end
    local avail = w - gap * (n - 1)
    local e = math.min(avail / math.max(1, totalNeed), (h - 12 * s) / 24, 0.95 * s)
    e = math.max(e, 0.45 * s)
    local cx0 = x
    for i = 1, n do
        local d = dados[i]
        local cw = avail * d.need / totalNeed
        local cargas, nivel = d.cargas, d.nivel
        local cheio = nivel > 0 and cargas >= nivel
        local corTxt = cheio and { 255, 248, 225 } or (cargas > 0 and { 251, 191, 36 } or { 251, 113, 133 })
        -- placa + aro ciano (como no aviso de Revive)
        hSombraPlaca(hud, cx0, y, cw, h, cut, s, 1)
        hChamferFill(hud, cx0, y, cw, h, cut, { 12, 24, 40 }, { 6, 10, 24 }, 0.95)
        hChamferRimCiano(hud, cx0, y, cw, h, cut, 1, 1.3 * s)
        -- losango pequeno: ciano (cheio), ouro (parcial), rosa (sem cargas)
        local dr = 4.5 * s
        local dcx, dcy = cx0 + cut + 4 * s + dr, y + (h - 5 * s) * 0.5
        local cT, cB, cS = { 165, 243, 252 }, { 34, 211, 238 }, { 8, 24, 30 }
        if not cheio and cargas > 0 then cT, cB = { 254, 243, 199 }, { 245, 158, 11 } end
        if cargas <= 0 then cT, cB, cS = { 254, 205, 211 }, { 244, 63, 94 }, { 46, 8, 16 } end
        hDiamondFill(hud, dcx, dcy, dr, cT, cB, 1, 1.4 * s)
        -- texto: "Revive 2/3" + tempo da proxima carga
        local tx0 = dcx + dr + 4 * s
        local ty = y + (h - 5 * s - d.hl * e) * 0.5
        hud:DrawText(d.label, hRgb(corTxt[1], corTxt[2], corTxt[3], 1), tx0, ty, f, e, false)
        if d.tempo then
            hud:DrawText(d.tempo, hRgb(184, 198, 214, 1), cx0 + cw - pad - d.wt * e, ty, f, e, false)
        end
        -- barra de cargas no rodape (ciano -> esmeralda), encolhe conforme as cargas sao gastas
        local frac = nivel > 0 and math.max(0, math.min(1, cargas / nivel)) or 0
        local bx0, bx1 = cx0 + cut, cx0 + cw - cut
        local by, bh = y + h - 5 * s, 2.2 * s
        local full = bx1 - bx0
        hud:DrawRect(hRgb(255, 255, 255, 0.10), bx0, by, full, bh)
        if frac > 0 then
            local fw = full * frac
            local m = 8
            for j = 0, m - 1 do
                local xa = (j / m) * full
                if xa < fw - 0.01 then
                    local t = (j + 0.5) / m
                    local r, g, b = 126 + (52 - 126) * t, 241 + (211 - 241) * t, 255 + (153 - 255) * t
                    local xb = math.min(fw, ((j + 1) / m) * full)
                    if xb > xa then hud:DrawRect(hRgb(r, g, b, 0.95), bx0 + xa, by, xb - xa, bh) end
                end
            end
        end
        cx0 = cx0 + cw + gap
    end
end

local function desenhar(self, sx, sy)
    ultimaBatida = relogioHud
    local temAviso = P.toast ~= nil and P.agora() < P.toast.ate
    local alvo = P.olho and P.olho.alvo
    local mapa = P.mapa and P.mapa.ativo and P.mapa.ativo()
    local painel = P.cercoPainel and P.cercoPainel()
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
    if mapa then
        local t0 = os.clock()
        local ok, e = pcall(P.mapa.desenhar, hud, VW, VH, cor, f)
        if not ok and not P.mapaErro then P.mapaErro = true; P.log("mapa: erro no desenho: " .. tostring(e)) end
    end
    if alvo and not P.menu.aberto then desenharOlho(hud, f, alvo) end
    if P.menu.aberto and P.ui then desenharJanela(hud, f) end
    if painel then desenharPainel(hud, f, painel) end
    if rvHud and #rvHud > 0 then desenharReviveHud(hud, f, rvHud, mapa) end
    if temAviso then desenharAviso(hud, f) end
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
    if not preId then
        -- a classe do HUD so existe depois que o mundo carrega: tenta a cada 5 s ate conseguir
        if relogioHud - tentativa >= 10 then armar() end
    elseif (P.menu.aberto or P.toast or P.reviveHudLinhas or (P.mapa and P.mapa.ativo and P.mapa.ativo())) and relogioHud - ultimaBatida > 6 and relogioHud - tentativa >= 20 then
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
