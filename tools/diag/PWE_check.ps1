# PWE_check.ps1 - diagnostic for Palworld Extended (overlay / DLL / launcher)
# Read-only: only reads files and writes one report file next to the script.
$ErrorActionPreference = 'SilentlyContinue'
$script:lines = New-Object System.Collections.Generic.List[string]
function Out([string]$s) { $script:lines.Add($s); Write-Host $s }
function Head([string]$s) { Out ""; Out ("=== " + $s + " ===") }
function Get-Sha([string]$p) { try { return (Get-FileHash -Algorithm SHA256 -LiteralPath $p -ErrorAction Stop).Hash.ToLower() } catch { return "" } }
function Get-Md5([string]$p) { try { return (Get-FileHash -Algorithm MD5 -LiteralPath $p -ErrorAction Stop).Hash.ToLower() } catch { return "" } }
function Short([string]$s, [int]$n) { if ($null -eq $s) { return "" }; if ($s.Length -le $n) { return $s }; return $s.Substring(0, $n) }

$NEW_SHA = '0865b97fe77c041384010e1c8a47f79b2b9d73de2e01c21412f4fc868164b72a'
$PREV_SHA = '55967eda58c8936c82b38cb373c18121e826a897931ab16c7c4cb231e3a0bfbd'
$OLD_MD5 = '14cca64ca4818072c7f842b912170cec'
$UI_SHA  = 'c3d1ed4cd0060b6139b76019d7d9455a0a0828a4579bc1d640354440e7ffda96'

function Describe-Dll([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return "НЕТ ФАЙЛА" }
    $fi = Get-Item -LiteralPath $p
    $sz = $fi.Length; $sha = Get-Sha $p; $md5 = Get-Md5 $p
    $v = "неизвестный (не из релиза v2.3.5+)"
    if ($sz -eq 891904 -and $sha -eq $NEW_SHA) { $v = "НОВЫЙ - Драконье ядро (v2.3.15+, сам создаёт папку bridge)" }
    elseif ($sz -eq 888320 -and $sha -eq $PREV_SHA) { $v = "v2.3.5-v2.3.14 (Драконье ядро, но папку bridge не создаёт)" }
    elseif ($sz -eq 896512 -or $md5 -eq $OLD_MD5) { $v = "СТАРЫЙ - до v2.3.5 (плоский синий ImGui)" }
    return ("{0} байт | md5 {1} | sha256 {2} | изменён {3} | {4}" -f $sz, (Short $md5 12), (Short $sha 16), $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'), $v)
}

function Find-StrayBridge([string]$G, [string]$ExcludeDir) {
    # ищем overlay.txt / palboxui.log вне штатной папки bridge (вдруг оверлей писал не туда)
    $hits = @()
    $common = Split-Path -Parent $G
    $bin = Join-Path $G 'Pal\Binaries\Win64'
    $jobs = @(
        @{ Root = $bin; Depth = 5 },
        @{ Root = $common; Depth = 4 },
        @{ Root = $env:TEMP; Depth = 0 }
    )
    $ex = ""
    if ($ExcludeDir) { $ex = $ExcludeDir.TrimEnd('\').ToLower() + '\' }
    foreach ($j in $jobs) {
        $r = $j.Root
        if (-not $r) { continue }
        if (-not (Test-Path -LiteralPath $r)) { continue }
        foreach ($fn in @('overlay.txt', 'palboxui.log')) {
            $found = @(Get-ChildItem -LiteralPath $r -Recurse -Depth $j.Depth -File -Filter $fn -ErrorAction SilentlyContinue)
            foreach ($f in $found) {
                if ($ex -and $f.FullName.ToLower().StartsWith($ex)) { continue }
                $hits += $f
            }
        }
    }
    return $hits
}

function Check-AV {
    Head "ЗАЩИТА WINDOWS / АНТИВИРУС"
    try {
        $avs = @(Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName 'AntiVirusProduct' -ErrorAction Stop)
        if ($avs.Count -eq 0) { Out "  антивирусы не опознаны (SecurityCenter2 пуст)" }
        foreach ($a in $avs) { Out ("  антивирус: " + $a.displayName + " | состояние(hex) 0x" + ([Convert]::ToString([int]$a.productState, 16))) }
    } catch { Out "  не удалось опросить SecurityCenter2" }
    $mpOk = $false
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $mpOk = $true
        Out ("  Defender: AntivirusEnabled=" + $mp.AntivirusEnabled + " RealTimeProtectionEnabled=" + $mp.RealTimeProtectionEnabled + " BehaviorMonitorEnabled=" + $mp.BehaviorMonitorEnabled + " TamperProtected=" + $mp.IsTamperProtected)
    } catch { Out "  статус Defender недоступен (не Windows Defender или нет прав)" }
    if ($mpOk) {
        try {
            $pref = Get-MpPreference -ErrorAction Stop
            $exl = @($pref.ExclusionPath | Where-Object { $_ })
            if ($exl.Count -gt 0) { Out ("  Defender: исключения (" + $exl.Count + "): " + (Short (($exl | Select-Object -First 6) -join ' ; ') 220)) }
            else { Out "  Defender: исключений НЕТ (папку игры стоит добавить в исключения)" }
        } catch { }
        try {
            $det = @(Get-MpThreatDetection -ErrorAction Stop | Sort-Object InitialDetectionTime -Descending | Select-Object -First 6)
            if ($det.Count -eq 0) { Out "  Defender: обнаружений в журнале нет" }
            else {
                Out "  Defender: последние обнаружения (что блокировал):"
                foreach ($d in $det) { Out ("    " + $d.InitialDetectionTime.ToString('yyyy-MM-dd HH:mm:ss') + " | ThreatID " + $d.ThreatID + " | " + (Short (($d.Resources -join '; ')) 150)) }
            }
        } catch { }
    }
}

function Tail([string]$p, [int]$n) {
    if (-not (Test-Path -LiteralPath $p)) { return @() }
    return @(Get-Content -LiteralPath $p -Tail $n -ErrorAction SilentlyContinue)
}

function Describe-Simple([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return "НЕТ ФАЙЛА" }
    return ((Get-Item -LiteralPath $p).Length.ToString() + " байт")
}

function Find-GameDirs {
    $set = @{}
    $add = {
        param([string]$p)
        if ([string]::IsNullOrWhiteSpace($p)) { return }
        $p = $p.Trim().Trim('"').TrimEnd('\')
        if ($p -match '^[A-Za-z]:\\?$') { return }
        $exe = Join-Path $p 'Pal\Binaries\Win64\Palworld-Win64-Shipping.exe'
        if (Test-Path -LiteralPath $exe) { $set[$p.ToLower()] = $p }
    }
    # 1) running game
    Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'Palworld*' } | ForEach-Object {
        try {
            $ep = $_.Path
            if ($ep) {
                $d = Split-Path -Parent $ep
                $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $d))
                & $add $root
            }
        } catch { }
    }
    # 2) Steam libraries
    $steam = @()
    try { $v = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction Stop).SteamPath; if ($v) { $steam += $v } } catch { }
    try { $v = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -Name InstallPath -ErrorAction Stop).InstallPath; if ($v) { $steam += $v } } catch { }
    try { $v = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Valve\Steam' -Name InstallPath -ErrorAction Stop).InstallPath; if ($v) { $steam += $v } } catch { }
    foreach ($s in $steam) {
        $s = $s -replace '/', '\'
        & $add (Join-Path $s 'steamapps\common\Palworld')
        foreach ($vdf in @((Join-Path $s 'steamapps\libraryfolders.vdf'), (Join-Path $s 'config\libraryfolders.vdf'))) {
            if (Test-Path -LiteralPath $vdf) {
                $txt = Get-Content -LiteralPath $vdf -Raw -ErrorAction SilentlyContinue
                if ($txt) {
                    foreach ($m in [regex]::Matches($txt, '"path"\s+"([^"]+)"')) {
                        $lib = $m.Groups[1].Value -replace '\\\\', '\'
                        & $add (Join-Path $lib 'steamapps\common\Palworld')
                    }
                }
            }
        }
    }
    # 3) typical folders on all drives
    $drives = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.Root -match '^[A-Za-z]:\\$' })
    foreach ($d in $drives) {
        $r = $d.Root
        foreach ($rel in @('SteamLibrary\steamapps\common\Palworld', 'Steam\steamapps\common\Palworld', 'Games\Steam\steamapps\common\Palworld', 'SteamGames\steamapps\common\Palworld', 'Program Files (x86)\Steam\steamapps\common\Palworld', 'Program Files\Steam\steamapps\common\Palworld')) {
            & $add (Join-Path $r $rel)
        }
    }
    # 4) script folder (if placed inside the game folder)
    $here = $PSScriptRoot
    if ($here) {
        $t = $here
        for ($i = 0; $i -lt 4; $i++) { & $add $t; $t = Split-Path -Parent $t; if (-not $t) { break } }
    }
    $res = @()
    foreach ($k in $set.Keys) { $res += $set[$k] }
    return $res
}

function Check-GameDir([string]$G, [bool]$isRunning) {
    Head ("ПАПКА ИГРЫ: " + $G)
    if ($isRunning) { Out "  (из этой папки сейчас запущена игра)" }
    $ue = Join-Path $G 'Pal\Binaries\Win64\ue4ss'
    $mods = Join-Path $ue 'Mods'
    $pui = Join-Path $mods 'PalboxUI'
    $pwe = Join-Path $mods 'PalworldExtended'

    Out ("  dwmapi.dll:      " + (Describe-Simple (Join-Path $G 'Pal\Binaries\Win64\dwmapi.dll')))
    Out ("  ue4ss\UE4SS.dll: " + (Describe-Simple (Join-Path $ue 'UE4SS.dll')))

    Out "  --- PalboxUI (оверлей Aurora) ---"
    if (-not (Test-Path -LiteralPath $pui)) { Out "  ПАПКА PalboxUI ОТСУТСТВУЕТ (оверлей не установлен)" }
    else {
        Out ("  enabled.txt: " + $(if (Test-Path -LiteralPath (Join-Path $pui 'enabled.txt')) { "есть" } else { "НЕТ" }))
        Out ("  dlls\main.dll:     " + (Describe-Dll (Join-Path $pui 'dlls\main.dll')))
        Out ("  dlls\main_new.dll: " + (Describe-Dll (Join-Path $pui 'dlls\main_new.dll')))
        $assets = Join-Path $pui 'assets'
        if (Test-Path -LiteralPath $assets) {
            $ttf = @(Get-ChildItem -LiteralPath $assets -Filter '*.ttf' -ErrorAction SilentlyContinue)
            Out ("  assets: " + $ttf.Count + " шрифт(ов): " + (($ttf | ForEach-Object { $_.Name }) -join ', '))
        } else { Out "  assets: ПАПКА ОТСУТСТВУЕТ" }
        $ddir = Join-Path $pui 'dlls'
        if (Test-Path -LiteralPath $ddir) {
            $df = @(Get-ChildItem -LiteralPath $ddir -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name + " (" + $_.Length + ")" })
            Out ("  dlls: " + ($df -join ', '))
        } else { Out "  dlls: ПАПКА ОТСУТСТВУЕТ" }
        $mainDll = Join-Path $pui 'dlls\main.dll'
        if (Test-Path -LiteralPath $mainDll) {
            $st = @(Get-Item -LiteralPath $mainDll -Stream * -ErrorAction SilentlyContinue | Where-Object { $_.Stream -ne ':$DATA' } | ForEach-Object { $_.Stream })
            if ($st.Count -gt 0) { Out ("  main.dll: есть доп. потоки (метка из интернета?): " + ($st -join ', ')) } else { Out "  main.dll: доп. потоков (Zone.Identifier) нет" }
        }
    }

    Out "  --- mods.txt (строки про моды) ---"
    $mt = Join-Path $mods 'mods.txt'
    if (Test-Path -LiteralPath $mt) {
        $ml = @(Get-Content -LiteralPath $mt -ErrorAction SilentlyContinue | Where-Object { $_ -match 'PalboxUI|PalworldExtended|PalSchema|HUDLocator|BPModLoaderMod' })
        foreach ($l in $ml) { Out ("    " + $l.Trim()) }
    } else { Out "    mods.txt НЕ НАЙДЕН" }
    $mdirs = @(Get-ChildItem -LiteralPath $mods -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    Out ("  папки в Mods: " + ($mdirs -join ', '))
    Out "  --- UE4SS-settings.ini (ключевое) ---"
    $ini = Join-Path $ue 'UE4SS-settings.ini'
    if (Test-Path -LiteralPath $ini) {
        $il = @(Get-Content -LiteralPath $ini -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*(ModsFolderPath|ControllingModsTxt|ConsoleEnabled|GuiConsoleEnabled|GuiConsoleVisible|SecondsToScanBeforeGivingUp|UseCache|InvalidateCacheIfDLLDiffers)\s*=' })
        foreach ($l in $il) { Out ("    " + $l.Trim()) }
    } else { Out "    UE4SS-settings.ini НЕ НАЙДЕН" }

    Out "  --- UE4SS.log: что писал про PalboxUI (последние строки) ---"
    $ulog = Join-Path $ue 'UE4SS.log'
    if (-not (Test-Path -LiteralPath $ulog)) { Out "    UE4SS.log не найден" }
    else {
        $patU = "PalboxUI|Failed to load|failed to start|could not load|LoadLibrary|installable|unable to install|lifecycle functions|dlls folder|Starting C\+\+ mod"
        $hits = @(Select-String -LiteralPath $ulog -Pattern $patU -ErrorAction SilentlyContinue | Select-Object -Last 10)
        if ($hits.Count -eq 0) { Out "    упоминаний PalboxUI нет" }
        foreach ($h in $hits) { Out ("    " + (Short ($h.Line.Trim()) 190)) }
        Out ("    (UE4SS.log изменён " + (Get-Item -LiteralPath $ulog).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ")")
        $ul = @(Get-Content -LiteralPath $ulog -ErrorAction SilentlyContinue)
        Out ("    всего строк в UE4SS.log: " + $ul.Count + " (разбор подробный, v2):")
        foreach ($l in ($ul | Select-Object -First 8)) { Out ("      НАЧАЛО| " + (Short $l.Trim() 175)) }
        $idx = -1
        for ($i = 0; $i -lt $ul.Count; $i++) { if ($ul[$i] -match "PalboxUI") { $idx = $i } }
        if ($idx -ge 0) {
            $a = [Math]::Max(0, $idx - 6); $b = [Math]::Min($ul.Count - 1, $idx + 8)
            Out ("      КОНТЕКСТ PalboxUI (строки " + ($a + 1) + "-" + ($b + 1) + "):")
            for ($i = $a; $i -le $b; $i++) { Out ("        " + (Short $ul[$i].Trim() 175)) }
        } else { Out "      строк с PalboxUI в логе нет вообще" }
        $bad = @($ul | Where-Object { $_ -match "Failed to load|failed to start|could not load|LoadLibrary|installable|unable to install|lifecycle functions|dlls folder|Starting C\+\+ mod|Warning|warning|Error|error|Exception|exception" -and $_ -notmatch "\[PalSchema\]|\[Lua\]" } | Select-Object -Last 12)
        if ($bad.Count -gt 0) {
            Out "      строки про загрузку C++-модов / предупреждения (без PalSchema и Lua):"
            foreach ($l in $bad) { Out ("        " + (Short $l.Trim() 175)) }
        }
    }

    Out "  --- bridge: пульс оверлея и его лог ---"
    $br = Join-Path $pwe 'bridge'
    if (Test-Path -LiteralPath $br) {
        $bf = @(Get-ChildItem -LiteralPath $br -File -ErrorAction SilentlyContinue | ForEach-Object { $_.Name + " (" + $_.Length + " б, " + $_.LastWriteTime.ToString('MM-dd HH:mm') + ")" })
        Out ("  файлы в bridge: " + (($bf | Select-Object -First 14) -join ', '))
        try {
            $wt = Join-Path $br '_pwe_write_test.tmp'
            Set-Content -LiteralPath $wt -Value 'ok' -ErrorAction Stop
            Remove-Item -LiteralPath $wt -Force -ErrorAction SilentlyContinue
            Out "  запись в bridge: OK"
        } catch { Out "  запись в bridge: НЕ УДАЁТСЯ (нет прав на запись!) - оверлей не сможет писать overlay.txt/palboxui.log" }
    } else { Out "  папки bridge НЕТ (на чистой установке её никто не создавал: DLL до v2.3.15 и лаунчер до v2.3.8 её не создают -> оверлей молча не может писать overlay.txt/palboxui.log, F10 = синее меню)" }
    $ov = Join-Path $br 'overlay.txt'
    if (Test-Path -LiteralPath $ov) {
        $raw = (Get-Content -LiteralPath $ov -Raw -ErrorAction SilentlyContinue)
        if ($raw) { $raw = $raw.Trim() }
        $ageTxt = "?"
        if ($raw -match '^\d+$') {
            try {
                $dt = [DateTimeOffset]::FromUnixTimeSeconds([long]$raw).LocalDateTime
                $age = [int]((Get-Date) - $dt).TotalSeconds
                $ageTxt = $dt.ToString('yyyy-MM-dd HH:mm:ss') + " (" + $age + " с назад)"
            } catch { }
        }
        Out ("  overlay.txt (пульс Aurora): " + $raw + " -> " + $ageTxt)
        Out ("  overlay.txt изменён: " + (Get-Item -LiteralPath $ov).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
    } else { Out "  overlay.txt НЕТ (оверлей Aurora не писал пульс)" }

    $plog = Join-Path $br 'palboxui.log'
    if (Test-Path -LiteralPath $plog) {
        $fi = Get-Item -LiteralPath $plog
        $all = @(Get-Content -LiteralPath $plog -ErrorAction SilentlyContinue)
        $init = @($all | Where-Object { $_ -match 'InitImGui|api =|backend init done|captured swapchain|hook thread: game window' })
        $opens = @($all | Where-Object { $_ -match 'F10 -> open|F10 ignored' })
        Out ("  palboxui.log: есть, " + $all.Count + " строк, изменён " + $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
        if ($init.Count -gt 0) { foreach ($l in ($init | Select-Object -Last 4)) { Out ("    init: " + (Short $l.Trim() 150)) } } else { Out "    (строк инициализации нет)" }
        Out ("    открытий по F10: " + @($opens | Where-Object { $_ -match 'F10 -> open' }).Count + ", 'F10 ignored': " + @($opens | Where-Object { $_ -match 'F10 ignored' }).Count)
        foreach ($l in (Tail $plog 6)) { Out ("    | " + (Short $l.Trim() 150)) }
    } else { Out "  palboxui.log НЕТ (оверлей Aurora ни разу не запускался в этой папке)" }

    Out "  --- поиск следов оверлея вне штатной bridge (overlay.txt / palboxui.log) ---"
    $stray = @(Find-StrayBridge $G $br)
    if ($stray.Count -eq 0) { Out "    вне штатной папки bridge следов нет" }
    else {
        foreach ($f in ($stray | Select-Object -First 8)) { Out ("    НАЙДЕНО ВНЕ BRIDGE: " + $f.FullName + " (" + $f.Length + " байт, " + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ")") }
    }

    Out "  --- log.txt мода: открытие оверлея ---"
    $mlog = Join-Path $pwe 'log.txt'
    if (Test-Path -LiteralPath $mlog) {
        $fi = Get-Item -LiteralPath $mlog
        Out ("  log.txt изменён " + $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ", " + $fi.Length + " байт")
        $ol = @(Select-String -LiteralPath $mlog -Pattern "overlay|ponte|bridge" -ErrorAction SilentlyContinue | Select-Object -Last 6)
        if ($ol.Count -eq 0) { Out "    строк про overlay/bridge нет" } else { foreach ($h in $ol) { Out ("    " + (Short $h.Line.Trim() 170)) } }
    } else { Out "  log.txt мода не найден" }

    Out "  --- скрипты мода ---"
    $uil = Join-Path $pwe 'Scripts\ui.lua'
    if (Test-Path -LiteralPath $uil) {
        $us = Get-Sha $uil; $usz = (Get-Item -LiteralPath $uil).Length
        $uv = "не совпадает с v2.3.12+ (c3d1ed4c...)"
        if ($us -eq $UI_SHA) { $uv = "актуальный (v2.3.12+)" }
        Out ("  ui.lua: " + $usz + " байт | sha256 " + (Short $us 16) + " | " + $uv)
    } else { Out "  Scripts\ui.lua НЕ НАЙДЕН" }

    Out "  --- состояние лаунчера в этой папке ---"
    $st = Join-Path $G '_PWE_ClientPack_state.txt'
    if (Test-Path -LiteralPath $st) {
        $sl = @(Get-Content -LiteralPath $st -ErrorAction SilentlyContinue)
        $ver = ($sl | Where-Object { $_ -match '^version=' } | Select-Object -First 1)
        $pv = ($sl | Where-Object { $_ -match '^paks_version=' } | Select-Object -First 1)
        $cc = @($sl | Where-Object { $_ -match '^core=' }).Count
        $pc = @($sl | Where-Object { $_ -match '^pak=' }).Count
        Out ("  " + $ver + " | " + $pv + " | core=" + $cc + " pak=" + $pc + " | изменён " + (Get-Item -LiteralPath $st).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
        $ent = @($sl | Where-Object { $_ -match '^core=[0-9a-f]+\|\d+\|.*PalboxUI/dlls/main\.dll' } | Select-Object -First 1)
        if ($ent.Count -gt 0) {
            $m = [regex]::Match($ent[0], '^core=([0-9a-f]+)\|(\d+)\|(.*)$')
            if ($m.Success) {
                $sv = "не новый"
                if ($m.Groups[1].Value -eq $NEW_SHA) { $sv = "НОВЫЙ (Драконье ядро)" }
                Out ("  в состоянии лаунчера PalboxUI/dlls/main.dll: sha256 " + (Short $m.Groups[1].Value 16) + " | " + $m.Groups[2].Value + " байт | " + $sv)
            }
        }
    } else { Out "  _PWE_ClientPack_state.txt НЕТ (лаунчер не ставил/не обновлял эту папку)" }
    $inst = Join-Path $G '_PWE_ClientPack_installed.txt'
    if (Test-Path -LiteralPath $inst) { Out ("  _PWE_ClientPack_installed.txt: есть, строк " + @(Get-Content -LiteralPath $inst -ErrorAction SilentlyContinue).Count) } else { Out "  _PWE_ClientPack_installed.txt НЕТ" }

    # per-folder verdict
    Out "  --- ВЫВОД по папке ---"
    $main = Join-Path $pui 'dlls\main.dll'
    if (-not (Test-Path -LiteralPath $main)) { Out "  PalboxUI не установлен -> F10 откроет резервное меню мода (синее)." }
    else {
        $sz = (Get-Item -LiteralPath $main).Length; $sha = Get-Sha $main
        $dllNew = ($sz -eq 891904 -and $sha -eq $NEW_SHA)
        $dllPrev = ($sz -eq 888320 -and $sha -eq $PREV_SHA)
        $hasOvLog = Test-Path -LiteralPath $plog
        $hasBridge = Test-Path -LiteralPath $br
        if ($dllNew -and $hasOvLog) { Out "  DLL новый (v2.3.15+), оверлей Aurora запускался (есть palboxui.log)." }
        elseif ($dllNew -and -not $hasOvLog) { Out "  DLL новый (v2.3.15+), но palboxui.log НЕТ -> оверлей Aurora не стартовал. Смотри разделы: КОНТЕКСТ PalboxUI в UE4SS.log, ЗАЩИТА WINDOWS, поиск вне bridge. F10 -> синее резервное меню." }
        elseif ($dllPrev -and -not $hasBridge) { Out "  ПРИЧИНА НАЙДЕНА: папки bridge НЕТ, а DLL v2.3.5-v2.3.14 её не создаёт -> оверлей молча не мог писать overlay.txt/palboxui.log, F10 -> синее резервное меню. Лечится: обновить лаунчер до v2.3.8+ (сейчас v2.3.9) / сборку до v2.3.15, либо создать папку ...\Mods\PalworldExtended\bridge вручную." }
        elseif ($dllPrev -and $hasOvLog) { Out "  DLL v2.3.5-v2.3.14, оверлей Aurora запускался (есть palboxui.log). Папку bridge теперь создаёт лаунчер v2.3.8+ / DLL v2.3.15 - стоит обновиться." }
        elseif ($dllPrev) { Out "  DLL v2.3.5-v2.3.14, папка bridge есть, но palboxui.log НЕТ -> оверлей Aurora не стартовал. Смотри КОНТЕКСТ PalboxUI в UE4SS.log, ЗАЩИТА WINDOWS, поиск вне bridge." }
        else { Out "  DLL СТАРЫЙ (до v2.3.5) -> нужен «Обновить» в лаунчере (или свежий офлайн-архив)." }
    }
}

function Check-Launchers {
    Head "ЛАУНЧЕРЫ PWE_Setup.exe (найденные на диске)"
    $dirs = @()
    if ($PSScriptRoot) { $dirs += $PSScriptRoot }
    $desk = [Environment]::GetFolderPath('Desktop'); if ($desk) { $dirs += $desk }
    $dl = Join-Path $env:USERPROFILE 'Downloads'; $dirs += $dl
    $dirs += 'C:\PalworldMods'
    $dirs += 'C:\PWE_ClientPack'
    $drives = @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.Root -match '^[A-Za-z]:\\$' })
    foreach ($d in $drives) { $dirs += (Join-Path $d.Root 'PWE_ClientPack'); $dirs += (Join-Path $d.Root 'PalworldExtended_ClientPack') }

    $found = @{}
    foreach ($d in ($dirs | Select-Object -Unique)) {
        if (-not $d) { continue }
        $exe = Join-Path $d 'PWE_Setup.exe'
        if (Test-Path -LiteralPath $exe) { $found[$exe.ToLower()] = $exe }
    }
    foreach ($base in @($desk, $dl)) {
        if ($base -and (Test-Path -LiteralPath $base)) {
            foreach ($f in @(Get-ChildItem -LiteralPath $base -Filter 'PWE_Setup.exe' -Recurse -Depth 2 -ErrorAction SilentlyContinue)) {
                $found[$f.FullName.ToLower()] = $f.FullName
            }
        }
    }
    if ($found.Count -eq 0) { Out "  PWE_Setup.exe не найден в стандартных местах (Рабочий стол, Загрузки, C:\PalworldMods, C:\PWE_ClientPack, папка скрипта)." }

    foreach ($k in $found.Keys) {
        $exe = $found[$k]
        $fi = Get-Item -LiteralPath $exe
        $sz = $fi.Length; $sha = Get-Sha $exe
        $fv = ""; try { $fv = $fi.VersionInfo.FileVersion } catch { }
        $v = "неизвестная версия"
        if ($sz -eq 576312 -and $sha -eq '7eb0b25b7a0d68cb13c4e5d0387e19c264e98bf51a704c036b76f20f668ff719') { $v = "v2.3.9 (самый свежий: одна главная кнопка, «Доступно обновление», сначала лаунчер -> потом файлы сборки; папку bridge создаёт)" }
        elseif ($sz -eq 575288 -and $sha -eq 'ecacebda48f15721f07fbd924cf449d939d8c6ae56fb262995101fe79ef2d20f') { $v = "v2.3.8 (создаёт папку bridge, Обновить всё, авто-докачка; предыдущий)" }
        elseif ($sz -eq 574264 -and $sha -eq '33eb2d621f093abeb7a1876d3c6394aa430fa14f5ec59325e9d29fffd04a31e2') { $v = "v2.3.7 (Обновить всё + авто-докачка; папку bridge ещё не создаёт)" }
        elseif ($sz -eq 573240 -and $sha -eq 'bcc6b87b168dfd48bd9c06889b96c523efd7f7f92b295fb44eea69eccf921a74') { $v = "v2.3.6" }
        elseif ($sz -eq 569144 -and $sha -eq 'c3516f65ccd61976a83091859490619168c2102c0cc981ed8bd8198b10ae84c2') { $v = "v2.3.5 (старый, обновления лаунчера и мода раздельно)" }
        elseif ($sz -eq 479032) { $v = "v2.2.3 (очень старый)" }
        Out ("  " + $exe)
        Out ("    " + $sz + " байт | FileVersion " + $fv + " | sha256 " + (Short $sha 16) + " | " + $v)
        $pay = Join-Path $fi.DirectoryName 'payload'
        if (Test-Path -LiteralPath $pay) {
            $pv = Join-Path $fi.DirectoryName 'VERSION.txt'
            $line = ""
            if (Test-Path -LiteralPath $pv) { $line = (Get-Content -LiteralPath $pv -ErrorAction SilentlyContinue | Where-Object { $_ -match 'Build date|Launcher' } | Select-Object -First 2) -join ' ; ' }
            Out ("    РЯДОМ ЕСТЬ ПАПКА payload (офлайн-архив)! " + $line)
            $pd = Join-Path $pay 'Pal\Binaries\Win64\ue4ss\Mods\PalboxUI\dlls\main.dll'
            Out ("    main.dll в payload: " + (Describe-Dll $pd))
        }
        $lg = Join-Path $fi.DirectoryName 'install_log.txt'
        if (Test-Path -LiteralPath $lg) {
            Out ("    install_log.txt (изменён " + (Get-Item -LiteralPath $lg).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + "), ключевые строки:")
            $pat = 'Запуск|Манифест|План:|Папка игры|payload|Сверка с GitHub|Архив|Лаунчер|PalboxUI|Обновлён файл ядра|Установлен файл ядра|Обновление завершено|Установка завершена|Установка из интернета|ОШИБКА|Скопировано файлов'
            $ll = @(Select-String -LiteralPath $lg -Pattern $pat -ErrorAction SilentlyContinue | Select-Object -Last 18)
            foreach ($h in $ll) { Out ("      " + (Short $h.Line.Trim() 180)) }
        }
    }
    $tl = Join-Path $env:TEMP 'PWE_install_log.txt'
    if (Test-Path -LiteralPath $tl) {
        Out ("  [TEMP] " + $tl + " (изменён " + (Get-Item -LiteralPath $tl).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ")")
        $pat = 'Запуск|Манифест|План:|Папка игры|payload|Сверка с GitHub|Архив|Лаунчер|PalboxUI|Обновлён файл ядра|Установлен файл ядра|ОШИБКА'
        $ll = @(Select-String -LiteralPath $tl -Pattern $pat -ErrorAction SilentlyContinue | Select-Object -Last 12)
        foreach ($h in $ll) { Out ("      " + (Short $h.Line.Trim() 180)) }
    }
}

# ===================== MAIN =====================
Out "PWE_check v3 - диагностика Palworld Extended (UE4SS.log, антивирус, поиск следов оверлея, проверка папки bridge)"
Out ("Время: " + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " | ПК: " + $env:COMPUTERNAME + " | пользователь: " + $env:USERNAME)
Out ("Windows: " + [System.Environment]::OSVersion.VersionString + " | PowerShell: " + $PSVersionTable.PSVersion.ToString())

Head "ПРОЦЕССЫ PALWORLD"
$procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'Palworld*' })
if ($procs.Count -eq 0) { Out "  игра сейчас не запущена" }
else {
    foreach ($p in $procs) {
        $pp = ""
        try { $pp = $p.Path } catch { }
        Out ("  " + $p.ProcessName + " (PID " + $p.Id + ") -> " + $pp)
    }
}

$runningDirs = @{}
foreach ($p in $procs) {
    try {
        $ep = $p.Path
        if ($ep) {
            $d = Split-Path -Parent $ep
            $root = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $d))
            $runningDirs[$root.ToLower()] = $true
        }
    } catch { }
}

$games = @(Find-GameDirs)
Head "НАЙДЕННЫЕ ПАПКИ PALWORLD"
if ($games.Count -eq 0) { Out "  не найдено ни одной папки Palworld (ни Steam, ни запущенной игры)" }
foreach ($g in $games) { Out ("  " + $g + $(if ($runningDirs.ContainsKey($g.ToLower())) { "   <-- ЗАПУЩЕНА СЕЙЧАС" } else { "" })) }

foreach ($g in $games) { Check-GameDir $g ($runningDirs.ContainsKey($g.ToLower())) }
Check-Launchers

Check-AV

Head "ИТОГ (коротко, для отправки)"
if ($games.Count -eq 0) {
    Out "  Папки Palworld не найдены. Если игра установлена нестандартно - запусти игру и повтори скрипт."
} else {
    if ($games.Count -gt 1) { Out ("  ВНИМАНИЕ: найдено несколько папок Palworld (" + $games.Count + "). Лаунчер мог ставить в одну, а игра запускается из другой.") }
    foreach ($g in $games) {
        $main = Join-Path $g 'Pal\Binaries\Win64\ue4ss\Mods\PalboxUI\dlls\main.dll'
        $plog = Join-Path $g 'Pal\Binaries\Win64\ue4ss\Mods\PalworldExtended\bridge\palboxui.log'
        $tag = ""
        if ($runningDirs.ContainsKey($g.ToLower())) { $tag = " [ЗАПУЩЕНА]" }
        $brd = Join-Path $g 'Pal\Binaries\Win64\ue4ss\Mods\PalworldExtended\bridge'
        if (-not (Test-Path -LiteralPath $main)) { Out ("  " + $g + $tag + " -> PalboxUI НЕТ -> F10 = резервное синее меню мода") }
        else {
            $sz = (Get-Item -LiteralPath $main).Length; $sha = Get-Sha $main
            if ($sz -eq 891904 -and $sha -eq $NEW_SHA) {
                if (Test-Path -LiteralPath $plog) { Out ("  " + $g + $tag + " -> DLL НОВЫЙ (v2.3.15+), Aurora запускалась") }
                else { Out ("  " + $g + $tag + " -> DLL НОВЫЙ (v2.3.15+), но Aurora НЕ запускалась (palboxui.log нет): смотри КОНТЕКСТ PalboxUI в UE4SS.log, ЗАЩИТА WINDOWS и поиск вне bridge") }
            }
            elseif ($sz -eq 888320 -and $sha -eq $PREV_SHA) {
                if (-not (Test-Path -LiteralPath $brd)) { Out ("  " + $g + $tag + " -> ПРИЧИНА: папки bridge НЕТ, а DLL v2.3.5-v2.3.14 её не создаёт -> F10 = синее меню. Нужен лаунчер v2.3.8+ (сейчас v2.3.9) / сборка v2.3.15 (или создать папку bridge вручную)") }
                elseif (Test-Path -LiteralPath $plog) { Out ("  " + $g + $tag + " -> DLL v2.3.5-v2.3.14, Aurora запускалась; стоит обновиться до v2.3.15") }
                else { Out ("  " + $g + $tag + " -> DLL v2.3.5-v2.3.14, bridge есть, но Aurora НЕ запускалась: смотри UE4SS.log / ЗАЩИТА WINDOWS") }
            }
            else {
                Out ("  " + $g + $tag + " -> DLL СТАРЫЙ (" + $sz + " байт) -> нужно «Обновить» в лаунчере")
            }
        }
    }
}
Out "  Напоминание: синее меню 'PALWORLD EXTENDED / Общие / версия 1.5.3' - это резервное меню Lua-мода (ui.lua),"
Out "  оно появляется, когда оверлей Aurora (PalboxUI) не запущен. Драконье меню = Aurora работает."

$report = $null
try {
    $dir = $PSScriptRoot
    if (-not $dir) { $dir = (Get-Location).Path }
    $test = Join-Path $dir 'PWE_check_report.txt'
    Set-Content -LiteralPath $test -Value $script:lines -Encoding UTF8 -ErrorAction Stop
    $report = $test
} catch {
    try {
        $d = [Environment]::GetFolderPath('Desktop')
        if ($d) {
            $test = Join-Path $d 'PWE_check_report.txt'
            Set-Content -LiteralPath $test -Value $script:lines -Encoding UTF8 -ErrorAction Stop
            $report = $test
        }
    } catch { }
}
Write-Host ""
if ($report) { Write-Host ("ОТЧЁТ СОХРАНЁН: " + $report + "  (пришли этот файл)") } else { Write-Host "Не удалось сохранить отчёт - скопируй текст из окна." }
