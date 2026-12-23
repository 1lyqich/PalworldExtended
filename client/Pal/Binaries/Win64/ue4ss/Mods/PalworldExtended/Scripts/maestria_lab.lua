-- Maestria do Laboratorio (Lab Master): acelera a pesquisa. Implementacao: divide o RequiredWorkAmount de cada pesquisa
-- (DT_LabResearchDataTable) por P.maestria.mult("laboratorio"), guardando os valores originais.
-- Materiais: nenhuma passiva do jogo reduz o custo de materiais do laboratorio (ProductItemConsumeMaterialNumRate vale so
-- para producao), entao so a velocidade e afetada.
-- XP: +1 por pesquisa concluida. O gancho de "pesquisa concluida" esta PREPARADO (P.laboratorioConcluida) mas ainda nao
-- ligado a um evento: os candidatos abaixo so registram no log (linhas "lab: ...") para descobrirmos qual dispara.
local P = PWE
if not P.maestria then return end

local CAMINHO = "/Game/Pal/DataTable/Lab/DT_LabResearchDataTable.DT_LabResearchDataTable"
local orig, origMat, chave = {}, {}, nil

-- A varredura da tabela inteira (271 pesquisas, varias leituras/escritas por linha) travava o jogo por ~1 s quando rodava de
-- uma vez. Agora roda em fatias (P.fatiar): ~5 ms por fatia, uma fatia a cada 130 ms.
local pendente = false
local function aplicar()
    local red = P.maestria.reducao("laboratorio")
    local ch = tostring(red)
    if chave == ch then return end
    if P._fatiasAtivas and P._fatiasAtivas["maestria_lab"] then pendente = true; return end
    local dt = P.safe(function() return StaticFindObject(CAMINHO) end)
    if not P.valid(dt) then return end
    pendente = false
    local gen=P.geracao
    P.fatiar("maestria_lab", function(s, orcMs)
        if P.carregando or gen~=P.geracao or not P.valid(dt) then return "erro" end
        if not s.ini then
            s.ini,s.pos,s.n,s.ch=true,0,0,ch
            local names={}
            local ok=pcall(function()
                dt:ForEachRow(function(name)
                    local k=type(name)=="string" and name or name:ToString()
                    assert(type(k)=="string")
                    names[#names+1]=k
                end)
            end)
            if ok and #names>0 then s.names=names; return false end
        end
        local function update(k,row)
                local o = orig[k]
                if not o then
                    o = P.num(P.safe(function() return row.RequiredWorkAmount end))
                    if not o then return end
                    orig[k] = o
                end
                pcall(function() row.RequiredWorkAmount = math.max(1, math.floor(o * (1 - red / 100) + 0.5)) end)
                for i = 1, 5 do
                    local campo = "Material" .. i .. "_Count"
                    local ko = k .. "." .. campo
                    local c0 = origMat[ko]
                    if c0 == nil then c0 = P.num(P.safe(function() return row[campo] end)) or false; origMat[ko] = c0 end
                    if c0 and c0 > 0 then pcall(function() row[campo] = math.max(1, math.floor(c0 * (1 - red / 100) + 0.5)) end) end
                end
                s.n = s.n + 1
        end
        if s.names then
            local t0=os.clock()
            for i=s.pos+1,#s.names do
                local k=s.names[i]
                local row=P.safe(function()return dt:FindRow(k)end)
                if not row or (i==1 and not P.safe(function()return row.RequiredWorkAmount end)) then
                    s.names,s.n,s.pos=nil,0,0
                    P.log("StartupV3 lab fallback")
                    return false
                end
                update(k,row)
                s.pos=i
                if (os.clock()-t0)*1000>=orcMs then return false end
            end
            P.log("StartupV3 lab indexed "..s.n)
        else
            if not P.varrerFatia(s,"legacy",dt,orcMs,function(name,row)
                local k=type(name)=="string" and name or P.safe(function()return name:ToString()end)
                if k then update(k,row) end
            end) then return false end
        end
        if s.n > 0 then chave = s.ch end
        P.log(string.format("maestria lab: trabalho e materiais -%.1f%% (%d pesquisas)", red, s.n))
        return true
    end, { orcMs = 4, gapMs = 75, fim = function()
        if pendente then pendente = false; pcall(aplicar) end
    end })
end

local anterior = P.maestriaNivelMudou
function P.maestriaNivelMudou(id)
    if anterior then pcall(anterior, id) end
    if id == "laboratorio" then chave = nil; ExecuteInGameThread(function() pcall(aplicar) end) end
end

-- Chamar quando uma pesquisa for concluida (+1 XP, multiplicado pela dificuldade dentro de M.xp).
-- uid = dono do laboratorio (servidor: progresso por jogador); nil = jogador em foco / unico online.
local ultimas = {}
function P.laboratorioConcluida(motivo, uid)
    local k = uid or "*"
    local agora = os.clock()
    if agora - (ultimas[k] or -1000) < 2 then return end
    ultimas[k] = agora
    P.noJogo(function() P.maestria.xp("laboratorio", 1, motivo or "pesquisa concluida", uid) end)
end

-- Gancho real (descoberto no log): PalMapObjectLabModel:OnFinishResearchWork_ServerInternal
local okH = pcall(RegisterHook, "/Script/Pal.PalMapObjectLabModel:OnFinishResearchWork_ServerInternal", function(self)
    P.log("lab: pesquisa concluida (OnFinishResearchWork)")
    local o = P.safe(function() return self:get() end)
    local uid = (P.maestria and P.maestria.uidPerto) and P.maestria.uidPerto(o) or nil
    P.laboratorioConcluida("pesquisa concluida", uid)
end)
P.log("maestria lab: gancho OnFinishResearchWork " .. (okH and "instalado" or "FALHOU"))
local ok_, falhou = 0, 0
for _, caminho in ipairs({}) do
    local ok = pcall(RegisterHook, caminho, function() P.log("lab: GANCHO DISPAROU -> " .. caminho) end)
    if ok then ok_ = ok_ + 1; P.log("lab: gancho candidato registrado: " .. caminho) else falhou = falhou + 1 end
end
P.log(string.format("maestria lab: ligada (candidatos de gancho: %d ok, %d inexistentes)", ok_, falhou))

-- Descoberta (so com PWE_debug.txt ativo): lista as classes com "Lab" no nome e suas funcoes.

ExecuteWithDelay(45000, function() ExecuteInGameThread(function() pcall(aplicar) end) end)
local function ciclo()
    ExecuteInGameThread(function() pcall(aplicar) end)
    ExecuteWithDelay(15000, ciclo)
end
ExecuteWithDelay(60000, ciclo)
