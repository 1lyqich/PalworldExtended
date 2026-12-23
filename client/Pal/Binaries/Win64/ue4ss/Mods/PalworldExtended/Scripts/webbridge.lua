-- webbridge.lua: ponte com o menu web (overlay Electron).
-- Le comandos de bridge/cmd.txt, escreve bridge/state.json; overlay.txt = batida de vida do overlay.
local P = PWE
if type(P) ~= "table" then return end
local B = {}
P.webbridge = B

local DIR = "ue4ss/Mods/PalworldExtended/bridge/"
local CMD = DIR .. "cmd.txt"
local STATE = DIR .. "state.json"
local TMP = DIR .. "state.tmp"
local ALIVE = DIR .. "overlay.txt"

local function readFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local ok, s = pcall(f.read, f, "*a")
    f:close()
    if ok then return s end
    return nil
end
local function writeFile(path, s)
    local f = io.open(path, "w")
    if not f then return false end
    local ok = pcall(f.write, f, s)
    f:close()
    return ok
end

function B.ativo()
    local s = readFile(ALIVE)
    local ts = tonumber(s or "")
    if not ts or ts < 1000000000 then return false end
    local d = os.time() - ts
    return d >= -5 and d <= 4
end
P.overlayAtivo = B.ativo

local function conv(v)
    if v == "true" then return true end
    if v == "false" then return false end
    local n = tonumber(v)
    if n then return n end
    return v
end

-- acoes pontuais pedidas pelo overlay (linha "call <nome> <arg>")
B.acoes = {
    -- overlay aberto: o C++ avisa que a janela foi restaurada/reativada -> o jogo pode ter capturado o mouse de novo;
    -- devolve o cursor (reaplica o modo de entrada) e repoe as travas do overlay
    overlayReforce = function()
        if P.ui and P.ui.mouseLivre then pcall(P.ui.mouseLivre) end
        if P.ui and P.ui.cursorGarantir then P.noJogo(function() pcall(P.ui.cursorGarantir) end) end
    end,
    luzAdd = function(v)
        local g = tonumber(v) or 1
        if P.luzAdicionarDoInvocado then pcall(P.luzAdicionarDoInvocado, g) end
    end,
    luzClear = function(v)
        local g = tonumber(v) or 1
        if P.cfg and type(P.cfg.luzGrupos) == "table" then
            for id, gg in pairs(P.cfg.luzGrupos) do if gg == g then P.cfg.luzGrupos[id] = nil end end
            if P.salvarCfg then pcall(P.salvarCfg) end
            if P.luzMudou then pcall(P.luzMudou) end
        end
    end,
    luzGrupo = function(v)
        local g = tonumber(v) or 1
        if P.ui then P.ui.grupo = g end
    end,
    mapaCat = function(v)
        local id, val = tostring(v or ""):match("^(%S+)%s*(%S+)$")
        if not id then return end
        if type(P.cfg.mapaCats) ~= "table" then P.cfg.mapaCats = {} end
        P.cfg.mapaCats[id] = (val == "1" or val == "true")
        if P.mapa and P.mapa.refazer then pcall(P.mapa.refazer) end
        if P.salvarCfg then pcall(P.salvarCfg) end
    end,
    aviso = function(v) if P.aviso then pcall(P.aviso, tostring(v or ""), 8) end end,
    avisoAzul = function(v) if P.avisoAzul then pcall(P.avisoAzul, tostring(v or ""), 8) end end,
}

-- O cliente e o dono do servidor? (single/host local, mesma maquina do servidor ou uid autorizado). Amigo remoto: nao.
local function souDono()
    local SC = P.servcmd
    if SC and SC.souDono then local ok, r = pcall(SC.souDono); if ok then return r == true end end
    return true
end
local function soHost()
    if P.aviso then pcall(P.aviso, P.T("Only the host can change server settings"), 4) end
    return false
end
local function overlayReady()
    if not P.ui or not P.ui.pronto then return false end
    local ok, ready = pcall(P.ui.pronto, true)
    return ok and ready==true
end
local function aplicar(linha)
    linha = tostring(linha):gsub("\r", "")
    local verb, k, v = linha:match("^(%S+)%s*(%S*)%s*(.-)%s*$")
    if not verb then return end
    if verb == "call" then
        if k and k ~= "" and B.acoes[k] then pcall(B.acoes[k], v) end
    elseif verb == "menu" then
        B.menuAberto = (k == "1")
        if P.ui and P.ui.modoEntrada then
            if k == "1" then
                if overlayReady() then pcall(P.ui.modoEntrada, true, true) end
            else
                pcall(P.ui.modoEntrada, false, true)
            end
        end
    elseif verb == "set" and k and k ~= "" then
        if P.cfg then
            -- parametros do mundo/servidor (cerco, qol_base/area da base, coletor, mundo, mercy, drops_chefe): so o host muda
            local SC = P.servcmd
            if SC and SC.soDonoChaves and SC.soDonoChaves[k] and not souDono() then
                soHost()
                return
            end
            P.cfg[k] = conv(v or "")
            -- keys that need an immediate side effect on the client (not only a config write)
            if (k == "luzTam" or k == "luz" or k == "luzGod" or k == "luzDivine" or k == "mimog") and P.luzMudou then pcall(P.luzMudou) end
            if k == "mercy" and P.estatuas then P.estatuas.forcar = true end   -- reapply NonKilling on player/pal right away (same as F8 / call mercy)
            if k == "qol_base" then
                if P.qolBaseDefinir then pcall(P.qolBaseDefinir, P.cfg[k] == true) end   -- rename PalSchema json + apply to live bases
            end
            if k:sub(1, 4) == "mapa" and P.mapa and P.mapa.refazer then pcall(P.mapa.refazer) end
            if k == "cursor" and P.ui and P.ui.cursorAplicar then pcall(P.ui.cursorAplicar) end
            if P.salvarCfg then pcall(P.salvarCfg) end
            if P.servcmd and P.servcmd.cfgServidor and P.servcmd.cfgServidor[k] and P.servcmd.enviar and souDono() then
                pcall(P.servcmd.enviar, "cfg " .. k .. " " .. tostring(P.cfg[k]))
            end
        end
    end
end

local function drenar()
    local s = readFile(CMD)
    if not s or s == "" then return end
    writeFile(CMD, "")
    for linha in s:gmatch("[^\r\n]+") do pcall(aplicar, linha) end
end

local function esc(v)
    local tv = type(v)
    if tv == "string" then
        return '"' .. v:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
    elseif tv == "number" then
        if v ~= v then return "0" end
        return tostring(v)
    elseif tv == "boolean" then
        return v and "true" or "false"
    end
    return "null"
end

local CHAVES = { "elixir", "escala", "luz", "luzTam", "olho", "almaPasso", "almaLiga", "cursor", "controle", "mundo", "cerco", "qol_viagem", "qol_base", "mercy", "mimog", "drops_chefe", "luzGod", "luzDivine", "reviveHud", "reviveHudPos", "coletor", "idioma", "mapa", "mapaEsconder", "mapaZoom", "mapaTam", "mapaLado", "mapaAltura", "mapaIntervalo" }

-- ------------------------------------------------------------------ overlay ImGui: rich state (info.ext) + acoes
local extCache, extT, extGer = "", -10, nil
local function jb(v) return v and "true" or "false" end
local function jnum(v)
    v = tonumber(v) or 0
    if v ~= v or v == math.huge or v == -math.huge then return "0" end
    local s = string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", "")
    return (s == "" or s == "-") and "0" or s
end
local function jstr(v) return esc(tostring(v == nil and "" or v)) end
local function jlist(list, fn)
    local o = {}
    for i = 1, #(list or {}) do o[#o + 1] = fn(list[i], i) end
    return "[" .. table.concat(o, ",") .. "]"
end
local function sg(v, fn) local ok, r = pcall(fn); if ok and r ~= nil then return r end; return v end
local function tr(s) if P.T and type(s) == "string" then local ok, r = pcall(P.T, s); if ok and type(r) == "string" then return r end end return s end
local function agora() return (P.agora and P.agora()) or os.time() end

local shop = {seq=0, slots={capacete=true,traje=true,asas=true,fullskin=true}}
local shopOK,ownerShop=pcall(require,"reborn_owner_shop")
local function shopState(S,cat)
    if shopOK and shop.remote then
        local result=ownerShop.poll(S)
        if result then shop.msg=result end
    end
    local extra = ',"shop":true,"shopMsg":' .. jstr(shop.msg or "")
    if not B.menuAberto or not shop.open or shop.open~=cat then return extra end
    local offers = S.bloqueadas(cat)
    local balance = S.ouro()
    if shop.remote then
        balance=-1
        if shopOK then offers,balance=ownerShop.view(S,cat,offers) end
    end
    local items = jlist(offers,function(e)
        return '{"id":'..jstr(e[1])..',"n":'..jstr(tr(e[3] or e[1]))..'}'
    end)
    return extra..',"shopCat":'..jstr(cat)..',"ticket":'..jnum(shop.seq)..',"balance":'..jnum(balance or -1)
        ..',"randomPrice":'..jnum(S.PRECO_RANDOM)..',"pickPrice":'..jnum(S.PRECO_SKIN)..',"offers":'..items
end

-- Presentation only: one new short label; honor active language without shipping nine dictionaries.
local stackLabel = { en = "stackables", ru = "выход в стопку", ["pt-BR"] = "produção empilhável",
    es = "producción apilable", fr = "production empilable", de = "stapelbare Ausgabe",
    ja = "スタック品の生産数", ko = "중첩 아이템 생산량", ["zh-Hans"] = "可堆叠产量", ["zh-Hant"] = "可堆疊產量" }
local function masteryText(M, id, d)
    local effect = tr(d.efeito or "")
    local field = id == "fazenda" or id == "rancho"
    local craft = id == "cozinha" or id == "criacao"
    local lang = P.i18n and P.i18n.codigo or "en"
    if type(lang) ~= "string" then lang = "en" end
    local locale = stackLabel[lang] and lang or lang:match("^[^-]+")
    local q
    if field or craft then
        local v = sg(nil, function() return M.qtd(id) end)
        q = type(v) == "number" and math.tointeger(v) or nil
        if q and q < 0 then q = nil end
    end
    if field then
        if not q then return "—", effect end
        local mult = "×" .. tostring(1 + q)
        if q == 0 then return mult, effect end
        if id == "rancho" then effect = effect .. " · " .. (locale == "ru" and "золото" or tr("Gold")) .. ": " .. mult .. " +" .. tostring(200 * q) end
        return mult .. " +" .. tostring(2 * q), effect
    end
    local bonus = sg("", function() return d.reducaoMax and ("-" .. tostring(math.floor((M.reducao(id) or 0) * 10) / 10) .. "%") or ("+" .. tostring(math.floor((M.bonus(id) or 0) * 10) / 10) .. "%") end)
    if craft and q then
        -- Both values fit the legacy Russian 40-character effect field as well as native Atlas.
        if locale == "ru" then effect = id == "cozinha" and "длительность эффекта" or "скорость крафта" end
        local label = stackLabel[locale] or stackLabel.en
        effect = effect .. " · " .. label .. " " .. (id == "cozinha" and ("+" .. tostring(q)) or ("×" .. tostring(1 + q)))
    end
    return bonus, effect
end

function B.ext()
    local now = agora()
    local ttl = B.menuAberto and 0.45 or 1.6     -- menu fechado: recalcula o estado completo com menos frequencia (custo na thread do jogo)
    if extCache ~= "" and extGer == P.geracao and now - extT < ttl then return extCache end
    local out = {}
    -- world & sieges
    do
        local W, S = P.mundo, P.cerco
        local av = sg(nil, function() return P.cercoAviso and P.cercoAviso() end)
        out[#out + 1] = '"world":{"esc":' .. jnum(sg(0, function() return W and W.escalados or 0 end)) ..
            ',"msg":' .. jstr(tr(sg("", function() return S and S.msg or "" end))) ..
            ',"aviso":' .. jb(av ~= nil) .. ',"custo":' .. jnum(av and av.custo or 0) ..
            ',"temTempo":' .. jb(P.tempo ~= nil) .. ',"mercy":' .. jb(sg(false, function() return P.cfg.mercy == true end)) .. '}'
    end
    -- palbox batch (lote.lua)
    do
        local L = P.lote
        if L then
            local c = L.confirma
            local lin = "[]"
            if c and type(c.linhas) == "table" then lin = jlist(c.linhas, function(s)
                if type(s) == "table" then
                    if s.texto then return jstr(tr(tostring(s.texto))) end
                    local falta = s.falta and ("  (не хватает " .. tostring((s.qtd or 0) - (s.tem or 0)) .. ")") or ""
                    return jstr(string.format("%s: %d / %d%s", tr(tostring(s.nome or "?")), s.tem or 0, s.qtd or 0, falta))
                end
                return jstr(tostring(s))
            end) end
            out[#out + 1] = '"lote":{"ativo":' .. jb(L.ativo) .. ',"msg":' .. jstr(tr(L.msg or "")) .. ',"fonte":' .. jstr(L.fonte or "pagina") ..
                ',"qtd":' .. jnum(L.qtd or 0) .. ',"pagina":' .. jnum(L.pagina or 1) .. ',"passo":' .. jnum(L.estPasso or 0) ..
                ',"conf":' .. jb(c ~= nil) .. ',"ctit":' .. jstr(tr(c and c.titulo or "")) .. ',"cpals":' .. jnum(c and c.pals or 0) .. ',"clinhas":' .. lin .. '}'
        end
    end
    -- bases
    do
        local Bs = P.bases
        if Bs then
            local a = sg(nil, function() return Bs.atual() end)
            local lista = sg({}, function() return Bs.perfis() end) or {}
            local rev = P.rev
            local rc = rev and rev.confirma
            local arr = jlist(lista, function(p)
                local nf, np = 0, 0
                for _, x in ipairs(p.pals or {}) do np = np + 1; if x.fixo then nf = nf + 1 end end
                local aqui = (a and (p.baseId == nil or p.baseId == a.id)) and true or false
                return '{"n":' .. jstr(sg("Профиль", function() return Bs.textoSeguro(p.nome, "Профиль") end)) .. ',"pals":' .. np .. ',"fix":' .. nf .. ',"aqui":' .. jb(aqui) .. '}'
            end)
            local rtxt = ""
            if rc then rtxt = string.format("%s: Палов %d, зелий %d, воскрешений %d", tostring(rc.onde or ""), #(rc.lista or {}), rc.tem or 0, rc.vai or 0) end
            out[#out + 1] = '"bases":{"has":' .. jb(a ~= nil) .. ',"atual":' .. jstr(a and a.nome or "") .. ',"pals":' .. jnum(a and a.pals or 0) .. ',"max":' .. jnum(a and a.max or 0) ..
                ',"revAtivo":' .. jb(rev and rev.ativo) .. ',"revConf":' .. jb(rc ~= nil) .. ',"revTxt":' .. jstr(rtxt) .. ',"lista":' .. arr .. '}'
        end
    end
    -- collector
    do
        local C = P.coletor
        if C then
            local nivel = sg(0, function() return C.nivel() end)
            local limite, mult = sg(0, function() return C.faixa(nivel) end)
            local limTxt = (limite == math.huge or limite == nil) and "∞" or tostring(limite)
            local tem = sg(0, function() return (P.itemContar({ Money = true }) or {}).Money or 0 end)
            local prox = (nivel < #C.FAIXAS) and C.FAIXAS[nivel + 1][4] or 0
            local s = C.stats or {}
            local routeUI=sg({},function() return P.servcmd.estadoRotasUI() end)
            local gs = jlist(C.GRUPOS, function(g)
                local d=routeUI.routes and routeUI.routes[g.id]
                if routeUI.mode=="local" then d=sg(nil,function() return C.destino(g.id) end) end
                d=d or (P.cfg.idioma=="ru" and "Сервер не подтвердил" or "Not confirmed by server")
                local tot = s.grupos and s.grupos[g.id] or 0
                return '{"id":' .. jstr(g.id) .. ',"nome":' .. jstr(tr(g.nome)) .. ',"desc":' .. jstr(tr(g.desc)) .. ',"dest":' .. jstr(tr(C.DESTINO_NOME[d] or d)) .. ',"padrao":' .. jstr(C.padrao(g.id)) .. ',"tot":' .. jnum(tot) .. '}'
            end)
            out[#out + 1] = '"col":{"routeMode":' .. jstr(routeUI.mode or "waiting") .. ',"routeStamp":' .. jnum(routeUI.stamp or 0) .. ',"on":' .. jb(C.ligado()) .. ',"nivel":' .. jnum(nivel) .. ',"max":' .. jnum(#C.FAIXAS) .. ',"lim":' .. jstr(limTxt) .. ',"mult":' .. jstr(string.format("%.2f", mult or 1)) ..
                ',"ouro":' .. jstr(tostring(tem)) .. ',"preco":' .. jstr(tostring(prox)) .. ',"bases":' .. jnum(s.bases or 0) .. ',"baus":' .. jnum(s.baus or 0) .. ',"cand":' .. jnum(s.candidatos or 0) ..
                ',"itens":' .. jnum(s.itens or 0) .. ',"uItens":' .. jnum(s.ultimoItens or 0) .. ',"ms":' .. jnum(s.ultimoMs or 0) .. ',"grupos":' .. gs .. '}'
        end
    end
    -- evolution (graus.lua EV)
    do
        local d = sg(nil, function() return P.evoDados and P.evoDados() end)
        if d then
            local pals = jlist(d.pals, function(p)
                return '{"species":' .. jstr(p.species or "") .. ',"n":' .. jstr(p.n) .. ',"lvl":' .. jnum(p.lvl) .. ',"ps":' .. jlist(p.ps, function(x) return jstr(tr(x)) end) .. '}'
            end)
            out[#out + 1] = '"evo":{"qE":' .. jnum(d.qE) .. ',"qR":' .. jnum(d.qR) .. ',"pal":' .. jnum(d.pal) .. ',"slot":' .. jnum(d.slot) .. ',"pend":' .. jb(d.pend) .. ',"ptext":' .. jstr(tr(d.ptext)) ..
                ',"msg":' .. jstr(tr(d.msg)) .. ',"solto":' .. jb(d.solto) .. ',"cur":' .. jstr(tr(d.curNome)) .. ',"next":' .. jstr(tr(d.nextNome)) .. ',"nextCusto":' .. jnum(d.nextCusto) ..
                ',"alvo":' .. jstr(tr(d.alvoNome)) .. ',"rank":' .. jnum(d.curRank) .. ',"pals":' .. pals .. '}'
        end
    end
    -- mastery
    do
        local M = P.maestria
        if M and M.D and M.D.ordem then
            local arr = jlist(M.D.ordem, function(id)
                local dd = M.D.maestrias[id] or {}
                local niv = sg(0, function() return M.nivel(id) end)
                local cur = sg(0, function() return M.curva(id) end)
                local x = sg(0, function() return M.xpAtual(id) end)
                local prox = sg(nil, function() return M.proximo(id) end)
                local curT = sg(0, function() return cur[niv] or 0 end)   -- XP total do inicio do nivel atual (barra: (xp-cur)/(prox-cur))
                local bonus, effect = masteryText(M, id, dd)
                return '{"id":' .. jstr(id) .. ',"n":' .. jstr(P.T and P.T(dd.nome or id) or (dd.nome or id)) .. ',"lv":' .. jnum(niv) .. ',"max":' .. jnum(#cur) ..
                    ',"xp":' .. jnum(x) .. ',"cur":' .. jnum(curT) .. ',"prox":' .. jnum(prox or 0) .. ',"total":' .. jnum(cur[#cur] or 0) ..
                    ',"bonus":' .. jstr(bonus) ..
                    ',"ef":' .. jstr(effect) .. '}'
            end)
            out[#out + 1] = '"maest":{"lista":' .. arr .. '}'
        end
    end
    -- surgery table (busca.lua)
    do
        local d = sg(nil, function() return P.cirDados and P.cirDados() end)
        if d then
            local pals = jlist(d.pals, function(p) return '{"species":' .. jstr(p.species or "") .. ',"n":' .. jstr(p.n) .. ',"ps":' .. jlist(p.ps, function(x) return jstr(tr(x)) end) .. '}' end)
            local itens = jlist(d.itens, function(it) return '{"id":' .. jstr(it.id or "") .. ',"n":' .. jstr(tr(it.nome or "?")) .. ',"preco":' .. jnum(it.preco) .. ',"on":' .. jb(it.on) .. '}' end)
            out[#out + 1] = '"cir":{"pals":' .. pals .. ',"itens":' .. itens .. ',"pag":' .. jnum(d.pag) .. ',"pags":' .. jnum(d.pags) .. ',"pend":' .. jb(d.pend) ..
                ',"ptext":' .. jstr(tr(d.ptext)) .. ',"msg":' .. jstr(tr(d.msg)) .. ',"selPal":' .. jnum(d.selPal) .. ',"selSlot":' .. jnum(d.selSlot) ..
                ',"solto":' .. jb(d.solto) .. ',"cur":' .. jstr(tr(d.cur)) .. ',"precoRem":' .. jnum(d.precoRem) .. ',"nivel":' .. jnum(d.nivel) .. ',"gold":' .. jnum(d.gold) .. '}'
        end
    end
    -- pal search (busca.lua)
    do
        local d = sg(nil, function() return P.buscaDados and P.buscaDados() end)
        if d then
            local fontes = jlist(d.fontes, function(f) return '{"id":' .. jstr(f.id) .. ',"rot":' .. jstr(tr(f.rot)) .. '}' end)
            local grupos = jlist(d.grupos, function(g) return '{"n":' .. jstr(tr(g.n)) .. ',"pals":' .. jnum(g.pals) .. '}' end)
            local res = jlist(d.res, function(r) return '{"n":' .. jstr(r.n) .. ',"lvl":' .. jnum(r.lvl) .. ',"lugar":' .. jstr(tr(r.lugar)) .. '}' end)
            local det = "null"
            if d.det then
                det = '{"n":' .. jstr(d.det.n) .. ',"lvl":' .. jnum(d.det.lvl) .. ',"lugar":' .. jstr(tr(d.det.lugar)) .. ',"hp":' .. jnum(d.det.hp) .. ',"atk":' .. jnum(d.det.atk) .. ',"def":' .. jnum(d.det.def) ..
                    ',"work":' .. jnum(d.det.work) .. ',"pass":' .. jstr(tr(d.det.pass)) .. '}'
            end
            out[#out + 1] = '"busca":{"ocupado":' .. jb(d.ocupado) .. ',"msg":' .. jstr(tr(d.msg)) .. ',"fonte":' .. jstr(d.fonte) .. ',"fontes":' .. fontes .. ',"grupos":' .. grupos ..
                ',"resN":' .. jnum(d.resN) .. ',"res":' .. res .. ',"det":' .. det .. ',"filtros":' .. jnum(d.filtros) .. ',"gmsg":' .. jstr(tr(d.gmsg)) .. '}'
        end
    end
    -- wardrobe (skin_asa.lua P.skinAsa)
    do
        local S = P.skinAsa
        if S and S.grupos then
            local cat = sg("capacete", function() return S.cat or "capacete" end)
            if cat == "fullskin" then cat = "fullskin" end
            local g = S.grupos[cat]
            local function shown() if cat=="fullskin" and S.rebornSelectedFullskin then return S.rebornSelectedFullskin() end;return S.sel and S.sel[cat] end
            local skins = "[]"
            if g and type(g.skins) == "table" then
                skins = jlist(g.skins, function(e)
                    local lib = sg(false, function() return S.liberada(e[1]) end)
                    local cur = sg(false, function() return shown() == e[1] end)
                    return '{"id":' .. jstr(e[1]) .. ',"n":' .. jstr(tr(e[2])) .. ',"lib":' .. jb(lib) .. ',"on":' .. jb(cur) .. '}'
                end)
            end
            local presets = {}
            for n = 1, 6 do
                local pr = sg(nil, function() return S.presets and S.presets[n] end)
                local c = 0; if pr then for _ in pairs(pr) do c = c + 1 end end
                presets[n] = '{"n":' .. jstr(tr(sg("Пресет " .. n, function() return S.nomePreset(n) end))) .. ',"cnt":' .. c .. '}'
            end
            out[#out + 1] = '"asas":{"cat":' .. jstr(cat) .. ',"cur":' .. jstr(sg("", function() return shown() or "" end)) .. ',"skins":' .. skins .. sg('',function() return shopState(S,cat) end) .. ',"presets":[' .. table.concat(presets, ",") .. ']}'
        end
    end
    -- quests
    do
        local Q = P.quests
        if Q then
            sg(nil, function() Q.atualizarContagens(); return true end)
            local mt, mw, mj = sg(1, function() return Q.multXP() end)
            local at = sg({}, function() return Q.ativas() end) or {}
            local arr = jlist(at, function(q, i)
                local pode = false
                if q.item and Q.cont and Q.cont.m then pode = ((Q.cont.m[q.item] or 0) >= (q.alvo or 0)) end
                if q.tipo == "mercado" then pode = ((q.prog or 0) >= (q.alvo or 0)) end
                local rk = sg("?", function() return Q.D and Q.D.RANKS and Q.D.RANKS[q.rank] and Q.D.RANKS[q.rank].id end)
                local prog = ""
                if q.item then prog = string.format("%d / %d", sg(0, function() return Q.cont.m[q.item] or 0 end), q.alvo or 0)
                else prog = string.format("%d / %d", q.prog or 0, q.alvo or 0) end
                local serial, generation = tonumber(q.n), tonumber(P.geracao)
                local token = serial and generation and serial > 0 and serial % 1 == 0
                    and generation >= 1 and generation % 1 == 0
                    and string.format("%.0f:%.0f", generation, serial) or ""
                return '{"i":' .. i .. ',"token":' .. jstr(token) .. ',"rk":' .. jstr(rk or "?") .. ',"esp":' .. jb(q.esp) .. ',"t":' .. jstr(tr(sg("", function() return Q.titulo(q) end))) ..
                    ',"d":' .. jstr(tr(sg("", function() return Q.descricao(q) end))) .. ',"r":' .. jstr(tr(sg("", function() return Q.textoRecompensa(q) end))) ..
                    ',"prog":' .. jstr(prog) .. ',"resta":' .. jnum(q.resta or 0) .. ',"pode":' .. jb(pode) .. ',"item":' .. jb(q.item ~= nil or q.tipo == "mercado") .. '}'
            end)
            out[#out + 1] = '"quests":{"lv":' .. jnum(sg(0, function() return Q.nivel() end)) .. ',"feitas":' .. jnum(sg(0, function() return Q.feitas() end)) ..
                ',"prog":' .. jnum(sg(0, function() return Q.progressoNivel() end)) .. ',"serie":' .. jnum(sg(0, function() return Q.serie() end)) ..
                ',"tier":' .. jnum(sg(1, function() return Q.tier() end)) .. ',"xp":' .. jstr(string.format("%.2f", mt or 1)) .. ',"prox":' .. jnum(sg(0, function() return Q.proximaEm() end)) ..
                ',"ativas":' .. arr .. '}'
        end
    end
    -- world conquerer / awakening / rank
    do
        local C = P.conquerer
        if C then
            local e = sg(nil, function() return C.estado() end)
            local awake = sg(false, function() return C.awakened() end)
            local stars = sg(0, function() return tonumber(P.loteTotalItem and P.loteTotalItem("PWE_AwakeningStar") or 0) or 0 end)
            local habs = {}
            for _, h in ipairs({ { "Возрождение", "mercy_player" }, { "Возрождение Палов", "mercy_pal" }, { "Перезарядка", "cooldown" }, { "Сдача заданий", "quest_delivery" } }) do
                local lv = sg(0, function() return C.nivelHabilidade(h[2]) end)
                local custo = sg(0, function() return ({ 1, 9, 15 })[lv + 1] or 0 end)
                local extra = ""
                if (h[2] == "mercy_player" or h[2] == "mercy_pal") and lv > 0 then extra = sg("", function() return string.format("%d/%d", C.mercyCargas(h[2]), lv) end)
                elseif h[2] == "quest_delivery" and lv > 0 then extra = "+" .. (lv * 33) .. "%" end
                habs[#habs + 1] = '{"id":' .. jstr(h[2]) .. ',"n":' .. jstr(h[1]) .. ',"lv":' .. jnum(lv) .. ',"custo":' .. jnum(custo) .. ',"extra":' .. jstr(extra) .. '}'
            end
            local cat = jlist(sg({}, function() return C.catalogoResumo() end), function(c) return '{"n":' .. jstr(tr(c[1])) .. ',"f":' .. jnum(c[2]) .. ',"t":' .. jnum(c[3]) .. '}' end)
            local players = jlist(sg({}, function() return C.jogadoresMundo and C.jogadoresMundo() end), function(j)
                return '{"n":' .. jstr(j.nome or "?") .. ',"lvl":' .. jnum(j.nivel or 0) .. ',"eu":' .. jb(j.eu) .. '}'
            end)
            out[#out + 1] = '"conq":{"lv":' .. jnum(sg(0, function() return C.nivel() end)) .. ',"lvReal":' .. jnum(sg(0, function() return C.nivelReal() end)) ..
                ',"xp":' .. jnum(e and e.xp or 0) .. ',"pontos":' .. jnum(e and e.pontos or 0) .. ',"livres":' .. jnum(e and e.livres or 0) .. ',"bloq":' .. jb(e and e.bloqueado) ..
                ',"compl":' .. jnum(sg(0, function() return C.completude() end)) .. ',"awake":' .. jb(awake) .. ',"stars":' .. jnum(stars) ..
                ',"revHud":' .. jb(sg(false, function() return P.cfg.reviveHud == true end)) .. ',"revPos":' .. jstr(P.cfg.reviveHudPos or "esquerda") ..
                ',"hab":[' .. table.concat(habs, ",") .. '],"cat":' .. cat .. ',"players":' .. players .. '}'
        end
    end
    extCache, extT, extGer = "{" .. table.concat(out, ",") .. "}", now, P.geracao
    return extCache
end

B.acoes.tempo = function(v) if not souDono() then return soHost() end; if P.tempo then local f = P.tempo[tostring(v or "")] if f then pcall(f) end end end
B.acoes.cercoCancel = function() if not souDono() then return soHost() end; if P.cercoCancelar then pcall(P.cercoCancelar) end end
B.acoes.cercoJa = function() if not souDono() then return soHost() end; if P.cercoJa then pcall(P.cercoJa) end end
B.acoes.cercoClemencia = function() if not souDono() then return soHost() end; if P.cercoClemencia then pcall(P.cercoClemencia) end end
B.acoes.cercoStart = function() if not souDono() then return soHost() end; if P.cercoChamar then pcall(P.cercoChamar) end end
B.acoes.cercoBosses = function() if not souDono() then return soHost() end; if P.cercoChefes then pcall(P.cercoChefes) end end
B.acoes.mercy = function()
    if not souDono() then return soHost() end
    if P.mercyAlternar then pcall(P.mercyAlternar) else P.cfg.mercy = not P.cfg.mercy end
    if P.salvarCfg then pcall(P.salvarCfg) end
end
-- Palbox batch
B.acoes.loteFonte = function(v) if P.lote then P.lote.fonte = (v == "equipe") and "equipe" or "pagina" end end
B.acoes.lotePagina = function(v)
    local L = P.lote; if not L then return end
    local d = tonumber(v) or 0
    if d == 0 then L.pagina = 1 else L.pagina = math.min(32, math.max(1, (tonumber(L.pagina) or 1) + d)) end
end
B.acoes.loteQtd = function(v)
    local L = P.lote; if not L then return end
    local mx = (L.fonte == "equipe") and 5 or 60
    if tostring(v) == "all" then L.qtd = 0 else L.qtd = math.min(mx, math.max(0, (tonumber(L.qtd) or 0) + (tonumber(v) or 0))) end
end
B.acoes.lotePasso = function(v) if P.lote then P.lote.estPasso = tonumber(v) or 0 end end
B.acoes.lotePedir = function(v)
    local tipo, alvo = tostring(v or ""):match("^(%S+)%s*(%S*)$")
    if not tipo or not P.lotePedir then return end
    if tipo == "nivel" then P.lotePedir("nivel", tonumber(alvo) or 50) else P.lotePedir(tipo) end
end
B.acoes.loteOk = function() if P.loteConfirmar then pcall(P.loteConfirmar) end end
B.acoes.loteNo = function() if P.loteCancelar then pcall(P.loteCancelar) end end
B.acoes.loteStop = function() if P.loteParar then pcall(P.loteParar) end end
-- bases
local function noJogo(fn) if P.noJogo then pcall(P.noJogo, fn) else pcall(fn) end end
B.acoes.baseSave = function() local Bs = P.bases; if Bs then noJogo(function() Bs.salvarNovo(nil) end) end end
B.acoes.baseLoad = function(v) local Bs = P.bases; local i = tonumber(v); if Bs and i then noJogo(function() Bs.carregar(i) end) end end
B.acoes.baseClone = function(v) local Bs = P.bases; local i = tonumber(v); if Bs and i then noJogo(function() Bs.clonar(i) end) end end
B.acoes.baseUpdate = function(v) local Bs = P.bases; local i = tonumber(v); if Bs and i then noJogo(function() Bs.atualizar(i) end) end end
B.acoes.baseDelete = function(v) local Bs = P.bases; local i = tonumber(v); if Bs and i then pcall(Bs.apagar, i) end end
B.acoes.baseRevive = function() if P.rev then pcall(P.rev.pedir, "base") end end
B.acoes.revOk = function() if P.rev then pcall(P.rev.confirmar) end end
B.acoes.revNo = function() if P.rev then pcall(P.rev.cancelar) end end
-- collector
B.acoes.colToggle = function()
    if not souDono() then return soHost() end
    local C = P.coletor; if not C then return end
    C.alternar(); if P.salvarCfg then pcall(P.salvarCfg) end
    if P.servcmd and P.servcmd.enviar then pcall(P.servcmd.enviar, "cfg coletor " .. tostring(P.cfg.coletor ~= false)) end
end
B.acoes.colBuy = function() if not souDono() then return soHost() end; local C = P.coletor; if C then pcall(C.comprar) end end
B.acoes.colDest = function(v)
    local C,sc=P.coletor,P.servcmd
    if C and v then C.ciclarDestino(tostring(v)); if (not sc or sc.autoridade()==true) and P.salvarCfg then pcall(P.salvarCfg) end end
    extT=-10
end
B.acoes.colReset = function()
    local C,sc=P.coletor,P.servcmd
    if C then C.restaurarDestinos(); if (not sc or sc.autoridade()==true) and P.salvarCfg then pcall(P.salvarCfg) end end
    extT=-10
end
-- evolution
B.acoes.evoSel = function(v)
    local pi, sl = tostring(v or ""):match("^(%d+)%s*(%d+)")
    if pi and P.evoSel then P.evoSel(tonumber(pi), tonumber(sl)) end
end
B.acoes.evoAcao = function(v) if P.evoAcao then pcall(P.evoAcao, tostring(v or "")) end end
B.acoes.evoOk = function() if P.evoOk then pcall(P.evoOk) end end
B.acoes.evoCancel = function() if P.evoCancel then pcall(P.evoCancel) end end
-- surgery
B.acoes.cirSel = function(v)
    local pi, sl = tostring(v or ""):match("^(%d+)%s*(%d+)")
    if pi and P.cirSel then P.cirSel(tonumber(pi), tonumber(sl)) end
end
B.acoes.cirPick = function(v) if P.cirPick and v then pcall(P.cirPick, tostring(v)) end end
B.acoes.cirRemove = function() if P.cirRemove then pcall(P.cirRemove) end end
B.acoes.cirOk = function() if P.cirOk then pcall(P.cirOk) end end
B.acoes.cirCancel = function() if P.cirCancel then pcall(P.cirCancel) end end
B.acoes.cirPag = function(v) if P.cirPag then pcall(P.cirPag, tonumber(v) or 0) end end
-- search
B.acoes.buscaScan = function() if P.buscaScan then pcall(P.buscaScan) end end
B.acoes.buscaFonte = function(v) if P.buscaFonte and v then pcall(P.buscaFonte, tostring(v)) end end
B.acoes.buscaClear = function() if P.buscaClear then pcall(P.buscaClear) end end
B.acoes.buscaPick = function(v) if P.buscaPick then pcall(P.buscaPick, tonumber(v) or 0) end end
B.acoes.buscaDetClose = function() if P.buscaDetClose then pcall(P.buscaDetClose) end end
B.acoes.grupoSave = function() local Bs = P.bases; if Bs and Bs.grupoSalvar then noJogo(function() Bs.grupoSalvar(nil) end) end end
B.acoes.grupoLoad = function(v) local Bs = P.bases; local i = tonumber(v); if Bs and i then noJogo(function() Bs.grupoCarregar(i) end) end end
B.acoes.grupoUpdate = function(v) local Bs = P.bases; local i = tonumber(v); if Bs and i then noJogo(function() Bs.grupoAtualizar(i) end) end end
B.acoes.grupoDelete = function(v) local Bs = P.bases; local i = tonumber(v); if Bs and i then noJogo(function() Bs.grupoApagar(i) end) end end
-- wardrobe
B.acoes.shopOpen = function(cat)
    shop.seq=shop.seq+1
    shop.open=shop.slots[cat] and cat or nil
    shop.remote=true
    shop.msg=nil
    if shop.open then
        local seq=shop.seq
        noJogo(function()
            if seq~=shop.seq or not B.menuAberto then return end
            if P.servcmd and P.servcmd.autoridade()==true then shop.remote=false;return end
            shop.msg=shopOK and "Связь с сервером…" or "Сетевая покупка недоступна на этом клиенте"
            if shopOK then
                local S=P.skinAsa
                local first=S.bloqueadas(cat)[1]
                local id=cat=="fullskin" and "PWE_SayaPearlGold" or (first and first[1])
                shop.msg=ownerShop.start(cat,id or "*",id and S.PRECO_SKIN or S.PRECO_RANDOM,false,S)
            end
        end)
    end
    extT=-10
end
B.acoes.shopBuy = function(args)
    local ticket,cat,price,id=tostring(args):match("^(%d+) (%w+) (%d+) (%S+)$")
    if not B.menuAberto or not cat or shop.open~=cat or tonumber(ticket)~=shop.seq then return end
    shop.seq=shop.seq+1
    local seq=shop.seq
    shop.msg="Проверяем покупку…"
    noJogo(function()
        if seq~=shop.seq or not B.menuAberto then return end
        local function buy()
            local S=P.skinAsa
            if (S.cat or "capacete")~=cat then return "Категория изменилась" end
            local random=id=="*"
            local cost=random and S.PRECO_RANDOM or S.PRECO_SKIN
            if not cost or cost<=0 or cost~=tonumber(price) then return "Цена изменилась" end
            if shop.remote or not P.servcmd or P.servcmd.autoridade()~=true then
                if not shopOK then return "Сетевая покупка недоступна на этом клиенте" end
                if not shop.remote then return "Заново открой магазин" end
                return ownerShop.start(cat,id,cost,true,S)
            end
            local allowed=false
            for _,e in ipairs(S.bloqueadas(cat)) do
                if (random or e[1]==id) and S.liberada(e[1])==false then allowed=true;break end
            end
            if not allowed then return "Скин недоступен" end
            local gold=S.ouro()
            if not gold or gold<cost then return "Недостаточно золота в рюкзаке" end
            local ok,msg,status=S.comprar({tipo=random and "random" or "skin",gn=cat,id=id,preco=cost})
            if status=="pending" then return "Результат не подтверждён. Не повторяйте покупку." end
            if status=="unavailable" then return "Сохранение покупки недоступно." end
            if status=="recovery" then return "Нужна проверка сохранённых скинов. Золото не списано." end
            if status=="owned" then return "Этот скин уже открыт." end
            if status=="reopen" then return "Скин записан. Список пока не обновился." end
            if not ok then return "Покупка не выполнена" end
            return "Открыто  "..tr((msg or ""):gsub("^Unlocked: ",""))
        end
        local ok,result=pcall(buy)
        shop.msg=ok and result or "Проверь баланс и гардероб"
        extT=-10
    end)
end

B.acoes.asasCat = function(v) local S = P.skinAsa; if S and v then S.cat = tostring(v) end end
B.acoes.asasPick = function(v)
    local S = P.skinAsa
    local gn, id = tostring(v or ""):match("^(%S+)%s*(%S*)$")
    if S and gn then
        if id == "" or id == "-" then S.escolher(gn, nil) else S.escolher(gn, id) end
    end
end
B.acoes.asasOff = function(v) local S = P.skinAsa; if S and v then S.escolher(tostring(v), nil) end end
B.acoes.preSave = function(v) local S = P.skinAsa; local n = tonumber(v); if S and n then pcall(S.salvarPreset, n) end end
B.acoes.preLoad = function(v) local S = P.skinAsa; local n = tonumber(v); if S and n then pcall(S.carregarPreset, n) end end
-- quests
-- F10 actions use opaque generation:quest-sequence, never a current slot.
-- Legacy index actions below remain for older paired UI binaries.
local function questByToken(v)
    if type(v) ~= "string" or #v > 32 or P.carregando then return nil end
    local g, n = v:match("^(%d+):(%d+)$")
    g, n = tonumber(g), tonumber(n)
    if not g or g ~= P.geracao or not n or n < 1 then return nil end
    local Q = P.quests
    if not Q then return nil end
    local at = sg({}, function() return Q.ativas() end) or {}
    local found
    for _, q in ipairs(at) do
        if tonumber(q.n) == n then
            if found then return nil end
            found = q
        end
    end
    if found and tonumber(found.resta) and tonumber(found.resta) > 0 then return Q, found end
end
B.acoes.questDeliverId = function(v)
    local Q, q = questByToken(v)
    if not (Q and (q.item or q.tipo == "mercado")) then return end
    local ok, result, _, status = pcall(Q.entregar, q)
    if q.tipo ~= "coletor" or q.esp or not P.avisoAzul then return end
    local ru = P.cfg and P.cfg.idioma == "ru"
    if ok and result == false and status == "collector_not_queued" then
        P.avisoAzul(ru and "Запрос на сдачу не удалось отправить. Проверьте соединение с сервером."
            or "Could not send the collector turn-in request. Check the server connection.", 8)
    elseif not ok and P.servcmd and P.servcmd.clienteRemoto and P.servcmd.clienteRemoto() == true then
        P.avisoAzul(ru and "Отправка не подтверждена. Проверьте задание и инвентарь перед повторной сдачей."
            or "Could not confirm dispatch. Check the quest and inventory before another turn-in.", 10)
    end
end
B.acoes.questAbandonId = function(v)
    local Q, q = questByToken(v)
    if Q then pcall(Q.abandonar, q) end
end
B.acoes.questDeliver = function(v)
    local Q = P.quests; local i = tonumber(v); if not (Q and i) then return end
    local at = sg({}, function() return Q.ativas() end) or {}
    if at[i] then pcall(Q.entregar, at[i]) end
end
B.acoes.questAbandon = function(v)
    local Q = P.quests; local i = tonumber(v); if not (Q and i) then return end
    local at = sg({}, function() return Q.ativas() end) or {}
    if at[i] then pcall(Q.abandonar, at[i]) end
end
-- conquerer
B.acoes.conqBuy = function(v) local C = P.conquerer; if C and v then pcall(C.comprarHabilidade, tostring(v)) end end
B.acoes.awaken = function() local C = P.conquerer; if C and C.ativarAwakening then pcall(C.ativarAwakening) end end

-- total de pals do jogador (Palbox + equipe + bases), com cache: varrer os slots custa caro para rodar a cada gravacao
local palsCache, palsQuando = nil, -1e9
local function contarPals()
    local now = agora()
    if palsCache ~= nil and now - palsQuando < 12 then return palsCache end
    palsQuando = now
    local total = 0
    local function conta(cont)
        if not P.valid(cont) then return end
        pcall(function()
            cont.SlotArray:ForEach(function(_, e)
                local sl = e:get()
                local h = P.valid(sl) and P.safe(function() return sl:GetHandle() end)
                local ip = P.valid(h) and P.safe(function() return h:TryGetIndividualParameter() end)
                if P.valid(ip) then total = total + 1 end
            end)
        end)
    end
    local ok = pcall(function()
        local ps = P.safe(function() return FindFirstOf("PalPlayerState") end)
        if not P.valid(ps) then return end
        local st = P.safe(function() return ps.PalStorage end)
        if not P.valid(st) then st = P.safe(function() return ps:GetPalStorage() end) end
        local box = P.valid(st) and P.safe(function() return st.TargetContainer end)
        conta(box)
        local util = P.safe(function() return StaticFindObject("/Script/Pal.Default__PalUtility") end)
        local pc = P.controle()
        local oh = P.valid(util) and P.valid(pc) and P.safe(function() return util:GetOtomoHolderComponent(pc) end)
        conta(P.valid(oh) and (P.safe(function() return oh:TryGetContainer() end) or P.safe(function() return oh.CharacterContainer end)))
        for _, camp in ipairs(P.safe(function() return FindAllOf("PalBaseCampModel") end) or {}) do
            local wd = P.valid(camp) and P.safe(function() return camp.WorkerDirector end)
            conta(P.valid(wd) and P.safe(function() return wd.CharacterContainer end))
        end
    end)
    if ok and total > 0 then palsCache = total end
    return palsCache
end

local function escrever()
    local c = P.cfg or {}
    local parts = {}
    for i = 1, #CHAVES do
        local k = CHAVES[i]
        local v = c[k]
        -- qol.lua treats nil as ON (ligado() = P.cfg["qol_"..k] ~= false); publish the effective value so the overlay switch matches reality
        if k == "qol_viagem" or k == "qol_base" then v = (v ~= false) end
        parts[#parts + 1] = '"' .. k .. '":' .. esc(v)
    end
    local nivel = nil
    if P.nivelJogador then local ok, r = pcall(P.nivelJogador); if ok then nivel = r end end
    local pronto = overlayReady()
    local pals = nil
    if pronto and nivel then
        if P.palbox and P.palbox.total then local ok, r = pcall(P.palbox.total); if ok then pals = r end end
        if pals == nil then pals = contarPals() end
    end
    local cont = { 0, 0, 0 }
    local totLuz = 0
    local lg = (P.cfg and type(P.cfg.luzGrupos) == "table") and P.cfg.luzGrupos or {}
    for _, gg in pairs(lg) do if cont[gg] then cont[gg] = cont[gg] + 1; totLuz = totLuz + 1 end end
    local grupoLuz = 1
    if P.ui and tonumber(P.ui.grupo) then grupoLuz = tonumber(P.ui.grupo) end
    local luz = '{"grupo":' .. tostring(grupoLuz) .. ',"g1":' .. cont[1] .. ',"g2":' .. cont[2] .. ',"g3":' .. cont[3] .. ',"total":' .. totLuz .. '}'
    local mc = {}
    if c.mapaCats and type(c.mapaCats) == "table" then
        for id, on in pairs(c.mapaCats) do
            if type(id) == "string" and id:match("^[%w_]+$") then
                mc[#mc + 1] = '"' .. id .. '":' .. (on and "true" or "false")
            end
        end
    end
    local cats = "{" .. table.concat(mc, ",") .. "}"
    local mPts, mPer, mOcu = 0, 0, 0
    if P.mapa and P.mapa.contagens then local ok, a, b, cc = pcall(P.mapa.contagens); if ok then mPts, mPer, mOcu = tonumber(a) or 0, tonumber(b) or 0, tonumber(cc) or 0 end end
    local mapa = '{"pts":' .. mPts .. ',"perto":' .. mPer .. ',"ocultos":' .. mOcu .. ',"cats":' .. cats .. '}'
    local ext = "{}"
    if pronto and nivel and B.ext then local ok, r = pcall(B.ext); if ok and type(r) == "string" then ext = r end end
    local s = '{"cfg":{' .. table.concat(parts, ",") .. '},"info":{"t":' .. tostring(os.time()) .. ',"ver":' .. esc(P.VERSAO) .. ',"level":' .. esc(nivel) .. ',"pals":' .. esc(pals) .. ',"ready":' .. esc(pronto) .. ',"host":' .. (souDono() and "true" or "false") .. ',"luz":' .. luz .. ',"mapa":' .. mapa .. ',"ext":' .. ext .. '}}'
    writeFile(TMP, s)
    os.remove(STATE)
    os.rename(TMP, STATE)
end

local function tick()
    if B.ativo() then
        pcall(drenar)
        pcall(escrever)
    end
    if type(ExecuteWithDelay) == "function" then ExecuteWithDelay(180, tick) end
end
if type(ExecuteWithDelay) == "function" then ExecuteWithDelay(2500, tick) end
P.log("webbridge: carregado")
