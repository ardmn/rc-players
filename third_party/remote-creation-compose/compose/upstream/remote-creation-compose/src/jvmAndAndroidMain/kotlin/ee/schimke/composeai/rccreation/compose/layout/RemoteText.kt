/*
 * Copyright 2025 The Android Open Source Project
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

@file:kotlin.jvm.JvmName("RemoteTextKt")

package ee.schimke.composeai.rccreation.compose.layout

import androidx.annotation.IntRange
import androidx.compose.runtime.Composable
import ee.schimke.composeai.rccreation.common.RemoteTextData
import ee.schimke.composeai.rccreation.compose.capture.LocalFontWeightAdjustment
import ee.schimke.composeai.rccreation.compose.capture.RemoteComposeCreationState
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensity
import ee.schimke.composeai.rccreation.compose.capture.RemoteDensityBehavior
import ee.schimke.composeai.rccreation.compose.capture.WriterOp
import ee.schimke.composeai.rccreation.compose.modifier.RemoteModifier
import ee.schimke.composeai.rccreation.compose.state.RemoteColor
import ee.schimke.composeai.rccreation.compose.state.RemoteFloat
import ee.schimke.composeai.rccreation.compose.state.RemoteStateScope
import ee.schimke.composeai.rccreation.compose.state.RemoteString
import ee.schimke.composeai.rccreation.compose.state.RemoteTextUnit
import ee.schimke.composeai.rccreation.compose.state.RemoteTextUnitType
import ee.schimke.composeai.rccreation.compose.state.densityBehavior
import ee.schimke.composeai.rccreation.compose.state.rf
import ee.schimke.composeai.rccreation.compose.state.rsp
import ee.schimke.composeai.rccreation.compose.state.toDp
import ee.schimke.composeai.rccreation.compose.text.RemoteFontFamily
import ee.schimke.composeai.rccreation.compose.text.RemoteFontStyle
import ee.schimke.composeai.rccreation.compose.text.RemoteFontVariation
import ee.schimke.composeai.rccreation.compose.text.RemoteFontWeight
import ee.schimke.composeai.rccreation.compose.text.RemoteHyphens
import ee.schimke.composeai.rccreation.compose.text.RemoteLineBreak
import ee.schimke.composeai.rccreation.compose.text.RemoteTextAlign
import ee.schimke.composeai.rccreation.compose.text.RemoteTextDecoration
import ee.schimke.composeai.rccreation.compose.text.RemoteTextOverflow
import ee.schimke.composeai.rccreation.compose.text.RemoteTextStyle
import ee.schimke.composeai.rccreation.compose.text.combineFontSettings
import ee.schimke.composeai.rccreation.document.MaybeVariableFloat
import ee.schimke.composeai.rccreation.document.mvf

/**
 * Creates a text component that displays [text].
 *
 * [fontSize] is converted to pixels using the active [RemoteDensity], which defaults to
 * [RemoteDensity.Host] so text scales dynamically with the host's display density and font scale at
 * runtime unless a fixed [RemoteDensity] is explicitly provided. [RemoteTextStyle.letterSpacing]
 * and [RemoteTextStyle.lineHeight] are applied relative to [fontSize] when they have constant
 * values.
 *
 * Basic text display with custom color and font size:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteTextSample
 *
 * Styling text with bold weight and italic font style:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteTextStylingSample
 *
 * Using standard font families and variable font settings:
 *
 * @sample ee.schimke.composeai.rccreation.compose.samples.RemoteTextFontFamilySample
 * @param text text to be displayed
 * @param modifier [RemoteModifier] to be applied to this text. Defaults to [RemoteModifier].
 * @param color [RemoteColor] to apply to the text. If `null`, falls back to [style]'s color, or
 *   opaque black (`0xFF000000`) if unspecified.
 * @param fontSize size of the font, or `null` to fall back to [style]'s font size (defaulting to
 *   `12.rsp` if also unspecified)
 * @param fontStyle The [RemoteFontStyle] to apply to the text, or `null` to use [style]'s font
 *   style (defaulting to [RemoteFontStyle.Normal] if also unspecified)
 * @param fontWeight The [RemoteFontWeight] to apply to the text, or `null` to use [style]'s font
 *   weight (defaulting to `400` if also unspecified)
 * @param fontFamily The [RemoteFontFamily] to apply to the text, or `null` to use [style]'s font
 *   family (defaulting to the platform default font if also unspecified)
 * @param textAlign The [RemoteTextAlign] of the text within its container, or `null` to use
 *   [style]'s alignment (defaulting to [RemoteTextAlign.Start] if also unspecified)
 * @param overflow The [RemoteTextOverflow] specifying how visual overflow should be handled when
 *   text exceeds the available bounds (e.g., [RemoteTextOverflow.Clip] or
 *   [RemoteTextOverflow.Ellipsis]). Defaults to [RemoteTextOverflow.Clip].
 * @param maxLines maximum number of lines for the text. Must be at least `1`. Defaults to
 *   [Int.MAX_VALUE].
 * @param fontFeatureSettings advanced typography settings provided by font in CSS format (e.g.
 *   "smcp" or "tnum"), or `null` to use [style]'s settings
 * @param fontVariationSettings The [RemoteFontVariation.Settings] to apply to the text, or `null`
 *   to use [style]'s variation settings
 * @param style [RemoteTextStyle] to be applied to the text. Defaults to [RemoteTextStyle.Default].
 */
@Composable
@RemoteComposable
public fun RemoteText(
    text: RemoteString,
    modifier: RemoteModifier = RemoteModifier,
    color: RemoteColor? = null,
    fontSize: RemoteTextUnit? = null,
    fontStyle: RemoteFontStyle? = null,
    fontWeight: RemoteFontWeight? = null,
    fontFamily: RemoteFontFamily? = null,
    textAlign: RemoteTextAlign? = null,
    overflow: RemoteTextOverflow = RemoteTextOverflow.Clip,
    @IntRange(from = 1) maxLines: Int = Int.MAX_VALUE,
    fontFeatureSettings: String? = null,
    fontVariationSettings: RemoteFontVariation.Settings? = null,
    style: RemoteTextStyle = RemoteTextStyle.Default,
) {
    val resolvedFontSize = fontSize ?: style.fontSize ?: 12.rsp
    // TODO handles dynamic letter spacing and line height in CoreText
    val letterSpacing: RemoteFloat =
        if (style.letterSpacing == null || !style.letterSpacing.hasConstantValue) 0f.rf
        else style.letterSpacing.value / resolvedFontSize.value

    val lineHeightMultiply =
        if (style.lineHeight == null || !style.lineHeight.hasConstantValue) 1f.rf
        else // default lineHeight is descent — ascent
         style.lineHeight.value / resolvedFontSize.value
    val unadjustedFontWeight = (fontWeight ?: style.fontWeight)?.weight ?: 400f.rf

    RemoteText(
        text = text,
        color = color ?: style.color ?: RemoteColor.Black,
        fontSize = resolvedFontSize,
        modifier = modifier,
        fontStyle = fontStyle ?: style.fontStyle ?: RemoteFontStyle.Normal,
        fontWeight = unadjustedFontWeight,
        textAlign =
            textAlign?.takeUnless { it == RemoteTextAlign.Unspecified }
                ?: style.textAlign.takeUnless { it == RemoteTextAlign.Unspecified }
                ?: RemoteTextAlign.Start,
        fontFamily = (fontFamily ?: style.fontFamily)?.name,
        overflow = overflow,
        maxLines = maxLines,
        letterSpacing = letterSpacing,
        lineHeightMultiply = lineHeightMultiply,
        lineBreak =
            style.lineBreak.takeUnless { it == RemoteLineBreak.Unspecified }
                ?: RemoteLineBreak.Simple,
        hyphens =
            style.hyphens.takeUnless { it == RemoteHyphens.Unspecified } ?: RemoteHyphens.None,
        textDecoration = style.textDecoration,
        fontVariationSettings = fontVariationSettings ?: style.fontVariationSettings,
        fontFeatureSettings = fontFeatureSettings ?: style.fontFeatureSettings,
    )
}

@Composable
@RemoteComposable
@Suppress("RemoteCompositionLocalUsage")
internal fun RemoteText(
    text: RemoteString,
    color: RemoteColor,
    fontSize: RemoteTextUnit,
    modifier: RemoteModifier,
    minFontSize: Float? = null,
    maxFontSize: Float? = null,
    fontStyle: RemoteFontStyle,
    fontWeight: RemoteFloat,
    textAlign: RemoteTextAlign,
    fontFamily: String?,
    overflow: RemoteTextOverflow,
    maxLines: Int,
    letterSpacing: RemoteFloat,
    lineHeightAdd: Float? = null,
    lineHeightMultiply: RemoteFloat,
    lineBreak: RemoteLineBreak,
    hyphens: RemoteHyphens,
    textDecoration: RemoteTextDecoration?,
    fontVariationSettings: RemoteFontVariation.Settings?,
    fontFeatureSettings: String?,
) {
    val fontWeightAdjustment = LocalFontWeightAdjustment.current

    RemoteComposeNode(
        factory = ::RemoteTextNode,
        update = {
            set(text) { this.text = it }
            set(modifier) { this.modifier = it }
            set(color) { this.color = it }
            set(fontWeightAdjustment) { this.fontWeightAdjustment = it }
            set(fontWeight) { this.fontWeight = it }
            set(fontStyle) { this.fontStyle = it }
            set(fontSize) { this.fontSize = it }
            set(fontFamily) { this.fontFamily = it }
            set(textAlign) { this.textAlign = it }
            set(overflow) { this.overflow = it }
            set(maxLines) { this.maxLines = it }
            set(minFontSize) { this.minFontSize = it }
            set(maxFontSize) { this.maxFontSize = it }
            set(letterSpacing) { this.letterSpacing = it }
            set(lineHeightAdd) { this.lineHeightAdd = it }
            set(lineHeightMultiply) { this.lineHeightMultiply = it }
            set(textDecoration ?: RemoteTextDecoration.None) { this.textDecoration = it }
            set(lineBreak) { this.lineBreakStrategy = lineBreak.value }
            set(hyphens) { this.hyphenationFrequency = hyphens.value }
            set(fontVariationSettings) { this.fontVariationSettings = it }
            set(fontFeatureSettings) { this.fontFeatureSettings = it }
        },
    )
}

internal class RemoteTextNode : RemoteComposeNode() {
    lateinit var text: RemoteString
    lateinit var color: RemoteColor
    lateinit var fontSize: RemoteTextUnit
    var fontWeightAdjustment: Int = 0
    var fontWeight: RemoteFloat = 400f.rf
    var fontStyle: RemoteFontStyle = RemoteFontStyle.Normal
    var fontFamily: String? = null
    var textAlign: RemoteTextAlign = RemoteTextAlign.Start
    var overflow: RemoteTextOverflow = RemoteTextOverflow.Clip
    var maxLines: Int = Int.MAX_VALUE
    var minFontSize: Float? = null
    var maxFontSize: Float? = null
    var letterSpacing: RemoteFloat = 0f.rf
    var lineHeightAdd: Float? = null
    var lineHeightMultiply: RemoteFloat = 1f.rf
    var textDecoration: RemoteTextDecoration = RemoteTextDecoration.None
    var lineBreakStrategy: Int = 0
    var hyphenationFrequency: Int = 0
    var fontVariationSettings: RemoteFontVariation.Settings? = null
    var fontFeatureSettings: String? = null

    @Suppress("PrimitiveInCollection")
    private fun extractFontSettings(
        settings: List<RemoteFontVariation.Setting>?,
        creationState: RemoteComposeCreationState,
    ): Pair<Array<String>?, List<MaybeVariableFloat>?> {
        val size = settings?.size ?: return Pair(null, null)

        val fontAxisNames = Array(size) { settings[it].axisName }
        val fontAxisValues = List(size) { creationState.getMaybeVariableFloat(settings[it].value) }

        return Pair(fontAxisNames, fontAxisValues)
    }

    @Suppress("PrimitiveInCollection")
    override fun render(creationState: RemoteComposeCreationState, remoteCanvas: RemoteCanvas) {
        val textIdValue = creationState.getId(text)

        val colorInt = color.constantValueOrNull ?: BlackArgb
        val colorId =
            if (!color.hasConstantValue) {
                creationState.getId(color)
            } else {
                -1
            }

        val combinedSettings = combineFontSettings(fontFeatureSettings, fontVariationSettings)
        val (fontAxisNames, fontAxisValues) =
            extractFontSettings(combinedSettings?.settings, creationState)

        val scope = overriddenScope(remoteCanvas)
        // LOCAL PATCH (rc-players): a DP document's literal font size is written in dp.
        // remote-core's
        // `CoreText.updateVariables` (alpha22) scales a literal size by the host density in a DP
        // document, as padding and offsets already are, so writing the capture's pixels drew text
        // at
        // density squared. A size that is not constant stays the pixel expression the core reads
        // unscaled.
        val fontSizePxId =
            dpDocumentFontSizeDp(scope)?.let { creationState.getFloatId(it) }
                ?: creationState.getFloatId(fontSize.toPx(remoteDensity))

        val letterSpacingValue = creationState.getMaybeVariableFloat(letterSpacing)
        val lineHeightMultiplyValue = creationState.getMaybeVariableFloat(lineHeightMultiply)

        val resolvedTextAlign =
            when (textAlign) {
                RemoteTextAlign.Start ->
                    if (scope.layoutDirection == RemoteLayoutDirection.Rtl) {
                        RemoteTextAlign.End
                    } else {
                        RemoteTextAlign.Start
                    }
                RemoteTextAlign.End ->
                    if (scope.layoutDirection == RemoteLayoutDirection.Rtl) {
                        RemoteTextAlign.Start
                    } else {
                        RemoteTextAlign.End
                    }
                else -> textAlign
            }

        val unadjustedFontWeight = creationState.getMaybeVariableFloat(fontWeight)
        val adjustedFontWeight =
            if (unadjustedFontWeight.isVariable) {
                // If it's a variable, we currently don't support host-side adjustment.
                unadjustedFontWeight
            } else {
                (unadjustedFontWeight.floatValue + fontWeightAdjustment)
                    .coerceIn(
                        FONT_WEIGHT_MIN,
                        FONT_WEIGHT_MAX,
                    )
                    .mvf
            }

        // KMP (rc-players): written through a `WriterOp`, where upstream calls `document` here.
        remoteCanvas.writeLayout(
            WriterOp.StartText(
                RemoteTextData(
                    modifier = resolveModifier(scope, creationState),
                    textId = textIdValue,
                    color = colorInt,
                    colorId = colorId,
                    fontSize = fontSizePxId,
                    minFontSize = minFontSize ?: -1f,
                    maxFontSize = maxFontSize ?: -1f,
                    fontStyle = fontStyle.value,
                    fontWeight = adjustedFontWeight.floatValue,
                    fontFamilyId = fontFamily?.let { creationState.document.addText(it).id } ?: -1,
                    textAlign = resolvedTextAlign.value,
                    overflow = overflow.value,
                    maxLines = maxLines,
                    letterSpacing = letterSpacingValue.floatValue,
                    lineHeightAdd = lineHeightAdd ?: 0f,
                    lineHeightMultiplier = lineHeightMultiplyValue.floatValue,
                    lineBreakStrategy = lineBreakStrategy,
                    hyphenationFrequency = hyphenationFrequency,
                    underline = textDecoration.contains(RemoteTextDecoration.Underline),
                    strikethrough = textDecoration.contains(RemoteTextDecoration.LineThrough),
                    fontAxisIds =
                        fontAxisNames?.map { creationState.document.addText(it).id }?.toIntArray()
                            ?: intArrayOf(),
                    fontAxisValues =
                        fontAxisValues?.let { v -> FloatArray(v.size) { v[it].floatValue } }
                            ?: floatArrayOf(),
                ),
            ),
        )
        // KMP (rc-players): written through a `WriterOp`, where upstream calls `document` here.
        remoteCanvas.writeLayout(WriterOp.EndText)
    }
}

/**
 * LOCAL PATCH (rc-players): this node's font size in dp, when the document is DP-typed and the size
 * and density are constants. Null when it must be written as its pixel expression.
 */
private fun RemoteTextNode.dpDocumentFontSizeDp(scope: RemoteStateScope): RemoteFloat? {
    if (scope.densityBehavior != RemoteDensityBehavior.Dp) return null
    if (fontSize.type != RemoteTextUnitType.Sp || !fontSize.value.hasConstantValue) return null
    if (!remoteDensity.density.hasConstantValue || !remoteDensity.fontScale.hasConstantValue) {
        return null
    }
    return fontSize.toDp(remoteDensity.fontScale)
}

/**
 * The minimum allowable font weight value (1.0f).
 *
 * Conforms to [androidx.compose.ui.text.font.FontWeight] which enforces `weight in 1..1000`.
 * Replaces [android.graphics.fonts.FontStyle.FONT_WEIGHT_MIN] to avoid coupling layout nodes to
 * Android framework classes.
 */
private const val FONT_WEIGHT_MIN: Float = 1f

/**
 * The maximum allowable font weight value (1000.0f).
 *
 * Conforms to [androidx.compose.ui.text.font.FontWeight] which enforces `weight in 1..1000`.
 * Replaces [android.graphics.fonts.FontStyle.FONT_WEIGHT_MAX] to avoid coupling layout nodes to
 * Android framework classes.
 */
private const val FONT_WEIGHT_MAX: Float = 1000f

private const val BlackArgb: Int = 0xFF000000.toInt()
