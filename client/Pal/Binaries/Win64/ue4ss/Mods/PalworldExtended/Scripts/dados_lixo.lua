-- Palworld Extended: loot das pilhas de lixo (Junkyard / Junk) por nivel do jogador.
-- Mesmos 13 tiers dos baus do mundo (dados_baus.lua / DB.limites): cada pilha aberta da:
--   1) ouro garantido (T.ouro)   2) Dog Coin garantido (T.dog)
--   3) um item sorteado de T.itens (municao/esferas com peso alto, chave/nascica/material com peso baixo)
--   4) se a pilha tiver 4 slots, mais um item de T.itens
-- Valores de ouro = metade do ouro de um bau do mundo do mesmo tier; Dog Coin = metade do bau (min. 12).
return {
  tiers = {
    -- T1 (nivel 1-20): campos iniciais
    { ouro = { 250, 750 }, dog = { 12, 12 },
      itens = {
        { "Arrow", 8, 16, 30 }, { "HandgunBullet", 8, 16, 25 }, { "PalSphere", 3, 5, 25 }, { "PalSphere_Mega", 2, 4, 12 },
        { "TreasureBoxKey01", 1, 1, 4 }, { "FishingBait_1", 2, 4, 6 }, { "Cloth", 2, 4, 8 },
      } },
    -- T2 (21-40)
    { ouro = { 1250, 2500 }, dog = { 38, 38 },
      itens = {
        { "HandgunBullet", 10, 20, 25 }, { "RoughBullet", 10, 20, 25 }, { "PalSphere_Mega", 3, 5, 25 }, { "PalSphere_Giga", 2, 3, 12 },
        { "TreasureBoxKey01", 1, 1, 5 }, { "FishingBait_1", 2, 4, 6 }, { "Leather", 2, 4, 8 },
      } },
    -- T3 (41-60)
    { ouro = { 3750, 5000 }, dog = { 62, 62 },
      itens = {
        { "RoughBullet", 10, 20, 25 }, { "AssaultRifleBullet", 10, 20, 22 }, { "PalSphere_Giga", 2, 3, 25 }, { "PalSphere_Tera", 2, 3, 12 },
        { "TreasureBoxKey02", 1, 1, 6 }, { "FishingBait_2", 2, 4, 6 }, { "Cloth", 3, 6, 8 },
      } },
    -- T4 (61-80)
    { ouro = { 7500, 10000 }, dog = { 100, 100 },
      itens = {
        { "AssaultRifleBullet", 10, 20, 25 }, { "ShotgunBullet", 10, 20, 20 }, { "PalSphere_Tera", 2, 3, 25 }, { "PalSphere_Master", 2, 3, 12 },
        { "FragGrenade", 1, 2, 8 }, { "TreasureBoxKey02", 1, 1, 6 }, { "Cement", 4, 8, 10 }, { "FishingBait_2", 2, 4, 5 },
      } },
    -- T5 (81-100)
    { ouro = { 14000, 20000 }, dog = { 150, 150 },
      itens = {
        { "AssaultRifleBullet", 12, 24, 25 }, { "ShotgunBullet", 12, 24, 20 }, { "PalSphere_Master", 2, 3, 25 }, { "PalSphere_Legend", 1, 3, 12 },
        { "FragGrenade", 1, 2, 8 }, { "FragGrenade_Super", 1, 2, 5 }, { "TreasureBoxKey02", 1, 1, 6 }, { "Cement", 4, 8, 10 },
      } },
    -- T6 (101-120)
    { ouro = { 25000, 25000 }, dog = { 250, 250 },
      itens = {
        { "ShotgunBullet", 12, 24, 25 }, { "AssaultRifleBullet", 12, 24, 22 }, { "PalSphere_Legend", 2, 3, 25 }, { "PalSphere_Ultimate", 1, 3, 12 },
        { "FragGrenade_Super", 1, 2, 8 }, { "TreasureBoxKey03", 1, 1, 6 }, { "ElectronicCircuit", 1, 3, 8 }, { "Cement", 4, 8, 8 },
      } },
    -- T7 (121-140)
    { ouro = { 30000, 30000 }, dog = { 300, 300 },
      itens = {
        { "ShotgunBullet", 14, 28, 22 }, { "GatlingBullet", 12, 24, 22 }, { "PalSphere_Legend", 2, 3, 25 }, { "PalSphere_Ultimate", 1, 3, 12 },
        { "FragGrenade_Super", 1, 2, 8 }, { "TreasureBoxKey03", 1, 1, 7 }, { "ElectronicCircuit", 1, 3, 10 }, { "Cement", 4, 8, 8 },
      } },
    -- T8 (141-160)
    { ouro = { 36000, 36000 }, dog = { 360, 360 },
      itens = {
        { "GatlingBullet", 14, 28, 22 }, { "LaserBullet", 12, 24, 20 }, { "PalSphere_Ultimate", 2, 3, 25 }, { "PalSphere_Exotic", 1, 3, 12 },
        { "FragGrenade_Super", 1, 2, 8 }, { "TreasureBoxKey03", 1, 1, 8 }, { "ElectronicCircuit", 1, 3, 10 }, { "Cement", 4, 8, 6 },
      } },
    -- T9 (161-180)
    { ouro = { 43000, 43000 }, dog = { 430, 430 },
      itens = {
        { "GatlingBullet", 16, 32, 22 }, { "LaserBullet", 14, 28, 20 }, { "LaserGatlingBullet", 12, 24, 12 }, { "PalSphere_Ultimate", 2, 3, 22 },
        { "PalSphere_Exotic", 1, 3, 14 }, { "TreasureBoxKey03", 1, 1, 8 }, { "ElectronicCircuit", 1, 3, 10 }, { "Diamond", 1, 1, 4 },
      } },
    -- T10 (181-200)
    { ouro = { 52000, 52000 }, dog = { 520, 520 },
      itens = {
        { "LaserGatlingBullet", 16, 32, 22 }, { "ElectricArcAssaultRifleBullet", 14, 28, 20 }, { "PalSphere_Exotic", 2, 3, 22 }, { "PalSphere_Ancient_1", 1, 3, 14 },
        { "TreasureBoxKey03", 1, 1, 8 }, { "ElectronicCircuit", 1, 3, 10 }, { "Diamond", 1, 2, 4 }, { "Sapphire", 1, 2, 4 },
      } },
    -- T11 (201-220)
    { ouro = { 62000, 62000 }, dog = { 620, 620 },
      itens = {
        { "ElectricArcAssaultRifleBullet", 16, 32, 22 }, { "SkyAssaultRifleBullet", 14, 28, 20 }, { "PalSphere_Exotic", 2, 3, 22 }, { "PalSphere_Ancient_1", 1, 3, 14 },
        { "TreasureBoxKey03", 1, 1, 8 }, { "ElectronicCircuit", 2, 4, 10 }, { "Diamond", 1, 2, 4 }, { "Ruby", 1, 2, 4 },
      } },
    -- T12 (221-240)
    { ouro = { 75000, 75000 }, dog = { 750, 750 },
      itens = {
        { "SkyAssaultRifleBullet", 16, 32, 22 }, { "SkySubmachineGunBullet", 16, 32, 20 }, { "PalSphere_Ancient_1", 2, 3, 22 }, { "PalSphere_Ancient_2", 1, 3, 14 },
        { "TreasureBoxKey03", 1, 1, 8 }, { "ElectronicCircuit", 2, 4, 10 }, { "Diamond", 1, 3, 4 }, { "Eemerald", 1, 2, 4 },
      } },
    -- T13 (241+): arvore do mundo
    { ouro = { 90000, 90000 }, dog = { 900, 900 },
      itens = {
        { "SkySubmachineGunBullet", 18, 36, 20 }, { "BeamLauncherBullet", 16, 32, 20 }, { "PalSphere_Ancient_2", 2, 4, 22 }, { "PalSphere_Ancient_1", 1, 3, 10 },
        { "WorldTreeRelic_01", 1, 1, 6 }, { "WorldTreeRelic_02", 1, 1, 4 }, { "AncientParts2", 1, 3, 8 }, { "TreasureBoxKey03", 1, 1, 8 },
        { "ElectronicCircuit", 2, 4, 10 }, { "Diamond", 1, 3, 4 }, { "RainbowCrystal", 1, 1, 3 },
      } },
  },
}
