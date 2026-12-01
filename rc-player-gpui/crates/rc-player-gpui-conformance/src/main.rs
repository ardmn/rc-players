use std::path::PathBuf;
use std::process::ExitCode;

use rc_player_gpui_conformance::conformance;

fn main() -> ExitCode {
    let mut args = std::env::args().skip(1);
    let mut conformance_batch: Option<PathBuf> = None;
    let mut conformance_daemon = false;

    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--conformance-daemon" => conformance_daemon = true,
            "--conformance-batch" => match args.next() {
                Some(p) => conformance_batch = Some(PathBuf::from(p)),
                None => {
                    eprintln!("error: --conformance-batch requires a job JSON path");
                    return ExitCode::FAILURE;
                }
            },
            "-h" | "--help" => {
                println!(
                    "rc-player-gpui-conformance — Internal headless conformance worker\n\n\
                     USAGE:\n\
                       rc-player-gpui-conformance --conformance-daemon\n\
                       rc-player-gpui-conformance --conformance-batch <JOB.json>"
                );
                return ExitCode::SUCCESS;
            }
            other => {
                eprintln!("error: unknown argument: {other}");
                return ExitCode::FAILURE;
            }
        }
    }

    if conformance_daemon {
        return match conformance::run_conformance_daemon() {
            Ok(()) => ExitCode::SUCCESS,
            Err(err) => {
                eprintln!("conformance-daemon error: {err:#}");
                ExitCode::FAILURE
            }
        };
    }

    if let Some(job_path) = conformance_batch {
        return match conformance::run_conformance_batch(&job_path) {
            Ok(()) => ExitCode::SUCCESS,
            Err(err) => {
                eprintln!("conformance-batch error: {err:#}");
                ExitCode::FAILURE
            }
        };
    }

    eprintln!("error: specify --conformance-daemon or --conformance-batch <JOB.json>");
    ExitCode::FAILURE
}
