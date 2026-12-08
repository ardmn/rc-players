package ee.schimke.composeai.rcplayer.protocol

// Transcribed from AndroidX remote-core `Operations.java` (the per-API-level and per-profile
// operation sets) at 1.0.0-alpha25 (its `-sources.jar`; androidx-main `72d1b1f9e0a`, 2026-11-27),
// and remote-creation-android 1.0.0-alpha19 `RcPlatformProfiles.java` (the Wear widgets
// allow-list). Same order as the source so a diff against a newer release is a line-for-line read.
// [RcProfileOperations.of] combines them exactly as `Operations.getOperations(apiLevel, profiles)`
// does, and `:rc-player-edit`'s `RcAndroidxProfileTablesTest` pins the result for every
// combination AndroidX's own `OperationsProfilesTest` pins.

/**
 * The operations a player built from AndroidX's own tables decodes: `remote-core`'s
 * `Operations.getOperations`. A document's reader (`:rc-player-edit`'s `RcTargetProfile`) and its
 * writer (`:rc-creation-writer`'s `Profile`) both take their sets from here, so a capture for a
 * player writes what a check for that player accepts.
 */
public object RcProfileOperations {
  /** `RcProfiles.PROFILE_EXPERIMENTAL`. */
  private const val EXPERIMENTAL: Int = 0x1

  /** `RcProfiles.PROFILE_DEPRECATED`. */
  private const val DEPRECATED: Int = 0x2

  /** `RcProfiles.PROFILE_WIDGETS`. */
  private const val WIDGETS: Int = 0x100

  /** `RcProfiles.PROFILE_ANDROIDX`. */
  private const val ANDROIDX: Int = 0x200

  /**
   * `Operations.getOperations(apiLevel, profiles)`: the opcodes a document declaring [apiLevel] and
   * the `RcProfiles` bits [profiles] may hold. Several intersected profiles (`ANDROIDX or WIDGETS`)
   * give the operations every one of them supports.
   */
  public fun of(apiLevel: Int, profiles: Int): Set<Int> {
    if (apiLevel <= 6) return BASE_OPERATIONS + V6_OPERATIONS
    val sets = buildList {
      if (profiles and ANDROIDX != 0) {
        add(
          profileOperations(
            profiles,
            V7_ANDROIDX_OPERATIONS,
            V7_ANDROIDX_EXPERIMENTAL_OPERATIONS,
            V7_ANDROIDX_DEPRECATED_OPERATIONS,
          ),
        )
      }
      if (profiles and WIDGETS != 0) {
        add(
          profileOperations(
            profiles,
            V7_WIDGETS_OPERATIONS,
            V7_WIDGETS_EXPERIMENTAL_OPERATIONS,
            V7_WIDGETS_DEPRECATED_OPERATIONS,
          ),
        )
      }
    }
    val shared = sets.reduceOrNull { left, right -> left intersect right }.orEmpty()
    return BASE_OPERATIONS + shared + V7_BASELINE_OPERATIONS
  }

  /** The Wear widgets (Tiles) allow-list; see [WEAR_WIDGETS_OPERATIONS]. */
  public val WEAR_WIDGETS: Set<Int>
    get() = WEAR_WIDGETS_OPERATIONS

  private fun profileOperations(
    profiles: Int,
    operations: Set<Int>,
    experimental: Set<Int>,
    deprecated: Set<Int>,
  ): Set<Int> = buildSet {
    addAll(operations)
    if (profiles and EXPERIMENTAL != 0) addAll(experimental)
    if (profiles and DEPRECATED != 0) addAll(deprecated)
  }
}

/**
 * AndroidX `Operations.MODIFIER_EVENT_HANDLER` (`EVENT_ACTION` until alpha24, when it became a
 * modifier), which its experimental AndroidX profile decodes. This library has no codec for it
 * (`rc-operations.manifest` lists it `unavailable`), so `RcOpcodes` has no constant; the number is
 * here so the profile is the set AndroidX's player reads.
 */
private const val MODIFIER_EVENT_HANDLER: Int = 100

// 1.0.0-alpha25's additions to the experimental profiles. This library has no codec for the first
// four (`rc-operations.manifest` lists them `unavailable`), and `:rc-player-3d` decodes the 3D ones
// as an extension, so `RcOpcodes` names none of them; the numbers are AndroidX's.
private const val LAYOUT_TEXT_INPUT: Int = 60
private const val MODIFIER_PROPERTY_BUNDLE: Int = 95
private const val PROPERTY_BUNDLE_LOOKUP: Int = 96
private const val MODIFIER_CLIP_PATH: Int = 109
private const val DEFINE_MESH_3D: Int = 110
private const val SET_CAMERA_3D: Int = 111
private const val MATRIX_3D_OP: Int = 112
private const val DRAW_MESH_3D: Int = 113
private const val PAINT_3D_STATE: Int = 114
private const val SET_LIGHTS_3D: Int = 115
private const val VECTOR_EXPRESSION: Int = 116
private const val MESH_EXPRESSION_3D: Int = 117
private const val SET_TEXTURE_3D: Int = 118
private const val MESH_PRIMITIVE_3D: Int = 120

/** The 3D operations both experimental profiles end with. */
private val EXPERIMENTAL_3D_OPERATIONS: List<Int> =
  listOf(
    DEFINE_MESH_3D,
    SET_CAMERA_3D,
    MATRIX_3D_OP,
    DRAW_MESH_3D,
    PAINT_3D_STATE,
    SET_LIGHTS_3D,
    MESH_EXPRESSION_3D,
    SET_TEXTURE_3D,
    MESH_PRIMITIVE_3D,
    VECTOR_EXPRESSION,
  )

/** `populateCommonOperations`: every API level from 6 up. */
internal val BASE_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.HEADER,
    RcOpcodes.DRAW_BITMAP_INT,
    RcOpcodes.DATA_BITMAP,
    RcOpcodes.DATA_BITMAP_FONT,
    RcOpcodes.DATA_TEXT,
    RcOpcodes.THEME,
    RcOpcodes.CLICK_AREA,
    RcOpcodes.ROOT_CONTENT_DESCRIPTION,
    RcOpcodes.DRAW_SECTOR,
    RcOpcodes.DRAW_BITMAP,
    RcOpcodes.DRAW_CIRCLE,
    RcOpcodes.DRAW_LINE,
    RcOpcodes.DRAW_OVAL,
    RcOpcodes.DRAW_PATH,
    RcOpcodes.DRAW_RECT,
    RcOpcodes.DRAW_ROUND_RECT,
    RcOpcodes.DRAW_TEXT_ON_PATH,
    // RcOpcodes.DRAW_TEXT_ON_CIRCLE: AndroidX registers a reader for it, but in no API level's or
    // profile's set, so only the Wear allow-list, which names it, decodes it.
    RcOpcodes.DRAW_TEXT_RUN,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN,
    RcOpcodes.DRAW_TWEEN_PATH,
    RcOpcodes.DATA_PATH,
    RcOpcodes.PAINT_VALUES,
    RcOpcodes.MATRIX_RESTORE,
    RcOpcodes.MATRIX_ROTATE,
    RcOpcodes.MATRIX_SAVE,
    RcOpcodes.MATRIX_SCALE,
    RcOpcodes.MATRIX_SKEW,
    RcOpcodes.MATRIX_TRANSLATE,
    RcOpcodes.CLIP_PATH,
    RcOpcodes.CLIP_RECT,
    RcOpcodes.DATA_FLOAT,
    RcOpcodes.ANIMATED_FLOAT,
    RcOpcodes.DRAW_TEXT_ANCHOR,
    RcOpcodes.COLOR_EXPRESSIONS,
    RcOpcodes.TEXT_FROM_FLOAT,
    RcOpcodes.TEXT_MERGE,
    RcOpcodes.NAMED_VARIABLE,
    RcOpcodes.COLOR_CONSTANT,
    RcOpcodes.DATA_INT,
    RcOpcodes.INTEGER_EXPRESSION,
    RcOpcodes.DATA_BOOLEAN,
    RcOpcodes.ID_MAP,
    RcOpcodes.ID_LIST,
    RcOpcodes.FLOAT_LIST,
    RcOpcodes.DATA_LONG,
    RcOpcodes.DRAW_BITMAP_SCALED,
    RcOpcodes.TEXT_LOOKUP,
    RcOpcodes.TEXT_LOOKUP_INT,
    RcOpcodes.LOOP_START,
    RcOpcodes.COMPONENT_START,
    RcOpcodes.ANIMATION_SPEC,
    RcOpcodes.MODIFIER_WIDTH,
    RcOpcodes.MODIFIER_HEIGHT,
    RcOpcodes.MODIFIER_WIDTH_IN,
    RcOpcodes.MODIFIER_HEIGHT_IN,
    RcOpcodes.MODIFIER_COLLAPSIBLE_PRIORITY,
    RcOpcodes.MODIFIER_PADDING,
    RcOpcodes.MODIFIER_BACKGROUND,
    RcOpcodes.MODIFIER_BORDER,
    RcOpcodes.MODIFIER_ROUNDED_CLIP_RECT,
    RcOpcodes.MODIFIER_CLIP_RECT,
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_TOUCH_DOWN,
    RcOpcodes.MODIFIER_TOUCH_UP,
    RcOpcodes.MODIFIER_TOUCH_CANCEL,
    RcOpcodes.MODIFIER_VISIBILITY,
    RcOpcodes.MODIFIER_OFFSET,
    RcOpcodes.MODIFIER_ZINDEX,
    RcOpcodes.MODIFIER_GRAPHICS_LAYER,
    RcOpcodes.MODIFIER_SCROLL,
    RcOpcodes.MODIFIER_MARQUEE,
    RcOpcodes.MODIFIER_RIPPLE,
    RcOpcodes.MODIFIER_DRAW_CONTENT,
    RcOpcodes.CONTAINER_END,
    RcOpcodes.RUN_ACTION,
    RcOpcodes.HOST_ACTION,
    RcOpcodes.HOST_METADATA_ACTION,
    RcOpcodes.HOST_NAMED_ACTION,
    RcOpcodes.VALUE_INTEGER_CHANGE_ACTION,
    RcOpcodes.VALUE_INTEGER_EXPRESSION_CHANGE_ACTION,
    RcOpcodes.VALUE_STRING_CHANGE_ACTION,
    RcOpcodes.VALUE_FLOAT_CHANGE_ACTION,
    RcOpcodes.VALUE_FLOAT_EXPRESSION_CHANGE_ACTION,
    RcOpcodes.LAYOUT_ROOT,
    RcOpcodes.LAYOUT_CONTENT,
    RcOpcodes.LAYOUT_BOX,
    RcOpcodes.LAYOUT_FIT_BOX,
    RcOpcodes.LAYOUT_COLUMN,
    RcOpcodes.LAYOUT_COLLAPSIBLE_COLUMN,
    RcOpcodes.LAYOUT_ROW,
    RcOpcodes.LAYOUT_COLLAPSIBLE_ROW,
    RcOpcodes.LAYOUT_CANVAS,
    RcOpcodes.LAYOUT_CANVAS_CONTENT,
    RcOpcodes.LAYOUT_TEXT,
    RcOpcodes.LAYOUT_IMAGE,
    RcOpcodes.LAYOUT_STATE,
    RcOpcodes.DRAW_CONTENT,
    RcOpcodes.COMPONENT_VALUE,
    RcOpcodes.DRAW_ARC,
    RcOpcodes.DATA_MAP_LOOKUP,
    RcOpcodes.TEXT_MEASURE,
    RcOpcodes.TEXT_LENGTH,
    RcOpcodes.TOUCH_EXPRESSION,
    RcOpcodes.PATH_TWEEN,
    RcOpcodes.PATH_CREATE,
    RcOpcodes.PATH_ADD,
    RcOpcodes.IMPULSE_START,
    RcOpcodes.IMPULSE_PROCESS,
    RcOpcodes.PARTICLE_DEFINE,
    RcOpcodes.PARTICLE_LOOP,
    RcOpcodes.FUNCTION_CALL,
    RcOpcodes.FUNCTION_DEFINE,
    RcOpcodes.CANVAS_OPERATIONS,
    RcOpcodes.ACCESSIBILITY_SEMANTICS,
    RcOpcodes.ATTRIBUTE_IMAGE,
    RcOpcodes.ATTRIBUTE_TEXT,
    RcOpcodes.ATTRIBUTE_TIME,
    RcOpcodes.PATH_COMBINE,
    RcOpcodes.HAPTIC_FEEDBACK,
    RcOpcodes.CONDITIONAL_OPERATIONS,
    RcOpcodes.DEBUG_MESSAGE,
    RcOpcodes.ATTRIBUTE_COLOR,
  )

/** `populateBaselineV6Operations`, beyond the base set. */
internal val V6_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.DATA_SHADER,
    RcOpcodes.ROOT_CONTENT_BEHAVIOR,
  )

/** `populateBaselineV7Operations`, the baseline additions every v7+ profile gets. */
internal val V7_BASELINE_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.REM,
    RcOpcodes.MATRIX_CONSTANT,
    RcOpcodes.MATRIX_EXPRESSION,
    RcOpcodes.MATRIX_VECTOR_MATH,
  )

/** `PROFILE_ANDROIDX_OPS`. */
internal val V7_ANDROIDX_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.MATRIX_FROM_PATH,
    RcOpcodes.TEXT_SUBTEXT,
    RcOpcodes.BITMAP_TEXT_MEASURE,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH,
    RcOpcodes.DRAW_BITMAP_TEXT_ANCHORED,
    RcOpcodes.DATA_SHADER,
    RcOpcodes.DATA_FONT,
    RcOpcodes.DRAW_TO_BITMAP,
    RcOpcodes.WAKE_IN,
    RcOpcodes.ID_LOOKUP,
    RcOpcodes.PATH_EXPRESSION,
    RcOpcodes.PARTICLE_COMPARE,
    RcOpcodes.DYNAMIC_FLOAT_LIST,
    RcOpcodes.UPDATE_DYNAMIC_FLOAT_LIST,
    RcOpcodes.SKIP,
    RcOpcodes.CORE_TEXT,
    RcOpcodes.TEXT_STYLE,
    RcOpcodes.TEXT_TRANSFORM,
    RcOpcodes.COLOR_THEME,
    RcOpcodes.MODIFIER_ALIGN_BY,
  )

/** `PROFILE_ANDROIDX_EXPERIMENTAL_OPS`. */
internal val V7_ANDROIDX_EXPERIMENTAL_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.LAYOUT_COMPUTE,
    LAYOUT_TEXT_INPUT,
    RcOpcodes.LAYOUT_FLOW,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    MODIFIER_CLIP_PATH,
    RcOpcodes.MODIFIER_DIMENSION_CONSTRAINTS,
    RcOpcodes.REFERENCED_OPERATIONS,
    RcOpcodes.INCLUDE_REFERENCED_OPERATIONS,
    RcOpcodes.MACRO_DEFINE,
    RcOpcodes.MACRO_CALL,
    RcOpcodes.MACRO_ARGUMENT,
    RcOpcodes.MACRO_BLOCK,
    RcOpcodes.MACRO_FOR_EACH,
    RcOpcodes.LAYOUT_CUSTOM,
    RcOpcodes.DATA_SOUND,
    RcOpcodes.SOUND_EXPRESSION,
    RcOpcodes.PLAY_SOUND,
    MODIFIER_PROPERTY_BUNDLE,
    PROPERTY_BUNDLE_LOOKUP,
    MODIFIER_EVENT_HANDLER,
    RcOpcodes.ADD_MESH_2D,
    RcOpcodes.DRAW_MESH_2D,
    RcOpcodes.MATRIX_FROM_MESH_2D,
    RcOpcodes.LAYOUT_RC_DOC,
    RcOpcodes.MAP_RC_DOC_VARIABLES,
    RcOpcodes.BINARY_DATA,
  ) + EXPERIMENTAL_3D_OPERATIONS

/** `PROFILE_ANDROIDX_DEPRECATED_OPS`. */
internal val V7_ANDROIDX_DEPRECATED_OPERATIONS: Set<Int> = setOf(RcOpcodes.ROOT_CONTENT_BEHAVIOR)

/** `PROFILE_WIDGETS_OPS`. */
internal val V7_WIDGETS_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.MATRIX_FROM_PATH,
    RcOpcodes.TEXT_SUBTEXT,
    RcOpcodes.BITMAP_TEXT_MEASURE,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH,
    RcOpcodes.DRAW_BITMAP_TEXT_ANCHORED,
    RcOpcodes.DRAW_TO_BITMAP,
    RcOpcodes.WAKE_IN,
    RcOpcodes.ID_LOOKUP,
    RcOpcodes.PATH_EXPRESSION,
    RcOpcodes.PARTICLE_COMPARE,
    RcOpcodes.DYNAMIC_FLOAT_LIST,
    RcOpcodes.UPDATE_DYNAMIC_FLOAT_LIST,
    RcOpcodes.SKIP,
    RcOpcodes.CORE_TEXT,
    RcOpcodes.TEXT_STYLE,
    RcOpcodes.TEXT_TRANSFORM,
    RcOpcodes.COLOR_THEME,
    RcOpcodes.MODIFIER_ALIGN_BY,
  )

/** `PROFILE_WIDGETS_EXPERIMENTAL_OPS`. */
internal val V7_WIDGETS_EXPERIMENTAL_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.LAYOUT_COMPUTE,
    RcOpcodes.LAYOUT_FLOW,
    RcOpcodes.MODIFIER_MULTI_CLICK,
    MODIFIER_CLIP_PATH,
    RcOpcodes.MODIFIER_DIMENSION_CONSTRAINTS,
    RcOpcodes.REFERENCED_OPERATIONS,
    RcOpcodes.INCLUDE_REFERENCED_OPERATIONS,
    RcOpcodes.MACRO_DEFINE,
    RcOpcodes.MACRO_CALL,
    RcOpcodes.MACRO_ARGUMENT,
    RcOpcodes.MACRO_BLOCK,
    RcOpcodes.MACRO_FOR_EACH,
    RcOpcodes.DATA_SOUND,
    RcOpcodes.SOUND_EXPRESSION,
    RcOpcodes.PLAY_SOUND,
    RcOpcodes.ADD_MESH_2D,
    RcOpcodes.DRAW_MESH_2D,
    RcOpcodes.MATRIX_FROM_MESH_2D,
    RcOpcodes.LAYOUT_RC_DOC,
    RcOpcodes.MAP_RC_DOC_VARIABLES,
    RcOpcodes.BINARY_DATA,
  ) + EXPERIMENTAL_3D_OPERATIONS

/** `PROFILE_WIDGETS_DEPRECATED_OPS`. */
internal val V7_WIDGETS_DEPRECATED_OPERATIONS: Set<Int> = setOf(RcOpcodes.ROOT_CONTENT_BEHAVIOR)

/**
 * `WEAR_WIDGETS_SUPPORTED_OPERATIONS`, plus `CORE_TEXT` and its `TEXT_STYLE`. AndroidX's list
 * leaves core text out for now (b/485509245), but Wear widgets must carry it: a widget's text keeps
 * its styling rather than being rewritten into the older text layout, which drops what that can't
 * say. Only launcher widgets avoid core text.
 *
 * Also `DATA_BITMAP_FONT`, `DRAW_BITMAP_FONT_TEXT_RUN` and `DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH`:
 * AndroidX's list has bitmap text's measure and anchored draw but not the font they read, so
 * nothing a Wear widget wrote could use them. Level 7 decodes all three; `coreTextAsBitmapFonts`
 * draws a face no watch ships with them, along a path too — a bezel's lettering.
 */
internal val WEAR_WIDGETS_OPERATIONS: Set<Int> =
  setOf(
    RcOpcodes.CORE_TEXT,
    RcOpcodes.TEXT_STYLE,
    RcOpcodes.DATA_BITMAP_FONT,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN,
    RcOpcodes.DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH,
    RcOpcodes.ACCESSIBILITY_SEMANTICS,
    RcOpcodes.ANIMATED_FLOAT,
    RcOpcodes.ANIMATION_SPEC,
    RcOpcodes.ATTRIBUTE_COLOR,
    RcOpcodes.ATTRIBUTE_IMAGE,
    RcOpcodes.ATTRIBUTE_TEXT,
    RcOpcodes.ATTRIBUTE_TIME,
    RcOpcodes.BITMAP_TEXT_MEASURE,
    RcOpcodes.CANVAS_OPERATIONS,
    RcOpcodes.CLICK_AREA,
    RcOpcodes.CLIP_RECT,
    RcOpcodes.COLOR_CONSTANT,
    RcOpcodes.COLOR_EXPRESSIONS,
    RcOpcodes.COMPONENT_START,
    RcOpcodes.COMPONENT_VALUE,
    RcOpcodes.CONDITIONAL_OPERATIONS,
    RcOpcodes.CONTAINER_END,
    RcOpcodes.DATA_BITMAP,
    RcOpcodes.DATA_BOOLEAN,
    RcOpcodes.DATA_FLOAT,
    RcOpcodes.DATA_FONT,
    RcOpcodes.DATA_INT,
    RcOpcodes.DATA_LONG,
    RcOpcodes.DATA_MAP_LOOKUP,
    RcOpcodes.DATA_PATH,
    RcOpcodes.DATA_TEXT,
    RcOpcodes.DEBUG_MESSAGE,
    RcOpcodes.DRAW_ARC,
    RcOpcodes.DRAW_BITMAP,
    RcOpcodes.DRAW_BITMAP_INT,
    RcOpcodes.DRAW_BITMAP_SCALED,
    RcOpcodes.DRAW_BITMAP_TEXT_ANCHORED,
    RcOpcodes.DRAW_CIRCLE,
    RcOpcodes.DRAW_CONTENT,
    RcOpcodes.DRAW_LINE,
    RcOpcodes.DRAW_OVAL,
    RcOpcodes.DRAW_PATH,
    RcOpcodes.DRAW_RECT,
    RcOpcodes.DRAW_ROUND_RECT,
    RcOpcodes.DRAW_SECTOR,
    RcOpcodes.DRAW_TEXT_ANCHOR,
    RcOpcodes.DRAW_TEXT_ON_CIRCLE,
    RcOpcodes.DRAW_TEXT_RUN,
    RcOpcodes.DRAW_TWEEN_PATH,
    RcOpcodes.DYNAMIC_FLOAT_LIST,
    RcOpcodes.FLOAT_LIST,
    RcOpcodes.FUNCTION_CALL,
    RcOpcodes.FUNCTION_DEFINE,
    RcOpcodes.HAPTIC_FEEDBACK,
    RcOpcodes.HEADER,
    RcOpcodes.HOST_ACTION,
    RcOpcodes.HOST_METADATA_ACTION,
    RcOpcodes.HOST_NAMED_ACTION,
    RcOpcodes.ID_LIST,
    RcOpcodes.ID_LOOKUP,
    RcOpcodes.ID_MAP,
    RcOpcodes.IMPULSE_PROCESS,
    RcOpcodes.IMPULSE_START,
    RcOpcodes.INTEGER_EXPRESSION,
    RcOpcodes.LAYOUT_BOX,
    RcOpcodes.LAYOUT_CANVAS,
    RcOpcodes.LAYOUT_CANVAS_CONTENT,
    RcOpcodes.LAYOUT_COLUMN,
    RcOpcodes.LAYOUT_CONTENT,
    RcOpcodes.LAYOUT_FIT_BOX,
    RcOpcodes.LAYOUT_IMAGE,
    RcOpcodes.LAYOUT_ROOT,
    RcOpcodes.LAYOUT_ROW,
    RcOpcodes.LAYOUT_STATE,
    RcOpcodes.LAYOUT_TEXT,
    RcOpcodes.LOOP_START,
    RcOpcodes.MATRIX_CONSTANT,
    RcOpcodes.MATRIX_EXPRESSION,
    RcOpcodes.MATRIX_FROM_PATH,
    RcOpcodes.MATRIX_RESTORE,
    RcOpcodes.MATRIX_ROTATE,
    RcOpcodes.MATRIX_SAVE,
    RcOpcodes.MATRIX_SCALE,
    RcOpcodes.MATRIX_SKEW,
    RcOpcodes.MATRIX_TRANSLATE,
    RcOpcodes.MATRIX_VECTOR_MATH,
    RcOpcodes.MODIFIER_ALIGN_BY,
    RcOpcodes.MODIFIER_BACKGROUND,
    RcOpcodes.MODIFIER_BORDER,
    RcOpcodes.MODIFIER_CLICK,
    RcOpcodes.MODIFIER_CLIP_RECT,
    RcOpcodes.MODIFIER_DRAW_CONTENT,
    RcOpcodes.MODIFIER_GRAPHICS_LAYER,
    RcOpcodes.MODIFIER_HEIGHT,
    RcOpcodes.MODIFIER_HEIGHT_IN,
    RcOpcodes.MODIFIER_MARQUEE,
    RcOpcodes.MODIFIER_OFFSET,
    RcOpcodes.MODIFIER_PADDING,
    RcOpcodes.MODIFIER_RIPPLE,
    RcOpcodes.MODIFIER_ROUNDED_CLIP_RECT,
    RcOpcodes.MODIFIER_VISIBILITY,
    RcOpcodes.MODIFIER_WIDTH,
    RcOpcodes.MODIFIER_WIDTH_IN,
    RcOpcodes.MODIFIER_ZINDEX,
    RcOpcodes.NAMED_VARIABLE,
    RcOpcodes.PAINT_VALUES,
    RcOpcodes.PATH_ADD,
    RcOpcodes.PATH_COMBINE,
    RcOpcodes.PATH_CREATE,
    RcOpcodes.PATH_EXPRESSION,
    RcOpcodes.PATH_TWEEN,
    RcOpcodes.REM,
    RcOpcodes.RUN_ACTION,
    RcOpcodes.TEXT_FROM_FLOAT,
    RcOpcodes.TEXT_LENGTH,
    RcOpcodes.TEXT_LOOKUP,
    RcOpcodes.TEXT_LOOKUP_INT,
    RcOpcodes.TEXT_MEASURE,
    RcOpcodes.TEXT_MERGE,
    RcOpcodes.TEXT_SUBTEXT,
    RcOpcodes.TEXT_TRANSFORM,
    RcOpcodes.UPDATE_DYNAMIC_FLOAT_LIST,
    RcOpcodes.VALUE_FLOAT_CHANGE_ACTION,
    RcOpcodes.VALUE_FLOAT_EXPRESSION_CHANGE_ACTION,
    RcOpcodes.VALUE_INTEGER_CHANGE_ACTION,
    RcOpcodes.VALUE_INTEGER_EXPRESSION_CHANGE_ACTION,
    RcOpcodes.VALUE_STRING_CHANGE_ACTION,
  )
