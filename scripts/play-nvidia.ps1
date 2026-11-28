# Starts the title on an NVIDIA card with the Series S settings measured on an RTX 5070 (about 18-22 fps, no device loss).
#   scripts\play-nvidia.ps1 -Exe <path of your own copy's executable>
# -NoSmoothMotion  run target\<build>\victory.exe itself. By default a copy named victory_sm.exe is started instead,
#                  so a Smooth Motion profile set for that exe in the NVIDIA App applies every time.
# -SeriesX         the Series X profile instead (slower: about 7 fps at half scale)
# -Quality         fewer stretched/jumping bodies and less rainbow skin, at about 13 fps instead of about 20
# -RayTracing      keep the title's ray-tracing passes (off by default: see below)
# -Resolution      the height the game renders at before the title's own upscaler: 2160, 1440, 1080, 720, 540 or 480.
#                  Series S outputs 1080p (so up to 1080 there), Series X 2160p. Default: half the output (540 on S,
#                  1080 on X). The play-S-*.ps1 and play-X-*.ps1 scripts next to this one call it with each.
# -Adapter         on a PC with more than one card, the one to use: part of its name (-Adapter 5060) or its index
#                  (-Adapter '#1'). Default: Windows' default card (the one the main display is on).
# -Build           target\diag (the default, the build all measurements are of) or target\release
#                  (the release build ignores the ray-tracing skip list: VICTORY_SKIP_PIPELINES is a diagnostics switch)
# -WindowsBarMB    maximum MiB of title memory windows in CPU-mapped VRAM (by default 3072 on PCs with under
#                  24 GB of RAM, else 0; -WindowsBarMB 0 turns it off).
# -More            other settings: -More @{VICTORY_PANEL='1'}
# Run it from a normal window, not as administrator: the driver then keeps its shader cache elsewhere.
param(
    [Parameter(Mandatory)][string]$Exe,
    [switch]$NoSmoothMotion,
    [switch]$SeriesX,
    [switch]$Quality,
    [switch]$RayTracing,
    [switch]$Telemetry,
    [ValidateSet('2160', '1440', '1080', '720', '540', '480')][string]$Resolution,
    [string]$Adapter,
    [ValidateSet('diag', 'release')][string]$Build = 'diag',
    [string]$OptiScaler = '',
    [ValidateSet('dlss', 'xess', 'fsr31')][string]$Upscaler = 'dlss',
    [switch]$FrameGen,
    [string]$FsrDll = '',
    [hashtable]$More = @{},
    [uint32]$WindowsBarMB
)
$settings = @{
    # This fork's play set (scripts\play.ps1, not -Safe): the speed set.
    VICTORY_TEXTURE_NO_WAIT = '1'; VICTORY_RELAY = '2'; VICTORY_CARD_STEPS = '2'
    VICTORY_WIDE_BACK = '1'; VICTORY_CARD_REHASH_RUNS = '1'
    VICTORY_JOIN_COPIES = '1'; VICTORY_INDIRECT_WINDOW = '1'; VICTORY_RELAY_COPY = '1'
    VICTORY_INDIRECT_BATCH = '2'; VICTORY_INDIRECT_RAW = '3'; VICTORY_MAP_THREADS = '1'; VICTORY_TITLE_PRIORITIES = '0'; VICTORY_CARD_AWAKE = '1'
    VICTORY_SHOW_AFTER = '1'; VICTORY_AMBIENT = '0.8'; VICTORY_D3D12_DRED = 'faults'; VICTORY_SKIP_PIPELINES = 'none'
    VICTORY_THIN = '1'; VICTORY_THIN_THREADS = '6'; VICTORY_WIDE_THREADS = '4'; VICTORY_TURBO_THREADS = '4'; VICTORY_JOIN_PARTS = '8'; VICTORY_UPLOAD_AHEAD = '1'
    # Cheap picture fixes, on in both sets:
    # - Overbright views: without rays the light probes keep the sky's light indoors. The fog is bounded by 1.5 times
    #   the light around, and what the title left by 2 times the estimate (was 4; ambient.rs).
    VICTORY_AMBIENT_AIR = '1.5'; VICTORY_AMBIENT_MOST = '2'
    # - Black blobs: a NaN a shader writes is made 0 before blur and the temporal upscaler spread it (emit/lower.rs).
    VICTORY_NAN_SCRUB = '1'
    # Wait for new shaders rather than skip their draws (a hitch the first time a place is seen). Each pipeline is
    # waited for at most once (VICTORY_PIPELINE_WAIT_ONCE, on by default): one that takes longer no longer stops the
    # picture in every frame it is in view (pipeline/make.rs).
    VICTORY_PIPELINE_WAIT_MS = '5000'
    # NVIDIA caps the shader-visible view heap at 1,000,000: without more dynamic slots thousands of draws a frame
    # are dropped (descriptor/host.rs dynamic_slots).
    VICTORY_DYNAMIC_SLOTS = '720896'
    # 720p internal render scale with the title's own upscaler (reduces 540p softness/smear).
    VICTORY_RENDER_SCALE = '0.6667'; VICTORY_OWN_UPSCALER = '1'; VICTORY_CONSTANT_MARKS = '1'
    # Ray walks end at the root while the structure builder is off (emit/intersect.rs).
    VICTORY_BVH_MISS = '1'
    # Memory compares on the card instead of the CPU: 1024 MB fits 8 GB cards without pushing textures over PCIe;
    # pre-ask hot 2 MiB write-watch pieces every 2 ms (`VICTORY_ASK_EARLY`), skip redundant landings,
    # keep freed buffers on >=12 GB free RAM, and spin-wait 31/32 Sleep(0) polls.
    VICTORY_CARD_BUFFERS_MIN_MB = '1'; VICTORY_CARD_BUFFERS_MB = '1024'; VICTORY_ASK_EARLY = '2'; VICTORY_LAND_SKIP = '1'; VICTORY_SLEEP_SPIN = '32'; VICTORY_KEEP_FREED = '1'
    VICTORY_TEXTURE_MAX_DIM = '1024'; VICTORY_SMART_COPY_BACK = '1'; VICTORY_REFRESH_STAMP = '1'; VICTORY_PORT_GUARD = '1'; VICTORY_PORT_JOURNAL = '1'; VICTORY_LIMIT_IDLE_LIST_TRIM = '1'
    VICTORY_SEND_COPIED_FIND = '1'; VICTORY_STAGING_NO_ZERO = '1'; VICTORY_PIPELINE_WAIT_BACKLOG = '64'
    VICTORY_MEMORY_FRESH = '1'; VICTORY_MEMORY_ARENAS_AHEAD = '1'; VICTORY_FILES_BUFFERED = '1'; VICTORY_SECTION_MB = '2'
    # PR #18 parallel submit/refresh stack (VICTORY_PIPELINE_SAMPLER_TABLE left '0': invalidated cached static-sampler PSOs and lost ~3.6 FPS in A/B testing).
    VICTORY_PIPELINE_SAMPLER_TABLE = '0'; VICTORY_REFRESH_SET = '1'; VICTORY_TITLE_WRITE_RANGE = '1'; VICTORY_UNDER_PARTS = '1'; VICTORY_SEND_THREAD = '1'
    # Round 3 GPU/CPU submit tuning: lazy compare + narrow dependency range on the 174 MB heap (`VICTORY_LAZY_*`), plus direct CPU descriptor copies (`VICTORY_DESC_MEMCPY`).
    VICTORY_LAZY_COMPARE_MB = '64'; VICTORY_LAZY_NARROW = '1'; VICTORY_DESC_MEMCPY = '1'
    # Wave 4 perf & stability pack: leave out decal defrag (02384a60fda6f2d0) + heat haze (731a39171b568298) in every build,
    # keep console early depth-stencil tests (`VICTORY_EARLY_DEPTH`), and keep large write-combined shader writes on the card (`VICTORY_WC_NO_BACK`).
    VICTORY_LEAVE_OUT = '02384a60fda6f2d0,731a39171b568298'; VICTORY_EARLY_DEPTH = '1'; VICTORY_WC_NO_BACK = '1'; VICTORY_WC_NO_BACK_MIN_KB = '1024'
    # Series S presents the interface as a second plane: laid over the game (compose.rs), else black before gameplay.
    VICTORY_COMPOSE = '1'
}
# Ray tracing mostly off. The structure builder cannot run on NVIDIA (its 64-lane programs are refused; upstream
# Marvisak/VIctory pull request 2311), so every ray misses, and the passes that turn misses into light made rooms go
# white depending on the view angle. rt_off_hashes.txt lists the 1,000 CS_RaytracingResolve and 34 traced-shadow
# shaders, which are skipped. The screen-probe and visibility traces keep running: skipping those too left their
# outputs as garbage (rainbow glitter everywhere).
$rtList = Join-Path $PSScriptRoot 'rt_off_hashes.txt'
if (-not $RayTracing -and (Test-Path -LiteralPath $rtList -PathType Leaf)) {
    $settings.VICTORY_SKIP_PIPELINES = (Get-Content -LiteralPath $rtList -Raw).Trim()
}
if ($Quality) {
    # Stretched/jumping bodies: relay stage 1 and no card steps (avatarmanz/VIctory-7900XTX issue 13,
    # fxceless/victory-fork issue 89). Rainbow skin: texture refreshes wait for the runtime's remapping.
    # Costs about 7 fps (the submitting thread waits about 30 ms a frame for the card).
    $settings.VICTORY_RELAY = '1'; $settings.VICTORY_CARD_STEPS = '0'; $settings.VICTORY_TEXTURE_NO_WAIT = '0'
}
# The render scale is the rendered height over the output height (Series S 1080, Series X 2160).
$outHeight = if ($SeriesX) { 2160 } else { 1080 }
$console = if ($SeriesX) { 'X' } else { 'S' }
if (-not $SeriesX) {
    # End-to-end 1080p on Series S: report 1920x1080 to DXGI so the UI plane isn't rendered at 4K,
    # and keep 1536 MiB (not 4K's 3072 MiB) reserved for targets on 8 GB cards.
    $settings.VICTORY_DISPLAY_MODE = '1920x1080'
    $settings.VICTORY_CARD_ROOM_FOR_TARGETS_MB = '1536'
}
if ($Resolution) {
    if ([int]$Resolution -gt $outHeight) {
        Write-Host "Series $console outputs ${outHeight}p: ${Resolution}p is above it."
        exit 1
    }
    $settings.VICTORY_RENDER_SCALE = ([int]$Resolution / $outHeight).ToString('0.####', [Globalization.CultureInfo]::InvariantCulture)
}
if ($Adapter) { $settings.VICTORY_ADAPTER = $Adapter }
if ($Telemetry -or $Build -eq 'diag') { $settings.VICTORY_TELEMETRY = '1' }
if ($PSBoundParameters.ContainsKey('WindowsBarMB')) {
    $settings.VICTORY_WINDOWS_BAR_MB = $WindowsBarMB.ToString([Globalization.CultureInfo]::InvariantCulture)
} else {
    # Without -WindowsBarMB, PCs with under 24 GB of RAM get 3072 (PR #6). Windows lets a card share at most half
    # the RAM, and the windows filled that on a 16 GB PC (RTX 3060) about a minute into the world (0x8007000E, then
    # a driver fault). 32 GB and more never got there, so they keep the runtime default (0, off).
    $ram = try { (Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory } catch { 0 }
    if ($ram -gt 0 -and $ram -lt 24GB) {
        $settings.VICTORY_WINDOWS_BAR_MB = '3072'
        Write-Host "$([math]::Round($ram / 1GB)) GB of RAM: title memory windows in the card's memory the CPU maps, up to 3 GB (-WindowsBarMB 0 turns this off)"
    }
}
foreach ($k in $More.Keys) { $settings[$k] = $More[$k] }
$scale = [double]::Parse($settings.VICTORY_RENDER_SCALE, [Globalization.CultureInfo]::InvariantCulture)
Write-Host "Series $console, rendering at $([int]($outHeight * $scale))p (render scale $($settings.VICTORY_RENDER_SCALE))"

$victory = Join-Path $PSScriptRoot "..\target\$Build\victory.exe"
if (-not (Test-Path -LiteralPath $victory -PathType Leaf)) { Write-Host "No $victory. Build it first (README.md)."; exit 1 }
if (-not (Test-Path -LiteralPath $Exe -PathType Leaf)) { Write-Host "No $Exe."; exit 1 }
if ($OptiScaler -and -not (Test-Path -LiteralPath (Join-Path $OptiScaler 'OptiScaler.dll') -PathType Leaf)) {
    Write-Host "No OptiScaler.dll in $OptiScaler"; exit 1
}
if ($FrameGen -and -not $OptiScaler) {
    Write-Host "-FrameGen needs -OptiScaler <folder>"; exit 1
}
if (-not $NoSmoothMotion) {
    # A copy under the name the NVIDIA App's Smooth Motion profile is set for, refreshed when the build changes.
    $sm = Join-Path (Split-Path $victory) 'victory_sm.exe'
    if (-not (Test-Path -LiteralPath $sm -PathType Leaf) -or (Get-Item -LiteralPath $sm).LastWriteTime -lt (Get-Item -LiteralPath $victory).LastWriteTime) {
        Copy-Item -LiteralPath $victory -Destination $sm -Force -ErrorAction Stop
    }
    $victory = $sm
}

function Set-IniValue([string]$Text, [string]$Section, [string]$Key, [string]$Value) {
    $lines = $Text -split "`r?`n"
    $in = $false; $done = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\[(.+)\]\s*$') { $in = ($Matches[1] -eq $Section); continue }
        if ($in -and -not $done -and $lines[$i] -match ('^' + [regex]::Escape($Key) + '\s*=')) { $lines[$i] = "$Key=$Value"; $done = $true }
    }
    if (-not $done) { Write-Warning "OptiScaler.ini: no $Key in [$Section]" }
    $lines -join "`r`n"
}

function Initialize-Opti([string]$RunnerExe, [string]$OptiDir, [string]$UpscalerName, [bool]$UseFrameGen) {
    $to = Join-Path (Split-Path $RunnerExe -Parent) 'opti'
    New-Item -ItemType Directory -Force $to | Out-Null
    $stamp = Join-Path $to 'optiscaler.from'
    $from = (Get-Item (Join-Path $OptiDir 'OptiScaler.dll')).LastWriteTimeUtc.Ticks.ToString() + ' ' + $OptiDir
    if (-not (Test-Path $stamp) -or (Get-Content $stamp -Raw).Trim() -ne $from) {
        Get-ChildItem $OptiDir -File | Where-Object { $_.Extension -in '.dll', '.ini' } | Copy-Item -Destination $to -Force
        Get-ChildItem $OptiDir -Directory | Where-Object { $_.Name -ne 'Licenses' } | Copy-Item -Destination $to -Recurse -Force
        Copy-Item (Join-Path $OptiDir 'OptiScaler.dll') (Join-Path $to 'dxgi.dll') -Force
        Remove-Item (Join-Path $to 'OptiScaler.dll') -Force -ErrorAction SilentlyContinue
        Set-Content $stamp $from
    }
    $ini = Get-Content (Join-Path $OptiDir 'OptiScaler.ini') -Raw
    $ini = Set-IniValue $ini 'Upscalers' 'Dx12Upscaler' $UpscalerName
    if ($UseFrameGen) {
        $ini = Set-IniValue $ini 'FrameGen' 'Enabled' 'true'
        $ini = Set-IniValue $ini 'FrameGen' 'FGInput' 'upscaler'
        $ini = Set-IniValue $ini 'FrameGen' 'FGOutput' 'fsrfg'
        $ini = Set-IniValue $ini 'FSRFG' 'AllowAsync' 'true'
        $ini = Set-IniValue $ini 'OptiFG' 'DisableHUDFix' 'true'
    } else {
        $ini = Set-IniValue $ini 'FrameGen' 'Enabled' 'false'
    }
    if ($Telemetry) {
        $ini = Set-IniValue $ini 'Log' 'LogToFile' 'true'
    }
    Set-Content (Join-Path $to 'OptiScaler.ini') $ini -NoNewline
    $copy = Join-Path $to (Split-Path $RunnerExe -Leaf)
    if (-not (Test-Path $copy) -or (Get-Item $copy).LastWriteTimeUtc -ne (Get-Item $RunnerExe).LastWriteTimeUtc -or (Get-Item $copy).Length -ne (Get-Item $RunnerExe).Length) {
        Copy-Item $RunnerExe $copy -Force
    }
    $d3d12 = Join-Path (Split-Path $RunnerExe -Parent) 'D3D12'
    if (Test-Path -LiteralPath $d3d12 -PathType Container) {
        $toD3d12 = Join-Path $to 'D3D12'
        New-Item -ItemType Directory -Force $toD3d12 | Out-Null
        Copy-Item (Join-Path $d3d12 '*') $toD3d12 -Recurse -Force
    }
    $copy
}

$Exe = (Resolve-Path -LiteralPath $Exe).Path
$gameDir = Split-Path -Parent $Exe
if ($OptiScaler) {
    $victory = Initialize-Opti $victory (Resolve-Path $OptiScaler).Path $Upscaler $FrameGen.IsPresent
    $optiDir = Split-Path -Parent $victory
    if ($FrameGen -and (Test-Path (Join-Path $optiDir 'amd_fidelityfx_dx12.dll'))) {
        $FsrDll = Join-Path $optiDir 'amd_fidelityfx_dx12.dll'
    } elseif (Test-Path (Join-Path $optiDir 'amd_fidelityfx_upscaler_dx12.dll')) {
        $FsrDll = Join-Path $optiDir 'amd_fidelityfx_upscaler_dx12.dll'
    } elseif (Test-Path (Join-Path $gameDir 'amd_fidelityfx_upscaler_dx12.dll')) {
        $FsrDll = Join-Path $gameDir 'amd_fidelityfx_upscaler_dx12.dll'
    } else {
        Write-Host "No amd_fidelityfx_dx12.dll or amd_fidelityfx_upscaler_dx12.dll found for OptiScaler."; exit 1
    }
} elseif (-not $FsrDll) {
    $candidate = Join-Path $gameDir 'amd_fidelityfx_upscaler_dx12.dll'
    if (Test-Path $candidate) { $FsrDll = $candidate }
}
if ($FsrDll -and (Test-Path $FsrDll)) {
    $settings.VICTORY_FSR_DLL = (Resolve-Path $FsrDll).Path
    $settings.VICTORY_OWN_UPSCALER = '0'
    if (-not $Resolution -and -not $More.ContainsKey('VICTORY_RENDER_SCALE')) {
        $settings.Remove('VICTORY_RENDER_SCALE')
    }
}
# (Other settings left over in this window go; where your files are stays.)
$paths = 'VICTORY_CONFIG', 'VICTORY_GAME_DIR', 'VICTORY_CACHE_DIR', 'VICTORY_DATA_DIR'
Get-ChildItem Env:VICTORY_* | Where-Object { $_.Name -notin $paths } | ForEach-Object { Remove-Item "Env:$($_.Name)" }
foreach ($k in $settings.Keys) { Set-Item "Env:$k" $settings[$k] }
$runArgs = @('run', $Exe, '--execute')
if (-not $SeriesX) { $runArgs += @('--console', 'series-s') }
Push-Location -LiteralPath (Join-Path $PSScriptRoot '..')   # victory.toml is looked for here
try {
    & $victory @runArgs
    $exitCode = $LASTEXITCODE
} finally {
    Pop-Location
}
exit $exitCode
