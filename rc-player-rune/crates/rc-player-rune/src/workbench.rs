//! Optional desktop viewer chrome (`RcWorkbenchState`, `rc_workbench_view`) for interactively
//! inspecting one or more Remote Compose (`.rc`) documents in a Rune window.

use std::sync::Arc;

use rc_player_core::model::RcDocument;
use rune::tok::{self, Family, TextStyle};
use rune::{Color, Cx, El, ScrollSpec, col, el, row, spacer, text};

use crate::state::{RcPlayerState, RcThemeMode};
use crate::view::{HasRcPlayer, render_rc_player};

/// A decoded `.rc` document paired with its display label.
#[derive(Clone)]
pub struct LoadedRcDoc {
    pub label: String,
    pub doc: Arc<RcDocument>,
}

/// Interactive desktop workbench state holding one or more loaded `.rc` documents.
pub struct RcWorkbenchState {
    pub docs: Vec<LoadedRcDoc>,
    pub active_index: usize,
    pub player: RcPlayerState,
    pub show_inspector: bool,
    pub last_poll_time: f64,
}

impl RcWorkbenchState {
    pub fn new(
        docs: Vec<LoadedRcDoc>,
        initial_theme: RcThemeMode,
        show_inspector: bool,
        wireframe_3d: bool,
    ) -> Self {
        assert!(
            !docs.is_empty(),
            "RcWorkbenchState requires at least one document"
        );
        let mut player = RcPlayerState::new(Arc::clone(&docs[0].doc));
        player.set_theme(initial_theme);
        player.wireframe_3d = wireframe_3d;
        Self {
            docs,
            active_index: 0,
            player,
            show_inspector,
            last_poll_time: 0.0,
        }
    }

    pub fn active_label(&self) -> &str {
        self.docs
            .get(self.active_index)
            .map(|d| d.label.as_str())
            .unwrap_or("document.rc")
    }

    pub fn select_doc(&mut self, index: usize) {
        if index < self.docs.len() && index != self.active_index {
            self.active_index = index;
            let theme = self.player.theme;
            let wireframe = self.player.wireframe_3d;
            let mut next = RcPlayerState::new(Arc::clone(&self.docs[index].doc));
            next.set_theme(theme);
            next.wireframe_3d = wireframe;
            self.player = next;
        }
    }

    pub fn next_doc(&mut self) {
        if self.docs.len() > 1 {
            self.select_doc((self.active_index + 1) % self.docs.len());
        }
    }

    pub fn prev_doc(&mut self) {
        if self.docs.len() > 1 {
            let prev = if self.active_index == 0 {
                self.docs.len() - 1
            } else {
                self.active_index - 1
            };
            self.select_doc(prev);
        }
    }
}

impl HasRcPlayer for RcWorkbenchState {
    fn rc_player(&self) -> &RcPlayerState {
        &self.player
    }

    fn rc_player_mut(&mut self) -> &mut RcPlayerState {
        &mut self.player
    }
}

/// Frame poll callback for [`RcWorkbenchState`] to advance Remote Compose animations.
pub fn workbench_poll(state: &mut RcWorkbenchState, t: f64, _tx: &mut rune::Tx) -> bool {
    state.last_poll_time = t;
    if state.player.is_animated() {
        state.player.evaluate_frame(t as f32);
        true
    } else {
        false
    }
}

/// Top-level Rune view function for [`RcWorkbenchState`].
pub fn rc_workbench_view(state: &RcWorkbenchState, _cx: &mut Cx<RcWorkbenchState>) -> El {
    let dark = state.player.theme == RcThemeMode::Dark;
    let theme = tok::theme(dark);
    let (doc_w, doc_h) = state.player.logical_size();

    let bar_bg = if dark {
        Color {
            r: 0.11,
            g: 0.12,
            b: 0.14,
            a: 1.0,
        }
    } else {
        Color {
            r: 0.95,
            g: 0.96,
            b: 0.98,
            a: 1.0,
        }
    };
    let stage_bg = if dark {
        Color {
            r: 0.08,
            g: 0.09,
            b: 0.11,
            a: 1.0,
        }
    } else {
        Color {
            r: 0.90,
            g: 0.92,
            b: 0.95,
            a: 1.0,
        }
    };
    let border_col = if dark {
        Color {
            r: 1.0,
            g: 1.0,
            b: 1.0,
            a: 0.10,
        }
    } else {
        Color {
            r: 0.0,
            g: 0.0,
            b: 0.0,
            a: 0.10,
        }
    };

    // Toolbar
    let mut toolbar = row()
        .key("wb-toolbar")
        .w_full()
        .h(44.0)
        .px(12.0)
        .gap(8.0)
        .items_center()
        .fill(bar_bg)
        .border_sides([0.0, 0.0, 1.0, 0.0], border_col);

    if state.docs.len() > 1 {
        toolbar = toolbar
            .child(toolbar_button("Prev", dark, |s: &mut RcWorkbenchState| {
                s.prev_doc()
            }))
            .child(toolbar_button("Next", dark, |s: &mut RcWorkbenchState| {
                s.next_doc()
            }));
    }

    toolbar = toolbar
        .child(
            text(state.active_label())
                .font(TextStyle::new(13.0, 600.0))
                .color(theme.text),
        )
        .child(
            text(format!(
                "{}x{}  v{}.{}.{}",
                doc_w.round() as i32,
                doc_h.round() as i32,
                state.player.doc.header.major,
                state.player.doc.header.minor,
                state.player.doc.header.patch
            ))
            .font(TextStyle {
                family: Family::Mono,
                ..TextStyle::new(11.0, 400.0)
            })
            .color(theme.text_secondary),
        )
        .child(spacer().grow(1.0))
        .child(toolbar_button(
            state.player.theme.label(),
            dark,
            |s: &mut RcWorkbenchState| s.player.toggle_theme(),
        ))
        .child(toolbar_button("Reset", dark, |s: &mut RcWorkbenchState| {
            s.player.reset();
        }));

    if state.player.doc.has_3d {
        let wf_label = if state.player.wireframe_3d {
            "Wireframe: On"
        } else {
            "Wireframe: Off"
        };
        toolbar = toolbar.child(toolbar_button(
            wf_label,
            dark,
            |s: &mut RcWorkbenchState| {
                s.player.wireframe_3d = !s.player.wireframe_3d;
            },
        ));
    }

    toolbar = toolbar.child(toolbar_button(
        if state.show_inspector {
            "Hide Inspector"
        } else {
            "Inspector"
        },
        dark,
        |s: &mut RcWorkbenchState| {
            s.show_inspector = !s.show_inspector;
        },
    ));

    // Center stage with framed document
    let frame_bg = if dark {
        Color {
            r: 0.14,
            g: 0.15,
            b: 0.18,
            a: 1.0,
        }
    } else {
        Color {
            r: 1.0,
            g: 1.0,
            b: 1.0,
            a: 1.0,
        }
    };
    let card_frame = el()
        .key("wb-doc-frame")
        .fill(frame_bg)
        .border(1.0, border_col)
        .shadow(
            6.0,
            18.0,
            Color {
                r: 0.0,
                g: 0.0,
                b: 0.0,
                a: 0.18,
            },
        )
        .child(render_rc_player(state));

    let stage = col()
        .key("wb-stage")
        .grow(1.0)
        .h_full()
        .min_w(0.0)
        .min_h(0.0)
        .center()
        .padding(24.0)
        .fill(stage_bg)
        .child(card_frame);

    let mut body = row().w_full().grow(1.0).min_h(0.0).child(stage);

    if state.show_inspector {
        body = body.child(render_inspector(state, dark, bar_bg, border_col));
    }

    col()
        .key("wb-root")
        .w_full()
        .h_full()
        .fill(stage_bg)
        .child(toolbar)
        .child(body)
}

fn render_inspector(state: &RcWorkbenchState, dark: bool, bg: Color, border_col: Color) -> El {
    let theme = tok::theme(dark);
    let doc = &state.player.doc;
    let heading = TextStyle::new(11.0, 600.0);
    let mono = TextStyle {
        family: Family::Mono,
        ..TextStyle::new(11.0, 400.0)
    };

    let mut content = col().w_full().padding(12.0).gap(10.0);

    // Document metadata
    content = content
        .child(text("DOCUMENT").font(heading).color(theme.text_secondary))
        .child(
            col()
                .gap(4.0)
                .child(
                    text(format!(
                        "Header: {}x{} @ {:.1}x",
                        doc.header.width, doc.header.height, doc.header.density_at_generation
                    ))
                    .font(mono)
                    .color(theme.text),
                )
                .child(
                    text(format!(
                        "Ops: {}  Bitmaps: {}  Paths: {}",
                        doc.operation_count,
                        doc.bitmaps.len(),
                        doc.paths.len()
                    ))
                    .font(mono)
                    .color(theme.text),
                )
                .child(
                    text(format!(
                        "Animated: {}  3D: {}",
                        doc.uses_moving_system_vars, doc.has_3d
                    ))
                    .font(mono)
                    .color(theme.text),
                ),
        );

    // Named variables
    if !doc.named_variables.is_empty() {
        content = content.child(
            text("NAMED VARIABLES")
                .font(heading)
                .color(theme.text_secondary),
        );
        let mut vars = col().gap(3.0);
        for nv in doc.named_variables.iter().take(24) {
            let val = if let Some(s) = state.player.store.texts.get(&nv.id) {
                format!("{s:?}")
            } else if let Some(v) = state.player.store.integers.get(&nv.id) {
                format!("{v}")
            } else if let Some(v) = state.player.store.floats.get(&nv.id) {
                format!("{v:.2}")
            } else if let Some(c) = state.player.store.colors.get(&nv.id) {
                format!("#{c:08X}")
            } else {
                "-".to_string()
            };
            vars = vars.child(
                text(format!("{} (#{}): {}", nv.name, nv.id, val))
                    .font(mono)
                    .color(theme.text)
                    .truncate(),
            );
        }
        content = content.child(vars);
    }

    // Host events
    content = content.child(
        text(format!("EVENTS ({})", state.player.events.len()))
            .font(heading)
            .color(theme.text_secondary),
    );
    if state.player.events.is_empty() {
        content = content.child(text("No events yet").font(mono).color(theme.text_secondary));
    } else {
        let mut evs = col().gap(3.0);
        for ev in state.player.events.iter().rev().take(16) {
            evs = evs.child(text(ev.describe()).font(mono).color(theme.text).truncate());
        }
        content = content.child(evs);
    }

    el().key("wb-inspector")
        .w(280.0)
        .h_full()
        .min_h(0.0)
        .fill(bg)
        .border_sides([0.0, 0.0, 0.0, 1.0], border_col)
        .clip_rounded(0.0)
        .scroll(ScrollSpec::default())
        .child(content)
}

fn toolbar_button(
    label: &str,
    dark: bool,
    on_press: impl Fn(&mut RcWorkbenchState) + 'static,
) -> El {
    let theme = tok::theme(dark);
    let bg = if dark {
        Color {
            r: 1.0,
            g: 1.0,
            b: 1.0,
            a: 0.08,
        }
    } else {
        Color {
            r: 0.0,
            g: 0.0,
            b: 0.0,
            a: 0.06,
        }
    };
    let hover = if dark {
        Color {
            r: 1.0,
            g: 1.0,
            b: 1.0,
            a: 0.14,
        }
    } else {
        Color {
            r: 0.0,
            g: 0.0,
            b: 0.0,
            a: 0.11,
        }
    };
    el().px(10.0)
        .py(5.0)
        .radius(6.0)
        .fill(bg)
        .hover_fill(hover)
        .focusable(true)
        .role("button")
        .label(label)
        .on_press(on_press)
        .child(
            text(label)
                .font(TextStyle::new(12.0, 500.0))
                .color(theme.text),
        )
}
