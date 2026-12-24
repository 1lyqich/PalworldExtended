-- Dificuldade pelo menu F10. O launcher gera as 5 dificuldades (todos os grupos no mesmo nivel) e a sua
-- configuracao ("personalizado") em Mods/PalworldExtended/dificuldades/<nivel>/; escolher aqui copia os arquivos
-- daquela dificuldade por cima dos do jogo. Os dados sao lidos ao iniciar, entao vale depois de reiniciar o jogo.
local P = PWE
local ok, D = pcall(require, "dados_dificuldade")
if not ok or type(D) ~= "table" or type(D.arquivos) ~= "table" then
    P.log("dificuldade: sem variantes (gere de novo pelo launcher)")
    return
end
local ARQ = P.MODS .. "/PWE_dificuldade.lua"
local est = P.lerArquivoLua(ARQ) or {}
local INICIAL = D.inicial or "personalizado"   -- pacote do Nexus: comeca no Normal e nao tem a opcao "Launcher"
if est.geracao ~= D.geracao then est = { atual = INICIAL, geracao = D.geracao } end   -- launcher gerou de novo
P.dif = { atual = est.atual or INICIAL, pendente = nil, semLauncher = D.inicial ~= nil }

local NOMES = { personalizado = "Launcher", muito_facil = "Very Easy", facil = "Easy", normal = "Normal", dificil = "Hard", muito_dificil = "Very Hard" }
function P.difNiveis() return D.niveis or {} end
function P.difNome(n) return NOMES[n] or n end

local function copiar(de, para)
    local fi = io.open(de, "rb")
    if not fi then return false end
    local dados = fi:read("a")
    fi:close()
    local fo = io.open(para, "wb")
    if not fo then return false end
    fo:write(dados)
    fo:close()
    return true
end

function P.difAplicar(nv)
    if nv == P.dif.atual and not P.dif.pendente then return end
    local base = P.ROOT .. "/dificuldades/" .. nv .. "/"
    local fora = {}
    for _, i in ipairs((D.ausentes or {})[nv] or {}) do fora[i] = true end
    local feitos, falhas = 0, 0
    for i, rel in ipairs(D.arquivos) do
        local alvo = P.MODS .. "/" .. rel
        if fora[i] then
            os.remove(alvo)
        elseif copiar(base .. rel, alvo) then
            feitos = feitos + 1
        else
            falhas = falhas + 1
        end
    end
    if falhas > 0 then
        P.log(string.format("dificuldade: %s - %d arquivos copiados, %d falharam", nv, feitos, falhas))
        P.aviso("Failed to change the difficulty (see the log)", 6,false,{kind="settings",phase="error"})
        return
    end
    P.dif.atual = nv
    P.dif.pendente = true
    P.gravarArquivoLua(ARQ, { atual = nv, geracao = D.geracao })
    P.log(string.format("dificuldade: %s aplicada (%d arquivos) - reinicie o jogo", nv, feitos))
    P.aviso(P.TF("Difficulty %s applied: restart the game", P.difNome(nv)), 8,false,{kind="settings",phase="result"})
end

P.log("dificuldade: atual " .. P.difNome(P.dif.atual) .. " (" .. #D.arquivos .. " arquivos por variante)")
