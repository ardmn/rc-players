//! Decoded Remote Compose document IR (immutable once decoded and linked).

use std::collections::HashMap;

use crate::wire::{FloatWord, dim_type};

/// The axes a Row or Column fills because of its children's weights (`RcNode::weights_fill`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct WeightsFill {
    pub width: bool,
    pub height: bool,
}

#[derive(Debug, Clone)]
pub struct RcHeader {
    pub major: i32,
    pub minor: i32,
    pub patch: i32,
    pub width: i32,
    pub height: i32,
    pub density_at_generation: f32,
    pub density_behavior: i32,
    pub modern: bool,
}

#[derive(Debug, Clone)]
pub struct RcDocument {
    pub header: RcHeader,
    pub root: RcNode,
    pub texts: HashMap<i32, String>,
    pub floats: HashMap<i32, f32>,
    pub integers: HashMap<i32, i32>,
    pub booleans: HashMap<i32, bool>,
    pub longs: HashMap<i32, i64>,
    pub colors: HashMap<i32, u32>,
    pub dark_colors: HashMap<i32, u32>,
    pub named_variables: Vec<RcNamedVar>,
    pub float_expressions: Vec<RcFloatExpr>,
    pub int_expressions: Vec<RcIntExpr>,
    pub color_expressions: Vec<RcColorExpr>,
    pub color_attributes: Vec<RcColorAttr>,
    pub text_ops: Vec<RcTextOp>,
    pub id_lists: HashMap<i32, Vec<i32>>,
    pub id_maps: HashMap<i32, RcIdMap>,
    pub float_lists: HashMap<i32, Vec<FloatWord>>,
    pub dynamic_float_list_ids: Vec<i32>,
    pub bitmaps: HashMap<i32, RcBitmap>,
    pub fonts: HashMap<i32, Vec<u8>>,
    pub bitmap_fonts: HashMap<i32, RcBitmapFont>,
    pub binary_data: HashMap<i32, RcBinaryData>,
    pub rc_doc_mappings: HashMap<i32, Vec<RcDocVariableMap>>,
    pub paths: HashMap<i32, RcPath>,
    pub matrices: HashMap<i32, RcMatrixConstant>,
    pub meshes_2d: HashMap<i32, RcAddMesh2D>,
    pub sounds: HashMap<i32, RcSoundData>,
    pub sound_expressions: HashMap<i32, RcSoundExpression>,
    pub shaders: HashMap<i32, RcShaderData>,
    pub particle_defines: Vec<RcParticleDefine>,
    pub functions: HashMap<i32, RcFunctionDef>,
    pub touch_expressions: Vec<RcTouchExpr>,
    pub click_areas: Vec<RcClickArea>,
    pub component_values: Vec<RcComponentValue>,
    pub vector_expressions: Vec<RcVectorExpr>,
    pub root_content_behavior: Option<RcRootContentBehavior>,
    /// Ordered top-level and content-scope state/control-flow operations evaluated each frame.
    pub eval_ops: Vec<RcEvalOp>,
    /// Flat decoded opcodes (excluding Header 0) before LOOM expansion, for conformance census.
    pub raw_opcodes: Vec<u8>,
    /// Linked top-level node count (excluding MacroDefine) + ReferencedOperations declarations + 1 (Header).
    pub linked_op_count: usize,
    /// Drawing operation AndroidX class names in expanded tree order (`records:components`).
    pub drawn_component_names: Vec<&'static str>,
    /// Decoded `AnimationSpec` records in wire order (`records:animation_specs`).
    pub animation_specs: Vec<RcAnimationSpec>,
    /// Decoded `ImpulseOperation` records in wire order (`records:impulses`).
    pub impulse_records: Vec<RcImpulseRecord>,
    /// Decoded `CoreSemantics` records in wire order (`records:semantics`).
    pub semantics_records: Vec<RcSemantics>,
    /// All path IDs declared via `DATA_PATH`, `PATH_CREATE`, or `PATH_ADD` (`records:paths`).
    pub declared_path_ids: Vec<i32>,
    /// All output IDs declared via `PATH_TWEEN` (`records:tweens`).
    pub declared_tween_ids: Vec<i32>,
    /// Leaf layout component animation spec bindings (`records:component_bindings`).
    pub component_bindings: Vec<RcComponentBinding>,
    /// All conditionals in linked tree order for `trace:branches` reporting.
    pub conditional_tree: Vec<RcConditionalMeta>,
    pub operation_count: usize,
    pub unsupported_ops: Vec<RcUnsupportedOp>,
    pub uses_moving_system_vars: bool,
    pub has_3d: bool,
    pub three_d_draw_count: usize,
    pub three_d_mesh_count: usize,
}

impl Default for RcHeader {
    fn default() -> Self {
        Self {
            major: 1,
            minor: 1,
            patch: 0,
            width: 400,
            height: 400,
            density_at_generation: 1.0,
            density_behavior: 0,
            modern: true,
        }
    }
}

impl Default for RcDocument {
    fn default() -> Self {
        Self {
            header: RcHeader::default(),
            root: RcNode::new(-1, RcNodeKind::Root),
            texts: HashMap::new(),
            floats: HashMap::new(),
            integers: HashMap::new(),
            booleans: HashMap::new(),
            longs: HashMap::new(),
            colors: HashMap::new(),
            dark_colors: HashMap::new(),
            named_variables: Vec::new(),
            float_expressions: Vec::new(),
            int_expressions: Vec::new(),
            color_expressions: Vec::new(),
            color_attributes: Vec::new(),
            text_ops: Vec::new(),
            id_lists: HashMap::new(),
            id_maps: HashMap::new(),
            float_lists: HashMap::new(),
            dynamic_float_list_ids: Vec::new(),
            bitmaps: HashMap::new(),
            fonts: HashMap::new(),
            bitmap_fonts: HashMap::new(),
            binary_data: HashMap::new(),
            rc_doc_mappings: HashMap::new(),
            paths: HashMap::new(),
            matrices: HashMap::new(),
            meshes_2d: HashMap::new(),
            sounds: HashMap::new(),
            sound_expressions: HashMap::new(),
            shaders: HashMap::new(),
            particle_defines: Vec::new(),
            functions: HashMap::new(),
            touch_expressions: Vec::new(),
            click_areas: Vec::new(),
            component_values: Vec::new(),
            vector_expressions: Vec::new(),
            root_content_behavior: None,
            eval_ops: Vec::new(),
            raw_opcodes: Vec::new(),
            linked_op_count: 1,
            drawn_component_names: Vec::new(),
            animation_specs: Vec::new(),
            impulse_records: Vec::new(),
            semantics_records: Vec::new(),
            declared_path_ids: Vec::new(),
            declared_tween_ids: Vec::new(),
            component_bindings: Vec::new(),
            conditional_tree: Vec::new(),
            operation_count: 0,
            unsupported_ops: Vec::new(),
            uses_moving_system_vars: false,
            has_3d: false,
            three_d_draw_count: 0,
            three_d_mesh_count: 0,
        }
    }
}

#[derive(Debug, Clone)]
pub struct RcRootContentBehavior {
    pub scroll: i32,
    pub alignment: i32,
    pub sizing: i32,
    pub mode: i32,
}

#[derive(Debug, Clone)]
pub struct RcBinaryData {
    pub id: i32,
    pub data_type: i32,
    pub flags: i32,
    pub data: Vec<u8>,
}

#[derive(Debug, Clone)]
pub struct RcDocVariableMap {
    pub doc_id: i32,
    pub mode: u8,
    pub local_id: i32,
    pub remote_id_or_name: i32,
}

#[derive(Debug, Clone)]
pub struct RcIdMapEntry {
    pub name: String,
    pub value_type: u8,
    pub value_id: i32,
}

#[derive(Debug, Clone)]
pub struct RcIdMap {
    pub id: i32,
    pub entries: Vec<RcIdMapEntry>,
}

#[derive(Debug, Clone)]
pub struct RcMatrixConstant {
    pub id: i32,
    pub matrix_type: i32,
    pub values: Vec<FloatWord>,
}

#[derive(Debug, Clone)]
pub struct RcShaderData {
    pub shader_id: i32,
    pub text_id: i32,
    pub float_uniforms: Vec<(String, Vec<FloatWord>)>,
    pub int_uniforms: Vec<(String, Vec<i32>)>,
    pub bitmap_uniforms: Vec<(String, i32)>,
}

#[derive(Debug, Clone)]
pub struct RcAnimationSpec {
    pub animation_id: i32,
    pub motion_duration: FloatWord,
    pub motion_easing_type: i32,
    pub visibility_duration: FloatWord,
    pub visibility_easing_type: i32,
    pub enter_animation: i32,
    pub exit_animation: i32,
    pub enter_function_id: i32,
    pub exit_function_id: i32,
}

impl RcAnimationSpec {
    pub fn is_enabled(&self) -> bool {
        self.animation_id != 0
    }

    pub fn enter_androidx_value(&self) -> i32 {
        let v = self.enter_animation & 0xff;
        if (0..=8).contains(&v) { v } else { 0 }
    }

    pub fn exit_androidx_value(&self) -> i32 {
        let v = self.exit_animation & 0xff;
        if (0..=8).contains(&v) { v } else { 0 }
    }
}

#[derive(Debug, Clone)]
pub struct RcComponentBinding {
    pub component_type: &'static str,
    pub spec: Option<RcAnimationSpec>,
}

#[derive(Debug, Clone)]
pub struct RcImpulseRecord {
    pub duration: FloatWord,
    pub start_at: FloatWord,
}

#[derive(Debug, Clone)]
pub struct RcConditionalMeta {
    pub uid: usize,
    pub path: String,
    pub cond_type: u8,
    pub left: FloatWord,
    pub right: FloatWord,
    pub child_op_count: usize,
    pub parent_uid: Option<usize>,
}

#[derive(Debug, Clone)]
pub struct RcBitmapFontGlyph {
    pub chars: String,
    pub bitmap_id: i32,
    pub margin_left: i16,
    pub margin_top: i16,
    pub margin_right: i16,
    pub margin_bottom: i16,
    pub bitmap_width: i16,
    pub bitmap_height: i16,
}

#[derive(Debug, Clone)]
pub struct RcBitmapFont {
    pub font_id: i32,
    pub glyphs: Vec<RcBitmapFontGlyph>,
    pub kerning: HashMap<String, i16>,
}

impl RcBitmapFont {
    pub fn lookup_glyph(&self, text: &str, byte_offset: usize) -> Option<&RcBitmapFontGlyph> {
        let rest = text.get(byte_offset..)?;
        self.glyphs
            .iter()
            .filter(|g| rest.starts_with(&g.chars))
            .max_by_key(|g| g.chars.len())
    }
}

#[derive(Debug, Clone)]
pub struct RcAddMesh2D {
    pub mesh_id: i32,
    pub mesh_type: i32,
    pub layout: i32,
    pub u_count: i32,
    pub v_count: i32,
    pub flags: i32,
    pub aux: i32,
    pub expressions: Vec<Vec<FloatWord>>,
    pub indices: Vec<u16>,
    pub vertices: Vec<FloatWord>,
    pub uv: Vec<f32>,
    pub colors: Vec<u32>,
    pub widths: Vec<FloatWord>,
    pub width_positions: Vec<FloatWord>,
    pub antialias_width: Option<FloatWord>,
}

#[derive(Debug, Clone)]
pub struct RcSoundData {
    pub sound_id: i32,
    pub data: Vec<u8>,
}

#[derive(Debug, Clone)]
pub struct RcSoundExpression {
    pub id: i32,
    pub left_volume: FloatWord,
    pub right_volume: FloatWord,
    pub rate: FloatWord,
    pub parameters: Vec<FloatWord>,
}

#[derive(Debug, Clone)]
pub struct RcParticleDefine {
    pub id: i32,
    pub particle_count: usize,
    pub variable_ids: Vec<i32>,
    pub init_equations: Vec<Vec<FloatWord>>,
}

#[derive(Debug, Clone)]
pub struct RcParticleLoop {
    pub id: i32,
    pub restart_equation: Vec<FloatWord>,
    pub update_equations: Vec<Vec<FloatWord>>,
}

#[derive(Debug, Clone)]
pub struct RcParticleCompare {
    pub id: i32,
    pub flags: u16,
    pub min_index: FloatWord,
    pub max_index: FloatWord,
    pub condition: Vec<FloatWord>,
    pub first_equations: Vec<Vec<FloatWord>>,
    pub second_equations: Vec<Vec<FloatWord>>,
}

#[derive(Debug, Clone)]
pub struct RcFunctionDef {
    pub id: i32,
    pub arg_ids: Vec<i32>,
    pub body: Vec<RcEvalOp>,
    pub draw_body: Vec<RcDrawCommand>,
}

#[derive(Debug, Clone)]
pub struct RcTouchExpr {
    pub id: i32,
    pub default_value: FloatWord,
    pub min: FloatWord,
    pub max: FloatWord,
    pub velocity_id: FloatWord,
    pub touch_effects: i32,
    pub expression: Vec<FloatWord>,
    pub stop_mode: i32,
    pub stop_spec: Vec<FloatWord>,
    pub easing_spec: Vec<FloatWord>,
}

#[derive(Debug, Clone)]
pub struct RcLayoutCompute {
    pub compute_type: i32,
    pub bounds_id: i32,
    pub animate_changes: bool,
    pub ops: Vec<RcEvalOp>,
}

/// Ordered state / data / control-flow operations executed during frame evaluation.
#[derive(Debug, Clone)]
pub enum RcEvalOp {
    Theme(i32),
    FloatConst {
        id: i32,
        word: FloatWord,
    },
    IntConst {
        id: i32,
        value: i32,
    },
    ColorConst {
        id: i32,
        argb: u32,
    },
    ColorTheme {
        out_id: i32,
        light_fallback: u32,
        dark_fallback: u32,
    },
    FloatExpr(RcFloatExpr),
    IntExpr(RcIntExpr),
    ColorExpr(RcColorExpr),
    ColorAttr(RcColorAttr),
    TextOp(RcTextOp),
    TextMeasure {
        out_id: i32,
        text_id: i32,
        measure_type: i32,
        text_size: FloatWord,
    },
    BitmapTextMeasure {
        out_id: i32,
        text_id: i32,
        bitmap_font_id: i32,
        measure_type: i32,
        glyph_spacing: FloatWord,
    },
    TextAttr {
        out_id: i32,
        text_id: i32,
        attr_type: i32,
        text_size: FloatWord,
    },
    ImageAttr {
        out_id: i32,
        image_id: i32,
        attr_type: i32,
    },
    TimeAttr {
        out_id: i32,
        time_id: i32,
        attr_type: i32,
        arg_ids: Vec<i32>,
    },
    IdLookup {
        out_id: i32,
        list_id: i32,
        index: FloatWord,
    },
    DataMapLookup {
        out_id: i32,
        map_id: i32,
        key_text_id: i32,
    },
    DynamicFloatList {
        id: i32,
        length: FloatWord,
    },
    UpdateDynamicFloatList {
        list_id: i32,
        index: FloatWord,
        value: FloatWord,
    },
    MatrixExpr {
        id: i32,
        matrix_type: i32,
        words: Vec<FloatWord>,
    },
    MatrixVectorMath {
        math_type: u16,
        matrix_id: i32,
        outputs: Vec<i32>,
        inputs: Vec<FloatWord>,
    },
    PathCreate {
        id: i32,
        sx: FloatWord,
        sy: FloatWord,
    },
    PathAppend {
        id: i32,
        words: Vec<FloatWord>,
    },
    PathTween {
        out_id: i32,
        p1: i32,
        p2: i32,
        tween: FloatWord,
    },
    PathCombine {
        out_id: i32,
        p1: i32,
        p2: i32,
        op: u8,
    },
    PathExpr {
        id: i32,
        flags: i32,
        min: FloatWord,
        max: FloatWord,
        count: FloatWord,
        expr_x: Vec<FloatWord>,
        expr_y: Vec<FloatWord>,
    },
    VectorExpr(RcVectorExpr),
    ParticleReseed {
        id: i32,
    },
    ParticleLoop {
        spec: RcParticleLoop,
        body: Vec<RcEvalOp>,
    },
    ParticleCompare {
        spec: RcParticleCompare,
        body: Vec<RcEvalOp>,
    },
    Conditional {
        uid: usize,
        cond_type: u8,
        left: FloatWord,
        right: FloatWord,
        body: Vec<RcEvalOp>,
    },
    Loop {
        index_id: i32,
        from: FloatWord,
        step: FloatWord,
        until: FloatWord,
        body: Vec<RcEvalOp>,
    },
    Impulse {
        uid: usize,
        duration: FloatWord,
        start_at: FloatWord,
        init_ops: Vec<RcEvalOp>,
        process_ops: Vec<RcEvalOp>,
    },
    FunctionCall {
        id: i32,
        args: Vec<FloatWord>,
    },
    RunAction {
        actions: Vec<RcAction>,
    },
    WakeIn {
        seconds: FloatWord,
    },
    DebugMessage {
        text_id: i32,
        value: FloatWord,
        flags: i32,
    },
    HapticFeedback {
        haptic_type: i32,
    },
    PlaySound {
        sound_id: i32,
    },
}

#[derive(Debug, Clone)]
pub struct RcVectorExpr {
    pub id: i32,
    pub dimension: u8,
    pub flags: u8,
    pub program: Vec<FloatWord>,
}

#[derive(Debug, Clone, Copy)]
pub struct RcComponentValue {
    pub value_type: i32,
    pub component_id: i32,
    pub value_id: i32,
}

#[derive(Debug, Clone)]
pub struct RcUnsupportedOp {
    pub opcode: u8,
    pub name: &'static str,
    pub offset: usize,
    pub note: String,
}

#[derive(Debug, Clone)]
pub struct RcNamedVar {
    pub id: i32,
    pub var_type: i32,
    pub name: String,
}

#[derive(Debug, Clone)]
pub struct RcFloatExpr {
    pub id: i32,
    pub words: Vec<FloatWord>,
    pub animation_words: Option<Vec<FloatWord>>,
}

#[derive(Debug, Clone)]
pub struct RcIntExpr {
    pub out_id: i32,
    pub mask: i32,
    pub values: Vec<i32>,
}

#[derive(Debug, Clone)]
pub struct RcColorExpr {
    pub out_id: i32,
    pub mode_and_alpha: i32,
    pub first: i32,
    pub second: i32,
    pub third: i32,
}

#[derive(Debug, Clone)]
pub struct RcColorAttr {
    pub out_id: i32,
    pub color_id: i32,
    pub attr_type: i32,
}

#[derive(Debug, Clone)]
pub enum RcTextOp {
    FromFloat {
        out_id: i32,
        value: FloatWord,
        digits_before: i16,
        digits_after: i16,
        flags: i32,
    },
    Merge {
        out_id: i32,
        left_id: i32,
        right_id: i32,
    },
    Lookup {
        out_id: i32,
        list_id: i32,
        index: FloatWord,
    },
    LookupInt {
        out_id: i32,
        list_id: i32,
        index_id: i32,
    },
    Transform {
        out_id: i32,
        text_id: i32,
        start: FloatWord,
        length: FloatWord,
        op: i32,
    },
    Subtext {
        out_id: i32,
        text_id: i32,
        start: FloatWord,
        length: FloatWord,
    },
    Length {
        out_id: i32,
        text_id: i32,
    },
}

#[derive(Debug, Clone)]
pub struct RcBitmap {
    pub id: i32,
    pub width: u32,
    pub height: u32,
    pub pixel_type: u16,
    pub encoding: u16,
    pub data: Vec<u8>,
}

#[derive(Debug, Clone)]
pub struct RcPath {
    pub id: i32,
    pub even_odd: bool,
    pub words: Vec<FloatWord>,
}

#[derive(Debug, Clone)]
pub struct RcClickArea {
    pub id: i32,
    pub content_description_id: i32,
    pub left: FloatWord,
    pub top: FloatWord,
    pub right: FloatWord,
    pub bottom: FloatWord,
    pub metadata_id: i32,
}

#[derive(Debug, Clone)]
pub struct RcNode {
    pub component_id: i32,
    pub kind: RcNodeKind,
    pub modifiers: Vec<RcModifier>,
    pub children: Vec<RcNode>,
    pub draw_commands: Vec<RcDrawCommand>,
    pub eval_ops: Vec<RcEvalOp>,
    pub layout_computes: Vec<RcLayoutCompute>,
    pub semantics: Option<RcSemantics>,
    pub animation_spec: Option<RcAnimationSpec>,
    pub theme_filter: i32,
    /// Optional runtime conditional guard (when this node sits inside `ConditionalOperations`).
    pub conditional_guard: Option<(usize, u8, FloatWord, FloatWord)>,
}

impl RcNode {
    pub fn new(component_id: i32, kind: RcNodeKind) -> Self {
        Self {
            component_id,
            kind,
            modifiers: Vec::new(),
            children: Vec::new(),
            draw_commands: Vec::new(),
            eval_ops: Vec::new(),
            layout_computes: Vec::new(),
            semantics: None,
            animation_spec: None,
            theme_filter: -1,
            conditional_guard: None,
        }
    }

    /// Returns the AndroidX class name reported in conformance `tree` probes.
    pub fn androidx_kind(&self) -> &'static str {
        match &self.kind {
            RcNodeKind::Root => "RootLayoutComponent",
            RcNodeKind::Content => "LayoutComponentContent",
            RcNodeKind::Box { .. } => "BoxLayout",
            RcNodeKind::Row {
                collapsible: false, ..
            } => "RowLayout",
            RcNodeKind::Row {
                collapsible: true, ..
            } => "CollapsibleRowLayout",
            RcNodeKind::Column {
                collapsible: false, ..
            } => "ColumnLayout",
            RcNodeKind::Column {
                collapsible: true, ..
            } => "CollapsibleColumnLayout",
            RcNodeKind::Flow { .. } => "FlowLayout",
            RcNodeKind::State { .. } => "StateLayout",
            RcNodeKind::FitBox { .. } => "FitBoxLayout",
            RcNodeKind::Canvas => "CanvasLayout",
            RcNodeKind::CanvasContent => "CanvasContent",
            RcNodeKind::Text(props) => {
                if props.is_core_text {
                    "CoreText"
                } else {
                    "TextLayout"
                }
            }
            RcNodeKind::Image { .. } => "ImageLayout",
            RcNodeKind::Custom { .. } => "Custom",
            RcNodeKind::RcDoc { .. } => "RcDocLayout",
        }
    }

    /// The axes this Row or Column fills, padding included, because it sets no size of its own
    /// along the stack and a laid-out child that is not gone has a positive weight there. Mirrors
    /// AndroidX `RowLayout.isInHorizontalFill` (RowLayout.java:133-134) and
    /// `ColumnLayout.isInVerticalFill` (ColumnLayout.java:135-136) as the View player renders them
    /// (`renders/rust-weighted-spacer-layout`). `is_gone` reports a child's resolved visibility and
    /// `resolve` a weight's current value.
    pub fn weights_fill(
        &self,
        is_gone: impl Fn(&RcNode) -> bool,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> WeightsFill {
        let fills = |horizontal| {
            self.wraps(horizontal) && self.children_have_weights(horizontal, &is_gone, &resolve)
        };
        WeightsFill {
            width: matches!(self.kind, RcNodeKind::Row { .. }) && fills(true),
            height: matches!(self.kind, RcNodeKind::Column { .. }) && fills(false),
        }
    }

    /// Whether a laid-out child that is not gone has a positive width (or height) weight: the
    /// weights AndroidX `RowLayout.computeWrapSize` sums (RowLayout.java:178-190).
    fn children_have_weights(
        &self,
        horizontal: bool,
        is_gone: impl Fn(&RcNode) -> bool,
        resolve: impl Fn(FloatWord) -> f32,
    ) -> bool {
        self.layout_children().any(|child| {
            child
                .weight(horizontal)
                .is_some_and(|weight| resolve(weight) > 0.0)
                && !is_gone(child)
        })
    }

    /// Children AndroidX lays out: a bare `Content` wrapper is looked through, and only layout
    /// kinds outside `ConditionalOperations` are components of the stack (LayoutComponent.java:465).
    fn layout_children(&self) -> impl Iterator<Item = &RcNode> {
        self.children
            .iter()
            .flat_map(|child| {
                if matches!(child.kind, RcNodeKind::Content) && child.modifiers.is_empty() {
                    child.children.iter()
                } else {
                    std::slice::from_ref(child).iter()
                }
            })
            .filter(|child| {
                child.conditional_guard.is_none()
                    && !matches!(
                        child.kind,
                        RcNodeKind::Root | RcNodeKind::Content | RcNodeKind::CanvasContent
                    )
            })
    }

    /// The node's first width (or height) modifier; AndroidX keeps only that one
    /// (LayoutComponent.java:552).
    pub fn size_modifier(&self, horizontal: bool) -> Option<&RcModifier> {
        self.modifiers.iter().find(|modifier| match modifier {
            RcModifier::Width { .. } => horizontal,
            RcModifier::Height { .. } => !horizontal,
            _ => false,
        })
    }

    /// The value of the node's width (or height) weight; a weight after another size does not count.
    pub fn weight(&self, horizontal: bool) -> Option<FloatWord> {
        match self.size_modifier(horizontal)? {
            RcModifier::Width {
                dim_type: dim_type::WEIGHT,
                value,
            }
            | RcModifier::Height {
                dim_type: dim_type::WEIGHT,
                value,
            } => Some(*value),
            _ => None,
        }
    }

    /// Whether the node's width (or height) wraps its content: no size, or a WRAP one.
    fn wraps(&self, horizontal: bool) -> bool {
        !matches!(
            self.size_modifier(horizontal),
            Some(RcModifier::Width { dim_type, .. } | RcModifier::Height { dim_type, .. })
                if *dim_type != dim_type::WRAP
        )
    }
}

#[derive(Debug, Clone)]
pub enum RcNodeKind {
    Root,
    Content,
    Box {
        h_pos: i32,
        v_pos: i32,
    },
    Row {
        h_pos: i32,
        v_pos: i32,
        spaced_by: FloatWord,
        collapsible: bool,
    },
    Column {
        h_pos: i32,
        v_pos: i32,
        spaced_by: FloatWord,
        collapsible: bool,
    },
    Flow {
        h_pos: i32,
        v_pos: i32,
        spaced_by: FloatWord,
        max_items_per_row: i32,
        max_lines: i32,
    },
    State {
        h_pos: i32,
        v_pos: i32,
        index_id: i32,
    },
    FitBox {
        h_pos: i32,
        v_pos: i32,
    },
    Canvas,
    CanvasContent,
    Text(RcTextProps),
    Image {
        bitmap_id: i32,
        scale_type: i32,
        alpha: FloatWord,
    },
    Custom {
        config_id: i32,
    },
    RcDoc {
        url_id: i32,
    },
}

#[derive(Debug, Clone)]
pub struct RcTextProps {
    pub is_core_text: bool,
    pub text_id: i32,
    pub color_argb: u32,
    pub color_id: Option<i32>,
    pub font_size: FloatWord,
    pub font_style: i32,
    pub font_weight: FloatWord,
    pub font_family_id: i32,
    pub text_align: i32,
    pub overflow: i32,
    pub max_lines: i32,
    pub letter_spacing: Option<FloatWord>,
    pub line_height_add: Option<FloatWord>,
    pub line_height_mult: Option<FloatWord>,
    pub underline: bool,
    pub strikethrough: bool,
    pub autosize: bool,
    pub min_font_size: Option<FloatWord>,
    pub max_font_size: Option<FloatWord>,
}

impl Default for RcTextProps {
    fn default() -> Self {
        Self {
            is_core_text: false,
            text_id: -1,
            color_argb: 0xff00_0000,
            color_id: None,
            font_size: FloatWord::literal(16.0),
            font_style: 0,
            font_weight: FloatWord::literal(400.0),
            font_family_id: -1,
            text_align: 5, // start
            overflow: 1,   // clip
            max_lines: i32::MAX,
            letter_spacing: None,
            line_height_add: None,
            line_height_mult: None,
            underline: false,
            strikethrough: false,
            autosize: false,
            min_font_size: None,
            max_font_size: None,
        }
    }
}

#[derive(Debug, Clone)]
pub struct RcSemantics {
    pub content_description_id: i32,
    pub role: i32,
    pub text_id: i32,
    pub state_description_id: i32,
    pub mode: i32,
    pub clickable: bool,
    pub enabled: bool,
}

#[derive(Debug, Clone)]
pub enum RcModifier {
    Width {
        dim_type: i32,
        value: FloatWord,
    },
    Height {
        dim_type: i32,
        value: FloatWord,
    },
    WidthIn {
        min: FloatWord,
        max: FloatWord,
    },
    HeightIn {
        min: FloatWord,
        max: FloatWord,
    },
    DimensionConstraints {
        constraint_type: u8,
        min: FloatWord,
        max: FloatWord,
    },
    Padding {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
    },
    Background {
        flags: i32,
        color_id: i32,
        red: FloatWord,
        green: FloatWord,
        blue: FloatWord,
        alpha: FloatWord,
        shape_type: i32,
    },
    Border {
        flags: i32,
        color_id: i32,
        width: FloatWord,
        rounded_corner: FloatWord,
        red: FloatWord,
        green: FloatWord,
        blue: FloatWord,
        alpha: FloatWord,
        shape_type: i32,
    },
    ClipRect,
    ClipPath {
        path_id: i32,
    },
    RoundedClipRect {
        top_start: FloatWord,
        top_end: FloatWord,
        bottom_start: FloatWord,
        bottom_end: FloatWord,
    },
    Offset {
        x: FloatWord,
        y: FloatWord,
    },
    Visibility {
        visibility_id: i32,
    },
    ZIndex {
        value: FloatWord,
    },
    GraphicsLayer {
        alpha: Option<FloatWord>,
        scale_x: Option<FloatWord>,
        scale_y: Option<FloatWord>,
        rotation_z: Option<FloatWord>,
        translation_x: Option<FloatWord>,
        translation_y: Option<FloatWord>,
        shadow_elevation: Option<FloatWord>,
        shape: Option<i32>,
        shape_radius: Option<FloatWord>,
    },
    Scroll {
        direction: i32,
        position: FloatWord,
        max: FloatWord,
        notch_max: FloatWord,
    },
    Marquee {
        iterations: i32,
        animation_mode: i32,
        repeat_delay_ms: FloatWord,
        initial_delay_ms: FloatWord,
        spacing: FloatWord,
        velocity: FloatWord,
    },
    Ripple,
    AlignBy {
        line: FloatWord,
        flags: i32,
    },
    Click {
        actions: Vec<RcAction>,
    },
    MultiClick {
        click_type: i32,
        actions: Vec<RcAction>,
    },
    TouchDown {
        actions: Vec<RcAction>,
    },
    TouchUp {
        actions: Vec<RcAction>,
    },
    TouchCancel {
        actions: Vec<RcAction>,
    },
    CollapsiblePriority {
        orientation: i32,
        priority: FloatWord,
    },
}

#[derive(Debug, Clone)]
pub enum RcAction {
    HostAction {
        action_id: i32,
    },
    HostNamedAction {
        name_text_id: i32,
        value_type: i32,
        value_id: i32,
    },
    HostMetadataAction {
        action_id: i32,
        metadata_text_id: i32,
    },
    ValueIntChange {
        target_id: i32,
        value: i32,
    },
    ValueIntExprChange {
        target_id: i32,
        expr_id: i32,
    },
    ValueFloatChange {
        target_id: i32,
        value: FloatWord,
    },
    ValueFloatExprChange {
        target_id: i32,
        expr_id: i32,
    },
    ValueStringChange {
        target_id: i32,
        value_id: i32,
    },
    HapticFeedback {
        haptic_type: i32,
    },
    PlaySound {
        sound_id: i32,
    },
}

#[derive(Debug, Clone)]
pub struct RcGradient {
    pub kind: u32, // 0 linear, 1 radial, 2 sweep
    pub color_words: Vec<i32>,
    pub color_register: u32,
    pub stop_words: Vec<FloatWord>,
    pub coord_words: Vec<FloatWord>,
    pub tile_mode: i32,
}

#[derive(Debug, Clone)]
pub struct RcPaint {
    pub color_argb: u32,
    pub color_id: Option<i32>,
    pub alpha: FloatWord,
    pub stroke_width: FloatWord,
    pub style: u32, // 0 fill, 1 stroke, 2 fill+stroke
    pub stroke_cap: u32,
    pub stroke_join: u32,
    pub text_size: FloatWord,
    pub gradient: Option<RcGradient>,
    pub shader_id: Option<i32>,
}

impl Default for RcPaint {
    fn default() -> Self {
        Self {
            color_argb: 0xff00_0000,
            color_id: None,
            alpha: FloatWord::literal(1.0),
            stroke_width: FloatWord::literal(1.0),
            style: 0,
            stroke_cap: 0,
            stroke_join: 0,
            text_size: FloatWord::literal(16.0),
            gradient: None,
            shader_id: None,
        }
    }
}

#[derive(Debug, Clone)]
pub enum RcDrawCommand {
    MatrixSave,
    MatrixRestore,
    MatrixTranslate {
        dx: FloatWord,
        dy: FloatWord,
    },
    MatrixScale {
        sx: FloatWord,
        sy: FloatWord,
        px: FloatWord,
        py: FloatWord,
    },
    MatrixRotate {
        angle: FloatWord,
        px: FloatWord,
        py: FloatWord,
    },
    MatrixSkew {
        kx: FloatWord,
        ky: FloatWord,
    },
    MatrixFromPath {
        path_id: i32,
        fraction: FloatWord,
        v_offset: FloatWord,
        flags: i32,
    },
    MatrixFromMesh2D {
        mesh_id: i32,
        u: FloatWord,
        v: FloatWord,
        flags: i32,
    },
    ClipRect {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
    },
    ClipPath {
        path_id: i32,
        region_op: i32,
    },
    DrawRect {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        paint: RcPaint,
    },
    DrawRoundRect {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        rx: FloatWord,
        ry: FloatWord,
        paint: RcPaint,
    },
    DrawCircle {
        cx: FloatWord,
        cy: FloatWord,
        radius: FloatWord,
        paint: RcPaint,
    },
    DrawOval {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        paint: RcPaint,
    },
    DrawLine {
        x1: FloatWord,
        y1: FloatWord,
        x2: FloatWord,
        y2: FloatWord,
        paint: RcPaint,
    },
    DrawArc {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        start_angle: FloatWord,
        sweep_angle: FloatWord,
        paint: RcPaint,
    },
    DrawSector {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        start_angle: FloatWord,
        sweep_angle: FloatWord,
        paint: RcPaint,
    },
    DrawPath {
        path_id: i32,
        paint: RcPaint,
    },
    DrawTweenPath {
        path1_id: i32,
        path2_id: i32,
        tween: FloatWord,
        start: FloatWord,
        stop: FloatWord,
        paint: RcPaint,
    },
    DrawText {
        text_id: i32,
        start: i32,
        end: i32,
        x: FloatWord,
        y: FloatWord,
        rtl: bool,
        paint: RcPaint,
    },
    DrawTextAnchored {
        text_id: i32,
        x: FloatWord,
        y: FloatWord,
        pan_x: FloatWord,
        pan_y: FloatWord,
        flags: i32,
        paint: RcPaint,
    },
    DrawTextOnPath {
        text_id: i32,
        path_id: i32,
        h_offset: FloatWord,
        v_offset: FloatWord,
        paint: RcPaint,
    },
    DrawTextOnCircle {
        text_id: i32,
        cx: FloatWord,
        cy: FloatWord,
        radius: FloatWord,
        start_angle: FloatWord,
        warp_radius_offset: FloatWord,
        alignment: u8,
        placement: u8,
        paint: RcPaint,
    },
    DrawBitmapFontText {
        text_id: i32,
        bitmap_font_id: i32,
        start: i32,
        end: i32,
        x: FloatWord,
        y: FloatWord,
        glyph_spacing: FloatWord,
        paint: RcPaint,
    },
    DrawBitmapFontTextOnPath {
        text_id: i32,
        bitmap_font_id: i32,
        path_id: i32,
        start: i32,
        end: i32,
        y_adj: FloatWord,
        glyph_spacing: FloatWord,
        paint: RcPaint,
    },
    DrawBitmapTextAnchored {
        text_id: i32,
        bitmap_font_id: i32,
        start: FloatWord,
        end: FloatWord,
        x: FloatWord,
        y: FloatWord,
        pan_x: FloatWord,
        pan_y: FloatWord,
        glyph_spacing: FloatWord,
        paint: RcPaint,
    },
    DrawBitmap {
        image_id: i32,
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        paint: RcPaint,
    },
    DrawBitmapScaled {
        image_id: i32,
        src_left: FloatWord,
        src_top: FloatWord,
        src_right: FloatWord,
        src_bottom: FloatWord,
        dst_left: FloatWord,
        dst_top: FloatWord,
        dst_right: FloatWord,
        dst_bottom: FloatWord,
        scale_type: i32,
        scale_factor: FloatWord,
        paint: RcPaint,
    },
    AddMesh2D(RcAddMesh2D),
    DrawMesh2D {
        mesh_id: i32,
        blend: i32,
        image_id: i32,
        paint: RcPaint,
    },
    DrawToBitmap {
        bitmap_id: i32,
        mode: i32,
        color: u32,
    },
    DrawContent,
    /// Inline state evaluation (e.g., `FloatExpression`, `TextFromFloat`, `PathExpression`, etc.) inside a canvas stream.
    EvalOp(Box<RcEvalOp>),
    Conditional {
        uid: usize,
        cond_type: u8,
        left: FloatWord,
        right: FloatWord,
        body: Vec<RcDrawCommand>,
    },
    Loop {
        index_id: i32,
        from: FloatWord,
        step: FloatWord,
        until: FloatWord,
        body: Vec<RcDrawCommand>,
    },
    Impulse {
        uid: usize,
        duration: FloatWord,
        start_at: FloatWord,
        init_cmds: Vec<RcDrawCommand>,
        process_cmds: Vec<RcDrawCommand>,
    },
    ParticleReseed {
        id: i32,
    },
    ParticleLoop {
        spec: RcParticleLoop,
        body: Vec<RcDrawCommand>,
    },
    ParticleCompare {
        spec: RcParticleCompare,
        body: Vec<RcDrawCommand>,
    },
    FunctionCall {
        id: i32,
        args: Vec<FloatWord>,
    },
    RunAction {
        actions: Vec<RcAction>,
    },
    ThreeD(Rc3DCommand),
}

/// Draft 3D extension commands (`androidx.remote.draft-3d`, opcodes 110–118 and 120),
/// preserved in document order alongside 2D draw commands.
#[derive(Debug, Clone)]
pub enum Rc3DCommand {
    DefineMesh {
        id: i32,
        indices: Vec<i32>,
        verts: Vec<f32>,
        normals: Vec<f32>,
        uv: Vec<f32>,
    },
    SetCamera {
        projection: i32,
        proj_params: Vec<FloatWord>,
        view_params: Vec<FloatWord>,
    },
    MatrixOp {
        sub: i32,
        args: Vec<FloatWord>,
    },
    DrawMesh {
        mesh_id: i32,
        mode: i32,
        paint: RcPaint,
    },
    PaintState {
        sub: i32,
        params: Vec<FloatWord>,
    },
    SetLights {
        types: Vec<i32>,
        colors: Vec<u32>,
        params: Vec<FloatWord>,
    },
    VectorExpression {
        id: i32,
        dimension: u8,
        flags: u8,
        program: Vec<FloatWord>,
    },
    MeshExpression {
        id: i32,
        surface_type: i32,
        flags: i32,
        params: Vec<FloatWord>,
        position: Vec<Vec<FloatWord>>,
        normal: Vec<Vec<FloatWord>>,
        uv: Vec<Vec<FloatWord>>,
    },
    SetTexture {
        bitmap_id: i32,
    },
    MeshPrimitive {
        id: i32,
        prim_type: i32,
        segments: FloatWord,
        flags: i32,
        channels: Vec<Vec<FloatWord>>,
    },
}
