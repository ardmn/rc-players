//! Standalone Rune desktop viewer, headless PNG renderer, and structural dumper
//! for Remote Compose (`.rc`) documents.

#![forbid(unsafe_code)]

use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::{Arc, OnceLock};

use rc_player_rune::rune::tooling::{self, Args as RuneArgs};
use rc_player_rune::rune::{App, AppSpec};
use rc_player_rune::{
    DecodeOptions, LoadedRcDoc, RcPlayerState, RcThemeMode, RcWorkbenchState,
    decode_document_with_options, dump_document, rc_player_view, rc_workbench_view, workbench_poll,
};

struct CliArgs {
    paths: Vec<PathBuf>,
    dump: bool,
    bare: bool,
    show_inspector: bool,
    enable_3d: bool,
    wireframe: bool,
    theme: RcThemeMode,
    rune_args: Vec<String>,
}

fn parse_args() -> Result<CliArgs, String> {
    let mut raw = std::env::args();
    let bin = raw.next().unwrap_or_else(|| "rc-player-rune".to_string());
    let mut paths = Vec::new();
    let mut dump = false;
    let mut bare = false;
    let mut show_inspector = true;
    let mut enable_3d = true;
    let mut wireframe = false;
    let mut theme = RcThemeMode::Light;
    let mut rune_args = vec![bin];

    while let Some(arg) = raw.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                print_usage();
                std::process::exit(0);
            }
            "--dump" => dump = true,
            "--bare" => bare = true,
            "--no-inspector" => show_inspector = false,
            "--no-3d" => enable_3d = false,
            "--wireframe" => wireframe = true,
            "--theme" => {
                let v = raw
                    .next()
                    .ok_or_else(|| "--theme requires 'light' or 'dark'".to_string())?;
                theme = match v.to_ascii_lowercase().as_str() {
                    "light" => RcThemeMode::Light,
                    "dark" => RcThemeMode::Dark,
                    _ => return Err(format!("unknown theme '{v}' (expected 'light' or 'dark')")),
                };
                rune_args.push("--theme".to_string());
                rune_args.push(v);
            }
            // Forward Rune's headless / tooling flags with their values.
            "--snap" | "--tree" | "--at" | "--size" | "--scale" | "--script" | "--frames"
            | "--start" | "--fps" | "--out" | "--scene" | "--trace" | "--strip" => {
                let v = raw
                    .next()
                    .ok_or_else(|| format!("{arg} requires a value"))?;
                rune_args.push(arg);
                rune_args.push(v);
            }
            "--settle" | "--list-scenes" | "--first-pixels" | "--trace-all" => {
                rune_args.push(arg);
            }
            other if other.starts_with('-') => {
                return Err(format!("unknown flag: {other}"));
            }
            path => paths.push(PathBuf::from(path)),
        }
    }

    Ok(CliArgs {
        paths,
        dump,
        bare,
        show_inspector,
        enable_3d,
        wireframe,
        theme,
        rune_args,
    })
}

fn print_usage() {
    println!(
        "rc-player-rune — Remote Compose (.rc) viewer & headless renderer built with Rune\n\n\
         USAGE:\n\
           rc-player-rune [OPTIONS] <FILE.rc | DIR>...\n\n\
         OPTIONS:\n\
           --dump             Decode and print structural tree to stdout, then exit\n\
           --bare             Render only the .rc document at its logical size (no viewer chrome)\n\
           --no-inspector     Start with the inspector sidebar collapsed\n\
           --no-3d            Disable the draft 3D extension (reject opcodes 110–118, 120)\n\
           --wireframe        Override 3D meshes to wireframe mode\n\
           --theme <MODE>     Initial theme: light (default) or dark\n\
           --snap <OUT.png>   Render headlessly to a PNG file via Rune's GPU offscreen backend\n\
           --tree <OUT.json>  Dump Rune's laid-out element tree as JSON\n\
           --at <SECONDS>     Virtual animation timestamp for headless snapshots\n\
           --size <WxH>       Override window/snapshot logical size\n\
           --scale <FACTOR>   Override display scale factor for headless snapshots\n\
           -h, --help         Show this help message"
    );
}

fn collect_rc_files(inputs: &[PathBuf]) -> Result<Vec<PathBuf>, String> {
    let mut files = Vec::new();
    for p in inputs {
        if p.is_dir() {
            let mut dir_entries: Vec<PathBuf> = std::fs::read_dir(p)
                .map_err(|e| format!("failed to read directory {}: {e}", p.display()))?
                .filter_map(|e| e.ok().map(|de| de.path()))
                .filter(|path| path.extension().and_then(|e| e.to_str()) == Some("rc"))
                .collect();
            dir_entries.sort();
            files.extend(dir_entries);
        } else if p.is_file() {
            files.push(p.clone());
        } else {
            return Err(format!("path does not exist: {}", p.display()));
        }
    }
    Ok(files)
}

fn label_for_path(path: &Path) -> String {
    path.file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("document.rc")
        .to_string()
}

struct LaunchConfig {
    docs: Vec<LoadedRcDoc>,
    theme: RcThemeMode,
    show_inspector: bool,
    wireframe: bool,
}

static LAUNCH: OnceLock<LaunchConfig> = OnceLock::new();

fn init_bare() -> RcPlayerState {
    let cfg = LAUNCH.get().expect("launch config initialized");
    let mut state = RcPlayerState::new(Arc::clone(&cfg.docs[0].doc));
    state.set_theme(cfg.theme);
    state.wireframe_3d = cfg.wireframe;
    state
}

fn poll_bare(state: &mut RcPlayerState, t: f64, _tx: &mut rc_player_rune::rune::Tx) -> bool {
    if state.is_animated() {
        state.evaluate_frame(t as f32);
        true
    } else {
        false
    }
}

fn init_workbench() -> RcWorkbenchState {
    let cfg = LAUNCH.get().expect("launch config initialized");
    RcWorkbenchState::new(
        cfg.docs.clone(),
        cfg.theme,
        cfg.show_inspector,
        cfg.wireframe,
    )
}

fn main() -> ExitCode {
    let cli = match parse_args() {
        Ok(c) => c,
        Err(msg) => {
            eprintln!("error: {msg}");
            return ExitCode::FAILURE;
        }
    };

    if cli.paths.is_empty() {
        print_usage();
        return ExitCode::FAILURE;
    }

    let files = match collect_rc_files(&cli.paths) {
        Ok(f) if !f.is_empty() => f,
        Ok(_) => {
            eprintln!("error: no .rc files found in the given paths");
            return ExitCode::FAILURE;
        }
        Err(msg) => {
            eprintln!("error: {msg}");
            return ExitCode::FAILURE;
        }
    };

    let decode_opts = DecodeOptions {
        enable_3d: cli.enable_3d,
    };

    let mut docs = Vec::with_capacity(files.len());
    for file in &files {
        let bytes = match std::fs::read(file) {
            Ok(b) => b,
            Err(e) => {
                eprintln!("error: failed to read {}: {e}", file.display());
                return ExitCode::FAILURE;
            }
        };
        let doc = match decode_document_with_options(&bytes, decode_opts) {
            Ok(d) => Arc::new(d),
            Err(e) => {
                eprintln!("error: failed to decode {}: {e}", file.display());
                return ExitCode::FAILURE;
            }
        };
        if cli.dump {
            println!("=== {} ===", file.display());
            println!("{}", dump_document(&doc));
        }
        docs.push(LoadedRcDoc {
            label: label_for_path(file),
            doc,
        });
    }

    if cli.dump {
        return ExitCode::SUCCESS;
    }

    let first_player = RcPlayerState::new(Arc::clone(&docs[0].doc));
    let (doc_w, doc_h) = first_player.logical_size();
    let rune_args = RuneArgs::parse_from(cli.rune_args);
    let headless = rune_args.headless();

    let _ = LAUNCH.set(LaunchConfig {
        docs,
        theme: cli.theme,
        show_inspector: cli.show_inspector,
        wireframe: cli.wireframe,
    });

    if cli.bare {
        let mut spec = AppSpec::new(
            "Remote Compose (Rune)",
            (doc_w, doc_h),
            init_bare,
            rc_player_view,
        );
        spec.min_size = Some((doc_w.min(120.0), doc_h.min(120.0)));
        spec.poll = Some(poll_bare);
        if headless {
            tooling::headless(App::new(spec), rune_args);
        } else {
            rc_player_rune::rune::run(spec);
        }
    } else {
        let win_w = (doc_w + if cli.show_inspector { 360.0 } else { 80.0 }).max(720.0);
        let win_h = (doc_h + 120.0).max(520.0);
        let mut spec = AppSpec::new(
            "Remote Compose Workbench (Rune)",
            (win_w, win_h),
            init_workbench,
            rc_workbench_view,
        );
        spec.poll = Some(workbench_poll);
        if headless {
            tooling::headless(App::new(spec), rune_args);
        } else {
            rc_player_rune::rune::run(spec);
        }
    }

    ExitCode::SUCCESS
}
