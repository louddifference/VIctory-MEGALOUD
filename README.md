# NVIDIA-MEGALOUD-3070 (8 GB NVIDIA / OptiScaler + POLSKAGUROM + PR #18 Fork)

A fork of [rorodev6/victory-nvidia-megafork](https://github.com/rorodev6/victory-nvidia-megafork) (itself built on [trustno1-coder/VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA), [avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX), [fxceless/victory-fork](https://github.com/fxceless/victory-fork), and [Marvisak/VIctory](https://github.com/Marvisak/VIctory)) tuned for **8 GB NVIDIA GPUs** (tested on RTX 3070 8 GB, i7-10700K, 32 GB RAM, Windows 10 22H2 build 19045). The upstream `victory-nvidia-megafork` README follows below.

**This repository contains no game files, code, or assets.** You need your own copy of the title.
It is not affiliated with or endorsed by the title's developer or publisher. Licensed GPL-3.0-or-later.

[AI / Developer Handoff Guide (HANDOFF.md)](HANDOFF.md) · [Agent Setup Guide](AGENTS.md) · [Build & Run (Quick Start)](#build-and-run-quick-start) · [NVIDIA Testing Guide](NVIDIA-TESTING.md) · [Credits](#credits)

## What's Added on Top of `rorodev6/victory-nvidia-megafork`

- **OptiScaler / FidelityFX Upscaling & Shader Fixes:**
  - FidelityFX DX12 upscaler bridge (`fidelityfx.rs`, `crates/victory-gpu/src/external.rs`, `object.rs`, `list.rs`, `list/thin.rs`, `resource.rs`, `draw.rs`, `victory-hle/src/modules/mod.rs`) enabling **OptiScaler** (`DLSS`, `XeSS`, or `FSR 3.1`) via `-OptiScaler`.
  - HDR / shader `NaN`/`Inf` sanitizer (`VICTORY_NAN_SCRUB=1` in `emit/lower.rs`).
  - `VICTORY_TEXTURE_MAX_DIM=1024`, `VICTORY_SMART_COPY_BACK=1` (`smart_back.rs`), `VICTORY_REFRESH_STAMP=1` (`stamp.rs`), and `VICTORY_SLEEP_SPIN=32`.
- **POLSKAGUROM Ports (Guard, Journal, Idle List Trim):**
  - `VICTORY_PORT_GUARD=1` (`watch.rs`, `host.rs`).
  - `VICTORY_PORT_JOURNAL=1` (`port_journal.rs`, `descriptor.rs`, `host.rs`, `queue/behind.rs`, `watch.rs`).
  - `VICTORY_LIMIT_IDLE_LIST_TRIM=1` (`list.rs`, `host.rs`) — spreads routine idle command-list releases to 4 host lists per frame (uncapped only under critical VRAM pressure).
- **`trustno1-coder/VIctory-NVIDIA` PR #18 Streaming & CPU Optimizations:**
  - `VICTORY_SEND_COPIED_FIND=1` (`029d7ef`, `shadow.rs`) — `BTreeMap` start-address lookup for title buffer copies instead of scanning all carded copies.
  - `VICTORY_STAGING_NO_ZERO=1` (`f194396`, `pool.rs`, `texture.rs`, `texture/ahead.rs`) — skips CPU zero-filling reused texture staging pieces when detiling covers every byte read.
  - `VICTORY_PIPELINE_WAIT_BACKLOG=64` (`7260fc1`, `pipeline/make.rs`) — stops blocking up to `VICTORY_PIPELINE_WAIT_MS` on unseen pipelines when >64 are queued.
  - `VICTORY_MEMORY_FRESH=1` (`6bf9b09`, `memory.rs`, `shadow.rs`) & `VICTORY_MEMORY_ARENAS_AHEAD=1` (`745c59b`, `memory.rs`) — marks fresh arenas/directory as already taken at page 1 and prepares the next arena on a background thread.
  - `VICTORY_FILES_BUFFERED=1` (`755115e`, `files.rs`) — enables OS file caching on synchronous read-only package opens.
  - `VICTORY_SEND_THREAD=1`, `VICTORY_REFRESH_SET=1`, `VICTORY_TITLE_WRITE_RANGE=1`, `VICTORY_UNDER_PARTS=1` (`e0703c1` / `cdef339`, `host/send_thread.rs`, `host/sets.rs`, `host/lean.rs`, `host.rs`, `shadow.rs`, `watch.rs`) — offloads D3D12 command-list submission onto a dedicated worker thread, deduplicates per-submission refresh sets, narrows title-write range queries, and parallelizes sub-piece shadow compares/copies. *(`VICTORY_PIPELINE_SAMPLER_TABLE` is ported behind its flag with default `'0'` in `scripts\play-nvidia.ps1`: enabling it invalidated cached static-sampler PSOs and regressed settled frame time from `66.3 ms` to `91–99 ms` on RTX 3070.)*
  - Tuned 8 GB / 8-core launcher defaults in `scripts\play-nvidia.ps1`: `VICTORY_ASK_EARLY=2` (background pre-asking of hot 2 MiB write-watch ranges; `+0.85 FPS` and `-11.1 ms` p95 across 22.4 min in `run-32528`), keeping `VICTORY_CARD_BUFFERS_MIN_MB=1` (`2.3 hr` rock-solid in `run-20520`), `VICTORY_CARD_ROOM_FOR_TARGETS_MB=1536`, and `6/4/4` worker threads (`run-25288`). *(Upstream PRs #57, #59, #60, and #76 were A/B tested in `run-26120`, `run-34864`, `run-14328`, and `run-27348` and intentionally omitted after regressing `-0.5` to `-2.3 FPS` and causing multi-hour decay on 8 GB RTX 3070.)*
- **Track 2 NVIDIA Correctness & Memory Safety Fixes (`trustno1-coder/VIctory-NVIDIA` PRs #23, #24, #28, #29, #30):**
  - PR `#23` (`bcpack.rs`) — restricts BC7 rotation to modes `4 | 5`.
  - PR `#29` (`ambient.rs`) — drops magenta/violet/blue probe garbage in ambient lighting raises.
  - PR `#28` (`descriptor.rs`, `descriptor/host.rs`, `draw.rs`) — validates `HostHeap::id()` before releasing dynamic descriptor slots back to a heap.
  - PR `#24` (`descriptor/host.rs`, `host.rs`) — clamps out-of-range raw SRV/UAV buffer views (`VICTORY_RAW_VIEW_CLAMP=1` by default).
  - PR `#30` (`shader_cache.rs`, `emit/lower.rs`, `emit/wave64_tests.rs`) — gives 2D compute thread groups unique wave/console thread IDs (`VICTORY_THREAD_TICKET=1` by default).
- **Round 3 CPU/Submit Wall Elimination (`PRs #444, #448, #469 Part 2, #498, #501`):**
  - PR `#448` (`draw.rs`) — densely packs active `HeapRanges` slots and hoists `device_removed()` out of the per-chunk `heap_buffer_pass` loop.
  - PR `#444` & `#469` (`descriptor/host.rs`) — replaces the `HostHeap::dynamic` `Vec<bool>` scan with a `u64` bitset (`0.1 ms` dynamic slot search) and adds direct CPU descriptor copy (`VICTORY_DESC_MEMCPY=1`).
  - PR `#498` (`shadow.rs`, `host/send.rs`, `host.rs`) — removes hot-path scratch clones/allocations in `Shadow::relay_merge`, `send::take`, and `Batch::refresh_front`.
  - PR `#501` (`host/lazy.rs`, `host.rs`, `host/card_steps.rs`) — adds `VICTORY_LAZY_COMPARE_MB=64` and `VICTORY_LAZY_NARROW=1` to compare/track only hot and sweeping pieces of the 174 MB constants heap, cutting `card_steps` planning `9.3–15.1 -> 1.9–3.7 ms`, halving card compares (`~5,580 -> ~2,300–2,544`), and lifting RTX 3070 GPU busy from `59–88%` to `95–98%`.
- **Wave 4 GPU/Shader Perf & Long-Session Stability Fixes (`196e386` + Wave 4):**
  - **PR `#458`** (`victory-shader/src/resource.rs`, `shader_cache.rs`) — adds `Tracer::waterfall_shape` fallback proof for single-block console descriptor waterfall loops (`VICTORY_WATERFALL_SHAPE=1` by default).
  - **`VICTORY_LEAVE_OUT`** (`pipeline.rs`, default `02384a60fda6f2d0,731a39171b568298`) — skips decal heap defragmentation and heat-haze passes in both `diag` and `release` builds.
  - **`VICTORY_EARLY_DEPTH=1`** (`victory-shader/src/emit/*`, `shader_cache.rs`, `queue.rs`) — preserves console `ForceEarlyDepthStencil` on eligible pixel shaders.
  - **`VICTORY_WC_NO_BACK=1` / `VICTORY_WC_NO_BACK_MIN_KB=1024`** (`shadow.rs`, `host.rs`, `watch.rs`, `xmem.rs`) — leaves shader writes in large write-combined buffers (`>=1 MiB`) on the GPU card without CPU write-back.
  - **PR `#58` + Memory/Descriptor Lifetime Fixes** — placed resource/view padding stripping + `1M` cap on ownerless views (`descriptor.rs`, `resource.rs`), split-submit dynamic descriptor slot return (`queue.rs`), aliased texture pinning (`resource.rs`, `object.rs`, `draw.rs`, `ahead.rs`), `ResourceMinLODClamp` preservation (`tiles.rs`), and 21-bit `xmem` physical page recycling (`xmem.rs`, `section_mb.rs`).
- **Tier 1 Memory & Texture Paths:**
  - `detile.rs` (`e5dc2af`, PR #41) — AVX2/SSE2 SIMD fast path for Xbox micro-tile texture detiling (`victory-formats`).
  - `VICTORY_SECTION_MB=2` (`6db4a58`, PR #44, `section_mb.rs`, `xmem.rs`, `inplace.rs`) — splits the 6.1 GiB physical page pool into 2 MiB sections to reduce Windows section-lock contention during streaming. *(PRs #22, #34, and #39 were benchmarked and intentionally omitted after causing a `~9 ms` median slowdown and hitches in `run-31788`.)*
- **Controller Input, 1080p Series S Tuning & Telemetry:**
  - `025abd3` (`VICTORY_DUALSENSE`, `dualsense.rs`, `gameinput.rs`) — native USB and Bluetooth HID support for PlayStation 5 **DualSense** and **DualSense Edge** controllers (input only; XInput slots are checked first).
  - End-to-end 1080p Series S defaults in `scripts\play-nvidia.ps1`: `VICTORY_DISPLAY_MODE=1920x1080` (avoids 4K UI plane rendering), `VICTORY_CARD_ROOM_FOR_TARGETS_MB=1536` (frees ~1.5 GB of 8 GB VRAM for streamed textures), and 1:1 `ui.Load` fast path in `compose.rs`.
  - Live per-interval telemetry (`telemetry.rs`: `run-<pid>.jsonl` + `run-<pid>-shaders.json`), enabled by default for `diag` runs in `scripts\play-nvidia.ps1`.

## Measured Progression (RTX 3070 8 GB, i7-10700K, 32 GB RAM, Windows 10 19045)

Measured in `diag` builds (`--features diagnostics`) with Series S profile and OptiScaler DLSS (`VICTORY_TELEMETRY=1`):

| Run | Configuration | Duration / Frames | Overall AvgFPS / AvgMs / P95 | In-World (>55s) AvgFPS / AvgMs / P95 | Settled / Final Interval |
| --- | --- | --- | --- | --- | --- |
| `run-10584` | Baseline (`megafork` + OptiScaler DLSS) | `103.23s` / `1934` | `20.16` / `71.9 ms` / `98 ms` | `10.86` / `110.7 ms` / `152 ms` | `11.12–12.63 FPS` |
| `run-26884` | + Guard (`VICTORY_PORT_GUARD=1`) | `136.39s` / `2344` | `18.28` / `75.7 ms` / `117 ms` | `11.43` / `101.7 ms` / `170 ms` | `12.49–13.24 FPS` (`90.65–99.92 ms` p95) |
| `run-28804` | + Guard + Journal (`VICTORY_PORT_JOURNAL=1`) | `291.42s` / `4511` | `15.81` / `71.8 ms` / `91 ms` | `13.12` / `79.3 ms` / `103 ms` | `15.47 FPS` (`64.64 ms` avg, `77.91 ms` p95) |
| `run-23108` | + Idle List Trim (`VICTORY_LIMIT_IDLE_LIST_TRIM=1`) | `92.66s` / `1901` | `21.55` / `82.7 ms` / `115 ms` | `13.44` / `130.8 ms` / `216 ms` | `12.48 FPS` (`80.14 ms` avg, `99.03 ms` p95) |
| `run-26768` | + PR #18 Top 3 (`SEND_COPIED_FIND`, `STAGING_NO_ZERO`, `WAIT_BACKLOG`) | `206.54s` / `3384` | `16.86` / `71.0 ms` / `95 ms` | `12.30` / `84.4 ms` / `117 ms` | `13.49 FPS` (`74.14 ms` avg, `95.06 ms` p95) |
| `run-30500` | + PR #18 Secondary (`MEMORY_FRESH`, `ARENAS_AHEAD`, `FILES_BUFFERED`) | `94.93s` / `1575` | `18.34` / `154.3 ms` / `434 ms` | `13.05` / `81.7 ms` / `190 ms` | `14.64–14.66 FPS` (`68.21–68.31 ms` avg, `92.04–93.77 ms` p95) |
| `run-13752` | + Series S 1080p End-to-End (`DISPLAY_MODE`, `TARGETS_MB=1536`, 1:1 `compose`) | `84.98s` / `1370` | `20.87` / `312.8 ms` / `565 ms` | `13.72` / `604.4 ms` / `1167 ms` *(incl. 56s load stall)* | `15.90 FPS` (`62.89 ms` avg, `76.91 ms` p95, `0` dropped at 165k draws) |
| `run-31788` | Tier 1 full bundle (`#22,#34,#39,#41,#44`) — *reverted `#22,#34,#39`* | `129.45s` / `1733` | `14.86` / `187.0 ms` / `576 ms` | `12.55` / `80.3 ms` (`83.0 ms` med) / `109 ms` *(full-scene)* | `11.31–13.64 FPS` (`5` hitches `>1.1s`) |
| `run-13236` | PR `#41` AVX2 detiler alone (`#22,#34,#39,#44` off) | `88.32s` / `1446` | `18.58` / `183.6 ms` / `335 ms` | `12.89` / `79.9 ms` (`74.4 ms` med) / `118 ms` *(full-scene)* | `13.85–15.45 FPS` (`0` hitches `>1s`) |
| `run-5192` | **PR `#41` + `#44` (`VICTORY_SECTION_MB=2`)** | `135.32s` / `1875` | `15.48` / `220.4 ms` / `496 ms` | **`13.83` / `72.9 ms` (`72.5 ms` med) / `97 ms`** *(full-scene)* | **`12.47–15.33 FPS`** (`0` hitches `>1s` settled) |
| `run-23732` | + PR #18 Parallel Submit + `VICTORY_PIPELINE_SAMPLER_TABLE=1` | `602.28s` / `16669` | `28.09` / `57.5 ms` / `80 ms` *(menu idle ~550s)* | `10.63` / `95.4 ms` (`93.2 ms` med) / `130 ms` *(full-scene)* | `11.00 FPS` final 30s (`48.4s` PSO compile) |
| `run-8972` | **+ PR #18 Parallel Submit (`VICTORY_PIPELINE_SAMPLER_TABLE=0`)** | `189.07s` / `3462` | `18.87` / `64.4 ms` / `108 ms` | **`14.25` / `71.7 ms` (`66.3 ms` med) / `95 ms`** *(full-scene)* | **`14.82–15.95 FPS`** (`14.10 FPS` all `drawn>50k`, `0` `"being made"`) |
| `run-3228` | Confirmed default PR #18 config (5.8 min) | `348.03s` / `5631` | `16.41` / `66.7 ms` / `94 ms` | **`15.27` / `66.0 ms` (`64.3 ms` med) / `93 ms`** *(full-scene)* | **`16.26 FPS` max** (`0` `"being made"`) |
| `run-32528` | **+ `VICTORY_ASK_EARLY=2`** (22.4 min sustained) | `1345.85s` / `21742` | `16.25` / `71.5 ms` / `107 ms` | **`16.12` / `62.3 ms` (`61.7 ms` med) / `82 ms`** *(full-scene, `n=629`)* | **`17.80 FPS` max** (`16.37 FPS` mid-run, `0` `"being made"`) |
| `run-19480` | `+ VICTORY_CARD_BUFFERS_MIN_MB=0` (short 106s check) | `105.59s` / `1903` | `18.85` / `67.1 ms` / `102 ms` | `14.19` / `71.7 ms` (`67.5 ms` med) | `15.63 FPS` `90–106s` (`15.02` `>=170k` draws) |
| `run-20520` | **Control (`2.31 hr`, `ASK_EARLY=2`, `MIN_MB=1`, `TARGETS=1536`)** | `8314.13s` / `117309` | `14.17` / `75.9 ms` / `101 ms` | **`14.15` / `71.6 ms` (`68.5 ms` med) / `89 ms`** *(`n=4,022`)* | **`15.11 FPS` (`30–60m`), `14.68 FPS` (`>=170k` draws, `0` failed)** |
| `run-26120` | Upstream `#57/#59/#60/#76` (`96 min`) — *omitted* | `5757.82s` / `55204` | `9.74` / `128.5 ms` / `214 ms` | `10.85` / `99.9 ms` (`97.4 ms` med) | Decayed to `6.32 FPS`, `9.67M` `prepare failed` |
| `run-36628` | **Track 2 (`PRs #23,#24,#28,#29,#30`, cold cache)** | `563.24s` / `7963` | `14.14` / `70.0 ms` med / `92 ms` | **`14.70 FPS` med (`68.1 ms`, `360–563s`)** | Matched `run-20520` `14.52 FPS` after `3759` cold compiles |
| `run-6696` | **Track 2 Warm (`min 4–16` in `10 FPS` time-of-day phase)** | `1009.43s` / `10748` | `10.65` / `97.2 ms` med / `128 ms` | `9.90 FPS` (`240–1009s`, `drawn ~95k`) | Matched `run-20520` `min 125–140` (`10.15–10.37 FPS` at `drawn ~105k`) |
| `run-25376` | Round 3 CPU Pack (`#444, #448, #498`) | `282.85s` / `4125` | `14.23 FPS` med (`t>=90s`) | `14.44 FPS` (`69.25 ms`, `min 1–3`) | Tail hit `8–9 FPS` during NPC combat (`266–283s`) |
| `run-8608` | **Round 3 + `LAZY_COMPARE=64`, `LAZY_NARROW=1`, `DESC_MEMCPY=1`** | `215.32s` / `3384` | **`14.93 FPS` med (`60–210s`)** | **`14.91 FPS` (`67.1 ms`, `85 ms` p95)** | **`card_steps` `1.9–3.7 ms`, card compares `-54%`** (`15.5–16.3` peak) |
| `run-4328` | Round 3 + Lazy Repeat (heavy `203k` draw scene) | `146.81s` / `2277` | `12.79 FPS` med (`60–147s`) | `13.03 FPS` (`76.8 ms`, `194k` draws) | **GPU `95–98%` busy** (`1.3–2.8 ms` idle; visuals verified clean) |
| `run-24144` | PR `#458` (`VICTORY_WATERFALL_SHAPE=1`, cold cache, free roam) | `700.74s` / `11209` | `14.02 FPS` med (`>=60s`) | `12.02–13.72 FPS` (`140k–200k` draws) | `0` shader failures across `3,792` shaders (`1,604` PSOs) |
| `run-14620` | **PR `#458` + Wave 4 (`LEAVE_OUT`, `EARLY_DEPTH`, `WC_NO_BACK`, `PR #58`)** | `227.2s` / `3571` | **`14.59 FPS` med (all world)** | **`14.64 FPS` med (`68.3 ms`, `84.7 ms` p95 at `215.5k` draws)** | **`14.95 FPS` tail (`15.91` peak), GPU `97–100%` busy, `0` failures** |

- Warmed `release` build (`--release --locked -p victory`, `83,593` known pipelines pre-warmed via `victory.exe warm`) verified stable after `d2dd97d`.

## Build and Run (Quick Start)

You need [Rust](https://rustup.rs) and Visual Studio C++ Build Tools (with Windows SDK). Set your external game path in `victory.toml` (`Copy-Item .\victory.example.toml .\victory.toml`) before running. See [HANDOFF.md](HANDOFF.md) for full agent/developer setup and telemetry instructions.

1. **Install Windows 10 Agility SDK (once; optional on Windows 11):**
   ```powershell
   cargo xtask agility
   ```

2. **Build `diag` (with telemetry) and/or `release`:**
   ```powershell
   cargo build --profile diag --features diagnostics --locked -p victory
   cargo build --release --locked -p victory
   ```
   *(For `--release` on Windows 10, copy `target\diag\D3D12\` next to `target\release\victory.exe`.)*

3. **Pre-translate shaders & warm known pipelines (strongly recommended before first launch):**
   ```powershell
   .\target\release\victory.exe shaders
   .\target\release\victory.exe warm
   ```

4. **Launch (Series S + OptiScaler DLSS):**
   ```powershell
   # Diagnostics build (writes telemetry automatically to %LOCALAPPDATA%\victory\cache\telemetry\)
   .\scripts\play-nvidia.ps1 -Exe "F:\Games\YourTitle\game_scarlett_master.exe" -OptiScaler "C:\path\to\OptiScaler"

   # Release build
   .\scripts\play-nvidia.ps1 -Exe "F:\Games\YourTitle\game_scarlett_master.exe" -OptiScaler "C:\path\to\OptiScaler" -Build release
   ```

---

# Victory NVIDIA Megafork (Upstream Baseline)

Victory NVIDIA Megafork is an experimental Windows compatibility layer for user-supplied Xbox Series X|S titles. It starts from trustno1-coder's NVIDIA tuning and adds the shared pipeline recovery fix and the Windows 10 Direct3D 12 runtime setup. The retained performance measurements come from the upstream NVIDIA branch.

[Agent setup guide](AGENTS.md) · [Build and first launch](#how-to-run-it) · [Windows 10 setup](#windows-10-setup) · [NVIDIA testing guide](NVIDIA-TESTING.md) · [Credits](#credits) · [AMD megafork](https://github.com/rorodev6/victory-megafork-amd)


## Built from many projects

The NVIDIA base carries changes from several VIctory branches. Its maintainers tested combinations of renderer and launch settings on an RTX 5070. This megafork keeps the sources and upstream measurements below for comparison.

Code that is in this repository:

- [avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX):
  Its threading, write relay, card fills, copy queue and texture
  read-back are all kept.
- [Marvisak/VIctory](https://github.com/Marvisak/VIctory): the original
  compatibility layer under everything else (loader, runtime services,
  Direct3D 12 back end, shader recompiler).
- [fxceless/victory-fork](https://github.com/fxceless/victory-fork) (formerly
  victory-gta6): the fork the 7900 XTX one grew from, the Series S interface
  plane (pull request 1189, Tissma95), which fixed the black menus, and the face
  network fix (pull request 927, tippythetaidum), which made faces move.
- victory-perf, carrying patches from
  [ZigZagBoi1/ScarlettPort](https://github.com/ZigZagBoi1/ScarlettPort): the
  title patches for render scale, the title's own upscaler and the watchdog.
- Through the 7900 XTX fork:
  [DexNom/VIctory](https://github.com/DexNom/VIctory),
  [Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD),
  [FQY55kai/ZJOU-VICTORY](https://github.com/FQY55kai/ZJOU-VICTORY),
  [myokex/victory-amd](https://github.com/myokex/victory-amd), Geckomacabre and
  cxy0072019-sketch.

Projects we ran, tested or studied along the way, whose lessons shaped the
settings and fixes here (none of their code is in this repository unless listed
above):

- ProjectLeonida/Leonida (no longer public): the first attempt, where the
  retail executable's boot was worked through.
- Our own builds of Marvisak/VIctory and fxceless/victory-fork, where the
  ray-walk skip, the half render scale and most of the measurements in the
  table below came from.
- [Belobug/VIctory-Belobug-AMD](https://github.com/Belobug/VIctory-Belobug-AMD)
  builds with its fixes combined.
- [zm0kiemedia/Neptune_VI](https://github.com/zm0kiemedia/Neptune_VI) (formerly
  vicecitybaby).
- [xcl-dev/xcl](https://github.com/xcl-dev/xcl), another layer for the same
  title, read for how the same title behaves there.

Full credits, with what each person contributed, are at the end of this README.

## What this fork changes, and how it gets its frame rate

Everything below is what `scripts\play-nvidia.ps1` turns on. Measured on an
RTX 5070 12 GB with a Ryzen 7 9800X3D, in the prologue:

| Setup | fps | GPU time a frame |
|---|---|---|
| The 7900 XTX fork's own settings, Series X | high, but thousands of draws a frame skipped (the picture jumps) | - |
| With the descriptor fix, Series X, full scale | 6.0 | 110 ms |
| The same, half render scale | 7.2 | 82-88 ms |
| Series S, half scale, own upscaler, ray walks skipped | 11.0 | 33 ms |
| Plus memory compares on the card | 21.8 | about 6 ms |

### Settings that lower the picture a bit

1. **Series S profile** (`--console series-s`). The title believes it runs on
   the smaller console and picks that console's settings. The biggest change
   is resolution: the game image is 1920x1080 instead of the Series X's
   4K-class target. Menus, the HUD and subtitles are still drawn at 4K on a
   separate plane, so they stay sharp.
2. **Half render scale** (`VICTORY_RENDER_SCALE=0.5`). A patch to the title's
   1.0.2.1 executable pins its internal render scale: the 3D world is drawn at
   half width and half height (960x540 on Series S), a quarter of the pixels,
   then stretched back to 1080p. This is why the world is softer than the menus.
   Other resolutions: see [Picking a resolution](#picking-a-resolution).
3. **The title's own upscaler** (`VICTORY_OWN_UPSCALER=1`). On Series S the
   title upscales with AMD FidelityFX (FSR), whose compute programs cannot be
   translated here, so that step drew nothing. A patch makes the title use its
   own temporal upscaler on every profile. It is not a quality setting in
   itself, but Series S needs it for a scale below 1. (Note: when using
   `-OptiScaler`, `play-nvidia.ps1` turns `VICTORY_OWN_UPSCALER=0` and omits
   `VICTORY_RENDER_SCALE` so OptiScaler intercepts the FidelityFX DX12 path.)
4. **Ray walks end at the root** (`VICTORY_BVH_MISS=1`). The part of the title
   that builds its ray-tracing structures is off, so their nodes are stale.
   Instead of walking stale nodes, every box and triangle test is a miss. That
   avoids a hang and saves about 10 ms a frame, but light bounced off nearby
   surfaces is lost, so some dim rooms look darker.

### Settings that make it faster without changing the picture

5. **Memory compares on the card** (`VICTORY_CARD_BUFFERS_MIN_MB=1`,
   `VICTORY_CARD_BUFFERS_MB=1024`). Once the settings above had cut the GPU's
   work, the CPU was the limit: every frame it compared title memory to find
   what the title had changed. These move the compares of copies of 1 MiB or
   more to the graphics card (`1024` MB fits 8 GB cards without pushing textures
   over PCIe).
6. **Wait for new shaders** (`VICTORY_PIPELINE_WAIT_MS=5000`). Draws wait for
   a pipeline still being made instead of being skipped: nothing is missing,
   with a short hitch the first time a place is seen.
7. **NVIDIA Smooth Motion** (by default in `play-nvidia.ps1`). The script
   starts a copy of the build named `victory_sm.exe`; with Smooth Motion turned
   on for that exe in the NVIDIA App, the driver inserts a generated frame
   between real ones, so motion looks about twice as smooth.

### Code changes (what makes it work on NVIDIA at all)

8. **No more skipped draws on NVIDIA** (`VICTORY_DYNAMIC_SLOTS=720896`,
   `crates/victory-gpu/src/descriptor/host.rs`). NVIDIA caps the shader-visible
   view heap at 1,000,000 views, below the 1,245,184 the title asks for.
9. **Series S interface plane** (`VICTORY_COMPOSE=1`,
   `crates/victory-gpu/src/compose.rs`, `host.rs`, `queue.rs`). A compute pass
   lays the 4K interface plane over the 1080p game plane before presenting.
10. **Title patches** (`crates/victory-loader/src/hooks.rs`, `lib.rs`,
    `windows.rs`): render scale, own upscaler, and `VICTORY_NO_WATCHDOG`.
11. **Ray walks end at the root** (`crates/victory-shader/src/emit/intersect.rs`,
    `crates/victory-gpu/src/shader_cache.rs`).
12. **`scripts/play-nvidia.ps1`**: the launcher with all default tuning.
13. **Faces move** (`crates/victory-shader/src/emit/halves.rs`, `lower.rs`,
    `crates/victory-gpu/src/descriptor/host.rs`, `draw.rs`).
14. **Ray tracing mostly off** (`scripts/rt_off_hashes.txt`, used by
    `play-nvidia.ps1` through `VICTORY_SKIP_PIPELINES`; `-RayTracing` keeps the
    passes). Skips the 1,000 `CS_RaytracingResolve` and 34 traced-shadow shaders.
15. **The intro video no longer flickers** (`crates/victory-gpu/src/texture.rs`).

## Requirements

- Windows 11 x64 or Windows 10 22H2 x64 (build 19045) for the Windows 10 setup below. Run `winver` to check the version.
- An x64 CPU with AVX2 and a Direct3D 12 GPU with Shader Model 6.6 and mesh shader support. Use a current driver that supports your GPU and Windows version.
- Rust via rustup, the MSVC C++ build tools, and a Windows SDK. Cargo selects the Rust version pinned by the repository.
- Your own title files in a folder outside the clone. Keep local configuration, game files, generated shader caches, and saves out of Git.

## Windows 10 setup

Windows 10's built-in Direct3D 12 runtime can stop at Shader Model 6.5. Victory needs Shader Model 6.6 to use direct descriptor heap indexing. The Windows 10 build uses Microsoft's app-local [D3D12 Agility SDK](https://devblogs.microsoft.com/directx/gettingstarted-dx12agility/).

From the repository root, install the SDK before building the executable:

```powershell
cargo xtask agility
cargo build --locked --profile diag -p victory --features diagnostics
.\target\diag\victory.exe config
```

`cargo xtask agility` downloads `Microsoft.Direct3D.D3D12` 1.620.2 from NuGet, checks its SHA-512, and extracts the x64 DLLs into `target\diag\D3D12\` and the corresponding `debug` and `release` folders. Check that `victory.exe config` reports `app-local SDK 620` and shows the path to `D3D12Core.dll`. If you move the executable (or copy `victory_sm.exe` into an OptiScaler directory), keep the adjacent `D3D12` folder with it (note `scripts\play-nvidia.ps1` automatically copies `D3D12\` when staging `OptiScaler`).

## Troubleshooting and benchmark reports

| Symptom | What to check |
| --- | --- |
| Shader Model 6.5 or `D3D12_ERROR_INVALID_REDIST` | Run `cargo xtask agility` and check `victory.exe config`. Keep the `D3D12` folder next to both `victory.exe` and `victory_sm.exe`. |
| Black world with `-OptiScaler` | Never force `VICTORY_OWN_UPSCALER=1` or `VICTORY_RENDER_SCALE` alongside `-OptiScaler` / `VICTORY_FSR_DLL`. |
| No `run-<pid>.jsonl` telemetry in `diag` | Make sure the binary was built with `--features diagnostics` (not just `--profile diag`). |
| Brief stalls on entering a new scene | Run `.\target\release\victory.exe warm` after sessions with `VICTORY_PIPELINE_BOOK=1`, and increase NVIDIA Control Panel *Shader Cache Size* (`10 GB` / `Unlimited`). |
| Falling FPS, high VRAM, or `0x8007000E` | Keep `VICTORY_CARD_BUFFERS_MB=1024`, `VICTORY_TEXTURE_MAX_DIM=1024`, and `VICTORY_PORT_GUARD=1` / `VICTORY_PORT_JOURNAL=1` active. |

Use `.\target\diag\victory.exe config` to see the resolved file paths (`%LOCALAPPDATA%\victory\cache` and `%LOCALAPPDATA%\victory\data` by default).

## Credits

- **NVIDIA-MEGALOUD-3070 (`louddifference`):** OptiScaler/DLSS integration + HDR sanitizer baseline, Guard / Journal / Idle List Trim ports, DualSense HID port, PR #18 streaming ports, and RTX 3070 8 GB Windows 10 benchmarks.
- **[rorodev6/victory-nvidia-megafork](https://github.com/rorodev6/victory-nvidia-megafork):** Base megafork, Windows 10 Agility SDK setup, and NVIDIA documentation.
- **POLSKAGUROM (`polackangry`):** Guard (`e85f7d3^..c7000c7`), Journal (`9a71103^..871230d`), and Idle List Trim (`45422b4`).
- **[trustno1-coder/VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA):** NVIDIA base, PR #18 streaming patches (`029d7ef`, `f194396`, `7260fc1`, `6bf9b09`, `745c59b`, `755115e`), PR #20 DualSense HID (`025abd3`, sourced from `LooperSalty/AnyXboxX`).
- **[OptiScaler](https://github.com/optiscaler/OptiScaler) & NVIDIA DLSS:** Upscaler redirection on the FidelityFX DX12 path.
- **[avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX)**, **[fxceless/victory-fork](https://github.com/fxceless/victory-fork)**, **[Marvisak/VIctory](https://github.com/Marvisak/VIctory)**, and contributors listed in the upstream megafork.

## License

GPL-3.0-or-later, as VIctory. See [LICENSE](LICENSE); the one file that is not covered is named in [docs/asset-policy.md](docs/asset-policy.md).
