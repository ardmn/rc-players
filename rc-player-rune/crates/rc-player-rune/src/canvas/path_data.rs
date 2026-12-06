//! Decodes AndroidX `PathData` words into Rune paths.

use rc_player_core::model::RcPath;
use rc_player_core::wire::path_cmd;
use rune::{FillRule, Path};

use crate::state::{Affine2D, RcRuntimeStore};

/// Moves to `start` when a segment follows a close: Rune would continue from the last point.
fn reopen(path: Path, start: Option<[f32; 2]>) -> Path {
    match start {
        Some(start) => path.move_to(start),
        None => path,
    }
}

/// Decodes AndroidX `PathData` words into a Rune path in canvas coordinates.
///
/// Every segment after a move repeats the current point before its own operands, in the layout
/// AndroidX [`FloatsToPath`](https://cs.android.com/androidx/platform/frameworks/support/+/androidx-main:compose/remote/remote-player-core/src/main/java/androidx/compose/remote/player/core/platform/FloatsToPath.java)
/// reads. A segment after a close starts at the closed contour's origin, as in SVG 2 and Skia.
/// `DONE` or a truncated segment ends the path and keeps every complete segment before it.
pub(super) fn build_rc_path(
    matrix: Affine2D,
    store: &RcRuntimeStore,
    rc_path: &RcPath,
) -> (Path, FillRule) {
    let rule = if rc_path.even_odd {
        FillRule::EvenOdd
    } else {
        FillRule::NonZero
    };
    let point = |x, y| matrix.map_point(store.resolve_word_finite(x), store.resolve_word_finite(y));
    let mut path = Path::new();
    let mut words = rc_path.words.as_slice();
    let mut subpath_start = None;
    let mut restart_at = None;
    while let Some((tag, operands)) = words.split_first() {
        let command = tag.path_command();
        match (command, operands) {
            (Some(path_cmd::MOVE), [x, y, rest @ ..]) => {
                let start = point(*x, *y);
                subpath_start = Some(start);
                restart_at = None;
                path = path.move_to(start);
                words = rest;
            }
            (Some(path_cmd::LINE), [_, _, x, y, rest @ ..]) => {
                path = reopen(path, restart_at.take()).line_to(point(*x, *y));
                words = rest;
            }
            (Some(path_cmd::QUADRATIC), [_, _, cx, cy, x, y, rest @ ..]) => {
                path = reopen(path, restart_at.take()).quad_to(point(*cx, *cy), point(*x, *y));
                words = rest;
            }
            (Some(path_cmd::CONIC), [_, _, cx, cy, x, y, _weight, rest @ ..]) => {
                // Rune has no conic, so the weight is ignored.
                path = reopen(path, restart_at.take()).quad_to(point(*cx, *cy), point(*x, *y));
                words = rest;
            }
            (Some(path_cmd::CUBIC), [_, _, c1x, c1y, c2x, c2y, x, y, rest @ ..]) => {
                path = reopen(path, restart_at.take()).cubic_to(
                    point(*c1x, *c1y),
                    point(*c2x, *c2y),
                    point(*x, *y),
                );
                words = rest;
            }
            (Some(path_cmd::CLOSE), _) => {
                path = path.close();
                restart_at = subpath_start;
                words = operands;
            }
            (
                Some(
                    path_cmd::DONE
                    | path_cmd::MOVE
                    | path_cmd::LINE
                    | path_cmd::QUADRATIC
                    | path_cmd::CONIC
                    | path_cmd::CUBIC,
                ),
                _,
            ) => break,
            _ => words = operands,
        }
    }
    (path, rule)
}

#[cfg(test)]
mod tests {
    use rc_player_core::model::RcDocument;
    use rc_player_core::wire::FloatWord;

    use super::*;

    fn wire_path(segments: &[(i32, &[f32])]) -> RcPath {
        let mut words = Vec::new();
        for &(command, operands) in segments {
            words.push(FloatWord::path_command_word(command));
            words.extend(operands.iter().copied().map(FloatWord::literal));
        }
        RcPath {
            id: 1,
            even_odd: true,
            words,
        }
    }

    /// Decodes `rc_path` with literal operands and no canvas transform.
    fn decode(rc_path: &RcPath) -> (Path, FillRule) {
        let store = RcRuntimeStore::from_doc(&RcDocument::default(), 0);
        build_rc_path(Affine2D::IDENTITY, &store, rc_path)
    }

    #[test]
    fn wire_segments_skip_the_repeated_start_point() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::QUADRATIC, &[8.0, 3.0, 10.0, 4.0, 8.0, 6.0]),
            (path_cmd::CONIC, &[8.0, 6.0, 10.0, 9.0, 8.0, 10.0, 1.0]),
            (
                path_cmd::CUBIC,
                &[8.0, 10.0, 6.0, 10.0, 4.0, 12.0, 2.0, 10.0],
            ),
            (path_cmd::DONE, &[]),
        ]);

        let (actual, _) = decode(&rc_path);

        let expected = Path::from_svg("M2 3 L8 3 Q10 4 8 6 Q10 9 8 10 C6 10 4 12 2 10");
        assert_eq!(actual, expected);
    }

    #[test]
    fn repeated_start_point_operands_are_not_drawn() {
        let not_the_current_point = 99.0;
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (
                path_cmd::LINE,
                &[not_the_current_point, not_the_current_point, 8.0, 3.0],
            ),
            (path_cmd::CLOSE, &[]),
            (
                path_cmd::LINE,
                &[not_the_current_point, not_the_current_point, 6.0, 8.0],
            ),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3 Z M2 3 L6 8"));
    }

    #[test]
    fn segment_after_close_starts_at_the_contour_origin() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::LINE, &[8.0, 3.0, 8.0, 6.0]),
            (path_cmd::CLOSE, &[]),
            (path_cmd::LINE, &[2.0, 3.0, 6.0, 8.0]),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3 L8 6 Z M2 3 L6 8"));
    }

    #[test]
    fn segments_are_mapped_through_the_canvas_matrix() {
        let (dx, dy) = (10.0, 20.0);
        let translate = Affine2D::IDENTITY.translate(dx, dy);
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
        ]);
        let store = RcRuntimeStore::from_doc(&RcDocument::default(), 0);

        let (actual, _) = build_rc_path(translate, &store, &rc_path);

        let expected = Path::new()
            .move_to([2.0 + dx, 3.0 + dy])
            .line_to([8.0 + dx, 3.0 + dy]);
        assert_eq!(actual, expected);
    }

    #[test]
    fn even_odd_flag_selects_the_fill_rule() {
        let even_odd = wire_path(&[(path_cmd::MOVE, &[2.0, 3.0])]);
        let non_zero = RcPath {
            even_odd: false,
            ..even_odd.clone()
        };

        let (_, even_odd_rule) = decode(&even_odd);
        let (_, non_zero_rule) = decode(&non_zero);

        assert_eq!(even_odd_rule, FillRule::EvenOdd);
        assert_eq!(non_zero_rule, FillRule::NonZero);
    }

    #[test]
    fn move_after_close_starts_at_the_move_point() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::CLOSE, &[]),
            (path_cmd::MOVE, &[5.0, 5.0]),
            (path_cmd::LINE, &[5.0, 5.0, 6.0, 8.0]),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3 Z M5 5 L6 8"));
    }

    #[test]
    fn truncated_path_retains_the_complete_prefix() {
        let rc_path = wire_path(&[
            (path_cmd::MOVE, &[2.0, 3.0]),
            (path_cmd::LINE, &[2.0, 3.0, 8.0, 3.0]),
            (path_cmd::CUBIC, &[8.0, 3.0, 2.0, 3.0]),
        ]);

        let (actual, _) = decode(&rc_path);

        assert_eq!(actual, Path::from_svg("M2 3 L8 3"));
    }
}
