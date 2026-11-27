//! Runtime render performance and shader feedback (`VICTORY_TELEMETRY=1` or
//! `VICTORY_TELEMETRY=<dir>`; diagnostics builds only).
//!
//! Writes per-interval render metrics to `<dir>/run-<pid>.jsonl` and a live
//! shader/pipeline diagnostic snapshot to `<dir>/run-<pid>-shaders.json` every
//! `VICTORY_TELEMETRY_MS` milliseconds (default 2000).

use std::collections::{BTreeMap, HashMap};
use std::fs::{self, File, OpenOptions};
use std::io::{BufWriter, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Instant;

const DEFAULT_INTERVAL_MS: u64 = 2000;
const TOP_SLOWEST: usize = 15;
const TOP_DROPS: usize = 30;

fn telemetry_dir() -> Option<&'static PathBuf> {
    static DIR: OnceLock<Option<PathBuf>> = OnceLock::new();
    DIR.get_or_init(|| {
        let val = std::env::var("VICTORY_TELEMETRY").ok()?;
        let trimmed = val.trim();
        if trimmed.is_empty() || trimmed == "0" || trimmed.eq_ignore_ascii_case("false") {
            return None;
        }
        let dir = if trimmed == "1" || trimmed.eq_ignore_ascii_case("true") {
            let base = std::env::var_os("VICTORY_CACHE_DIR")
                .map(PathBuf::from)
                .or_else(|| {
                    std::env::var_os("LOCALAPPDATA").map(|p| PathBuf::from(p).join("victory").join("cache"))
                })?;
            base.join("telemetry")
        } else {
            PathBuf::from(trimmed)
        };
        fs::create_dir_all(&dir).ok()?;
        tracing::info!(dir = %dir.display(), "runtime telemetry enabled");
        Some(dir)
    })
    .as_ref()
}

fn enabled() -> bool {
    telemetry_dir().is_some()
}

fn interval_ms() -> u64 {
    static MS: OnceLock<u64> = OnceLock::new();
    *MS.get_or_init(|| {
        std::env::var("VICTORY_TELEMETRY_MS")
            .ok()
            .and_then(|v| v.trim().parse::<u64>().ok())
            .filter(|&ms| ms >= 100)
            .unwrap_or(DEFAULT_INTERVAL_MS)
    })
}

#[derive(Default)]
struct ShaderStats {
    translate_ok: u64,
    translate_failed: BTreeMap<String, (String, String)>,
    pipeline_ok: u64,
    pipeline_compile_ms_total: f64,
    slowest_pipelines: Vec<(f64, String)>,
    pipeline_refused: BTreeMap<String, String>,
    dropped_reasons: HashMap<String, u64>,
    dirty: bool,
}

static SHADERS: Mutex<Option<ShaderStats>> = Mutex::new(None);
static SHADERS_DIRTY: AtomicBool = AtomicBool::new(false);

fn with_shaders(f: impl FnOnce(&mut ShaderStats)) {
    if !enabled() {
        return;
    }
    let mut guard = SHADERS.lock().unwrap_or_else(|e| e.into_inner());
    let stats = guard.get_or_insert_with(ShaderStats::default);
    f(stats);
    stats.dirty = true;
    SHADERS_DIRTY.store(true, Ordering::Release);
}

/// Records a shader translation outcome.
pub(crate) fn note_shader(stage: &str, hash: &str, err: Option<&str>) {
    with_shaders(|s| match err {
        None => s.translate_ok += 1,
        Some(e) => {
            s.translate_failed
                .entry(hash.to_owned())
                .or_insert_with(|| (stage.to_owned(), e.to_owned()));
        }
    });
}

/// Records a successful host pipeline creation and its compile time.
pub(crate) fn note_pipeline_ok(name: String, compile_ms: f64) {
    with_shaders(|s| {
        s.pipeline_ok += 1;
        s.pipeline_compile_ms_total += compile_ms;
        s.slowest_pipelines.push((compile_ms, name));
        s.slowest_pipelines
            .sort_unstable_by(|a, b| b.0.total_cmp(&a.0));
        s.slowest_pipelines.truncate(TOP_SLOWEST);
    });
}

/// Records a host pipeline or root signature refusal.
pub(crate) fn note_pipeline_refused(name: String, error: String) {
    with_shaders(|s| {
        s.pipeline_refused.entry(name).or_insert(error);
    });
}

/// Records a dropped draw or dispatch reason.
pub(crate) fn note_drop(why: &str) {
    with_shaders(|s| {
        *s.dropped_reasons.entry(why.to_owned()).or_default() += 1;
    });
}

struct FrameWindow {
    started: Instant,
    window_start: Instant,
    last_present: Option<Instant>,
    frame_times_ms: Vec<f64>,
    last_drawn: u64,
    last_dispatched: u64,
    last_dropped: u64,
    jsonl: Option<BufWriter<File>>,
}

impl FrameWindow {
    fn new(dir: &PathBuf) -> Self {
        let now = Instant::now();
        let pid = std::process::id();
        let path = dir.join(format!("run-{pid}.jsonl"));
        let jsonl = OpenOptions::new()
            .create(true)
            .append(true)
            .open(&path)
            .ok()
            .map(BufWriter::new);
        Self {
            started: now,
            window_start: now,
            last_present: None,
            frame_times_ms: Vec::with_capacity(256),
            last_drawn: 0,
            last_dispatched: 0,
            last_dropped: 0,
            jsonl,
        }
    }
}

static WINDOW: Mutex<Option<FrameWindow>> = Mutex::new(None);

/// Called once per presented frame. Emits a JSONL record and log line every
/// `VICTORY_TELEMETRY_MS` milliseconds.
pub(crate) fn on_present(frame: u64) {
    let Some(dir) = telemetry_dir() else { return };
    let now = Instant::now();
    let mut guard = WINDOW.lock().unwrap_or_else(|e| e.into_inner());
    let w = guard.get_or_insert_with(|| FrameWindow::new(dir));

    if let Some(prev) = w.last_present {
        w.frame_times_ms.push(now.duration_since(prev).as_secs_f64() * 1000.0);
    }
    w.last_present = Some(now);

    let window_ms = now.duration_since(w.window_start).as_secs_f64() * 1000.0;
    if window_ms < interval_ms() as f64 {
        return;
    }

    let (avg_ms, min_ms, p95_ms, max_ms) = frame_stats(&mut w.frame_times_ms);
    let frames_delta = w.frame_times_ms.len() as u64;
    let fps = if window_ms > 0.0 {
        (frames_delta as f64) * 1000.0 / window_ms
    } else {
        0.0
    };
    w.frame_times_ms.clear();
    w.window_start = now;

    let tot_drawn = crate::draw::drawn();
    let tot_dispatched = crate::draw::dispatched();
    let tot_dropped = crate::draw::dropped_now();

    let d_drawn = tot_drawn.saturating_sub(w.last_drawn);
    let d_dispatched = tot_dispatched.saturating_sub(w.last_dispatched);
    let d_dropped = tot_dropped.saturating_sub(w.last_dropped);

    w.last_drawn = tot_drawn;
    w.last_dispatched = tot_dispatched;
    w.last_dropped = tot_dropped;

    let (hits, misses) = crate::shader_cache::counts();
    let elapsed_s = now.duration_since(w.started).as_secs_f64();

    let (pso_ok, pso_refused, shader_fail) = {
        let sg = SHADERS.lock().unwrap_or_else(|e| e.into_inner());
        sg.as_ref().map_or((0, 0, 0), |s| {
            (s.pipeline_ok, s.pipeline_refused.len(), s.translate_failed.len())
        })
    };

    tracing::info!(
        frame,
        fps = format_args!("{fps:.1}"),
        avg_ms = format_args!("{avg_ms:.1}"),
        p95_ms = format_args!("{p95_ms:.1}"),
        max_ms = format_args!("{max_ms:.1}"),
        drawn = d_drawn,
        dispatched = d_dispatched,
        dropped = d_dropped,
        cache_hits = hits,
        cache_misses = misses,
        pso_ok,
        pso_refused,
        shader_fail,
        "telemetry"
    );

    if let Some(out) = w.jsonl.as_mut() {
        let _ = writeln!(
            out,
            "{{\"elapsed_s\":{elapsed_s:.2},\"frame\":{frame},\"frames_delta\":{frames_delta},\"fps\":{fps:.2},\"frame_ms_avg\":{avg_ms:.2},\"frame_ms_min\":{min_ms:.2},\"frame_ms_p95\":{p95_ms:.2},\"frame_ms_max\":{max_ms:.2},\"drawn\":{d_drawn},\"dispatched\":{d_dispatched},\"dropped\":{d_dropped},\"cache_hits\":{hits},\"cache_misses\":{misses},\"pso_ok\":{pso_ok},\"pso_refused\":{pso_refused},\"shader_fail\":{shader_fail}}}"
        );
        let _ = out.flush();
    }
    drop(guard);

    let _ = SHADERS_DIRTY.swap(false, Ordering::AcqRel);
    write_shader_report(dir);
}

fn write_shader_report(dir: &PathBuf) {
    let mut guard = SHADERS.lock().unwrap_or_else(|e| e.into_inner());
    let Some(s) = guard.as_mut() else { return };
    s.dirty = false;

    let mut drops: Vec<(&String, &u64)> = s.dropped_reasons.iter().collect();
    drops.sort_unstable_by(|a, b| b.1.cmp(a.1).then_with(|| a.0.cmp(b.0)));
    drops.truncate(TOP_DROPS);

    let pid = std::process::id();
    let path = dir.join(format!("run-{pid}-shaders.json"));
    let Ok(mut f) = File::create(&path) else { return };

    let _ = writeln!(f, "{{");
    let _ = writeln!(f, "  \"translate_ok\": {},", s.translate_ok);
    let _ = writeln!(f, "  \"translate_failed_count\": {},", s.translate_failed.len());
    let _ = writeln!(f, "  \"pipeline_ok\": {},", s.pipeline_ok);
    let _ = writeln!(
        f,
        "  \"pipeline_compile_ms_total\": {:.1},",
        s.pipeline_compile_ms_total
    );
    let _ = writeln!(f, "  \"pipeline_refused_count\": {},", s.pipeline_refused.len());

    let _ = writeln!(f, "  \"slowest_pipelines\": [");
    for (i, (ms, name)) in s.slowest_pipelines.iter().enumerate() {
        let comma = if i + 1 < s.slowest_pipelines.len() { "," } else { "" };
        let _ = writeln!(
            f,
            "    {{\"ms\": {ms:.1}, \"shaders\": \"{}\"}}{comma}",
            json_escape(name)
        );
    }
    let _ = writeln!(f, "  ],");

    let _ = writeln!(f, "  \"top_dropped_reasons\": [");
    for (i, (why, count)) in drops.iter().enumerate() {
        let comma = if i + 1 < drops.len() { "," } else { "" };
        let _ = writeln!(
            f,
            "    {{\"count\": {count}, \"reason\": \"{}\"}}{comma}",
            json_escape(why)
        );
    }
    let _ = writeln!(f, "  ],");

    let _ = writeln!(f, "  \"pipeline_refused\": [");
    for (i, (name, err)) in s.pipeline_refused.iter().enumerate() {
        let comma = if i + 1 < s.pipeline_refused.len() { "," } else { "" };
        let _ = writeln!(
            f,
            "    {{\"shaders\": \"{}\", \"error\": \"{}\"}}{comma}",
            json_escape(name),
            json_escape(err)
        );
    }
    let _ = writeln!(f, "  ],");

    let _ = writeln!(f, "  \"translate_failed\": [");
    for (i, (hash, (stage, err))) in s.translate_failed.iter().enumerate() {
        let comma = if i + 1 < s.translate_failed.len() { "," } else { "" };
        let _ = writeln!(
            f,
            "    {{\"hash\": \"{}\", \"stage\": \"{}\", \"error\": \"{}\"}}{comma}",
            json_escape(hash),
            json_escape(stage),
            json_escape(err)
        );
    }
    let _ = writeln!(f, "  ],");

    let top_called = crate::pipeline::top_called(30);
    let _ = writeln!(f, "  \"top_called_pipelines\": [");
    for (i, (calls, shaders)) in top_called.iter().enumerate() {
        let comma = if i + 1 < top_called.len() { "," } else { "" };
        let _ = writeln!(
            f,
            "    {{\"calls\": {calls}, \"shaders\": \"{}\"}}{comma}",
            json_escape(shaders)
        );
    }
    let _ = writeln!(f, "  ]");
    let _ = writeln!(f, "}}");
}

fn frame_stats(times: &mut [f64]) -> (f64, f64, f64, f64) {
    if times.is_empty() {
        return (0.0, 0.0, 0.0, 0.0);
    }
    times.sort_unstable_by(f64::total_cmp);
    let sum: f64 = times.iter().sum();
    let avg = sum / times.len() as f64;
    let min = times[0];
    let max = times[times.len() - 1];
    let p95_idx = ((times.len() as f64 * 0.95).ceil() as usize).saturating_sub(1).min(times.len() - 1);
    (avg, min, times[p95_idx], max)
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => {}
            c => out.push(c),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frame_stats_percentiles() {
        let mut samples = vec![10.0, 50.0, 20.0, 30.0, 40.0];
        let (avg, min, p95, max) = frame_stats(&mut samples);
        assert!((avg - 30.0).abs() < 1e-6);
        assert!((min - 10.0).abs() < 1e-6);
        assert!((p95 - 50.0).abs() < 1e-6);
        assert!((max - 50.0).abs() < 1e-6);
    }

    #[test]
    fn json_escape_handles_quotes_and_slashes() {
        assert_eq!(json_escape("a\"b\\c\nd"), "a\\\"b\\\\c\\nd");
    }
}
