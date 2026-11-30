/*
 * Copyright 2019 The Android Open Source Project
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

// Ported from Compose's LayoutTest and SizeTest helpers (androidx-main 66ea9cc404a4).
// https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/LayoutTest.kt

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.constrain
import kotlin.math.max
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Compose's `LayoutTest` helpers for the ported `SizeTest` cases, on an `ImageComposeScene`. */
abstract class RcSizeLayoutTest {
  /**
   * A 420 dpi phone's density (Android's dpi / 160), so dp and px differ as on Compose's devices.
   */
  protected val density = Density(PHONE_DPI / ANDROID_BASELINE_DPI)

  /**
   * Ported from
   * https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1392
   * (`assertConstraints`): the constraints [modifier] hands its content.
   */
  protected fun assertConstraints(
    incomingConstraints: Constraints,
    modifier: Modifier,
    expectedConstraints: Constraints,
  ) {
    var actualConstraints: Constraints? = null
    show {
      Layout(content = { BoxWithConstraints(modifier) { actualConstraints = constraints } }) {
        measurables,
        _ ->
        measurables[0].measure(incomingConstraints)
        layout(width = 0, height = 0) {}
      }
    }
    assertEquals(expected = expectedConstraints, actual = actualConstraints)
  }

  /**
   * LayoutTest.kt `testIntrinsics`: hands [test] the four intrinsics of [layout]'s first child, as
   * `(minWidth(height), minHeight(width), maxWidth(height), maxHeight(width))`.
   */
  protected fun testIntrinsics(
    layout: @Composable () -> Unit,
    test: ((Int) -> Int, (Int) -> Int, (Int) -> Int, (Int) -> Int) -> Unit,
  ) {
    var tested = false
    show {
      Layout(content = layout) { measurables, _ ->
        val measurable = measurables.first()
        test(
          { h -> measurable.minIntrinsicWidth(h) },
          { w -> measurable.minIntrinsicHeight(w) },
          { h -> measurable.maxIntrinsicWidth(h) },
          { w -> measurable.maxIntrinsicHeight(w) },
        )
        tested = true
        layout(width = 0, height = 0) {}
      }
    }
    assertTrue(actual = tested, message = "the intrinsics were queried")
  }

  /**
   * Ported from
   * https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1381
   * (`calculateSizeFor`): the size of a box with [modifier] in a box with [parentModifier].
   */
  protected fun calculateSizeFor(parentModifier: Modifier, modifier: Modifier): IntSize {
    val size = Recorded<IntSize>()
    val position = Recorded<Offset>()
    show { Box(parentModifier) { Box(modifier.saveLayoutInfo(size = size, position = position)) } }
    return assertNotNull(size.recorded)
  }

  /** One frame of [content]; a measure or layout failure throws from here. */
  protected fun show(content: @Composable () -> Unit) {
    val scene =
      ImageComposeScene(
        width = SCENE_SIZE,
        height = SCENE_SIZE,
        density = density,
        content = content,
      )
    try {
      scene.render(nanoTime = 0L)
    } finally {
      scene.close()
    }
  }

  /** LayoutTest.kt `Ref`: a value a layout callback records. */
  protected class Recorded<T> {
    var recorded: T? = null
  }

  /** LayoutTest.kt `saveLayoutInfo`: the size and root position of the node. */
  protected fun Modifier.saveLayoutInfo(
    size: Recorded<IntSize>,
    position: Recorded<Offset>,
  ): Modifier = onGloballyPositioned { coordinates ->
    size.recorded = coordinates.size
    position.recorded = coordinates.positionInRoot()
  }

  /**
   * LayoutTest.kt `Container`, with the parameters these tests use: a box of [width] x [height]
   * (each within the incoming constraints), filling them when [expanded], else wrapping its child,
   * which it centres.
   */
  @Composable
  protected fun Container(
    modifier: Modifier = Modifier,
    expanded: Boolean = false,
    width: Dp? = null,
    height: Dp? = null,
    content: @Composable () -> Unit = {},
  ) {
    Layout(content = content, modifier = modifier) { measurables, incomingConstraints ->
      val containerConstraints =
        incomingConstraints.constrain(
          Constraints(
            minWidth = width?.roundToPx() ?: 0,
            maxWidth = width?.roundToPx() ?: Constraints.Infinity,
            minHeight = height?.roundToPx() ?: 0,
            maxHeight = height?.roundToPx() ?: Constraints.Infinity,
          ),
        )
      val childConstraints = containerConstraints.copy(minWidth = 0, minHeight = 0)
      val placeable by lazy { measurables.firstOrNull()?.measure(childConstraints) }
      val containerWidth =
        if (
          (containerConstraints.hasFixedWidth || expanded) && containerConstraints.hasBoundedWidth
        ) {
          containerConstraints.maxWidth
        } else {
          max(a = placeable?.width ?: 0, b = containerConstraints.minWidth)
        }
      val containerHeight =
        if (
          (containerConstraints.hasFixedHeight || expanded) && containerConstraints.hasBoundedHeight
        ) {
          containerConstraints.maxHeight
        } else {
          max(a = placeable?.height ?: 0, b = containerConstraints.minHeight)
        }
      layout(width = containerWidth, height = containerHeight) {
        placeable?.let {
          val position =
            Alignment.Center.align(
              size = IntSize(width = it.width, height = it.height),
              space = IntSize(width = containerWidth, height = containerHeight),
              layoutDirection = layoutDirection,
            )
          it.place(x = position.x, y = position.y)
        }
      }
    }
  }

  companion object {
    const val PHONE_DPI = 420f
    const val ANDROID_BASELINE_DPI = 160f
    const val SCENE_SIZE = 1000
  }
}

// Compose's size forms, as `rcSize` takes them (RcComposePlayer's applyWidthRange and
// applyHeightRange map a document's sizes to the same calls).

/** `size(width, height)`. */
internal fun Modifier.rcSizeOf(width: Dp, height: Dp = width) =
  rcSize(minWidth = width, maxWidth = width, minHeight = height, maxHeight = height)

/** `widthIn(min, max)`. */
internal fun Modifier.rcWidthIn(min: Dp = Dp.Unspecified, max: Dp = Dp.Unspecified) =
  rcSize(minWidth = min, maxWidth = max)

/** `heightIn(min, max)`. */
internal fun Modifier.rcHeightIn(min: Dp = Dp.Unspecified, max: Dp = Dp.Unspecified) =
  rcSize(minHeight = min, maxHeight = max)

/** `sizeIn(minWidth, minHeight, maxWidth, maxHeight)`, in Compose's argument order. */
internal fun Modifier.rcSizeIn(
  minWidth: Dp = Dp.Unspecified,
  minHeight: Dp = Dp.Unspecified,
  maxWidth: Dp = Dp.Unspecified,
  maxHeight: Dp = Dp.Unspecified,
) = rcSize(minWidth = minWidth, maxWidth = maxWidth, minHeight = minHeight, maxHeight = maxHeight)

/** `requiredWidth(width)`. */
internal fun Modifier.rcRequiredWidth(width: Dp) =
  rcSize(minWidth = width, maxWidth = width, enforceIncoming = false)

/** `requiredHeight(height)`. */
internal fun Modifier.rcRequiredHeight(height: Dp) =
  rcSize(minHeight = height, maxHeight = height, enforceIncoming = false)

/** `requiredSize(width, height)`. */
internal fun Modifier.rcRequiredSize(width: Dp, height: Dp = width) =
  rcSize(
    minWidth = width,
    maxWidth = width,
    minHeight = height,
    maxHeight = height,
    enforceIncoming = false,
  )

/** `requiredWidthIn(min, max)`. */
internal fun Modifier.rcRequiredWidthIn(min: Dp = Dp.Unspecified, max: Dp = Dp.Unspecified) =
  rcSize(minWidth = min, maxWidth = max, enforceIncoming = false)

/** `requiredHeightIn(min, max)`. */
internal fun Modifier.rcRequiredHeightIn(min: Dp = Dp.Unspecified, max: Dp = Dp.Unspecified) =
  rcSize(minHeight = min, maxHeight = max, enforceIncoming = false)

/** `requiredSizeIn(minWidth, minHeight, maxWidth, maxHeight)`, in Compose's argument order. */
internal fun Modifier.rcRequiredSizeIn(
  minWidth: Dp = Dp.Unspecified,
  minHeight: Dp = Dp.Unspecified,
  maxWidth: Dp = Dp.Unspecified,
  maxHeight: Dp = Dp.Unspecified,
) =
  rcSize(
    minWidth = minWidth,
    maxWidth = maxWidth,
    minHeight = minHeight,
    maxHeight = maxHeight,
    enforceIncoming = false,
  )
