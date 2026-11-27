# AI & Developer Handoff Guide — NVIDIA-MEGALOUD-3070

This document gives incoming developers and AI coding agents everything needed to build, pre-warm, launch, monitor telemetry, diagnose known bottlenecks, and continue optimization work on **NVIDIA-MEGALOUD-3070**.

Reference hardware tested so far:
- **OS:** Windows 10 22H2 (build `19045`)
- **CPU / RAM:** Intel i7-10700K (8C/16T), ~32 GB RAM
- **GPU:** NVIDIA GeForce RTX 3070 8 GB

---

## 1. Repository State & Branch Lineage

Branch `main` (forked from `VIctory-OptiMegaPolska`, branch `optimegapolska`):
- `4283b65` — Baseline: `victory-nvidia-megafork` + OptiScaler/DLSS bridge (`fidelityfx.rs`, `external.rs`) + HDR NaN/Inf sanitizer + `smart_back.rs` + `stamp.rs` + `turbo.rs` + `telemetry.rs` + `VICTORY_TEXTURE_MAX_DIM=1024` + `VICTORY_SLEEP_SPIN=32`.
- `b6ba921` — Guard (`VICTORY_PORT_GUARD=1`), Journal (`VICTORY_PORT_JOURNAL=1`), Idle List Trim (`VICTORY_LIMIT_IDLE_LIST_TRIM=1`), and default `diag` telemetry in `scripts/play-nvidia.ps1`.
- `1fe8502` — DualSense / DualSense Edge native USB & Bluetooth HID input (`025abd3`, `dualsense.rs`, `gameinput.rs`).
- `d2dd97d` — PR #18 streaming/CPU optimizations (`VICTORY_SEND_COPIED_FIND=1`, `VICTORY_STAGING_NO_ZERO=1`, `VICTORY_PIPELINE_WAIT_BACKLOG=64`, `VICTORY_MEMORY_FRESH=1`, `VICTORY_MEMORY_ARENAS_AHEAD=1`, `VICTORY_FILES_BUFFERED=1`).

---

## 2. Preparing the Game for Launch & Testing

### 2.1 Local Configuration (`victory.toml`)
- `victory.toml` is gitignored. Create it once from `victory.example.toml`:
  ```powershell
  Copy-Item .\victory.example.toml .\victory.toml
  ```
- Point `[paths].game_dir` to the external folder holding the user's title dump (`game_scarlett_master.exe` and companion files). **Never commit binaries, dumps, saves, or caches.**

### 2.2 Agility SDK & Building (`diag` vs `release`)
Windows 10 requires app-local D3D12 Agility SDK (`1.620.2`, SM 6.6).

1. **Install Agility SDK once:**
   ```powershell
   cargo xtask agility
   ```
2. **Build `diag` (MANDATORY: include `--features diagnostics`!):**
   ```powershell
   cargo build --profile diag --features diagnostics --locked -p victory
   ```
   > **CRITICAL:** `cargo build --profile diag` *without* `--features diagnostics` compiles out `telemetry.rs`, `book.rs`, `copystat.rs`, and diagnostics logging (`run-<pid>.jsonl` will never be created!). Always pass `--features diagnostics`.
3. **Build `release` and stage `D3D12Core.dll`:**
   ```powershell
   cargo build --release --locked -p victory
   if (Test-Path target\diag\D3D12) {
       New-Item -ItemType Directory -Force target\release\D3D12 | Out-Null
       Copy-Item target\diag\D3D12\* target\release\D3D12\ -Force
   }
   ```
4. Verify SDK resolution:
   ```powershell
   .\target\diag\victory.exe config
   # Confirm output mentions app-local SDK 620 and D3D12Core.dll
   ```

### 2.3 OptiScaler + DLSS Setup & Critical Invariants
If launching with `-OptiScaler <dir>`:
- `<dir>` must contain:
  - `OptiScaler.dll` (built with Agility SDK 1.614.1+ headers / `kCLSID_D3D12DeviceFactory`)
  - `amd_fidelityfx_upscaler_dx12.dll` (and `amd_fidelityfx_dx12.dll` if testing `-FrameGen`)
  - Official NVIDIA-signed `nvngx_dlss.dll`
  - `OptiScaler.ini`
- `scripts\play-nvidia.ps1` automatically:
  - Copies `victory_sm.exe` and the adjacent `D3D12\` folder into `<dir>` whenever timestamps/sizes change.
  - Configures `OptiScaler.ini` (`Dx12Upscaler=dlss|xess|fsr21`).
  - Sets `VICTORY_FSR_DLL` and **`VICTORY_OWN_UPSCALER = '0'`**, and **removes `VICTORY_RENDER_SCALE`** (unless `-Resolution` or `-More @{VICTORY_RENDER_SCALE=...}` was explicitly passed).
  - **DO NOT** set `VICTORY_OWN_UPSCALER = '1'` or force `VICTORY_RENDER_SCALE` when using `-OptiScaler` / `VICTORY_FSR_DLL`: patching `0x28ef6b2` / `0x6300ba8` causes the title to bypass OptiScaler or render a black 3D world.

### 2.4 Shader & Pipeline Pre-Warming
Whenever the shader translator changes (producing a new translator hash, e.g. `ac7832cffc523ee7`) or the NVIDIA driver updates:
1. Pre-translate all game shaders once:
   ```powershell
   .\target\release\victory.exe shaders
   ```
2. Pre-compile every pipeline recorded in the pipeline book into the NVIDIA driver's disk shader cache:
   ```powershell
   .\target\release\victory.exe warm
   ```
   - Example baseline from testing: `83,593` known pipelines (`79,701` warmed across 10 processes in `264 s`; `median 0.4 ms`, `p99 522.5 ms`, `max 5,741 ms`).
   - Recommended NVIDIA Control Panel setting: **Shader Cache Size = 10 GB or Unlimited** to avoid driver cache eviction.
   - To record new pipelines encountered in new areas during gameplay, pass `-More @{VICTORY_PIPELINE_BOOK='1'}` and run `victory.exe warm` afterwards.

### 2.5 Launcher Flags (`scripts\play-nvidia.ps1`)
- Defaults to **Series S** (`--console series-s`, 1080p output), `-Build diag`, `-Upscaler dlss`, and **auto-enables `VICTORY_TELEMETRY='1'` when `-Build diag`**.
- Note: There is **no** `-SeriesS`, `-Dlss`, or `-NoFrameGenReady` flag (`-SeriesX`, `-Upscaler dlss|xess|fsr31`, `-FrameGen`, `-Quality`, `-RayTracing`, `-Resolution`, `-Telemetry`, `-NoSmoothMotion`, `-Build diag|release`, `-More @{...}` are the valid switches).
- Launch examples:
  ```powershell
  # Diag + OptiScaler DLSS + live telemetry (default)
  .\scripts\play-nvidia.ps1 -Exe F:\Games\YourTitle\game_scarlett_master.exe -OptiScaler C:\path\to\OptiScaler

  # Release + OptiScaler DLSS
  .\scripts\play-nvidia.ps1 -Exe F:\Games\YourTitle\game_scarlett_master.exe -OptiScaler C:\path\to\OptiScaler -Build release
  ```

---

## 3. Telemetry Monitoring & Analysis

### 3.1 Output Files & Schema (`crates/victory-gpu/src/telemetry.rs`)
- Active only when compiled with `--features diagnostics` and `VICTORY_TELEMETRY=1` (or `<dir>`).
- Default output directory: `%LOCALAPPDATA%\victory\cache\telemetry\` (or `$env:VICTORY_CACHE_DIR\telemetry\`).
- Files created on the **first `Present`** (written every `VICTORY_TELEMETRY_MS`, default `2000` ms):
  1. `run-<pid>.jsonl` — one JSON object per interval:
     ```json
     {"elapsed_s":94.93,"frame":1575,"frames_delta":30,"fps":14.64,"frame_ms_avg":68.31,"frame_ms_min":56.15,"frame_ms_p95":92.04,"frame_ms_max":92.59,"drawn":159891,"dispatched":48071,"dropped":0,"cache_hits":3688,"cache_misses":0,"pso_ok":1587,"pso_refused":9,"shader_fail":0}
     ```
  2. `run-<pid>-shaders.json` — live snapshot containing `translate_ok`, `translate_failed_count`, `pipeline_ok`, `pipeline_compile_ms_total`, `pipeline_refused_count`, `slowest_pipelines`, `top_dropped_reasons`, `pipeline_refused`, `translate_failed`, and `top_called_pipelines`.

### 3.2 Interpreting Metrics (Crucial for A/B Benchmarks)
- **Always separate startup/loading (`<= 55s`) from In-World (`> 55s`):**
  - During the first ~50–55 seconds (logos, menus, initial world load), `fps` mixes 30 FPS menu intervals with heavy loading-screen frame stalls (`150–400+ ms` p95).
  - Compare **`In-World (>55s)`** `AvgFPS`, `MinFPS`, `AvgFrameMs`, `AvgP95Ms`, and settled intervals alongside `drawn` count (`~85k–175k` draws depending on camera angle) so heavier camera views aren't misread as regressions.
- Check **`cache_misses` and `shader_fail`**: both should be `0` after pre-warming (`pso_refused` is typically `9` on NVIDIA for unsupported 64-lane RT shaders).

### 3.3 PowerShell Live Check & Wait-Until-Exit Monitor Script
```powershell
$p = Get-Process victory* -ErrorAction SilentlyContinue | Sort-Object StartTime -Descending | Select-Object -First 1
if (-not $p) { Write-Host "No victory process running"; exit 0 }
Write-Host "Monitoring $($p.ProcessName) PID $($p.Id) started $($p.StartTime)"
$p.WaitForExit()
$f = "$env:LOCALAPPDATA\victory\cache\telemetry\run-$($p.Id).jsonl"
if (Test-Path $f) {
    $rows = Get-Content $f | ForEach-Object { $_ | ConvertFrom-Json }
    $last = $rows[-1]
    $avgFps = ($rows | Measure-Object fps -Average).Average
    $maxFps = ($rows | Measure-Object fps -Maximum).Maximum
    $avgMs = ($rows | Measure-Object frame_ms_avg -Average).Average
    $avgP95 = ($rows | Measure-Object frame_ms_p95 -Average).Average
    $totDrop = ($rows | Measure-Object dropped -Sum).Sum
    Write-Host ("Final ($($rows.Count) intervals, $($last.elapsed_s)s, frame $($last.frame)): Overall AvgFPS={0:N2}, MaxFPS={1:N2}, AvgFrameMs={2:N1}, AvgP95Ms={3:N0}, TotalDropped={4}" -f $avgFps,$maxFps,$avgMs,$avgP95,$totDrop)
    $iw = $rows | Where-Object { $_.elapsed_s -gt 55 }
    if ($iw.Count -gt 0) {
        Write-Host ("In-World (>55s, $($iw.Count) intervals): AvgFPS={0:N2}, MinFPS={1:N2}, MaxFPS={2:N2}, AvgFrameMs={3:N1}, AvgP95Ms={4:N0}" -f ($iw | Measure-Object fps -Average).Average, ($iw | Measure-Object fps -Minimum).Minimum, ($iw | Measure-Object fps -Maximum).Maximum, ($iw | Measure-Object frame_ms_avg -Average).Average, ($iw | Measure-Object frame_ms_p95 -Average).Average)
    }
    $rows | Select-Object -Last 3 | ForEach-Object { $_ | ConvertTo-Json -Compress }
}
```

---

## 4. Current Issues & Bottlenecks

1. **CPU Submission Frame Time (~68–84 ms in `diag`, ~12.3–15.5 FPS in-world on RTX 3070 / i7-10700K):**
   - GPU pixel cost is well under budget on Series S + DLSS, while the submitting thread (`Host::submit`, refreshes, descriptor heap work, draw dispatch) still limits in-world FPS.
2. **Pre-existing Unit Test Compile Errors in `victory-gpu`:**
   - `cargo test -p victory-gpu` fails to compile its test target on two pre-existing items:
     - `crates/victory-gpu/src/watch.rs` (`rearm_tests` at lines ~5710–5739): `NOT_REARMED` and `rearm_guard` are out of scope in the root `tests` module.
     - `crates/victory-gpu/src/pipeline.rs:873`: test returns `[&str; 2]` where `HashSet<String>` is expected.
   - Note: `cargo test -p victory-hle -- dualsense` compiles and passes (`6 passed, 0 failed`).
3. **Unseen Pipeline Permutations & World-Load Spikes (`<55s`):**
   - `victory.exe warm` only warms pipelines already saved in the pipeline book. Entering new regions/cutscenes compiles new PSOs (slowest observed up to `5.74 s`), causing startup/loading stalls or dropped draws when `VICTORY_PIPELINE_WAIT_BACKLOG=64` trips.
4. **Transient Character / Streaming Artifacts:**
   - Temporary black face (e.g. Jason in an initial streamed frame) has been observed and resolves on its own once texture uploads / character bakes finish.
5. **`VICTORY_SKIP_PIPELINES` & Release-Build Check:**
   - Verify whether `VICTORY_SKIP_PIPELINES` (`scripts/rt_off_hashes.txt` skipping 1,034 RT shaders) runs cleanly in `release` (`pipeline.rs` is `#[cfg(windows)]` without `diagnostics`, though `play-nvidia.ps1`'s older comment says otherwise). Keep an eye on `run-<pid>-shaders.json` in `diag` for any newly encountered slow RT shaders.
6. **DualSense Scope:**
   - `dualsense.rs` provides USB/Bluetooth HID input (sticks, triggers, buttons, D-pad) only; it does **not** implement PS5 adaptive/dynamic trigger resistance or DualSense haptics.

---

## 5. Likely Next Steps in Development

1. **Fix `victory-gpu` `lib test` Build Errors:**
   - Scope `watch.rs::rearm_tests` (`guard::rearm_guard` / `NOT_REARMED`) and convert `pipeline.rs:873` array to `.into_iter().map(String::from).collect()` so `cargo test -p victory-gpu` compiles and runs `idle_trim_*`, `overlapping_tests`, `detile_covers_tests`, `a_texture_gives_its_piece_back_when_it_goes`, and `an_arena_is_wanted_ahead_only_with_room_for_it`.
2. **Profile & Port Remaining `POLSKAGUROM` Sweep / Submission Optimizations:**
   - Port `VICTORY_BATCHED_SWEEP=1` (`POLSKAGUROM` `45422b4`, spreading `sweep()` passes one per safe frame via `SweepSchedule`) cleanly onto `host.rs::sweep()`.
   - Profile `release` runs (ETW / `VICTORY_FRAME_LOG` / `copystat` in `diag`) to locate the top remaining CPU hotspots inside `host.rs` and `descriptor/host.rs`.
3. **Expand Pipeline Book Coverage & Tune `VICTORY_PIPELINE_WAIT_BACKLOG`:**
   - Play through new world/city/driving routes with `-More @{VICTORY_PIPELINE_BOOK='1'}` and run `victory.exe warm` to cache newly discovered pipelines.
   - A/B test `VICTORY_PIPELINE_WAIT_BACKLOG` (`32` vs `64` vs `128`) during high-speed driving for pop-in vs hitch balance.
4. **OptiScaler Frame Generation & Reflex Testing:**
   - Validate `-FrameGen` in `play-nvidia.ps1` (`amd_fidelityfx_dx12.dll` + OptiFG) against native Smooth Motion (`victory_sm.exe`) for frame pacing and HUD artifacts.
5. **Runtime Stability & Visual Parity Audits:**
   - Run longer driving/city routes (5+ minutes) comparing `in-world` `p95` frame times, `TotalDropped`, VRAM commit, and visual checks (Jason face/skin bake settle time, vegetation, foliage, water, cutscenes).
