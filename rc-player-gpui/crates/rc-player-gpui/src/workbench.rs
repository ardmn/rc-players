//! Interactive GPUI desktop workbench (`RcWorkbenchView`) showcasing GPUI idioms:
//! - Typed `actions!` + `KeyBinding` dispatch
//! - `FocusHandle` / `Focusable`
//! - `Global` appearance theme (`WorkbenchPalette`)
//! - Stateless `#[derive(IntoElement)]` + `RenderOnce` UI chrome components
//! - Reactive `cx.subscribe` to `RcDocumentState`'s `EventEmitter<RcHostEvent>`

use std::path::PathBuf;
use std::sync::Arc;

use gpui::{
    App, AppContext, Context, Entity, FocusHandle, Focusable, Global, Hsla, InteractiveElement,
    IntoElement, KeyBinding, ParentElement, Render, RenderOnce, SharedString,
    StatefulInteractiveElement, Styled, Subscription, Window, actions, div, px, rgb,
};

use crate::model::RcDocument;
use crate::state::{RcDocumentState, RcHostEvent, RcThemeMode};
use crate::view::RcPlayerView;

actions!(
    rc_player,
    [
        ToggleTheme,
        ResetDocument,
        NextDocument,
        PrevDocument,
        ToggleInspector,
        ToggleWireframe3D,
        ResetCamera3D,
        Quit,
    ]
);

/// Registers GPUI keybindings for the RC workbench.
pub fn bind_default_keys(cx: &mut App) {
    cx.bind_keys([
        KeyBinding::new("cmd-d", ToggleTheme, None),
        KeyBinding::new("ctrl-d", ToggleTheme, None),
        KeyBinding::new("r", ResetDocument, None),
        KeyBinding::new("right", NextDocument, None),
        KeyBinding::new("left", PrevDocument, None),
        KeyBinding::new("i", ToggleInspector, None),
        KeyBinding::new("w", ToggleWireframe3D, None),
        KeyBinding::new("0", ResetCamera3D, None),
        KeyBinding::new("q", Quit, None),
        KeyBinding::new("escape", Quit, None),
    ]);
}

/// Global workbench UI chrome palette stored via GPUI's `Global` trait.
#[derive(Debug, Clone, Copy)]
pub struct WorkbenchPalette {
    pub app_bg: Hsla,
    pub panel_bg: Hsla,
    pub surface_bg: Hsla,
    pub border: Hsla,
    pub text: Hsla,
    pub muted: Hsla,
    pub accent: Hsla,
    pub warn: Hsla,
}

impl Global for WorkbenchPalette {}

impl WorkbenchPalette {
    pub fn for_theme(mode: RcThemeMode) -> Self {
        match mode {
            RcThemeMode::Light => Self {
                app_bg: rgb(0xf1f5f9).into(),
                panel_bg: rgb(0xffffff).into(),
                surface_bg: rgb(0xe2e8f0).into(),
                border: rgb(0xcbd5e1).into(),
                text: rgb(0x0f172a).into(),
                muted: rgb(0x475569).into(),
                accent: rgb(0x2563eb).into(),
                warn: rgb(0xd97706).into(),
            },
            RcThemeMode::Dark => Self {
                app_bg: rgb(0x0f172a).into(),
                panel_bg: rgb(0x1e293b).into(),
                surface_bg: rgb(0x0b1220).into(),
                border: rgb(0x334155).into(),
                text: rgb(0xf8fafc).into(),
                muted: rgb(0x94a3b8).into(),
                accent: rgb(0x3b82f6).into(),
                warn: rgb(0xf59e0b).into(),
            },
        }
    }
}

type PillClickHandler = Box<dyn Fn(&mut Window, &mut App) + 'static>;

/// Stateless GPUI component (`RenderOnce`) for compact toolbar action buttons.
#[derive(IntoElement)]
struct PillButton {
    id: SharedString,
    label: SharedString,
    active: bool,
    palette: WorkbenchPalette,
    on_click: PillClickHandler,
}

impl PillButton {
    fn new(
        id: impl Into<SharedString>,
        label: impl Into<SharedString>,
        active: bool,
        palette: WorkbenchPalette,
        on_click: impl Fn(&mut Window, &mut App) + 'static,
    ) -> Self {
        Self {
            id: id.into(),
            label: label.into(),
            active,
            palette,
            on_click: Box::new(on_click),
        }
    }
}

impl RenderOnce for PillButton {
    fn render(self, _window: &mut Window, _cx: &mut App) -> impl IntoElement {
        let bg = if self.active {
            self.palette.accent
        } else {
            self.palette.surface_bg
        };
        let fg: Hsla = if self.active {
            rgb(0xffffff).into()
        } else {
            self.palette.text
        };
        let cb = self.on_click;
        div()
            .id(self.id)
            .px_2p5()
            .py_1()
            .rounded_md()
            .bg(bg)
            .text_xs()
            .text_color(fg)
            .cursor_pointer()
            .on_click(move |_ev, window, cx| cb(window, cx))
            .child(self.label)
    }
}

/// Stateless GPUI component (`RenderOnce`) for small diagnostic badges.
#[derive(IntoElement)]
struct MetricChip {
    label: SharedString,
    value: SharedString,
    palette: WorkbenchPalette,
}

impl RenderOnce for MetricChip {
    fn render(self, _window: &mut Window, _cx: &mut App) -> impl IntoElement {
        div()
            .flex()
            .flex_row()
            .gap_1()
            .px_2()
            .py_0p5()
            .rounded_sm()
            .bg(self.palette.surface_bg)
            .text_xs()
            .child(div().text_color(self.palette.muted).child(self.label))
            .child(div().text_color(self.palette.text).child(self.value))
    }
}

/// Loaded document entry inside [`RcWorkbenchView`].
pub struct LoadedRcDoc {
    pub label: String,
    pub path: PathBuf,
    pub doc: Arc<RcDocument>,
}

/// Full GPUI viewer window wrapping [`RcPlayerView`] with theme/document controls & event feed.
pub struct RcWorkbenchView {
    docs: Vec<LoadedRcDoc>,
    active_index: usize,
    doc_state: Entity<RcDocumentState>,
    player: Entity<RcPlayerView>,
    focus_handle: FocusHandle,
    show_inspector: bool,
    recent_events: Vec<String>,
    _subscriptions: Vec<Subscription>,
}

impl RcWorkbenchView {
    pub fn new(
        docs: Vec<LoadedRcDoc>,
        initial_theme: RcThemeMode,
        show_inspector: bool,
        cx: &mut Context<Self>,
    ) -> Self {
        let first_doc = docs[0].doc.clone();
        let doc_state = cx.new(|cx| {
            let mut s = RcDocumentState::new(first_doc);
            s.set_theme(initial_theme, cx);
            s
        });
        let player =
            cx.new(|cx| RcPlayerView::new(doc_state.clone(), cx).with_interactive_3d(true));
        cx.set_global(WorkbenchPalette::for_theme(initial_theme));

        let mut view = Self {
            docs,
            active_index: 0,
            doc_state,
            player,
            focus_handle: cx.focus_handle(),
            show_inspector,
            recent_events: Vec::new(),
            _subscriptions: Vec::new(),
        };
        view.attach_subscriptions(cx);
        view
    }

    pub fn set_wireframe_3d(&self, enabled: bool, cx: &mut Context<Self>) {
        self.doc_state.update(cx, |s, cx| {
            s.set_wireframe_3d(enabled);
            cx.notify();
        });
    }

    fn attach_subscriptions(&mut self, cx: &mut Context<Self>) {
        self._subscriptions.clear();
        let state = self.doc_state.clone();
        let sub_events = cx.subscribe(&state, |this, _entity, event: &RcHostEvent, cx| {
            this.recent_events.push(event.describe());
            if this.recent_events.len() > 24 {
                this.recent_events.remove(0);
            }
            cx.notify();
        });
        let sub_obs = cx.observe(&state, |_this, entity, cx| {
            let theme = entity.read(cx).theme();
            cx.set_global(WorkbenchPalette::for_theme(theme));
            cx.notify();
        });
        self._subscriptions.push(sub_events);
        self._subscriptions.push(sub_obs);
    }

    fn select_doc(&mut self, index: usize, cx: &mut Context<Self>) {
        if index >= self.docs.len() || index == self.active_index {
            return;
        }
        let theme = self.doc_state.read(cx).theme();
        let wireframe = self.doc_state.read(cx).wireframe_3d();
        self.active_index = index;
        let doc = self.docs[index].doc.clone();
        self.doc_state = cx.new(|cx| {
            let mut s = RcDocumentState::new(doc);
            s.set_theme(theme, cx);
            s.set_wireframe_3d(wireframe);
            s
        });
        self.player =
            cx.new(|cx| RcPlayerView::new(self.doc_state.clone(), cx).with_interactive_3d(true));
        self.recent_events.clear();
        self.attach_subscriptions(cx);
        cx.notify();
    }

    fn on_toggle_theme(&mut self, _: &ToggleTheme, _window: &mut Window, cx: &mut Context<Self>) {
        self.doc_state.update(cx, |s, cx| s.toggle_theme(cx));
    }

    fn on_reset(&mut self, _: &ResetDocument, _window: &mut Window, cx: &mut Context<Self>) {
        self.doc_state.update(cx, |s, cx| s.reset(cx));
        self.recent_events.clear();
        cx.notify();
    }

    fn on_next_doc(&mut self, _: &NextDocument, _window: &mut Window, cx: &mut Context<Self>) {
        if self.docs.len() > 1 {
            let next = (self.active_index + 1) % self.docs.len();
            self.select_doc(next, cx);
        }
    }

    fn on_prev_doc(&mut self, _: &PrevDocument, _window: &mut Window, cx: &mut Context<Self>) {
        if self.docs.len() > 1 {
            let prev = if self.active_index == 0 {
                self.docs.len() - 1
            } else {
                self.active_index - 1
            };
            self.select_doc(prev, cx);
        }
    }

    fn on_toggle_inspector(
        &mut self,
        _: &ToggleInspector,
        _window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.show_inspector = !self.show_inspector;
        cx.notify();
    }

    fn on_toggle_wireframe(
        &mut self,
        _: &ToggleWireframe3D,
        _window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.doc_state.update(cx, |s, cx| s.toggle_wireframe_3d(cx));
    }

    fn on_reset_camera_3d(
        &mut self,
        _: &ResetCamera3D,
        _window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.doc_state.update(cx, |s, cx| s.reset_camera_3d(cx));
    }

    fn on_quit(&mut self, _: &Quit, _window: &mut Window, cx: &mut Context<Self>) {
        cx.quit();
    }
}

impl Focusable for RcWorkbenchView {
    fn focus_handle(&self, _cx: &App) -> FocusHandle {
        self.focus_handle.clone()
    }
}

impl Render for RcWorkbenchView {
    fn render(&mut self, _window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let palette = *cx.global::<WorkbenchPalette>();
        let state_ref = self.doc_state.read(cx);
        let doc = state_ref.document().clone();
        let theme = state_ref.theme();
        let (logical_w, logical_h) = state_ref.logical_size();
        let orbit_3d = state_ref.orbit_3d();
        let wireframe_3d = state_ref.wireframe_3d();
        let active_label = self.docs[self.active_index].label.clone();

        let state_for_theme = self.doc_state.clone();
        let state_for_reset = self.doc_state.clone();
        let state_for_wireframe = self.doc_state.clone();
        let state_for_cam_reset = self.doc_state.clone();
        let weak_self = cx.entity().downgrade();

        let mut header_left = div()
            .flex()
            .flex_row()
            .items_center()
            .gap_2()
            .child(
                div()
                    .text_sm()
                    .font_weight(gpui::FontWeight::SEMIBOLD)
                    .text_color(palette.text)
                    .child(active_label),
            )
            .child(MetricChip {
                label: "v".into(),
                value: format!(
                    "{}.{}.{}",
                    doc.header.major, doc.header.minor, doc.header.patch
                )
                .into(),
                palette,
            })
            .child(MetricChip {
                label: "size".into(),
                value: format!("{:.0}x{:.0}", logical_w, logical_h).into(),
                palette,
            })
            .child(MetricChip {
                label: "ops".into(),
                value: format!("{}", doc.operation_count).into(),
                palette,
            });

        if doc.has_3d {
            header_left = header_left.child(MetricChip {
                label: "3d".into(),
                value: format!("{}m/{}d", doc.three_d_mesh_count, doc.three_d_draw_count).into(),
                palette,
            });
        }

        let mut toolbar = div()
            .flex()
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap_2()
            .px_3()
            .py_2()
            .bg(palette.panel_bg)
            .border_b_1()
            .border_color(palette.border)
            .child(header_left);

        let mut controls = div().flex().flex_row().items_center().gap_1p5();
        if self.docs.len() > 1 {
            let w_prev = weak_self.clone();
            let w_next = weak_self.clone();
            controls = controls
                .child(PillButton::new(
                    "prev-doc",
                    "Prev",
                    false,
                    palette,
                    move |w, cx| {
                        let _ =
                            w_prev.update(cx, |this, cx| this.on_prev_doc(&PrevDocument, w, cx));
                    },
                ))
                .child(PillButton::new(
                    "next-doc",
                    "Next",
                    false,
                    palette,
                    move |w, cx| {
                        let _ =
                            w_next.update(cx, |this, cx| this.on_next_doc(&NextDocument, w, cx));
                    },
                ));
        }
        if doc.has_3d {
            controls = controls.child(PillButton::new(
                "toggle-wireframe-3d",
                "Wireframe",
                wireframe_3d,
                palette,
                move |_w, cx| {
                    state_for_wireframe.update(cx, |s, cx| s.toggle_wireframe_3d(cx));
                },
            ));
            if !orbit_3d.is_identity() {
                controls = controls.child(PillButton::new(
                    "reset-camera-3d",
                    "Reset 3D",
                    false,
                    palette,
                    move |_w, cx| {
                        state_for_cam_reset.update(cx, |s, cx| s.reset_camera_3d(cx));
                    },
                ));
            }
        }
        let w_insp = weak_self.clone();
        controls = controls
            .child(PillButton::new(
                "toggle-theme",
                format!("Theme: {}", theme.label()),
                theme == RcThemeMode::Dark,
                palette,
                move |_w, cx| {
                    state_for_theme.update(cx, |s, cx| s.toggle_theme(cx));
                },
            ))
            .child(PillButton::new(
                "reset-doc",
                "Reset",
                false,
                palette,
                move |_w, cx| {
                    state_for_reset.update(cx, |s, cx| s.reset(cx));
                },
            ))
            .child(PillButton::new(
                "toggle-inspector",
                "Inspector",
                self.show_inspector,
                palette,
                move |w, cx| {
                    let _ = w_insp.update(cx, |this, cx| {
                        this.on_toggle_inspector(&ToggleInspector, w, cx)
                    });
                },
            ));
        toolbar = toolbar.child(controls);

        let stage = div()
            .flex_1()
            .flex()
            .items_center()
            .justify_center()
            .p_6()
            .bg(palette.app_bg)
            .child(
                div()
                    .rounded_md()
                    .border_1()
                    .border_color(palette.border)
                    .bg(rgb(0xffffff))
                    .overflow_hidden()
                    .child(self.player.clone()),
            );

        let mut body = div()
            .flex_1()
            .flex()
            .flex_row()
            .overflow_hidden()
            .child(stage);

        if self.show_inspector {
            let mut inspector = div()
                .w(px(260.0))
                .flex()
                .flex_col()
                .gap_3()
                .p_3()
                .bg(palette.panel_bg)
                .border_l_1()
                .border_color(palette.border)
                .text_xs();

            // Document list when multiple files are loaded
            if self.docs.len() > 1 {
                let mut list = div().flex().flex_col().gap_1().child(
                    div()
                        .font_weight(gpui::FontWeight::SEMIBOLD)
                        .text_color(palette.muted)
                        .child("DOCUMENTS"),
                );
                for (idx, item) in self.docs.iter().enumerate() {
                    let w_sel = weak_self.clone();
                    list = list.child(PillButton::new(
                        format!("doc-item-{idx}"),
                        item.label.clone(),
                        idx == self.active_index,
                        palette,
                        move |_w, cx| {
                            let _ = w_sel.update(cx, |this, cx| this.select_doc(idx, cx));
                        },
                    ));
                }
                inspector = inspector.child(list);
            }

            // Diagnostics
            let mut diag = div().flex().flex_col().gap_1().child(
                div()
                    .font_weight(gpui::FontWeight::SEMIBOLD)
                    .text_color(palette.muted)
                    .child("DIAGNOSTICS"),
            );
            diag = diag
                .child(div().text_color(palette.text).child(format!(
                    "Header: {}x{} @ {}x (mode {})",
                    doc.header.width,
                    doc.header.height,
                    doc.header.density_at_generation,
                    doc.header.density_behavior
                )))
                .child(div().text_color(palette.text).child(format!(
                    "Vars: {} named, {} floats, {} ints, {} colors",
                    doc.named_variables.len(),
                    doc.floats.len(),
                    doc.integers.len(),
                    doc.colors.len()
                )))
                .child(div().text_color(palette.text).child(format!(
                    "Assets: {} bitmaps, {} paths, {} texts",
                    doc.bitmaps.len(),
                    doc.paths.len(),
                    doc.texts.len()
                )));
            if doc.has_3d {
                diag = diag
                    .child(div().text_color(palette.text).child(format!(
                        "3D: {} meshes, {} draws{}",
                        doc.three_d_mesh_count,
                        doc.three_d_draw_count,
                        if wireframe_3d { " (wireframe)" } else { "" }
                    )))
                    .child(div().text_color(palette.muted).child(format!(
                        "Orbit: yaw={:.0}° pitch={:.0}° zoom={:.2}x (drag/scroll)",
                        orbit_3d.yaw_rad.to_degrees(),
                        orbit_3d.pitch_rad.to_degrees(),
                        orbit_3d.zoom
                    )));
            }
            if !doc.unsupported_ops.is_empty() {
                diag = diag.child(
                    div()
                        .text_color(palette.warn)
                        .child(format!("Unsupported ops: {}", doc.unsupported_ops.len())),
                );
            }
            inspector = inspector.child(diag);

            // Live EventEmitter log
            let mut events = div().flex().flex_col().gap_1().child(
                div()
                    .font_weight(gpui::FontWeight::SEMIBOLD)
                    .text_color(palette.muted)
                    .child("HOST EVENTS & STATE"),
            );
            if self.recent_events.is_empty() {
                events = events.child(
                    div()
                        .text_color(palette.muted)
                        .child("Click interactive elements to emit events."),
                );
            } else {
                for ev in self.recent_events.iter().rev().take(12) {
                    events = events.child(
                        div()
                            .px_1p5()
                            .py_0p5()
                            .rounded_sm()
                            .bg(palette.surface_bg)
                            .text_color(palette.text)
                            .child(ev.clone()),
                    );
                }
            }
            inspector = inspector.child(events);
            body = body.child(inspector);
        }

        div()
            .id("rc-workbench-root")
            .track_focus(&self.focus_handle)
            .on_action(cx.listener(Self::on_toggle_theme))
            .on_action(cx.listener(Self::on_reset))
            .on_action(cx.listener(Self::on_next_doc))
            .on_action(cx.listener(Self::on_prev_doc))
            .on_action(cx.listener(Self::on_toggle_inspector))
            .on_action(cx.listener(Self::on_toggle_wireframe))
            .on_action(cx.listener(Self::on_reset_camera_3d))
            .on_action(cx.listener(Self::on_quit))
            .flex()
            .flex_col()
            .size_full()
            .bg(palette.app_bg)
            .child(toolbar)
            .child(body)
    }
}
