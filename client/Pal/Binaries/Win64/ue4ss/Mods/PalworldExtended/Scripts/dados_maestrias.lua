-- Maestrias (skills passivas por uso). XP e nivel ficam no SAVE (PWE_maestrias_<mundo>.lua). Edite aqui os numeros.
--   xpPor  : XP ganho por conclusao (mineracao/arvores: por uso -> 'usosPorXp' usos = 1 XP)
--   curva  : XP TOTAL acumulado para chegar a cada nivel (15 niveis)
--   facil / dificil : bonus (%) por nivel em Muito Facil / Muito Dificil; as outras dificuldades interpolam linearmente
--           (Facil 25%, Normal 50%, Dificil 75% do caminho; "Launcher" = Normal)
local CURVA_DG = { 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 60, 70, 80, 90, 100 }
local CURVA_200 = { 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 120, 140, 160, 180, 200 }
local function curvaPassos(a, b, ate, c2)       -- custo 'a' por nivel ate o nivel 'ate'; depois 'c2' por nivel
    local t, x = {}, 0
    for i = 1, 15 do x = x + (i <= ate and a or c2); t[i] = x end
    return t
end
local function esc(t, f) local r = {}; for i, v in ipairs(t) do r[i] = math.floor(v * f + 0.5) end; return r end
-- XP das maestrias de evento (chefe de masmorra, expedicao, cerco, Gauntlet, arenas) NAO sobe mais com a dificuldade (semMultXP)
-- e as curvas foram esticadas: no maximo = 100 chefes de masmorra, 100 expedicoes, 60 cercos, 120 andares do Gauntlet,
-- 60 desafios do Last Gladiator, 80 vitorias na arena (5 XP cada)
local CURVA_LAB = { 5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120 }
return {
  ordem = { "masmorra", "expedicao", "mineracao", "arvores", "invasao", "gauntlet", "arena", "arenareal", "laboratorio", "fazenda", "rancho", "cozinha", "criacao" },
  maestrias = {
    masmorra  = { nome = "Dungeon Master",      xpPor = 5, semMultXP = true, curva = esc(CURVA_DG, 5),  facil = 20, dificil = 10, efeito = "chest loot (open world and dungeons)" },
    expedicao = { nome = "Grand Voyager",       xpPor = 5, semMultXP = true, curva = esc(CURVA_200, 2.5), facil = 40, dificil = 20, efeito = "expedition rewards" },
    mineracao = { nome = "Master Miner",        xpPor = 1, usosPorXp = 20, curva = CURVA_200, facil = 50, dificil = 25, efeito = "ore amount and mining speed" },
    arvores   = { nome = "Master Lumberjack",   xpPor = 1, usosPorXp = 20, curva = CURVA_200, facil = 50, dificil = 25, efeito = "wood amount and chopping speed" },
    invasao   = { nome = "Siege Master",        xpPor = 5, semMultXP = true, curva = esc(CURVA_200, 1.5), facil = 20, dificil = 10, efeito = "siege rewards" },
    gauntlet  = { nome = "Gauntlet Master",     xpPor = 5, semMultXP = true, curva = esc(CURVA_200, 3), facil = 20, dificil = 10, efeito = "Endless Gauntlet rewards" },
    arena     = { nome = "Last Gladiator Master", xpPor = 5, semMultXP = true, curva = esc(CURVA_200, 1.5), facil = 20, dificil = 10, efeito = "Last Gladiator rewards" },
    arenareal = { nome = "Arena Master",        xpPor = 5, semMultXP = true, curva = esc(CURVA_200, 2), facil = 20, dificil = 10, efeito = "Arena rewards" },
    laboratorio = { nome = "Lab Master",        xpPor = 1, curva = CURVA_LAB, facil = 70 / 15, dificil = 70 / 15, efeito = "research work required", reducaoMax = 70 },
    fazenda     = { nome = "Master Farmer", alto = true, xpPor = 1, curva = curvaPassos(1000, 0, 9, 2000), facil = 0, dificil = 0, qtdNivel = 1, qtdMulti = true, qtdTexto = "crop harvest yield", efeito = "crop harvest yield" },
    rancho      = { nome = "Master Rancher", alto = true, xpPor = 1, curva = curvaPassos(3000, 0, 9, 6000), facil = 0, dificil = 0, qtdNivel = 1, qtdMulti = true, qtdTexto = "ranch production yield", efeito = "ranch production yield" },
    cozinha     = { nome = "Master Chef", alto = true, xpPor = 1, semMultXP = true, custoNivel = { 1000, 3000 }, curva = {}, facil = 30, dificil = 15, qtdCada = 3, qtdTexto = "dishes per cook (1 per 3 levels)", efeito = "food effect duration" },
    criacao     = { nome = "Master Artisan", alto = true, xpPor = 1, semMultXP = true, custoNivel = { 1000, 3000 }, curva = {}, facil = 30, dificil = 15, qtdCada = 5, qtdTexto = "items per craft (x2 at lv5, x3 at lv10, x4 at lv15)", efeito = "crafting work speed" },
  },
}
