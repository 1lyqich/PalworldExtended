-- Elmos dos bosses da torre (Zoe/Lily/Marcus/Axel/Victor/Saya/Bjorn Hat): o elmo carrega a malha de corpo inteiro do boss
-- (PalSchema appearance, linhas GYM_Head_*). O jogo desenha essa malha POR CIMA do corpo, cabeca, cabelo e traje do jogador;
-- aqui esses componentes deixam de ser desenhados (so o desenho: a pose/animacao continua rodando) enquanto a malha do boss
-- estiver no personagem, e voltam ao normal quando ela sai.
local P = PWE
local S = {}
P.skinBoss = S

local ocultos = {}           -- endereco do componente -> componente (os que esta rotina escondeu)
local listou = false
local ult = -10

local function caminhoMalha(c)
    for _, f in ipairs({ function() return c.SkeletalMeshAsset end, function() return c:GetSkeletalMeshAsset() end,
                         function() return c.SkinnedAsset end, function() return c:GetSkinnedAsset() end }) do
        local m = P.safe(f)
        if m ~= nil then
            local n = P.safe(function() return m:GetFullName() end)
            if type(n) == "string" and n ~= "" then return n end
            local g = P.safe(function() return m:get():GetFullName() end)
            if type(g) == "string" and g ~= "" then return g end
        end
    end
    return ""
end

-- malhas de boss maiores que o jogador: a malha segue os ossos do jogador (pose do lider), entao uma malha 1.28x maior fica
-- deformada (pernas, rosto). Escala o componente para ficar na altura do jogador.
local ESCALA = { VikingBoss = 0.78 }
local escalados = {}
local function ajustar(c, cam)
    local ad = P.safe(function() return c:GetAddress() end)
    if not ad then return end
    local f
    for chave, v in pairs(ESCALA) do if cam:find(chave, 1, true) then f = v end end
    local e = escalados[ad]
    if f and (not e or e.f ~= f) then
        local ok = pcall(function() c:SetRelativeScale3D({ X = f, Y = f, Z = f }) end)
        if ok then escalados[ad] = { f = f, c = c }; P.log("skin_boss: escala " .. f .. " em " .. cam) end
    elseif not f and e then
        pcall(function() c:SetRelativeScale3D({ X = 1, Y = 1, Z = 1 }) end)
        escalados[ad] = nil
    end
end
local function desajustarTudo()
    for ad, e in pairs(escalados) do
        if P.valid(e.c) then pcall(function() e.c:SetRelativeScale3D({ X = 1, Y = 1, Z = 1 }) end) end
        escalados[ad] = nil
    end
end

-- cabelo estatico da malha do boss: esconde os ossos de cabelo (HideBoneByName) para o elmo de cabelo (com fisica) aparecer sozinho
local ossosFeitos = {}
local function ehCabelo(cam)   -- elmos de cabelo dos bosses (menos Zenara) e seus recolors HeadE<cod><num>: ficam visiveis com a Full Skin
    for _, n in ipairs({ "035", "036", "037", "038", "039", "040", "048" }) do
        if cam:find("/HeadEquip" .. n .. "/", 1, true) or cam:find("/HeadE%w%w%w%w" .. n .. "/") then return true end
    end
    return false
end
local function mostrarSecoes(c, mats)
    for _, mi in ipairs(mats or {}) do
        for lod = 0, 3 do for sec = 0, 24 do pcall(function() c:ShowMaterialSection(mi, sec, true, lod) end) end end
    end
end

-- "Nome material keep" no arquivo de ajuste: nao esconde o MATERIAL do cabelo estatico desse boss (so os ossos das mechas), para ficar
-- a base do couro cabeludo que o elmo parcial nao tem
local function mantemMaterial(cam)
    local nome
    for chave, n in pairs({ GrassBoss = "Zoe", ForestBoss = "Lily", DesertBoss = "Marcus", ElectricBoss = "Axel", SnowBoss = "Victor", SakurajimaBoss = "Saya", Sorajimaboss = "Auri" }) do if cam:find(chave, 1, true) then nome = n end end
    local f = nome and io.open("ue4ss/Mods/PWE_cabelo_ajuste.txt", "r")
    local keep = false
    if f then
        for l in f:lines() do
            local n, v = l:match("^(%a+)%s+material%s+(%a+)")
            if n == nome and v == "keep" then keep = true end
        end
        f:close()
    end
    return keep
end
-- "Nome ossos keep padrao1 padrao2" no arquivo de ajuste: ossos do cabelo estatico cujo nome contem o padrao NAO sao escondidos
-- (partes da malha ligadas a esses ossos, ex.: franja/mascara, continuam visiveis)
local function ossosMantidos(cam)
    local nome
    for chave, n in pairs({ GrassBoss = "Zoe", ForestBoss = "Lily", DesertBoss = "Marcus", ElectricBoss = "Axel", SnowBoss = "Victor", SakurajimaBoss = "Saya", Sorajimaboss = "Auri" }) do if cam:find(chave, 1, true) then nome = n end end
    local pad = {}
    local f = nome and io.open("ue4ss/Mods/PWE_cabelo_ajuste.txt", "r")
    if f then
        for l in f:lines() do
            local n, resto = l:match("^(%a+)%s+ossos%s+keep%s+(.*)")
            if n == nome then for w in resto:gmatch("%S+") do pad[#pad + 1] = w:lower() end end
        end
        f:close()
    end
    return pad
end
local function esconderCabelo(c, cam)
    if cam:find("WorldTree", 1, true) then return end   -- Zenara: sem fisica (o cabelo com fisica atravessa a roupa); fica o cabelo estatico da malha
    local ad = P.safe(function() return c:GetAddress() end)
    if not ad then return end
    local e = ossosFeitos[ad]
    if e and e.cam == cam then return end
    if e then   -- trocou de skin no mesmo componente: devolve os ossos da malha anterior e refaz
        for _, b in ipairs(e.ocu) do pcall(function() c:UnHideBoneByName(FName(b), 0) end) end
        mostrarSecoes(c, e.mats)
        ossosFeitos[ad] = nil
    end
    local ocu = {}
    ossosFeitos[ad] = { c = c, ocu = ocu, cam = cam }
    local n = P.safe(function() return c:GetNumBones() end) or 0
    local nomes, hide = {}, 0
    local padMant = ossosMantidos(cam)
    for i = 0, n - 1 do   -- o estado de ossos escondidos pode ter ficado da malha anterior (indices): zera na malha nova antes de esconder
        local b = P.safe(function() return c:GetBoneName(i):ToString() end)
        if b then pcall(function() c:UnHideBoneByName(FName(b)) end) end
    end
    for i = 0, n - 1 do
        local b = P.safe(function() return c:GetBoneName(i):ToString() end)
        if b then
            nomes[#nomes + 1] = b
            local l = b:lower()
            local mantem = false
            for _, pd in ipairs(padMant) do if l:find(pd, 1, true) then mantem = true end end
            if not mantem and (l:find("hair", 1, true) or l:find("headequip", 1, true)) then
                if pcall(function() c:HideBoneByName(FName(b), 0) end) then hide = hide + 1; ocu[#ocu + 1] = b end
            end
        end
    end
    P.log("skin_boss: ossos da malha do boss (" .. n .. "), escondidos de cabelo: " .. hide)
    P.log("skin_boss: nomes dos ossos: " .. table.concat(nomes, ","))
    local cabeloCompleto = not mantemMaterial(cam)
    -- materiais/secoes: esconde as secoes cujo slot/material tem "hair" no nome (a touca/franja presa ao osso Head)
    local mats = P.safe(function() return c:GetMaterials() end)
    local slots = P.safe(function() return c:GetMaterialSlotNames() end)
    local mn, ocultas = {}, 0
    local nm = mats and (P.safe(function() return #mats end) or 0) or 0
    for i = 1, nm do
        local m = P.safe(function() return mats[i]:get() end)
        local sl = slots and P.safe(function() return slots[i]:get():ToString() end) or "?"
        local par = m and (P.safe(function() return m.Parent:GetFullName() end) or P.safe(function() return m:GetFullName() end)) or "?"
        mn[#mn + 1] = (i - 1) .. "=" .. tostring(sl) .. "<" .. tostring(par):match("[^/%.]+$") .. ">"
        -- so o material de fato ligado (parent): em alguns recolors o nome do slot e trocado com o do material (olho/cabelo).
        -- so os bosses com elmo de cabelo COMPLETO (Auri/Zenara: HeadEquip048/049) escondem o material do cabelo; nos outros o elmo e so um
        -- acessorio parcial (HeadEquip035-040) e esconder o material deixaria a pessoa careca (fica so a retirada dos ossos)
        local l = tostring(par):lower()
        if cabeloCompleto and l:find("hair", 1, true) and not l:find("eye", 1, true) then
            ossosFeitos[ad].mats = ossosFeitos[ad].mats or {}; table.insert(ossosFeitos[ad].mats, i - 1)
            for lod = 0, 3 do for sec = 0, 24 do
                if pcall(function() c:ShowMaterialSection(i - 1, sec, false, lod) end) then ocultas = ocultas + 1 end
            end end
        end
    end
    P.log("skin_boss: slots/materiais: " .. table.concat(mn, " | ") .. " (chamadas ShowMaterialSection: " .. ocultas .. ")")
end

-- altura: a malha do boss tem a cabeca numa altura diferente da do jogador; o elmo de cabelo segue a altura do jogador e fica baixo/pequeno.
-- Mede a altura do osso Head nos dois componentes (espaco do componente) e escala o elmo de cabelo pela razao. AJUSTE_CABELO = fator manual extra por boss.
   -- ex.: { Marcus = 1.05 }
local cabelosEscalados = {}
-- O log mostrou que a altura do osso Head e IDENTICA nos dois componentes (os dois seguem a pose do jogador), entao o desalinhamento nao e de altura:
-- o elmo de cabelo foi feito para a cabeca do jogador e a cabeca do boss (principalmente os masculinos) e maior/mais alta no espaco local da cabeca.
-- Escala o elmo de cabelo em torno da cabeca (pivo = osso Head) e/ou desloca. Valores por boss no arquivo ue4ss/Mods/PWE_cabelo_ajuste.txt
-- (uma linha por boss: "Marcus 1.12 0 0 0" = escala, dx, dy, dz em cm); o arquivo e lido a cada troca de skin, nao precisa reiniciar o jogo.
local PADRAO_CABELO = { Zoe = { 1, 0, 0, 0 }, Lily = { 1, 0, 0, 0 }, Marcus = { 1, 0, 0, 0 }, Axel = { 1, 0, 0, 0 }, Victor = { 1, 0, 0, 0 }, Saya = { 1, 0, 0, 0 }, Auri = { 1, 0, 0, 0 } }
local NOMES_CAM = { GrassBoss = "Zoe", ForestBoss = "Lily", DesertBoss = "Marcus", ElectricBoss = "Axel", SnowBoss = "Victor", SakurajimaBoss = "Saya", Sorajimaboss = "Auri" }
local function lerAjustes()
    local t = {}
    for k, v in pairs(PADRAO_CABELO) do t[k] = { v[1], v[2], v[3], v[4] } end
    local f = io.open("ue4ss/Mods/PWE_cabelo_ajuste.txt", "r")
    if not f then
        local w = io.open("ue4ss/Mods/PWE_cabelo_ajuste.txt", "w")
        if w then
            w:write("# boss escala dx dy dz   (escala e deslocamento do elmo de cabelo na Full Skin; cm; lido a cada troca de skin)\n")
            for _, n in ipairs({ "Zoe", "Lily", "Marcus", "Axel", "Victor", "Saya", "Auri" }) do w:write(n, " 1 0 0 0\n") end
            w:close()
        end
        return t
    end
    for l in f:lines() do
        local n, a, b, c, d = l:match("^(%a+)%s+(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
        if n and t[n] and a ~= "keep" then t[n] = { tonumber(a) or 1, tonumber(b) or 0, tonumber(c) or 0, tonumber(d) or 0 } end
    end
    f:close()
    return t
end
-- AUTO-AJUSTE: compara os ossos do cabelo ESTATICO da malha do boss (o desenho original, na posicao certa) com os ossos do elmo
-- de cabelo (HeadEquip*) e calcula escala/deslocamento para o elmo cair onde o cabelo estatico estava. Medido no espaco do
-- componente (nao depende do ajuste ja aplicado); media das amostras para a fisica nao balancar o resultado.
local amostras = {}
local function posOsso(c, b)
    local t = P.safe(function() return c:GetSocketTransform(FName(b), 2) end)
    local x = t ~= nil and P.safe(function() return t.Translation.X end)
    local y = t ~= nil and P.safe(function() return t.Translation.Y end)
    local z = t ~= nil and P.safe(function() return t.Translation.Z end)
    if type(x) == "number" and type(y) == "number" and type(z) == "number" and (x ~= 0 or y ~= 0 or z ~= 0) then return x, y, z end
end
local function nomesOssos(c)
    local out = {}
    local n = P.safe(function() return c:GetNumBones() end) or 0
    for i = 0, n - 1 do
        local b = P.safe(function() return c:GetBoneName(i):ToString() end)
        if b then out[#out + 1] = b end
    end
    return out
end
-- pareia os ossos de mecha do cabelo estatico (NPC_<Boss>_hairC_04) com os do elmo (HeadEquip040_hairC_04) pelo sufixo a partir de "hair"
-- e ajusta escala (minimos quadrados) + deslocamento do elmo para cair sobre o cabelo estatico
local function autoAjuste(nome, boss, cabelo)
    local ad = P.safe(function() return boss:GetAddress() end)
    local e = ad and ossosFeitos[ad]
    if not e then return nil end
    local ha = P.safe(function() return cabelo:GetAddress() end)
    local chave = nome .. "|" .. tostring(e.cam) .. "|" .. tostring(ha)
    local a = amostras[chave]
    if not a then
        local es, todosB = {}, {}
        for _, b in ipairs(nomesOssos(boss)) do todosB[b] = true; local k = b:lower():match("hair.*$"); if k and b:lower():find("hair", 1, true) then es[k] = b end end
        local pares = {}
        for _, b in ipairs(nomesOssos(cabelo)) do
            if not todosB[b] then local k = b:lower():match("hair.*$"); if k and es[k] then pares[#pares + 1] = { es[k], b } end end
        end
        a = { pares = pares, k = 0, rs = { 0, 0, 0 }, ls = { 0, 0, 0 } }
        amostras[chave] = a
        P.log(string.format("skin_boss: AUTO %s: %d pares de ossos de cabelo (estatico/elmo) ex.: %s", nome, #pares, pares[1] and (pares[1][1] .. " / " .. pares[1][2]) or "-"))
    end
    if a.k >= 12 or #a.pares < 4 then return a.res end
    local S_, H_ = {}, {}
    for _, pr in ipairs(a.pares) do
        local sx, sy, sz = posOsso(boss, pr[1])
        local hx, hy, hz = posOsso(cabelo, pr[2])
        if sx and hx then S_[#S_ + 1] = { sx, sy, sz }; H_[#H_ + 1] = { hx, hy, hz } end
    end
    local n = #S_
    if n < 4 then return a.res end
    local scx, scy, scz, hcx, hcy, hcz = 0, 0, 0, 0, 0, 0
    for i = 1, n do scx = scx + S_[i][1]; scy = scy + S_[i][2]; scz = scz + S_[i][3]; hcx = hcx + H_[i][1]; hcy = hcy + H_[i][2]; hcz = hcz + H_[i][3] end
    scx, scy, scz, hcx, hcy, hcz = scx / n, scy / n, scz / n, hcx / n, hcy / n, hcz / n
    local rr, lo = {}, {}
    local cs, ch = { scx, scy, scz }, { hcx, hcy, hcz }
    for ax = 1, 3 do
        local num, den = 0, 0
        for i = 1, n do
            local h = H_[i][ax] - ch[ax]
            num = num + h * (S_[i][ax] - cs[ax]); den = den + h * h
        end
        local r = den > 0.01 and num / den or 1
        if r < 0.85 then r = 0.85 elseif r > 1.2 then r = 1.2 end
        rr[ax] = r
    end
    a.k = a.k + 1
    for ax = 1, 3 do a.rs[ax] = a.rs[ax] + rr[ax]; a.ls[ax] = a.ls[ax] + (cs[ax] - rr[ax] * ch[ax]) end
    a.res = { r = { a.rs[1] / a.k, a.rs[2] / a.k, a.rs[3] / a.k }, l = { a.ls[1] / a.k, a.ls[2] / a.k, a.ls[3] / a.k } }
    if a.k == 12 then
        P.log(string.format("skin_boss: AUTO %s (%d pares): escala x,y,z %.3f,%.3f,%.3f | posicao relativa do elmo %.1f,%.1f,%.1f | centro estatico %.1f,%.1f,%.1f | centro elmo %.1f,%.1f,%.1f",
            nome, n, a.res.r[1], a.res.r[2], a.res.r[3], a.res.l[1], a.res.l[2], a.res.l[3], scx, scy, scz, hcx, hcy, hcz))
    end
    return a.res
end
local function autoLigado()
    local f = io.open("ue4ss/Mods/PWE_cabelo_ajuste.txt", "r")
    local on = true
    if f then for l in f:lines() do if l:match("^auto%s+off") then on = false end end; f:close() end
    return on
end
local function ajustarCabelo(boss, cabelo, cam)
    local nome
    for chave, n in pairs(NOMES_CAM) do if cam:find(chave, 1, true) then nome = n end end
    if not nome then return end
    local aj = lerAjustes()[nome]
    local r, dx, dy, dz = aj[1], aj[2], aj[3], aj[4]
    -- pivo: posicao da cabeca no espaco do componente
    local t = P.safe(function() return cabelo:GetSocketTransform(FName("Head"), 2) end)
    local hx = t ~= nil and P.safe(function() return t.Translation.X end) or 0
    local hy = t ~= nil and P.safe(function() return t.Translation.Y end) or 0
    local hz = t ~= nil and P.safe(function() return t.Translation.Z end) or 0
    local ad = P.safe(function() return cabelo:GetAddress() end)
    local rm = r
    local rv, lv = { rm, rm, rm }, { hx * (1 - rm) + dx, hy * (1 - rm) + dy, hz * (1 - rm) + dz }
    if autoLigado() then
        local au = autoAjuste(nome, boss, cabelo)
        if au then
            local h = { hx, hy, hz }
            local d = { dx, dy, dz }
            for ax = 1, 3 do
                rv[ax] = au.r[ax] * rm
                lv[ax] = rm * au.l[ax] + h[ax] * (1 - rm) + d[ax]   -- o manual age sobre o resultado do auto
            end
        end
    end
    local ok1 = pcall(function() cabelo:SetRelativeScale3D({ X = rv[1], Y = rv[2], Z = rv[3] }) end)
    local ok2 = pcall(function() cabelo:K2_SetRelativeLocation({ X = lv[1], Y = lv[2], Z = lv[3] }, false, {}, true) end)
    if (ok1 or ok2) and ad then
        cabelosEscalados[ad] = cabelo
        P.log(string.format("skin_boss: cabelo de %s: escala %.3f,%.3f,%.3f posicao %.1f,%.1f,%.1f (manual %.3f %.1f,%.1f,%.1f) (esc=%s loc=%s)", nome, rv[1], rv[2], rv[3], lv[1], lv[2], lv[3], rm, dx, dy, dz, tostring(ok1), tostring(ok2)))
    end
end

local function desenhar(c, sim)
    local ok = pcall(function() c:SetRenderInMainPass(sim) end)
    if not ok then pcall(function() c:SetVisibility(sim, false) end) end
    pcall(function() c:SetCastShadow(sim) end)
end

local function pawn()
    local ctl = P.controle()
    if not P.valid(ctl) then return nil end
    local p = P.safe(function() return ctl.Pawn end)
    if not P.valid(p) then p = P.safe(function() return ctl:GetPawn() end) end
    if P.valid(p) then return p end
    return nil
end

-- conclusao da varredura em fatias: agrupa por dono e esconde/ajusta as pecas (o corpo antigo do bloco de varredura)
local function concluirScan(grupos)
            local n = 0
            for _, g in pairs(grupos) do
                if g.boss then
                    local bc
                    for _, c in ipairs(g.bosses) do if (P.safe(function() return c:GetFName():ToString() end) or "") == "CharacterMesh0" then bc = c end end
                    bc = bc or g.bosses[1]
                    local cb = bc and caminhoMalha(bc) or ""
                    for _, o in ipairs(g.pecas) do
                        if ehCabelo(o.cam) and bc then pcall(ajustarCabelo, bc, o.c, cb) end
                    end
                end
                if g.boss and #g.bosses > 1 then   -- elmo e traje com a mesma malha de boss (Full Skin): fica so a do corpo, o resto some
                    local fica
                    for _, c in ipairs(g.bosses) do
                        if (P.safe(function() return c:GetFName():ToString() end) or "") == "CharacterMesh0" then fica = c end
                    end
                    fica = fica or g.bosses[1]
                    for _, c in ipairs(g.bosses) do
                        local ad = P.safe(function() return c:GetAddress() end)
                        if c ~= fica and ad and not ocultos[ad] then
                            desenhar(c, false); ocultos[ad] = c; n = n + 1
                            P.log("skin_boss: malha de boss duplicada escondida: " .. ((P.safe(function() return c:GetFName():ToString() end)) or "?"))
                        end
                    end
                end
                if g.boss then
                    for _, o in ipairs(g.pecas) do
                        P.log("skin_boss: scan peca: " .. ((P.safe(function() return o.c:GetFullName() end) or "?"):match("[^%.]+$") or "?") .. " | " .. o.cam .. " | vis=" .. tostring(P.safe(function() return o.c:IsVisible() end)) .. " main=" .. tostring(P.safe(function() return o.c.bRenderInMainPass end)) .. " oculto=" .. tostring(ocultos[P.safe(function() return o.c:GetAddress() end)] ~= nil))
                    end
                    for _, o in ipairs(g.pecas) do
                        local ad = P.safe(function() return o.c:GetAddress() end)
                        if ad and ocultos[ad] and ehCabelo(o.cam) then   -- o componente foi reaproveitado pelo elmo de cabelo: volta a desenhar
                            desenhar(o.c, true); ocultos[ad] = nil
                            P.log("skin_boss: elmo de cabelo voltou a aparecer: " .. o.cam)
                        end
                        if ad and not ocultos[ad] and (o.cam == "" or o.cam:find("/Character/Player/", 1, true)) and not ehCabelo(o.cam) then
                            desenhar(o.c, false); ocultos[ad] = o.c; n = n + 1
                            P.log("skin_boss: escondida: " .. ((P.safe(function() return o.c:GetFullName() end) or "?"):match("[^%.]+$") or "?") .. " | " .. o.cam)
                        end
                    end
                end
            end
            if n > 0 then P.log("skin_boss: " .. n .. " peca(s) do jogador escondida(s)") end
end
-- uma fatia (orcamento de ~10 ms por chamada do relogio); termina chamando concluirScan
function S.fatia()
    local s = S.scan
    if not s then return end
    local t0 = os.clock()
    local lista, grupos = s.lista, s.grupos
    while s.i <= #lista do
        local c = lista[s.i]; s.i = s.i + 1
        if P.valid(c) then
            local dono = P.safe(function() return c:GetOwner():GetAddress() end)
            if dono then
                local g = grupos[dono]
                if not g then g = { boss = false, pecas = {}, bosses = {} }; grupos[dono] = g end
                local cam = caminhoMalha(c)
                if cam:find("/Character/NPC/Boss/", 1, true) then g.boss = true; ajustar(c, cam); g.bosses[#g.bosses + 1] = c
                elseif not cam:find("/Mods/", 1, true) then g.pecas[#g.pecas + 1] = { c = c, cam = cam } end
            end
        end
        if (os.clock() - t0) * 1000 > 10 then return end
    end
    S.scan = nil
    pcall(concluirScan, grupos)
end

local classeSK
local remoteV2
function S.tick()
    if not remoteV2 then local ok,m=pcall(require,"reborn_look_v2_client");if ok then remoteV2=m(P) end end
    if remoteV2 then pcall(remoteV2) end
    if P.skinAsa and P.skinAsa.tickLocalOutfit and P.skinAsa.tickLocalOutfit() then
        S.scan=nil
        return
    end
    if S.scan then S.fatia() end
    if P.agora() - ult < (S.semBoss and 4.0 or 1.0) then return end      -- sem malha de boss equipada: confere a cada 4 s (1 s com a Full Skin)
    ult = P.agora()
    -- MODO DE TESTE: se existir ue4ss/Mods/PWE_teste_skin.txt com uma chave de Full Skin (ex.: PWE_SayaSilver; "None" tira), aplica e apaga o arquivo
    do
        local f = io.open("ue4ss/Mods/PWE_teste_skin.txt", "r")
        if f then
            local k = (f:read("*l") or ""):gsub("%s+", "")
            f:close(); os.remove("ue4ss/Mods/PWE_teste_skin.txt")
            if k ~= "" and P.skinAsa and P.skinAsa.escolher then P.skinAsa.escolher("fullskin", k ~= "None" and k or nil); P.log("skin_boss: teste aplicou fullskin " .. k) end
        end
    end
    S.n = (S.n or 0) + 1
    local bat = (S.n <= 3) or (S.n % 10 == 0)
    local pw = pawn()
    if not pw then if bat then P.log("skin_boss: sem pawn (tick " .. S.n .. ")") end return end
    if not P.valid(classeSK) then classeSK = P.safe(function() return StaticFindObject("/Script/Engine.SkeletalMeshComponent") end) end
    if not P.valid(classeSK) then if bat then P.log("skin_boss: classe SkeletalMeshComponent nao achada") end return end
    local function paraTabela(raw)
        if raw == nil then return nil end
        if type(raw) == "table" then return raw end
        local t = {}
        local n = P.safe(function() return #raw end)
        if not n then return nil end
        for i = 1, n do
            local x = raw[i]
            local g = P.safe(function() return x:get() end)
            local nome = g ~= nil and P.safe(function() return g:GetFullName() end)
            if nome then x = g else nome = P.safe(function() return x:GetFullName() end) end
            if S.dbg ~= true and i == 1 then S.dbg = true; P.log("skin_boss: 1o item: " .. tostring(x) .. " nome=" .. tostring(nome)) end
            if nome then t[#t + 1] = x end
        end
        return t
    end
    local lista = paraTabela(P.safe(function() return pw:K2_GetComponentsByClass(classeSK) end))
    if not lista then lista = paraTabela(P.safe(function() return pw:GetComponentsByClass(classeSK) end)) end
    if not lista or #lista == 0 then      -- plano C: todas as malhas esqueleticas do mundo cujo dono e o jogador
        local eu = P.safe(function() return pw:GetAddress() end)
        local todas = P.safe(function() return FindAllOf("SkeletalMeshComponent") end) or {}
        lista = {}
        for _, c in ipairs(todas) do
            if P.valid(c) and eu and P.safe(function() return c:GetOwner():GetAddress() end) == eu then lista[#lista + 1] = c end
        end
        if bat then P.log("skin_boss: plano C (FindAllOf) achou " .. #lista .. " de " .. #todas) end
        if #lista == 0 then       -- plano D: a malha principal do personagem e as presas a ela
            local m = P.safe(function() return pw.Mesh end)
            if P.valid(m) then
                lista[#lista + 1] = m
                local filhos = paraTabela(P.safe(function() return m:GetChildrenComponents(true) end)) or {}
                for _, f in ipairs(filhos) do if P.valid(f) then lista[#lista + 1] = f end end
                if bat then P.log("skin_boss: plano D (Mesh + filhos) achou " .. #lista) end
            end
        end
    end
    if bat then P.log("skin_boss: tick " .. S.n .. " pawn=" .. tostring((P.safe(function() return pw:GetFullName() end))) .. " comps=" .. type(lista) .. " n=" .. tostring(type(lista) == "table" and #lista or (lista and P.safe(function() return #lista end)) or "?")) end
    if type(lista) ~= "table" then return end
    do   -- une as pecas presas a malha principal (traje, cabeca, cabelo, elmo ficam como filhos dela)
        local m = P.safe(function() return pw.Mesh end)
        if m ~= nil then
            local ja = {}
            for _, c in ipairs(lista) do local ad = P.safe(function() return c:GetAddress() end); if ad then ja[ad] = true end end
            local filhos = paraTabela(P.safe(function() return m:GetChildrenComponents(true) end)) or {}
            table.insert(filhos, 1, m)
            for _, f in ipairs(filhos) do
                local ad = P.safe(function() return f:GetAddress() end)
                if ad and not ja[ad] then ja[ad] = true; lista[#lista + 1] = f end
            end
        end
    end
    local boss, outros, bossCams = false, {}, {}
    S.semBoss = true
    if bat then local v = #lista; P.log("skin_boss: validos " .. v .. " de " .. #lista .. " (tipo do 1o: " .. type(lista[1]) .. ")") end
    for _, c in ipairs(lista) do
        do
            local cam = caminhoMalha(c)
            if cam:find("/Character/NPC/Boss/", 1, true) then boss = true; bossCams[#bossCams + 1] = cam; ajustar(c, cam); pcall(esconderCabelo, c, cam)
            else outros[#outros + 1] = { c = c, cam = cam }; ajustar(c, cam) end
        end
    end
    S.semBoss = not boss
    -- diagnostico: loga a lista de pecas do personagem sempre que ela muda
    local chave = {}
    for _, o in ipairs(outros) do chave[#chave + 1] = o.cam end
    chave = (boss and "B|" or "-|") .. table.concat(bossCams, ",") .. "|" .. table.concat(chave, ";")
    if chave ~= S.ultChave then
        S.ultChave = chave
        P.log("skin_boss: personagem tem " .. (#outros + (boss and 1 or 0)) .. " malha(s); malha de boss=" .. tostring(boss))
        for _, c in ipairs(lista) do
            do
                P.log("skin_boss:   " .. (P.safe(function() return c:GetFullName() end) or "?") .. " | mesh=" .. caminhoMalha(c) .. " | visivel=" .. tostring((P.safe(function() return c:IsVisible() end))))
            end
        end
    end
    if boss and not listou then
        listou = true
        for _, o in ipairs(outros) do P.log("skin_boss: peca do personagem: " .. (P.safe(function() return o.c:GetFullName() end) or "?") .. " | " .. o.cam) end
    end
    if boss then
        -- as pecas do jogador (cabelo, cabeca, rosto...) nem sempre saem na lista do personagem: varre as malhas do mundo
        -- cujo dono e o jogador (a cada 3 s, so enquanto a malha do boss esta equipada)
        S.varre = (S.varre or 0) + 1
        -- FindAllOf("SkeletalMeshComponent") custa ~100 ms: varre so quando a lista de pecas mudou, e depois a cada 20 s (so confere)
        local mudou = (S.chaveVarrida ~= chave)
        S.chaveVarrida = chave
        if mudou then S.rescan = 16 end
        local re = false
        if (S.rescan or 0) > 0 then S.rescan = S.rescan - 1; re = (S.rescan % 2 == 0) end
        if mudou or re or S.varre % 120 == 1 then
            -- agrupa as malhas do mundo pelo dono; todo dono que tem a malha do boss E pecas de jogador (o personagem e tambem
            -- o boneco de pre-visualizacao do inventario) tem as pecas de jogador escondidas
            -- varredura em FATIAS (a lista inteira de uma vez custava 220-330 ms = engasgo): comeca aqui, continua em S.fatia()
            if not S.scan then S.scan = { lista = P.safe(function() return FindAllOf("SkeletalMeshComponent") end) or {}, i = 1, grupos = {} } end
        end
    else
        S.scan = nil
        local n = 0
        for ad, c in pairs(ocultos) do
            if P.valid(c) then desenhar(c, true); n = n + 1 end
            ocultos[ad] = nil
        end
        if n > 0 then P.log("skin_boss: " .. n .. " peca(s) do jogador voltaram a aparecer") end
        desajustarTudo()
        for ad, c in pairs(cabelosEscalados) do
            if P.valid(c) then pcall(function() c:SetRelativeScale3D({ X = 1, Y = 1, Z = 1 }) end); pcall(function() c:K2_SetRelativeLocation({ X = 0, Y = 0, Z = 0 }, false, {}, true) end) end
            cabelosEscalados[ad] = nil
        end
        for ad, e in pairs(ossosFeitos) do
            if P.valid(e.c) then for _, b in ipairs(e.ocu) do pcall(function() e.c:UnHideBoneByName(FName(b)) end) end; mostrarSecoes(e.c, e.mats) end
            ossosFeitos[ad] = nil
        end
        listou = false
        S.chaveVarrida = nil
    end
end

P.skinBossTick = S.tick
P.aoNovoMundo(function() for c in pairs(ocultos) do ocultos[c] = nil end; for c in pairs(escalados) do escalados[c] = nil end; listou = false end)
