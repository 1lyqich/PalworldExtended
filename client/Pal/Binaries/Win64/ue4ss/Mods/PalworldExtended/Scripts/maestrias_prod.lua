-- Maestrias de producao: Master Farmer (colheita), Master Rancher (rancho), Master Chef (cozinha), Master Artisan (criacao).
-- XP: ganchos abaixo (a cada conclusao de trabalho). Efeitos:
--   Chef    : DT_StatusEffectFood.EffectTime x (1 + bonus) ; +1 Product_Count a cada 3 niveis nas receitas de comida
--   Artisan : WorkAmount das receitas / (1 + bonus) ; Product_Count x(1 + nivel/5) nas demais receitas (x2/x3/x4)
--   Rancher : +N em NumUnit das loterias PWE_RS_* (rancho)         (gancho de XP do rancho ainda a descobrir)
--   Farmer  : +N na colheita                                          (metodo ainda a descobrir)
-- Logs "prod: ..." no log.txt.
local P = PWE
if not P.maestria then return end
local M = P.maestria

local tabelas = {}
local function tabela(nome, caminho)
    if P.valid(tabelas[nome]) then return tabelas[nome] end
    local t = P.safe(function() return StaticFindObject(caminho) end)
    if not P.valid(t) then
        pcall(function()
            for _, x in ipairs(FindAllOf("DataTable") or {}) do
                if P.safe(function() return x:GetFName():ToString() end) == nome then t = x; break end
            end
        end)
    end
    if P.valid(t) then tabelas[nome] = t; return t end
end
local function chaveDe(nome) return type(nome) == "string" and nome or P.safe(function() return nome:ToString() end) end
local function idDe(v)
    if type(v) == "string" then return v end
    return P.safe(function() return v:ToString() end)
end

-- ---------------------------------------------------------------- efeitos
local comida = {}                       -- id do item -> true (linhas de DT_StatusEffectFood)
local origTempo, origRec = {}, {}
local chave = nil

local function aplicarComida()
    local dt = tabela("DT_StatusEffectFood", "/Game/Pal/DataTable/Item/DT_StatusEffectFood.DT_StatusEffectFood")
    if not dt then return false end
    local mult, n = M.mult("cozinha"), 0
    pcall(function()
        dt:ForEachRow(function(nome, row)
            local k = chaveDe(nome)
            if not k then return end
            comida[k] = true
            local o = origTempo[k]
            if o == nil then o = P.num(P.safe(function() return row.EffectTime end)) or false; origTempo[k] = o end
            if o and o > 0 then pcall(function() row.EffectTime = o * mult end); n = n + 1 end
        end)
    end)
    return n
end

-- itens que ocupam 1 slot (armas, armaduras...) nao podem ter Product_Count > 1: a bancada entrega "2" e a coleta zera.
local empilha = nil
local function podeEmpilhar(id)
    if not id then return true end
    if not empilha then
        empilha = {}
        for _, nm in ipairs({ "DT_ItemDataTable", "DT_ItemDataTable_Common" }) do
            local dt = tabela(nm, "/Game/Pal/DataTable/Item/" .. nm .. "." .. nm)
            if dt then pcall(function()
                dt:ForEachRow(function(nome, row)
                    local k = chaveDe(nome)
                    local m = P.num(P.safe(function() return row.MaxStackCount end))
                    if k and m then empilha[k] = m end
                end)
            end) end
        end
    end
    if not empilha._log then
        empilha._log = true
        local n, u, ex = 0, 0, {}
        for k, v in pairs(empilha) do if k ~= "_log" then n = n + 1; if v <= 1 then u = u + 1; if #ex < 6 then ex[#ex+1] = k end end end end
        P.log(string.format("prod: itens lidos %d, nao empilhaveis %d (%s)", n, u, table.concat(ex, ",")))
    end
    local m = empilha[id]
    if m then return m > 1 end
    return not (id:find("^Weapon_") or id:find("^Armor_") or id:find("^Shield") or id:find("^Accessory_") or id:find("^Head") or id:find("^Glider"))
end

local function aplicarReceitas()
    local qc, qa, vel = M.qtd("cozinha"), M.qtd("criacao"), M.mult("criacao")
    local total, amostra = 0, {}
    for _, par in ipairs({ { "DT_ItemRecipeDataTable", "/Game/Pal/DataTable/Item/DT_ItemRecipeDataTable.DT_ItemRecipeDataTable" },
                           { "DT_ItemRecipeDataTable_Common", "/Game/Pal/DataTable/Item/DT_ItemRecipeDataTable_Common.DT_ItemRecipeDataTable_Common" } }) do
        local dt = tabela(par[1], par[2])
        if dt then
            pcall(function()
                dt:ForEachRow(function(nome, row)
                    local k = par[1] .. "." .. (chaveDe(nome) or "?")
                    local o = origRec[k]
                    if not o then
                        o = { id = idDe(P.safe(function() return row.Product_Id end)),
                              qtd = P.num(P.safe(function() return row.Product_Count end)),
                              trab = P.num(P.safe(function() return row.WorkAmount end)) }
                        origRec[k] = o
                    end
                    local eComida = o.id and comida[o.id]
                    if o.qtd and o.qtd > 0 then
                        local pode = podeEmpilhar(o.id)
                        local extra = pode and (eComida and qc or qa) or 0
                        local base = pode and o.qtd or 1      -- nao empilhavel: sempre 1 (Ctrl+R relia o valor ja alterado da tabela)
                        pcall(function() row.Product_Count = eComida and (base + extra) or (base * (1 + extra)) end)   -- Artisan: multiplica (x2 no nv5, x3 no 10, x4 no 15)
                    end
                    if not eComida and o.trab and o.trab > 0 then
                        pcall(function() row.WorkAmount = o.trab / vel end)
                    end
                    total = total + 1
                    if #amostra < 3 and o.qtd and o.trab then
                        amostra[#amostra + 1] = string.format("%s id=%s qtd %s->%s trab %s->%s", k, tostring(o.id), o.qtd,
                            tostring(P.num(P.safe(function() return row.Product_Count end))), o.trab, tostring(P.num(P.safe(function() return row.WorkAmount end))))
                    end
                end)
            end)
        end
    end
    return total, amostra
end

-- Fazenda: DT_MapObjectFarmCrop.CropItemNum (+N por nivel)
local origCrop = {}
local function aplicarFazenda()
    local q = M.qtd("fazenda")
    local dt = tabela("DT_MapObjectFarmCrop", "/Game/Pal/DataTable/MapObject/DT_MapObjectFarmCrop.DT_MapObjectFarmCrop")
    if not dt then return 0 end
    local n = 0
    pcall(function()
        dt:ForEachRow(function(nome, row)
            local k = chaveDe(nome)
            if not k then return end
            local o = origCrop[k]
            if o == nil then o = P.num(P.safe(function() return row.CropItemNum end)) or false; origCrop[k] = o end
            if o and o > 0 then pcall(function() row.CropItemNum = o + q * (o + 2) end); n = n + 1 end   -- +1x o original e +2 fixo por nivel
        end)
    end)
    return n
end

-- Rancho: NumUnit das loterias PWE_RS_* (+N por nivel)
local origRancho = {}
local function aplicarRancho()
    local q = M.qtd("rancho")
    local dt = tabela("DT_ItemLotteryDataTable", "/Game/Pal/DataTable/Item/DT_ItemLotteryDataTable.DT_ItemLotteryDataTable")
    if not dt then return 0 end
    local n = 0
    pcall(function()
        dt:ForEachRow(function(nome, row)
            local k = chaveDe(nome)
            if not k or not k:find("^PWE_RS_") then return end
            local o = origRancho[k]
            if o == nil then o = P.num(P.safe(function() return row.NumUnit end)) or false; origRancho[k] = o end
            if o and o > 0 then
                local fixo = 2                                           -- +2 fixo por nivel (ouro: +200)
                local ouro = P.safe(function() return tostring(row.StaticItemId:ToString()) end)
                if ouro == "Money" then fixo = 200 end
                pcall(function() row.NumUnit = o + q * (o + fixo) end); n = n + 1   -- +1x o original por nivel
            end
        end)
    end)
    return n
end

local chaveFR = nil
local function aplicarFR()
    local ch = M.nivel("fazenda") .. "/" .. M.nivel("rancho")
    if ch == chaveFR then return end
    local nf, nr = aplicarFazenda(), aplicarRancho()
    if nf > 0 or nr > 0 then chaveFR = ch end
    P.log(string.format("prod: fazenda nv %d (+%d por colheita, %d culturas); rancho nv %d (+%d por producao, %d linhas)",
        M.nivel("fazenda"), M.qtd("fazenda"), nf, M.nivel("rancho"), M.qtd("rancho"), nr))
end

-- Lenhador / Minerador: +1 por 3 niveis na quantidade que as estruturas de coleta da base entregam.
-- Essas estruturas (Logging Site, Stone Pit, minas, poco...) sao PalMapObjectProductItemModel; a tabela
-- DT_MapObjectItemProductDataTable so tem tempo de trabalho (nao tem quantidade), entao o extra e somado direto no
-- slot do bau da estrutura logo depois de cada ciclo concluido (OnFinishWorkInServer, gancho "depois").
local function eMadeira(id) return type(id) == "string" and id:find("^Wood") ~= nil end          -- Wood, Wood_Fine, Wood_Ancient...
local function eLiquido(id) return type(id) == "string" and (id:find("Oil") ~= nil or id:find("Water") ~= nil) end
local function eMinerio(id)
    return type(id) == "string" and not eMadeira(id) and not eLiquido(id)
        and (id == "Stone" or id == "Coal" or id == "Sulfur" or id == "Quartz" or id:find("Ore$") ~= nil or id:find("Crystal") ~= nil or id:find("^Chromium") ~= nil)
end
local function eRecurso(id) return eMadeira(id) or eMinerio(id) or eLiquido(id) end              -- (XP de Artisan nao conta esses)
local nExtra, STACK_MAX = 0, 999999
local function extraRecursos(self)
    local o = P.safe(function() return self:get() end)
    if not o then return end
    local id = idDe(P.safe(function() return o:GetProductItemId() end))
    if not id then return end
    local n = 0
    if eMadeira(id) or eMinerio(id) then
        local uid = M.uidPerto and M.uidPerto(o) or nil      -- jogador mais proximo da estrutura (dono do trabalho)
        if eMadeira(id) then n = (M.nivelDe and M.nivelDe(uid, "arvores") or M.nivel("arvores")) // 3
        else n = (M.nivelDe and M.nivelDe(uid, "mineracao") or M.nivel("mineracao")) // 3 end
    end
    if n <= 0 then return end
    local cont = P.safe(function() return o:GetItemContainer() end)
    if not P.valid(cont) then return end
    local alvo
    pcall(function()
        local arr = cont.ItemSlotArray
        for i = 1, #arr do
            local sl = arr[i]
            local sid_ = P.safe(function() return sl:GetItemId().StaticId:ToString() end)
            if sid_ and string.lower(sid_) == string.lower(id) then alvo = sl; break end
        end
    end)
    if not alvo then
        if nExtra < 6 then nExtra = nExtra + 1; P.log("prod: recursos: bau da estrutura sem slot de " .. id .. " (nada somado)") end
        return
    end
    local antes = P.num(P.safe(function() return alvo:GetStackCount() end)) or 0
    local novo = math.min(STACK_MAX, antes + n)
    pcall(function() alvo.StackCount = novo end)
    pcall(function() alvo:OnRep_StackCount() end)
    if nExtra < 8 then
        nExtra = nExtra + 1
        P.log(string.format("prod: recursos da base: %s +%d (slot %d -> %s)", id, n, antes, tostring(P.num(P.safe(function() return alvo:GetStackCount() end)))))
    end
end
pcall(RegisterHook, "/Script/Pal.PalMapObjectProductItemModel:OnFinishWorkInServer", function() end, function(self)
    local ok, e = pcall(extraRecursos, self)
    if not ok and nExtra < 8 then nExtra = nExtra + 1; P.log("prod: recursos: erro " .. tostring(e)) end
end)

-- A aplicacao varre tabelas grandes (receitas ~3000 linhas, loteria do rancho ~16000, itens ~4000) e travava o jogo por
-- quase 1 s quando rodava de uma vez. Agora roda em fatias (P.fatiar + P.varrerFatia): ~5 ms por fatia, uma a cada 150 ms.
local empilhaPronto = false
local prodPend = false
-- One name scan per job. Never keep UE row pointers between callbacks.
local function ranchSlice(s, tag, dt, ms, fn)
    local address = P.safe(function() return dt:GetAddress() end)
    if not address or address==0 or s.legacy then
        return P.varrerFatia(s, tag, dt, ms, fn)
    end
    if not s.keys or s.address~=address then
        local shared = P.startupRanchKeys and P.startupRanchKeys(address)
        if shared then
            s.keys,s.nextKey,s.address,s.nr=shared,1,address,0
            P.log("StartupV2 ranch reuse "..#shared)
            return false
        end
        local keys = {}
        local ok = pcall(function()
            dt:ForEachRow(function(name)
                local k = chaveDe(name)
                if k and k:find("^PWE_RS_") then keys[#keys+1]=k end
            end)
        end)
        if not ok then s.legacy=true; return false end
        s.keys,s.nextKey,s.address=keys,1,address
        s.nr=0
        return false
    end
    local start = os.clock()
    for i=s.nextKey,#s.keys do
        local k=s.keys[i]
        local row=P.safe(function() return dt:FindRow(k) end)
        if not row or (i==1 and not P.safe(function() return P.num(row.NumUnit) end)) then
            -- Existing formula always uses origRancho, so replay is idempotent.
            s.keys,s.nr,s.legacy=nil,0,true
            P.log("StartupV1 ranch: legacy scan")
            return false
        end
        fn(k,row)
        s.nextKey=i+1
        if i%128==0 or (os.clock()-start)*1000>=ms then return false end
    end
    P.log("StartupV1 ranch indexed "..#s.keys)
    s.keys=nil
    return true
end
local function aplicar()
    if P._fatiasAtivas and P._fatiasAtivas["maestrias_prod"] then prodPend = true; return end
    prodPend = false
    P.fatiar("maestrias_prod", function(s, orcMs)
        if P.carregando then return false end
        if s.world~=P.geracao then
            for key in pairs(s) do s[key]=nil end
            s.world=P.geracao
        end
        if not s.fase then
            s.fase = "fazenda"
            s.chFR = M.nivel("fazenda") .. "/" .. M.nivel("rancho")
            s.nf, s.nr, s.nc, s.total, s.amostra = 0, 0, 0, 0, {}
        end
        if s.fase == "fazenda" then
            if chaveFR ~= s.chFR then
                local dt = tabela("DT_MapObjectFarmCrop", "/Game/Pal/DataTable/MapObject/DT_MapObjectFarmCrop.DT_MapObjectFarmCrop")
                local q = M.qtd("fazenda")
                if dt then
                    if not P.varrerFatia(s, "fazenda", dt, orcMs, function(nome, row)
                        local k = chaveDe(nome); if not k then return end
                        local o = origCrop[k]
                        if o == nil then o = P.num(P.safe(function() return row.CropItemNum end)) or false; origCrop[k] = o end
                        if o and o > 0 then pcall(function() row.CropItemNum = o + q * (o + 2) end); s.nf = s.nf + 1 end
                    end) then return false end
                end
            end
            s.fase = "rancho"
            return false
        end
        if s.fase == "rancho" then
            if chaveFR ~= s.chFR then
                local dt = tabela("DT_ItemLotteryDataTable", "/Game/Pal/DataTable/Item/DT_ItemLotteryDataTable.DT_ItemLotteryDataTable")
                local q = M.qtd("rancho")
                if dt then
                    if not ranchSlice(s, "rancho", dt, orcMs, function(nome, row)
                        local k = chaveDe(nome)
                        if not k or not k:find("^PWE_RS_") then return end
                        local o = origRancho[k]
                        if o == nil then o = P.num(P.safe(function() return row.NumUnit end)) or false; origRancho[k] = o end
                        if o and o > 0 then
                            local fixo = 2
                            local ouro = P.safe(function() return tostring(row.StaticItemId:ToString()) end)
                            if ouro == "Money" then fixo = 200 end
                            pcall(function() row.NumUnit = o + q * (o + fixo) end); s.nr = s.nr + 1
                        end
                    end) then return false end
                end
                if s.nf > 0 or s.nr > 0 then chaveFR = s.chFR end
                P.log(string.format("prod: fazenda nv %d (+%d por colheita, %d culturas); rancho nv %d (+%d por producao, %d linhas)",
                    M.nivel("fazenda"), M.qtd("fazenda"), s.nf, M.nivel("rancho"), M.qtd("rancho"), s.nr))
            end
            local ch = table.concat({ M.nivel("cozinha"), M.nivel("criacao"), M.mult("cozinha"), M.mult("criacao") }, "/")
            s.ch = ch
            if ch == chave then return true end
            s.fase = "comida"
            return false
        end
        if s.fase == "comida" then
            local dt = tabela("DT_StatusEffectFood", "/Game/Pal/DataTable/Item/DT_StatusEffectFood.DT_StatusEffectFood")
            local mult = M.mult("cozinha")
            if dt then
                if not P.varrerFatia(s, "comida", dt, orcMs, function(nome, row)
                    local k = chaveDe(nome); if not k then return end
                    comida[k] = true
                    local o = origTempo[k]
                    if o == nil then o = P.num(P.safe(function() return row.EffectTime end)) or false; origTempo[k] = o end
                    if o and o > 0 then pcall(function() row.EffectTime = o * mult end); s.nc = s.nc + 1 end
                end) then return false end
            end
            s.fase = "empilha"
            return false
        end
        if s.fase == "empilha" then
            if not s.empPronto then
                if not empilhaPronto then
                    if not empilha then empilha = {} end
                    for _, nm in ipairs({ "DT_ItemDataTable", "DT_ItemDataTable_Common" }) do
                        local dt = tabela(nm, "/Game/Pal/DataTable/Item/" .. nm .. "." .. nm)
                        if dt then
                            if not P.varrerFatia(s, "emp_" .. nm, dt, orcMs, function(nome, row)
                                local k = chaveDe(nome)
                                local m = P.num(P.safe(function() return row.MaxStackCount end))
                                if k and m then empilha[k] = m end
                            end) then return false end
                        end
                    end
                    empilhaPronto = true
                    if not empilha._log then
                        empilha._log = true
                        local n, u, ex = 0, 0, {}
                        for k, v in pairs(empilha) do if k ~= "_log" then n = n + 1; if v <= 1 then u = u + 1; if #ex < 6 then ex[#ex+1] = k end end end end
                        P.log(string.format("prod: itens lidos %d, nao empilhaveis %d (%s)", n, u, table.concat(ex, ",")))
                    end
                end
                s.empPronto = true
            end
            s.fase = "rec1"
            return false
        end
        if s.fase == "rec1" or s.fase == "rec2" then
            local qc, qa, vel = M.qtd("cozinha"), M.qtd("criacao"), M.mult("criacao")
            for _, par in ipairs({ { "rec1", "DT_ItemRecipeDataTable", "/Game/Pal/DataTable/Item/DT_ItemRecipeDataTable.DT_ItemRecipeDataTable" },
                                   { "rec2", "DT_ItemRecipeDataTable_Common", "/Game/Pal/DataTable/Item/DT_ItemRecipeDataTable_Common.DT_ItemRecipeDataTable_Common" } }) do
                if s.fase == par[1] then
                    local dt = tabela(par[2], par[3])
                    if dt then
                        if not P.varrerFatia(s, par[1], dt, orcMs, function(nome, row)
                            local k = par[2] .. "." .. (chaveDe(nome) or "?")
                            local o = origRec[k]
                            if not o then
                                o = { id = idDe(P.safe(function() return row.Product_Id end)),
                                      qtd = P.num(P.safe(function() return row.Product_Count end)),
                                      trab = P.num(P.safe(function() return row.WorkAmount end)) }
                                origRec[k] = o
                            end
                            local eComida = o.id and comida[o.id]
                            if o.qtd and o.qtd > 0 then
                                local pode = podeEmpilhar(o.id)
                                local extra = pode and (eComida and qc or qa) or 0
                                local base = pode and o.qtd or 1
                                pcall(function() row.Product_Count = eComida and (base + extra) or (base * (1 + extra)) end)
                            end
                            if not eComida and o.trab and o.trab > 0 then
                                pcall(function() row.WorkAmount = o.trab / vel end)
                            end
                            s.total = s.total + 1
                            if #s.amostra < 3 and o.qtd and o.trab then
                                s.amostra[#s.amostra + 1] = string.format("%s id=%s qtd %s->%s trab %s->%s", k, tostring(o.id), o.qtd,
                                    tostring(P.num(P.safe(function() return row.Product_Count end))), o.trab, tostring(P.num(P.safe(function() return row.WorkAmount end))))
                            end
                        end) then return false end
                    end
                    s.fase = (par[1] == "rec1") and "rec2" or "fim"
                    return false
                end
            end
        end
        if s.fase == "fim" then
            if s.nc > 0 or s.total > 0 then chave = s.ch end
            P.log(string.format("prod: aplicado (cozinha nv %d: duracao x%.2f +%d prato(s), %s linhas de comida; criacao nv %d: velocidade x%.2f +%d item(ns), %d receitas)",
                M.nivel("cozinha"), M.mult("cozinha"), M.qtd("cozinha"), tostring(s.nc), M.nivel("criacao"), M.mult("criacao"), M.qtd("criacao"), s.total))
            if s.amostra and #s.amostra > 0 then P.log("prod: amostra de receitas: " .. table.concat(s.amostra, " | ")) end
            s.fase = "ok"
            return true
        end
        return true
    end, { orcMs = 4, gapMs = 45, quiet = true, fim = function()
        if prodPend then prodPend = false; pcall(aplicar) end
    end })
end

local anterior = P.maestriaNivelMudou
function P.maestriaNivelMudou(id)
    if anterior then pcall(anterior, id) end
    if id == "fazenda" or id == "rancho" then chaveFR = nil; ExecuteInGameThread(function() pcall(aplicar) end) end
    if id == "cozinha" or id == "criacao" then chave = nil; ExecuteInGameThread(function() pcall(aplicar) end) end
end
local function ciclo()
    ExecuteInGameThread(function()
        local ok, e = pcall(aplicar)
        if not ok then P.log("prod: erro aplicar: " .. tostring(e)) end
    end)
    ExecuteWithDelay(15000, ciclo)
end
ExecuteWithDelay(60000, ciclo)

-- ---------------------------------------------------------------- ganchos de XP
local vistos = 0
local function modelo(self) return P.safe(function() return self:get() end) end
local function hook(caminho, fn)
    local ok = pcall(RegisterHook, caminho, fn)
    P.log("prod: gancho " .. caminho .. (ok and " instalado" or " FALHOU"))
end

-- criacao e cozinha: PalMapObjectProductItemModel / PalMapObjectMultiProductModel :OnFinishWorkInServer
local function produziu(origem, getter)
    return function(self)
        local o = modelo(self)
        local id = o and idDe(P.safe(function() return o[getter](o) end))
        vistos = vistos + 1
        if vistos <= 12 then P.log(string.format("prod: %s concluiu item=%s (comida=%s)", origem, tostring(id), tostring(id and comida[id] or false))) end
        if eRecurso(id) then return end                      -- Logging Site/Stone Pit etc. nao dao XP de Artisan
        local qual = (id and comida[id]) and "cozinha" or "criacao"
        local uid = M.uidPerto and M.uidPerto(o) or nil      -- jogador mais proximo da bancada (servidor: progresso por jogador)
        P.noJogo(function() M.xp(qual, 1, origem, uid) end)
    end
end
hook("/Script/Pal.PalMapObjectProductItemModel:OnFinishWorkInServer", produziu("ProductItem", "GetProductItemId"))
hook("/Script/Pal.PalMapObjectMultiProductModel:OnFinishWorkInServer", produziu("MultiProduct", "GetCurrentProductId"))

-- mesa de trabalho e cozinha: PalMapObjectConvertItemModel:OnFinishWorkInServer (receita atual -> produto)
local nConv = 0
hook("/Script/Pal.PalMapObjectConvertItemModel:OnFinishWorkInServer", function(self)
    local o = modelo(self)
    local rec = o and idDe(P.safe(function() return o:GetCurrentRecipeId() end))
    local r = rec and (origRec["DT_ItemRecipeDataTable." .. rec] or origRec["DT_ItemRecipeDataTable_Common." .. rec])
    local prod = r and r.id or rec
    local eComida = prod and comida[prod] or false
    nConv = nConv + 1
    if nConv <= 12 then P.log(string.format("prod: ConvertItem concluiu receita=%s produto=%s comida=%s", tostring(rec), tostring(prod), tostring(eComida))) end
    local uid = M.uidPerto and M.uidPerto(o) or nil
    P.noJogo(function() M.xp(eComida and "cozinha" or "criacao", 1, "ConvertItem", uid) end)
end)

-- fazenda: colheita concluida
hook("/Script/Pal.PalMapObjectFarmBlockV2ModelStateBehaviourHarvestable:OnFinishWorkInServer", function(self)
    P.log("prod: colheita concluida (fazenda)")
    local o = modelo(self)
    local uid = M.uidPerto and M.uidPerto(o) or nil
    P.noJogo(function() M.xp("fazenda", 1, "colheita", uid) end)
end)

-- rancho: o pal do rancho entrega o item (PalActionSpawnItem:SpawnItemInServer)
local nRancho = 0
hook("/Script/Pal.PalActionSpawnItem:SpawnItemInServer", function(self)
    nRancho = nRancho + 1
    if nRancho <= 8 then P.log("prod: rancho produziu (SpawnItemInServer) #" .. nRancho) end
    local o = modelo(self)
    local uid = (M.uidDeAtor and M.uidDeAtor(o)) or (M.uidPerto and M.uidPerto(o)) or nil   -- dono do pal / jogador mais proximo
    P.noJogo(function() M.xp("rancho", 1, "producao do rancho", uid) end)
end)

P.log("prod: maestrias de producao ligadas")

-- ---------------------------------------------------------------- descoberta (so com PWE_debug.txt): fazenda e rancho
