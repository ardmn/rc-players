//! `rc-gpui-render`: headless Remote Compose PNG renderer built on `rc-player-gpui`.
//!
//! Speaks `rc-render-jvm` / `rc-swift-render`'s exact contract in both modes:
//!
//! - One-shot:
//!   `rc-gpui-render --input <doc.rc> --output <out.png> --width <px> --height <px>
//!     [--density <f>] [--fontScale <f>] [--format png] [--theme light|dark]
//!     [--seeds <file>] [--time <seconds>]`
//! - Pooled worker:
//!   `rc-gpui-render --worker` (binary protocol v2 over stdin/stdout)

use std::collections::HashMap;
use std::fs;
use std::io::{self, BufReader, BufWriter};
use std::process;

use rc_player_gpui_conformance::render::{
    HeadlessGpuiRenderer, RcGpuiRenderRequest, parse_seed_text, run_worker_loop,
};

fn fail(message: &str, code: i32) -> ! {
    eprintln!("{message}");
    process::exit(code);
}

#[cfg(unix)]
fn claim_frame_stdout() -> io::Result<fs::File> {
    use std::os::fd::FromRawFd;

    unsafe extern "C" {
        fn dup(oldfd: i32) -> i32;
        fn dup2(oldfd: i32, newfd: i32) -> i32;
    }

    // Save raw fd 1 for binary frames and point fd 1 at stderr so any library print cannot corrupt
    // the protocol stream.
    let saved = unsafe { dup(1) };
    if saved < 0 {
        return Err(io::Error::last_os_error());
    }
    if unsafe { dup2(2, 1) } < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(unsafe { fs::File::from_raw_fd(saved) })
}

fn run_worker() -> ! {
    #[cfg(unix)]
    let out_file = match claim_frame_stdout() {
        Ok(f) => f,
        Err(err) => fail(
            &format!("rc-gpui-render worker: could not claim stdout: {err}"),
            4,
        ),
    };

    let mut renderer = match HeadlessGpuiRenderer::new() {
        Ok(r) => r,
        Err(err) => fail(&format!("rc-gpui-render worker: init failed: {err}"), 4),
    };

    let stdin = io::stdin();
    let mut reader = BufReader::new(stdin.lock());

    #[cfg(unix)]
    let res = {
        let mut writer = BufWriter::new(out_file);
        run_worker_loop(&mut renderer, &mut reader, &mut writer)
    };
    #[cfg(not(unix))]
    let res = {
        let stdout = io::stdout();
        let mut writer = BufWriter::new(stdout.lock());
        run_worker_loop(&mut renderer, &mut reader, &mut writer)
    };

    if let Err(err) = res {
        fail(&format!("rc-gpui-render worker: {err}"), 4);
    }
    process::exit(0);
}

fn run_one_shot(args: &[String]) -> ! {
    let mut options: HashMap<&str, &str> = HashMap::new();
    let mut idx = 0usize;
    while idx < args.len() {
        let key = &args[idx];
        let Some(name) = key.strip_prefix("--") else {
            fail(&format!("unexpected argument {key}"), 2);
        };
        if idx + 1 >= args.len() {
            fail(&format!("missing value for {key}"), 2);
        }
        options.insert(name, &args[idx + 1]);
        idx += 2;
    }

    let usage = "usage: rc-gpui-render --input <doc.rc> --output <out.png> --width <px> --height <px> \
[--density <f>] [--fontScale <f>] [--format png] [--theme light|dark] \
[--seeds <file>] [--time <seconds>]   |   rc-gpui-render --worker";

    let Some(input_path) = options.get("input").copied() else {
        fail(usage, 2);
    };
    let Some(output_path) = options.get("output").copied() else {
        fail(usage, 2);
    };
    let Some(width) = options.get("width").and_then(|v| v.parse::<i32>().ok()) else {
        fail(usage, 2);
    };
    let Some(height) = options.get("height").and_then(|v| v.parse::<i32>().ok()) else {
        fail(usage, 2);
    };
    if width <= 0 || height <= 0 {
        fail(
            &format!("width and height must be positive (got {width}x{height})"),
            2,
        );
    }
    if let Some(fmt) = options.get("format")
        && !fmt.eq_ignore_ascii_case("png")
    {
        fail(
            &format!("format must be png; the GPUI renderer has no vector export (got {fmt})"),
            2,
        );
    }

    let mut req = RcGpuiRenderRequest::new(width as u32, height as u32);
    if let Some(d) = options.get("density").and_then(|v| v.parse::<f32>().ok())
        && d.is_finite()
        && d > 0.0
    {
        req.density = d;
    }
    if let Some(fs_val) = options.get("fontScale").and_then(|v| v.parse::<f32>().ok())
        && fs_val.is_finite()
        && fs_val > 0.0
    {
        req.font_scale = fs_val;
    }
    if let Some(t) = options.get("time").and_then(|v| v.parse::<f32>().ok())
        && t.is_finite()
        && t >= 0.0
    {
        req.time_seconds = t;
    }
    req.dark = options
        .get("theme")
        .is_some_and(|v| v.eq_ignore_ascii_case("dark"));

    if let Some(seeds_path) = options.get("seeds") {
        match fs::read_to_string(seeds_path) {
            Ok(text) => req.seeds = parse_seed_text(&text),
            Err(_) => eprintln!("ignoring unreadable seed file {seeds_path}"),
        }
    }

    let doc_bytes = match fs::read(input_path) {
        Ok(b) => b,
        Err(err) => fail(
            &format!("could not read input document {input_path}: {err}"),
            3,
        ),
    };

    let mut renderer = match HeadlessGpuiRenderer::new() {
        Ok(r) => r,
        Err(err) => fail(&err, 1),
    };
    let png = match renderer.render_png(&doc_bytes, &req) {
        Ok(bytes) => bytes,
        Err(err) => fail(&err, 1),
    };
    if let Err(err) = fs::write(output_path, &png) {
        fail(
            &format!("could not write output PNG {output_path}: {err}"),
            1,
        );
    }
    process::exit(0);
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() == 1 && args[0] == "--worker" {
        run_worker();
    } else {
        run_one_shot(&args);
    }
}
