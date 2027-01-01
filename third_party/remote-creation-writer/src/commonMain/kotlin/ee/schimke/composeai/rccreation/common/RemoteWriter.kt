package ee.schimke.composeai.rccreation.common

import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcOperation

/**
 * Platform-neutral write surface consumed by the typed Creation Compose document program.
 *
 * This interface intentionally describes protocol operations rather than a canvas. Creation Compose
 * retains remote values in its IR until optimization is complete, then resolves them and calls this
 * writer. The JVM/Android migration currently adapts these calls to the legacy Java writer; the
 * common encoder will implement the same surface directly.
 */
public interface RemoteWriter {
  /**
   * LOCAL PATCH (rc-players): gives the ids allocated from here on from [scope] (a component's
   * composition key) and their order within it, rather than from the document's counter; 0 goes
   * back to the counter. A writer that does not key ids ignores it. See `RemoteDocumentWriter`.
   */
  public fun dataIdScope(scope: Long) {}

  public companion object {
    /** A header property, as `RemoteComposeWriter.hTag`. */
    public fun hTag(tag: Short, value: Any): HTag = HTag(tag, value)
  }

  /**
   * The writer itself. AndroidX's Kotlin reaches some operations through
   * `RemoteComposeWriter.getBuffer()` (`writer.buffer.definePattern(…)`), a `RemoteComposeBuffer`
   * under the writer; here the writer writes them itself, and this lets that text stand.
   */
  public val buffer: RemoteWriter
    get() = this

  public fun createFloatId(): Float

  /** The next free id, as `RemoteComposeWriter.nextId`. */
  public fun nextId(): Int

  /** The writer's paint builder, as `RemoteComposeWriter.getRcPaint`. */
  public val rcPaint: RcPaint

  public val componentIdForCache: Int

  public fun addComponentWidthValue(componentId: Int): Float

  public fun addComponentHeightValue(componentId: Int): Float

  /** The x position of [componentId] in its parent's coordinates. */
  public fun addComponentXValue(componentId: Int): Float

  /** The y position of [componentId] in its parent's coordinates. */
  public fun addComponentYValue(componentId: Int): Float

  /** The x position of [componentId] in root coordinates. */
  public fun addComponentRootXValue(componentId: Int): Float

  /** The y position of [componentId] in root coordinates. */
  public fun addComponentRootYValue(componentId: Int): Float

  /**
   * Binds the reserved float variable [valueId] to [componentId]'s value of [type] (AndroidX's
   * `ComponentValue.WIDTH`, `HEIGHT`, `POS_X`, ...), as `RemoteComposeBuffer.addComponentValue`
   * does. A later `addComponent*Value` of the same component and type returns the same variable.
   */
  public fun addComponentValue(type: Int, componentId: Int, valueId: Float)

  public fun startRoot()

  public fun endRoot()

  public fun startBox(modifier: RemoteModifierData, horizontal: Int, vertical: Int)

  public fun endBox()

  public fun startRow(modifier: RemoteModifierData, horizontal: Int, vertical: Int)

  public fun endRow()

  public fun startColumn(modifier: RemoteModifierData, horizontal: Int, vertical: Int)

  public fun endColumn()

  public fun startCollapsibleRow(modifier: RemoteModifierData, horizontal: Int, vertical: Int)

  public fun endCollapsibleRow()

  public fun startCollapsibleColumn(modifier: RemoteModifierData, horizontal: Int, vertical: Int)

  public fun endCollapsibleColumn()

  public fun startCanvas(modifier: RemoteModifierData)

  public fun endCanvas()

  public fun startCanvasOperations()

  public fun endCanvasOperations()

  public fun startFitBox(modifier: RemoteModifierData, horizontal: Int, vertical: Int)

  public fun endFitBox()

  public fun startFlow(
    modifier: RemoteModifierData,
    horizontal: Int,
    vertical: Int,
    maxItemsInEachRow: Int,
    maxLines: Int,
  )

  public fun endFlow()

  public fun startStateLayout(modifier: RemoteModifierData, indexId: Int)

  public fun endStateLayout()

  public fun writeModifier(operation: RemoteModifierOperation)

  public fun startTextComponent(data: RemoteTextData)

  public fun endTextComponent()

  public fun image(data: RemoteImageData)

  public fun startCustom(
    modifier: RemoteModifierData,
    configId: Int,
    properties: List<Custom.CustomProperty>,
  )

  public fun endCustom()

  public fun definePattern(id: Int, parameterIds: IntArray)

  public fun endPatternDefine()

  public fun inflatePattern(id: Int, argumentIds: IntArray)

  public fun endPatternInflation()

  public fun addPatternForEach(collectionId: Int, localItemId: Int)

  public fun endPatternForEach()

  /**
   * LOCAL PATCH (rc-players): writes a vendor's [operation]: one that draws, one that declares
   * values ([RcExtensionOperation.declaredIds], each an id from [nextId]), or an action's. [reads]
   * are the ids of the document's values it reads, which say where a declaration may go. It needs a
   * codec of its own ([RcExtensionOperation.codec]).
   *
   * It is written behind a `Skip` that only a player which knows the vendor's operations passes,
   * where the profile has one, so that the others leave it out rather than refuse the document. A
   * value it declares is then undeclared to them, and reads as 0 or empty text.
   */
  public fun extensionOperation(
    operation: RcExtensionOperation,
    reads: Set<Int> = emptySet(),
  ): Unit = throw UnsupportedOperationException("This writer writes no vendor's operations")

  /**
   * LOCAL PATCH (rc-players): as [extensionOperation], with a [fallback]: operations of the
   * document's own, for a player that leaves [operation] out to run in its place. They may declare
   * the ids [operation] does. [reads] are the ids that either reads.
   *
   * A profile that has no `Skip` can't hold both, and gets [operation] alone.
   */
  public fun extensionOperation(
    operation: RcExtensionOperation,
    reads: Set<Int>,
    fallback: List<RcOperation>,
  ): Unit = throw UnsupportedOperationException("This writer writes no vendor's operations")

  /**
   * LOCAL PATCH (rc-players): opens a vendor's container ([RcExtensionOperation.opensContainer]):
   * what is written until [endExtension] is its body. The ids [operation] declares are the body's,
   * as a for-each's item is, and what the body computes from them is computed in it.
   *
   * A player that does not know the operation plays the body as if it had been written with no
   * container, unless the operation declares ids the body may read: it then leaves the body out
   * too.
   */
  public fun startExtension(
    operation: RcExtensionOperation,
    reads: Set<Int> = emptySet(),
  ): Unit = throw UnsupportedOperationException("This writer writes no vendor's operations")

  /** LOCAL PATCH (rc-players): how many vendors' containers ([startExtension]) are open. */
  public val openExtensions: Int
    get() = 0

  /**
   * LOCAL PATCH (rc-players): what [content] declares belongs to the body of the open container
   * that is [extension]th from the outside, though it reads nothing of it: each copy a player makes
   * of that body then has one, as for a state each copy has of its own. With 0 it is no body's, and
   * goes ahead of them all.
   */
  public fun declareInExtension(extension: Int, content: () -> Unit): Unit =
    throw UnsupportedOperationException("This writer has no container to declare anything in")

  /** LOCAL PATCH (rc-players): closes what [startExtension] opened. */
  public fun endExtension(): Unit =
    throw UnsupportedOperationException("This writer writes no vendor's operations")

  public fun conditionalOperations(type: Int, first: Float, second: Float)

  public fun endConditionalOperations()

  /** A conditional block around [content], as `RemoteComposeWriter.conditionalOperations`. */
  public fun conditionalOperations(type: Int, first: Float, second: Float, content: () -> Unit) {
    conditionalOperations(type, first, second)
    content()
    endConditionalOperations()
  }

  public fun drawOnBitmap(bitmapId: Int, mode: Int, color: Int)

  /**
   * Renders the content of the component [componentId] (or the variable id holding it) into the
   * offscreen [bitmapId], as `RemoteComposeWriter.drawComponentToBitmap(int, int)`.
   */
  public fun drawComponentToBitmap(componentId: Int, bitmapId: Int) {
    drawOnBitmap(bitmapId, DrawToBitmapModeComponentId, componentId)
    drawComponentContent()
    drawOnBitmap(0, 0, 0)
  }

  /**
   * Renders the active component's content into the offscreen [bitmapId], as
   * `RemoteComposeWriter.drawComponentToBitmap(int)`.
   */
  public fun drawComponentToBitmap(bitmapId: Int) {
    drawOnBitmap(bitmapId, 0, 0)
    drawComponentContent()
    drawOnBitmap(0, 0, 0)
  }

  /**
   * Starts the definition of a float function, as `RemoteComposeWriter.createFloatFunction`: [args]
   * is filled with the NaN ids of the function's parameters, and the operations written until
   * [endFloatFunction] are its body. Returns the function's id.
   *
   * A visibility animation (`AnimationSpec`'s enter or exit function id) is a function of six
   * parameters, which the player binds to progress, width, height, x, y and the component's id.
   */
  public fun createFloatFunction(args: FloatArray): Int

  /** Ends the function [createFloatFunction] started. */
  public fun endFloatFunction()

  /** Calls the function [id] with [args], as `RemoteComposeWriter.callFloatFunction`. */
  public fun callFloatFunction(id: Int, vararg args: Float)

  public fun startLoop(indexId: Int, from: Float, step: Float, until: Float)

  /** [startLoop] with an index of its own, from 0 until [until]; returns the index. */
  public fun startLoop(until: Float): Float = startLoopVar(0f, 1f, until)

  /** [startLoop] with an index of its own, which it returns, as `RemoteComposeWriter`'s. */
  public fun startLoopVar(from: Float, step: Float, until: Float): Float {
    val index = nextId()
    startLoop(index, from, step, until)
    return Utils.asNan(index)
  }

  public fun endLoop()

  /** A loop around [content], as `RemoteComposeWriter.loop`. */
  public fun loop(indexId: Int, from: Float, step: Float, until: Float, content: () -> Unit) {
    startLoop(indexId, from, step, until)
    content()
    endLoop()
  }

  /**
   * LOCAL PATCH (rc-players): opens an `ImpulseOperation` (opcode 164), as
   * `RemoteComposeWriter.impulse(duration, start)`. Close it with [impulseEnd].
   *
   * A player runs what the impulse holds once, the first frame the animation time is in `[start,
   * start + duration]`, and from then on, until the window ends, only the [impulseProcess] that has
   * to be the last thing in it. [duration] and [start] may be float ids: a press that sets a float
   * to the animation time restarts the impulse.
   */
  public fun impulse(duration: Float, start: Float)

  /** As `RemoteComposeWriter.impulse(duration, start, run)`: [impulse], [content], [impulseEnd]. */
  public fun impulse(duration: Float, start: Float, content: () -> Unit) {
    impulse(duration, start)
    content()
    impulseEnd()
  }

  /**
   * LOCAL PATCH (rc-players): opens an `ImpulseProcess` (opcode 165), as
   * `RemoteComposeWriter.impulseProcess()`: what a player runs every frame of the enclosing
   * [impulse]'s window after its first. Close it with [impulseEnd].
   */
  public fun impulseProcess()

  /** As `RemoteComposeWriter.impulseProcess(run)`: [impulseProcess], [content], [impulseEnd]. */
  public fun impulseProcess(content: () -> Unit) {
    impulseProcess()
    content()
    impulseEnd()
  }

  /** Closes an [impulse] or an [impulseProcess], as `RemoteComposeWriter.impulseEnd`. */
  public fun impulseEnd()

  /**
   * LOCAL PATCH (rc-players): writes a `RunAction` (opcode 236) of [actions], which a player runs
   * each time it paints it. A player doesn't run host actions from one.
   */
  public fun runAction(actions: List<RemoteActionData>)

  /**
   * LOCAL PATCH (rc-players): defines a particle system, as `RemoteComposeWriter.createParticles`:
   * [variables] is filled with the NaN ids of each particle's variables, and the system's NaN id is
   * returned, for [particlesLoop] and [particlesComparison]. Each of [initialExpressions] (RPN, at
   * most 32 words) sets one variable of each of the [particleCount] particles; in them
   * `AnimatedFloatExpression.VAR1` is the particle's index.
   *
   * A player seeds the particles each time it paints the definition (`ParticlesCreate.paint`). A
   * simulation that accumulates from frame to frame defines its particles in an [impulse], whose
   * contents run once, and steps them in the impulse's [impulseProcess].
   */
  public fun createParticles(
    variables: FloatArray,
    initialExpressions: Array<FloatArray>,
    particleCount: Int,
  ): Float

  /**
   * LOCAL PATCH (rc-players): writes `ParticlesCreate` (opcode 161) for ids the caller has reserved
   * ([nextId]), as `RemoteComposeBuffer.addParticles`. See [createParticles].
   */
  public fun addParticles(
    id: Int,
    variableIds: IntArray,
    initialExpressions: Array<FloatArray>,
    particleCount: Int,
  )

  /**
   * LOCAL PATCH (rc-players): opens a `ParticlesLoop` (opcode 163) over the system [id] (its NaN
   * id), as `RemoteComposeWriter.particlesLoop`, and closes it with [particlesLoopEnd]. Every frame
   * a player sets each particle's variables to [expressions] (one RPN per variable, which read the
   * particle's variables by id), recycles it with its initial expressions when [restart] is above
   * zero, and runs what the loop holds with the particle's variables bound.
   */
  public fun startParticlesLoop(id: Float, restart: FloatArray?, expressions: Array<FloatArray>)

  /** Closes what [startParticlesLoop] or [startParticlesComparison] opened. */
  public fun particlesLoopEnd()

  /** As `RemoteComposeWriter.particlesLoop(id, restart, expressions, r)`. */
  public fun particlesLoop(
    id: Float,
    restart: FloatArray?,
    expressions: Array<FloatArray>,
    content: () -> Unit,
  ) {
    startParticlesLoop(id, restart, expressions)
    content()
    particlesLoopEnd()
  }

  /**
   * LOCAL PATCH (rc-players): opens a `ParticlesCompare` (opcode 194) over the system [id], as
   * `RemoteComposeWriter.particlesComparison`, and closes it with [particlesLoopEnd]. For each
   * particle with an index in `[min, max)` (a negative bound is the system's own) whose [condition]
   * is above zero, its variables are set to [then1] and what the comparison holds runs. With
   * [then2] too, the comparison is of each pair of particles: [then1] updates the first of a pair
   * whose [condition] holds and [then2] the second; `AnimatedFloatExpression.CMD1` and `CMD2` after
   * a variable select the first or the second particle's.
   *
   * remote-core reads `ParticlesCompare` only under the AndroidX or widgets profile; a document
   * with one, written by a writer made from a size alone, names the AndroidX profile.
   */
  public fun startParticlesComparison(
    id: Float,
    flags: Short,
    min: Float,
    max: Float,
    condition: FloatArray?,
    then1: Array<FloatArray>?,
    then2: Array<FloatArray>?,
  )

  /**
   * As `RemoteComposeWriter.particlesComparison(id, flags, min, max, condition, then1, then2, r)`.
   */
  public fun particlesComparison(
    id: Float,
    flags: Short,
    min: Float,
    max: Float,
    condition: FloatArray?,
    then1: Array<FloatArray>?,
    then2: Array<FloatArray>?,
    content: (() -> Unit)?,
  ) {
    startParticlesComparison(id, flags, min, max, condition, then1, then2)
    content?.invoke()
    particlesLoopEnd()
  }

  /** As `RemoteComposeWriter.particlesComparison(id, flags, min, max, condition, then, r)`. */
  public fun particlesComparison(
    id: Float,
    flags: Short,
    min: Float,
    max: Float,
    condition: FloatArray?,
    then: Array<FloatArray>?,
    content: (() -> Unit)?,
  ) {
    particlesComparison(id, flags, min, max, condition, then, null, content)
  }

  public fun setNamedVariable(id: Int, name: String, type: Int)

  /** [setNamedVariable] for a colour, under `RemoteComposeWriter`'s name. */
  public fun setColorName(id: Int, name: String) {
    setNamedVariable(id, name, NamedVariable.COLOR_TYPE)
  }

  /** [setNamedVariable] for a string, under `RemoteComposeWriter`'s name. */
  public fun setStringName(id: Int, name: String) {
    setNamedVariable(id, name, NamedVariable.STRING_TYPE)
  }

  /** [setNamedVariable] for a float, under `RemoteComposeWriter`'s name. */
  public fun setFloatName(id: Int, name: String) {
    setNamedVariable(id, name, NamedVariable.FLOAT_TYPE)
  }

  public fun addInteger(value: Int): Long

  public fun addNamedInt(name: String, initialValue: Int): Long

  public fun addNamedFloat(name: String, initialValue: Float): Float

  /**
   * A float [value] under an id of its own, as `RemoteComposeWriter.addFloatConstant`
   * (`DATA_FLOAT`, 80): unlike an expression it is not evaluated, and unlike [addText] it is never
   * shared with an equal one, so a body can assign to it.
   */
  public fun addFloatConstant(value: Float): Float

  public fun reserveFloatVariable(): Float

  public fun addFloatArray(values: FloatArray): Float

  public fun addList(ids: IntArray): Float

  /** [addList] of text ids, under `RemoteComposeWriter`'s name. */
  public fun addStringList(vararg strIds: Int): Float = addList(strIds)

  public fun addDynamicFloatArray(size: Float): Float

  public fun setArrayValue(id: Int, index: Float, value: Float)

  public fun floatExpression(vararg values: Float): Float

  public fun floatExpression(values: FloatArray, animation: FloatArray?): Float

  public fun integerExpression(vararg values: Long): Long

  public fun timeAttribute(longId: Int, type: Short, vararg args: Int): Float

  public fun idLookup(arrayId: Float, index: Float): Int

  public fun idLookup(outputId: Int, arrayId: Float, index: Float)

  public fun textLookup(arrayId: Float, index: Float): Int

  public fun textLookup(arrayId: Float, indexId: Int): Int

  public fun textLength(textId: Int): Float

  public fun textMerge(leftId: Int, rightId: Int): Int

  /**
   * LOCAL PATCH (rc-players): writes `TextMerge` into [outputId], an id the caller reserved (see
   * [reserveFloatVariable]), as AndroidX's `RemoteComposeBuffer.textMerge(id, left, right)` does.
   * Merging a string with the empty one copies it into [outputId], and keeps it following.
   */
  public fun textMerge(outputId: Int, leftId: Int, rightId: Int)

  /**
   * LOCAL PATCH (rc-players): writes a free-standing `TouchExpression` (opcode 157), as AndroidX's
   * `RemoteComposeBuffer.addTouchExpression` does: the float [id] (reserved with
   * [reserveFloatVariable]) starts at [value] and, while a touch drags, follows the RPN
   * [expression] (over [RemoteContext.FLOAT_TOUCH_POS_X] and the like, at most 32 words), clamped
   * to [min]..[max]. On release it settles by [stopMode] (one of [TouchStop]) with [stopSpec] (its
   * notches or positions, at most 200 words), easing by [easingSpec].
   *
   * [velocityId] is a float the player writes the drag's velocity to, or 0 for none; [touchEffects]
   * the haptic and visual effects flags, 0 for none.
   */
  public fun addTouchExpression(
    id: Int,
    value: Float,
    min: Float,
    max: Float,
    velocityId: Float,
    touchEffects: Int,
    expression: FloatArray,
    stopMode: Int,
    stopSpec: FloatArray? = null,
    easingSpec: FloatArray? = null,
  )

  public fun textSubtext(textId: Int, start: Float, length: Float): Int

  public fun textTransform(textId: Int, start: Float, length: Float, operation: Int): Int

  public fun createTextFromFloat(value: Float, before: Short, after: Short, flags: Int): Int

  public fun getColorAttribute(colorId: Int, type: Short): Float

  public fun bitmapAttribute(bitmapId: Int, type: Short): Float

  public fun bitmapTextMeasure(
    textId: Int,
    bitmapFontId: Int,
    type: Int,
    glyphSpacing: Float,
  ): Float

  public fun addBitmapUrl(url: String, width: Int = 1, height: Int = 1): Int

  public fun addNamedBitmapUrl(name: String, url: String): Int

  /** Writes a PNG file, a picture of [width] x [height] pixels, and returns its id. */
  public fun addBitmapPng(png: PngBytes, width: Int, height: Int): Int

  /** [addBitmapPng], bound to [name] so a host can replace the picture. */
  public fun addNamedBitmapPng(name: String, png: PngBytes, width: Int, height: Int): Int

  public fun createBitmap(width: Int, height: Int): Int

  /**
   * Reserves an offscreen bitmap sized to the component [componentId] (0: the component being
   * drawn), whose backing bitmap the player takes from its pool when it is drawn into, as
   * `RemoteComposeWriter.createOffscreenBitmap`. Returns the bitmap's id.
   */
  public fun createOffscreenBitmap(componentId: Int = 0): Int

  public fun addBitmapFont(
    glyphs: List<BitmapFontGlyph>,
    kerningTable: Map<String, Short> = emptyMap(),
  ): Int

  public fun matrixExpression(vararg expression: Float): Float

  public fun addColor(argb: Int): Int

  public fun addNamedColor(name: String, argb: Int): Int

  public fun addColorExpression(color1: Int, color2: Int, tween: Float): Short

  public fun addColorExpression(color1: Short, color2: Short, tween: Float): Short

  public fun addColorExpression(alpha: Int, hue: Float, saturation: Float, value: Float): Short

  public fun addColorExpression(alpha: Float, red: Float, green: Float, blue: Float): Short

  public fun addText(value: String): Int

  /**
   * A text under an id of its own, holding [initialValue], as `RemoteComposeBuffer.addText(int,
   * String)` with a fresh id: never shared with an equal text, so it can be changed.
   */
  public fun addMutableText(initialValue: String): Int

  /** [addText], under the other name `RemoteComposeWriter` has for it. */
  public fun textCreateId(text: String): Int = addText(text)

  public fun addThemedColor(
    group: String,
    lightId: Short,
    darkId: Short,
    lightFallback: Int,
    darkFallback: Int,
  ): Int

  public fun addNamedString(name: String, initialValue: String): Int

  public fun addLong(value: Long): Int

  public fun addNamedLong(name: String, initialValue: Long): Int

  public fun addPathData(pathData: FloatArray, winding: Int = 0): Int

  /**
   * `RemoteComposeWriter.pathCreate`: starts a path the player builds where this is written, at
   * ([x], [y]), so that its points can be what a loop computes. Returns its id, for the
   * `pathAppend…` functions and [drawPath].
   */
  public fun pathCreate(x: Float, y: Float): Int =
    throw UnsupportedOperationException("This writer builds no paths on the player")

  /** `PathAppend`: adds [data], in the form [addPathData] takes, to a [pathCreate] path. */
  public fun pathAppend(pathId: Int, vararg data: Float): Unit =
    throw UnsupportedOperationException("This writer builds no paths on the player")

  public fun pathAppendMoveTo(pathId: Int, x: Float, y: Float): Unit =
    pathAppend(pathId, Utils.asNan(PathMove), x, y)

  // A command after the first starts with the point before it, which players do not read.
  public fun pathAppendLineTo(pathId: Int, x: Float, y: Float): Unit =
    pathAppend(pathId, Utils.asNan(PathLine), 0f, 0f, x, y)

  public fun pathAppendQuadTo(pathId: Int, x1: Float, y1: Float, x2: Float, y2: Float): Unit =
    pathAppend(pathId, Utils.asNan(PathQuadratic), 0f, 0f, x1, y1, x2, y2)

  public fun pathAppendClose(pathId: Int): Unit = pathAppend(pathId, Utils.asNan(PathClose))

  /**
   * LOCAL PATCH (rc-players): writes `ShaderData` (`DATA_SHADER`), an AGSL runtime shader compiled
   * from the text [sourceId] (see [addText]), and returns the id [PaintBundle.setShader] takes.
   *
   * Each float uniform value is a constant or a NaN-encoded variable id (an expression, a
   * component's size, `animationTime`), which the player resolves every frame. At most 255 uniforms
   * of each kind, 1 to 16 values per float uniform (up to a `float4x4`) and 1 to 4 per int uniform,
   * as AGSL takes them.
   */
  public fun addShader(
    sourceId: Int,
    floatUniforms: Map<String, FloatArray> = emptyMap(),
    intUniforms: Map<String, IntArray> = emptyMap(),
    bitmapUniforms: Map<String, Int> = emptyMap(),
  ): Int

  /**
   * LOCAL PATCH (rc-players): writes a parametric `AddMesh2D` (opcode 104, `TYPE_EXPRESSION`) and
   * returns its id, as AndroidX's `RemoteComposeWriter.addMesh2D` does.
   *
   * Every channel is an RPN float expression over the mesh's domain parameters `u` and `v` (`VAR1`
   * / `VAR2`, see [Mesh2D.U] and [Mesh2D.V]), at most 32 words, or null when absent: an absent
   * position takes the [layout]'s default geometry (the unit square for a grid), absent uv is the
   * identity mapping and with no colour channel at all the mesh has no vertex colours. Channels may
   * reference any other float id, `animationTime` included, so a mesh animates for free.
   *
   * With [antialiasWidth] the mesh grows an alpha-fading skirt that wide (`FLAG_ANTIALIAS`), which
   * needs at least one colour channel.
   *
   * The 2D mesh operations are experimental: the document's header is given the experimental
   * profile (and the AndroidX one, unless it names widgets), as remote-core reads them only there.
   */
  public fun addMesh2D(
    layout: Int,
    uCount: Int,
    vCount: Int,
    x: FloatArray? = null,
    y: FloatArray? = null,
    texU: FloatArray? = null,
    texV: FloatArray? = null,
    alpha: FloatArray? = null,
    red: FloatArray? = null,
    green: FloatArray? = null,
    blue: FloatArray? = null,
    width: FloatArray? = null,
    aux: Int = 0,
    antialiasWidth: Float? = null,
  ): Int

  /**
   * LOCAL PATCH (rc-players): writes a literal `AddMesh2D` (`TYPE_VALUES`, or `TYPE_F16_VALUES`
   * with [halfFloat]): a triangle list of 16-bit [indices] over x,y [vertices], with optional u,v
   * pairs [uv] (normalised) and packed ARGB [colors] per vertex. [layout], [uCount] and [vCount]
   * describe the grid, if the vertices form one, for `MatrixFromMesh2D`.
   */
  public fun addMesh2DValues(
    indices: IntArray,
    vertices: FloatArray,
    uv: FloatArray? = null,
    colors: IntArray? = null,
    halfFloat: Boolean = false,
    layout: Int = Mesh2D.LAYOUT_GRID,
    uCount: Int = 0,
    vCount: Int = 0,
  ): Int

  /**
   * LOCAL PATCH (rc-players): writes `DrawMesh2D` (opcode 105), drawing [meshId] with the current
   * paint, textured by the bitmap [imageId] (0 for none).
   */
  public fun drawMesh2D(meshId: Int, imageId: Int = 0, blend: Int = Mesh2D.BLEND_MODULATE)

  /**
   * LOCAL PATCH (rc-players): writes `MatrixFromMesh2D` (opcode 106), multiplying the mesh's local
   * frame at ([u], [v]) into the canvas matrix. [u] and [v] may be float ids.
   */
  public fun matrixFromMesh2D(meshId: Int, u: Float, v: Float, flags: Int = Mesh2D.MATRIX_FULL)

  public fun applyPaint(paint: PaintBundle)

  /**
   * Whether [id] belonged to a loop, pattern or for-each body that has ended. Such an id is
   * declared inside that body only (a player computes it there, or gives it a new id each time it
   * expands the body), so nothing written afterwards may read it: a caller that remembers the ids
   * it was given has to ask again for one that is retired.
   */
  public fun isRetired(id: Int): Boolean = false

  /**
   * Begins a section of global operations, as `RemoteComposeWriter.beginGlobal`: what is written
   * until [endGlobal] is moved ahead of the root, wherever it is written from. Every other
   * operation, a declaration included, is written where it is made.
   */
  public fun beginGlobal() {}

  /** Ends the section [beginGlobal] began. */
  public fun endGlobal() {}

  /** Returns and clears whether the next paint must be emitted as a complete state. */
  public fun checkAndClearForceSendingNewPaint(): Boolean

  public fun save()

  public fun restore()

  public fun translate(dx: Float, dy: Float)

  public fun scale(scaleX: Float, scaleY: Float, centerX: Float, centerY: Float)

  /** A scale about the origin, as `RemoteComposeWriter.scale(float, float)`. */
  public fun scale(scaleX: Float, scaleY: Float) {
    scale(scaleX, scaleY, Float.NaN, Float.NaN)
  }

  public fun rotate(angle: Float, centerX: Float, centerY: Float)

  /** A rotation about the origin, as `RemoteComposeWriter.rotate(float)`. */
  public fun rotate(angle: Float) {
    rotate(angle, Float.NaN, Float.NaN)
  }

  public fun skew(skewX: Float, skewY: Float)

  public fun clipRect(left: Float, top: Float, right: Float, bottom: Float)

  public fun drawRect(left: Float, top: Float, right: Float, bottom: Float)

  public fun drawRoundRect(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    radiusX: Float,
    radiusY: Float,
  )

  public fun drawCircle(centerX: Float, centerY: Float, radius: Float)

  public fun drawOval(left: Float, top: Float, right: Float, bottom: Float)

  public fun drawArc(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    startAngle: Float,
    sweepAngle: Float,
  )

  public fun drawSector(
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    startAngle: Float,
    sweepAngle: Float,
  )

  public fun drawLine(x1: Float, y1: Float, x2: Float, y2: Float)

  public fun drawPath(pathId: Int)

  public fun drawBitmap(
    imageId: Int,
    left: Float,
    top: Float,
    right: Float,
    bottom: Float,
    contentDescriptionId: Int,
  )

  public fun drawComponentContent()

  public fun addClipPath(pathId: Int)

  public fun drawTweenPath(path1Id: Int, path2Id: Int, tween: Float, start: Float, stop: Float)

  public fun drawTextOnPath(
    textId: Int,
    pathId: Int,
    horizontalOffset: Float,
    verticalOffset: Float,
  )

  /**
   * Draws [start] to [end] of the text [textId] with the bitmap font [bitmapFontId] at ([x], [y]),
   * as `RemoteComposeWriter.drawBitmapFontTextRun` (`DRAW_BITMAP_FONT_TEXT_RUN`, 48). An [end] of
   * -1 is the end of the text.
   */
  public fun drawBitmapFontTextRun(
    textId: Int,
    bitmapFontId: Int,
    start: Int,
    end: Int,
    x: Float,
    y: Float,
    glyphSpacing: Float,
  )

  /**
   * Draws [start] to [end] of the text [textId] with the bitmap font [bitmapFontId] along the path
   * [pathId], [yAdj] away from it, as `RemoteComposeWriter.drawBitmapFontTextRunOnPath`
   * (`DRAW_BITMAP_FONT_TEXT_RUN_ON_PATH`, 49).
   */
  public fun drawBitmapFontTextRunOnPath(
    textId: Int,
    bitmapFontId: Int,
    pathId: Int,
    start: Int,
    end: Int,
    yAdj: Float,
    glyphSpacing: Float,
  )

  /**
   * A float holding the [attribute] (a [TextAttribute] constant) of the text [textId] measured with
   * the current paint, as `RemoteComposeWriter.textAttribute` (`ATTRIBUTE_TEXT`, 170).
   */
  public fun textAttribute(textId: Int, attribute: Short): Float

  /** As `RemoteComposeWriter.drawTextRun(String, …)`: [text] added as a text, then the run. */
  public fun drawTextRun(
    text: String,
    start: Int,
    end: Int,
    contextStart: Int,
    contextEnd: Int,
    x: Float,
    y: Float,
    isRtl: Boolean,
  ) {
    drawTextRun(addText(text), start, end, contextStart, contextEnd, x, y, isRtl)
  }

  public fun drawTextRun(
    textId: Int,
    start: Int,
    end: Int,
    contextStart: Int,
    contextEnd: Int,
    x: Float,
    y: Float,
    isRtl: Boolean,
  )

  public fun drawTextAnchored(
    textId: Int,
    anchorX: Float,
    anchorY: Float,
    panX: Float,
    panY: Float,
    flags: Int,
  )

  public fun drawTextOnCircle(
    textId: Int,
    centerX: Float,
    centerY: Float,
    radius: Float,
    startAngle: Float,
    warpRadiusOffset: Float,
    alignment: DrawTextOnCircle.Alignment,
    placement: DrawTextOnCircle.Placement,
  )

  public fun drawScaledBitmap(
    imageId: Int,
    srcLeft: Float,
    srcTop: Float,
    srcRight: Float,
    srcBottom: Float,
    dstLeft: Float,
    dstTop: Float,
    dstRight: Float,
    dstBottom: Float,
    scaleType: Int,
    scaleFactor: Float,
    contentDescription: String?,
  )
}

/** `DrawToBitmap.MODE_COMPONENT_ID`: the color argument names the component to draw. */
private const val DrawToBitmapModeComponentId = 2

public data class BitmapFontGlyph(
  val chars: String,
  val bitmapId: Int,
  val marginLeft: Short,
  val marginTop: Short,
  val marginRight: Short,
  val marginBottom: Short,
  val width: Short,
  val height: Short,
)

/** `NamedVariable`'s type constants, as AndroidX's `remote-core` names them. */
public object NamedVariable {
  public const val STRING_TYPE: Int = 0
  public const val FLOAT_TYPE: Int = 1
  public const val COLOR_TYPE: Int = 2
  public const val IMAGE_TYPE: Int = 3
  public const val INT_TYPE: Int = 4
  public const val LONG_TYPE: Int = 5
  public const val FLOAT_ARRAY_TYPE: Int = 6
}

/** `ComponentValue`'s type constants, as AndroidX's `remote-core` names them. */
public object ComponentValue {
  public const val WIDTH: Int = 0
  public const val HEIGHT: Int = 1
  public const val POS_X: Int = 2
  public const val POS_Y: Int = 3
  public const val POS_ROOT_X: Int = 4
  public const val POS_ROOT_Y: Int = 5
}

/**
 * AndroidX's name for the writer. The Kotlin carried from `remote-creation-expression` and
 * `remote-creation-compose` is typed against
 * `androidx.compose.remote.creation.RemoteComposeWriter`, a Java class; here that name is this
 * interface, so the carried text can stand.
 */
public typealias RemoteComposeWriter = RemoteWriter

// `PathAppend`'s commands, which `PathData`'s are too.
private const val PathMove = 10

private const val PathLine = 11

private const val PathQuadratic = 12

private const val PathClose = 15
