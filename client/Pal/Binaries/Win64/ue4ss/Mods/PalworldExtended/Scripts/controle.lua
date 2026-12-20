-- Controle (gamepad) e navegacao do menu. Duplo toque no L3 (clique do analogico esquerdo), com o personagem livre:
--   perto do NPC do Endless Gauntlet ou do The Last Gladiator -> abre o evento; longe -> abre o menu do F10.
-- Com qualquer menu do mod aberto (pelo teclado ou pelo controle):
--   direcional / analogico esquerdo move o destaque, A clica, B volta/fecha, Y confirma, LB/RB trocam de aba.
--   Analogico direito rola o conteudo (quanto mais inclinado, mais rapido: do inicio ao fim em menos de 1 s);
--   LT/RT = pagina, Home/End = inicio/fim. Rolou com o analogico e apertou direcional: o destaque recomeca do que
--   esta VISIVEL (nao puxa a rolagem de volta). Mexeu o mouse: volta ao modo mouse (cursor do mod, sem destaque).
-- Mouse e controle funcionam juntos. Le os botoes pela Unreal (IsInputKeyDown).
local P = PWE
local U = P.ui
if not U then return end
local C = { foco = 1, visivel = false }
P.controleUI = C

local NOMES = { baixo = "Gamepad_DPad_Down", cima = "Gamepad_DPad_Up", esq = "Gamepad_DPad_Left", dir = "Gamepad_DPad_Right",
    a = "Gamepad_FaceButton_Bottom", b = "Gamepad_FaceButton_Right", y = "Gamepad_FaceButton_Top", lb = "Gamepad_LeftShoulder", rb = "Gamepad_RightShoulder",
    lcima = "Gamepad_LeftStick_Up", lbaixo = "Gamepad_LeftStick_Down", lesq = "Gamepad_LeftStick_Left", ldir = "Gamepad_LeftStick_Right",
    rcima = "Gamepad_RightStick_Up", rbaixo = "Gamepad_RightStick_Down", lt = "Gamepad_LeftTrigger", rt = "Gamepad_RightTrigger",
    home = "Home", fim = "End", mouseE = "LeftMouseButton", x = "Gamepad_FaceButton_Left", f = "F", mouseD = "RightMouseButton" }
NOMES.roda, NOMES.rstickY, NOMES.pgCima, NOMES.pgBaixo = "MouseWheelAxis", "Gamepad_RightY", "PageUp", "PageDown"
NOMES.l3 = "Gamepad_LeftThumbstick"
local CHAVE = {}
local function chave(n)
    if not CHAVE[n] then CHAVE[n] = { KeyName = FName(NOMES[n]) } end
    return CHAVE[n]
end
local function pc()
    local c = P.controle and P.controle()
    return P.valid(c) and c or nil
end
local function apertado(c, n) return P.safe(function() return c:IsInputKeyDown(chave(n)) end) == true end
local function analogico(c, n) return P.num(P.safe(function() return c:GetInputAnalogKeyState(chave(n)) end)) or 0 end

local function telaDoJogoAberta(c)
    if P.safe(function() return c.bShowMouseCursor end) == true then return true end
    if P.safe(function() return c:IsMoveInputIgnored() end) == true then return true end
    if P.safe(function() return c:IsLookInputIgnored() end) == true then return true end
    return false
end

local function abrirPeloControle()
    C.foco, C.visivel = 1, true
    local T, G = P.torre, P.glad
    if T and T.pertoNPC and not T.ativo and U.abrirTorre then U.abrirTorre()
    elseif G and G.pertoNPC and not G.ativo and U.abrirGlad then U.abrirGlad()
    else U.abrir() end
end

-- teclado na tela: a area grande que bloqueia o clique atras dele nao e um botao; com ela presente so as teclas (indices depois dela) entram na navegacao
local function inicioFoco()
    local A, ini = U.areas or {}, 1
    for i, b in ipairs(A) do
        if not b[6] and b[3] * b[4] > 150000 then ini = i + 1 end
    end
    return ini
end

-- ---------------------------------------------------------------- destaque (so no modo controle)
local montarOriginal = U.montar
U.montar = function(...)
    montarOriginal(...)
    if not (C.visivel and P.menu.aberto) then return end
    local A = U.areas or {}
    if #A == 0 then return end
    if C.foco > #A then C.foco = #A end
    if C.foco < 1 then C.foco = 1 end
    do local ini = inicioFoco(); if C.foco < ini and ini <= #A then C.foco = ini end end
    local a = A[C.foco]
    if a[6] then return end                          -- fora da vista (rolou com o analogico): sem moldura
    local L = U.lista
    local x, y, w, h = a[1] - 4, a[2] - 4, a[3] + 8, a[4] + 8
    L[#L + 1] = { "r", "foco", a[1], a[2], a[3], a[4] }
    L[#L + 1] = { "r", "glow", x - 2, y - 2, w + 4, 2 }
    L[#L + 1] = { "r", "glow", x - 2, y + h, w + 4, 2 }
    L[#L + 1] = { "r", "glow", x - 2, y, 2, h }
    L[#L + 1] = { "r", "glow", x + w, y, 2, h }
    L[#L + 1] = { "r", "ouro", x, y, w, 3 }
    L[#L + 1] = { "r", "ouro", x, y + h - 3, w, 3 }
    L[#L + 1] = { "r", "ouro", x, y, 3, h }
    L[#L + 1] = { "r", "ouro", x + w - 3, y, 3, h }
end
local fecharOriginal = U.fechar
U.fechar = function(...) C.visivel = false; C.revelar = false; return fecharOriginal(...) end

-- ---------------------------------------------------------------- rolagem
local function rolar(delta)
    local m = U.maxRolar or 0
    if m <= 0 then return false end
    local o = U.rolar[U.aba] or 0
    local n = math.floor(math.min(math.max(o + delta, 0), m) + 0.5)
    if n ~= o then U.rolar[U.aba] = n; return true end
    return false
end

-- ---------------------------------------------------------------- navegacao
local function areaSobMouse()
    local mx, my = P.mouse.x, P.mouse.y
    if not P.mouse.ok then return nil end
    local A = U.areas or {}
    for i = #A, 1, -1 do
        local a = A[i]
        if not a[6] and mx >= a[1] and mx <= a[1] + a[3] and my >= a[2] and my <= a[2] + a[4] then return i end
    end
end

-- conteudo = areas depois das abas / do X (U.nCab); na janela da Torre / Gladiator so o X vem antes
local function ehConteudo(i)
    return i > ((U.torre or U.glad) and 1 or (U.nCab or 13))
end

-- escolhe o botao VISIVEL mais proximo do topo (dy >= 0) ou da base (dy < 0) da janela de conteudo; xRef alinha na horizontal
local function visivelNoPonto(dy, xRef)
    local A, ini = U.areas or {}, inicioFoco()
    local melhor, nota = nil, math.huge
    for i, b in ipairs(A) do
        if i >= ini and ehConteudo(i) and not b[6] then
            local ypos = (dy >= 0) and b[2] or -(b[2] + b[4])
            local n = ypos * 1000 + math.abs(b[1] + b[3] / 2 - xRef)       -- primeiro a linha, depois o mais perto na horizontal
            if n < nota then melhor, nota = i, n end
        end
    end
    return melhor
end

-- para cima/baixo vai para a linha mais proxima e, nela, para o botao mais perto na horizontal;
-- para os lados fica na mesma linha (o mais perto naquela direcao). So passa por botoes visiveis; se nao ha nenhum
-- naquela direcao, vai ao proximo fora da vista e a rolagem o traz (C.revelar).
local function mover(dx, dy)
    local A = U.areas or {}
    local ini = inicioFoco()
    if C.foco < ini then C.foco = ini end
    local a = A[C.foco]
    if not a or a[6] then
        -- o destaque saiu da vista (rolou com o analogico / roda): recomeca do que esta visivel agora
        local xRef = a and (a[1] + a[3] / 2) or (U.W / 2)
        local i = visivelNoPonto(dy ~= 0 and dy or 1, xRef)
        if i then C.foco = i end
        return
    end
    local cx, cy = a[1] + a[3] / 2, a[2] + a[4] / 2
    local melhor, nota = nil, math.huge
    if dy ~= 0 then
        for passo = 1, 2 do                                -- passo 1: so visiveis; passo 2: tambem os fora da vista
            local linha = math.huge
            for i, b in ipairs(A) do
                local by = b[2] + b[4] / 2
                local d = (by - cy) * dy
                if i ~= C.foco and i >= ini and (passo == 2 or not b[6]) and d > 8 and d < linha then linha = d end
            end
            if linha ~= math.huge then
                for i, b in ipairs(A) do
                    local bx, by = b[1] + b[3] / 2, b[2] + b[4] / 2
                    local d = (by - cy) * dy
                    if i ~= C.foco and i >= ini and (passo == 2 or not b[6]) and d > 8 and d <= linha + 14 then
                        local n = math.abs(bx - cx)
                        if n < nota then melhor, nota = i, n end
                    end
                end
            end
            if melhor then
                if passo == 2 and A[melhor][6] then C.revelar, C.revelarN = true, 0 end
                break
            end
        end
    else
        for i, b in ipairs(A) do
            local bx, by = b[1] + b[3] / 2, b[2] + b[4] / 2
            local d = (bx - cx) * dx
            local mesmaLinha = math.abs(by - cy) <= math.max(a[4], b[4]) / 2 + 6
            if i ~= C.foco and i >= ini and not b[6] and d > 4 and mesmaLinha and d < nota then melhor, nota = i, d end
        end
    end
    if melhor then C.foco = melhor end
end

local function clicarFoco()
    local a = (U.areas or {})[C.foco]
    if not a then return end
    if a[6] then mover(0, 1); return end                    -- fora da vista: primeiro volta para a vista
    U.clicar(a[1] + a[3] / 2, a[2] + a[4] / 2)
end

local function voltar()
    -- 1) submenu aberto: fecha so ele
    if P.busca and P.busca.menu then if P.busca.voltarMenu then P.busca.voltarMenu() else P.busca.menu = nil end; U.montar(); return end
    if P.busca and P.busca.pend then P.busca.pend = nil; U.montar(); return end
    if P.grausEstado and P.grausEstado.picker then P.grausEstado.picker = nil; U.montar(); return end
    if P.grausEstado and P.grausEstado.pend then P.grausEstado.pend = nil; U.montar(); return end
    if P.lote and P.lote.confirma then P.lote.confirma = nil; U.montar(); return end
    if P.bases and P.bases.digitando then P.bases.digitando = nil; U.montar(); return end
    if U.apagarArmado then U.apagarArmado = nil; U.montar(); return end
    if P.busca and P.busca.det then P.busca.det = nil; U.montar(); return end
    if U.torre or U.glad then U.fechar(); return end
    -- 2) conteudo da aba -> categoria (a aba atual) -> X -> fecha
    C.visivel = true
    if U.aba == 9 and P.asasVoltar and P.asasVoltar(C) then U.montar(); return end      -- Wardrobe: skin/arma -> botao da categoria
    local tabAtual = 1 + (U.aba or 1)                 -- area 1 = X, areas 2.. = abas
    if C.foco == 1 then U.fechar(); return end
    if C.foco > 1 and C.foco <= (U.nCab or 13) then C.foco = 1 else C.foco = tabAtual end
    U.montar()
end

-- Y = Confirm: sai do submenu aberto MANTENDO o que foi feito nele (o B/Back descarta)
local function confirmar()
    if P.busca and P.busca.menu then P.busca.menu = nil; U.montar(); return true end
    if P.busca and P.busca.pend then P.busca.aplicarPend(); U.montar(); return true end
    local E = P.grausEstado
    if E and E.picker then
        local pk = E.picker
        if pk.multi and pk.multi > 0 then local cb, l = pk.cb, pk.ordem; E.picker = nil; if cb then cb(l) end else E.picker = nil end
        U.montar(); return true
    end
    if E and E.pend then E.pend = nil; U.montar(); return true end
    if P.rev and P.rev.confirma then P.rev.confirmar(); U.montar(); return true end
    if P.lote and P.lote.confirma then if P.loteConfirmar then P.loteConfirmar() end; U.montar(); return true end
    local B = P.bases
    if B and B.digitando and B.tecla then B.tecla("\n"); U.montar(); return true end
    if U.apagarArmado and B then local i = U.apagarArmado; U.apagarArmado = nil; B.apagar(i); U.montar(); return true end
    if P.busca and P.busca.det then P.busca.det = nil; U.montar(); return true end
    return false
end

-- ---------------------------------------------------------------- leitura
local antes, desde = {}, {}
local relogioC, PASSO = 0, 0.033
local REPETE_1, REPETE = 0.35, 0.12
local function borda(c, n, segurou)
    local d = apertado(c, n)
    local foi = false
    if d and not antes[n] then foi, desde[n] = true, relogioC + REPETE_1
    elseif d and segurou and desde[n] and relogioC >= desde[n] then foi, desde[n] = true, relogioC + REPETE end
    antes[n] = d
    return foi
end
-- direcional e analogico esquerdo na mesma direcao: le os dois (sem curto-circuito) para o estado de cada um ficar em dia
local function direcao(c, n1, n2)
    local a = borda(c, n1, true)
    local b = borda(c, n2, true)
    return a or b
end

local livreDesde = 0
local nTela = 0     -- contador: 'tela do jogo aberta' (3 chamadas de reflexao) so a 5 Hz e na hora do combo
local nTick = 0
local L3_JANELA = 0.45   -- segundos entre os dois toques no L3 (duplo toque abre/fecha o menu)
local l3Antes, l3Ultimo = false, -10
local function duploL3(c)
    local d = apertado(c, "l3")
    local foi = false
    if d and not l3Antes then
        if relogioC - l3Ultimo <= L3_JANELA then foi, l3Ultimo = true, -10 else l3Ultimo = relogioC end
    end
    l3Antes = d
    return foi
end

local ultMx, ultMy = nil, nil
local arrastando, mouseAntes = false, false
local lmbGlobal = false
local DIRS = { "baixo", "cima", "esq", "dir", "lbaixo", "lcima", "lesq", "ldir" }
local presa = {}
local STICK_ZONA = 0.15

-- O relogio do controle e o tempo REAL (antes somava 0,033 por chamada: depois de um engasgo o jogo dispara as chamadas
-- atrasadas em sequencia, o relogio "andava" depressa e o direcional segurado repetia varias vezes de uma vez, descendo ate o fim da lista).
local ultReal, dtMax, nRapidas, nTicksAbertos = nil, 0, 0, 0
local menuAntes = false
local function laco()
    -- vigia: janela do mod fechada = nenhuma trava do mod no jogo (vale mesmo com o controle desligado ou carregando)
    local ov = U.entrada and U.entrada.overlay
    if not P.menu.aberto and not ov and U.entrada and (U.entrada.ativa or U.entrada.hud or U.entrada.cursor or U.entrada.move > 0 or U.entrada.look > 0 or #U.entrada.ics > 0) and U.liberarEntrada then
        U.liberarEntrada("vigia")
    end
    if ov and not P.menu.aberto and U.cursorGarantir then
        nTickOv = (nTickOv or 0) + 1
        if nTickOv % 30 == 0 then
            pcall(U.cursorGarantir)                        -- overlay aberto: o jogo as vezes zera as travas; repõe ~1x/s
            if U.mouseLivre then pcall(U.mouseLivre) end   -- e se capturou o mouse (minimizar/restaurar a janela), solta de novo
        end
    end
    local agoraReal = os.clock()
    local dt = ultReal and (agoraReal - ultReal) or PASSO
    ultReal = agoraReal
    relogioC = agoraReal
    if P.menu.aberto then
        nTicksAbertos = nTicksAbertos + 1
        if dt > dtMax then dtMax = dt end
        if dt < 0.012 then nRapidas = nRapidas + 1 end
    end
    -- menu acabou de abrir: direcional/analogico ja apertado nesse instante nao conta como comando (so repete se continuar segurado)
    if P.menu.aberto and not menuAntes then
        local c0 = pc()
        if c0 then
            for _, n in ipairs({ "baixo", "cima", "esq", "dir", "lbaixo", "lcima", "lesq", "ldir" }) do
                if apertado(c0, n) then antes[n] = true; desde[n] = relogioC + 0.8 end
            end
        end
        nRapidas, dtMax, nTicksAbertos = 0, 0, 0
    elseif menuAntes and not P.menu.aberto and P.devCerco then
        P.log(string.format("controle: menu fechou | %d ciclos do laco, maior intervalo %.0f ms, %d ciclos colados (<12 ms)", nTicksAbertos, dtMax * 1000, nRapidas))
    end
    menuAntes = P.menu.aberto == true
    if P.carregando or P.cfg.controle == false then return end
    local c = pc()
    if not c then return end
    local pressionouCombo = duploL3(c)
    if P.menu.aberto then
        if pressionouCombo then U.fechar(); livreDesde = relogioC; return end
        nTick = nTick + 1
        local mudou = false
        local lento = (nTick % 2 == 0)                    -- teclas secundarias a 15 Hz (menos chamadas de reflexao)
        if nTick % 8 == 0 and U.cursorGarantir then U.cursorGarantir() end if nTick % 30 == 15 and U.mouseLivre and not lmbGlobal and not C.visivel then
            -- reaplicar o modo de entrada com um direcional/analogico apertado faz o jogo perder o "soltar" dele (a tecla fica presa
            -- e o menu desce sozinho): so no modo mouse e com nenhuma direcao segurada
            local seguraDir = false
            for _, n in ipairs(DIRS) do if antes[n] then seguraDir = true; break end end
            if not seguraDir then U.mouseLivre() end
        end

        -- soltou o botao esquerdo: o jogo captura o mouse no clique e o cursor voltava ao ponto clicado
        local lmbG = apertado(c, "mouseE")
        if lmbGlobal and not lmbG and U.mouseLivre then U.mouseLivre() end
        lmbGlobal = lmbG
        -- mouse mexeu -> modo mouse: some o destaque do controle, aparece o cursor do mod
        local mx, my = P.mouse.x, P.mouse.y
        -- cursor reposto pelo mod depois de o jogo mexer nele: o pulo do ponteiro nao e o usuario mexendo o mouse
        local cursorRecolocado = U.corrigidoEm and (relogioC - U.corrigidoEm) < 0.8
        if P.mouse.ok and ultMx and not cursorRecolocado and (math.abs(mx - ultMx) + math.abs(my - ultMy) > 4) and C.visivel then
            C.visivel = false; mudou = true
        end
        ultMx, ultMy = mx, my

        -- controle em uso -> modo controle; o destaque comeca no botao que estava sob o mouse (ou no que ficou visivel)
        local function nav(dx, dy)
            local focoAntes, visAntes = C.foco, C.visivel
            if P.devCerco then
                P.log(string.format("controle: nav(%d,%d) visivel=%s foco=%d areas=%d aba=%s", dx, dy, tostring(visAntes), focoAntes, #(U.areas or {}), tostring(U.aba)))
            end
            if not C.visivel then
                C.visivel = true
                local i = areaSobMouse()
                if i and i >= inicioFoco() then C.foco = i end
                local a = (U.areas or {})[C.foco]
                if a and a[6] then mover(dx, dy) end
            else
                mover(dx, dy)
            end
            -- o destaque foi para um botao fora da vista (cima OU baixo): rola JA o suficiente para ele aparecer (nao depende do proximo ciclo)
            if dy ~= 0 then
                local a = (U.areas or {})[C.foco]
                if a and a[6] then
                    local TOPO, BASE = U.TOPO or 164, U.BASE or 698
                    local d = (a[2] < TOPO) and (a[2] - TOPO - 12) or (a[2] + a[4] - BASE + 12)
                    if rolar(d) then C.revelar = false end
                end
            end
            mudou = true
        end
        if direcao(c, "cima", "lcima") then nav(0, -1) end
        if direcao(c, "baixo", "lbaixo") then nav(0, 1) end
        if direcao(c, "esq", "lesq") then nav(-1, 0) end
        if direcao(c, "dir", "ldir") then nav(1, 0) end
        -- direcao apertada sem parar por mais de 3 s = o jogo perdeu o "soltar" da tecla (ficava descendo sozinho ate fechar e abrir o menu):
        -- limpa as teclas apertadas (o mesmo que fechar e abrir fazia)
        for _, n in ipairs(DIRS) do
            if antes[n] then
                presa[n] = presa[n] or relogioC
                if relogioC - presa[n] > 3.0 then
                    presa[n] = nil
                    P.log("controle: direcao " .. n .. " apertada ha mais de 3 s; limpando as teclas apertadas")
                    if U.soltarTeclas then U.soltarTeclas() end
                    for _, m in ipairs(DIRS) do antes[m] = false; presa[m] = nil end
                end
            else
                presa[n] = nil
            end
        end
        if borda(c, "a") then
            if C.visivel then clicarFoco() else C.visivel = true; local i = areaSobMouse(); if i and i >= inicioFoco() then C.foco = i end end
            mudou = true
        end

        -- Wardrobe: X (quadrado), tecla F ou botao direito do mouse marcam a skin sob o destaque / o mouse como favorita
        if U.aba == 9 and P.skinAsa and P.skinAsa.favoritar and not P.skinAsa.digPre then
            local function fav(i)
                local a = i and (U.areas or {})[i]
                local fn = a and not a[6] and a[5]
                if type(fn) == "table" and fn.fav then P.skinAsa.favoritar(fn.fav); mudou = true end
            end
            if (borda(c, "x") or borda(c, "f")) and C.visivel then fav(C.foco) end
            if borda(c, "mouseD") then fav(areaSobMouse()) end
        end

        local lb, rb = borda(c, "lb"), borda(c, "rb")
        if not U.torre and not U.glad and not (P.lote and P.lote.confirma) and not (P.grausEstado and P.grausEstado.picker) then
            local N = U.NABAS or 12
            local novo
            if lb then novo = ((U.aba or 1) - 2) % N + 1 end
            if rb then novo = ((U.aba or 1)) % N + 1 end
            if novo then
                U.aba = novo; U.rolar[novo] = 0
                C.foco = 1 + novo; C.revelar = false; mudou = true         -- o destaque fica na aba nova; "baixo" entra no conteudo
                if not C.visivel then C.visivel = true end
            end
        end

        if not U.torre and not U.glad and (U.maxRolar or 0) > 0 then
            -- analogico direito: velocidade cresce com a inclinacao (devagar = fino, no limite = inicio->fim em menos de 1 s)
            local delta = 0
            local roda = analogico(c, "roda")
            if roda ~= 0 then delta = -roda * 70 end
            local stick = analogico(c, "rstickY")
            local s = math.abs(stick)
            if s > STICK_ZONA then
                local v = (s - STICK_ZONA) / (1 - STICK_ZONA)
                delta = delta - (stick > 0 and 1 or -1) * (6 + v * v * 100)
            elseif s == 0 and lento then                    -- sem leitura analogica: usa as teclas digitais do analogico direito
                if apertado(c, "rcima") then delta = delta - 40 elseif apertado(c, "rbaixo") then delta = delta + 40 end
            end
            if lento then
                local pag = (U.BASE or 698) - (U.TOPO or 164) - 60
                if borda(c, "pgCima") or borda(c, "lt") then delta = delta - pag end
                if borda(c, "pgBaixo") or borda(c, "rt") then delta = delta + pag end
                if borda(c, "home") then delta = -1e6 end
                if borda(c, "fim") then delta = 1e6 end
            end
            if delta ~= 0 and rolar(delta) then mudou = true end

            -- arrastar a barra de rolagem com o mouse (clique na faixa pula para o ponto)
            local bar = U.barra
            local lmb = bar and apertado(c, "mouseE") or false
            if bar and P.mouse.ok then
                if lmb and not mouseAntes and mx >= bar.x - 10 and mx <= bar.x + bar.w + 6 and my >= bar.y and my <= bar.y + bar.h then arrastando = true end
                if lmb and arrastando then
                    local f = (my - bar.y - bar.th / 2) / math.max(1, bar.h - bar.th)
                    if rolar(math.min(1, math.max(0, f)) * bar.max - (U.rolar[U.aba] or 0)) then mudou = true end
                end
            end
            if not lmb then arrastando = false end
            mouseAntes = lmb
        else
            arrastando, mouseAntes = false, false
        end

        -- destaque fora da vista por causa de um movimento do direcional: uma rolagem o traz de volta (so desse movimento)
        if C.revelar and C.visivel then
            local a = (U.areas or {})[C.foco]
            if a and a[6] then
                local TOPO, BASE = U.TOPO or 164, U.BASE or 698
                local d = (a[2] < TOPO) and (a[2] - TOPO - 12) or (a[2] + a[4] - BASE + 12)
                if rolar(d) then mudou = true end
                C.revelarN = (C.revelarN or 0) + 1
                if C.revelarN > 4 then C.revelar = false end
            else
                C.revelar = false
            end
        end

        if borda(c, "y") and confirmar() then return end
        if borda(c, "b") then voltar(); return end
        if mudou and P.menu.aberto then U.montar() end
        livreDesde = relogioC
        return
    end
    arrastando, mouseAntes, ultMx = false, false, nil
    -- Uma abertura por combinacao; segurar os dois nao reabre nem ativa um botao do menu.
    nTela = nTela + 1
    local aberta = false
    if pressionouCombo or nTela % 6 == 0 then
        aberta = telaDoJogoAberta(c)
        if aberta then livreDesde = relogioC end
    end
    if pressionouCombo and not aberta and relogioC - livreDesde > 0.4 then abrirPeloControle() end
end

local ok = type(LoopInGameThreadWithDelay) == "function" and pcall(LoopInGameThreadWithDelay, 33, function()
    local t0 = os.clock()
    -- ja estamos na thread do jogo: abrir/fechar o menu e mexer na entrada rodam AGORA (pelo ExecuteInGameThread atrasavam ~1 s,
    -- e um menu do jogo aberto nesse intervalo tinha o modo de entrada sobrescrito pelo fechamento atrasado do menu do mod)
    local antigoNoLaco = P.noLaco
    P.noLaco = true
    pcall(laco)
    P.noLaco = antigoNoLaco
    if P.perfAdd then P.perfAdd("controle.laco", (os.clock() - t0) * 1000) end
end)
if not ok then PASSO = 0.05; LoopAsync(50, function() P.noJogo(laco); return false end) end
