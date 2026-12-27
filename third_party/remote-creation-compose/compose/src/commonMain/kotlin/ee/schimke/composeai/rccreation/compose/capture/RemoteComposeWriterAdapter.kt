/*
 * Copyright 2026 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package ee.schimke.composeai.rccreation.compose.capture

import androidx.annotation.RestrictTo
import ee.schimke.composeai.rccreation.common.BitmapFontGlyph
import ee.schimke.composeai.rccreation.common.DrawTextOnCircle
import ee.schimke.composeai.rccreation.common.PaintBundle
import ee.schimke.composeai.rccreation.common.RemoteComposeWriter
import ee.schimke.composeai.rccreation.common.RemoteDocumentWriter as KotlinRemoteDocumentWriter
import ee.schimke.composeai.rccreation.compose.vector.addPathString
import ee.schimke.composeai.rccreation.document.MaybeVariableFloat
import ee.schimke.composeai.rccreation.document.NanEncoding
import ee.schimke.composeai.rccreation.document.RemoteArrayId
import ee.schimke.composeai.rccreation.document.RemoteBitmapGlyph
import ee.schimke.composeai.rccreation.document.RemoteBitmapId
import ee.schimke.composeai.rccreation.document.RemoteColorId
import ee.schimke.composeai.rccreation.document.RemoteCustomProperty
import ee.schimke.composeai.rccreation.document.RemoteDocumentWriter
import ee.schimke.composeai.rccreation.document.RemoteFloatId
import ee.schimke.composeai.rccreation.document.RemoteFontId
import ee.schimke.composeai.rccreation.document.RemoteIntId
import ee.schimke.composeai.rccreation.document.RemoteLongId
import ee.schimke.composeai.rccreation.document.RemotePaintWriter
import ee.schimke.composeai.rccreation.document.RemotePathId
import ee.schimke.composeai.rccreation.document.RemoteShaderId
import ee.schimke.composeai.rccreation.document.RemoteStringId
import ee.schimke.composeai.rccreation.document.RetiredIds

/**
 * Adapts a legacy [RemoteComposeWriter] to [RemoteDocumentWriter], encapsulating all `PaintBundle`,
 * `RecordingModifier`, and `RemoteComposeBuffer` interactions in one place.
 */
@RestrictTo(RestrictTo.Scope.LIBRARY_GROUP)
// KMP (rc-players): the adapter is over the fork's Kotlin writer (`RemoteWriter`), which mirrors
// most of `RemoteComposeWriter`'s methods. What differs:
//  - The component last recorded is the creation state's ([lastComponentId] is given it), as the
//    Kotlin writer takes each component's id from its caller and keeps none of its own.
//  - Layouts, text and image components are recorded as the fork's `WriterOp`s
//    (`CanvasOperationBuffer`) and written when the canvas flushes, never through these methods;
//    they fail if called.
//  - What the Kotlin writer has no operation for fails if called: actions (written as the fork's
//    `RemoteActionData`), `drawBitmapInt`, `drawBitmapTextAnchored` and two-point conical
// gradients.
public class RemoteComposeWriterAdapter(
    public val delegate: RemoteComposeWriter,
    private val platform: RemoteCapturePlatform,
    private val lastComponentIdProvider: () -> Int = { -1 },
) : RemoteDocumentWriter, RetiredIds {

    // ---- 1. Lifecycle, State & Global Hoisting ----

    // KMP (rc-players): see the class comment; the Kotlin writer counts no bytes and has no
    // callback.
    override val bytesWritten: Int
        get() = (delegate as? KotlinRemoteDocumentWriter)?.encodeToByteArray()?.size ?: 0

    override val lastComponentId: Int
        get() = lastComponentIdProvider()

    // LOCAL PATCH (rc-players): see [RetiredIds].
    override fun isRetired(id: Int): Boolean = delegate.isRetired(id)

    override val writerCallback: Any?
        get() = null

    override fun allocateId(): Int = delegate.nextId()

    override fun allocateFloatId(): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.reserveFloatVariable()))

    override fun beginGlobal() {
        delegate.beginGlobal()
    }

    override fun endGlobal() {
        delegate.endGlobal()
    }

    override fun checkAndClearForceSendingNewPaint(): Boolean =
        delegate.checkAndClearForceSendingNewPaint()

    // KMP (rc-players): only the Kotlin writer's document class encodes.
    override fun toByteArray(): ByteArray =
        (delegate as KotlinRemoteDocumentWriter).encodeToByteArray()

    // ---- 2. Component Values ----

    // KMP (rc-players): the Kotlin writer names the component a value is bound to; without one, it
    // is [lastComponentId].
    override fun addComponentValue(type: Int): RemoteFloatId {
        val id = allocateFloatId()
        bindComponentValue(id, type, lastComponentId)
        return id
    }

    override fun dataIdScope(scope: Long) {
        delegate.dataIdScope(scope)
    }

    override fun bindComponentValue(valueId: RemoteFloatId, type: Int, componentId: Int) {
        delegate.addComponentValue(
            type,
            if (componentId == -1) lastComponentId else componentId,
            NanEncoding.asNan(valueId.id),
        )
    }

    // ---- 3. Variables, Constants & Expressions ----

    override fun addFloatConstant(value: Float): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.addFloatConstant(value)))

    override fun addMutableFloat(initialValue: Float): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.floatExpression(initialValue)))

    override fun addNamedFloat(name: String, initialValue: Float): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.addNamedFloat(name, initialValue)))

    override fun addFloatExpression(vararg values: Float): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.floatExpression(*values)))

    override fun addAnimatedFloat(expression: FloatArray, animation: FloatArray?): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.floatExpression(expression, animation)))

    override fun addIntConstant(value: Int): RemoteIntId =
        RemoteIntId(NanEncoding.decodeLongId(delegate.addInteger(value)))

    override fun addMutableInt(initialValue: Int): RemoteIntId =
        RemoteIntId(NanEncoding.decodeLongId(delegate.addInteger(initialValue)))

    override fun addNamedInt(name: String, initialValue: Int): RemoteIntId =
        RemoteIntId(NanEncoding.decodeLongId(delegate.addNamedInt(name, initialValue)))

    override fun addIntegerExpression(vararg values: Long): RemoteIntId =
        RemoteIntId(NanEncoding.decodeLongId(delegate.integerExpression(*values)))

    override fun addLongConstant(value: Long): RemoteLongId = RemoteLongId(delegate.addLong(value))

    override fun addMutableLong(initialValue: Long): RemoteLongId =
        RemoteLongId(delegate.addLong(initialValue))

    override fun addNamedLong(name: String, initialValue: Long): RemoteLongId =
        RemoteLongId(delegate.addNamedLong(name, initialValue))

    override fun setNamedVariable(id: Int, name: String, type: Int) {
        delegate.setNamedVariable(id, name, type)
    }

    // ---- 4. Colors ----

    override fun addColorConstant(color: Int): RemoteColorId =
        RemoteColorId(delegate.addColor(color))

    override fun addNamedColor(name: String, initialColor: Int): RemoteColorId =
        RemoteColorId(delegate.addNamedColor(name, initialColor))

    override fun addThemedColor(lightId: RemoteColorId, darkId: RemoteColorId): RemoteColorId =
        throw UnsupportedOperationException(
            "addThemedColor(RemoteColorId, RemoteColorId) is not yet supported by RemoteComposeWriterAdapter",
        )

    override fun addPropertyBundleLookupOperation(
        valueId: RemoteIntId,
        componentId: Int,
        propertyId: Int,
        defaultValue: Int,
    ) {
        throw UnsupportedOperationException(
            "addPropertyBundleLookupOperation is not yet supported by RemoteComposeWriterAdapter",
        )
    }

    override fun addPropertyBundleLookupOperation(
        valueId: RemoteIntId,
        propertyId: Int,
        defaultValue: Int,
    ) {
        throw UnsupportedOperationException(
            "addPropertyBundleLookupOperation is not yet supported by RemoteComposeWriterAdapter",
        )
    }

    override fun addPropertyBundleLookup(
        componentId: Int,
        propertyId: Int,
        defaultValue: Int,
    ): RemoteIntId =
        throw UnsupportedOperationException(
            "addPropertyBundleLookup is not yet supported by RemoteComposeWriterAdapter",
        )

    override fun addPropertyBundleLookup(propertyId: Int, defaultValue: Int): RemoteIntId =
        throw UnsupportedOperationException(
            "addPropertyBundleLookup is not yet supported by RemoteComposeWriterAdapter",
        )

    override fun addThemedColor(
        groupName: String,
        @Suppress("NoByteOrShort") lightId: Short,
        @Suppress("NoByteOrShort") darkId: Short,
        lightFallback: Int,
        darkFallback: Int,
    ): RemoteColorId =
        RemoteColorId(
            delegate
                .addThemedColor(groupName, lightId, darkId, lightFallback, darkFallback)
                .toInt(),
        )

    /**
     * The writer answers with a colour expression's id as a `Short`, as upstream's does. A keyed id
     * (a streamed document's) is 0x8000 or more, which a `Short` holds as a negative number.
     */
    private fun colorId(id: Short): RemoteColorId = RemoteColorId(id.toInt() and 0xffff)

    override fun addColorExpressionArgb(
        alpha: MaybeVariableFloat,
        red: MaybeVariableFloat,
        green: MaybeVariableFloat,
        blue: MaybeVariableFloat,
    ): RemoteColorId =
        colorId(
            delegate.addColorExpression(
                alpha.floatValue,
                red.floatValue,
                green.floatValue,
                blue.floatValue,
            ),
        )

    override fun addColorExpressionHsv(
        alpha: Int,
        hue: MaybeVariableFloat,
        saturation: MaybeVariableFloat,
        value: MaybeVariableFloat,
    ): RemoteColorId =
        colorId(
            delegate.addColorExpression(
                alpha,
                hue.floatValue,
                saturation.floatValue,
                value.floatValue,
            ),
        )

    override fun addColorTween(color1: Int, color2: Int, tween: MaybeVariableFloat): RemoteColorId =
        colorId(delegate.addColorExpression(color1, color2, tween.floatValue))

    override fun addColorIdTween(
        colorId1: RemoteColorId,
        colorId2: RemoteColorId,
        tween: MaybeVariableFloat,
    ): RemoteColorId =
        colorId(
            delegate.addColorExpression(
                colorId1.id.toShort(),
                colorId2.id.toShort(),
                tween.floatValue,
            ),
        )

    override fun getColorAttribute(baseColorId: RemoteColorId, attributeType: Int): RemoteFloatId =
        RemoteFloatId(
            NanEncoding.idFromNan(
                delegate.getColorAttribute(baseColorId.id, attributeType.toShort()),
            ),
        )

    // ---- 5. Strings, Arrays, Lists, Time & Matrices ----

    override fun addText(text: String): RemoteStringId = RemoteStringId(delegate.addText(text))

    override fun addMutableText(initialValue: String): RemoteStringId =
        RemoteStringId(delegate.addMutableText(initialValue))

    override fun addNamedString(name: String, initialValue: String): RemoteStringId =
        RemoteStringId(delegate.addNamedString(name, initialValue))

    override fun textFromFloat(
        value: MaybeVariableFloat,
        digitsBefore: Int,
        digitsAfter: Int,
        flags: Int,
    ): RemoteStringId =
        RemoteStringId(
            delegate.createTextFromFloat(
                value.floatValue,
                digitsBefore.toShort(),
                digitsAfter.toShort(),
                flags,
            ),
        )

    override fun textMerge(first: RemoteStringId, second: RemoteStringId): RemoteStringId =
        RemoteStringId(delegate.textMerge(first.id, second.id))

    override fun textSubtext(
        textId: RemoteStringId,
        start: MaybeVariableFloat,
        len: MaybeVariableFloat,
    ): RemoteStringId =
        RemoteStringId(delegate.textSubtext(textId.id, start.floatValue, len.floatValue))

    override fun textTransform(
        textId: RemoteStringId,
        start: MaybeVariableFloat,
        len: MaybeVariableFloat,
        operation: Int,
    ): RemoteStringId =
        RemoteStringId(
            delegate.textTransform(textId.id, start.floatValue, len.floatValue, operation),
        )

    override fun textLength(textId: RemoteStringId): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.textLength(textId.id)))

    override fun textAttribute(textId: RemoteStringId, attributeType: Int): RemoteFloatId =
        RemoteFloatId(
            NanEncoding.idFromNan(delegate.textAttribute(textId.id, attributeType.toShort())),
        )

    override fun textLookup(arrayId: RemoteArrayId, index: MaybeVariableFloat): RemoteStringId =
        RemoteStringId(delegate.textLookup(arrayId.toNanFloat(), index.floatValue))

    override fun textLookup(arrayId: RemoteArrayId, indexId: RemoteIntId): RemoteStringId =
        RemoteStringId(delegate.textLookup(arrayId.toNanFloat(), indexId.id))

    override fun addIdList(ids: IntArray): RemoteArrayId =
        RemoteArrayId(NanEncoding.idFromNan(delegate.addList(ids)))

    override fun idLookup(arrayId: RemoteArrayId, index: MaybeVariableFloat, destId: Int): Int {
        if (destId != -1) {
            delegate.buffer.idLookup(destId, arrayId.toNanFloat(), index.floatValue)
            return destId
        }
        return delegate.idLookup(arrayId.toNanFloat(), index.floatValue)
    }

    override fun addFloatArray(values: FloatArray): RemoteArrayId =
        RemoteArrayId(NanEncoding.idFromNan(delegate.addFloatArray(values)))

    override fun addDynamicFloatArray(size: MaybeVariableFloat): RemoteArrayId =
        RemoteArrayId(NanEncoding.idFromNan(delegate.addDynamicFloatArray(size.floatValue)))

    override fun setArrayValue(
        arrayId: RemoteArrayId,
        index: MaybeVariableFloat,
        value: MaybeVariableFloat,
    ) {
        delegate.setArrayValue(arrayId.id, index.floatValue, value.floatValue)
    }

    override fun timeAttribute(longId: RemoteLongId, attributeType: Int): RemoteFloatId =
        RemoteFloatId(
            NanEncoding.idFromNan(delegate.timeAttribute(longId.id, attributeType.toShort())),
        )

    override fun matrixExpression(vararg exp: Float): RemoteFloatId =
        RemoteFloatId(NanEncoding.idFromNan(delegate.matrixExpression(*exp)))

    // ---- 6. Bitmaps, Bitmap Fonts & Paths ----

    // KMP (rc-players): the fork's writer takes encoded images only, so the platform encodes them
    // here; an image it cannot encode is dropped.
    override fun addBitmap(image: Any): RemoteBitmapId =
        RemoteBitmapId(
            platform.pngOf(image)?.let { delegate.addBitmapPng(it.file, it.width, it.height) }
                ?: DroppedBitmapId,
        )

    override fun addNamedBitmap(name: String, image: Any): RemoteBitmapId =
        RemoteBitmapId(
            platform.pngOf(image)?.let {
                delegate.addNamedBitmapPng(name, it.file, it.width, it.height)
            } ?: DroppedBitmapId,
        )

    override fun addBitmapUrl(url: String, width: Int, height: Int): RemoteBitmapId =
        RemoteBitmapId(delegate.addBitmapUrl(url, width, height))

    override fun createBitmap(width: Int, height: Int): RemoteBitmapId =
        RemoteBitmapId(delegate.createBitmap(width, height))

    override fun bitmapAttribute(bitmapId: RemoteBitmapId, attributeType: Int): RemoteFloatId =
        RemoteFloatId(
            NanEncoding.idFromNan(delegate.bitmapAttribute(bitmapId.id, attributeType.toShort())),
        )

    override fun addBitmapFont(
        glyphs: List<RemoteBitmapGlyph>,
        @Suppress("NoByteOrShort", "PrimitiveInCollection") kerning: Map<String, Short>,
    ): RemoteFontId {
        val coreGlyphs =
            List(glyphs.size) { index ->
                val g = glyphs[index]
                BitmapFontGlyph(
                    g.chars,
                    g.bitmapId,
                    g.marginLeft,
                    g.marginTop,
                    g.marginRight,
                    g.marginBottom,
                    g.width,
                    g.height,
                )
            }
        return RemoteFontId(delegate.addBitmapFont(coreGlyphs, kerning))
    }

    override fun bitmapTextMeasure(
        textId: RemoteStringId,
        bitmapFontId: RemoteFontId,
        measureType: Int,
        glyphSpacing: MaybeVariableFloat,
    ): RemoteFloatId =
        RemoteFloatId(
            NanEncoding.idFromNan(
                delegate.bitmapTextMeasure(
                    textId.id,
                    bitmapFontId.id,
                    measureType,
                    glyphSpacing.floatValue,
                ),
            ),
        )

    override fun addPathData(pathData: FloatArray, winding: Int): RemotePathId =
        RemotePathId(delegate.addPathData(pathData, winding))

    // KMP (rc-players): the fork's writer takes path data only; the string is parsed into it
    // (`vector/RemoteWriterPathString.kt`), as `RemoteComposeWriter.addPathString` does.
    override fun addPathString(pathData: String): RemotePathId =
        RemotePathId(delegate.addPathString(pathData))

    @Suppress("PrimitiveInCollection")
    override fun addShader(
        shaderSource: String,
        floatUniforms: Map<String, List<MaybeVariableFloat>>,
        intUniforms: Map<String, IntArray>,
        bitmapUniforms: Map<String, RemoteBitmapId>,
    ): RemoteShaderId {
        // KMP (rc-players): the fork's writer takes the uniforms whole, with the source as a text.
        for ((name, values) in intUniforms) {
            require(values.size in 1..4) {
                "Int uniform '$name' supports 1..4 values, got ${values.size}"
            }
        }
        return RemoteShaderId(
            delegate.addShader(
                delegate.addText(shaderSource),
                floatUniforms.mapValues { (_, values) ->
                    FloatArray(values.size) { values[it].floatValue }
                },
                intUniforms,
                bitmapUniforms.mapValues { (_, bitmapId) -> bitmapId.id },
            ),
        )
    }

    // ---- 7. Delta Paint ----

    override fun writePaint(block: (RemotePaintWriter) -> Unit) {
        val paintBundle = PaintBundle()
        val paintWriter = PaintBundleWriter(paintBundle)
        block(paintWriter)
        if (paintWriter.hasChanges) {
            delegate.applyPaint(paintBundle)
        }
    }

    // ---- 8. Canvas Drawing, Transforms, Control Flow & Loom Patterns ----

    override fun save() {
        delegate.save()
    }

    override fun restore() {
        delegate.restore()
    }

    override fun translate(dx: MaybeVariableFloat, dy: MaybeVariableFloat) {
        delegate.translate(dx.floatValue, dy.floatValue)
    }

    override fun scale(
        scaleX: MaybeVariableFloat,
        scaleY: MaybeVariableFloat,
        pivotX: MaybeVariableFloat,
        pivotY: MaybeVariableFloat,
    ) {
        delegate.scale(
            scaleX.floatValue,
            scaleY.floatValue,
            pivotX.floatValue,
            pivotY.floatValue,
        )
    }

    override fun rotate(
        degrees: MaybeVariableFloat,
        pivotX: MaybeVariableFloat,
        pivotY: MaybeVariableFloat,
    ) {
        delegate.rotate(degrees.floatValue, pivotX.floatValue, pivotY.floatValue)
    }

    override fun skew(skewX: MaybeVariableFloat, skewY: MaybeVariableFloat) {
        delegate.skew(skewX.floatValue, skewY.floatValue)
    }

    override fun clipRect(
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        right: MaybeVariableFloat,
        bottom: MaybeVariableFloat,
    ) {
        delegate.clipRect(left.floatValue, top.floatValue, right.floatValue, bottom.floatValue)
    }

    override fun clipPath(pathId: RemotePathId, regionOp: Int) {
        // ClipPath.read unpacks pathId from bits 0..19 and regionOp from bits 24..31.
        val packed = if (regionOp == 0) pathId.id else (pathId.id and 0xFFFFF) or (regionOp shl 24)
        delegate.addClipPath(packed)
    }

    override fun drawContent() {
        delegate.drawComponentContent()
    }

    override fun drawRect(
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        right: MaybeVariableFloat,
        bottom: MaybeVariableFloat,
    ) {
        delegate.drawRect(left.floatValue, top.floatValue, right.floatValue, bottom.floatValue)
    }

    override fun drawRoundRect(
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        right: MaybeVariableFloat,
        bottom: MaybeVariableFloat,
        radiusX: MaybeVariableFloat,
        radiusY: MaybeVariableFloat,
    ) {
        delegate.drawRoundRect(
            left.floatValue,
            top.floatValue,
            right.floatValue,
            bottom.floatValue,
            radiusX.floatValue,
            radiusY.floatValue,
        )
    }

    override fun drawCircle(
        centerX: MaybeVariableFloat,
        centerY: MaybeVariableFloat,
        radius: MaybeVariableFloat,
    ) {
        delegate.drawCircle(centerX.floatValue, centerY.floatValue, radius.floatValue)
    }

    override fun drawOval(
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        right: MaybeVariableFloat,
        bottom: MaybeVariableFloat,
    ) {
        delegate.drawOval(left.floatValue, top.floatValue, right.floatValue, bottom.floatValue)
    }

    override fun drawArc(
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        right: MaybeVariableFloat,
        bottom: MaybeVariableFloat,
        startAngle: MaybeVariableFloat,
        sweepAngle: MaybeVariableFloat,
    ) {
        delegate.drawArc(
            left.floatValue,
            top.floatValue,
            right.floatValue,
            bottom.floatValue,
            startAngle.floatValue,
            sweepAngle.floatValue,
        )
    }

    override fun drawSector(
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        right: MaybeVariableFloat,
        bottom: MaybeVariableFloat,
        startAngle: MaybeVariableFloat,
        sweepAngle: MaybeVariableFloat,
    ) {
        delegate.drawSector(
            left.floatValue,
            top.floatValue,
            right.floatValue,
            bottom.floatValue,
            startAngle.floatValue,
            sweepAngle.floatValue,
        )
    }

    override fun drawLine(
        x1: MaybeVariableFloat,
        y1: MaybeVariableFloat,
        x2: MaybeVariableFloat,
        y2: MaybeVariableFloat,
    ) {
        delegate.drawLine(x1.floatValue, y1.floatValue, x2.floatValue, y2.floatValue)
    }

    override fun drawPath(pathId: RemotePathId) {
        delegate.drawPath(pathId.id)
    }

    override fun drawTweenPath(
        path1Id: RemotePathId,
        path2Id: RemotePathId,
        tween: MaybeVariableFloat,
        start: MaybeVariableFloat,
        stop: MaybeVariableFloat,
    ) {
        delegate.drawTweenPath(
            path1Id.id,
            path2Id.id,
            tween.floatValue,
            start.floatValue,
            stop.floatValue,
        )
    }

    override fun drawBitmap(
        imageId: RemoteBitmapId,
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        contentDescription: String?,
    ) {
        // KMP (rc-players): the fork's writer draws a bitmap into a rectangle only.
        notInForkWriter("drawBitmap")
    }

    override fun drawBitmap(
        imageId: RemoteBitmapId,
        left: MaybeVariableFloat,
        top: MaybeVariableFloat,
        right: MaybeVariableFloat,
        bottom: MaybeVariableFloat,
        contentDescription: String?,
    ) {
        delegate.drawBitmap(
            imageId.id,
            left.floatValue,
            top.floatValue,
            right.floatValue,
            bottom.floatValue,
            contentDescriptionId(contentDescription),
        )
    }

    override fun drawScaledBitmap(
        imageId: RemoteBitmapId,
        srcLeft: MaybeVariableFloat,
        srcTop: MaybeVariableFloat,
        srcRight: MaybeVariableFloat,
        srcBottom: MaybeVariableFloat,
        dstLeft: MaybeVariableFloat,
        dstTop: MaybeVariableFloat,
        dstRight: MaybeVariableFloat,
        dstBottom: MaybeVariableFloat,
        scaleType: Int,
        scaleFactor: MaybeVariableFloat,
        contentDescription: String?,
    ) {
        delegate.drawScaledBitmap(
            imageId.id,
            srcLeft.floatValue,
            srcTop.floatValue,
            srcRight.floatValue,
            srcBottom.floatValue,
            dstLeft.floatValue,
            dstTop.floatValue,
            dstRight.floatValue,
            dstBottom.floatValue,
            scaleType,
            scaleFactor.floatValue,
            contentDescription,
        )
    }

    override fun drawBitmapInt(
        imageId: RemoteBitmapId,
        srcLeft: Int,
        srcTop: Int,
        srcRight: Int,
        srcBottom: Int,
        dstLeft: Int,
        dstTop: Int,
        dstRight: Int,
        dstBottom: Int,
        contentDescription: String?,
    ) {
        // KMP (rc-players): the fork's writer has no integer-rectangle bitmap draw.
        notInForkWriter("drawBitmapInt")
    }

    override fun drawTextRun(
        textId: RemoteStringId,
        start: Int,
        end: Int,
        contextStart: Int,
        contextEnd: Int,
        x: MaybeVariableFloat,
        y: MaybeVariableFloat,
        rtl: Boolean,
    ) {
        delegate.drawTextRun(
            textId.id,
            start,
            end,
            contextStart,
            contextEnd,
            x.floatValue,
            y.floatValue,
            rtl,
        )
    }

    override fun drawTextAnchored(
        textId: RemoteStringId,
        x: MaybeVariableFloat,
        y: MaybeVariableFloat,
        panX: MaybeVariableFloat,
        panY: MaybeVariableFloat,
        flags: Int,
    ) {
        delegate.drawTextAnchored(
            textId.id,
            x.floatValue,
            y.floatValue,
            panX.floatValue,
            panY.floatValue,
            flags,
        )
    }

    override fun drawTextOnPath(
        textId: RemoteStringId,
        pathId: RemotePathId,
        hOffset: MaybeVariableFloat,
        vOffset: MaybeVariableFloat,
    ) {
        delegate.drawTextOnPath(textId.id, pathId.id, hOffset.floatValue, vOffset.floatValue)
    }

    override fun drawTextOnCircle(
        textId: RemoteStringId,
        centerX: MaybeVariableFloat,
        centerY: MaybeVariableFloat,
        radius: MaybeVariableFloat,
        startAngle: MaybeVariableFloat,
        warpRadiusOffset: MaybeVariableFloat,
        alignment: Int,
        placement: Int,
    ) {
        delegate.drawTextOnCircle(
            textId.id,
            centerX.floatValue,
            centerY.floatValue,
            radius.floatValue,
            startAngle.floatValue,
            warpRadiusOffset.floatValue,
            DrawTextOnCircle.Alignment.entries[alignment],
            DrawTextOnCircle.Placement.entries[placement],
        )
    }

    override fun drawBitmapFontTextRun(
        textId: RemoteStringId,
        bitmapFontId: RemoteFontId,
        start: Int,
        end: Int,
        x: MaybeVariableFloat,
        y: MaybeVariableFloat,
        glyphSpacing: MaybeVariableFloat,
    ) {
        delegate.drawBitmapFontTextRun(
            textId.id,
            bitmapFontId.id,
            start,
            end,
            x.floatValue,
            y.floatValue,
            glyphSpacing.floatValue,
        )
    }

    override fun drawBitmapFontTextRunOnPath(
        textId: RemoteStringId,
        bitmapFontId: RemoteFontId,
        pathId: RemotePathId,
        start: Int,
        end: Int,
        yAdj: MaybeVariableFloat,
        glyphSpacing: MaybeVariableFloat,
    ) {
        delegate.drawBitmapFontTextRunOnPath(
            textId.id,
            bitmapFontId.id,
            pathId.id,
            start,
            end,
            yAdj.floatValue,
            glyphSpacing.floatValue,
        )
    }

    override fun drawBitmapTextAnchored(
        textId: RemoteStringId,
        bitmapFontId: RemoteFontId,
        start: MaybeVariableFloat,
        end: MaybeVariableFloat,
        x: MaybeVariableFloat,
        y: MaybeVariableFloat,
        panX: MaybeVariableFloat,
        panY: MaybeVariableFloat,
        glyphSpacing: MaybeVariableFloat,
    ) {
        // KMP (rc-players): the fork's writer has no anchored bitmap-font text.
        notInForkWriter("drawBitmapTextAnchored")
    }

    override fun drawOnBitmap(bitmapId: RemoteBitmapId, mode: Int, color: Int) {
        delegate.drawOnBitmap(bitmapId.id, mode, color)
    }

    override fun conditionalOperations(
        type: Int,
        a: MaybeVariableFloat,
        b: MaybeVariableFloat,
        content: () -> Unit,
    ) {
        delegate.conditionalOperations(type, a.floatValue, b.floatValue, content)
    }

    override fun startLoop(
        indexId: Int,
        from: MaybeVariableFloat,
        step: MaybeVariableFloat,
        until: MaybeVariableFloat,
    ) {
        delegate.startLoop(indexId, from.floatValue, step.floatValue, until.floatValue)
    }

    override fun endLoop() {
        delegate.endLoop()
    }

    override fun definePattern(patternId: Int, paramIds: IntArray) {
        delegate.definePattern(patternId, paramIds)
    }

    override fun endPatternDefine() {
        delegate.endPatternDefine()
    }

    override fun inflatePattern(patternId: Int, argIds: IntArray) {
        delegate.buffer.inflatePattern(patternId, argIds)
    }

    override fun endPatternInflation() {
        delegate.buffer.endPatternInflation()
    }

    override fun startPatternForEach(collectionId: Int, itemId: Int) {
        delegate.buffer.addPatternForEach(collectionId, itemId)
    }

    override fun endPatternForEach() {
        delegate.buffer.endPatternForEach()
    }

    // ---- 9. Layout Containers ----

    override fun startRoot(componentId: Int): Int = recordedAsWriterOp("startRoot")

    override fun endRoot(): Unit = recordedAsWriterOp("endRoot")

    override fun root(componentId: Int, content: () -> Unit): Unit = recordedAsWriterOp("root")

    override fun startBox(
        horizontalAlignment: Int,
        verticalAlignment: Int,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startBox")

    override fun endBox(): Unit = recordedAsWriterOp("endBox")

    override fun startFitBox(
        horizontalAlignment: Int,
        verticalAlignment: Int,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startFitBox")

    override fun endFitBox(): Unit = recordedAsWriterOp("endFitBox")

    override fun startRow(
        horizontalAlignment: Int,
        verticalAlignment: Int,
        spacedBy: MaybeVariableFloat,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startRow")

    override fun endRow(): Unit = recordedAsWriterOp("endRow")

    override fun startColumn(
        horizontalAlignment: Int,
        verticalAlignment: Int,
        spacedBy: MaybeVariableFloat,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startColumn")

    override fun endColumn(): Unit = recordedAsWriterOp("endColumn")

    override fun startCollapsibleRow(
        horizontalAlignment: Int,
        verticalAlignment: Int,
        spacedBy: MaybeVariableFloat,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startCollapsibleRow")

    override fun endCollapsibleRow(): Unit = recordedAsWriterOp("endCollapsibleRow")

    override fun startCollapsibleColumn(
        horizontalAlignment: Int,
        verticalAlignment: Int,
        spacedBy: MaybeVariableFloat,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startCollapsibleColumn")

    override fun endCollapsibleColumn(): Unit = recordedAsWriterOp("endCollapsibleColumn")

    override fun startFlow(
        positioning: Int,
        verticalAlignment: Int,
        maxItemsInEachRow: Int,
        maxLines: Int,
        spacedBy: MaybeVariableFloat,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startFlow")

    override fun endFlow(): Unit = recordedAsWriterOp("endFlow")

    override fun startStateLayout(indexId: Int, componentId: Int, modifiers: () -> Unit): Unit =
        recordedAsWriterOp("startStateLayout")

    override fun endStateLayout(): Unit = recordedAsWriterOp("endStateLayout")

    override fun startCanvas(componentId: Int, modifiers: () -> Unit): Int =
        recordedAsWriterOp("startCanvas")

    override fun endCanvas(): Unit = recordedAsWriterOp("endCanvas")

    override fun startCanvasOperations() {
        delegate.startCanvasOperations()
    }

    override fun endCanvasOperations() {
        delegate.endCanvasOperations()
    }

    override fun imageComponent(
        imageId: RemoteBitmapId,
        scaleType: Int,
        alpha: MaybeVariableFloat,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("imageComponent")

    override fun addTextStyle(
        color: Int?,
        colorId: Int?,
        fontSize: MaybeVariableFloat?,
        minFontSize: MaybeVariableFloat?,
        maxFontSize: MaybeVariableFloat?,
        fontStyle: Int?,
        fontWeight: MaybeVariableFloat?,
        fontFamily: String?,
        textAlign: Int?,
        overflow: Int?,
        maxLines: Int?,
        letterSpacing: MaybeVariableFloat?,
        lineHeightAdd: MaybeVariableFloat?,
        lineHeightMultiplier: MaybeVariableFloat?,
        lineBreakStrategy: Int?,
        hyphenationFrequency: Int?,
        justificationMode: Int?,
        underline: Boolean?,
        strikethrough: Boolean?,
        fontAxisNames: Array<String>?,
        @Suppress("PrimitiveInCollection") fontAxisValues: List<MaybeVariableFloat>?,
        autosize: Boolean?,
        parentId: Int,
    ): Int = recordedAsWriterOp("addTextStyle")

    override fun textComponent(
        textId: RemoteStringId,
        styleId: Int,
        flags: Int,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("textComponent")

    override fun textComponent(
        textId: RemoteStringId,
        color: Int,
        colorId: Int,
        fontSize: MaybeVariableFloat,
        minFontSize: MaybeVariableFloat?,
        maxFontSize: MaybeVariableFloat?,
        fontStyle: Int,
        fontWeight: MaybeVariableFloat,
        fontFamily: String?,
        textAlign: Int,
        overflow: Int,
        maxLines: Int,
        letterSpacing: MaybeVariableFloat,
        lineHeightAdd: MaybeVariableFloat,
        lineHeightMultiplier: MaybeVariableFloat,
        lineBreakStrategy: Int,
        hyphenationFrequency: Int,
        justificationMode: Int,
        underline: Boolean,
        strikethrough: Boolean,
        fontAxisNames: Array<String>?,
        @Suppress("PrimitiveInCollection") fontAxisValues: List<MaybeVariableFloat>?,
        autosize: Boolean,
        flags: Int,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("textComponent")

    override fun startCustom(
        config: String,
        properties: List<RemoteCustomProperty>,
        componentId: Int,
        modifiers: () -> Unit,
    ): Unit = recordedAsWriterOp("startCustom")

    override fun endCustom(): Unit = recordedAsWriterOp("endCustom")

    // ---- 10. Actions ----

    override fun addHostAction(actionId: Int): Unit = notInForkWriter("addHostAction")

    override fun addHostActionMetadata(actionId: Int, metadataId: RemoteStringId): Unit =
        notInForkWriter("addHostActionMetadata")

    override fun addHostNamedAction(nameId: RemoteStringId, type: Int, valueId: Int): Unit =
        notInForkWriter("addHostNamedAction")

    override fun addValueIntegerChangeAction(targetValueId: RemoteIntId, value: Int): Unit =
        notInForkWriter("addValueIntegerChangeAction")

    override fun addValueIntegerExpressionChangeAction(
        targetValueId: RemoteIntId,
        srcValueId: RemoteIntId,
    ): Unit = notInForkWriter("addValueIntegerExpressionChangeAction")

    override fun addValueFloatChangeAction(
        targetValueId: RemoteFloatId,
        value: MaybeVariableFloat,
    ): Unit = notInForkWriter("addValueFloatChangeAction")

    override fun addValueFloatExpressionChangeAction(
        targetValueId: RemoteFloatId,
        srcValueId: RemoteFloatId,
    ): Unit = notInForkWriter("addValueFloatExpressionChangeAction")

    override fun addValueStringChangeAction(
        targetTextId: RemoteStringId,
        srcTextId: RemoteStringId,
    ): Unit = notInForkWriter("addValueStringChangeAction")

    // KMP (rc-players): the fork records layouts and actions as `WriterOp`s through
    // `CanvasOperationBuffer`, not through the document writer, so these have no writer to reach.
    private fun recordedAsWriterOp(name: String): Nothing =
        throw UnsupportedOperationException(
            "$name: the creation fork records layouts as WriterOps, not through the document writer",
        )

    private fun notInForkWriter(name: String): Nothing =
        throw UnsupportedOperationException("$name: not supported by the creation fork's writer")

    private fun contentDescriptionId(contentDescription: String?): Int =
        if (contentDescription != null) delegate.addText(contentDescription) else 0
}

// KMP (rc-players): the fork's `PaintBundle` is its wire words, so the paint records into it
// directly, image filter quality included, with no core bundle to drain.
internal class PaintBundleWriter(private val target: PaintBundle) : RemotePaintWriter {
    var hasChanges: Boolean = false
        private set

    private inline fun record(block: (PaintBundle) -> Unit) {
        block(target)
        hasChanges = true
    }

    override fun setColor(color: Int) = record { it.setColor(color) }

    override fun setAlpha(alpha: MaybeVariableFloat) = record { it.setAlpha(alpha.floatValue) }

    override fun setColorId(colorId: RemoteColorId) = record { it.setColorId(colorId.id) }

    override fun setStrokeWidth(width: MaybeVariableFloat) = record {
        it.setStrokeWidth(width.floatValue)
    }

    override fun setStrokeCap(cap: Int) = record { it.setStrokeCap(cap) }

    override fun setStrokeJoin(join: Int) = record { it.setStrokeJoin(join) }

    override fun setStrokeMiter(miter: MaybeVariableFloat) = record {
        it.setStrokeMiter(miter.floatValue)
    }

    override fun setStyle(style: Int) = record { it.setStyle(style) }

    override fun setAntiAlias(antiAlias: Boolean) = record { it.setAntiAlias(antiAlias) }

    override fun setFilterBitmap(filter: Boolean) = record { it.setFilterBitmap(filter) }

    override fun setImageFilterQuality(quality: Int) = record {
        it.setImageFilterQuality(quality and 0xFFFF)
    }

    override fun setBlendMode(blendMode: Int) = record { it.setBlendMode(blendMode) }

    override fun setTextSize(size: MaybeVariableFloat) = record { it.setTextSize(size.floatValue) }

    override fun setTextStyle(
        typefaceId: Int,
        weight: Int,
        isItalic: Boolean,
        isFontData: Boolean,
    ) = record { it.setTextStyle(typefaceId, weight, isItalic, isFontData) }

    override fun setFallbackTypeFace(typefaceId: Int, weight: Int, isItalic: Boolean) = record {
        it.setFallbackTypeface(typefaceId, weight, isItalic)
    }

    override fun setTextAxis(axisTagIds: IntArray, axisValues: List<MaybeVariableFloat>) = record {
        val values = FloatArray(axisValues.size) { i -> axisValues[i].floatValue }
        it.setTextAxis(axisTagIds, values)
    }

    override fun setPathEffect(pathEffect: FloatArray?) = record { it.setPathEffect(pathEffect) }

    override fun setColorFilter(color: Int, blendMode: Int) = record {
        it.setColorFilter(color, blendMode)
    }

    override fun setColorFilterId(colorId: RemoteColorId, blendMode: Int) = record {
        it.setColorFilterId(colorId.id, blendMode)
    }

    override fun clearColorFilter() = record { it.clearColorFilter() }

    override fun setShader(shaderId: Int) = record { it.setShader(shaderId) }

    override fun setShaderMatrix(matrixId: MaybeVariableFloat) = record {
        it.setShaderMatrix(matrixId.floatValue)
    }

    override fun setLinearGradient(
        colors: IntArray,
        colorIdMask: Int,
        @Suppress("PrimitiveInCollection") stops: List<MaybeVariableFloat>?,
        startX: MaybeVariableFloat,
        startY: MaybeVariableFloat,
        endX: MaybeVariableFloat,
        endY: MaybeVariableFloat,
        tileMode: Int,
    ) = record {
        val stopsArray = stops?.let { s -> FloatArray(s.size) { i -> s[i].floatValue } }
        it.setLinearGradient(
            colors,
            colorIdMask,
            stopsArray,
            startX.floatValue,
            startY.floatValue,
            endX.floatValue,
            endY.floatValue,
            tileMode,
        )
    }

    override fun setRadialGradient(
        colors: IntArray,
        colorIdMask: Int,
        @Suppress("PrimitiveInCollection") stops: List<MaybeVariableFloat>?,
        centerX: MaybeVariableFloat,
        centerY: MaybeVariableFloat,
        radius: MaybeVariableFloat,
        tileMode: Int,
    ) = record {
        val stopsArray = stops?.let { s -> FloatArray(s.size) { i -> s[i].floatValue } }
        it.setRadialGradient(
            colors,
            colorIdMask,
            stopsArray,
            centerX.floatValue,
            centerY.floatValue,
            radius.floatValue,
            tileMode,
        )
    }

    override fun setTwoPointConicalGradient(
        colors: IntArray,
        colorIdMask: Int,
        @Suppress("PrimitiveInCollection") stops: List<MaybeVariableFloat>?,
        startX: MaybeVariableFloat,
        startY: MaybeVariableFloat,
        startRadius: MaybeVariableFloat,
        endX: MaybeVariableFloat,
        endY: MaybeVariableFloat,
        endRadius: MaybeVariableFloat,
        tileMode: Int,
    ) {
        // KMP (rc-players): the fork's paint has no two-point conical gradient.
        throw UnsupportedOperationException(
            "setTwoPointConicalGradient: not supported by the creation fork's paint",
        )
    }

    override fun setSweepGradient(
        colors: IntArray,
        colorIdMask: Int,
        @Suppress("PrimitiveInCollection") stops: List<MaybeVariableFloat>?,
        centerX: MaybeVariableFloat,
        centerY: MaybeVariableFloat,
    ) = record {
        val stopsArray = stops?.let { s -> FloatArray(s.size) { i -> s[i].floatValue } }
        it.setSweepGradient(
            colors,
            colorIdMask,
            stopsArray,
            centerX.floatValue,
            centerY.floatValue,
        )
    }

    override fun setTextureShader(
        bitmapId: RemoteBitmapId,
        tileModeX: Int,
        tileModeY: Int,
        filterMode: Int,
        maxAnisotropy: Int,
    ) = record {
        it.setTextureShader(
            bitmapId.id,
            tileModeX.toShort(),
            tileModeY.toShort(),
            filterMode.toShort(),
            maxAnisotropy.toShort(),
        )
    }
}

/** The id of a bitmap that could not be encoded: the document has none under it. */
private const val DroppedBitmapId = -1
