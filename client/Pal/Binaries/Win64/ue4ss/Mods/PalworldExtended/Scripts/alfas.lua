-- Alfas (chefes de campo, BOSS_*) por dificuldade:
--   passiva fixa no slot 1 (o resto continua sorteado pelo jogo) e vale na luta: Normal Legend, Dificil God Blessing,
--   Muito Dificil Divine. Muito Facil e Facil: so as sorteadas.
--   captura so com a vida abaixo do limite (Facil 80%, Normal 50%, Dificil e Muito Dificil 30%); Muito Facil sem limite.
--   Acima do limite o alfa fica "incapturavel" (SetUncapturable do proprio jogo); abaixo, vale a taxa normal.
local P = PWE
local okD, D = pcall(require, "dados_alfas")
if not okD or type(D) ~= "table" then D = {} end
local TAB = D.tabela or {
    muito_facil   = { passiva = nil,           vida = nil },
    facil         = { passiva = nil,           vida = 0.8 },
    normal        = { passiva = "Legend",      vida = 0.5 },
    dificil       = { passiva = "God Blessing", vida = 0.3 },
    muito_dificil = { passiva = "PX_Divine_1", vida = 0.3 },
}
local TABD = D.tabelaMasmorra or TAB                       -- chefes de MASMORRA (dentro da masmorra): tabela propria
local function regra(masmorra)
    local nv = P.dif and P.dif.atual
    if not TAB[nv] then nv = D.nivel or "normal" end
    local T = masmorra and TABD or TAB
    return T[nv] or T.normal, nv
end
-- chefe de masmorra: ver emMasmorra. Chefes de campo e minimasmorras so-com-alfa continuam na tabela normal.
local nDg = 0
local function emMasmorra(ator, id)
    local nome = P.safe(function() return ator:GetFullName() end) or ""
    local l = P.safe(function() return ator:K2_GetActorLocation() end)
    local x, y, z = l and P.num(l.X), l and P.num(l.Y), l and P.num(l.Z)
    local porNome = tostring(nome):lower():find("dungeon", 1, true) ~= nil
    -- alfa de campo (e de minimasmorra so-com-alfa) nasce junto de um ponto de alfa do mapa; o chefe de masmorra nasce na
    -- sala da masmorra, longe de qualquer ponto de alfa
    local semPonto = false
    if x and y and P.mapa and P.mapa.alfaPerto then
        local ok, perto = pcall(P.mapa.alfaPerto, x, y)
        semPonto = ok and perto == false
    end
    -- o interior da masmorra fica bem abaixo do mundo (z de -430 a -710 m nos testes); alfas de campo ficam perto de 0
    local fundo = z ~= nil and z < -30000
    if nDg < 400 then
        nDg = nDg + 1
        P.log(string.format("alfas: %s masmorra=%s (nome=%s sem_ponto_de_alfa=%s fundo=%s) em %s,%s,%s | %s", id, tostring(porNome or fundo),
            tostring(porNome), tostring(semPonto), tostring(fundo), tostring(x and math.floor(x / 100)), tostring(y and math.floor(y / 100)),
            tostring(z and math.floor(z / 100)), tostring(nome):sub(1, 110)))
    end
    return porNome or fundo
end

local fila, feitos, vivos = {}, {}, {}
local chefesDg, chefesSeguidos, proxChefe = {}, {}, 0
P.aoTrocar(fila, feitos, vivos, chefesSeguidos)
local nLog = 0

-- Captura de alfa de campo. O gancho de captura do jogo nao dispara, entao cada alfa selvagem de campo e acompanhado de 2 em 2 s:
-- capturado = o proprio alfa deixa de ser selvagem (vira pal seu) ou some VIVO ao seu lado (confirmado 6 s depois, para nao contar
-- uma tentativa que falhou). Morte nao entra aqui (ganchos de morte e flags do jogo). O livro-razao do World Conquerer guarda um
-- unico registro por ponto de alfa: matar e capturar o mesmo alfa nunca da o ponto duas vezes.
local rastroCampo, rastreados, mortos, proxRastro, nRastroLog, limpaMortos = {}, {}, {}, 0, 0, 0
P.aoTrocar(rastreados, mortos)
P.ouvintesCapturaAlfa = P.ouvintesCapturaAlfa or {}
function P.alfaMorreu(addr) if addr then mortos[addr] = P.agora() end end
local function rastrearCampo(ator, ip, id, k)
    if rastreados[k] then return end
    rastreados[k] = true
    local x, y
    local l = P.safe(function() return ator:K2_GetActorLocation() end)
    if l then x, y = P.num(l.X), P.num(l.Y) end
    for _, c in ipairs(rastroCampo) do                          -- o mesmo alfa voltou (tentativa de captura que falhou): cancela a confirmacao
        if c.pend and c.id == id and c.x and x and (c.x - x) ^ 2 + (c.y - y) ^ 2 < 5000 ^ 2 then c.pend = nil; c.cancelado = true end
    end
    if #rastroCampo < 60 then
        rastroCampo[#rastroCampo + 1] = { ator = ator, ip = ip, id = id, k = k, gen = P.geracao, taxa = 1, dist = 1e9, x = x, y = y }
    end
end
local function alfaCapturado(c, motivo)
    P.log(string.format("alfas: alfa capturado %s (%s) perto de %d,%d", c.id, motivo, math.floor((c.x or 0) / 100), math.floor((c.y or 0) / 100)))
    if P.mapa and P.mapa.alfaCapturado and c.x then pcall(P.mapa.alfaCapturado, c.id, c.x, c.y) end
    for _, f in ipairs(P.ouvintesCapturaAlfa) do pcall(f, c.id, c.x, c.y) end
end

local function guidUsado(g)
    if g == nil then return false end
    local function n(f) return P.num(P.safe(f)) or 0 end
    return n(function() return g.A end) ~= 0 or n(function() return g.B end) ~= 0
        or n(function() return g.C end) ~= 0 or n(function() return g.D end) ~= 0
end
local function selvagem(ip)
    if P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return false end
    if P.num(P.safe(function() return ip:GetGroupType() end)) == 4 then return false end
    if guidUsado(P.safe(function() return ip.SaveParameter.OwnerPlayerUId end)) then return false end
    if guidUsado(P.safe(function() return ip.BaseCampId end)) then return false end
    return true
end
P.selvagemPal = selvagem
local function maxHP(ip, ator)
    local comp = ator and P.safe(function() return ator:GetCharacterParameterComponent() end)
    local v = comp and P.num(P.safe(function() return comp:GetMaxHP().Value end))
    if not v or v == 0 then v = P.num(P.safe(function() return ip:GetMaxHP() end)) end
    if not v or v == 0 then v = P.num(P.safe(function() return ip:GetMaxHP().Value end)) end
    return v or 0
end
local function contem(ip, id)
    for _, ps in ipairs(P.passivasDe(ip)) do if ps.id == id then return true end end
    return false
end

local nFeitos = 0
local aplicar
local nErrAp = 0
local function runAplicar(it)
    local ok, e = pcall(aplicar, it)
    if not ok and nErrAp < 8 then nErrAp = nErrAp + 1; P.log('alfas: ERRO em aplicar: ' .. tostring(e)) end
end
P.ouvintesNPC[#P.ouvintesNPC + 1] = function(ator)
    nFeitos = nFeitos + 1
    if nFeitos > 3000 then feitos, nFeitos = {}, 0 end          -- enderecos sao reaproveitados: limpa de vez em quando
    -- filtro barato na hora: so alfas entram (antes todo NPC entrava na fila e o alfa esperava a vez)
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    local id = ip and P.safe(function() return ip:GetCharacterID():ToString() end)
    if type(id) ~= "string" then return end
    if not (id:upper():find("^BOSS_") or id:upper():find("^PREDATOR_")) then
        if P.brilhanteVisto and selvagem(ip) then
            local k = P.safe(function() return ator:GetAddress() end)
            if k then pcall(P.brilhanteVisto, ator, ip, k) end
        end
        return
    end
    local it = { ator = ator, quando = 0, t = 1 }
    runAplicar(it)                                               -- aplica ja; se as passivas ainda nao chegaram, re-tenta logo
end

aplicar = function(it)
    local ator = it.ator
    if not P.valid(ator) then return end
    local k = P.safe(function() return ator:GetAddress() end)
    if not k or feitos[k] then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) then return end
    local id = P.safe(function() return ip:GetCharacterID():ToString() end)
    if type(id) ~= "string" then feitos[k] = true; return end
    if P.brilhanteVisto and selvagem(ip) then pcall(P.brilhanteVisto, ator, ip, k) end
    local pred = id:upper():find("^PREDATOR_") ~= nil               -- predador: God Blessing fixo em qualquer dificuldade
    if not pred and not id:upper():find("^BOSS_") then feitos[k] = true; return end
    if not selvagem(ip) then feitos[k] = true; return end
    if P.vigiarVida then pcall(P.vigiarVida, ator) end
    pcall(function() local sp = ip.SaveParameter; sp.Rank = 5; sp.Talent_HP = 100; sp.Talent_Shot = 100; sp.Talent_Defense = 100 end)   -- alfas e predadores: 4 estrelas, IV 100
    if P.mapa and P.mapa.chefeVisto and not it.visto and not pred then             -- mini-mapa: especie real deste ponto
        it.visto = true
        local l = P.safe(function() return ator:K2_GetActorLocation() end)
        if l then pcall(P.mapa.chefeVisto, id, P.num(l.X) or 0, P.num(l.Y) or 0) end
    end
    local r, nv, ehDg
    if pred then r, nv = { passiva = "God Blessing", vida = nil }, "predador"
    else
        local dg = emMasmorra(ator, id)
        ehDg = dg and true or false
        r, nv = regra(dg)
        if not dg then rastrearCampo(ator, ip, id, k) end
        if dg and not chefesSeguidos[k] then          -- chefe de masmorra: seguido para detectar captura (Dungeon Master)
            chefesSeguidos[k] = true
            chefesDg[#chefesDg + 1] = { ator = ator, ip = ip, gen = P.geracao, taxa = 1, dist = 1e9 }
        end
    end
    -- passiva fixa (alfa Muito Dificil: uma Divine sorteada entre todas as linhas, x1; mantem a que ja tiver)
    if r.passiva == "PX_Divine_1" and not pred then
        local dv = P.D and P.D.divinas
        if dv and #dv > 1 then
            local ja
            for _, ps in ipairs(P.passivasDe(ip)) do for _, d in ipairs(dv) do if ps.id == d then ja = d end end end
            r = { passiva = ja or dv[math.random(#dv)], vida = r.vida }
        end
    end
    -- chefe de masmorra ou predador com God Blessing: pode vir qualquer passiva God (God Blessing ou "God of ..."), x1; mantem a que ja tiver
    if (ehDg or pred) and r.passiva == "God Blessing" then
        if not P.listaGods then
            P.listaGods = { "God Blessing" }
            for id2 in pairs((P.D and P.D.rank) or {}) do
                if id2:find("^PX_God_") and not id2:find("_G%d$") then P.listaGods[#P.listaGods + 1] = id2 end
            end
            table.sort(P.listaGods)
        end
        local ja
        for _, ps in ipairs(P.passivasDe(ip)) do for _, g in ipairs(P.listaGods) do if ps.id == g then ja = g end end end
        r = { passiva = ja or P.listaGods[math.random(#P.listaGods)], vida = r.vida }
    end
    if r.passiva then
        local passivas = P.passivasDe(ip)
        if #passivas == 0 and it.t < 15 then                      -- as passivas podem chegar depois
            fila[#fila + 1] = { ator = ator, quando = P.agora() + 0.2, t = it.t + 1 }
            return
        end
        local tem = false
        for _, ps in ipairs(passivas) do if ps.id == r.passiva then tem = true end end
        if not tem then
            local hp0 = maxHP(ip, ator)
            local compP = P.safe(function() return ator:GetCharacterParameterComponent() end)
            local cheio = (P.num(compP and P.safe(function() return compP:GetHPRate() end)) or 1) >= 0.99
                or (it.t or 1) <= 15                          -- nos primeiros 3 s depois de nascer nao ha dano: a barra sempre termina cheia
            local trocar = (#passivas >= 4) and passivas[1].id or "None"
local ok1 = pcall(function() ip:AddPassiveSkill(FName(r.passiva), FName(trocar)) end)
            local tem1 = contem(ip, r.passiva)
            local ok2 = "-"
            if not tem1 then                                       -- reserva: escreve direto na lista
                ok2 = tostring(pcall(function()
                    local lista = ip.SaveParameter.PassiveSkillList
                    local n = P.num(#lista) or 0
                    if n < 4 then lista[n + 1] = FName(r.passiva) else lista[1] = FName(r.passiva) end
                end))
            end
            local tem2 = contem(ip, r.passiva)
            local hp1 = maxHP(ip, ator)
            local ok3 = "-"
            if hp1 <= hp0 then                                     -- efeito ainda nao aplicado na luta: componente de passivas
                local comp = P.safe(function() return ator.PassiveSkillComponent end)
                if P.valid(comp) then
ok3 = tostring(pcall(function() comp:AddSkillFromSelf(ator, { FName(r.passiva) }) end))
                end
            end
            local hp2 = maxHP(ip, ator)
            if cheio then pcall(function() ip:FullRecoveryHP() end) end   -- nasce com a vida nova cheia
            if nLog < 40 then
                nLog = nLog + 1
                P.log(string.format("alfas: %s (%s) +%s [troca %s] add=%s lista=%s/%s direto=%s comp=%s; vida max %s -> %s -> %s",
                    id, nv, r.passiva, trocar, tostring(ok1), tostring(tem1), tostring(tem2), ok2, ok3,
                    tostring(hp0), tostring(hp1), tostring(hp2)))
            end
        end
    end
    if P.luzReavaliar then pcall(P.luzReavaliar, ator) end   -- a luz das passivas considera a passiva fixa do alfa
    feitos[k] = true
    -- limite de vida para capturar
    if r.vida then
        local orig = P.safe(function() return ip:IsUncapturable() end) == true
        if not orig then vivos[#vivos + 1] = { ator = ator, ip = ip, limite = r.vida, travado = nil } end
    end
end

local proximo = 0
function P.alfasTick()
    local agora = P.agora()
    local n = 0
    while #fila > 0 and n < 20 do
        local it = fila[1]
        if agora < it.quando then break end
        table.remove(fila, 1)
        runAplicar(it)
        n = n + 1
    end
    if #chefesDg > 0 and agora >= proxChefe then       -- captura de chefe de masmorra (a morte vem pelo gancho OnDeadBoss)
        proxChefe = agora + 2
        local resto, pos = {}, nil
        for _, c in ipairs(chefesDg) do
            if c.gen == P.geracao then
                if P.valid(c.ator) then
                    local comp = P.safe(function() return c.ator:GetCharacterParameterComponent() end)
                    c.taxa = (comp and P.num(P.safe(function() return comp:GetHPRate() end))) or c.taxa
                    pos = pos or P.safe(function() return P.controle().Pawn:K2_GetActorLocation() end)
                    local l = P.safe(function() return c.ator:K2_GetActorLocation() end)
                    if pos and l then
                        local dx, dy = (P.num(pos.X) or 0) - (P.num(l.X) or 0), (P.num(pos.Y) or 0) - (P.num(l.Y) or 0)
                        c.dist = math.sqrt(dx * dx + dy * dy)
                    end
                    if P.valid(c.ip) and not selvagem(c.ip) then
                        if P.chefeMasmorraXP then P.chefeMasmorraXP("chefe da masmorra capturado") end
                    else
                        resto[#resto + 1] = c
                    end
                elseif c.taxa > 0.001 and c.dist < 9000 then          -- sumiu vivo e perto do jogador: foi capturado...
                    -- ...mas tambem some quando voce morre ou sai: so conta se voce continua vivo DENTRO da masmorra
                    local ipJ, eu = P.jogadorIP()
                    local vivoJ = ipJ ~= nil and P.valid(eu) and P.safe(function() return ipJ:IsDead() end) ~= true
                    local z = vivoJ and P.num(P.safe(function() return eu:K2_GetActorLocation().Z end))
                    if z and z < -30000 then                      -- Z em cm: interior da masmorra ~ -43000..-71000
                        if P.chefeMasmorraXP then P.chefeMasmorraXP("chefe da masmorra capturado") end
                    else
                        P.log(string.format("alfas: chefe de masmorra sumiu vivo sem captura (voce %s, z=%s): sem XP", vivoJ and "vivo" or "morto/fora", tostring(z)))
                    end
                end
            end
        end
        chefesDg = resto
    end
    if #rastroCampo > 0 and agora >= proxRastro then
        proxRastro = agora + 2
        local resto, jog, jogLido = {}, nil, false
        local function jogador()                                -- posicao do jogador (uma leitura por rodada) e se esta vivo
            if not jogLido then
                jogLido = true
                local ipJ, eu = P.jogadorIP()
                if ipJ ~= nil and P.valid(eu) then
                    local l = P.safe(function() return eu:K2_GetActorLocation() end)
                    if l then jog = { x = P.num(l.X) or 0, y = P.num(l.Y) or 0, z = P.num(l.Z) or 0, vivo = P.safe(function() return ipJ:IsDead() end) ~= true } end
                end
            end
            return jog
        end
        local function longe(c)                                  -- distancia (cm) do jogador ate a ultima posicao do alfa
            local j = jogador()
            if not (j and c.x) then return 1e9 end
            local dx, dy, dz = j.x - c.x, j.y - c.y, j.z - (c.z or j.z)
            return math.sqrt(dx * dx + dy * dy + dz * dz)
        end
        for _, c in ipairs(rastroCampo) do
            local mt = mortos[c.k]
            if c.gen ~= P.geracao or c.cancelado or (mt and agora - mt < 60) then
                -- mundo trocou, voltou a aparecer ou morreu (a morte ja conta pelo proprio gancho): fora
            elseif c.pend then
                if agora >= c.pend then alfaCapturado(c, "sumiu vivo ao seu lado") else resto[#resto + 1] = c end
            elseif P.valid(c.ator) and P.valid(c.ip) then
                local comp = P.safe(function() return c.ator:GetCharacterParameterComponent() end)
                local taxa = comp and P.num(P.safe(function() return comp:GetHPRate() end))
                if taxa then c.taxa = taxa end
                local l = P.safe(function() return c.ator:K2_GetActorLocation() end)
                if l then c.x, c.y, c.z = P.num(l.X) or c.x, P.num(l.Y) or c.y, P.num(l.Z) or c.z end
                if c.taxa <= 0.001 then
                    -- morto: conta como morte
                elseif not selvagem(c.ip) then
                    alfaCapturado(c, "virou pal seu")
                else
                    c.dist = longe(c)
                    resto[#resto + 1] = c
                end
            elseif c.taxa > 0.001 and c.x and c.dist < 9000 then                  -- sumiu vivo e perto de voce
                local j = jogador()
                if j and j.vivo and longe(c) < 12000 then
                    c.pend = agora + 6
                    resto[#resto + 1] = c
                elseif nRastroLog < 20 then
                    nRastroLog = nRastroLog + 1
                    P.log(string.format("alfas: alfa %s sumiu vivo sem captura (voce %s, a %d m)", c.id, (j and j.vivo) and "vivo" or "morto/indisponivel", math.floor(longe(c) / 100)))
                end
            end
        end
        rastroCampo = resto
        if agora - limpaMortos > 120 then
            limpaMortos = agora
            for k, t in pairs(mortos) do if agora - t > 120 then mortos[k] = nil end end
        end
    end
    if agora < proximo or #vivos == 0 then return end
    proximo = agora + 0.5
    local conferir = agora >= (P.alfasConf or 0)
    if conferir then P.alfasConf = agora + 5 end
    local resto = {}
    for _, a in ipairs(vivos) do
        local ip = a.ip
        if P.valid(a.ator) and P.valid(ip) and (not conferir or selvagem(ip)) then   -- dono/captura: so a cada 5 s
            a.comp = P.valid(a.comp) and a.comp or P.safe(function() return a.ator:GetCharacterParameterComponent() end)
            local comp = a.comp
            local taxa = comp and P.num(P.safe(function() return comp:GetHPRate() end))
            if not taxa then
                local hp = P.num(P.safe(function() return ip:GetHP().Value end)) or 0
                local mx = maxHP(ip)
                taxa = mx > 0 and hp / mx or 1
            end
            local travar = taxa > a.limite
            if travar ~= a.travado then
pcall(function() ip:SetUncapturable(travar) end)
                a.travado = travar
            end
            resto[#resto + 1] = a
        end
    end
    vivos = resto
end

-- linha para o menu
function P.alfasInfo()
    local r, nv = regra()
    local pas = r.passiva and P.nomeDe and P.nomeDe(r.passiva) or r.passiva or P.T("random only")
    local vida = r.vida and P.TF("below %d%% HP", math.floor(r.vida * 100 + 0.5)) or P.T("any HP")
    return P.TF("Alpha bosses (%s): fixed passive %s; capture %s", P.difNome and P.difNome(nv) or nv, pas, vida)
end
