use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::Arc;

use gpui::{App, Bounds, Focusable, Task, WindowBounds, WindowOptions, prelude::*, px, size};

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
    })
}

fn print_usage() {
    println!(
        "rc-player-gpui — Remote Compose (.rc) desktop viewer built with Zed's GPUI\n\n\
         USAGE:\n\
           rc-player-gpui [OPTIONS] <FILE.rc | DIR>...\n\n\
         OPTIONS:\n\
           --dump             Decode and print structural tree to stdout, then exit\n\
           --bare             Render only the .rc document at its logical size (no viewer chrome)\n\
           --no-inspector     Start with the inspector sidebar collapsed\n\
           --no-3d            Disable the draft 3D extension (reject opcodes 110–118, 120)\n\
           --wireframe        Override 3D meshes to hidden-line wireframe mode\n\
           --theme <MODE>     Initial theme: light (default) or dark\n\
           -h, --help         Show this help message\n\n\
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

fn activate_after_open<T: 'static, E: std::fmt::Display + 'static>(
    cx: &mut App,
    opening: Task<Result<T, E>>,
) {
    cx.spawn(async move |cx| match opening.await {
        Ok(_) => cx.update(|cx| cx.activate(true)),
        Err(error) => {
            eprintln!("error opening GPUI window: {error}");
            // On macOS the platform quit can terminate the process before main returns.
            std::process::exit(1);
        }
    })
    .detach();
}

fn open_viewer_window(cx: &mut App, cli: CliArgs, loaded: Vec<LoadedRcDoc>) {
    let CliArgs {
        bare,
        theme: initial_theme,
        show_inspector,
        wireframe,
        ..
    } = cli;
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
        let opening = cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                titlebar: None,
                ..Default::default()
            },
            move |_, cx| cx.new(|cx| RcPlayerView::new(state, cx)),
        );
        activate_after_open(cx, opening);
    } else {
        let first_state = RcDocumentState::new(loaded[0].doc.clone());
        let (doc_w, doc_h) = first_state.logical_size();
        let win_w = (doc_w + if show_inspector { 340.0 } else { 120.0 }).max(880.0);
        let win_h = (doc_h + 140.0).max(540.0);
        let bounds = Bounds::centered(None, size(px(win_w), px(win_h)), cx);
        let docs = loaded;
        let opening = cx.open_window(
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
        );
        activate_after_open(cx, opening);
    }
}

fn main() -> ExitCode {
    let mut cli = match parse_args() {
        Ok(args) => args,
        Err(msg) => {
            eprintln!("error: {msg}");
            return ExitCode::FAILURE;
        }
    };

    let input_paths = if cli.paths.is_empty() {
        let fallback = PathBuf::from("../renders/swift-creation");
        if fallback.is_dir() {
            vec![fallback]
        } else {
            print_usage();
            return ExitCode::FAILURE;
        }
    } else {
        std::mem::take(&mut cli.paths)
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

    gpui_platform::application().run(move |cx| {
        open_viewer_window(cx, cli, loaded);
    });

    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;

    #[gpui::test]
    fn the_viewer_keeps_both_window_requests_alive(cx: &mut gpui::TestAppContext) {
        let mut document = vec![rc_player_core::wire::opcode::HEADER];
        // Legacy header v1.1.0, 300 x 300, no capabilities.
        let viewport_side = 300;
        for header_word in [1i32, 1, 0, viewport_side, viewport_side, 0, 0] {
            document.extend_from_slice(&header_word.to_be_bytes());
        }
        let document = Arc::new(
            decode_document_with_options(&document, DecodeOptions { enable_3d: false }).unwrap(),
        );
        let input = "viewer-launch-test.rc";
        for bare in [true, false] {
            let app = cx.new_app();
            app.update(|cx| {
                open_viewer_window(
                    cx,
                    CliArgs {
                        paths: Vec::new(),
                        dump: false,
                        bare,
                        show_inspector: true,
                        enable_3d: false,
                        wireframe: false,
                        theme: RcThemeMode::Light,
                    },
                    vec![LoadedRcDoc {
                        label: input.into(),
                        path: input.into(),
                        doc: Arc::clone(&document),
                    }],
                );
            });
            app.run_until_parked();
            let windows = app.update(|cx| cx.windows());
            assert_eq!(windows.len(), 1, "bare mode: {bare}");
            if bare {
                assert!(windows[0].downcast::<RcPlayerView>().is_some());
            } else {
                assert!(windows[0].downcast::<RcWorkbenchView>().is_some());
            }
        }
    }
}
