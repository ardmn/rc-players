use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::Arc;

use gpui::{App, Bounds, Focusable, WindowBounds, WindowOptions, prelude::*, px, size};

use rc_player_gpui::{
    DecodeOptions, LoadedRcDoc, RcDocumentState, RcPlayerView, RcThemeMode, RcWorkbenchView,
    bind_default_keys, decode_document_with_options, dump_document,
};

struct CliArgs {
    paths: Vec<PathBuf>,
    dump: bool,
    bare: bool,
    show_inspector: bool,
    enable_3d: bool,
    wireframe: bool,
    theme: RcThemeMode,
    conformance_batch: Option<PathBuf>,
    conformance_daemon: bool,
}

fn parse_args() -> Result<CliArgs, String> {
    let mut args = std::env::args().skip(1);
    let mut paths = Vec::new();
    let mut dump = false;
    let mut bare = false;
    let mut show_inspector = true;
    let mut enable_3d = true;
    let mut wireframe = false;
    let mut theme = RcThemeMode::Light;
    let mut conformance_batch = None;
    let mut conformance_daemon = false;

    while let Some(arg) = args.next() {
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
            "--conformance-daemon" => conformance_daemon = true,
            "--conformance-batch" => {
                let p = args
                    .next()
                    .ok_or_else(|| "--conformance-batch requires a job JSON path".to_string())?;
                conformance_batch = Some(PathBuf::from(p));
            }
            "--theme" => {
                let v = args
                    .next()
                    .ok_or_else(|| "--theme requires 'light' or 'dark'".to_string())?;
                theme = match v.to_ascii_lowercase().as_str() {
                    "light" => RcThemeMode::Light,
                    "dark" => RcThemeMode::Dark,
                    _ => return Err(format!("unknown theme '{v}' (expected 'light' or 'dark')")),
                };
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
        conformance_batch,
        conformance_daemon,
    })
}

fn print_usage() {
    println!(
        "rc-player-gpui — Experimental Remote Compose (.rc) player built with Zed's GPUI\n\n\
         USAGE:\n\
           rc-player-gpui [OPTIONS] <FILE.rc | DIR>...\n\n\
         OPTIONS:\n\
           --dump                     Decode and print structural tree to stdout, then exit\n\
           --bare                     Render only the .rc document at its logical size (no viewer chrome)\n\
           --no-inspector             Start with the inspector sidebar collapsed\n\
           --no-3d                    Disable the draft 3D extension (reject opcodes 110–118, 120)\n\
           --wireframe                Override 3D meshes to hidden-line wireframe mode\n\
           --theme <MODE>             Initial theme: light (default) or dark\n\
           --conformance-batch <JSON> Run one headless conformance batch job and emit JSON\n\
           --conformance-daemon       Run headless conformance daemon over line-delimited JSON stdin/stdout\n\
           -h, --help                 Show this help message\n\n\
         KEYBINDINGS (workbench mode):\n\
           Cmd/Ctrl-D        Toggle Light/Dark theme\n\
           R                 Reset document state & 3D camera\n\
           W                 Toggle 3D wireframe overlay\n\
           0                 Reset 3D camera orbit\n\
           Left / Right      Previous / next loaded .rc document\n\
           I                 Toggle inspector panel\n\
           Q / Esc           Quit"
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

fn main() -> ExitCode {
    let cli = match parse_args() {
        Ok(args) => args,
        Err(msg) => {
            eprintln!("error: {msg}");
            return ExitCode::FAILURE;
        }
    };

    if cli.conformance_daemon {
        return match rc_player_gpui::conformance::run_conformance_daemon() {
            Ok(()) => ExitCode::SUCCESS,
            Err(err) => {
                eprintln!("conformance-daemon error: {err:#}");
                ExitCode::FAILURE
            }
        };
    }

    if let Some(job_path) = cli.conformance_batch {
        return match rc_player_gpui::conformance::run_conformance_batch(&job_path) {
            Ok(()) => ExitCode::SUCCESS,
            Err(err) => {
                eprintln!("conformance-batch error: {err:#}");
                ExitCode::FAILURE
            }
        };
    }

    let input_paths = if cli.paths.is_empty() {
        let fallback = PathBuf::from("../../renders/swift-creation");
        if fallback.is_dir() {
            vec![fallback]
        } else {
            print_usage();
            return ExitCode::FAILURE;
        }
    } else {
        cli.paths
    };

    let rc_files = match collect_rc_files(&input_paths) {
        Ok(list) if !list.is_empty() => list,
        Ok(_) => {
            eprintln!("error: no .rc files found in the provided path(s)");
            return ExitCode::FAILURE;
        }
        Err(err) => {
            eprintln!("error: {err}");
            return ExitCode::FAILURE;
        }
    };

    let decode_opts = DecodeOptions {
        enable_3d: cli.enable_3d,
    };
    let mut loaded: Vec<LoadedRcDoc> = Vec::new();
    for path in rc_files {
        let bytes = match std::fs::read(&path) {
            Ok(b) => b,
            Err(e) => {
                eprintln!("error reading {}: {e}", path.display());
                return ExitCode::FAILURE;
            }
        };
        let doc = match decode_document_with_options(&bytes, decode_opts) {
            Ok(d) => Arc::new(d),
            Err(e) => {
                eprintln!("error decoding {}: {e}", path.display());
                return ExitCode::FAILURE;
            }
        };
        if cli.dump {
            println!("=== {} ===", path.display());
            print!("{}", dump_document(&doc));
        }
        loaded.push(LoadedRcDoc {
            label: label_for_path(&path),
            path,
            doc,
        });
    }

    if cli.dump {
        return ExitCode::SUCCESS;
    }

    let bare = cli.bare;
    let initial_theme = cli.theme;
    let show_inspector = cli.show_inspector;
    let wireframe = cli.wireframe;

    gpui_platform::application().run(move |cx: &mut App| {
        bind_default_keys(cx);

        if bare {
            let first = loaded[0].doc.clone();
            let state = cx.new(|cx| {
                let mut s = RcDocumentState::new(first);
                s.set_theme(initial_theme, cx);
                s.set_wireframe_3d(wireframe);
                s
            });
            let (w, h) = state.read(cx).logical_size();
            let bounds = Bounds::centered(None, size(px(w), px(h)), cx);
            cx.open_window(
                WindowOptions {
                    window_bounds: Some(WindowBounds::Windowed(bounds)),
                    titlebar: None,
                    ..Default::default()
                },
                move |_, cx| cx.new(|cx| RcPlayerView::new(state, cx)),
            )
            .expect("open bare GPUI window");
        } else {
            let first_state = RcDocumentState::new(loaded[0].doc.clone());
            let (doc_w, doc_h) = first_state.logical_size();
            let win_w = (doc_w + if show_inspector { 340.0 } else { 120.0 }).max(880.0);
            let win_h = (doc_h + 140.0).max(540.0);
            let bounds = Bounds::centered(None, size(px(win_w), px(win_h)), cx);
            let docs = loaded;
            cx.open_window(
                WindowOptions {
                    window_bounds: Some(WindowBounds::Windowed(bounds)),
                    ..Default::default()
                },
                move |window, cx| {
                    let view = cx.new(|cx| {
                        let v = RcWorkbenchView::new(docs, initial_theme, show_inspector, cx);
                        if wireframe {
                            v.set_wireframe_3d(true, cx);
                        }
                        v
                    });
                    let focus_handle = view.read(cx).focus_handle(cx);
                    window.focus(&focus_handle, cx);
                    view
                },
            )
            .expect("open GPUI workbench window");
        }

        cx.activate(true);
    });

    ExitCode::SUCCESS
}
