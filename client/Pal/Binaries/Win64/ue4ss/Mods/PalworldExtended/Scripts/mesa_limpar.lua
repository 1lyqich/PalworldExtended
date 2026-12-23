-- Mesa de cirurgia: tira as linhas REPETIDAS (mesmo nome na lista, sem apontar para a passiva de verdade).
-- Regra: cada passiva fica com UMA linha, a de chave igual ao id da passiva; linhas que apontam para uma passiva que
-- nao existe em DT_PassiveSkill_Main tambem saem. Tudo que achou e tirou vai para mesa_dump.txt e para o log.
-- A limpeza varre DT_PassiveSkill_Main (~6400 linhas) e a tabela da mesa; roda em fatias (P.fatiar) para nao travar o jogo.
local P = PWE
local ARQ = P.ROOT .. "/mesa_dump.txt"
local feito = 0

local function nomeDe(v)
    if type(v) == "string" then return v end
    return P.safe(function() return v:ToString() end)
end

local function iniciarLimpar()
    if feito >= 1 then return end
    if P._fatiasAtivas and P._fatiasAtivas["mesa_limpar"] then return end
    feito = feito + 1
    P.fatiar("mesa_limpar", function(s, orcMs)
        if not s.mesa then
            s.mesa = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/Passive/DT_OperatingTablePassiveSkillDataTable.DT_OperatingTablePassiveSkillDataTable") end)
            if not P.valid(s.mesa) then
                for _, x in ipairs(P.safe(function() return FindAllOf("DataTable") end) or {}) do
                    if P.safe(function() return x:GetFName():ToString() end) == "DT_OperatingTablePassiveSkillDataTable" then s.mesa = x; break end
                end
            end
            s.main = P.safe(function() return StaticFindObject("/Game/Pal/DataTable/PassiveSkill/DT_PassiveSkill_Main.DT_PassiveSkill_Main") end)
            if not P.valid(s.mesa) or not P.valid(s.main) then P.log("mesa: tabela nao encontrada"); return "erro" end
            s.existe, s.linhas, s.porPassiva = {}, {}, {}
        end
        if not P.valid(s.main) or not P.valid(s.mesa) then return "erro" end
        if not P.varrerFatia(s, "est_mesa", s.mesa, orcMs, function(n, row)
            local k = nomeDe(n)
            if not k then return end
            local pid = nomeDe(P.safe(function() return row.PassiveSkill end))
            local preco = P.num(P.safe(function() return row.Price end))
            local item = nomeDe(P.safe(function() return row.RequireItemId end))
            s.linhas[#s.linhas + 1] = { k = k, pid = pid, preco = preco, item = item }
            if pid then s.porPassiva[pid] = s.porPassiva[pid] or {}; table.insert(s.porPassiva[pid], k) end
        end) then return false end
        -- Most builds contain no broken references. Check only the IDs in
        -- use. Never delete on a failed lookup: verify against a full pass.
        if not s.checked then
            local start=os.clock()
            for i=s.verifyAt or 1,#s.linhas do
                local id=s.linhas[i].pid
                if id and id~="None" and not s.existe[id] then
                    if not P.safe(function() return s.main:FindRow(id) end) then
                        s.fallback=true
                        break
                    end
                    s.existe[id]=true
                end
                s.verifyAt=i+1
                if (os.clock()-start)*1000>=orcMs then return false end
            end
            s.checked=true
            return false
        end
        if s.fallback then
            local all={}
            local ok=pcall(function()
                s.main:ForEachRow(function(n)
                    local id=nomeDe(n)
                    assert(type(id)=="string")
                    all[id]=true
                end)
            end)
            if not ok or not next(all) then return "erro" end
            s.existe,s.fallback=all,false
            P.log("StartupV4 mesa full verification")
            return false
        end
        if not s.sair then
            s.sair, s.motivo = {}, {}
            for _, l in ipairs(s.linhas) do
                if not l.pid or l.pid == "None" or not s.existe[l.pid] then
                    s.sair[l.k] = true; s.motivo[l.k] = "passiva inexistente (" .. tostring(l.pid) .. ")"
                end
            end
            for pid, ks in pairs(s.porPassiva) do
                if #ks > 1 then
                    local manter
                    for _, k in ipairs(ks) do if k == pid then manter = k end end
                    manter = manter or ks[1]
                    for _, k in ipairs(ks) do
                        if k ~= manter then s.sair[k] = true; s.motivo[k] = "repetida de " .. tostring(manter) end
                    end
                end
            end
            local f = io.open(ARQ, "w")
            if f then
                f:write(string.format("linhas: %d\n", #s.linhas))
                for _, l in ipairs(s.linhas) do
                    f:write(string.format("%s | %s | %s | %s%s\n", l.k, tostring(l.pid), tostring(l.preco), tostring(l.item), s.sair[l.k] and (" | SAI: " .. s.motivo[l.k]) or ""))
                end
                f:close()
            end
            s.chaves = {}
            for k in pairs(s.sair) do s.chaves[#s.chaves + 1] = k end
            s.ri, s.rok = 0, 0
        end
        local t0 = os.clock()
        while s.ri < #s.chaves do
            s.ri = s.ri + 1
            local fn = FName(s.chaves[s.ri])
            local r = pcall(function() s.mesa.RowMap:Remove(fn) end)
            if r then s.rok = s.rok + 1 end
            if (os.clock() - t0) * 1000 > orcMs then return false end
        end
        P.log(string.format("mesa: %d linhas, %d repetidas/invalidas, %d removidas (detalhes em mesa_dump.txt)", #s.linhas, #s.sair, s.rok))
        return true
    end, { orcMs = 4, gapMs = 75 })
end

ExecuteWithDelay(45000, function() pcall(iniciarLimpar) end)
