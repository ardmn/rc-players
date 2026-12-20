//! Binary `.rc` stream decoder + LOOM linker producing an immutable [`RcDocument`].
//!
//! Decoding runs in two clean stages:
//! 1. Decode every operation in the flat stream (all 169 `rc-operations.manifest` opcodes plus
//!    the 10 optional draft-3D opcodes), preserving each operation's exact wire byte slice so LOOM
//!    macro/foreach expansion can re-decode bodies under a forked [`IdRemapper`].
//! 2. Link containers (`CONTAINER_STARTS` / `CONTAINER_END`), expand LOOM (`MacroDefine`,
//!    `MacroCall`, `MacroBlock`, `MacroArgument`, `MacroForEach`, `ReferencedOperations`,
//!    `IncludeReferencedOperations`, `ComponentStart`), compute conformance census/record metadata,
//!    and lower into [`RcDocument`].

use std::collections::{HashMap, HashSet};

use crate::model::*;
use crate::wire::*;

/// The API level SKIP (op 241) gates against: AndroidX `CoreDocument.DOCUMENT_API_LEVEL`, the
/// same level the Kotlin codec decodes at.
const LIBRARY_API_LEVEL: i32 = 8;
const PROFILE_BITS: i32 = 0x201;
const MAX_NESTING_DEPTH: usize = 256;
const MAX_EXPANSION_DEPTH: usize = 64;
const MAX_EXPANDED_NODES: usize = 100_000;
const MAX_PARTICLES: usize = 8_000;
const MAX_PARTICLE_VARS: usize = 2_000;
const MAX_PARTICLE_EXPR_WORDS: usize = 32;
const MAX_COMPARE_EXPR_WORDS: usize = 46;
const MAX_SOUND_BYTES: usize = 256 * 1024;

/// Options controlling which optional wire extensions are accepted when decoding `.rc` streams,
/// and how a document that leaves a header property out is read.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DecodeOptions {
    /// Enable the draft 3D extension (`androidx.remote.draft-3d`, opcodes 110–118 and 120).
    pub enable_3d: bool,
    /// The measure version a document that declares no `FEATURE_MEASURE_VERSION` (header key 17)
    /// is laid out with. A document's declared version always wins.
    ///
    /// Defaults to [`crate::layout::DEFAULT_MEASURE_VERSION`] (5, `COMPOSITIONAL_MEASURE`), as
    /// androidx-main reads an undeclared document. Every released AndroidX player to date
    /// (`remote-core` 1.0.0-alpha26 included) and the Android 16 platform player read one as 4
    /// (`ENFORCE_CONSTRAINTS`), and their writers declare no version: a host playing documents
    /// written for them can set 4 to lay them out as their author saw them.
    pub default_measure_version: i32,
}

impl DecodeOptions {
    /// Decode only core AndroidX operations; draft 3D opcodes fail with `WireError::Unsupported`.
    pub const fn core_only() -> Self {
        Self {
            enable_3d: false,
            default_measure_version: crate::layout::DEFAULT_MEASURE_VERSION,
        }
    }

    /// Decode core operations plus the draft 3D extension.
    pub const fn with_3d() -> Self {
        Self {
            enable_3d: true,
            default_measure_version: crate::layout::DEFAULT_MEASURE_VERSION,
        }
    }

    /// These options, laying out a document that declares no measure version with `version`.
    pub const fn with_default_measure_version(self, version: i32) -> Self {
        Self {
            default_measure_version: version,
            ..self
        }
    }
}

impl Default for DecodeOptions {
    fn default() -> Self {
        Self::with_3d()
    }
}

#[derive(Debug, Clone, Default)]
struct RawTextStyle {
    ints: HashMap<u8, i32>,
    floats: HashMap<u8, FloatWord>,
    bools: HashMap<u8, bool>,
}

/// Decoded single wire operation carrying its exact raw byte span for LOOM re-decoding.
#[derive(Debug, Clone)]
struct WireOp {
    opcode: u8,
    raw_bytes: Vec<u8>,
    payload: RawOp,
    /// A layout component's `animationId` (the shared-element key `StateLayout` matches on).
    layout_animation_id: Option<i32>,
}

#[derive(Debug, Clone)]
enum RawOp {
    ContainerEnd,
    Skip,
    NoOp,
    Theme(i32),
    RootContentBehavior(RcRootContentBehavior),
    RootContentDescription(#[allow(dead_code)] i32),
    DebugMessage {
        text_id: i32,
        value: FloatWord,
        flags: i32,
    },
    WakeIn(FloatWord),
    HapticFeedback(i32),
    AnimationSpec(RcAnimationSpec),
    // Data definitions
    DataText {
        id: i32,
        text: String,
    },
    DataFloat {
        id: i32,
        word: FloatWord,
    },
    AnimatedFloat(RcFloatExpr),
    DataInt {
        id: i32,
        value: i32,
    },
    IntExpr(RcIntExpr),
    DataBoolean {
        id: i32,
        value: bool,
    },
    DataLong {
        id: i32,
        value: i64,
    },
    ColorConstant {
        id: i32,
        argb: u32,
    },
    ColorExpr(RcColorExpr),
    ColorTheme {
        out_id: i32,
        light_fallback: u32,
        dark_fallback: u32,
    },
    ColorAttr(RcColorAttr),
    NamedVariable(RcNamedVar),
    IdList {
        id: i32,
        ids: Vec<i32>,
    },
    FloatList {
        id: i32,
        words: Vec<FloatWord>,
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
    IdMap(RcIdMap),
    DataMapLookup {
        out_id: i32,
        map_id: i32,
        key_text_id: i32,
    },
    IdLookup {
        out_id: i32,
        list_id: i32,
        index: FloatWord,
    },
    ModifierPropertyBundle {
        _bundle_id: i32,
        _parent_bundle_id: i32,
        properties: Vec<(i32, i32)>,
    },
    PropertyBundleLookup {
        value_id: i32,
        component_id: i32,
        property_id: i32,
        default_value: i32,
    },
    DataBitmap(RcBitmap),
    DataFont {
        id: i32,
        data: Vec<u8>,
    },
    DataBitmapFont(RcBitmapFont),
    DataSound(RcSoundData),
    SoundExpr(RcSoundExpression),
    PlaySound(i32),
    BinaryData(RcBinaryData),
    MapRcDocVariables(RcDocVariableMap),
    DataPath(RcPath),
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
    DataShader(RcShaderData),
    MatrixConstant(RcMatrixConstant),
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
    MatrixFromPath {
        path_id: i32,
        fraction: FloatWord,
        v_offset: FloatWord,
        flags: i32,
    },
    AddMesh2D(RcAddMesh2D),
    DrawMesh2D {
        mesh_id: i32,
        blend: i32,
        image_id: i32,
    },
    MatrixFromMesh2D {
        mesh_id: i32,
        u: FloatWord,
        v: FloatWord,
        flags: i32,
    },
    ParticleDefine(RcParticleDefine),
    ParticleLoop(RcParticleLoop),
    ParticleCompare(RcParticleCompare),
    TextOp(RcTextOp),
    TextMeasure {
        out_id: i32,
        text_id: i32,
        measure_type: i32,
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
    ComponentValue(RcComponentValue),
    TouchExpr(RcTouchExpr),
    TextStyle(RawTextStyle),
    // Layout nodes (containers)
    ComponentStart,
    LayoutRoot {
        id: i32,
    },
    LayoutContent {
        id: i32,
    },
    LayoutBox {
        id: i32,
        h_pos: i32,
        v_pos: i32,
    },
    LayoutRow {
        id: i32,
        h_pos: i32,
        v_pos: i32,
        spaced_by: FloatWord,
        collapsible: bool,
    },
    LayoutColumn {
        id: i32,
        h_pos: i32,
        v_pos: i32,
        spaced_by: FloatWord,
        collapsible: bool,
    },
    LayoutFlow {
        id: i32,
        h_pos: i32,
        v_pos: i32,
        spaced_by: FloatWord,
        max_items_per_row: i32,
        max_lines: i32,
    },
    LayoutState {
        id: i32,
        h_pos: i32,
        v_pos: i32,
        index_id: i32,
    },
    LayoutFitBox {
        id: i32,
        h_pos: i32,
        v_pos: i32,
    },
    LayoutCanvas {
        id: i32,
    },
    LayoutCanvasContent {
        id: i32,
    },
    LayoutText {
        id: i32,
        props: RcTextProps,
    },
    CoreText {
        text_id: i32,
        style: RawTextStyle,
    },
    LayoutImage {
        id: i32,
        bitmap_id: i32,
        scale_type: i32,
        alpha: FloatWord,
    },
    LayoutCustom {
        id: i32,
        config_id: i32,
    },
    LayoutRcDoc {
        id: i32,
        url_id: i32,
    },
    // Modifiers & Actions
    Modifier(RcModifier),
    Semantics(RcSemantics),
    ModifierClick,
    ModifierMultiClick(i32),
    ModifierTouchDown,
    ModifierTouchUp,
    ModifierTouchCancel,
    ModifierScroll(RcModifier),
    RunAction,
    ClickArea(RcClickArea),
    Action(RcAction),
    // Structural / control flow containers
    CanvasOperations,
    Conditional {
        cond_type: u8,
        left: FloatWord,
        right: FloatWord,
    },
    Loop {
        index_id: i32,
        from: FloatWord,
        step: FloatWord,
        until: FloatWord,
    },
    LayoutCompute {
        compute_type: i32,
        bounds_id: i32,
        animate_changes: bool,
    },
    ImpulseStart {
        duration: FloatWord,
        start_at: FloatWord,
    },
    ImpulseProcess,
    FunctionDefine {
        id: i32,
        arg_ids: Vec<i32>,
    },
    FunctionCall {
        id: i32,
        args: Vec<FloatWord>,
    },
    // LOOM
    ReferencedOperations {
        id: i32,
    },
    IncludeReferencedOperations {
        id: i32,
    },
    MacroDefine {
        id: i32,
        param_ids: Vec<i32>,
        body: Vec<u8>,
    },
    MacroCall {
        id: i32,
        arg_ids: Vec<i32>,
    },
    MacroForEach {
        collection_id: i32,
        local_item_id: i32,
    },
    MacroArgument {
        param_index: i32,
    },
    MacroBlock {
        param_index: i32,
    },
    // Paint & Draw ops
    PaintValues(Vec<i32>),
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
    },
    DrawRoundRect {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        rx: FloatWord,
        ry: FloatWord,
    },
    DrawCircle {
        cx: FloatWord,
        cy: FloatWord,
        radius: FloatWord,
    },
    DrawOval {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
    },
    DrawLine {
        x1: FloatWord,
        y1: FloatWord,
        x2: FloatWord,
        y2: FloatWord,
    },
    DrawArc {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        start_angle: FloatWord,
        sweep_angle: FloatWord,
    },
    DrawSector {
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
        start_angle: FloatWord,
        sweep_angle: FloatWord,
    },
    DrawPath {
        path_id: i32,
    },
    DrawTweenPath {
        path1_id: i32,
        path2_id: i32,
        tween: FloatWord,
        start: FloatWord,
        stop: FloatWord,
    },
    DrawText {
        text_id: i32,
        start: i32,
        end: i32,
        x: FloatWord,
        y: FloatWord,
        rtl: bool,
    },
    DrawTextAnchored {
        text_id: i32,
        x: FloatWord,
        y: FloatWord,
        pan_x: FloatWord,
        pan_y: FloatWord,
        flags: i32,
    },
    DrawTextOnPath {
        text_id: i32,
        path_id: i32,
        h_offset: FloatWord,
        v_offset: FloatWord,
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
    },
    DrawBitmapFontText {
        text_id: i32,
        bitmap_font_id: i32,
        start: i32,
        end: i32,
        x: FloatWord,
        y: FloatWord,
        glyph_spacing: FloatWord,
    },
    DrawBitmapFontTextOnPath {
        text_id: i32,
        bitmap_font_id: i32,
        path_id: i32,
        start: i32,
        end: i32,
        y_adj: FloatWord,
        glyph_spacing: FloatWord,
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
    },
    DrawBitmap {
        image_id: i32,
        left: FloatWord,
        top: FloatWord,
        right: FloatWord,
        bottom: FloatWord,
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
    },
    DrawToBitmap {
        bitmap_id: i32,
        mode: i32,
        color: u32,
    },
    DrawContent,
    ThreeD(Rc3DCommand),
}

#[derive(Debug, Clone)]
enum LinkedNode {
    Op(WireOp),
    Container {
        op: WireOp,
        children: Vec<LinkedNode>,
    },
}

impl LinkedNode {
    fn op(&self) -> &WireOp {
        match self {
            LinkedNode::Op(op) => op,
            LinkedNode::Container { op, .. } => op,
        }
    }
}

/// Decodes a Remote Compose `.rc` binary payload into an [`RcDocument`] with default extensions.
pub fn decode_document(bytes: &[u8]) -> Result<RcDocument, WireError> {
    decode_document_with_options(bytes, DecodeOptions::default())
}

/// Decodes a Remote Compose `.rc` binary payload with explicit [`DecodeOptions`].
pub fn decode_document_with_options(
    bytes: &[u8],
    options: DecodeOptions,
) -> Result<RcDocument, WireError> {
    let mut r = WireReader::new(bytes);

    let first_op = r.read_u8("header opcode")?;
    if first_op != opcode::HEADER {
        return Err(r.malformed(format!(
            "document must start with Header (0), got opcode {first_op}"
        )));
    }
    let header = decode_header(&mut r, options.default_measure_version)?;
    let ops_start = r.offset();

    let mut op_budget = MAX_OPERATIONS.saturating_sub(1);
    let flat_ops = decode_flat_ops(&mut r, options, &mut op_budget)?;
    let mut uses_moving_system_vars = r.saw_moving_system_var();

    // Census opcodes from the decoded flat stream (excluding Header 0, which is added in conformance).
    let raw_opcodes: Vec<u8> = flat_ops
        .iter()
        .filter(|o| o.opcode != opcode::SKIP)
        .map(|o| o.opcode)
        .collect();
    let operation_count = 1 + flat_ops.len();
    let ref_ops_decl_count = flat_ops
        .iter()
        .filter(|o| o.opcode == opcode::REFERENCED_OPERATIONS)
        .count();

    // Stage 2: Link and expand LOOM / ReferencedOperations / MacroForEach.
    let linked = link_nodes(flat_ops)?;
    let needs_expand = has_expandable_ops(&linked);
    let expanded = if needs_expand {
        let mut references = HashMap::new();
        let mut macros = HashMap::new();
        let mut arrays = HashMap::new();
        collect_definitions(&linked, &mut references, &mut macros, &mut arrays);
        let reserved = scan_reserved_ids(&bytes[ops_start..]);
        let mut state = ExpansionState {
            references,
            macros,
            arrays,
            id_remapper: IdRemapper::expanding(HashMap::new(), reserved),
            options,
            op_budget,
            expanded_nodes: 0,
            saw_moving: false,
        };
        let out = expand_nodes(&linked, &mut state, 0, &HashSet::new(), &HashMap::new())?;
        uses_moving_system_vars |= state.saw_moving;
        out
    } else {
        linked
    };

    // Count top-level linked operations (Header + top-level nodes excluding MacroDefine + ReferencedOperations decls).
    let linked_op_count = expanded
        .iter()
        .filter(|n| !matches!(n.op().payload, RawOp::MacroDefine { .. }))
        .count()
        + ref_ops_decl_count
        + 1;

    // Collect conformance metadata from the expanded tree.
    let mut drawn_component_names = Vec::new();
    collect_drawn_component_names(&expanded, &mut drawn_component_names);
    let mut component_bindings = Vec::new();
    collect_component_bindings(&expanded, &mut component_bindings);

    // Stage 3: Lower expanded tree into RcDocument.
    let mut builder = DocBuilder::new(
        header,
        raw_opcodes,
        linked_op_count,
        drawn_component_names,
        component_bindings,
        operation_count,
        uses_moving_system_vars,
    );
    builder.lower_top_level(&expanded);
    Ok(builder.finish())
}

fn decode_flat_ops(
    r: &mut WireReader<'_>,
    options: DecodeOptions,
    budget: &mut usize,
) -> Result<Vec<WireOp>, WireError> {
    let mut out = Vec::new();
    while !r.is_at_end() {
        if *budget == 0 {
            return Err(r.malformed("operation count limit exceeded"));
        }
        *budget -= 1;
        let op_start = r.offset();
        let op = r.read_u8("opcode")?;
        r.layout_animation_id = None;
        let payload = decode_one_op(op, r, options, op_start)?;
        let op_end = r.offset();
        if matches!(payload, RawOp::Skip) {
            continue;
        }
        let raw_bytes = r.bytes()[op_start..op_end].to_vec();
        out.push(WireOp {
            opcode: op,
            raw_bytes,
            payload,
            layout_animation_id: r.layout_animation_id.take(),
        });
    }
    Ok(out)
}

fn decode_one_op(
    op: u8,
    r: &mut WireReader<'_>,
    options: DecodeOptions,
    op_offset: usize,
) -> Result<RawOp, WireError> {
    match op {
        opcode::CONTAINER_END => Ok(RawOp::ContainerEnd),

        opcode::SKIP => {
            let cond = r.read_i32("skip.cond")?;
            let value = r.read_i32("skip.value")?;
            let skip_len = r.read_count("skip.length", MAX_BLOB_BYTES)?;
            let should_skip = match cond {
                1 => LIBRARY_API_LEVEL < value,
                2 => LIBRARY_API_LEVEL > value,
                3 => LIBRARY_API_LEVEL == value,
                4 => LIBRARY_API_LEVEL != value,
                5 => (PROFILE_BITS & value) != 0,
                6 => (PROFILE_BITS & value) == 0,
                _ => false,
            };
            if should_skip {
                r.skip_raw_bytes("skip.bytes", skip_len)?;
            }
            Ok(RawOp::Skip)
        }

        opcode::THEME => Ok(RawOp::Theme(r.read_i32("theme")?)),

        opcode::ROOT_CONTENT_BEHAVIOR => Ok(RawOp::RootContentBehavior(RcRootContentBehavior {
            scroll: r.read_i32("scroll")?,
            alignment: r.read_i32("alignment")?,
            sizing: r.read_i32("sizing")?,
            mode: r.read_i32("mode")?,
        })),

        opcode::ROOT_CONTENT_DESCRIPTION => {
            Ok(RawOp::RootContentDescription(r.read_id("text_id")?))
        }

        opcode::REM => {
            let _ = r.read_utf8("rem")?;
            Ok(RawOp::NoOp)
        }

        opcode::DEBUG_MESSAGE => Ok(RawOp::DebugMessage {
            text_id: r.read_id("debug.text_id")?,
            value: r.read_float_word("debug.value")?,
            flags: r.read_i32("debug.flags")?,
        }),

        opcode::WAKE_IN => Ok(RawOp::WakeIn(r.read_float_word("wake")?)),

        opcode::HAPTIC_FEEDBACK => Ok(RawOp::HapticFeedback(r.read_i32("haptic_type")?)),

        opcode::ANIMATION_SPEC => {
            let animation_id = r.read_i32("animation_id")?;
            let motion_duration = r.read_float_word("motion_dur")?;
            let motion_easing_type = r.read_i32("motion_ease")?;
            let visibility_duration = r.read_float_word("vis_dur")?;
            let visibility_easing_type = r.read_i32("vis_ease")?;
            let enter_animation = r.read_i32("enter_anim")?;
            let exit_animation = r.read_i32("exit_anim")?;
            let (enter_function_id, exit_function_id) =
                if (enter_animation & 0xff) == 8 || (exit_animation & 0xff) == 8 {
                    (r.read_id("enter_fn")?, r.read_id("exit_fn")?)
                } else {
                    (-1, -1)
                };
            Ok(RawOp::AnimationSpec(RcAnimationSpec {
                animation_id,
                motion_duration,
                motion_easing_type,
                visibility_duration,
                visibility_easing_type,
                enter_animation,
                exit_animation,
                enter_function_id,
                exit_function_id,
            }))
        }

        // ----- Data definitions -----
        opcode::DATA_TEXT => Ok(RawOp::DataText {
            id: r.read_declared_id("text.id")?,
            text: r.read_utf8("text.value")?,
        }),

        opcode::DATA_FLOAT => Ok(RawOp::DataFloat {
            id: r.read_declared_id("float.id")?,
            word: r.read_float_word("float.value")?,
        }),

        opcode::ANIMATED_FLOAT => {
            let id = r.read_declared_id("float_expr.id")?;
            let lengths = r.read_u32("float_expr.lengths")?;
            let expr_len = (lengths & 0xffff) as usize;
            let anim_len = (lengths >> 16) as usize;
            if expr_len > 64 {
                return Err(r.malformed(format!("float expression too long: {expr_len}")));
            }
            let mut words = Vec::with_capacity(expr_len);
            for _ in 0..expr_len {
                words.push(r.read_float_word("float_expr.word")?);
            }
            let animation_words = if anim_len > 0 {
                let mut anim = Vec::with_capacity(anim_len);
                for _ in 0..anim_len {
                    anim.push(r.read_float_word("float_expr.anim")?);
                }
                Some(anim)
            } else {
                None
            };
            Ok(RawOp::AnimatedFloat(RcFloatExpr {
                id,
                words,
                animation_words,
            }))
        }

        opcode::DATA_INT => Ok(RawOp::DataInt {
            id: r.read_declared_id("int.id")?,
            value: r.read_i32("int.value")?,
        }),

        opcode::INTEGER_EXPRESSION => {
            let out_id = r.read_declared_id("int_expr.out_id")?;
            let mask = r.read_i32("int_expr.mask")?;
            let count = r.read_count("int_expr.count", 512)?;
            let mut values = Vec::with_capacity(count);
            for idx in 0..count {
                let raw = r.read_i32("int_expr.val")?;
                let is_op_or_var = idx < 32 && ((mask as u32) & (1u32 << idx)) != 0;
                let v = if is_op_or_var && raw < int_op::OFFSET {
                    let mapped = r.resolve_id(raw);
                    if system_var::is_moving(mapped) {
                        r.mark_moving_system_var();
                    }
                    mapped
                } else {
                    raw
                };
                values.push(v);
            }
            Ok(RawOp::IntExpr(RcIntExpr {
                out_id,
                mask,
                values,
            }))
        }

        opcode::DATA_BOOLEAN => Ok(RawOp::DataBoolean {
            id: r.read_declared_id("bool.id")?,
            value: r.read_bool("bool.val")?,
        }),

        opcode::DATA_LONG => Ok(RawOp::DataLong {
            id: r.read_declared_id("long.id")?,
            value: r.read_remapped_i64("long.val")?,
        }),

        opcode::COLOR_CONSTANT => Ok(RawOp::ColorConstant {
            id: r.read_declared_id("color.id")?,
            argb: r.read_u32("color.argb")?,
        }),

        opcode::COLOR_EXPRESSIONS => {
            let out_id = r.read_declared_id("color_expr.out_id")?;
            let mode_and_alpha = r.read_i32("color_expr.mode_and_alpha")?;
            let mode = (mode_and_alpha & 0xffff) as u32;
            let raw_first = r.read_i32("color_expr.first")?;
            let raw_second = r.read_i32("color_expr.second")?;
            let third_word = r.read_float_word("color_expr.third")?;
            let first = match mode {
                color_expr_mode::ID_COLOR | color_expr_mode::ID_ID => r.resolve_id(raw_first),
                color_expr_mode::HSV | color_expr_mode::ARGB | color_expr_mode::ID_ARGB => {
                    remap_float_bits(raw_first as u32, r) as i32
                }
                _ => raw_first,
            };
            let second = match mode {
                color_expr_mode::COLOR_ID | color_expr_mode::ID_ID => r.resolve_id(raw_second),
                color_expr_mode::HSV | color_expr_mode::ARGB | color_expr_mode::ID_ARGB => {
                    remap_float_bits(raw_second as u32, r) as i32
                }
                _ => raw_second,
            };
            let mode_and_alpha = if mode == color_expr_mode::ID_ARGB {
                let alpha_id = r.resolve_id(((mode_and_alpha as u32) >> 16) as i32);
                ((alpha_id as u32) << 16 | (mode & 0xffff)) as i32
            } else {
                mode_and_alpha
            };
            Ok(RawOp::ColorExpr(RcColorExpr {
                out_id,
                mode_and_alpha,
                first,
                second,
                third: third_word.0 as i32,
            }))
        }

        opcode::COLOR_THEME => {
            let out_id = r.read_declared_id("color_theme.out_id")?;
            let _group_id = r.read_id("color_theme.group_id")?;
            let _light_idx = r.read_i16("color_theme.light_idx")?;
            let _dark_idx = r.read_i16("color_theme.dark_idx")?;
            let light_fallback = r.read_u32("color_theme.light_fallback")?;
            let dark_fallback = r.read_u32("color_theme.dark_fallback")?;
            Ok(RawOp::ColorTheme {
                out_id,
                light_fallback,
                dark_fallback,
            })
        }

        opcode::ATTRIBUTE_COLOR => Ok(RawOp::ColorAttr(RcColorAttr {
            out_id: r.read_declared_id("color_attr.out_id")?,
            color_id: r.read_id("color_attr.color_id")?,
            attr_type: r.read_i16("color_attr.type")? as i32,
        })),

        opcode::NAMED_VARIABLE => Ok(RawOp::NamedVariable(RcNamedVar {
            id: r.read_declared_id("named_var.id")?,
            var_type: r.read_i32("named_var.type")?,
            name: r.read_utf8("named_var.name")?,
        })),

        opcode::ID_LIST => {
            let id = r.read_declared_id("id_list.id")?;
            let count = r.read_count("id_list.count", MAX_COLLECTION_ENTRIES)?;
            let mut ids = Vec::with_capacity(count);
            for _ in 0..count {
                ids.push(r.read_id("id_list.item")?);
            }
            Ok(RawOp::IdList { id, ids })
        }

        opcode::FLOAT_LIST => {
            let id = r.read_declared_id("float_list.id")?;
            let count = r.read_count("float_list.count", MAX_COLLECTION_ENTRIES)?;
            let mut words = Vec::with_capacity(count);
            for _ in 0..count {
                words.push(r.read_float_word("float_list.item")?);
            }
            Ok(RawOp::FloatList { id, words })
        }

        opcode::DYNAMIC_FLOAT_LIST => Ok(RawOp::DynamicFloatList {
            id: r.read_declared_id("dyn_float_list.id")?,
            length: r.read_float_word("dyn_float_list.len")?,
        }),

        opcode::UPDATE_DYNAMIC_FLOAT_LIST => Ok(RawOp::UpdateDynamicFloatList {
            list_id: r.read_id("update_dyn_list.id")?,
            index: r.read_float_word("update_dyn_list.idx")?,
            value: r.read_float_word("update_dyn_list.val")?,
        }),

        opcode::ID_MAP => {
            let id = r.read_declared_id("id_map.id")?;
            let count = r.read_count("id_map.count", MAX_COLLECTION_ENTRIES)?;
            let mut entries = Vec::with_capacity(count);
            for _ in 0..count {
                let name = r.read_utf8("id_map.name")?;
                let value_type = r.read_u8("id_map.type")?;
                let value_id = r.read_id("id_map.val_id")?;
                entries.push(RcIdMapEntry {
                    name,
                    value_type,
                    value_id,
                });
            }
            Ok(RawOp::IdMap(RcIdMap { id, entries }))
        }

        opcode::DATA_MAP_LOOKUP => Ok(RawOp::DataMapLookup {
            out_id: r.read_declared_id("map_lookup.out")?,
            map_id: r.read_id("map_lookup.map")?,
            key_text_id: r.read_id("map_lookup.key")?,
        }),

        opcode::ID_LOOKUP => Ok(RawOp::IdLookup {
            out_id: r.read_declared_id("id_lookup.out")?,
            list_id: r.read_id("id_lookup.list")?,
            index: r.read_float_word("id_lookup.idx")?,
        }),

        opcode::MODIFIER_PROPERTY_BUNDLE => {
            let version = r.read_i32("prop_bundle.version")?;
            if version != 0 {
                return Err(r.malformed(format!(
                    "Unsupported PropertyBundleModifierOperation version: {version}"
                )));
            }
            let bundle_id = r.read_i32("prop_bundle.bundle_id")?;
            let parent_bundle_id = r.read_i32("prop_bundle.parent_bundle_id")?;
            let count = r.read_i32("prop_bundle.count")?;
            if count < 0 || (count as usize) > crate::wire::property_key::MAX_ENTRIES {
                return Err(r.malformed(format!("Invalid PropertyBundle entry count: {count}")));
            }
            let mut properties = Vec::with_capacity(count as usize);
            for _ in 0..count {
                let prop_id = r.read_i32("prop_bundle.prop_id")?;
                let value = r.read_i32("prop_bundle.value")?;
                properties.push((prop_id, value));
            }
            Ok(RawOp::ModifierPropertyBundle {
                _bundle_id: bundle_id,
                _parent_bundle_id: parent_bundle_id,
                properties,
            })
        }

        opcode::PROPERTY_BUNDLE_LOOKUP => {
            let version = r.read_i32("prop_lookup.version")?;
            if version != 0 {
                return Err(r.malformed(format!(
                    "Unsupported PropertyBundleLookupOperation version: {version}"
                )));
            }
            Ok(RawOp::PropertyBundleLookup {
                value_id: r.read_declared_id("prop_lookup.value_id")?,
                component_id: r.read_id("prop_lookup.component_id")?,
                property_id: r.read_i32("prop_lookup.property_id")?,
                default_value: r.read_i32("prop_lookup.default_value")?,
            })
        }

        opcode::DATA_BITMAP => {
            let id = r.read_declared_id("bitmap.id")?;
            let width_and_type = r.read_u32("bitmap.width_and_type")?;
            let height_and_enc = r.read_u32("bitmap.height_and_enc")?;
            let width = width_and_type & 0xffff;
            let pixel_type = (width_and_type >> 16) as u16;
            let height = height_and_enc & 0xffff;
            let encoding = (height_and_enc >> 16) as u16;
            let data = r.read_byte_array("bitmap.data", MAX_BLOB_BYTES)?;
            Ok(RawOp::DataBitmap(RcBitmap {
                id,
                width,
                height,
                pixel_type,
                encoding,
                data,
            }))
        }

        opcode::DATA_FONT => {
            let id = r.read_declared_id("font.id")?;
            let _ty = r.read_i32("font.type")?;
            let data = r.read_byte_array("font.data", MAX_BLOB_BYTES)?;
            Ok(RawOp::DataFont { id, data })
        }

        opcode::DATA_BITMAP_FONT => {
            let font_id = r.read_id("bmfont.id")?;
            let version_and_count = r.read_u32("bmfont.version_and_count")?;
            let version = version_and_count >> 16;
            let count = (version_and_count & 0xffff) as usize;
            if count > MAX_COLLECTION_ENTRIES {
                return Err(r.malformed(format!("bitmap font glyph count {count} too large")));
            }
            let mut glyphs = Vec::with_capacity(count);
            for _ in 0..count {
                let chars = r.read_utf8("bmfont.glyph.chars")?;
                let bitmap_id = r.read_id("bmfont.glyph.bitmap_id")?;
                let margin_left = r.read_i16("bmfont.glyph.ml")?;
                let margin_top = r.read_i16("bmfont.glyph.mt")?;
                let margin_right = r.read_i16("bmfont.glyph.mr")?;
                let margin_bottom = r.read_i16("bmfont.glyph.mb")?;
                let bitmap_width = r.read_i16("bmfont.glyph.bw")?;
                let bitmap_height = r.read_i16("bmfont.glyph.bh")?;
                glyphs.push(RcBitmapFontGlyph {
                    chars,
                    bitmap_id,
                    margin_left,
                    margin_top,
                    margin_right,
                    margin_bottom,
                    bitmap_width,
                    bitmap_height,
                });
            }
            glyphs.sort_by_key(|g| std::cmp::Reverse(g.chars.len()));
            let mut kerning = HashMap::new();
            if version >= 1 {
                let kcount = r.read_u16("bmfont.kerning.count")? as usize;
                if kcount > MAX_COLLECTION_ENTRIES {
                    return Err(
                        r.malformed(format!("bitmap font kerning count {kcount} too large"))
                    );
                }
                for _ in 0..kcount {
                    let pair = r.read_utf8("bmfont.kerning.pair")?;
                    let adj = r.read_i16("bmfont.kerning.adj")?;
                    kerning.insert(pair, adj);
                }
            }
            Ok(RawOp::DataBitmapFont(RcBitmapFont {
                font_id,
                glyphs,
                kerning,
            }))
        }

        opcode::DATA_SOUND => {
            let sound_id = r.read_id("sound.id")?;
            let data = r.read_byte_array("sound.data", MAX_SOUND_BYTES)?;
            Ok(RawOp::DataSound(RcSoundData { sound_id, data }))
        }

        opcode::SOUND_EXPRESSION => {
            let id = r.read_id("sound_expr.id")?;
            let left_volume = r.read_float_word("sound_expr.lv")?;
            let right_volume = r.read_float_word("sound_expr.rv")?;
            let rate = r.read_float_word("sound_expr.rate")?;
            let count = r.read_count("sound_expr.params", 64)?;
            let mut parameters = Vec::with_capacity(count);
            for _ in 0..count {
                parameters.push(r.read_float_word("sound_expr.param")?);
            }
            Ok(RawOp::SoundExpr(RcSoundExpression {
                id,
                left_volume,
                right_volume,
                rate,
                parameters,
            }))
        }

        opcode::PLAY_SOUND => Ok(RawOp::PlaySound(r.read_id("play_sound.id")?)),

        opcode::BINARY_DATA => Ok(RawOp::BinaryData(RcBinaryData {
            id: r.read_declared_id("bin.id")?,
            data_type: r.read_i32("bin.type")?,
            flags: r.read_i32("bin.flags")?,
            data: r.read_byte_array("bin.data", MAX_BLOB_BYTES)?,
        })),

        opcode::DATA_PATH => {
            let id_and_winding = r.read_u32("path.id_and_winding")?;
            let raw_id = (id_and_winding & 0x00ff_ffff) as i32;
            let id = r.declare_id(raw_id);
            let even_odd = ((id_and_winding >> 24) & 0xff) == 1;
            let count = r.read_count("path.count", MAX_COLLECTION_ENTRIES)?;
            let mut words = Vec::with_capacity(count);
            for _ in 0..count {
                words.push(r.read_float_word("path.word")?);
            }
            Ok(RawOp::DataPath(RcPath {
                id,
                even_odd,
                words,
            }))
        }

        opcode::PATH_CREATE => Ok(RawOp::PathCreate {
            id: r.read_declared_id("path_create.id")?,
            sx: r.read_float_word("path_create.sx")?,
            sy: r.read_float_word("path_create.sy")?,
        }),

        opcode::PATH_ADD => {
            let id = r.read_id("path_add.id")?;
            let count = r.read_count("path_add.count", MAX_COLLECTION_ENTRIES)?;
            let mut words = Vec::with_capacity(count);
            for _ in 0..count {
                words.push(r.read_float_word("path_add.word")?);
            }
            Ok(RawOp::PathAppend { id, words })
        }

        opcode::PATH_TWEEN => Ok(RawOp::PathTween {
            out_id: r.read_declared_id("path_tween.out")?,
            p1: r.read_id("path_tween.p1")?,
            p2: r.read_id("path_tween.p2")?,
            tween: r.read_float_word("path_tween.t")?,
        }),

        opcode::PATH_COMBINE => Ok(RawOp::PathCombine {
            out_id: r.read_declared_id("path_combine.out")?,
            p1: r.read_id("path_combine.p1")?,
            p2: r.read_id("path_combine.p2")?,
            op: r.read_u8("path_combine.op")?,
        }),

        opcode::PATH_EXPRESSION => {
            let id = r.read_declared_id("path_expr.id")?;
            let flags = r.read_i32("path_expr.flags")?;
            let min = r.read_float_word("path_expr.min")?;
            let max = r.read_float_word("path_expr.max")?;
            let count = r.read_float_word("path_expr.cnt")?;
            let xc = r.read_count("path_expr.xc", 64)?;
            let mut expr_x = Vec::with_capacity(xc);
            for _ in 0..xc {
                expr_x.push(r.read_float_word("path_expr.x")?);
            }
            let yc = r.read_count("path_expr.yc", 64)?;
            let mut expr_y = Vec::with_capacity(yc);
            for _ in 0..yc {
                expr_y.push(r.read_float_word("path_expr.y")?);
            }
            Ok(RawOp::PathExpr {
                id,
                flags,
                min,
                max,
                count,
                expr_x,
                expr_y,
            })
        }

        opcode::PARTICLE_DEFINE => {
            let id = r.read_id("particle_def.id")?;
            let particle_count = r.read_count("particle_def.count", MAX_PARTICLES)?;
            let var_count = r.read_count("particle_def.vars", MAX_PARTICLE_VARS)?;
            let mut variable_ids = Vec::with_capacity(var_count);
            let mut init_equations = Vec::with_capacity(var_count);
            for _ in 0..var_count {
                variable_ids.push(r.read_id("particle_def.var_id")?);
                let eq_len = r.read_count("particle_def.eq_len", MAX_PARTICLE_EXPR_WORDS)?;
                let mut eq = Vec::with_capacity(eq_len);
                for _ in 0..eq_len {
                    eq.push(r.read_float_word("particle_def.eq")?);
                }
                init_equations.push(eq);
            }
            Ok(RawOp::ParticleDefine(RcParticleDefine {
                id,
                particle_count,
                variable_ids,
                init_equations,
            }))
        }

        opcode::PARTICLE_LOOP => {
            let id = r.read_id("particle_loop.id")?;
            let restart_len = r.read_count("particle_loop.restart_len", MAX_PARTICLE_EXPR_WORDS)?;
            let mut restart_equation = Vec::with_capacity(restart_len);
            for _ in 0..restart_len {
                restart_equation.push(r.read_float_word("particle_loop.restart")?);
            }
            let upd_count = r.read_count("particle_loop.upd_count", MAX_PARTICLE_VARS)?;
            let mut update_equations = Vec::with_capacity(upd_count);
            for _ in 0..upd_count {
                let eq_len = r.read_count("particle_loop.eq_len", MAX_PARTICLE_EXPR_WORDS)?;
                let mut eq = Vec::with_capacity(eq_len);
                for _ in 0..eq_len {
                    eq.push(r.read_float_word("particle_loop.eq")?);
                }
                update_equations.push(eq);
            }
            Ok(RawOp::ParticleLoop(RcParticleLoop {
                id,
                restart_equation,
                update_equations,
            }))
        }

        opcode::PARTICLE_COMPARE => {
            let id = r.read_id("particle_cmp.id")?;
            let flags = r.read_u16("particle_cmp.flags")?;
            let min_index = r.read_float_word("particle_cmp.min")?;
            let max_index = r.read_float_word("particle_cmp.max")?;
            let cond_len = r.read_count("particle_cmp.cond_len", MAX_COMPARE_EXPR_WORDS)?;
            let mut condition = Vec::with_capacity(cond_len);
            for _ in 0..cond_len {
                condition.push(r.read_float_word("particle_cmp.cond")?);
            }
            let first_equations = read_particle_eq_list(r, "particle_cmp.first")?;
            let second_equations = read_particle_eq_list(r, "particle_cmp.second")?;
            Ok(RawOp::ParticleCompare(RcParticleCompare {
                id,
                flags,
                min_index,
                max_index,
                condition,
                first_equations,
                second_equations,
            }))
        }

        opcode::ADD_MESH_2D => {
            let mesh_id = r.read_declared_id("mesh2d.id")?;
            let mesh_type = r.read_i32("mesh2d.type")?;
            let layout = r.read_i32("mesh2d.layout")?;
            let u_count = r.read_i32("mesh2d.u_count")?;
            let v_count = r.read_i32("mesh2d.v_count")?;
            let flags = r.read_i32("mesh2d.flags")?;
            let aux = r.read_i32("mesh2d.aux")?;
            let mut expressions = Vec::new();
            let mut indices = Vec::new();
            let mut vertices = Vec::new();
            let mut uv = Vec::new();
            let mut colors = Vec::new();
            let mut widths = Vec::new();
            let mut width_positions = Vec::new();
            match mesh_type {
                mesh2d::TYPE_EXPRESSION
                | mesh2d::TYPE_PATH_SPLINE_STRIP
                | mesh2d::TYPE_SPLINE_ROUND_STRIP => {
                    if (u_count as i64) * (v_count as i64) > mesh2d::MAX_GRID {
                        return Err(r.malformed("Mesh2D grid exceeds MAX_GRID"));
                    }
                    if mesh_type == mesh2d::TYPE_EXPRESSION {
                        for _ in 0..mesh2d::EXPRESSION_GROUPS {
                            let len =
                                r.read_count("mesh2d.expr.len", mesh2d::MAX_EXPRESSION_SIZE)?;
                            let mut group = Vec::with_capacity(len);
                            for _ in 0..len {
                                group.push(r.read_float_word("mesh2d.expr.word")?);
                            }
                            expressions.push(group);
                        }
                    } else {
                        let wc = r.read_count("mesh2d.widths", mesh2d::MAX_WIDTH_SAMPLES)?;
                        for _ in 0..wc {
                            widths.push(r.read_float_word("mesh2d.width")?);
                        }
                        let pc = r.read_count("mesh2d.width_pos", mesh2d::MAX_WIDTH_SAMPLES)?;
                        for _ in 0..pc {
                            width_positions.push(r.read_float_word("mesh2d.width_pos")?);
                        }
                    }
                }
                _ => {
                    let ic = r.read_count("mesh2d.indices", mesh2d::MAX_INDICES)?;
                    for _ in 0..ic {
                        indices.push(r.read_u16("mesh2d.index")?);
                    }
                    let vc = r.read_count("mesh2d.verts", mesh2d::MAX_VERTICES * 2 + 1)?;
                    let uvc = r.read_count("mesh2d.uv", mesh2d::MAX_VERTICES * 2 + 1)?;
                    let cc = r.read_count("mesh2d.colors", mesh2d::MAX_VERTICES)?;
                    if mesh_type == mesh2d::TYPE_F16_VALUES {
                        for _ in 0..vc {
                            vertices
                                .push(FloatWord::literal(half_to_float(r.read_u16("mesh2d.v16")?)));
                        }
                        for _ in 0..uvc {
                            uv.push(half_to_float(r.read_u16("mesh2d.uv16")?));
                        }
                    } else {
                        for _ in 0..vc {
                            vertices.push(r.read_float_word("mesh2d.v32")?);
                        }
                        for _ in 0..uvc {
                            uv.push(f32::from_bits(r.read_u32("mesh2d.uv32")?));
                        }
                    }
                    for _ in 0..cc {
                        colors.push(r.read_u32("mesh2d.color")?);
                    }
                }
            }
            let antialias_width = if (flags & mesh2d::FLAG_ANTIALIAS) != 0 {
                Some(r.read_float_word("mesh2d.aa_width")?)
            } else {
                None
            };
            Ok(RawOp::AddMesh2D(RcAddMesh2D {
                mesh_id,
                mesh_type,
                layout,
                u_count,
                v_count,
                flags,
                aux,
                expressions,
                indices,
                vertices,
                uv,
                colors,
                widths,
                width_positions,
                antialias_width,
            }))
        }

        opcode::DRAW_MESH_2D => Ok(RawOp::DrawMesh2D {
            mesh_id: r.read_id("draw_mesh2d.id")?,
            blend: r.read_i32("draw_mesh2d.blend")?,
            image_id: r.read_id("draw_mesh2d.image_id")?,
        }),

        opcode::MATRIX_FROM_MESH_2D => Ok(RawOp::MatrixFromMesh2D {
            mesh_id: r.read_id("mat_mesh2d.id")?,
            u: r.read_float_word("mat_mesh2d.u")?,
            v: r.read_float_word("mat_mesh2d.v")?,
            flags: r.read_i32("mat_mesh2d.flags")?,
        }),

        // ----- Text operations -----
        opcode::TEXT_FROM_FLOAT => {
            let out_id = r.read_declared_id("text_from_float.out")?;
            let value = r.read_float_word("text_from_float.value")?;
            let digits = r.read_u32("text_from_float.digits")?;
            let digits_before = (digits >> 16) as i16;
            let digits_after = (digits & 0xffff) as i16;
            let flags = r.read_i32("text_from_float.flags")?;
            Ok(RawOp::TextOp(RcTextOp::FromFloat {
                out_id,
                value,
                digits_before,
                digits_after,
                flags,
            }))
        }

        opcode::TEXT_MERGE => Ok(RawOp::TextOp(RcTextOp::Merge {
            out_id: r.read_declared_id("text_merge.out")?,
            left_id: r.read_id("text_merge.left")?,
            right_id: r.read_id("text_merge.right")?,
        })),

        opcode::TEXT_LOOKUP => Ok(RawOp::TextOp(RcTextOp::Lookup {
            out_id: r.read_declared_id("text_lookup.out")?,
            list_id: r.read_id("text_lookup.list")?,
            index: r.read_float_word("text_lookup.index")?,
        })),

        opcode::TEXT_LOOKUP_INT => Ok(RawOp::TextOp(RcTextOp::LookupInt {
            out_id: r.read_declared_id("text_lookup_int.out")?,
            list_id: r.read_id("text_lookup_int.list")?,
            index_id: r.read_id("text_lookup_int.index")?,
        })),

        opcode::TEXT_TRANSFORM => Ok(RawOp::TextOp(RcTextOp::Transform {
            out_id: r.read_declared_id("text_transform.out")?,
            text_id: r.read_id("text_transform.text")?,
            start: r.read_float_word("text_transform.start")?,
            length: r.read_float_word("text_transform.length")?,
            op: r.read_i32("text_transform.op")?,
        })),

        opcode::TEXT_SUBTEXT => Ok(RawOp::TextOp(RcTextOp::Subtext {
            out_id: r.read_declared_id("text_subtext.out")?,
            text_id: r.read_id("text_subtext.text")?,
            start: r.read_float_word("text_subtext.start")?,
            length: r.read_float_word("text_subtext.length")?,
        })),

        opcode::TEXT_LENGTH => Ok(RawOp::TextOp(RcTextOp::Length {
            out_id: r.read_declared_id("text_length.out")?,
            text_id: r.read_id("text_length.text")?,
        })),

        opcode::TEXT_MEASURE => Ok(RawOp::TextMeasure {
            out_id: r.read_declared_id("text_measure.out")?,
            text_id: r.read_id("text_measure.text")?,
            measure_type: r.read_i32("text_measure.type")?,
        }),

        opcode::BITMAP_TEXT_MEASURE => {
            let (out_id, glyph_spacing) =
                read_flagged_spacing(r, "bm_text_measure.out", 0x7fff_ffff)?;
            let text_id = r.read_id("bm_text_measure.text")?;
            let bitmap_font_id = r.read_id("bm_text_measure.font")?;
            let measure_type = r.read_i32("bm_text_measure.type")?;
            Ok(RawOp::BitmapTextMeasure {
                out_id,
                text_id,
                bitmap_font_id,
                measure_type,
                glyph_spacing,
            })
        }

        opcode::ATTRIBUTE_TEXT => {
            let out_id = r.read_declared_id("attr_text.out")?;
            let text_id = r.read_id("attr_text.text")?;
            let attr_type = r.read_i16("attr_text.type")? as i32;
            let _reserved = r.read_u16("attr_text.reserved")?;
            Ok(RawOp::TextAttr {
                out_id,
                text_id,
                attr_type,
            })
        }

        opcode::ATTRIBUTE_IMAGE => {
            let out_id = r.read_declared_id("attr_img.out")?;
            let image_id = r.read_id("attr_img.img")?;
            let attr_type = r.read_i16("attr_img.type")? as i32;
            let argc = r.read_u16("attr_img.argc")? as usize;
            for _ in 0..argc {
                let _ = r.read_id("attr_img.arg")?;
            }
            Ok(RawOp::ImageAttr {
                out_id,
                image_id,
                attr_type,
            })
        }

        opcode::ATTRIBUTE_TIME => {
            let out_id = r.read_declared_id("attr_time.out")?;
            let time_id = r.read_id("attr_time.time_id")?;
            let attr_type = r.read_i16("attr_time.type")? as i32;
            let argc = r.read_i16("attr_time.argc")?.max(0) as usize;
            let mut arg_ids = Vec::with_capacity(argc);
            for _ in 0..argc {
                arg_ids.push(r.read_id("attr_time.arg")?);
            }
            Ok(RawOp::TimeAttr {
                out_id,
                time_id,
                attr_type,
                arg_ids,
            })
        }

        opcode::COMPONENT_VALUE => Ok(RawOp::ComponentValue(RcComponentValue {
            value_type: r.read_i32("comp_val.type")?,
            component_id: r.read_id("comp_val.comp_id")?,
            value_id: r.read_id("comp_val.val_id")?,
        })),

        opcode::TOUCH_EXPRESSION => {
            let id = r.read_declared_id("touch_expr.id")?;
            let default_value = r.read_float_word("touch_expr.default")?;
            let min = r.read_float_word("touch_expr.min")?;
            let max = r.read_float_word("touch_expr.max")?;
            let velocity_id = r.read_float_word("touch_expr.vel")?;
            let touch_effects = r.read_i32("touch_expr.eff")?;
            let ec = r.read_count("touch_expr.ec", 64)?;
            let mut expression = Vec::with_capacity(ec);
            for _ in 0..ec {
                expression.push(r.read_float_word("touch_expr.e")?);
            }
            let stop_mode_cnt = r.read_u32("touch_expr.stop_cnt")?;
            let stop_mode = (stop_mode_cnt >> 16) as i32;
            let sc = (stop_mode_cnt & 0xffff) as usize;
            let mut stop_spec = Vec::with_capacity(sc);
            for _ in 0..sc {
                stop_spec.push(r.read_float_word("touch_expr.s")?);
            }
            let eas_c = r.read_count("touch_expr.eas_cnt", 512)?;
            let mut easing_spec = Vec::with_capacity(eas_c);
            for _ in 0..eas_c {
                easing_spec.push(r.read_float_word("touch_expr.eas")?);
            }
            Ok(RawOp::TouchExpr(RcTouchExpr {
                id,
                default_value,
                min,
                max,
                velocity_id,
                touch_effects,
                expression,
                stop_mode,
                stop_spec,
                easing_spec,
            }))
        }

        // ----- TextStyle & Layout components -----
        opcode::TEXT_STYLE => Ok(RawOp::TextStyle(read_text_style_properties(r)?)),

        opcode::COMPONENT_START => {
            let _ty = r.read_i32("comp_start.ty")?;
            let _id = r.read_id("comp_start.id")?;
            let _w = r.read_float_word("comp_start.w")?;
            let _h = r.read_float_word("comp_start.h")?;
            Ok(RawOp::ComponentStart)
        }

        opcode::LAYOUT_ROOT => Ok(RawOp::LayoutRoot {
            id: r.read_declared_id("root.id")?,
        }),

        opcode::LAYOUT_CONTENT => Ok(RawOp::LayoutContent {
            id: r.read_declared_id("content.id")?,
        }),

        opcode::LAYOUT_BOX => {
            let id = r.read_declared_id("box.id")?;
            r.layout_animation_id = Some(r.read_id("box.anim")?);
            let h_pos = r.read_i32("box.h_pos")?;
            let v_pos = r.read_i32("box.v_pos")?;
            Ok(RawOp::LayoutBox { id, h_pos, v_pos })
        }

        opcode::LAYOUT_ROW | opcode::LAYOUT_COLLAPSIBLE_ROW => {
            let id = r.read_declared_id("row.id")?;
            r.layout_animation_id = Some(r.read_id("row.anim")?);
            let h_pos = r.read_i32("row.h_pos")?;
            let v_pos = r.read_i32("row.v_pos")?;
            let spaced_by = r.read_float_word("row.spaced_by")?;
            Ok(RawOp::LayoutRow {
                id,
                h_pos,
                v_pos,
                spaced_by,
                collapsible: op == opcode::LAYOUT_COLLAPSIBLE_ROW,
            })
        }

        opcode::LAYOUT_COLUMN | opcode::LAYOUT_COLLAPSIBLE_COLUMN => {
            let id = r.read_declared_id("col.id")?;
            r.layout_animation_id = Some(r.read_id("col.anim")?);
            let h_pos = r.read_i32("col.h_pos")?;
            let v_pos = r.read_i32("col.v_pos")?;
            let spaced_by = r.read_float_word("col.spaced_by")?;
            Ok(RawOp::LayoutColumn {
                id,
                h_pos,
                v_pos,
                spaced_by,
                collapsible: op == opcode::LAYOUT_COLLAPSIBLE_COLUMN,
            })
        }

        opcode::LAYOUT_FLOW => {
            let id = r.read_declared_id("flow.id")?;
            r.layout_animation_id = Some(r.read_id("flow.anim")?);
            let h_pos = r.read_i32("flow.h_pos")?;
            let v_pos = r.read_i32("flow.v_pos")?;
            let spaced_by = r.read_float_word("flow.spaced_by")?;
            let max_items_per_row = r.read_i32("flow.max_items")?;
            let max_lines = r.read_i32("flow.max_lines")?;
            Ok(RawOp::LayoutFlow {
                id,
                h_pos,
                v_pos,
                spaced_by,
                max_items_per_row,
                max_lines,
            })
        }

        opcode::LAYOUT_STATE => {
            let id = r.read_declared_id("state.id")?;
            r.layout_animation_id = Some(r.read_id("state.anim")?);
            let h_pos = r.read_i32("state.h_pos")?;
            let v_pos = r.read_i32("state.v_pos")?;
            let index_id = r.read_id("state.index_id")?;
            Ok(RawOp::LayoutState {
                id,
                h_pos,
                v_pos,
                index_id,
            })
        }

        opcode::LAYOUT_FIT_BOX => {
            let id = r.read_declared_id("fitbox.id")?;
            r.layout_animation_id = Some(r.read_id("fitbox.anim")?);
            let h_pos = r.read_i32("fitbox.h_pos")?;
            let v_pos = r.read_i32("fitbox.v_pos")?;
            Ok(RawOp::LayoutFitBox { id, h_pos, v_pos })
        }

        opcode::LAYOUT_CANVAS => {
            let id = r.read_declared_id("canvas.id")?;
            r.layout_animation_id = Some(r.read_id("canvas.anim")?);
            Ok(RawOp::LayoutCanvas { id })
        }

        opcode::LAYOUT_CANVAS_CONTENT => Ok(RawOp::LayoutCanvasContent {
            id: r.read_declared_id("canvas_content.id")?,
        }),

        opcode::LAYOUT_TEXT => {
            let id = r.read_declared_id("text_layout.id")?;
            r.layout_animation_id = Some(r.read_id("text_layout.anim")?);
            let text_id = r.read_id("text_layout.text_id")?;
            let color_raw = r.read_u32("text_layout.color")?;
            let font_size = r.read_float_word("text_layout.font_size")?;
            let font_style = r.read_i32("text_layout.font_style")?;
            let font_weight = r.read_float_word("text_layout.font_weight")?;
            let font_family_id = r.read_id("text_layout.font_family_id")?;
            let align_and_flags = r.read_u32("text_layout.align_and_flags")?;
            let overflow = r.read_i32("text_layout.overflow")?;
            let max_lines = r.read_i32("text_layout.max_lines")?;
            let is_dynamic_color = (align_and_flags >> 16) & 1 != 0;
            let text_align = (align_and_flags & 0xffff) as i32;
            let props = RcTextProps {
                is_core_text: false,
                text_id,
                color_argb: if is_dynamic_color {
                    0xff00_0000
                } else {
                    color_raw
                },
                color_id: if is_dynamic_color {
                    Some(r.resolve_id(color_raw as i32))
                } else {
                    None
                },
                font_size,
                font_style,
                font_weight,
                font_family_id,
                text_align,
                overflow,
                max_lines: if max_lines <= 0 { i32::MAX } else { max_lines },
                ..Default::default()
            };
            Ok(RawOp::LayoutText { id, props })
        }

        opcode::CORE_TEXT => {
            let text_id = r.read_id("core_text.text_id")?;
            let style = read_text_style_properties(r)?;
            Ok(RawOp::CoreText { text_id, style })
        }

        opcode::LAYOUT_IMAGE => {
            let id = r.read_declared_id("image.id")?;
            r.layout_animation_id = Some(r.read_id("image.anim")?);
            let bitmap_id = r.read_id("image.bitmap_id")?;
            let scale_type = r.read_i32("image.scale_type")?;
            let alpha = r.read_float_word("image.alpha")?;
            Ok(RawOp::LayoutImage {
                id,
                bitmap_id,
                scale_type,
                alpha,
            })
        }

        opcode::LAYOUT_CUSTOM => {
            let id = r.read_declared_id("custom.id")?;
            r.layout_animation_id = Some(r.read_id("custom.anim")?);
            let config_id = r.read_id("custom.config_id")?;
            let prop_count = r.read_count("custom.props", 2000)?;
            for _ in 0..prop_count {
                let _ty = r.read_i16("custom.prop.type")?;
                let _dt = r.read_i16("custom.prop.data_type")?;
                let _val = r.read_u32("custom.prop.val")?;
            }
            Ok(RawOp::LayoutCustom { id, config_id })
        }

        opcode::LAYOUT_RC_DOC => {
            let id = r.read_declared_id("rc_doc.id")?;
            r.layout_animation_id = Some(r.read_id("rc_doc.anim")?);
            let url_id = r.read_id("rc_doc.url_id")?;
            Ok(RawOp::LayoutRcDoc { id, url_id })
        }

        opcode::MAP_RC_DOC_VARIABLES => Ok(RawOp::MapRcDocVariables(RcDocVariableMap {
            doc_id: r.read_id("map_rc_doc.doc_id")?,
            mode: r.read_u8("map_rc_doc.mode")?,
            local_id: r.read_id("map_rc_doc.local_id")?,
            remote_id_or_name: r.read_id("map_rc_doc.remote")?,
        })),

        // ----- Modifiers -----
        opcode::MODIFIER_WIDTH => Ok(RawOp::Modifier(RcModifier::Width {
            dim_type: r.read_i32("width.type")?,
            value: r.read_float_word("width.value")?,
        })),

        opcode::MODIFIER_HEIGHT => Ok(RawOp::Modifier(RcModifier::Height {
            dim_type: r.read_i32("height.type")?,
            value: r.read_float_word("height.value")?,
        })),

        opcode::MODIFIER_WIDTH_IN => Ok(RawOp::Modifier(RcModifier::WidthIn {
            min: r.read_float_word("width_in.min")?,
            max: r.read_float_word("width_in.max")?,
        })),

        opcode::MODIFIER_HEIGHT_IN => Ok(RawOp::Modifier(RcModifier::HeightIn {
            min: r.read_float_word("height_in.min")?,
            max: r.read_float_word("height_in.max")?,
        })),

        opcode::MODIFIER_DIMENSION_CONSTRAINTS => {
            Ok(RawOp::Modifier(RcModifier::DimensionConstraints {
                constraint_type: r.read_u8("dim_constraints.type")?,
                min: r.read_float_word("dim_constraints.min")?,
                max: r.read_float_word("dim_constraints.max")?,
            }))
        }

        opcode::MODIFIER_PADDING => Ok(RawOp::Modifier(RcModifier::Padding {
            left: r.read_float_word("padding.left")?,
            top: r.read_float_word("padding.top")?,
            right: r.read_float_word("padding.right")?,
            bottom: r.read_float_word("padding.bottom")?,
        })),

        opcode::MODIFIER_BACKGROUND => {
            let flags = r.read_i32("bg.flags")?;
            let color_id = r.read_id("bg.color_id")?;
            let _r1 = r.read_i32("bg.r1")?;
            let _r2 = r.read_i32("bg.r2")?;
            let red = r.read_float_word("bg.red")?;
            let green = r.read_float_word("bg.green")?;
            let blue = r.read_float_word("bg.blue")?;
            let alpha = r.read_float_word("bg.alpha")?;
            let shape_type = r.read_i32("bg.shape_type")?;
            Ok(RawOp::Modifier(RcModifier::Background {
                flags,
                color_id,
                red,
                green,
                blue,
                alpha,
                shape_type,
            }))
        }

        opcode::MODIFIER_BORDER => {
            let flags = r.read_i32("border.flags")?;
            let color_id = r.read_id("border.color_id")?;
            let _wire_ver = r.read_i32("border.wire_ver")?;
            let _reserved = r.read_i32("border.reserved")?;
            let width = r.read_float_word("border.width")?;
            let rounded_corner = r.read_float_word("border.rounded_corner")?;
            let red = r.read_float_word("border.red")?;
            let green = r.read_float_word("border.green")?;
            let blue = r.read_float_word("border.blue")?;
            let alpha = r.read_float_word("border.alpha")?;
            let shape_type = r.read_i32("border.shape_type")?;
            Ok(RawOp::Modifier(RcModifier::Border {
                flags,
                color_id,
                width,
                rounded_corner,
                red,
                green,
                blue,
                alpha,
                shape_type,
            }))
        }

        opcode::MODIFIER_CLIP_RECT => Ok(RawOp::Modifier(RcModifier::ClipRect)),

        opcode::MODIFIER_CLIP_PATH => Ok(RawOp::Modifier(RcModifier::ClipPath {
            path_id: r.read_id("clip_path_mod.id")?,
        })),

        opcode::MODIFIER_ROUNDED_CLIP_RECT => Ok(RawOp::Modifier(RcModifier::RoundedClipRect {
            top_start: r.read_float_word("rclip.ts")?,
            top_end: r.read_float_word("rclip.te")?,
            bottom_start: r.read_float_word("rclip.bs")?,
            bottom_end: r.read_float_word("rclip.be")?,
        })),

        opcode::MODIFIER_OFFSET => Ok(RawOp::Modifier(RcModifier::Offset {
            x: r.read_float_word("offset.x")?,
            y: r.read_float_word("offset.y")?,
        })),

        opcode::MODIFIER_ZINDEX => Ok(RawOp::Modifier(RcModifier::ZIndex {
            value: r.read_float_word("zindex.value")?,
        })),

        opcode::MODIFIER_VISIBILITY => Ok(RawOp::Modifier(RcModifier::Visibility {
            visibility_id: r.read_id("visibility.id")?,
        })),

        opcode::MODIFIER_GRAPHICS_LAYER => {
            let count = r.read_count("glayer.count", graphics_layer_attr::COUNT)?;
            let mut alpha = None;
            let mut scale_x = None;
            let mut scale_y = None;
            let mut rotation_z = None;
            let mut translation_x = None;
            let mut translation_y = None;
            let mut shadow_elevation = None;
            let mut shape = None;
            let mut shape_radius = None;
            for _ in 0..count {
                let key = r.read_u32("glayer.key")?;
                let val_type = key >> 10;
                let attr = key & 63;
                match val_type {
                    0 => {
                        let iv = r.read_i32("glayer.int")?;
                        if attr == graphics_layer_attr::SHAPE {
                            shape = Some(iv);
                        }
                    }
                    1 => {
                        let fw = r.read_float_word("glayer.float")?;
                        match attr {
                            graphics_layer_attr::SCALE_X => scale_x = Some(fw),
                            graphics_layer_attr::SCALE_Y => scale_y = Some(fw),
                            graphics_layer_attr::ROTATION_Z => rotation_z = Some(fw),
                            graphics_layer_attr::TRANSLATION_X => translation_x = Some(fw),
                            graphics_layer_attr::TRANSLATION_Y => translation_y = Some(fw),
                            graphics_layer_attr::SHADOW_ELEVATION => shadow_elevation = Some(fw),
                            graphics_layer_attr::ALPHA => alpha = Some(fw),
                            graphics_layer_attr::SHAPE_RADIUS => shape_radius = Some(fw),
                            _ => {}
                        }
                    }
                    _ => {
                        let _ = r.read_u32("glayer.unknown")?;
                    }
                }
            }
            Ok(RawOp::Modifier(RcModifier::GraphicsLayer {
                alpha,
                scale_x,
                scale_y,
                rotation_z,
                translation_x,
                translation_y,
                shadow_elevation,
                shape,
                shape_radius,
            }))
        }

        opcode::MODIFIER_SCROLL => Ok(RawOp::ModifierScroll(RcModifier::Scroll {
            direction: r.read_i32("scroll.dir")?,
            position: r.read_float_word("scroll.pos")?,
            max: r.read_float_word("scroll.max")?,
            notch_max: r.read_float_word("scroll.notch_max")?,
        })),

        opcode::MODIFIER_MARQUEE => Ok(RawOp::Modifier(RcModifier::Marquee {
            iterations: r.read_i32("marquee.iter")?,
            animation_mode: r.read_i32("marquee.mode")?,
            repeat_delay_ms: r.read_float_word("marquee.rdelay")?,
            initial_delay_ms: r.read_float_word("marquee.idelay")?,
            spacing: r.read_float_word("marquee.spacing")?,
            velocity: r.read_float_word("marquee.vel")?,
        })),

        opcode::MODIFIER_RIPPLE => Ok(RawOp::Modifier(RcModifier::Ripple)),

        opcode::MODIFIER_COLLAPSIBLE_PRIORITY => {
            Ok(RawOp::Modifier(RcModifier::CollapsiblePriority {
                orientation: r.read_i32("cprio.orient")?,
                priority: r.read_float_word("cprio.priority")?,
            }))
        }

        opcode::MODIFIER_ALIGN_BY => Ok(RawOp::Modifier(RcModifier::AlignBy {
            line: r.read_float_word("align_by.line")?,
            flags: r.read_i32("align_by.flags")?,
        })),

        opcode::MODIFIER_DRAW_CONTENT => Ok(RawOp::NoOp),

        opcode::ACCESSIBILITY_SEMANTICS => Ok(RawOp::Semantics(RcSemantics {
            content_description_id: r.read_id("sem.desc")?,
            role: r.read_u8("sem.role")? as i8 as i32,
            text_id: r.read_id("sem.text")?,
            state_description_id: r.read_id("sem.state_desc")?,
            mode: r.read_u8("sem.mode")? as i32,
            enabled: r.read_bool("sem.enabled")?,
            clickable: r.read_bool("sem.clickable")?,
        })),

        // ----- Action containers & Actions -----
        opcode::MODIFIER_CLICK => Ok(RawOp::ModifierClick),
        opcode::MODIFIER_MULTI_CLICK => {
            Ok(RawOp::ModifierMultiClick(r.read_i32("multi_click.type")?))
        }
        opcode::MODIFIER_TOUCH_DOWN => Ok(RawOp::ModifierTouchDown),
        opcode::MODIFIER_TOUCH_UP => Ok(RawOp::ModifierTouchUp),
        opcode::MODIFIER_TOUCH_CANCEL => Ok(RawOp::ModifierTouchCancel),
        opcode::RUN_ACTION => Ok(RawOp::RunAction),

        opcode::CLICK_AREA => Ok(RawOp::ClickArea(RcClickArea {
            id: r.read_i32("click_area.id")?,
            content_description_id: r.read_id("click_area.desc")?,
            left: r.read_float_word("click_area.l")?,
            top: r.read_float_word("click_area.t")?,
            right: r.read_float_word("click_area.r")?,
            bottom: r.read_float_word("click_area.b")?,
            metadata_id: r.read_id("click_area.meta")?,
        })),

        opcode::HOST_ACTION => Ok(RawOp::Action(RcAction::HostAction {
            action_id: r.read_i32("host_action.id")?,
        })),

        opcode::HOST_NAMED_ACTION => Ok(RawOp::Action(RcAction::HostNamedAction {
            name_text_id: r.read_id("host_named.name")?,
            value_type: r.read_i32("host_named.type")?,
            value_id: r.read_id("host_named.val")?,
        })),

        opcode::HOST_METADATA_ACTION => Ok(RawOp::Action(RcAction::HostMetadataAction {
            action_id: r.read_i32("host_meta.id")?,
            metadata_text_id: r.read_id("host_meta.meta")?,
        })),

        opcode::VALUE_INTEGER_CHANGE_ACTION => Ok(RawOp::Action(RcAction::ValueIntChange {
            target_id: r.read_id("val_int_chg.target")?,
            value: r.read_i32("val_int_chg.val")?,
        })),

        opcode::VALUE_INTEGER_EXPRESSION_CHANGE_ACTION => {
            let target_id = unpack_long_id(r.read_remapped_i64("val_int_expr_chg.target")?);
            let expr_id = unpack_long_id(r.read_remapped_i64("val_int_expr_chg.expr")?);
            Ok(RawOp::Action(RcAction::ValueIntExprChange {
                target_id,
                expr_id,
            }))
        }

        opcode::VALUE_FLOAT_CHANGE_ACTION => Ok(RawOp::Action(RcAction::ValueFloatChange {
            target_id: r.read_id("val_flt_chg.target")?,
            value: r.read_float_word("val_flt_chg.val")?,
        })),

        opcode::VALUE_FLOAT_EXPRESSION_CHANGE_ACTION => {
            Ok(RawOp::Action(RcAction::ValueFloatExprChange {
                target_id: r.read_id("val_flt_expr_chg.target")?,
                expr_id: r.read_id("val_flt_expr_chg.expr")?,
            }))
        }

        opcode::VALUE_STRING_CHANGE_ACTION => Ok(RawOp::Action(RcAction::ValueStringChange {
            target_id: r.read_id("val_str_chg.target")?,
            value_id: r.read_id("val_str_chg.val")?,
        })),

        // ----- Structural / control flow containers -----
        opcode::CANVAS_OPERATIONS => Ok(RawOp::CanvasOperations),

        opcode::CONDITIONAL_OPERATIONS => Ok(RawOp::Conditional {
            cond_type: r.read_u8("cond.type")?,
            left: r.read_float_word("cond.left")?,
            right: r.read_float_word("cond.right")?,
        }),

        opcode::LOOP_START => Ok(RawOp::Loop {
            index_id: r.read_id("loop.idx")?,
            from: r.read_float_word("loop.from")?,
            step: r.read_float_word("loop.step")?,
            until: r.read_float_word("loop.until")?,
        }),

        opcode::LAYOUT_COMPUTE => Ok(RawOp::LayoutCompute {
            compute_type: r.read_i32("layout_compute.type")?,
            bounds_id: r.read_id("layout_compute.bounds")?,
            animate_changes: r.read_bool("layout_compute.anim")?,
        }),

        opcode::IMPULSE_START => Ok(RawOp::ImpulseStart {
            duration: r.read_float_word("impulse.dur")?,
            start_at: r.read_float_word("impulse.start")?,
        }),

        opcode::IMPULSE_PROCESS => Ok(RawOp::ImpulseProcess),

        opcode::FUNCTION_DEFINE => {
            let id = r.read_id("fn_def.id")?;
            let argc = r.read_count("fn_def.argc", 64)?;
            let mut arg_ids = Vec::with_capacity(argc);
            for _ in 0..argc {
                arg_ids.push(r.read_id("fn_def.arg")?);
            }
            Ok(RawOp::FunctionDefine { id, arg_ids })
        }

        opcode::FUNCTION_CALL => {
            let id = r.read_id("fn_call.id")?;
            let argc = r.read_count("fn_call.argc", 128)?;
            let mut args = Vec::with_capacity(argc);
            for _ in 0..argc {
                args.push(r.read_float_word("fn_call.arg")?);
            }
            Ok(RawOp::FunctionCall { id, args })
        }

        // ----- LOOM -----
        opcode::REFERENCED_OPERATIONS => Ok(RawOp::ReferencedOperations {
            id: r.read_declared_id("ref_ops.id")?,
        }),

        opcode::INCLUDE_REFERENCED_OPERATIONS => Ok(RawOp::IncludeReferencedOperations {
            id: r.read_id("inc_ref_ops.id")?,
        }),

        opcode::MACRO_DEFINE => {
            let id = r.read_id("macro_def.id")?;
            let pc = r.read_count("macro_def.params", MAX_COLLECTION_ENTRIES)?;
            let mut param_ids = Vec::with_capacity(pc);
            for _ in 0..pc {
                param_ids.push(r.read_id("macro_def.param")?);
            }
            let body = r.read_byte_array("macro_def.body", MAX_BLOB_BYTES)?;
            Ok(RawOp::MacroDefine {
                id,
                param_ids,
                body,
            })
        }

        opcode::MACRO_CALL => {
            let id = r.read_id("macro_call.id")?;
            let ac = r.read_count("macro_call.args", MAX_COLLECTION_ENTRIES)?;
            let mut arg_ids = Vec::with_capacity(ac);
            for _ in 0..ac {
                arg_ids.push(r.read_id("macro_call.arg")?);
            }
            Ok(RawOp::MacroCall { id, arg_ids })
        }

        opcode::MACRO_FOR_EACH => Ok(RawOp::MacroForEach {
            collection_id: r.read_id("macro_fe.col")?,
            local_item_id: r.read_id("macro_fe.item")?,
        }),

        opcode::MACRO_ARGUMENT => Ok(RawOp::MacroArgument {
            param_index: r.read_id("macro_arg.idx")?,
        }),

        opcode::MACRO_BLOCK => Ok(RawOp::MacroBlock {
            param_index: r.read_id("macro_block.idx")?,
        }),

        // ----- Paint & Canvas drawing -----
        opcode::PAINT_VALUES => {
            let count = r.read_count("paint.count", 4096)?;
            let mut words = Vec::with_capacity(count);
            for _ in 0..count {
                words.push(r.read_i32("paint.word")?);
            }
            remap_paint_bundle_words(&mut words, r);
            Ok(RawOp::PaintValues(words))
        }

        opcode::MATRIX_SAVE => Ok(RawOp::MatrixSave),
        opcode::MATRIX_RESTORE => Ok(RawOp::MatrixRestore),
        opcode::MATRIX_TRANSLATE => Ok(RawOp::MatrixTranslate {
            dx: r.read_float_word("m_trans.dx")?,
            dy: r.read_float_word("m_trans.dy")?,
        }),
        opcode::MATRIX_SCALE => Ok(RawOp::MatrixScale {
            sx: r.read_float_word("m_scale.sx")?,
            sy: r.read_float_word("m_scale.sy")?,
            px: r.read_float_word("m_scale.px")?,
            py: r.read_float_word("m_scale.py")?,
        }),
        opcode::MATRIX_ROTATE => Ok(RawOp::MatrixRotate {
            angle: r.read_float_word("m_rot.angle")?,
            px: r.read_float_word("m_rot.px")?,
            py: r.read_float_word("m_rot.py")?,
        }),
        opcode::MATRIX_SKEW => Ok(RawOp::MatrixSkew {
            kx: r.read_float_word("m_skew.kx")?,
            ky: r.read_float_word("m_skew.ky")?,
        }),

        opcode::CLIP_RECT => Ok(RawOp::ClipRect {
            left: r.read_float_word("clip_rect.l")?,
            top: r.read_float_word("clip_rect.t")?,
            right: r.read_float_word("clip_rect.r")?,
            bottom: r.read_float_word("clip_rect.b")?,
        }),

        opcode::CLIP_PATH => {
            let raw = r.read_i32("clip_path.id")?;
            let path_id = r.resolve_id(raw & 0x000f_ffff);
            let region_op = raw >> 24;
            Ok(RawOp::ClipPath { path_id, region_op })
        }

        opcode::DRAW_RECT => Ok(RawOp::DrawRect {
            left: r.read_float_word("rect.l")?,
            top: r.read_float_word("rect.t")?,
            right: r.read_float_word("rect.r")?,
            bottom: r.read_float_word("rect.b")?,
        }),

        opcode::DRAW_ROUND_RECT => Ok(RawOp::DrawRoundRect {
            left: r.read_float_word("rrect.l")?,
            top: r.read_float_word("rrect.t")?,
            right: r.read_float_word("rrect.r")?,
            bottom: r.read_float_word("rrect.b")?,
            rx: r.read_float_word("rrect.rx")?,
            ry: r.read_float_word("rrect.ry")?,
        }),

        opcode::DRAW_CIRCLE => Ok(RawOp::DrawCircle {
            cx: r.read_float_word("circle.cx")?,
            cy: r.read_float_word("circle.cy")?,
            radius: r.read_float_word("circle.r")?,
        }),

        opcode::DRAW_OVAL => Ok(RawOp::DrawOval {
            left: r.read_float_word("oval.l")?,
            top: r.read_float_word("oval.t")?,
            right: r.read_float_word("oval.r")?,
            bottom: r.read_float_word("oval.b")?,
        }),

        opcode::DRAW_LINE => Ok(RawOp::DrawLine {
            x1: r.read_float_word("line.x1")?,
            y1: r.read_float_word("line.y1")?,
            x2: r.read_float_word("line.x2")?,
            y2: r.read_float_word("line.y2")?,
        }),

        opcode::DRAW_ARC => Ok(RawOp::DrawArc {
            left: r.read_float_word("arc.l")?,
            top: r.read_float_word("arc.t")?,
            right: r.read_float_word("arc.r")?,
            bottom: r.read_float_word("arc.b")?,
            start_angle: r.read_float_word("arc.start")?,
            sweep_angle: r.read_float_word("arc.sweep")?,
        }),

        opcode::DRAW_SECTOR => Ok(RawOp::DrawSector {
            left: r.read_float_word("sector.l")?,
            top: r.read_float_word("sector.t")?,
            right: r.read_float_word("sector.r")?,
            bottom: r.read_float_word("sector.b")?,
            start_angle: r.read_float_word("sector.start")?,
            sweep_angle: r.read_float_word("sector.sweep")?,
        }),

        opcode::DRAW_PATH => Ok(RawOp::DrawPath {
            path_id: r.read_id("draw_path.id")?,
        }),

        opcode::DRAW_TWEEN_PATH => Ok(RawOp::DrawTweenPath {
            path1_id: r.read_id("draw_tween.p1")?,
            path2_id: r.read_id("draw_tween.p2")?,
            tween: r.read_float_word("draw_tween.t")?,
            start: r.read_float_word("draw_tween.start")?,
            stop: r.read_float_word("draw_tween.stop")?,
        }),

        opcode::DRAW_TEXT_RUN => {
            let text_id = r.read_id("draw_text.id")?;
            let start = r.read_i32("draw_text.start")?;
            let end = r.read_i32("draw_text.end")?;
            let _ctx_start = r.read_i32("draw_text.ctx_start")?;
            let _ctx_end = r.read_i32("draw_text.ctx_end")?;
            let x = r.read_float_word("draw_text.x")?;
            let y = r.read_float_word("draw_text.y")?;
            let rtl = r.read_bool("draw_text.rtl")?;
            Ok(RawOp::DrawText {
                text_id,
                start,
                end,
                x,
                y,
                rtl,
            })
        }

        opcode::DRAW_TEXT_ANCHOR => Ok(RawOp::DrawTextAnchored {
            text_id: r.read_id("draw_text_anc.id")?,
            x: r.read_float_word("draw_text_anc.x")?,
            y: r.read_float_word("draw_text_anc.y")?,
            pan_x: r.read_float_word("draw_text_anc.pan_x")?,
            pan_y: r.read_float_word("draw_text_anc.pan_y")?,
            flags: r.read_i32("draw_text_anc.flags")?,
        }),

        opcode::DRAW_TEXT_ON_PATH => {
            let text_id = r.read_id("dtop.text")?;
            let path_id = r.read_id("dtop.path")?;
            let v_offset = r.read_float_word("dtop.vo")?;
            let h_offset = r.read_float_word("dtop.ho")?;
            Ok(RawOp::DrawTextOnPath {
                text_id,
                path_id,
                h_offset,
                v_offset,
            })
        }

        opcode::DRAW_TEXT_ON_CIRCLE => Ok(RawOp::DrawTextOnCircle {
            text_id: r.read_id("dtoc.text")?,
            cx: r.read_float_word("dtoc.cx")?,
            cy: r.read_float_word("dtoc.cy")?,
            radius: r.read_float_word("dtoc.rad")?,
            start_angle: r.read_float_word("dtoc.sa")?,
            warp_radius_offset: r.read_float_word("dtoc.wo")?,
            alignment: r.read_u8("dtoc.align")?,
            placement: r.read_u8("dtoc.place")?,
        }),

        opcode::DRAW_BITMAP_FONT_TEXT_RUN => {
            let (text_id, glyph_spacing) = read_flagged_spacing(r, "dbft.text", 0x7fff_ffff)?;
            Ok(RawOp::DrawBitmapFontText {
                text_id,
                bitmap_font_id: r.read_id("dbft.font")?,
                start: r.read_i32("dbft.start")?,
                end: r.read_i32("dbft.end")?,
                x: r.read_float_word("dbft.x")?,
                y: r.read_float_word("dbft.y")?,
                glyph_spacing,
            })
        }

        opcode::DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH => {
            let (text_id, glyph_spacing) = read_flagged_spacing(r, "dbftop.text", 0x7fff_ffff)?;
            Ok(RawOp::DrawBitmapFontTextOnPath {
                text_id,
                bitmap_font_id: r.read_id("dbftop.font")?,
                path_id: r.read_id("dbftop.path")?,
                start: r.read_i32("dbftop.start")?,
                end: r.read_i32("dbftop.end")?,
                y_adj: r.read_float_word("dbftop.y_adj")?,
                glyph_spacing,
            })
        }

        opcode::DRAW_BITMAP_TEXT_ANCHORED => {
            let (text_id, glyph_spacing) = read_flagged_spacing(r, "dbta.text", 0xffff)?;
            Ok(RawOp::DrawBitmapTextAnchored {
                text_id,
                bitmap_font_id: r.read_id("dbta.font")?,
                start: r.read_float_word("dbta.start")?,
                end: r.read_float_word("dbta.end")?,
                x: r.read_float_word("dbta.x")?,
                y: r.read_float_word("dbta.y")?,
                pan_x: r.read_float_word("dbta.pan_x")?,
                pan_y: r.read_float_word("dbta.pan_y")?,
                glyph_spacing,
            })
        }

        opcode::DRAW_BITMAP => {
            let image_id = r.read_id("draw_bm.id")?;
            let left = r.read_float_word("draw_bm.l")?;
            let top = r.read_float_word("draw_bm.t")?;
            let right = r.read_float_word("draw_bm.r")?;
            let bottom = r.read_float_word("draw_bm.b")?;
            let _cd = r.read_id("draw_bm.cd")?;
            Ok(RawOp::DrawBitmap {
                image_id,
                left,
                top,
                right,
                bottom,
            })
        }

        opcode::DRAW_BITMAP_INT => {
            let image_id = r.read_id("draw_bmi.id")?;
            let sl = r.read_i32("draw_bmi.sl")? as f32;
            let st = r.read_i32("draw_bmi.st")? as f32;
            let sr = r.read_i32("draw_bmi.sr")? as f32;
            let sb = r.read_i32("draw_bmi.sb")? as f32;
            let dl = r.read_i32("draw_bmi.dl")? as f32;
            let dt = r.read_i32("draw_bmi.dt")? as f32;
            let dr = r.read_i32("draw_bmi.dr")? as f32;
            let db = r.read_i32("draw_bmi.db")? as f32;
            let _cd = r.read_id("draw_bmi.cd")?;
            Ok(RawOp::DrawBitmapScaled {
                image_id,
                src_left: FloatWord::literal(sl),
                src_top: FloatWord::literal(st),
                src_right: FloatWord::literal(sr),
                src_bottom: FloatWord::literal(sb),
                dst_left: FloatWord::literal(dl),
                dst_top: FloatWord::literal(dt),
                dst_right: FloatWord::literal(dr),
                dst_bottom: FloatWord::literal(db),
                scale_type: bitmap_scale::FILL_BOUNDS,
                scale_factor: FloatWord::literal(1.0),
            })
        }

        opcode::DRAW_BITMAP_SCALED => {
            let image_id = r.read_id("draw_bms.id")?;
            let src_left = r.read_float_word("draw_bms.sl")?;
            let src_top = r.read_float_word("draw_bms.st")?;
            let src_right = r.read_float_word("draw_bms.sr")?;
            let src_bottom = r.read_float_word("draw_bms.sb")?;
            let dst_left = r.read_float_word("draw_bms.dl")?;
            let dst_top = r.read_float_word("draw_bms.dt")?;
            let dst_right = r.read_float_word("draw_bms.dr")?;
            let dst_bottom = r.read_float_word("draw_bms.db")?;
            let scale_type = r.read_i32("draw_bms.scale_type")?;
            let scale_factor = r.read_float_word("draw_bms.scale_factor")?;
            let _cd = r.read_id("draw_bms.cd")?;
            Ok(RawOp::DrawBitmapScaled {
                image_id,
                src_left,
                src_top,
                src_right,
                src_bottom,
                dst_left,
                dst_top,
                dst_right,
                dst_bottom,
                scale_type,
                scale_factor,
            })
        }

        opcode::DRAW_CONTENT => Ok(RawOp::DrawContent),

        opcode::DRAW_TO_BITMAP => Ok(RawOp::DrawToBitmap {
            bitmap_id: r.read_id("draw_to_bm.id")?,
            mode: r.read_i32("draw_to_bm.mode")?,
            color: r.read_u32("draw_to_bm.color")?,
        }),

        opcode::DATA_SHADER => {
            let shader_id = r.read_declared_id("shader.id")?;
            let text_id = r.read_id("shader.tid")?;
            let sizes = r.read_u32("shader.sizes")?;
            let fc = (sizes & 0xff) as usize;
            let ic = ((sizes >> 8) & 0xff) as usize;
            let bc = ((sizes >> 16) & 0xff) as usize;
            let mut float_uniforms = Vec::with_capacity(fc);
            for _ in 0..fc {
                let name = r.read_utf8("shader.fu.name")?;
                let n = r.read_count("shader.fu.n", 1024)?;
                let mut vals = Vec::with_capacity(n);
                for _ in 0..n {
                    vals.push(r.read_float_word("shader.fu.v")?);
                }
                float_uniforms.push((name, vals));
            }
            let mut int_uniforms = Vec::with_capacity(ic);
            for _ in 0..ic {
                let name = r.read_utf8("shader.iu.name")?;
                let n = r.read_count("shader.iu.n", 1024)?;
                let mut vals = Vec::with_capacity(n);
                for _ in 0..n {
                    vals.push(r.read_i32("shader.iu.v")?);
                }
                int_uniforms.push((name, vals));
            }
            let mut bitmap_uniforms = Vec::with_capacity(bc);
            for _ in 0..bc {
                let name = r.read_utf8("shader.bu.name")?;
                let id = r.read_id("shader.bu.id")?;
                bitmap_uniforms.push((name, id));
            }
            Ok(RawOp::DataShader(RcShaderData {
                shader_id,
                text_id,
                float_uniforms,
                int_uniforms,
                bitmap_uniforms,
            }))
        }

        opcode::MATRIX_CONSTANT => {
            let id = r.read_declared_id("mconst.id")?;
            let matrix_type = r.read_i32("mconst.ty")?;
            let n = r.read_count("mconst.n", 16)?;
            let mut values = Vec::with_capacity(n);
            for _ in 0..n {
                values.push(r.read_float_word("mconst.v")?);
            }
            Ok(RawOp::MatrixConstant(RcMatrixConstant {
                id,
                matrix_type,
                values,
            }))
        }

        opcode::MATRIX_EXPRESSION => {
            let id = r.read_declared_id("mexpr.id")?;
            let matrix_type = r.read_i32("mexpr.ty")?;
            let n = r.read_count("mexpr.n", 64)?;
            let mut words = Vec::with_capacity(n);
            for _ in 0..n {
                words.push(r.read_float_word("mexpr.v")?);
            }
            Ok(RawOp::MatrixExpr {
                id,
                matrix_type,
                words,
            })
        }

        opcode::MATRIX_VECTOR_MATH => {
            let math_type = r.read_u16("mvm.ty")?;
            let matrix_id = r.read_id("mvm.mid")?;
            let oc = r.read_count("mvm.oc", 8)?;
            let mut outputs = Vec::with_capacity(oc);
            for _ in 0..oc {
                outputs.push(r.read_declared_id("mvm.o")?);
            }
            let ic = r.read_count("mvm.ic", 8)?;
            let mut inputs = Vec::with_capacity(ic);
            for _ in 0..ic {
                inputs.push(r.read_float_word("mvm.i")?);
            }
            Ok(RawOp::MatrixVectorMath {
                math_type,
                matrix_id,
                outputs,
                inputs,
            })
        }

        opcode::MATRIX_FROM_PATH => Ok(RawOp::MatrixFromPath {
            path_id: r.read_id("mfp.pid")?,
            fraction: r.read_float_word("mfp.pct")?,
            v_offset: r.read_float_word("mfp.vo")?,
            flags: r.read_i32("mfp.flags")?,
        }),

        opcode3d::DEFINE_MESH_3D
        | opcode3d::SET_CAMERA_3D
        | opcode3d::MATRIX_3D_OP
        | opcode3d::DRAW_MESH_3D
        | opcode3d::PAINT_3D_STATE
        | opcode3d::SET_LIGHTS_3D
        | opcode3d::VECTOR_EXPRESSION
        | opcode3d::MESH_EXPRESSION_3D
        | opcode3d::SET_TEXTURE_3D
        | opcode3d::MESH_PRIMITIVE_3D => {
            if !options.enable_3d {
                return Err(WireError::Unsupported {
                    opcode: op,
                    name: opcode::name(op),
                    offset: op_offset,
                    reason: "draft 3D extension is disabled (DecodeOptions::enable_3d = false)"
                        .into(),
                });
            }
            Ok(RawOp::ThreeD(decode_3d_command(op, r)?))
        }

        other => Err(WireError::Unsupported {
            opcode: other,
            name: opcode::name(other),
            offset: op_offset,
            reason: format!("no wire decoder for opcode {other}"),
        }),
    }
}

fn read_flagged_spacing(
    r: &mut WireReader<'_>,
    field: &str,
    id_mask: i32,
) -> Result<(i32, FloatWord), WireError> {
    let flagged = r.read_i32(field)?;
    if flagged < 0 {
        let id = r.resolve_id(flagged & id_mask);
        let spacing = r.read_float_word("glyph_spacing")?;
        Ok((id, spacing))
    } else {
        Ok((r.resolve_id(flagged), FloatWord::literal(0.0)))
    }
}

fn read_particle_eq_list(
    r: &mut WireReader<'_>,
    field: &str,
) -> Result<Vec<Vec<FloatWord>>, WireError> {
    let count = r.read_count(field, MAX_PARTICLE_VARS)?;
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        let len = r.read_count(field, MAX_COMPARE_EXPR_WORDS)?;
        let mut eq = Vec::with_capacity(len);
        for _ in 0..len {
            eq.push(r.read_float_word(field)?);
        }
        out.push(eq);
    }
    Ok(out)
}

fn remap_float_bits(bits: u32, r: &mut WireReader<'_>) -> u32 {
    let word = FloatWord(bits);
    if let Some(ref_id) = word.reference_id() {
        let mapped = r.resolve_id(ref_id);
        if system_var::is_moving(mapped) {
            r.mark_moving_system_var();
        }
        (bits & 0xffc0_0000) | ((mapped as u32) & FloatWord::REFERENCE_MASK)
    } else {
        bits
    }
}

fn remap_paint_bundle_words(words: &mut [i32], r: &mut WireReader<'_>) {
    let mut i = 0;
    while i < words.len() {
        let cmd = words[i] as u32;
        i += 1;
        let ty = cmd & 0xffff;
        let hi = cmd >> 16;
        if ty == paint_cmd::GRADIENT {
            if i >= words.len() {
                break;
            }
            let meta = words[i] as u32;
            let color_count = (meta & 0xff) as usize;
            let color_register = (meta >> 16) & 0xffff;
            if i + 1 + color_count >= words.len() {
                break;
            }
            for c_idx in 0..color_count {
                if ((color_register >> c_idx) & 1) != 0 {
                    words[i + 1 + c_idx] = r.resolve_id(words[i + 1 + c_idx]);
                }
            }
            let stop_count = words[i + 1 + color_count].max(0) as usize;
            let coord_count = match hi {
                0 => 4,
                1 => 3,
                _ => 2,
            };
            let has_tile = hi == 0 || hi == 1;
            let arg_count = 1 + color_count + 1 + stop_count + coord_count + usize::from(has_tile);
            if i + arg_count > words.len() {
                break;
            }
            let stop_start = i + 2 + color_count;
            for w in &mut words[stop_start..stop_start + stop_count + coord_count] {
                *w = remap_float_bits(*w as u32, r) as i32;
            }
            i += arg_count;
            continue;
        }
        let arg_count = match ty {
            paint_cmd::TEXT_SIZE
            | paint_cmd::COLOR
            | paint_cmd::STROKE_WIDTH
            | paint_cmd::SHADER
            | paint_cmd::ALPHA
            | paint_cmd::COLOR_FILTER
            | paint_cmd::TYPEFACE
            | paint_cmd::COLOR_ID
            | paint_cmd::COLOR_FILTER_ID
            | paint_cmd::SHADER_MATRIX
            | paint_cmd::STROKE_MITER
            | paint_cmd::FALLBACK_TYPEFACE => 1,
            paint_cmd::TEXTURE => 3,
            paint_cmd::STROKE_CAP
            | paint_cmd::STYLE
            | paint_cmd::IMAGE_FILTER_QUALITY
            | paint_cmd::ANTI_ALIAS
            | paint_cmd::STROKE_JOIN
            | paint_cmd::FILTER_BITMAP
            | paint_cmd::BLEND_MODE
            | paint_cmd::CLEAR_COLOR_FILTER => 0,
            paint_cmd::FONT_AXIS => (hi as usize) * 2,
            paint_cmd::PATH_EFFECT => hi as usize,
            _ => break,
        };
        if i + arg_count > words.len() {
            break;
        }
        match ty {
            paint_cmd::TEXT_SIZE
            | paint_cmd::STROKE_WIDTH
            | paint_cmd::STROKE_MITER
            | paint_cmd::ALPHA => {
                words[i] = remap_float_bits(words[i] as u32, r) as i32;
            }
            paint_cmd::COLOR_ID | paint_cmd::SHADER | paint_cmd::COLOR_FILTER_ID => {
                words[i] = r.resolve_id(words[i]);
            }
            _ => {}
        }
        i += arg_count;
    }
}

// ---------------------------------------------------------------------------
// Stage 2: Container linking + LOOM expansion (matches RcDocumentLinker.kt)
// ---------------------------------------------------------------------------

fn drop_macro_body_terminators(ops: Vec<WireOp>) -> Vec<WireOp> {
    let terminated: Vec<usize> = ops
        .iter()
        .enumerate()
        .filter_map(|(i, op)| {
            if let RawOp::MacroDefine { body, .. } = &op.payload
                && !body.is_empty()
                && ops
                    .get(i + 1)
                    .is_some_and(|next| next.opcode == opcode::CONTAINER_END)
            {
                Some(i)
            } else {
                None
            }
        })
        .collect();
    if terminated.is_empty() {
        return ops;
    }
    let starts = ops
        .iter()
        .filter(|op| {
            opcode::is_container_start(op.opcode)
                || matches!(&op.payload, RawOp::MacroDefine { body, .. } if body.is_empty())
        })
        .count();
    let ends = ops
        .iter()
        .filter(|op| op.opcode == opcode::CONTAINER_END)
        .count();
    if ends.saturating_sub(starts) != terminated.len() {
        return ops;
    }
    let dropped: HashSet<usize> = terminated.into_iter().map(|i| i + 1).collect();
    ops.into_iter()
        .enumerate()
        .filter_map(|(i, op)| if dropped.contains(&i) { None } else { Some(op) })
        .collect()
}

fn fold_macro_bodies(raw_ops: Vec<WireOp>) -> Result<Vec<WireOp>, WireError> {
    let ops = drop_macro_body_terminators(raw_ops);
    let has_empty = ops
        .iter()
        .any(|o| matches!(&o.payload, RawOp::MacroDefine { body, .. } if body.is_empty()));
    if !has_empty {
        return Ok(ops);
    }
    let mut out = Vec::with_capacity(ops.len());
    let mut i = 0;
    while i < ops.len() {
        if let RawOp::MacroDefine {
            id,
            param_ids,
            body,
        } = &ops[i].payload
            && body.is_empty()
        {
            let mut folded_bytes = Vec::new();
            let mut depth = 0usize;
            let mut cursor = i + 1;
            let mut closed = false;
            while cursor < ops.len() {
                let candidate = &ops[cursor];
                if candidate.opcode == opcode::CONTAINER_END {
                    if depth == 0 {
                        closed = true;
                        break;
                    }
                    depth -= 1;
                } else if opcode::is_container_start(candidate.opcode) {
                    depth += 1;
                }
                folded_bytes.extend_from_slice(&candidate.raw_bytes);
                cursor += 1;
            }
            if !closed {
                return Err(WireError::Malformed {
                    offset: 0,
                    reason: "unclosed MacroDefine container at end of document".into(),
                });
            }
            out.push(WireOp {
                opcode: ops[i].opcode,
                layout_animation_id: None,
                raw_bytes: ops[i].raw_bytes.clone(),
                payload: RawOp::MacroDefine {
                    id: *id,
                    param_ids: param_ids.clone(),
                    body: folded_bytes,
                },
            });
            i = cursor + 1;
            continue;
        }
        out.push(ops[i].clone());
        i += 1;
    }
    Ok(out)
}

fn link_nodes(raw_ops: Vec<WireOp>) -> Result<Vec<LinkedNode>, WireError> {
    let ops = fold_macro_bodies(raw_ops)?;
    let mut stack: Vec<(WireOp, Vec<LinkedNode>)> = Vec::new();
    let mut root: Vec<LinkedNode> = Vec::new();

    for op in ops {
        if opcode::is_container_start(op.opcode) {
            if stack.len() >= MAX_NESTING_DEPTH {
                return Err(WireError::Malformed {
                    offset: 0,
                    reason: format!("container nesting exceeds {MAX_NESTING_DEPTH}"),
                });
            }
            stack.push((op, Vec::new()));
        } else if op.opcode == opcode::CONTAINER_END {
            if let Some((container_op, children)) = stack.pop() {
                let node = LinkedNode::Container {
                    op: container_op,
                    children,
                };
                if let Some((_, parent_children)) = stack.last_mut() {
                    parent_children.push(node);
                } else {
                    root.push(node);
                }
            }
        } else {
            let node = LinkedNode::Op(op);
            if let Some((_, parent_children)) = stack.last_mut() {
                parent_children.push(node);
            } else {
                root.push(node);
            }
        }
    }

    // Gracefully drain any unclosed containers (matches previous prototype behavior on truncated fixtures).
    while let Some((container_op, children)) = stack.pop() {
        let node = LinkedNode::Container {
            op: container_op,
            children,
        };
        if let Some((_, parent_children)) = stack.last_mut() {
            parent_children.push(node);
        } else {
            root.push(node);
        }
    }
    Ok(root)
}

fn has_expandable_ops(nodes: &[LinkedNode]) -> bool {
    for node in nodes {
        match node.op().opcode {
            opcode::REFERENCED_OPERATIONS
            | opcode::INCLUDE_REFERENCED_OPERATIONS
            | opcode::MACRO_DEFINE
            | opcode::MACRO_CALL
            | opcode::MACRO_FOR_EACH
            | opcode::MACRO_ARGUMENT
            | opcode::MACRO_BLOCK
            | opcode::COMPONENT_START => return true,
            _ => {}
        }
        if let LinkedNode::Container { children, .. } = node
            && has_expandable_ops(children)
        {
            return true;
        }
    }
    false
}

#[derive(Debug, Clone)]
struct MacroDef {
    param_ids: Vec<i32>,
    body: Vec<u8>,
}

struct ExpansionState {
    references: HashMap<i32, Vec<LinkedNode>>,
    macros: HashMap<i32, MacroDef>,
    arrays: HashMap<i32, Vec<i32>>,
    id_remapper: IdRemapper,
    options: DecodeOptions,
    op_budget: usize,
    expanded_nodes: usize,
    saw_moving: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum DefKey {
    Ref(i32),
    Macro(i32),
}

fn collect_definitions(
    nodes: &[LinkedNode],
    references: &mut HashMap<i32, Vec<LinkedNode>>,
    macros: &mut HashMap<i32, MacroDef>,
    arrays: &mut HashMap<i32, Vec<i32>>,
) {
    for node in nodes {
        match &node.op().payload {
            RawOp::MacroDefine {
                id,
                param_ids,
                body,
            } => {
                macros.insert(
                    *id,
                    MacroDef {
                        param_ids: param_ids.clone(),
                        body: body.clone(),
                    },
                );
            }
            RawOp::IdList { id, ids } => {
                arrays.insert(*id, ids.clone());
            }
            RawOp::ReferencedOperations { id } => {
                if let LinkedNode::Container { children, .. } = node {
                    references.insert(*id, children.clone());
                }
            }
            _ => {}
        }
        if let LinkedNode::Container { children, .. } = node {
            collect_definitions(children, references, macros, arrays);
        }
    }
}

fn expand_nodes(
    nodes: &[LinkedNode],
    state: &mut ExpansionState,
    depth: usize,
    active: &HashSet<DefKey>,
    blocks: &HashMap<i32, Vec<LinkedNode>>,
) -> Result<Vec<LinkedNode>, WireError> {
    if depth > MAX_EXPANSION_DEPTH {
        return Err(WireError::Malformed {
            offset: 0,
            reason: format!("LOOM expansion exceeded {MAX_EXPANSION_DEPTH} levels"),
        });
    }
    let mut out = Vec::new();
    for node in nodes {
        match node {
            LinkedNode::Container { op, .. }
                if matches!(op.payload, RawOp::ReferencedOperations { .. }) => {}
            LinkedNode::Op(op) if matches!(op.payload, RawOp::MacroDefine { .. }) => {}
            LinkedNode::Container { op, children }
                if matches!(op.payload, RawOp::ComponentStart) =>
            {
                out.extend(expand_nodes(children, state, depth, active, blocks)?);
            }
            LinkedNode::Op(op)
                if matches!(op.payload, RawOp::IncludeReferencedOperations { .. }) =>
            {
                let RawOp::IncludeReferencedOperations { id } = op.payload else {
                    unreachable!()
                };
                let key = DefKey::Ref(id);
                if active.contains(&key) {
                    return Err(WireError::Malformed {
                        offset: 0,
                        reason: format!("cyclic ReferencedOperations include for id {id}"),
                    });
                }
                if let Some(def_children) = state.references.get(&id).cloned() {
                    let mut next_active = active.clone();
                    next_active.insert(key);
                    out.extend(expand_nodes(
                        &def_children,
                        state,
                        depth + 1,
                        &next_active,
                        blocks,
                    )?);
                }
            }
            LinkedNode::Container { op, children }
                if matches!(op.payload, RawOp::MacroCall { .. }) =>
            {
                let RawOp::MacroCall { id, arg_ids } = &op.payload else {
                    unreachable!()
                };
                let key = DefKey::Macro(*id);
                if active.contains(&key) {
                    return Err(WireError::Malformed {
                        offset: 0,
                        reason: format!("recursive MacroCall id {id}"),
                    });
                }
                let Some(def) = state.macros.get(id).cloned() else {
                    return Err(WireError::Malformed {
                        offset: 0,
                        reason: format!("missing MacroDefine id {id}"),
                    });
                };
                let mut call_blocks = HashMap::new();
                for child in children {
                    if let LinkedNode::Container {
                        op: block_op,
                        children: block_children,
                    } = child
                        && let RawOp::MacroBlock { param_index } = block_op.payload
                    {
                        call_blocks.insert(param_index, block_children.clone());
                    }
                }
                let mappings: HashMap<i32, i32> = def
                    .param_ids
                    .iter()
                    .copied()
                    .zip(arg_ids.iter().copied())
                    .collect();
                let forked = state.id_remapper.fork(mappings);
                let mut body_reader = WireReader::with_remapper(&def.body, forked);
                let body_ops =
                    decode_flat_ops(&mut body_reader, state.options, &mut state.op_budget)?;
                state.saw_moving |= body_reader.saw_moving_system_var();
                let linked_body = link_nodes(body_ops)?;
                collect_definitions(
                    &linked_body,
                    &mut state.references,
                    &mut state.macros,
                    &mut state.arrays,
                );
                let mut next_active = active.clone();
                next_active.insert(key);
                out.extend(expand_nodes(
                    &linked_body,
                    state,
                    depth + 1,
                    &next_active,
                    &call_blocks,
                )?);
            }
            LinkedNode::Op(op) if matches!(op.payload, RawOp::MacroArgument { .. }) => {
                let RawOp::MacroArgument { param_index } = op.payload else {
                    unreachable!()
                };
                if let Some(body) = blocks.get(&param_index) {
                    out.extend(expand_nodes(body, state, depth + 1, active, blocks)?);
                }
            }
            LinkedNode::Container { op, children }
                if matches!(op.payload, RawOp::MacroForEach { .. }) =>
            {
                let RawOp::MacroForEach {
                    collection_id,
                    local_item_id,
                } = op.payload
                else {
                    unreachable!()
                };
                if let Some(ids) = state.arrays.get(&collection_id).cloned() {
                    let serialized = serialize_linked_nodes(children);
                    for item_id in ids {
                        let mut map = HashMap::new();
                        map.insert(local_item_id, item_id);
                        let forked = state.id_remapper.fork(map);
                        let mut iter_reader = WireReader::with_remapper(&serialized, forked);
                        let iter_ops =
                            decode_flat_ops(&mut iter_reader, state.options, &mut state.op_budget)?;
                        state.saw_moving |= iter_reader.saw_moving_system_var();
                        let linked_iter = link_nodes(iter_ops)?;
                        collect_definitions(
                            &linked_iter,
                            &mut state.references,
                            &mut state.macros,
                            &mut state.arrays,
                        );
                        out.extend(expand_nodes(
                            &linked_iter,
                            state,
                            depth + 1,
                            active,
                            blocks,
                        )?);
                    }
                }
            }
            LinkedNode::Container { op, children } => {
                let expanded_children = expand_nodes(children, state, depth, active, blocks)?;
                out.push(LinkedNode::Container {
                    op: op.clone(),
                    children: expanded_children,
                });
            }
            LinkedNode::Op(op) => {
                out.push(LinkedNode::Op(op.clone()));
            }
        }
        state.expanded_nodes += 1;
        if state.expanded_nodes > MAX_EXPANDED_NODES {
            return Err(WireError::Malformed {
                offset: 0,
                reason: format!("expanded document exceeds {MAX_EXPANDED_NODES} nodes"),
            });
        }
    }
    Ok(out)
}

fn serialize_linked_nodes(nodes: &[LinkedNode]) -> Vec<u8> {
    let mut out = Vec::new();
    fn write(node: &LinkedNode, out: &mut Vec<u8>) {
        match node {
            LinkedNode::Op(op) => out.extend_from_slice(&op.raw_bytes),
            LinkedNode::Container { op, children } => {
                out.extend_from_slice(&op.raw_bytes);
                for c in children {
                    write(c, out);
                }
                out.push(opcode::CONTAINER_END);
            }
        }
    }
    for n in nodes {
        write(n, &mut out);
    }
    out
}

fn scan_reserved_ids(bytes: &[u8]) -> HashSet<i32> {
    let mut set = HashSet::new();
    if bytes.len() < 4 {
        return set;
    }
    for win in bytes.windows(4) {
        let v = i32::from_be_bytes([win[0], win[1], win[2], win[3]]);
        if (42..=0x003f_ffff).contains(&v) {
            set.insert(v);
        }
    }
    set
}

fn collect_drawn_component_names(nodes: &[LinkedNode], out: &mut Vec<&'static str>) {
    for node in nodes {
        match node {
            LinkedNode::Op(op) => {
                let name = opcode::androidx_class_name(op.opcode);
                if name.starts_with("Draw") {
                    out.push(name);
                }
            }
            LinkedNode::Container { children, .. } => {
                collect_drawn_component_names(children, out);
            }
        }
    }
}

fn has_component_below(nodes: &[LinkedNode]) -> bool {
    for node in nodes {
        if let LinkedNode::Container { op, children } = node
            && (opcode::is_layout_component(op.opcode) || has_component_below(children))
        {
            return true;
        }
    }
    false
}

fn collect_component_bindings(nodes: &[LinkedNode], out: &mut Vec<RcComponentBinding>) {
    for node in nodes {
        if let LinkedNode::Container { op, children } = node {
            if opcode::is_layout_component(op.opcode) && !has_component_below(children) {
                let spec = children.iter().rev().find_map(|c| {
                    if let LinkedNode::Op(wop) = c
                        && let RawOp::AnimationSpec(spec) = &wop.payload
                    {
                        Some(spec.clone())
                    } else {
                        None
                    }
                });
                out.push(RcComponentBinding {
                    component_type: opcode::androidx_class_name(op.opcode),
                    spec,
                });
            }
            collect_component_bindings(children, out);
        }
    }
}

// ---------------------------------------------------------------------------
// Stage 3: Lower expanded LinkedNode tree into RcDocument
// ---------------------------------------------------------------------------

struct DocBuilder {
    /// The `animationId` of the layout operation being lowered, for its node.
    pending_layout_animation_id: Option<i32>,
    header: RcHeader,
    texts: HashMap<i32, String>,
    floats: HashMap<i32, f32>,
    integers: HashMap<i32, i32>,
    booleans: HashMap<i32, bool>,
    longs: HashMap<i32, i64>,
    colors: HashMap<i32, u32>,
    dark_colors: HashMap<i32, u32>,
    named_variables: Vec<RcNamedVar>,
    float_expressions: Vec<RcFloatExpr>,
    int_expressions: Vec<RcIntExpr>,
    color_expressions: Vec<RcColorExpr>,
    color_attributes: Vec<RcColorAttr>,
    text_ops: Vec<RcTextOp>,
    id_lists: HashMap<i32, Vec<i32>>,
    id_maps: HashMap<i32, RcIdMap>,
    property_bundles: HashMap<i32, HashMap<i32, i32>>,
    content_parent_ids: HashMap<i32, i32>,
    enclosing_component_id: Option<i32>,
    float_lists: HashMap<i32, Vec<FloatWord>>,
    dynamic_float_list_ids: Vec<i32>,
    bitmaps: HashMap<i32, RcBitmap>,
    fonts: HashMap<i32, Vec<u8>>,
    bitmap_fonts: HashMap<i32, RcBitmapFont>,
    binary_data: HashMap<i32, RcBinaryData>,
    rc_doc_mappings: HashMap<i32, Vec<RcDocVariableMap>>,
    paths: HashMap<i32, RcPath>,
    matrices: HashMap<i32, RcMatrixConstant>,
    meshes_2d: HashMap<i32, RcAddMesh2D>,
    sounds: HashMap<i32, RcSoundData>,
    sound_expressions: HashMap<i32, RcSoundExpression>,
    shaders: HashMap<i32, RcShaderData>,
    particle_defines: Vec<RcParticleDefine>,
    functions: HashMap<i32, RcFunctionDef>,
    touch_expressions: Vec<RcTouchExpr>,
    click_areas: Vec<RcClickArea>,
    component_values: Vec<RcComponentValue>,
    vector_expressions: Vec<RcVectorExpr>,
    root_content_behavior: Option<RcRootContentBehavior>,
    eval_ops: Vec<RcEvalOp>,
    raw_opcodes: Vec<u8>,
    linked_op_count: usize,
    drawn_component_names: Vec<&'static str>,
    animation_specs: Vec<RcAnimationSpec>,
    impulse_records: Vec<RcImpulseRecord>,
    semantics_records: Vec<RcSemantics>,
    declared_path_ids: Vec<i32>,
    declared_tween_ids: Vec<i32>,
    component_bindings: Vec<RcComponentBinding>,
    conditional_tree: Vec<RcConditionalMeta>,
    text_styles: HashMap<i32, RawTextStyle>,
    paint: RcPaint,
    root: Option<RcNode>,
    implicit_canvas: Option<RcNode>,
    operation_count: usize,
    uses_moving_system_vars: bool,
    has_3d: bool,
    three_d_draw_count: usize,
    three_d_mesh_count: usize,
    next_cond_uid: usize,
    next_impulse_uid: usize,
}

impl DocBuilder {
    fn new(
        header: RcHeader,
        raw_opcodes: Vec<u8>,
        linked_op_count: usize,
        drawn_component_names: Vec<&'static str>,
        component_bindings: Vec<RcComponentBinding>,
        operation_count: usize,
        uses_moving_system_vars: bool,
    ) -> Self {
        Self {
            pending_layout_animation_id: None,
            header,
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
            property_bundles: HashMap::new(),
            content_parent_ids: HashMap::new(),
            enclosing_component_id: None,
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
            raw_opcodes,
            linked_op_count,
            drawn_component_names,
            animation_specs: Vec::new(),
            impulse_records: Vec::new(),
            semantics_records: Vec::new(),
            declared_path_ids: Vec::new(),
            declared_tween_ids: Vec::new(),
            component_bindings,
            conditional_tree: Vec::new(),
            text_styles: HashMap::new(),
            paint: RcPaint::default(),
            root: None,
            implicit_canvas: None,
            operation_count,
            uses_moving_system_vars,
            has_3d: false,
            three_d_draw_count: 0,
            three_d_mesh_count: 0,
            next_cond_uid: 0,
            next_impulse_uid: 0,
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn alloc_cond(
        &mut self,
        prefix: &str,
        sibling_idx: usize,
        parent_uid: Option<usize>,
        cond_type: u8,
        left: FloatWord,
        right: FloatWord,
        child_op_count: usize,
    ) -> (usize, String) {
        let uid = self.next_cond_uid;
        self.next_cond_uid += 1;
        let path = if prefix.is_empty() {
            sibling_idx.to_string()
        } else {
            format!("{prefix}.{sibling_idx}")
        };
        self.conditional_tree.push(RcConditionalMeta {
            uid,
            path: path.clone(),
            cond_type,
            left,
            right,
            child_op_count,
            parent_uid,
        });
        (uid, path)
    }

    fn alloc_impulse(&mut self, duration: FloatWord, start_at: FloatWord) -> usize {
        let uid = self.next_impulse_uid;
        self.next_impulse_uid += 1;
        self.impulse_records
            .push(RcImpulseRecord { duration, start_at });
        uid
    }

    fn record_path_id(&mut self, id: i32) {
        if !self.declared_path_ids.contains(&id) {
            self.declared_path_ids.push(id);
        }
    }

    fn record_tween_id(&mut self, id: i32) {
        if !self.declared_tween_ids.contains(&id) {
            self.declared_tween_ids.push(id);
        }
    }

    fn lower_top_level(&mut self, nodes: &[LinkedNode]) {
        let mut theme_filter = -1;
        let mut cond_sibling = 0usize;
        let mut top_eval = Vec::new();
        let mut top_draws = Vec::new();
        for node in nodes {
            self.lower_node_into(
                node,
                &mut theme_filter,
                "",
                &mut cond_sibling,
                None,
                None,
                &mut top_eval,
                &mut top_draws,
                None,
            );
        }
        self.eval_ops.extend(top_eval);
        if !top_draws.is_empty() {
            let canvas = self
                .implicit_canvas
                .get_or_insert_with(|| RcNode::new(-1, RcNodeKind::Canvas));
            canvas.draw_commands.extend(top_draws);
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn lower_node_into(
        &mut self,
        node: &LinkedNode,
        theme_filter: &mut i32,
        cond_prefix: &str,
        cond_sibling: &mut usize,
        parent_cond_uid: Option<usize>,
        parent_layout: Option<&mut RcNode>,
        eval_out: &mut Vec<RcEvalOp>,
        draw_out: &mut Vec<RcDrawCommand>,
        action_out: Option<&mut Vec<RcAction>>,
    ) {
        match node {
            LinkedNode::Op(wop) => {
                self.lower_leaf_op(
                    wop,
                    theme_filter,
                    parent_layout,
                    eval_out,
                    draw_out,
                    action_out,
                );
            }
            LinkedNode::Container { op, children } => {
                self.lower_container(
                    op,
                    children,
                    theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    parent_layout,
                    eval_out,
                    draw_out,
                );
            }
        }
    }

    fn lower_leaf_op(
        &mut self,
        wop: &WireOp,
        theme_filter: &mut i32,
        mut parent_layout: Option<&mut RcNode>,
        eval_out: &mut Vec<RcEvalOp>,
        draw_out: &mut Vec<RcDrawCommand>,
        action_out: Option<&mut Vec<RcAction>>,
    ) {
        match &wop.payload {
            RawOp::ContainerEnd | RawOp::Skip | RawOp::NoOp => {}
            RawOp::Theme(t) => {
                *theme_filter = *t;
                eval_out.push(RcEvalOp::Theme(*t));
            }
            RawOp::RootContentBehavior(b) => self.root_content_behavior = Some(b.clone()),
            RawOp::RootContentDescription(_) => {}
            RawOp::DebugMessage {
                text_id,
                value,
                flags,
            } => {
                eval_out.push(RcEvalOp::DebugMessage {
                    text_id: *text_id,
                    value: *value,
                    flags: *flags,
                });
            }
            RawOp::WakeIn(seconds) => {
                eval_out.push(RcEvalOp::WakeIn { seconds: *seconds });
            }
            RawOp::HapticFeedback(ht) => {
                if let Some(actions) = action_out {
                    actions.push(RcAction::HapticFeedback { haptic_type: *ht });
                } else {
                    eval_out.push(RcEvalOp::HapticFeedback { haptic_type: *ht });
                }
            }
            RawOp::PlaySound(sound_id) => {
                if let Some(actions) = action_out {
                    actions.push(RcAction::PlaySound {
                        sound_id: *sound_id,
                    });
                } else {
                    eval_out.push(RcEvalOp::PlaySound {
                        sound_id: *sound_id,
                    });
                }
            }
            RawOp::AnimationSpec(spec) => {
                self.animation_specs.push(spec.clone());
                if let Some(node) = parent_layout.as_deref_mut() {
                    node.animation_spec = Some(spec.clone());
                }
            }
            // Data declarations
            RawOp::DataText { id, text } => {
                self.texts.insert(*id, text.clone());
            }
            RawOp::DataFloat { id, word } => {
                if let Some(lit) = word.as_literal_f32() {
                    self.floats.insert(*id, lit);
                    self.integers.entry(*id).or_insert(lit as i32);
                } else {
                    self.float_expressions.push(RcFloatExpr {
                        id: *id,
                        words: vec![*word],
                        animation_words: None,
                    });
                }
                eval_out.push(RcEvalOp::FloatConst {
                    id: *id,
                    word: *word,
                });
            }
            RawOp::AnimatedFloat(expr) => {
                self.float_expressions.push(expr.clone());
                eval_out.push(RcEvalOp::FloatExpr(expr.clone()));
            }
            RawOp::DataInt { id, value } => {
                self.integers.insert(*id, *value);
                self.floats.entry(*id).or_insert(*value as f32);
                eval_out.push(RcEvalOp::IntConst {
                    id: *id,
                    value: *value,
                });
            }
            RawOp::IntExpr(expr) => {
                self.int_expressions.push(expr.clone());
                eval_out.push(RcEvalOp::IntExpr(expr.clone()));
            }
            RawOp::DataBoolean { id, value } => {
                self.booleans.insert(*id, *value);
                self.integers.insert(*id, i32::from(*value));
            }
            RawOp::DataLong { id, value } => {
                self.longs.insert(*id, *value);
            }
            RawOp::ColorConstant { id, argb } => {
                self.colors.insert(*id, *argb);
                eval_out.push(RcEvalOp::ColorConst {
                    id: *id,
                    argb: *argb,
                });
            }
            RawOp::ColorExpr(expr) => {
                self.color_expressions.push(expr.clone());
                eval_out.push(RcEvalOp::ColorExpr(expr.clone()));
            }
            RawOp::ColorTheme {
                out_id,
                light_fallback,
                dark_fallback,
            } => {
                self.colors.insert(*out_id, *light_fallback);
                self.dark_colors.insert(*out_id, *dark_fallback);
                eval_out.push(RcEvalOp::ColorTheme {
                    out_id: *out_id,
                    light_fallback: *light_fallback,
                    dark_fallback: *dark_fallback,
                });
            }
            RawOp::ColorAttr(attr) => {
                self.color_attributes.push(attr.clone());
                eval_out.push(RcEvalOp::ColorAttr(attr.clone()));
            }
            RawOp::NamedVariable(nv) => {
                self.named_variables.push(nv.clone());
            }
            RawOp::IdList { id, ids } => {
                self.id_lists.insert(*id, ids.clone());
            }
            RawOp::FloatList { id, words } => {
                self.float_lists.insert(*id, words.clone());
            }
            RawOp::DynamicFloatList { id, length } => {
                if !self.dynamic_float_list_ids.contains(id) {
                    self.dynamic_float_list_ids.push(*id);
                }
                eval_out.push(RcEvalOp::DynamicFloatList {
                    id: *id,
                    length: *length,
                });
            }
            RawOp::UpdateDynamicFloatList {
                list_id,
                index,
                value,
            } => {
                eval_out.push(RcEvalOp::UpdateDynamicFloatList {
                    list_id: *list_id,
                    index: *index,
                    value: *value,
                });
            }
            RawOp::IdMap(map) => {
                self.id_maps.insert(map.id, map.clone());
            }
            RawOp::DataMapLookup {
                out_id,
                map_id,
                key_text_id,
            } => {
                eval_out.push(RcEvalOp::DataMapLookup {
                    out_id: *out_id,
                    map_id: *map_id,
                    key_text_id: *key_text_id,
                });
            }
            RawOp::IdLookup {
                out_id,
                list_id,
                index,
            } => {
                eval_out.push(RcEvalOp::IdLookup {
                    out_id: *out_id,
                    list_id: *list_id,
                    index: *index,
                });
            }
            RawOp::ModifierPropertyBundle { properties, .. } => {
                let target_id = self.enclosing_component_id.or_else(|| {
                    parent_layout.as_ref().map(|p| {
                        self.content_parent_ids
                            .get(&p.component_id)
                            .copied()
                            .unwrap_or(p.component_id)
                    })
                });
                if let Some(target_id) = target_id {
                    let map: HashMap<i32, i32> = properties.iter().copied().collect();
                    self.property_bundles.insert(target_id, map);
                }
            }
            RawOp::PropertyBundleLookup {
                value_id,
                component_id,
                property_id,
                default_value,
            } => {
                let raw_target = if *component_id == crate::wire::property_key::SELF_COMPONENT_ID {
                    self.enclosing_component_id
                        .or_else(|| parent_layout.as_ref().map(|n| n.component_id))
                        .unwrap_or(crate::wire::property_key::SELF_COMPONENT_ID)
                } else {
                    *component_id
                };
                let target_id = self
                    .content_parent_ids
                    .get(&raw_target)
                    .copied()
                    .unwrap_or(raw_target);
                eval_out.push(RcEvalOp::PropertyBundleLookup {
                    value_id: *value_id,
                    component_id: target_id,
                    property_id: *property_id,
                    default_value: *default_value,
                });
            }
            RawOp::DataBitmap(bm) => {
                self.bitmaps.insert(bm.id, bm.clone());
            }
            RawOp::DataFont { id, data } => {
                self.fonts.insert(*id, data.clone());
            }
            RawOp::DataBitmapFont(bf) => {
                self.bitmap_fonts.insert(bf.font_id, bf.clone());
            }
            RawOp::DataSound(snd) => {
                self.sounds.insert(snd.sound_id, snd.clone());
            }
            RawOp::SoundExpr(se) => {
                self.sound_expressions.insert(se.id, se.clone());
            }
            RawOp::BinaryData(bd) => {
                self.binary_data.insert(bd.id, bd.clone());
            }
            RawOp::MapRcDocVariables(m) => {
                self.rc_doc_mappings
                    .entry(m.doc_id)
                    .or_default()
                    .push(m.clone());
            }
            RawOp::DataPath(path) => {
                self.record_path_id(path.id);
                self.paths.insert(path.id, path.clone());
            }
            RawOp::PathCreate { id, sx, sy } => {
                self.record_path_id(*id);
                let move_tok = FloatWord(0x7fc0_0000 | (path_cmd::MOVE as u32));
                self.paths.insert(
                    *id,
                    RcPath {
                        id: *id,
                        even_odd: false,
                        words: vec![move_tok, *sx, *sy],
                    },
                );
                eval_out.push(RcEvalOp::PathCreate {
                    id: *id,
                    sx: *sx,
                    sy: *sy,
                });
            }
            RawOp::PathAppend { id, words } => {
                self.record_path_id(*id);
                if let Some(p) = self.paths.get_mut(id) {
                    p.words.extend_from_slice(words);
                }
                eval_out.push(RcEvalOp::PathAppend {
                    id: *id,
                    words: words.clone(),
                });
            }
            RawOp::PathTween {
                out_id,
                p1,
                p2,
                tween,
            } => {
                self.record_tween_id(*out_id);
                eval_out.push(RcEvalOp::PathTween {
                    out_id: *out_id,
                    p1: *p1,
                    p2: *p2,
                    tween: *tween,
                });
            }
            RawOp::PathCombine { out_id, p1, p2, op } => {
                eval_out.push(RcEvalOp::PathCombine {
                    out_id: *out_id,
                    p1: *p1,
                    p2: *p2,
                    op: *op,
                });
            }
            RawOp::PathExpr {
                id,
                flags,
                min,
                max,
                count,
                expr_x,
                expr_y,
            } => {
                eval_out.push(RcEvalOp::PathExpr {
                    id: *id,
                    flags: *flags,
                    min: *min,
                    max: *max,
                    count: *count,
                    expr_x: expr_x.clone(),
                    expr_y: expr_y.clone(),
                });
            }
            RawOp::DataShader(sd) => {
                self.shaders.insert(sd.shader_id, sd.clone());
            }
            RawOp::MatrixConstant(mc) => {
                self.matrices.insert(mc.id, mc.clone());
            }
            RawOp::MatrixExpr {
                id,
                matrix_type,
                words,
            } => {
                eval_out.push(RcEvalOp::MatrixExpr {
                    id: *id,
                    matrix_type: *matrix_type,
                    words: words.clone(),
                });
            }
            RawOp::MatrixVectorMath {
                math_type,
                matrix_id,
                outputs,
                inputs,
            } => {
                eval_out.push(RcEvalOp::MatrixVectorMath {
                    math_type: *math_type,
                    matrix_id: *matrix_id,
                    outputs: outputs.clone(),
                    inputs: inputs.clone(),
                });
            }
            RawOp::MatrixFromPath {
                path_id,
                fraction,
                v_offset,
                flags,
            } => {
                draw_out.push(RcDrawCommand::MatrixFromPath {
                    path_id: *path_id,
                    fraction: *fraction,
                    v_offset: *v_offset,
                    flags: *flags,
                });
            }
            RawOp::AddMesh2D(mesh) => {
                self.meshes_2d.insert(mesh.mesh_id, mesh.clone());
                draw_out.push(RcDrawCommand::AddMesh2D(mesh.clone()));
            }
            RawOp::DrawMesh2D {
                mesh_id,
                blend,
                image_id,
            } => {
                draw_out.push(RcDrawCommand::DrawMesh2D {
                    mesh_id: *mesh_id,
                    blend: *blend,
                    image_id: *image_id,
                    paint: self.paint.clone(),
                });
            }
            RawOp::MatrixFromMesh2D {
                mesh_id,
                u,
                v,
                flags,
            } => {
                draw_out.push(RcDrawCommand::MatrixFromMesh2D {
                    mesh_id: *mesh_id,
                    u: *u,
                    v: *v,
                    flags: *flags,
                });
            }
            RawOp::ParticleDefine(pd) => {
                if !self.particle_defines.iter().any(|p| p.id == pd.id) {
                    self.particle_defines.push(pd.clone());
                } else {
                    eval_out.push(RcEvalOp::ParticleReseed { id: pd.id });
                    draw_out.push(RcDrawCommand::ParticleReseed { id: pd.id });
                }
            }
            RawOp::TextOp(op) => {
                self.text_ops.push(op.clone());
                eval_out.push(RcEvalOp::TextOp(op.clone()));
            }
            RawOp::TextMeasure {
                out_id,
                text_id,
                measure_type,
            } => {
                eval_out.push(RcEvalOp::TextMeasure {
                    out_id: *out_id,
                    text_id: *text_id,
                    measure_type: *measure_type,
                    text_size: self.paint.text_size,
                });
            }
            RawOp::BitmapTextMeasure {
                out_id,
                text_id,
                bitmap_font_id,
                measure_type,
                glyph_spacing,
            } => {
                eval_out.push(RcEvalOp::BitmapTextMeasure {
                    out_id: *out_id,
                    text_id: *text_id,
                    bitmap_font_id: *bitmap_font_id,
                    measure_type: *measure_type,
                    glyph_spacing: *glyph_spacing,
                });
            }
            RawOp::TextAttr {
                out_id,
                text_id,
                attr_type,
            } => {
                eval_out.push(RcEvalOp::TextAttr {
                    out_id: *out_id,
                    text_id: *text_id,
                    attr_type: *attr_type,
                    text_size: self.paint.text_size,
                });
            }
            RawOp::ImageAttr {
                out_id,
                image_id,
                attr_type,
            } => {
                if let Some(bm) = self.bitmaps.get(image_id) {
                    let v = if *attr_type == 0 {
                        bm.width as f32
                    } else {
                        bm.height as f32
                    };
                    self.floats.insert(*out_id, v);
                }
                eval_out.push(RcEvalOp::ImageAttr {
                    out_id: *out_id,
                    image_id: *image_id,
                    attr_type: *attr_type,
                });
            }
            RawOp::TimeAttr {
                out_id,
                time_id,
                attr_type,
                arg_ids,
            } => {
                eval_out.push(RcEvalOp::TimeAttr {
                    out_id: *out_id,
                    time_id: *time_id,
                    attr_type: *attr_type,
                    arg_ids: arg_ids.clone(),
                });
            }
            RawOp::ComponentValue(cv) => {
                self.component_values.push(*cv);
            }
            RawOp::TouchExpr(te) => {
                if let Some(v) = te.default_value.as_literal_f32() {
                    self.floats.insert(te.id, v);
                }
                self.touch_expressions.push(te.clone());
            }
            RawOp::TextStyle(style) => {
                if let Some(&style_id) = style.ints.get(&text_prop::COMPONENT_ID) {
                    self.text_styles.insert(style_id, style.clone());
                }
            }
            RawOp::Modifier(m) => {
                if let Some(node) = parent_layout.as_deref_mut() {
                    node.modifiers.push(m.clone());
                }
            }
            RawOp::Semantics(sem) => {
                self.semantics_records.push(sem.clone());
                if let Some(node) = parent_layout {
                    node.semantics = Some(sem.clone());
                }
            }
            RawOp::ClickArea(ca) => {
                self.click_areas.push(ca.clone());
            }
            RawOp::Action(act) => {
                if let Some(actions) = action_out {
                    actions.push(act.clone());
                }
            }
            RawOp::FunctionCall { id, args } => {
                eval_out.push(RcEvalOp::FunctionCall {
                    id: *id,
                    args: args.clone(),
                });
                draw_out.push(RcDrawCommand::FunctionCall {
                    id: *id,
                    args: args.clone(),
                });
            }
            RawOp::PaintValues(words) => {
                let _ = apply_paint_bundle(words, &mut self.paint);
            }
            RawOp::MatrixSave => draw_out.push(RcDrawCommand::MatrixSave),
            RawOp::MatrixRestore => draw_out.push(RcDrawCommand::MatrixRestore),
            RawOp::MatrixTranslate { dx, dy } => {
                draw_out.push(RcDrawCommand::MatrixTranslate { dx: *dx, dy: *dy });
            }
            RawOp::MatrixScale { sx, sy, px, py } => {
                draw_out.push(RcDrawCommand::MatrixScale {
                    sx: *sx,
                    sy: *sy,
                    px: *px,
                    py: *py,
                });
            }
            RawOp::MatrixRotate { angle, px, py } => {
                draw_out.push(RcDrawCommand::MatrixRotate {
                    angle: *angle,
                    px: *px,
                    py: *py,
                });
            }
            RawOp::MatrixSkew { kx, ky } => {
                draw_out.push(RcDrawCommand::MatrixSkew { kx: *kx, ky: *ky });
            }
            RawOp::ClipRect {
                left,
                top,
                right,
                bottom,
            } => {
                draw_out.push(RcDrawCommand::ClipRect {
                    left: *left,
                    top: *top,
                    right: *right,
                    bottom: *bottom,
                });
            }
            RawOp::ClipPath { path_id, region_op } => {
                draw_out.push(RcDrawCommand::ClipPath {
                    path_id: *path_id,
                    region_op: *region_op,
                });
            }
            RawOp::DrawRect {
                left,
                top,
                right,
                bottom,
            } => draw_out.push(RcDrawCommand::DrawRect {
                left: *left,
                top: *top,
                right: *right,
                bottom: *bottom,
                paint: self.paint.clone(),
            }),
            RawOp::DrawRoundRect {
                left,
                top,
                right,
                bottom,
                rx,
                ry,
            } => draw_out.push(RcDrawCommand::DrawRoundRect {
                left: *left,
                top: *top,
                right: *right,
                bottom: *bottom,
                rx: *rx,
                ry: *ry,
                paint: self.paint.clone(),
            }),
            RawOp::DrawCircle { cx, cy, radius } => draw_out.push(RcDrawCommand::DrawCircle {
                cx: *cx,
                cy: *cy,
                radius: *radius,
                paint: self.paint.clone(),
            }),
            RawOp::DrawOval {
                left,
                top,
                right,
                bottom,
            } => draw_out.push(RcDrawCommand::DrawOval {
                left: *left,
                top: *top,
                right: *right,
                bottom: *bottom,
                paint: self.paint.clone(),
            }),
            RawOp::DrawLine { x1, y1, x2, y2 } => draw_out.push(RcDrawCommand::DrawLine {
                x1: *x1,
                y1: *y1,
                x2: *x2,
                y2: *y2,
                paint: self.paint.clone(),
            }),
            RawOp::DrawArc {
                left,
                top,
                right,
                bottom,
                start_angle,
                sweep_angle,
            } => draw_out.push(RcDrawCommand::DrawArc {
                left: *left,
                top: *top,
                right: *right,
                bottom: *bottom,
                start_angle: *start_angle,
                sweep_angle: *sweep_angle,
                paint: self.paint.clone(),
            }),
            RawOp::DrawSector {
                left,
                top,
                right,
                bottom,
                start_angle,
                sweep_angle,
            } => draw_out.push(RcDrawCommand::DrawSector {
                left: *left,
                top: *top,
                right: *right,
                bottom: *bottom,
                start_angle: *start_angle,
                sweep_angle: *sweep_angle,
                paint: self.paint.clone(),
            }),
            RawOp::DrawPath { path_id } => draw_out.push(RcDrawCommand::DrawPath {
                path_id: *path_id,
                paint: self.paint.clone(),
            }),
            RawOp::DrawTweenPath {
                path1_id,
                path2_id,
                tween,
                start,
                stop,
            } => draw_out.push(RcDrawCommand::DrawTweenPath {
                path1_id: *path1_id,
                path2_id: *path2_id,
                tween: *tween,
                start: *start,
                stop: *stop,
                paint: self.paint.clone(),
            }),
            RawOp::DrawText {
                text_id,
                start,
                end,
                x,
                y,
                rtl,
            } => draw_out.push(RcDrawCommand::DrawText {
                text_id: *text_id,
                start: *start,
                end: *end,
                x: *x,
                y: *y,
                rtl: *rtl,
                paint: self.paint.clone(),
            }),
            RawOp::DrawTextAnchored {
                text_id,
                x,
                y,
                pan_x,
                pan_y,
                flags,
            } => draw_out.push(RcDrawCommand::DrawTextAnchored {
                text_id: *text_id,
                x: *x,
                y: *y,
                pan_x: *pan_x,
                pan_y: *pan_y,
                flags: *flags,
                paint: self.paint.clone(),
            }),
            RawOp::DrawTextOnPath {
                text_id,
                path_id,
                h_offset,
                v_offset,
            } => draw_out.push(RcDrawCommand::DrawTextOnPath {
                text_id: *text_id,
                path_id: *path_id,
                h_offset: *h_offset,
                v_offset: *v_offset,
                paint: self.paint.clone(),
            }),
            RawOp::DrawTextOnCircle {
                text_id,
                cx,
                cy,
                radius,
                start_angle,
                warp_radius_offset,
                alignment,
                placement,
            } => draw_out.push(RcDrawCommand::DrawTextOnCircle {
                text_id: *text_id,
                cx: *cx,
                cy: *cy,
                radius: *radius,
                start_angle: *start_angle,
                warp_radius_offset: *warp_radius_offset,
                alignment: *alignment,
                placement: *placement,
                paint: self.paint.clone(),
            }),
            RawOp::DrawBitmapFontText {
                text_id,
                bitmap_font_id,
                start,
                end,
                x,
                y,
                glyph_spacing,
            } => draw_out.push(RcDrawCommand::DrawBitmapFontText {
                text_id: *text_id,
                bitmap_font_id: *bitmap_font_id,
                start: *start,
                end: *end,
                x: *x,
                y: *y,
                glyph_spacing: *glyph_spacing,
                paint: self.paint.clone(),
            }),
            RawOp::DrawBitmapFontTextOnPath {
                text_id,
                bitmap_font_id,
                path_id,
                start,
                end,
                y_adj,
                glyph_spacing,
            } => draw_out.push(RcDrawCommand::DrawBitmapFontTextOnPath {
                text_id: *text_id,
                bitmap_font_id: *bitmap_font_id,
                path_id: *path_id,
                start: *start,
                end: *end,
                y_adj: *y_adj,
                glyph_spacing: *glyph_spacing,
                paint: self.paint.clone(),
            }),
            RawOp::DrawBitmapTextAnchored {
                text_id,
                bitmap_font_id,
                start,
                end,
                x,
                y,
                pan_x,
                pan_y,
                glyph_spacing,
            } => draw_out.push(RcDrawCommand::DrawBitmapTextAnchored {
                text_id: *text_id,
                bitmap_font_id: *bitmap_font_id,
                start: *start,
                end: *end,
                x: *x,
                y: *y,
                pan_x: *pan_x,
                pan_y: *pan_y,
                glyph_spacing: *glyph_spacing,
                paint: self.paint.clone(),
            }),
            RawOp::DrawBitmap {
                image_id,
                left,
                top,
                right,
                bottom,
            } => draw_out.push(RcDrawCommand::DrawBitmap {
                image_id: *image_id,
                left: *left,
                top: *top,
                right: *right,
                bottom: *bottom,
                paint: self.paint.clone(),
            }),
            RawOp::DrawBitmapScaled {
                image_id,
                src_left,
                src_top,
                src_right,
                src_bottom,
                dst_left,
                dst_top,
                dst_right,
                dst_bottom,
                scale_type,
                scale_factor,
            } => draw_out.push(RcDrawCommand::DrawBitmapScaled {
                image_id: *image_id,
                src_left: *src_left,
                src_top: *src_top,
                src_right: *src_right,
                src_bottom: *src_bottom,
                dst_left: *dst_left,
                dst_top: *dst_top,
                dst_right: *dst_right,
                dst_bottom: *dst_bottom,
                scale_type: *scale_type,
                scale_factor: *scale_factor,
                paint: self.paint.clone(),
            }),
            RawOp::DrawToBitmap {
                bitmap_id,
                mode,
                color,
            } => draw_out.push(RcDrawCommand::DrawToBitmap {
                bitmap_id: *bitmap_id,
                mode: *mode,
                color: *color,
            }),
            RawOp::DrawContent => draw_out.push(RcDrawCommand::DrawContent),
            RawOp::ThreeD(cmd3d) => {
                self.has_3d = true;
                let mut cmd = cmd3d.clone();
                match &mut cmd {
                    Rc3DCommand::DefineMesh { .. }
                    | Rc3DCommand::MeshPrimitive { .. }
                    | Rc3DCommand::MeshExpression { .. } => {
                        self.three_d_mesh_count += 1;
                    }
                    Rc3DCommand::DrawMesh { paint, .. } => {
                        *paint = self.paint.clone();
                        self.three_d_draw_count += 1;
                    }
                    Rc3DCommand::VectorExpression {
                        id,
                        dimension,
                        flags,
                        program,
                    } => {
                        let ve = RcVectorExpr {
                            id: *id,
                            dimension: *dimension,
                            flags: *flags,
                            program: program.clone(),
                        };
                        self.vector_expressions.push(ve.clone());
                        eval_out.push(RcEvalOp::VectorExpr(ve));
                    }
                    _ => {}
                }
                draw_out.push(RcDrawCommand::ThreeD(cmd));
            }
            _ => {}
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn lower_container(
        &mut self,
        op: &WireOp,
        children: &[LinkedNode],
        theme_filter: &mut i32,
        cond_prefix: &str,
        cond_sibling: &mut usize,
        parent_cond_uid: Option<usize>,
        mut parent_layout: Option<&mut RcNode>,
        eval_out: &mut Vec<RcEvalOp>,
        draw_out: &mut Vec<RcDrawCommand>,
    ) {
        self.pending_layout_animation_id = op.layout_animation_id;
        match &op.payload {
            // Layout component containers
            RawOp::LayoutRoot { id } => {
                let mut node = RcNode::new(*id, RcNodeKind::Root);
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                if let Some(parent) = parent_layout {
                    parent.children.push(node);
                } else if self.root.is_none() {
                    self.root = Some(node);
                } else if let Some(ref mut r) = self.root {
                    r.children.push(node);
                }
            }
            RawOp::LayoutContent { id } => {
                let resolved_parent = self.enclosing_component_id.or_else(|| {
                    parent_layout.as_ref().map(|parent| {
                        self.content_parent_ids
                            .get(&parent.component_id)
                            .copied()
                            .unwrap_or(parent.component_id)
                    })
                });
                if let Some(resolved_parent) = resolved_parent {
                    self.content_parent_ids.insert(*id, resolved_parent);
                }
                let mut node = RcNode::new(*id, RcNodeKind::Content);
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutBox { id, h_pos, v_pos } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::Box {
                        h_pos: *h_pos,
                        v_pos: *v_pos,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutRow {
                id,
                h_pos,
                v_pos,
                spaced_by,
                collapsible,
            } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::Row {
                        h_pos: *h_pos,
                        v_pos: *v_pos,
                        spaced_by: *spaced_by,
                        collapsible: *collapsible,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutColumn {
                id,
                h_pos,
                v_pos,
                spaced_by,
                collapsible,
            } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::Column {
                        h_pos: *h_pos,
                        v_pos: *v_pos,
                        spaced_by: *spaced_by,
                        collapsible: *collapsible,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutFlow {
                id,
                h_pos,
                v_pos,
                spaced_by,
                max_items_per_row,
                max_lines,
            } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::Flow {
                        h_pos: *h_pos,
                        v_pos: *v_pos,
                        spaced_by: *spaced_by,
                        max_items_per_row: *max_items_per_row,
                        max_lines: *max_lines,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutState {
                id,
                h_pos,
                v_pos,
                index_id,
            } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::State {
                        h_pos: *h_pos,
                        v_pos: *v_pos,
                        index_id: *index_id,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutFitBox { id, h_pos, v_pos } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::FitBox {
                        h_pos: *h_pos,
                        v_pos: *v_pos,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutCanvas { id } => {
                let mut node = RcNode::new(*id, RcNodeKind::Canvas);
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutCanvasContent { id } => {
                let resolved_parent = self.enclosing_component_id.or_else(|| {
                    parent_layout.as_ref().map(|parent| {
                        self.content_parent_ids
                            .get(&parent.component_id)
                            .copied()
                            .unwrap_or(parent.component_id)
                    })
                });
                if let Some(resolved_parent) = resolved_parent {
                    self.content_parent_ids.insert(*id, resolved_parent);
                }
                let mut node = RcNode::new(*id, RcNodeKind::CanvasContent);
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutText { id, props } => {
                let mut node = RcNode::new(*id, RcNodeKind::Text(props.clone()));
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::CoreText { text_id, style } => {
                let (comp_id, props) = self.resolve_core_text(*text_id, style);
                let mut node = RcNode::new(comp_id, RcNodeKind::Text(props));
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutImage {
                id,
                bitmap_id,
                scale_type,
                alpha,
            } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::Image {
                        bitmap_id: *bitmap_id,
                        scale_type: *scale_type,
                        alpha: *alpha,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutCustom { id, config_id } => {
                let mut node = RcNode::new(
                    *id,
                    RcNodeKind::Custom {
                        config_id: *config_id,
                    },
                );
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            RawOp::LayoutRcDoc { id, url_id } => {
                let mut node = RcNode::new(*id, RcNodeKind::RcDoc { url_id: *url_id });
                node.theme_filter = *theme_filter;
                self.populate_layout_node(
                    &mut node,
                    children,
                    *theme_filter,
                    cond_prefix,
                    cond_sibling,
                    parent_cond_uid,
                    eval_out,
                );
                self.attach_layout_node(node, parent_layout);
            }
            // Modifier action containers
            RawOp::ModifierClick => {
                let actions = self.lower_action_children(children);
                if let Some(node) = parent_layout {
                    node.modifiers.push(RcModifier::Click { actions });
                }
            }
            RawOp::ModifierMultiClick(click_type) => {
                let actions = self.lower_action_children(children);
                if let Some(node) = parent_layout {
                    node.modifiers.push(RcModifier::MultiClick {
                        click_type: *click_type,
                        actions,
                    });
                }
            }
            RawOp::ModifierTouchDown => {
                let actions = self.lower_action_children(children);
                if let Some(node) = parent_layout {
                    node.modifiers.push(RcModifier::TouchDown { actions });
                }
            }
            RawOp::ModifierTouchUp => {
                let actions = self.lower_action_children(children);
                if let Some(node) = parent_layout {
                    node.modifiers.push(RcModifier::TouchUp { actions });
                }
            }
            RawOp::ModifierTouchCancel => {
                let actions = self.lower_action_children(children);
                if let Some(node) = parent_layout {
                    node.modifiers.push(RcModifier::TouchCancel { actions });
                }
            }
            RawOp::ModifierScroll(scroll_mod) => {
                if let Some(node) = parent_layout.as_deref_mut() {
                    node.modifiers.push(scroll_mod.clone());
                }
                let mut local_theme = *theme_filter;
                for c in children {
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        parent_layout.as_deref_mut(),
                        eval_out,
                        draw_out,
                        None,
                    );
                }
            }
            RawOp::RunAction => {
                let actions = self.lower_action_children(children);
                if !actions.is_empty() {
                    eval_out.push(RcEvalOp::RunAction {
                        actions: actions.clone(),
                    });
                    draw_out.push(RcDrawCommand::RunAction { actions });
                }
            }
            RawOp::CanvasOperations => {
                let mut local_theme = *theme_filter;
                for c in children {
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        parent_layout.as_deref_mut(),
                        eval_out,
                        draw_out,
                        None,
                    );
                }
            }
            RawOp::LayoutCompute {
                compute_type,
                bounds_id,
                animate_changes,
            } => {
                let mut ops = Vec::new();
                let mut dummy_draws = Vec::new();
                let mut local_theme = *theme_filter;
                for c in children {
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        None,
                        &mut ops,
                        &mut dummy_draws,
                        None,
                    );
                }
                if let Some(node) = parent_layout {
                    node.layout_computes.push(RcLayoutCompute {
                        compute_type: *compute_type,
                        bounds_id: *bounds_id,
                        animate_changes: *animate_changes,
                        ops,
                    });
                }
            }
            RawOp::Conditional {
                cond_type,
                left,
                right,
            } => {
                let sib_idx = *cond_sibling;
                *cond_sibling += 1;
                let (uid, path) = self.alloc_cond(
                    cond_prefix,
                    sib_idx,
                    parent_cond_uid,
                    *cond_type,
                    *left,
                    *right,
                    children.len(),
                );
                let mut child_eval = Vec::new();
                let mut child_draws = Vec::new();
                let mut child_cond_sib = 0usize;
                let mut local_theme = *theme_filter;
                let mut guarded_layout_children = Vec::new();
                let mut temp_holder = RcNode::new(0, RcNodeKind::Content);
                for c in children {
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        &path,
                        &mut child_cond_sib,
                        Some(uid),
                        if parent_layout.is_some() {
                            Some(&mut temp_holder)
                        } else {
                            None
                        },
                        &mut child_eval,
                        &mut child_draws,
                        None,
                    );
                }
                if let Some(parent) = parent_layout {
                    for mut child_node in temp_holder.children {
                        child_node.conditional_guard = Some((uid, *cond_type, *left, *right));
                        guarded_layout_children.push(child_node);
                    }
                    parent.children.extend(guarded_layout_children);
                }
                if !child_eval.is_empty() || child_draws.is_empty() {
                    eval_out.push(RcEvalOp::Conditional {
                        uid,
                        cond_type: *cond_type,
                        left: *left,
                        right: *right,
                        body: child_eval,
                    });
                }
                if !child_draws.is_empty() {
                    draw_out.push(RcDrawCommand::Conditional {
                        uid,
                        cond_type: *cond_type,
                        left: *left,
                        right: *right,
                        body: child_draws,
                    });
                }
            }
            RawOp::Loop {
                index_id,
                from,
                step,
                until,
            } => {
                let mut body_eval = Vec::new();
                let mut body_draws = Vec::new();
                let mut local_theme = *theme_filter;
                for c in children {
                    let prev_eval_len = body_eval.len();
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        None,
                        &mut body_eval,
                        &mut body_draws,
                        None,
                    );
                    // Inline eval ops into draw stream if this loop draws, so per-iteration
                    // expressions/text ops run before draws inside the loop.
                    for new_eval in &body_eval[prev_eval_len..] {
                        body_draws.push(RcDrawCommand::EvalOp(Box::new(new_eval.clone())));
                    }
                }
                if !body_eval.is_empty() {
                    eval_out.push(RcEvalOp::Loop {
                        index_id: *index_id,
                        from: *from,
                        step: *step,
                        until: *until,
                        body: body_eval,
                    });
                }
                if !body_draws.is_empty() {
                    draw_out.push(RcDrawCommand::Loop {
                        index_id: *index_id,
                        from: *from,
                        step: *step,
                        until: *until,
                        body: body_draws,
                    });
                }
            }
            RawOp::ImpulseStart { duration, start_at } => {
                let uid = self.alloc_impulse(*duration, *start_at);
                let mut init_eval = Vec::new();
                let mut init_draws = Vec::new();
                let mut process_eval = Vec::new();
                let mut process_draws = Vec::new();
                let mut local_theme = *theme_filter;
                for c in children {
                    if let LinkedNode::Container {
                        op: child_op,
                        children: proc_children,
                    } = c
                        && matches!(child_op.payload, RawOp::ImpulseProcess)
                    {
                        for pc in proc_children {
                            let prev = process_eval.len();
                            self.lower_node_into(
                                pc,
                                &mut local_theme,
                                cond_prefix,
                                cond_sibling,
                                parent_cond_uid,
                                None,
                                &mut process_eval,
                                &mut process_draws,
                                None,
                            );
                            for ev in &process_eval[prev..] {
                                process_draws.push(RcDrawCommand::EvalOp(Box::new(ev.clone())));
                            }
                        }
                    } else {
                        let prev = init_eval.len();
                        self.lower_node_into(
                            c,
                            &mut local_theme,
                            cond_prefix,
                            cond_sibling,
                            parent_cond_uid,
                            None,
                            &mut init_eval,
                            &mut init_draws,
                            None,
                        );
                        for ev in &init_eval[prev..] {
                            init_draws.push(RcDrawCommand::EvalOp(Box::new(ev.clone())));
                        }
                    }
                }
                eval_out.push(RcEvalOp::Impulse {
                    uid,
                    duration: *duration,
                    start_at: *start_at,
                    init_ops: init_eval,
                    process_ops: process_eval,
                });
                if !init_draws.is_empty() || !process_draws.is_empty() {
                    draw_out.push(RcDrawCommand::Impulse {
                        uid,
                        duration: *duration,
                        start_at: *start_at,
                        init_cmds: init_draws,
                        process_cmds: process_draws,
                    });
                }
            }
            RawOp::ImpulseProcess => {
                let mut local_theme = *theme_filter;
                for c in children {
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        parent_layout.as_deref_mut(),
                        eval_out,
                        draw_out,
                        None,
                    );
                }
            }
            RawOp::ParticleLoop(spec) => {
                let mut body_eval = Vec::new();
                let mut body_draws = Vec::new();
                let mut local_theme = *theme_filter;
                for c in children {
                    let prev = body_eval.len();
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        None,
                        &mut body_eval,
                        &mut body_draws,
                        None,
                    );
                    for ev in &body_eval[prev..] {
                        body_draws.push(RcDrawCommand::EvalOp(Box::new(ev.clone())));
                    }
                }
                if !body_draws.is_empty() || parent_layout.is_some() {
                    draw_out.push(RcDrawCommand::ParticleLoop {
                        spec: spec.clone(),
                        body: body_draws,
                    });
                } else {
                    eval_out.push(RcEvalOp::ParticleLoop {
                        spec: spec.clone(),
                        body: body_eval,
                    });
                }
            }
            RawOp::ParticleCompare(spec) => {
                let mut body_eval = Vec::new();
                let mut body_draws = Vec::new();
                let mut local_theme = *theme_filter;
                for c in children {
                    let prev = body_eval.len();
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        None,
                        &mut body_eval,
                        &mut body_draws,
                        None,
                    );
                    for ev in &body_eval[prev..] {
                        body_draws.push(RcDrawCommand::EvalOp(Box::new(ev.clone())));
                    }
                }
                if !body_draws.is_empty() || parent_layout.is_some() {
                    draw_out.push(RcDrawCommand::ParticleCompare {
                        spec: spec.clone(),
                        body: body_draws,
                    });
                } else {
                    eval_out.push(RcEvalOp::ParticleCompare {
                        spec: spec.clone(),
                        body: body_eval,
                    });
                }
            }
            RawOp::FunctionDefine { id, arg_ids } => {
                let mut body_eval = Vec::new();
                let mut body_draws = Vec::new();
                let mut local_theme = *theme_filter;
                for c in children {
                    let prev = body_eval.len();
                    self.lower_node_into(
                        c,
                        &mut local_theme,
                        cond_prefix,
                        cond_sibling,
                        parent_cond_uid,
                        None,
                        &mut body_eval,
                        &mut body_draws,
                        None,
                    );
                    for ev in &body_eval[prev..] {
                        body_draws.push(RcDrawCommand::EvalOp(Box::new(ev.clone())));
                    }
                }
                self.functions.insert(
                    *id,
                    RcFunctionDef {
                        id: *id,
                        arg_ids: arg_ids.clone(),
                        body: body_eval,
                        draw_body: body_draws,
                    },
                );
            }
            _ => {}
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn populate_layout_node(
        &mut self,
        node: &mut RcNode,
        children: &[LinkedNode],
        inherited_theme: i32,
        cond_prefix: &str,
        cond_sibling: &mut usize,
        parent_cond_uid: Option<usize>,
        eval_out: &mut Vec<RcEvalOp>,
    ) {
        if let Some(id) = self.pending_layout_animation_id.take() {
            node.layout_animation_id = id;
        }
        let mut local_theme = inherited_theme;
        let mut local_eval = Vec::new();
        let mut local_draws = Vec::new();
        let prev_enclosing = self.enclosing_component_id;
        if !matches!(node.kind, RcNodeKind::Content | RcNodeKind::CanvasContent) {
            self.enclosing_component_id = Some(node.component_id);
        }
        for c in children {
            let prev_eval = local_eval.len();
            self.lower_node_into(
                c,
                &mut local_theme,
                cond_prefix,
                cond_sibling,
                parent_cond_uid,
                Some(node),
                &mut local_eval,
                &mut local_draws,
                None,
            );
            // If this is a canvas/content node and we added inline eval ops alongside draws,
            // mirror them in draw order so canvas draws see updated expressions/texts.
            if matches!(
                node.kind,
                RcNodeKind::Canvas | RcNodeKind::CanvasContent | RcNodeKind::Box { .. }
            ) {
                for ev in &local_eval[prev_eval..] {
                    local_draws.push(RcDrawCommand::EvalOp(Box::new(ev.clone())));
                }
            }
        }
        self.enclosing_component_id = prev_enclosing;
        node.eval_ops.extend(local_eval.clone());
        // Hoist pure state operations from root/content scopes into document-level eval_ops
        // (matching RcPlayerState.applyLayoutContentStateOperations!). When inside a conditional,
        // route into the caller's `eval_out` so the enclosing conditional guards execution.
        if matches!(
            node.kind,
            RcNodeKind::Root | RcNodeKind::Content | RcNodeKind::Canvas | RcNodeKind::CanvasContent
        ) {
            if parent_cond_uid.is_some() {
                eval_out.extend(local_eval);
            } else {
                self.eval_ops.extend(local_eval);
            }
        } else {
            eval_out.extend(filter_property_lookup_eval_ops(
                &local_eval,
                inherited_theme,
            ));
        }
        node.draw_commands.extend(local_draws);
    }

    fn attach_layout_node(&mut self, node: RcNode, parent_layout: Option<&mut RcNode>) {
        if let Some(parent) = parent_layout {
            parent.children.push(node);
        } else if self.root.is_none() {
            self.root = Some(node);
        } else if let Some(ref mut r) = self.root {
            r.children.push(node);
        }
    }

    fn lower_action_children(&mut self, children: &[LinkedNode]) -> Vec<RcAction> {
        let mut actions = Vec::new();
        let mut dummy_eval = Vec::new();
        let mut dummy_draws = Vec::new();
        let mut theme = -1;
        let mut cond_sib = 0;
        for c in children {
            self.lower_node_into(
                c,
                &mut theme,
                "",
                &mut cond_sib,
                None,
                None,
                &mut dummy_eval,
                &mut dummy_draws,
                Some(&mut actions),
            );
        }
        actions
    }

    fn resolve_core_text(&self, text_id: i32, own: &RawTextStyle) -> (i32, RcTextProps) {
        let mut merged = RawTextStyle::default();
        if let Some(&style_id) = own.ints.get(&text_prop::TEXT_STYLE_ID)
            && style_id != -1
            && let Some(parent_style) = self.text_styles.get(&style_id)
        {
            merged = parent_style.clone();
        }
        merged.ints.extend(own.ints.iter().map(|(&k, &v)| (k, v)));
        merged
            .floats
            .extend(own.floats.iter().map(|(&k, &v)| (k, v)));
        merged.bools.extend(own.bools.iter().map(|(&k, &v)| (k, v)));

        let comp_id = merged
            .ints
            .get(&text_prop::COMPONENT_ID)
            .copied()
            .unwrap_or(-1);
        let mut props = RcTextProps {
            is_core_text: true,
            text_id,
            ..Default::default()
        };
        if let Some(&c) = merged.ints.get(&text_prop::COLOR) {
            props.color_argb = c as u32;
        }
        if let Some(&cid) = merged.ints.get(&text_prop::COLOR_ID)
            && cid >= 0
        {
            props.color_id = Some(cid);
        }
        if let Some(&fs) = merged.floats.get(&text_prop::FONT_SIZE) {
            props.font_size = fs;
        }
        if let Some(&style) = merged.ints.get(&text_prop::FONT_STYLE) {
            props.font_style = style;
        }
        if let Some(&fw) = merged.floats.get(&text_prop::FONT_WEIGHT) {
            props.font_weight = fw;
        }
        if let Some(&ff) = merged.ints.get(&text_prop::FONT_FAMILY) {
            props.font_family_id = ff;
        }
        if let Some(&ta) = merged.ints.get(&text_prop::TEXT_ALIGN) {
            props.text_align = ta;
        }
        if let Some(&ov) = merged.ints.get(&text_prop::OVERFLOW) {
            props.overflow = ov;
        }
        if let Some(&ml) = merged.ints.get(&text_prop::MAX_LINES)
            && ml > 0
        {
            props.max_lines = ml;
        }
        props.letter_spacing = merged.floats.get(&text_prop::LETTER_SPACING).copied();
        props.line_height_add = merged.floats.get(&text_prop::LINE_HEIGHT_ADD).copied();
        props.line_height_mult = merged
            .floats
            .get(&text_prop::LINE_HEIGHT_MULTIPLIER)
            .copied();
        props.underline = merged
            .bools
            .get(&text_prop::UNDERLINE)
            .copied()
            .unwrap_or(false);
        props.strikethrough = merged
            .bools
            .get(&text_prop::STRIKETHROUGH)
            .copied()
            .unwrap_or(false);
        props.autosize = merged
            .bools
            .get(&text_prop::AUTOSIZE)
            .copied()
            .unwrap_or(false);
        props.min_font_size = merged.floats.get(&text_prop::MIN_FONT_SIZE).copied();
        props.max_font_size = merged.floats.get(&text_prop::MAX_FONT_SIZE).copied();
        (comp_id, props)
    }

    fn finish(self) -> RcDocument {
        let final_root = match (self.root, self.implicit_canvas) {
            (Some(mut r_node), Some(canvas)) => {
                r_node.children.insert(0, canvas);
                r_node
            }
            (Some(r_node), None) => r_node,
            (None, Some(canvas)) => {
                let mut r_node = RcNode::new(0, RcNodeKind::Root);
                r_node.children.push(canvas);
                r_node
            }
            (None, None) => RcNode::new(0, RcNodeKind::Root),
        };
        RcDocument {
            header: self.header,
            root: final_root,
            texts: self.texts,
            floats: self.floats,
            integers: self.integers,
            booleans: self.booleans,
            longs: self.longs,
            colors: self.colors,
            dark_colors: self.dark_colors,
            named_variables: self.named_variables,
            float_expressions: self.float_expressions,
            int_expressions: self.int_expressions,
            color_expressions: self.color_expressions,
            color_attributes: self.color_attributes,
            text_ops: self.text_ops,
            id_lists: self.id_lists,
            id_maps: self.id_maps,
            float_lists: self.float_lists,
            dynamic_float_list_ids: self.dynamic_float_list_ids,
            bitmaps: self.bitmaps,
            fonts: self.fonts,
            bitmap_fonts: self.bitmap_fonts,
            binary_data: self.binary_data,
            rc_doc_mappings: self.rc_doc_mappings,
            paths: self.paths,
            matrices: self.matrices,
            meshes_2d: self.meshes_2d,
            sounds: self.sounds,
            sound_expressions: self.sound_expressions,
            shaders: self.shaders,
            particle_defines: self.particle_defines,
            functions: self.functions,
            touch_expressions: self.touch_expressions,
            click_areas: self.click_areas,
            component_values: self.component_values,
            vector_expressions: self.vector_expressions,
            root_content_behavior: self.root_content_behavior,
            eval_ops: self.eval_ops,
            raw_opcodes: self.raw_opcodes,
            linked_op_count: self.linked_op_count,
            drawn_component_names: self.drawn_component_names,
            animation_specs: self.animation_specs,
            impulse_records: self.impulse_records,
            semantics_records: self.semantics_records,
            declared_path_ids: self.declared_path_ids,
            declared_tween_ids: self.declared_tween_ids,
            component_bindings: self.component_bindings,
            conditional_tree: self.conditional_tree,
            operation_count: self.operation_count,
            property_bundles: self.property_bundles,
            content_parent_ids: self.content_parent_ids,
            unsupported_ops: Vec::new(),
            uses_moving_system_vars: self.uses_moving_system_vars,
            has_3d: self.has_3d,
            three_d_draw_count: self.three_d_draw_count,
            three_d_mesh_count: self.three_d_mesh_count,
        }
    }
}

fn filter_property_lookup_eval_ops(ops: &[RcEvalOp], inherited_theme: i32) -> Vec<RcEvalOp> {
    let mut out = Vec::new();
    let mut cur_theme = inherited_theme;
    let mut emitted_theme = inherited_theme;
    for op in ops {
        match op {
            RcEvalOp::Theme(t) => cur_theme = *t,
            RcEvalOp::PropertyBundleLookup { .. } => {
                if cur_theme != emitted_theme {
                    out.push(RcEvalOp::Theme(cur_theme));
                    emitted_theme = cur_theme;
                }
                out.push(op.clone());
            }
            RcEvalOp::Conditional {
                uid,
                cond_type,
                left,
                right,
                body,
            } => {
                let filtered = filter_property_lookup_eval_ops(body, cur_theme);
                if !filtered.is_empty() {
                    if cur_theme != emitted_theme {
                        out.push(RcEvalOp::Theme(cur_theme));
                        emitted_theme = cur_theme;
                    }
                    out.push(RcEvalOp::Conditional {
                        uid: *uid,
                        cond_type: *cond_type,
                        left: *left,
                        right: *right,
                        body: filtered,
                    });
                }
            }
            _ => {}
        }
    }
    if emitted_theme != inherited_theme {
        out.push(RcEvalOp::Theme(inherited_theme));
    }
    out
}

// ---------------------------------------------------------------------------
// Draft 3D extension decoding
// ---------------------------------------------------------------------------

const MAX_3D_INDICES: usize = 600_000;
const MAX_3D_VERT_FLOATS: usize = 3 * 200_000;
const MAX_3D_LIGHTS: usize = 32;
const MAX_3D_CHANNELS: usize = 8;
const MAX_3D_EXPRESSION: usize = 4096;
const MAX_3D_GROUP: usize = 8;
const MAX_3D_VECTOR_PROGRAM: usize = 512;

fn read_3d_words(
    r: &mut WireReader<'_>,
    field: &str,
    max: usize,
) -> Result<Vec<FloatWord>, WireError> {
    let count = r.read_count(field, max)?;
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        out.push(r.read_float_word(field)?);
    }
    Ok(out)
}

fn read_3d_literal_floats(
    r: &mut WireReader<'_>,
    field: &str,
    count: usize,
) -> Result<Vec<f32>, WireError> {
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        out.push(f32::from_bits(r.read_u32(field)?));
    }
    Ok(out)
}

fn read_3d_group(r: &mut WireReader<'_>, field: &str) -> Result<Vec<Vec<FloatWord>>, WireError> {
    let count = r.read_count(field, MAX_3D_GROUP)?;
    let mut out = Vec::with_capacity(count);
    for _ in 0..count {
        out.push(read_3d_words(r, field, MAX_3D_EXPRESSION)?);
    }
    Ok(out)
}

fn decode_3d_command(op: u8, r: &mut WireReader<'_>) -> Result<Rc3DCommand, WireError> {
    match op {
        opcode3d::DEFINE_MESH_3D => {
            let id = r.read_declared_id("mesh3d.id")?;
            let index_count = r.read_count("mesh3d.indices", MAX_3D_INDICES)?;
            if !index_count.is_multiple_of(3) {
                return Err(r.malformed(format!(
                    "DefineMesh3D index count {index_count} is not a multiple of 3"
                )));
            }
            let mut indices = Vec::with_capacity(index_count);
            for _ in 0..index_count {
                indices.push(r.read_i32("mesh3d.index")?);
            }
            let vert_count = r.read_count("mesh3d.verts", MAX_3D_VERT_FLOATS)?;
            if !vert_count.is_multiple_of(3) {
                return Err(r.malformed(format!(
                    "DefineMesh3D vertex float count {vert_count} is not xyz triples"
                )));
            }
            let verts = read_3d_literal_floats(r, "mesh3d.verts", vert_count)?;
            let normal_count = r.read_count("mesh3d.normals", MAX_3D_VERT_FLOATS)?;
            if normal_count != 0 && normal_count != vert_count {
                return Err(r.malformed(format!(
                    "DefineMesh3D normals ({normal_count}) do not match vertices ({vert_count})"
                )));
            }
            let normals = read_3d_literal_floats(r, "mesh3d.normals", normal_count)?;
            let uv_count = r.read_count("mesh3d.uv", MAX_3D_VERT_FLOATS)?;
            let expected_uv = (vert_count / 3) * 2;
            if uv_count != 0 && uv_count != expected_uv {
                return Err(r.malformed(format!(
                    "DefineMesh3D UV ({uv_count}) does not match {} vertices",
                    vert_count / 3
                )));
            }
            let uv = read_3d_literal_floats(r, "mesh3d.uv", uv_count)?;
            let max_vertex = (vert_count / 3) as i32;
            for &idx in &indices {
                if idx < 0 || idx >= max_vertex {
                    return Err(r.malformed(format!(
                        "DefineMesh3D index {idx} out of range 0..{max_vertex}"
                    )));
                }
            }
            Ok(Rc3DCommand::DefineMesh {
                id,
                indices,
                verts,
                normals,
                uv,
            })
        }
        opcode3d::SET_CAMERA_3D => Ok(Rc3DCommand::SetCamera {
            projection: r.read_i32("cam3d.projection")?,
            proj_params: read_3d_words(r, "cam3d.proj_params", 16)?,
            view_params: read_3d_words(r, "cam3d.view_params", 16)?,
        }),
        opcode3d::MATRIX_3D_OP => Ok(Rc3DCommand::MatrixOp {
            sub: r.read_i32("mat3d.sub")?,
            args: read_3d_words(r, "mat3d.args", 16)?,
        }),
        opcode3d::DRAW_MESH_3D => Ok(Rc3DCommand::DrawMesh {
            mesh_id: r.read_id("draw3d.mesh_id")?,
            mode: r.read_i32("draw3d.mode")?,
            paint: RcPaint::default(),
        }),
        opcode3d::PAINT_3D_STATE => Ok(Rc3DCommand::PaintState {
            sub: r.read_i32("paint3d.sub")?,
            params: read_3d_words(r, "paint3d.params", 8)?,
        }),
        opcode3d::SET_LIGHTS_3D => {
            let count = r.read_count("lights3d.count", MAX_3D_LIGHTS)?;
            let mut types = Vec::with_capacity(count);
            let mut colors = Vec::with_capacity(count);
            for _ in 0..count {
                types.push(r.read_i32("lights3d.type")?);
                colors.push(r.read_u32("lights3d.color")?);
            }
            let params = read_3d_words(r, "lights3d.params", MAX_3D_LIGHTS * 4)?;
            Ok(Rc3DCommand::SetLights {
                types,
                colors,
                params,
            })
        }
        opcode3d::VECTOR_EXPRESSION => {
            let id = r.read_declared_id("vec_expr.id")?;
            let dimension = r.read_u8("vec_expr.dimension")?;
            if !(1..=4).contains(&dimension) {
                return Err(r.malformed(format!(
                    "VectorExpression dimension {dimension} is not in 1..=4"
                )));
            }
            let flags = r.read_u8("vec_expr.flags")?;
            let length = r.read_u16("vec_expr.length")? as usize;
            if length > MAX_3D_VECTOR_PROGRAM {
                return Err(r.malformed(format!(
                    "VectorExpression program length {length} exceeds {MAX_3D_VECTOR_PROGRAM}"
                )));
            }
            let mut program = Vec::with_capacity(length);
            for _ in 0..length {
                program.push(r.read_float_word("vec_expr.word")?);
            }
            Ok(Rc3DCommand::VectorExpression {
                id,
                dimension,
                flags,
                program,
            })
        }
        opcode3d::MESH_EXPRESSION_3D => {
            let id = r.read_declared_id("mesh_expr.id")?;
            let surface_type = r.read_i32("mesh_expr.type")?;
            let flags = r.read_i32("mesh_expr.flags")?;
            let params = read_3d_words(r, "mesh_expr.params", MAX_3D_EXPRESSION)?;
            let position = read_3d_group(r, "mesh_expr.position")?;
            let normal = read_3d_group(r, "mesh_expr.normal")?;
            let uv = read_3d_group(r, "mesh_expr.uv")?;
            let needed = match surface_type {
                three_d::SURFACE_HEIGHT_FIELD => 8,
                three_d::SURFACE_SPHERE => 3,
                three_d::SURFACE_CYLINDER => 4,
                _ => 6,
            };
            if params.len() < needed {
                return Err(r.malformed(format!(
                    "MeshExpression3D surface type {surface_type} needs {needed} params, got {}",
                    params.len()
                )));
            }
            let positions = if (1..=3).contains(&surface_type) {
                1
            } else {
                3
            };
            if position.len() < positions {
                return Err(r.malformed(format!(
                    "MeshExpression3D surface type {surface_type} needs {positions} position expressions, got {}",
                    position.len()
                )));
            }
            Ok(Rc3DCommand::MeshExpression {
                id,
                surface_type,
                flags,
                params,
                position,
                normal,
                uv,
            })
        }
        opcode3d::SET_TEXTURE_3D => Ok(Rc3DCommand::SetTexture {
            bitmap_id: r.read_id("tex3d.bitmap_id")?,
        }),
        opcode3d::MESH_PRIMITIVE_3D => {
            let id = r.read_declared_id("prim3d.id")?;
            let prim_type = r.read_i32("prim3d.type")?;
            let segments = r.read_float_word("prim3d.segments")?;
            let flags = r.read_i32("prim3d.flags")?;
            let ch_count = r.read_count("prim3d.channels", MAX_3D_CHANNELS)?;
            let mut channels = Vec::with_capacity(ch_count);
            for _ in 0..ch_count {
                channels.push(read_3d_words(r, "prim3d.channel", MAX_3D_VERT_FLOATS)?);
            }
            Ok(Rc3DCommand::MeshPrimitive {
                id,
                prim_type,
                segments,
                flags,
                channels,
            })
        }
        _ => unreachable!(),
    }
}

fn decode_header(
    r: &mut WireReader<'_>,
    default_measure_version: i32,
) -> Result<RcHeader, WireError> {
    let encoded_major = r.read_u32("header.major")?;
    let minor = r.read_i32("header.minor")?;
    let patch = r.read_i32("header.patch")?;

    if encoded_major < 0x10000 {
        let width = r.read_i32("header.width")?;
        let height = r.read_i32("header.height")?;
        let _caps = r.read_i64("header.capabilities")?;
        Ok(RcHeader {
            major: encoded_major as i32,
            minor,
            patch,
            width: width.max(1),
            height: height.max(1),
            density_at_generation: 1.0,
            density_behavior: density_behavior::LEGACY,
            modern: false,
            measure_version: default_measure_version,
        })
    } else {
        if (encoded_major & 0xffff_0000) != HEADER_MAGIC {
            return Err(r.malformed(format!(
                "invalid modern header magic: 0x{:08x}",
                encoded_major & 0xffff_0000
            )));
        }
        let major = (encoded_major & 0xffff) as i32;
        let prop_count = r.read_count("header.properties", 2_000)?;
        let mut width: Option<i32> = None;
        let mut height: Option<i32> = None;
        let mut density = 1.0f32;
        let mut density_behavior = density_behavior::LEGACY;
        let mut measure_version = default_measure_version;

        for _ in 0..prop_count {
            let tag = r.read_u16("header.prop.tag")?;
            let item_len = r.read_u16("header.prop.len")? as usize;
            let ty = tag >> 10;
            let key = tag & 0x03ff;
            match ty {
                0 => {
                    if item_len != 4 {
                        return Err(r.malformed("invalid int header property length"));
                    }
                    let v = r.read_i32("header.prop.int")?;
                    match key {
                        header_key::DOC_WIDTH => width = Some(v),
                        header_key::DOC_HEIGHT => height = Some(v),
                        header_key::DENSITY_BEHAVIOR => density_behavior = v,
                        header_key::MEASURE_VERSION => measure_version = v,
                        _ => {}
                    }
                }
                1 => {
                    if item_len != 4 {
                        return Err(r.malformed("invalid float header property length"));
                    }
                    let v = f32::from_bits(r.read_u32("header.prop.float")?);
                    if key == header_key::DENSITY_AT_GENERATION && v.is_finite() && v > 0.0 {
                        density = v;
                    }
                }
                2 => {
                    if item_len != 8 {
                        return Err(r.malformed("invalid long header property length"));
                    }
                    let _ = r.read_i64("header.prop.long")?;
                }
                3 => {
                    if item_len < 4 {
                        return Err(r.malformed("invalid string header property length"));
                    }
                    let _ = r.read_utf8("header.prop.str")?;
                }
                _ => return Err(r.malformed(format!("unknown header property type {ty}"))),
            }
        }

        Ok(RcHeader {
            major,
            minor,
            patch,
            width: width.unwrap_or(320).max(1),
            height: height.unwrap_or(240).max(1),
            density_at_generation: density,
            density_behavior,
            modern: true,
            measure_version,
        })
    }
}

fn read_text_style_properties(r: &mut WireReader<'_>) -> Result<RawTextStyle, WireError> {
    let count = r.read_u16("text_style.count")? as usize;
    if count > 26 {
        return Err(r.malformed(format!("invalid text property count {count}")));
    }
    let mut style = RawTextStyle::default();
    for _ in 0..count {
        let id = r.read_u8("text_style.prop.id")?;
        match id {
            text_prop::COMPONENT_ID | text_prop::ANIMATION_ID => {
                let v = r.read_declared_id("text_style.prop.id")?;
                style.ints.insert(id, v);
            }
            text_prop::COLOR_ID | text_prop::FONT_FAMILY | text_prop::TEXT_STYLE_ID => {
                let v = r.read_id("text_style.prop.ref")?;
                style.ints.insert(id, v);
            }
            3 | 6 | 9 | 10 | 11 | 15 | 16 | 17 | 23 => {
                let v = r.read_i32("text_style.prop.int")?;
                style.ints.insert(id, v);
            }
            5 | 7 | 12 | 13 | 14 | 25 | 26 => {
                let v = r.read_float_word("text_style.prop.float")?;
                style.floats.insert(id, v);
            }
            18 | 19 | 22 => {
                let v = r.read_bool("text_style.prop.bool")?;
                style.bools.insert(id, v);
            }
            20 => {
                let n = r.read_u16("text_style.axis.count")? as usize;
                for _ in 0..n {
                    let _ = r.read_i32("text_style.axis.tag")?;
                }
            }
            21 => {
                let n = r.read_u16("text_style.axis_val.count")? as usize;
                for _ in 0..n {
                    let _ = r.read_float_word("text_style.axis.val")?;
                }
            }
            _ => return Err(r.malformed(format!("unknown CoreText property id {id}"))),
        }
    }
    Ok(style)
}

fn apply_paint_bundle(words: &[i32], paint: &mut RcPaint) -> Result<(), WireError> {
    let mut i = 0;
    while i < words.len() {
        let cmd = words[i] as u32;
        i += 1;
        let ty = cmd & 0xffff;
        let hi = cmd >> 16;

        if ty == paint_cmd::GRADIENT {
            if i >= words.len() {
                break;
            }
            let meta = words[i] as u32;
            let color_count = (meta & 0xff) as usize;
            let color_register = (meta >> 16) & 0xffff;
            if i + 1 + color_count >= words.len() {
                break;
            }
            let stop_count = words[i + 1 + color_count].max(0) as usize;
            let coord_count = match hi {
                0 => 4, // linear
                1 => 3, // radial
                _ => 2, // sweep
            };
            let has_tile = hi == 0 || hi == 1;
            let arg_count = 1 + color_count + 1 + stop_count + coord_count + usize::from(has_tile);
            if i + arg_count > words.len() {
                break;
            }
            let color_words = words[i + 1..i + 1 + color_count].to_vec();
            let stop_start = i + 2 + color_count;
            let stop_words = words[stop_start..stop_start + stop_count]
                .iter()
                .map(|&w| FloatWord(w as u32))
                .collect();
            let coord_start = stop_start + stop_count;
            let coord_words = words[coord_start..coord_start + coord_count]
                .iter()
                .map(|&w| FloatWord(w as u32))
                .collect();
            let tile_mode = if has_tile {
                words[coord_start + coord_count]
            } else {
                0
            };
            paint.gradient = Some(RcGradient {
                kind: hi,
                color_words,
                color_register,
                stop_words,
                coord_words,
                tile_mode,
            });
            paint.shader_id = None;
            i += arg_count;
            continue;
        }

        let arg_count = match ty {
            paint_cmd::TEXT_SIZE
            | paint_cmd::COLOR
            | paint_cmd::STROKE_WIDTH
            | paint_cmd::SHADER
            | paint_cmd::ALPHA
            | paint_cmd::COLOR_FILTER
            | paint_cmd::TYPEFACE
            | paint_cmd::COLOR_ID
            | paint_cmd::COLOR_FILTER_ID
            | paint_cmd::SHADER_MATRIX
            | paint_cmd::STROKE_MITER
            | paint_cmd::FALLBACK_TYPEFACE => 1,
            paint_cmd::TEXTURE => 3,
            paint_cmd::STROKE_CAP
            | paint_cmd::STYLE
            | paint_cmd::IMAGE_FILTER_QUALITY
            | paint_cmd::ANTI_ALIAS
            | paint_cmd::STROKE_JOIN
            | paint_cmd::FILTER_BITMAP
            | paint_cmd::BLEND_MODE
            | paint_cmd::CLEAR_COLOR_FILTER => 0,
            paint_cmd::FONT_AXIS => (hi as usize) * 2,
            paint_cmd::PATH_EFFECT => hi as usize,
            _ => break,
        };
        if i + arg_count > words.len() {
            break;
        }
        match ty {
            paint_cmd::TEXT_SIZE => paint.text_size = FloatWord(words[i] as u32),
            paint_cmd::COLOR => {
                paint.color_argb = words[i] as u32;
                paint.color_id = None;
                paint.gradient = None;
            }
            paint_cmd::COLOR_ID => {
                paint.color_id = Some(words[i]);
                paint.gradient = None;
            }
            paint_cmd::SHADER => {
                paint.shader_id = if words[i] == 0 { None } else { Some(words[i]) };
            }
            paint_cmd::STROKE_WIDTH => paint.stroke_width = FloatWord(words[i] as u32),
            paint_cmd::STROKE_CAP => paint.stroke_cap = hi,
            paint_cmd::STROKE_JOIN => paint.stroke_join = hi,
            paint_cmd::STROKE_MITER => paint.stroke_miter = FloatWord(words[i] as u32),
            paint_cmd::STYLE => paint.style = hi,
            paint_cmd::ALPHA => paint.alpha = FloatWord(words[i] as u32),
            paint_cmd::TEXTURE => {
                paint.gradient = None;
            }
            _ => {}
        }
        i += arg_count;
    }
    Ok(())
}

fn unpack_long_id(v: i64) -> i32 {
    let u = v as u64;
    if (0x1_0000_0000..=0x1_003f_ffff).contains(&u) {
        (u - 0x1_0000_0000) as i32
    } else {
        v as i32
    }
}

#[cfg(test)]
mod paint_bundle_tests {
    use super::*;
    use crate::wire::{stroke_cap, stroke_join};

    #[test]
    fn a_paint_bundle_carries_its_stroke_cap_join_and_miter() {
        let words = [
            (paint_cmd::STROKE_CAP | (stroke_cap::ROUND << 16)) as i32,
            (paint_cmd::STROKE_JOIN | (stroke_join::BEVEL << 16)) as i32,
            paint_cmd::STROKE_MITER as i32,
            7.5f32.to_bits() as i32,
        ];
        let mut paint = RcPaint::default();
        apply_paint_bundle(&words, &mut paint).unwrap();
        assert_eq!(paint.stroke_cap, stroke_cap::ROUND);
        assert_eq!(paint.stroke_join, stroke_join::BEVEL);
        assert_eq!(paint.stroke_miter.as_literal_f32(), Some(7.5));
    }
}
