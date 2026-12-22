-- Escala do mundo (antes: Infinite World Scaling). Inimigos selvagens e humanos sobem para perto do SEU nivel.
-- Regras (valores em dados_mundo.lua -> config, escolhidos pela dificuldade "Mundo" no launcher):
--   * comum: se o nivel dele esta ABAIXO do piso (seu nivel - abaixo), sorteia um nivel entre o piso e o teto
--     (seu nivel + acima). Quem ja esta na faixa ou acima fica como esta: nunca enfraquece ninguem.
--   * chefe de mapa/masmorra: seu nivel + "chefe" (so quando a zona dele ja ficou para tras).
--   * elite (multiplicador de vida/dano >= limiarElite, ex.: chefes e guardas de torre): uma FRACAO do seu nivel.
--   * raid comum: nunca mexe. Raid ULTRA (RAID_*_2): nivel FIXO da dificuldade (100 a 150).
--   * nunca mexe em: jogador, seus pals (guilda / dono / base), invasores de base, quem esta morto ou caindo.
-- Depois de subir o nivel: vida cheia, numero do nivel na placa e os GOLPES que aquele nivel aprende (sem isso
-- um pal levado ao nivel 90 continuaria com o golpe do nivel 1).
-- Extra: escada de captura das esferas acompanha seu nivel (acima de 80), baus reaparecem mais rapido e, no
-- endgame, baus de qualquer zona sorteiam o loot das zonas finais.
-- Desempenho: NAO varre o mundo a cada 2 s. Cada personagem e avaliado quando acaba de carregar (o mesmo aviso
-- usado pela luz) e de novo quando o seu nivel muda. Uma busca geral so ao carregar o jogo.
local P = PWE
local M = P.M
if not (M and M.config) then return end
local C = M.config
local ESP = M.especies or {}
local GOLPES = M.golpes or {}
local MAX = 255

P.mundo = { escalados = 0, nivel = nil, ultimo = "" }
local W = P.mundo
local fila, naFila, todos = {}, {}, {}
P.aoTrocar(fila, naFila, todos)
local nivelP = nil
local buscaInicial = false

local function chave(a) return P.safe(function() return a:GetAddress() end) or tostring(a) end

local function enfileirar(ator, atraso)
    if P.cfg.mundo == false or not P.valid(ator) then return end
    local k = chave(ator)
    todos[k] = ator
    if naFila[k] then return end
    naFila[k] = true
    fila[#fila + 1] = { ator = ator, k = k, quando = P.agora() + (atraso or 1.0) }
end
P.ouvintesNPC[#P.ouvintesNPC + 1] = function(a) enfileirar(a, 1.0) end

-- ------------------------------------------------------------------ quem nao pode ser tocado
local function guidUsado(g)
    if g == nil then return false end
    local function n(f) return P.num(P.safe(f)) or 0 end
    return n(function() return g.A end) ~= 0 or n(function() return g.B end) ~= 0
        or n(function() return g.C end) ~= 0 or n(function() return g.D end) ~= 0
end
local function protegido(ip)
    if P.safe(function() return ip.SaveParameter.IsPlayer end) == true then return true end
    if P.num(P.safe(function() return ip:GetGroupType() end)) == 4 then return true end      -- guilda: seus pals
    if guidUsado(P.safe(function() return ip.SaveParameter.OwnerPlayerUId end)) then return true end
    if guidUsado(P.safe(function() return ip.BaseCampId end)) then return true end
    return false
end
local function mortoOuCaindo(ator, ip)
    if P.safe(function() return ip:IsDead() end) == true then return true end
    local comp = P.safe(function() return ator:GetCharacterParameterComponent() end)
    if comp then
        if P.safe(function() return comp:IsDead() end) == true then return true end
        if P.safe(function() return comp:IsDying() end) == true then return true end
    end
    local hp = P.safe(function() return ip:GetHP().Value end)
    return type(hp) == "number" and hp <= 0
end

-- invasores (raids de base, inclusive os cercos): a lista de incidentes so e buscada enquanto ha invasao
local incidentes, incT = {}, -100
P.aoTrocar(incidentes)
W.invasaoAtiva = false
pcall(RegisterHook, "/Script/Pal.PalInvaderManager:OnStartWave", function() W.invasaoAtiva = true; incT = -100 end)
pcall(RegisterHook, "/Script/Pal.PalInvaderManager:BroadcastInvaderEnd", function() W.invasaoAtiva = false end)
local function invasor(ator)
    if not (W.invasaoAtiva or (P.cerco and P.cerco.ativo)) then return false end
    if P.agora() - incT > 5 then
        incT = P.agora()
        incidentes = P.safe(function() return FindAllOf("PalInvaderIncidentBase") end) or {}
    end
    local h = P.safe(function() return ator:GetCharacterParameterComponent().IndividualHandle end)
    if not h then return false end
    for _, inc in ipairs(incidentes) do
        if P.valid(inc) and P.safe(function() return inc:IsGroupCharacter(h) end) == true then return true end
    end
    return false
end

-- ------------------------------------------------------------------ golpes do nivel
local wazaNum = nil
local falhas = {}
local function mapaGolpes()
    if wazaNum then return wazaNum end
    wazaNum = {}
    local en = P.safe(function() return StaticFindObject("/Script/Pal.EPalWazaID") end)
    if P.valid(en) then
        pcall(function()
            en:ForEachName(function(nome, valor)
                local s = P.safe(function() return nome:ToString() end) or tostring(nome)
                wazaNum[(s:gsub("^EPalWazaID::", ""))] = P.num(valor) or valor
            end)
        end)
        if next(wazaNum) == nil then
            for i = 0, 1500 do
                local s = P.safe(function() return en:GetNameByValue(i):ToString() end)
                if s and s ~= "None" and s ~= "" then wazaNum[(s:gsub("^EPalWazaID::", ""))] = i end
            end
        end
    end
    local n = 0
    for _ in pairs(wazaNum) do n = n + 1 end
    P.log("mundo: " .. n .. " golpes conhecidos")
    return wazaNum
end

local function lista(arr)
    local out = {}
    for i = 1, (P.num(P.safe(function() return #arr end)) or 0) do
        local v = P.safe(function() return arr[i] end)
        local n = P.num(v) or P.num(P.safe(function() return v:get() end))
        if n then out[#out + 1] = n end
    end
    return out
end

local function darGolpes(ip, especie, nivel)
    local semPrefixo = especie:gsub("^%u+_", "")
    local ls = GOLPES[especie] or GOLPES[semPrefixo] or GOLPES[(semPrefixo:gsub("_2$", ""))]
        or GOLPES[(semPrefixo:gsub("_2$", ""):gsub("_%a+$", ""))]
        or GOLPES[(semPrefixo:gsub("_T%d+$", ""))]
    if type(ls) ~= "table" or (falhas[especie] or 0) >= 3 then return end
    local mapa = mapaGolpes()
    local sabe = {}
    for _, g in ipairs(ls) do
        if g[2] <= nivel and mapa[g[1]] then sabe[#sabe + 1] = mapa[g[1]] end
    end
    if #sabe == 0 then return end
    local eq = P.safe(function() return ip:GetEquipWaza() end)
    if not eq then return end
    local antes = {}
    for _, w in ipairs(lista(eq)) do antes[w] = true end
    local faltam = 0
    for _, w in ipairs(sabe) do if not antes[w] then faltam = faltam + 1 end end
    if faltam == 0 then return end
    local ms = P.safe(function() return ip.SaveParameter.MasteredWaza end)
    if ms then
        local tem = {}
        for _, w in ipairs(lista(ms)) do tem[w] = true end
        for _, w in ipairs(sabe) do
            if not tem[w] then
                local n = P.num(P.safe(function() return #ms end)) or 0
                if pcall(function() ip.SaveParameter.MasteredWaza[n + 1] = w end) then tem[w] = true end
            end
        end
    end
    for _, w in ipairs(sabe) do
        if not antes[w] then pcall(function() ip:AddEquipWaza(w) end) end
    end
    local novos = 0
    for _, w in ipairs(lista(P.safe(function() return ip:GetEquipWaza() end) or eq)) do
        if not antes[w] then novos = novos + 1 end
    end
    if novos == 0 then falhas[especie] = (falhas[especie] or 0) + 1 else falhas[especie] = nil end
end

-- Pal sem golpes na tabela nasce so com o id 1 (Human_Punch), que no pal cai na acao de teste (BP_DebugMissWaza: gira, cresce,
-- bola de fogo sem dano). Da os golpes do pal e tira o id 1 da lista.
local socoVisto, nSocoLog = {}, 0
local function corrigirSoco(ator, ip, especie)
    local k = P.safe(function() return ator:GetAddress() end)
    if not k or socoVisto[k] then return end
    local eq = lista(P.safe(function() return ip:GetEquipWaza() end) or {})
    local tem = false
    for _, w in ipairs(eq) do if w == 1 then tem = true end end
    if not tem then socoVisto[k] = true return end
    local nv = P.num(P.safe(function() return ip:GetLevel() end)) or 50
    pcall(darGolpes, ip, especie, nv)
    local eq2 = lista(P.safe(function() return ip:GetEquipWaza() end) or {})
    if #eq2 > 1 then
pcall(function() ip:RemoveEquipWaza(1) end)
        local eq3 = lista(P.safe(function() return ip:GetEquipWaza() end) or {})
        for _, w in ipairs(eq3) do if w == 1 then
            -- sem RemoveEquipWaza: troca o id 1 pelo primeiro golpe novo
            local novo
            for _, x in ipairs(eq3) do if x ~= 1 then novo = x break end end
            if novo then pcall(function()
local arr = ip.SaveParameter.EquipWaza
                for i = 1, #arr do local v = arr[i]; local n = P.num(v) or P.num(v:get()); if n == 1 then arr[i] = novo end end
            end) end
            break
        end end
    end
    socoVisto[k] = true
    if nSocoLog < 25 then
        nSocoLog = nSocoLog + 1
        P.log(string.format("mundo: soco %s nivel %d golpes %d -> %d", tostring(especie), nv, #eq, #lista(P.safe(function() return ip:GetEquipWaza() end) or {})))
    end
end

-- ------------------------------------------------------------------ nivel
local function faixa(Pl)
    local abaixo, acima = C.abaixo, C.acima
    for _, r in ipairs(C.faixas or {}) do
        if Pl <= r[1] then abaixo, acima = r[2], r[3]; break end
    end
    if C.passoAcima then                                       -- teto adaptavel: passo x tier do jogador (20 em 20 niveis, ate 5)
        acima = C.passoAcima * math.min(5, math.max(1, math.ceil(Pl / 20)))
        if -abaixo > acima then abaixo = -acima end            -- o piso nunca passa do teto
    end
    return abaixo, acima
end

-- Vida que acompanha o maximo: o jogo soma as passivas (e o nivel novo) na vida MAXIMA com atraso, e a vida atual ficava parada no
-- valor antigo (o inimigo nascia com uma fracao da barra). Aqui, nos primeiros segundos, cada aumento do maximo entra tambem na
-- vida atual, na mesma quantidade (sem cura: o dano que voce ja causou continua valendo).
local vigias, nVigias, nVigiaLog = {}, 0, 0
function P.vigiarVida(ator)             -- a vigilancia vive no main.lua (vale para todo inimigo que nasce)
    if P.vigiarVidaGeral then pcall(P.vigiarVidaGeral, ator) end
end

local function escrever(ator, ip, alvo, especie, motivo)
    alvo = math.max(1, math.min(MAX, math.floor(alvo)))
    if not pcall(function() ip.SaveParameter.Level = alvo end) then return false end
pcall(function() ip:SetOverrideLevel(alvo) end)
    -- sem SetHPByRate aqui (derrubou o jogo num pal em escala): P.vigiarVida acompanha o aumento da vida maxima
    if P.vigiarVida then pcall(P.vigiarVida, ator) end
    darGolpes(ip, especie, alvo)
    W.escalados = W.escalados + 1
    W.ultimo = string.format("%s -> L%d (%s)", P.nomePal(especie), alvo, motivo)
    W.motivos = W.motivos or {}
    W.motivos[motivo] = (W.motivos[motivo] or 0) + 1
    return true
end


-- BUFF DO MUNDO: passivas invisiveis (PX_Buff_*) aplicadas no componente de passivas do inimigo: nao ocupam slot e nao vao
-- para o save, entao o Seer's Eye ve o status final mas nao a passiva. Tier = nivel do PAL / 20 (T13 = 241+).
local BUFF_PASSO, BUFF_TIERS = 20, 13
local buffado, nBuffado, nBuffLog, nRaidLog = {}, 0, 0, 0
local function aplicarBuff(ator, ip, id, especie, comHP)
    local comp = P.safe(function() return ator.PassiveSkillComponent end)
    if not P.valid(comp) then return false end
    local cp = P.safe(function() return ator:GetCharacterParameterComponent() end)
    local function atk() return P.num(P.safe(function() return cp:GetShotAttack() end)) or P.num(P.safe(function() return cp:GetShotAttack().Value end)) end
    local a0 = nBuffLog < 25 and atk() or nil
    local cheio = comHP and (P.num(P.safe(function() return cp:GetHPRate() end)) or 1) >= 0.99
local ok = pcall(function() comp:AddSkillFromSelf(ator, { FName(id) }) end)
    -- (a vida cheia agora e feita pelo vigia do main.lua, que espera o maximo subir)
    if a0 then
        nBuffLog = nBuffLog + 1
        P.log(string.format("mundo: buff %s em %s (nivel %s): add=%s ataque %s -> %s", id, tostring(especie),
            tostring(P.num(P.safe(function() return ip:GetLevel() end))), tostring(ok), tostring(a0), tostring(atk())))
    end
    return ok
end
local function marcar(ator)
    local k = P.safe(function() return ator:GetAddress() end)
    if not k or buffado[k] then return false end
    pcall(P.vigiarVida, ator)
    nBuffado = nBuffado + 1
    if nBuffado > 3000 then buffado, nBuffado = {}, 0 end
    buffado[k] = true
    return true
end
-- raids: 4 estrelas e IV 100
local function raidBuff(ator, ip, especie, ultra)
    if not marcar(ator) then return end
    local sp = ip.SaveParameter
    pcall(function() sp.Rank = 5 end)
    pcall(function() sp.Talent_HP = 100; sp.Talent_Shot = 100; sp.Talent_Defense = 100 end)
    -- golpes: as linhas RAID_ nao trazem moveset; com o nivel vindo da tabela (e nao mais da escala) ninguem os dava
    local nv = P.num(P.safe(function() return ip:GetLevel() end)) or 100
    local function nGolpes() return #(lista(P.safe(function() return ip:GetEquipWaza() end) or {})) end
    local g0 = P.safe(nGolpes)
    pcall(corrigirSoco, ator, ip, especie)
    if nRaidLog < 25 then
        nRaidLog = nRaidLog + 1
        P.log(string.format("mundo: raid %s nivel %d golpes equipados %s -> %s", tostring(especie), nv, tostring(g0), tostring(P.safe(nGolpes))))
    end
    -- o ataque/defesa da raid e o nivel da ultra vem das tabelas (launcher): o boss ja nasce pronto
end

-- a Torre forca o nivel dos pals dela (e o mundo nunca mexe neles)
function P.mundoForcarNivel(ator, nivel)
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    local especie = ip and P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
    if not (P.valid(ip) and type(especie) == "string") then return false end
    return escrever(ator, ip, nivel, especie, "torre")
end

-- patch 0027: os pals da arena (niveis fixos 80/100/.../200, IV 100 nos tres atributos, tabela do launcher) nunca entram na escala
local NIVEIS_ARENA = { [80] = true, [100] = true, [120] = true, [140] = true, [160] = true, [180] = true, [200] = true }
local nArenaLog = 0
local function palDaArena(ip, nat)
    if not NIVEIS_ARENA[nat] then return false end
    local sp = P.safe(function() return ip.SaveParameter end)
    if not sp then return false end
    local hp = P.num(P.safe(function() return sp.Talent_HP end)) or 0
    local atk = P.num(P.safe(function() return sp.Talent_Shot end)) or 0
    local def = P.num(P.safe(function() return sp.Talent_Defense end)) or 0
    local sim = hp >= 100 and atk >= 100 and def >= 100
    if nArenaLog < 8 then
        nArenaLog = nArenaLog + 1
        P.log(string.format("mundo: nivel %d com IV %d/%d/%d -> %s", nat, hp, atk, def, sim and "pal da arena (fica como esta)" or "pal comum"))
    end
    return sim
end

-- chefe DENTRO de masmorra: o interior fica bem abaixo do mundo (z < -300 m); nome do ator traz "dungeon"
local function noFundo(ator)
    local nome = P.safe(function() return ator:GetFullName() end)
    if type(nome) == "string" and nome:lower():find("dungeon", 1, true) then return true end
    local l = P.safe(function() return ator:K2_GetActorLocation() end)
    local z = l and P.num(l.Z)
    return z ~= nil and z < -30000
end
local function bonusChefe(ator)
    if (C.chefeDg or 0) > 0 and noFundo(ator) then return C.chefeDg, true end
    return C.chefe, false
end

local function avaliar0(ator, Pl)
    if not P.valid(ator) then return end
    if P.torreIgnora and P.torreIgnora(ator) then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) or protegido(ip) then return end
    if mortoOuCaindo(ator, ip) then return end
    local nat = P.num(P.safe(function() return ip:GetLevel() end))
    local especie = P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
    if invasor(ator) then                                  -- invasores: o jogo poe o nivel do grau da invasao; o cerco manda
        local lv = P.cercoNivelInvasor and type(especie) == "string" and P.cercoNivelInvasor(especie, nat, ip)
        if lv and nat ~= lv then escrever(ator, ip, lv, especie, "cerco") end
        return
    end
    if not (nat and type(especie) == "string") then return end
    if palDaArena(ip, nat) then return end
    if P.penteados and especie:find("^GYM_%a+_2$") then pcall(P.penteados.seguir, ator, especie) end   -- boss Hard: libera os penteados ao morrer
    local e = ESP[especie] or {}
    -- raids
    if especie:find("^RAID_") and especie:find("_2$") then
        if nat ~= C.raidUltra then escrever(ator, ip, C.raidUltra, especie, "raid ultra") end
        pcall(raidBuff, ator, ip, especie, true)
        if P.skinPool then pcall(P.skinPool.raid, ator, true) end
        return
    end
    if especie:find("^RAID_") then
        pcall(raidBuff, ator, ip, especie, false)
        if P.skinPool then pcall(P.skinPool.raid, ator, false) end
        return
    end
    if e.r or especie:find("RAID", 1, true) then return end
    -- torres da historia (versao comum, e os pals que lutam junto): nivel do jogo, para nao travar a historia.
    -- as versoes Hard (GYM_*_2) e o Boss Rush seguem a escala
    if (especie:find("^GYM_") or especie:find("_Tower$")) and not especie:find("_2", 1, true) then return end
    local abaixo, acima = faixa(Pl)
    local piso = math.max(1, Pl - abaixo)
    local teto = math.min(MAX, Pl + acima)
    -- alfas, lucky e predadores: SEMPRE seu nivel + "chefe", sem criterio
    local up = especie:upper()
    local lucky = P.safe(function() return ip.SaveParameter.IsRarePal end) == true
    if ((e.b and not e.t) or up:find("^BOSS_") or up:find("^PREDATOR_") or lucky) and (C.chefe or 0) > 0 then
        local bc, dg = bonusChefe(ator)
        local alvo = math.min(MAX, Pl + bc)
        if nat ~= alvo then escrever(ator, ip, alvo, especie, dg and "chefe masmorra" or "chefe") end
        return
    end
    -- elites
    local mult = math.max(e.hp or 1, e.dmg or 1)
    if mult >= (C.limiarElite or 5) and (C.elite or 1) < 1 then
        local alvo = math.floor(Pl * C.elite)
        if alvo > nat then escrever(ator, ip, alvo, especie, "elite") end
        return
    end
    -- chefes de mapa / masmorra
    if e.b and not e.t and (C.chefe or 0) > 0 then
        local bc = bonusChefe(ator)
        if nat < piso and Pl + bc > nat then escrever(ator, ip, Pl + bc, especie, "chefe") end
        return
    end
    if nat >= piso then return end
    local alvo = math.random(piso, math.max(piso, teto))
    if alvo > nat then escrever(ator, ip, alvo, especie, "faixa") end
end

-- buff por tier (pelo nivel final do pal): todo inimigo que o mundo escala, chefes e alfas inclusive; raids e eventos ficam de fora
local function buffarTier(ator)
    if not P.valid(ator) then return end
    local k = P.safe(function() return ator:GetAddress() end)
    if not k or buffado[k] then return end
    if P.torreIgnora and P.torreIgnora(ator) then return end
    local ip = P.safe(function() return ator:GetCharacterParameterComponent().IndividualParameter end)
    if not P.valid(ip) or protegido(ip) or mortoOuCaindo(ator, ip) or invasor(ator) then return end
    local nat = P.num(P.safe(function() return ip:GetLevel() end))
    local especie = P.safe(function() return ip.SaveParameter.CharacterID:ToString() end)
    if not (nat and type(especie) == "string") then return end
    if especie:find("RAID", 1, true) or (ESP[especie] or {}).r then return end
    if (especie:find("^GYM_") or especie:find("_Tower$")) and not especie:find("_2", 1, true) then return end
    if palDaArena(ip, nat) then return end
    if especie:upper():find("^BOSS_") and noFundo(ator) then return end        -- chefe de masmorra: sem buff fixo de tier
    if not marcar(ator) then return end
    local tier = math.max(1, math.min(BUFF_TIERS, math.ceil(nat / BUFF_PASSO)))
    aplicarBuff(ator, ip, "PX_Buff_T" .. tier, especie, true)
end
local function avaliar(ator, Pl)
    avaliar0(ator, Pl)
    pcall(buffarTier, ator)
    -- (sem corrigirSoco aqui: AddEquipWaza em pals de cerco derrubou o jogo; so as raids passam por ele, em raidBuff)
end

-- ------------------------------------------------------------------ captura (escada das esferas)
-- Valores do jogo base por tipo de esfera (indice do enum): a distancia de cada uma para o nivel 80 e mantida
-- em volta do SEU nivel (x "espalhar"), entao a dificuldade de captura continua a do jogo.
local ESFERAS = { 7, 14, 20, 33, 27, 38, 44, 50, 58, 64 }
local capturaAplicada = {}
local function escadaCaptura(Pl)
    if Pl <= (C.capturaAcima or 80) then return end
    for _, cls in ipairs({ "BP_PalGameSetting_C", "PalGameSetting" }) do
        if capturaAplicada[cls] ~= Pl then
            capturaAplicada[cls] = Pl
            for _, gs in ipairs(P.safe(function() return FindAllOf(cls) end) or {}) do
                local mapa = P.safe(function() return gs.CaptureSphereLevelMap end)
                if mapa then
                    for k, v in ipairs(ESFERAS) do
                        local n = math.max(1, math.min(MAX, Pl + math.floor((v - 80) * (C.espalhar or 1) + 0.5)))
                        if not pcall(function() mapa:Add(k, n) end) then pcall(function() mapa[k] = n end) end
                    end
                end
            end
            return                                            -- uma classe por vez (uma busca por batida)
        end
    end
end

-- ------------------------------------------------------------------ baus: reaparecer e loot de endgame
local ORIGENS = { "Sakurajima", "Skyisland", "SkyIsland", "Skyland", "Sakura", "Dessert", "Desert",
                  "Grass", "Forest", "Snow", "Volcano", "SmallIsland", "Viking", "Yakushima" }
local FINAIS = { "DarkIsland", "WorldTree", "Yamijima", "Yakushima", "SkyIsland", "Sakurajima" }
local tabelaLoot, libDT = nil, nil
local trocas = {}
local function linhaLoot(nome)
    if not P.valid(tabelaLoot) then tabelaLoot = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Common/DT_FieldLotteryNameDataTable.DT_FieldLotteryNameDataTable") end) end
    if not P.valid(libDT) then libDT = P.safe(function() return StaticFindObject("/Script/Engine.Default__DataTableFunctionLibrary") end) end
    if not (P.valid(tabelaLoot) and P.valid(libDT)) then return false end
    return P.safe(function() return libDT:DoesDataTableRowExist(tabelaLoot, FName(nome)) end) == true
end
local function lootFinal(nome)
    if trocas[nome] ~= nil then return trocas[nome] or nil end
    local achado = false
    if not (nome:find("DarkIsland", 1, true) or nome:find("WorldTree", 1, true) or nome:find("Yamijima", 1, true)) then
        for _, z in ipairs(ORIGENS) do
            local s = nome:find(z, 1, true)
            if s then
                local dig = nome:match("^%d+", s + #z) or ""
                local antes, depois = nome:sub(1, s - 1), nome:sub(s + #z + #dig)
                for _, f in ipairs(FINAIS) do
                    for _, c in ipairs({ antes .. f .. dig .. depois, antes .. f .. "02" .. depois, antes .. f .. "01" .. depois,
                                         antes .. f .. depois, antes .. f .. "_Treasure" .. depois, antes .. f .. depois .. "_1" }) do
                        if c ~= nome and linhaLoot(c) then achado = c; break end
                    end
                    if achado then break end
                end
                break
            end
        end
    end
    trocas[nome] = achado
    return achado or nil
end
-- spawners de bau: chegam pelo aviso de objeto novo (quando o pedaco do mapa carrega) e sao ajustados aos poucos;
-- a busca completa (FindAllOf, ~60 ms) so roda uma vez, para os que ja estavam carregados.
local BAUS = { "PalMapObjectSpawnerTreasureBox", "PalMapObjectSpawnerMultiItem" }
local bauFila, bauTodos, bauFinal, bauBusca = {}, setmetatable({}, { __mode = "v" }), nil, 0
P.aoTrocar(bauFila, bauTodos)
for _, c in ipairs(BAUS) do
    pcall(NotifyOnNewObject, "/Script/Pal." .. c, function(sp) bauFila[#bauFila + 1] = { sp = sp, quando = P.agora() + 2.0 } end)
end
-- acampamentos inimigos (BP_NPCCampSpawnerBase e filhos): voltam em 10 minutos reais (jogo: 20)
local CAMP_MIN = 10.0
local campFila, campBuscado = {}, false
P.aoTrocar(campFila)
pcall(NotifyOnNewObject, "/Game/Pal/Blueprint/Spawner/EnemyCamp/BP_NPCCampSpawnerBase.BP_NPCCampSpawnerBase_C", function(sp)
    campFila[#campFila + 1] = { sp = sp, quando = P.agora() + 2.0 }
end)
local campLog = false
local function ajustarCamp(sp)
    if not P.valid(sp) then return end
    local atual = P.num(P.safe(function() return sp.RespawnTime_RealMinutes end))
    if atual and atual > CAMP_MIN + 0.01 then
        pcall(function() sp.RespawnTime_RealMinutes = CAMP_MIN end)
        if not campLog then campLog = true; P.log(string.format("mundo: acampamento inimigo reaparece em %g min (era %g)", CAMP_MIN, atual)) end
    end
end
local function campTick()
    if not campBuscado and bauBusca >= #BAUS then
        campBuscado = true
        for _, sp in ipairs(P.safe(function() return FindAllOf("BP_NPCCampSpawnerBase_C") end) or {}) do campFila[#campFila + 1] = { sp = sp, quando = 0 } end
    end
    if #campFila == 0 then return end
    local agora, n, resto = P.agora(), 0, {}
    for _, it in ipairs(campFila) do
        if n < 25 and agora >= it.quando then n = n + 1; ajustarCamp(it.sp) else resto[#resto + 1] = it end
    end
    campFila = resto
end
-- An instance association, not nearest-spawner geography. Snapshot before lootFinal.
-- Only native single-lottery world treasure spawners; weak UObject references.
local chestProvSlots=setmetatable({}, {__mode="v"})
local chestProvMeta=setmetatable({}, {__mode="k"})
local chestProvById={}
local chestProvByAddress={}
local chestProvAtIndex={}
local chestProvNext=0
local chestProvCursor=0
P.aoTrocar(chestProvSlots,chestProvMeta,chestProvById,chestProvAtIndex,chestProvByAddress)
local function lootGuid(v)
    if not v then return end
    local ok,a,b,c,d=pcall(function()
        return P.num(v.A),P.num(v.B),P.num(v.C),P.num(v.D)
    end)
    if not ok or not(a and b and c and d) or (a==0 and b==0 and c==0 and d==0) then return end
    if a%1~=0 or b%1~=0 or c%1~=0 or d%1~=0 then return end
    return table.concat({a,b,c,d},":")
end
local function spField(sp) return P.safe(function()return sp.FieldLotteryName.Key:ToString()end) end
local function spSpawnedId(sp) return lootGuid(P.safe(function()return sp.SpawnedMapObjectInstanceId end)) end
local function clearProv(meta)
    if meta and meta.id and chestProvById[meta.id]==meta then chestProvById[meta.id]=nil end
end
local function stampProv(sp,allowNew)
    local meta=chestProvMeta[sp]
    if meta and chestProvAtIndex[meta.idx]~=meta then chestProvMeta[sp]=nil;meta=nil end
    local address=P.safe(function()return sp:GetAddress() end)
    if type(address)~="number" or address<=0 or address%1~=0 then address=nil end
    if not meta and address then
        local prevMeta=chestProvByAddress[address]
        local prev=prevMeta and chestProvSlots[prevMeta.idx]
        local sid=spSpawnedId(sp)
        -- Lua table keys use wrapper identity even when two UE handles wrap the same spawner.
        -- Require the same native address and current nonzero spawned instance GUID.
        if prevMeta and sid and sid==prevMeta.id and P.valid(prev)
            and P.safe(function()return prev:GetAddress()end)==address and spSpawnedId(prev)==sid then
            meta=prevMeta;chestProvSlots[meta.idx]=sp;chestProvMeta[sp]=meta
        end
    end
    if not meta then
        if not allowNew or P.safe(function()return sp.bLotteryByMultiTreasureBoxLotteryParameters end)~=false then return end
        local objId=P.safe(function()return sp.SpawnMapObjectId.Key:ToString()end)
            or P.safe(function()return sp.SpawnMapObjectId:ToString()end)
        if objId~="TreasureBox" and objId~="TreasureBox_RequiredLongHold" then return end
        local field=spField(sp)
        if type(field)~="string" or not field:match("^[%a][%w_]*$") or field=="None" then return end
        chestProvNext=chestProvNext%4096+1
        local removed=chestProvSlots[chestProvNext]
        local evicted=chestProvAtIndex[chestProvNext]
        if evicted and evicted.address and chestProvByAddress[evicted.address]==evicted then chestProvByAddress[evicted.address]=nil end
        clearProv(evicted)
        if removed then chestProvMeta[removed]=nil end
        chestProvSlots[chestProvNext]=sp
        meta={idx=chestProvNext,original=field,address=address}
        if address then chestProvByAddress[address]=meta end
        chestProvMeta[sp]=meta
        chestProvAtIndex[chestProvNext]=meta
    end
    local id=spSpawnedId(sp)
    if meta.id~=id then clearProv(meta);meta.id=id end
    if not id then return end
    local old=chestProvById[id]
    if old and old~=meta then
        local prev=chestProvSlots[old.idx]
        if P.valid(prev) and chestProvMeta[prev]==old and spSpawnedId(prev)==id then
            -- Two live claims for one object: never resolve either.
            old.conflict=true; meta.conflict=true; return
        end
    end
    if not meta.conflict then chestProvById[id]=meta end
end
function W.chestOriginalLottery(modelo,ator)
    local idM=P.valid(modelo) and lootGuid(P.safe(function()return modelo.ModelInstanceId end))
    local idA=P.valid(ator) and lootGuid(P.safe(function()return ator.ModelInstanceId end))
    if idM and idA and idM~=idA then return nil,nil,true end
    local id=idM or idA
    local meta=id and chestProvById[id]
    if not meta then return end -- no association; explicit nonterminal tags may still be considered
    local sp=not meta.conflict and chestProvSlots[meta.idx]
    if not P.valid(sp) or chestProvMeta[sp]~=meta or spSpawnedId(sp)~=id then return nil,nil,true end
    local current=spField(sp)
    if type(current)~="string" or not current:match("^[%a][%w_]*$") or current=="None" then return nil,nil,true end
    return meta.original,current
end
local function refreshChestProvenance()
    if chestProvNext==0 then return end
    -- Six existing tracked spawners per established queue tick; no FindAllOf.
    for _=1,6 do
        chestProvCursor=chestProvCursor%4096+1
        local sp=chestProvSlots[chestProvCursor]
        if P.valid(sp) then stampProv(sp,false) end
    end
end
local function ajustarBau(sp, final)
        if P.valid(sp) then
            pcall(stampProv,sp,true)  -- before mutating FieldLotteryName
            local alvoMin = (C.reaparecer or 0) > 0 and C.reaparecer or nil
            local nomeLoot = P.safe(function() return sp.FieldLotteryName.Key:ToString() end)
            if type(nomeLoot) == "string" and nomeLoot:find("^Oilrig") then   -- oil rigs voltam em 15 min (ou menos, se a dificuldade pedir)
                alvoMin = math.min(15, alvoMin or 15)
                if not P.oilLogado then P.oilLogado = true; P.log("mundo: bau de oil rig (" .. nomeLoot .. ") reaparece em " .. alvoMin .. " min") end
            end
            if alvoMin then
                local rm = P.num(P.safe(function() return sp.RespawnTimeMinutesObtained end))
                if rm and math.abs(rm - alvoMin) > 0.5 then pcall(function() sp.RespawnTimeMinutesObtained = alvoMin end) end
            end
            if final then
                local atual = P.safe(function() return sp.FieldLotteryName.Key:ToString() end)
                if type(atual) == "string" and atual ~= "" and atual ~= "None" then
                    local novo = lootFinal(atual)
                    if novo then pcall(function() sp.FieldLotteryName.Key = FName(novo) end) end
                end
            end
        end
end
local function baus(Pl)
    local final = Pl and Pl > (C.endgame or 999)
    if bauBusca < #BAUS then                                   -- 1a vez: os ja carregados (uma classe por minuto)
        bauBusca = bauBusca + 1
        for _, sp in ipairs(P.safe(function() return FindAllOf(BAUS[bauBusca]) end) or {}) do
            bauFila[#bauFila + 1] = { sp = sp, quando = 0 }
        end
    end
    if bauFinal ~= nil and final ~= bauFinal then               -- entrou no endgame: refaz os conhecidos
        for _, sp in pairs(bauTodos) do bauFila[#bauFila + 1] = { sp = sp, quando = 0 } end
    end
    bauFinal = final
end
local function bausFila(Pl)
    pcall(refreshChestProvenance)
    pcall(campTick)
    if #bauFila == 0 then return end
    local final = Pl and Pl > (C.endgame or 999)
    local agora, n, resto = P.agora(), 0, {}
    for _, it in ipairs(bauFila) do
        if n < 25 and agora >= it.quando then
            n = n + 1
            if P.valid(it.sp) then
                bauTodos[#bauTodos + 1] = it.sp
                ajustarBau(it.sp, final)
            end
        else
            resto[#resto + 1] = it
        end
    end
    bauFila = resto
end

-- ------------------------------------------------------------------ spawners: nivel ja na hora de nascer
-- Mudar o nivel de um pal DEPOIS que ele nasceu e caro para o jogo (recalcula status, vida, golpes) e, com pals
-- nascendo o tempo todo, dava engasgos a cada poucos segundos. Aqui o nivel e ajustado NO SPAWNER, quando ele
-- carrega: o pal ja nasce no nivel certo (com os golpes do nivel, pelo proprio jogo) e quase ninguem precisa ser
-- reescrito depois. Os spawners dos eventos (Torre, Gladiador) ficam de fora.
P.spawnersEvento = P.spawnersEvento or {}
function P.marcarSpawnerEvento(sp) P.spawnersEvento[chave(sp)] = true end
local spFila, spVistos, spOrig = {}, {}, {}
P.aoTrocar(spFila, spVistos, spOrig)
pcall(NotifyOnNewObject, "/Script/Pal.PalNPCSpawnerBase", function(sp)
    if P.cfg.mundo == false then return end
    spFila[#spFila + 1] = { sp = sp, quando = P.agora() + 2.0 }
end)
local function idEntrada(e)
    local id = P.safe(function() return e.PalId.Key:ToString() end)
    if not id or id == "None" or id == "" then id = P.safe(function() return e.NPCID.Key:ToString() end) end
    return id
end
local function ajustarSpawner(sp, Pl)
    local k = chave(sp)
    if P.spawnersEvento[k] then return 0 end
    local orig = spOrig[k]
    local novo = orig == nil
    if novo then orig = {}; spOrig[k] = orig end
    local abaixo, acima = faixa(Pl)
    local piso, teto = math.max(1, Pl - abaixo), math.min(MAX, Pl + acima)
    local n, idx = 0, 0
    for _, campo in ipairs({ "SpawnGroupList", "RandomizeSpawnerGroupInfos" }) do
        pcall(function()
            local lista = sp[campo]
            for i = 1, (P.num(P.safe(function() return #lista end)) or 0) do
                local pal = lista[i].PalList
                for j = 1, (P.num(P.safe(function() return #pal end)) or 0) do
                    local e = pal[j]
                    idx = idx + 1
                    local o = orig[idx]
                    if novo or not o then
                        o = { P.num(P.safe(function() return e.Level end)) or 1, P.num(P.safe(function() return e.Level_Max end)) or 1 }
                        orig[idx] = o
                    end
                    local id = idEntrada(e)
                    local es = id and ESP[id] or {}
                    local lv, lvMax = o[1], math.max(o[1], o[2])
                    if id and not id:find("RAID", 1, true) and not es.r then
                        local mult = math.max(es.hp or 1, es.dmg or 1)
                        if mult >= (C.limiarElite or 5) and (C.elite or 1) < 1 then
                            local alvo = math.floor(Pl * C.elite)
                            if alvo > lvMax then lv, lvMax = alvo, alvo end
                        elseif es.b and not es.t and (C.chefe or 0) > 0 then
                            if lvMax < piso then lv, lvMax = Pl + C.chefe, Pl + C.chefe end
                        elseif lvMax < piso then
                            lv, lvMax = piso, math.max(piso, teto)
                        end
                    end
                    lv, lvMax = math.min(MAX, lv), math.min(MAX, lvMax)
                    pcall(function() e.Level = lv end)
                    pcall(function() e.Level_Max = lvMax end)
                    n = n + 1
                end
            end
        end)
    end
    spVistos[k] = sp
    return n
end
local spAjustados = 0
local function spTick(Pl)
    local feitos = 0
    local agora = P.agora()
    while #spFila > 0 and feitos < 8 do
        local it = spFila[1]
        if agora < it.quando then break end
        table.remove(spFila, 1)
        if P.valid(it.sp) then
            ajustarSpawner(it.sp, Pl)
            feitos = feitos + 1
            spAjustados = spAjustados + 1
        end
    end
end
-- o seu nivel mudou: reaplica nos spawners ja vistos (a partir dos niveis originais), poucos por batida
local spRefazer = nil
local function spReaplicar()
    spRefazer = {}
    for k, sp in pairs(spVistos) do
        if P.valid(sp) then spRefazer[#spRefazer + 1] = sp else spVistos[k] = nil; spOrig[k] = nil end
    end
end

P.aoNovoMundo(function()                                     -- mundo novo: busca inicial, nivel e captura recomecam do zero
    buscaInicial, nivelP, spRefazer = false, nil, nil
    W.nivel = nil
    for k in pairs(capturaAplicada) do capturaAplicada[k] = nil end
end)

-- ------------------------------------------------------------------ batida (4 por segundo)
function P.mundoTick(b)
    if P.cfg.mundo == false then return end
    if not buscaInicial and b % 20 == 0 then                 -- uma vez, quando o jogador ja existe no mundo
        if not P.jogadorIP() then return end
        buscaInicial = true
        local n = 0
        for _, a in ipairs(P.safe(function() return FindAllOf("PalCharacter") end) or {}) do
            n = n + 1
            if n > 600 then break end
            P.npcNovo(a)
        end
        P.log("mundo: " .. n .. " personagens ja carregados entraram na fila")
        return
    end
    if b % 8 == 0 then                                        -- a cada 2 s: nivel do jogador
        local Pl = P.nivelJogador()
        if Pl and Pl ~= nivelP then
            local antes = nivelP
            nivelP, W.nivel = Pl, Pl
            if antes then                                     -- subiu: reavalia quem ja esta carregado
                for k, a in pairs(todos) do
                    if P.valid(a) then enfileirar(a, 0) else todos[k] = nil end
                end
                spReaplicar()
            end
        end
        if nivelP then escadaCaptura(nivelP) end
        return
    end
    if b % 240 == 5 and nivelP then baus(nivelP); return end  -- baus: uma classe a cada 60 s (FindAllOf e caro)
    if nivelP then
        bausFila(nivelP)
        spTick(nivelP)
        if spRefazer then
            for _ = 1, 2 do                                    -- 2 por batida (8 de uma vez engasgava)
                local sp = table.remove(spRefazer)
                if not sp then spRefazer = nil; break end
                if P.valid(sp) then ajustarSpawner(sp, nivelP) end
            end
        end
        if b % 240 == 100 then
            local mt = {}
            for k, v in pairs(W.motivos or {}) do mt[#mt + 1] = k .. "=" .. v end
            if P.DEBUG then P.log(string.format("mundo (60 s): %d spawners ajustados, %d pals reescritos (%s), %d avaliados, fila %d",
                spAjustados, W.escalados - (W.escAntes or 0), table.concat(mt, " "), W.avaliados or 0, #fila)) end
            W.motivos = {}
            spAjustados, W.escAntes, W.avaliados = 0, W.escalados, 0
        end
    end
    if not nivelP or #fila == 0 then return end
    local agora, feitos, atual = P.agora(), 0, fila
    fila = {}
    for _, it in ipairs(atual) do
        if feitos < 1 and agora >= it.quando then              -- 1 por batida (cada um custa alguns ms)
            feitos = feitos + 1
            naFila[it.k] = nil
            W.avaliados = (W.avaliados or 0) + 1
            local ok, e = pcall(avaliar, it.ator, nivelP)
            if not ok then P.log("mundo: " .. tostring(e)) end
        else
            fila[#fila + 1] = it
        end
    end
end

P.log(string.format("mundo: inimigos de %+d a %+d do seu nivel, chefes +%d, elites x%.2f, raid ultra L%d, captura x%.2f, baus %s min, endgame >%d",
    -C.abaixo, C.acima, C.chefe, C.elite or 1, C.raidUltra, C.espalhar or 1, tostring(C.reaparecer), C.endgame or 0))
