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

// Ported from Compose's SizeTest (androidx-main 66ea9cc404a4); expected values are Compose's.
// https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.layout.IntrinsicMeasurable
import androidx.compose.ui.layout.IntrinsicMeasureScope
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasurePolicy
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/** Compose's `SizeTest` intrinsic measurements, run against [rcSize]. */
class RcSizeModifierIntrinsicsTest : RcSizeLayoutTest() {

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L698 (testMinWidthModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMinWidthModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcWidthIn(min = 10.toDp())) { Container(Modifier.aspectRatio(1f)) }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(10, minIntrinsicWidth(0))
        assertEquals(10, minIntrinsicWidth(5))
        assertEquals(50, minIntrinsicWidth(50))
        assertEquals(10, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(0, minIntrinsicHeight(0))
        assertEquals(35, minIntrinsicHeight(35))
        assertEquals(50, minIntrinsicHeight(50))
        assertEquals(0, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(10, maxIntrinsicWidth(0))
        assertEquals(10, maxIntrinsicWidth(5))
        assertEquals(50, maxIntrinsicWidth(50))
        assertEquals(10, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(0, maxIntrinsicHeight(0))
        assertEquals(35, maxIntrinsicHeight(35))
        assertEquals(50, maxIntrinsicHeight(50))
        assertEquals(0, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L731 (testMaxWidthModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMaxWidthModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcWidthIn(max = 20.toDp())) { Container(Modifier.aspectRatio(1f)) }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(0, minIntrinsicWidth(0))
        assertEquals(15, minIntrinsicWidth(15))
        assertEquals(20, minIntrinsicWidth(50))
        assertEquals(0, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(0, minIntrinsicHeight(0))
        assertEquals(15, minIntrinsicHeight(15))
        assertEquals(50, minIntrinsicHeight(50))
        assertEquals(0, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(0, maxIntrinsicWidth(0))
        assertEquals(15, maxIntrinsicWidth(15))
        assertEquals(20, maxIntrinsicWidth(50))
        assertEquals(0, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(0, maxIntrinsicHeight(0))
        assertEquals(15, maxIntrinsicHeight(15))
        assertEquals(50, maxIntrinsicHeight(50))
        assertEquals(0, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L764 (testMinHeightModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMinHeightModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcHeightIn(min = 30.toDp())) { Container(Modifier.aspectRatio(1f)) }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(0, minIntrinsicWidth(0))
        assertEquals(15, minIntrinsicWidth(15))
        assertEquals(50, minIntrinsicWidth(50))
        assertEquals(0, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(30, minIntrinsicHeight(0))
        assertEquals(30, minIntrinsicHeight(15))
        assertEquals(50, minIntrinsicHeight(50))
        assertEquals(30, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(0, maxIntrinsicWidth(0))
        assertEquals(15, maxIntrinsicWidth(15))
        assertEquals(50, maxIntrinsicWidth(50))
        assertEquals(0, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(30, maxIntrinsicHeight(0))
        assertEquals(30, maxIntrinsicHeight(15))
        assertEquals(50, maxIntrinsicHeight(50))
        assertEquals(30, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L797 (testMaxHeightModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMaxHeightModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcHeightIn(max = 40.toDp())) { Container(Modifier.aspectRatio(1f)) }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(0, minIntrinsicWidth(0))
        assertEquals(15, minIntrinsicWidth(15))
        assertEquals(50, minIntrinsicWidth(50))
        assertEquals(0, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(0, minIntrinsicHeight(0))
        assertEquals(15, minIntrinsicHeight(15))
        assertEquals(40, minIntrinsicHeight(50))
        assertEquals(0, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(0, maxIntrinsicWidth(0))
        assertEquals(15, maxIntrinsicWidth(15))
        assertEquals(50, maxIntrinsicWidth(50))
        assertEquals(0, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(0, maxIntrinsicHeight(0))
        assertEquals(15, maxIntrinsicHeight(15))
        assertEquals(40, maxIntrinsicHeight(50))
        assertEquals(0, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L830 (testWidthModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testWidthModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcExactWidth(10.toDp())) { Container(Modifier.aspectRatio(1f)) }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(10, minIntrinsicWidth(0))
        assertEquals(10, minIntrinsicWidth(10))
        assertEquals(10, minIntrinsicWidth(75))
        assertEquals(10, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(0, minIntrinsicHeight(0))
        assertEquals(35, minIntrinsicHeight(35))
        assertEquals(70, minIntrinsicHeight(70))
        assertEquals(0, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(10, maxIntrinsicWidth(0))
        assertEquals(10, maxIntrinsicWidth(15))
        assertEquals(10, maxIntrinsicWidth(75))
        assertEquals(10, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(0, maxIntrinsicHeight(0))
        assertEquals(35, maxIntrinsicHeight(35))
        assertEquals(70, maxIntrinsicHeight(70))
        assertEquals(0, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L861 (testHeightModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testHeightModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcExactHeight(10.toDp())) { Container(Modifier.aspectRatio(1f)) }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(0, minIntrinsicWidth(0))
        assertEquals(15, minIntrinsicWidth(15))
        assertEquals(75, minIntrinsicWidth(75))
        assertEquals(0, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(10, minIntrinsicHeight(0))
        assertEquals(10, minIntrinsicHeight(35))
        assertEquals(10, minIntrinsicHeight(70))
        assertEquals(10, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(0, maxIntrinsicWidth(0))
        assertEquals(15, maxIntrinsicWidth(15))
        assertEquals(75, maxIntrinsicWidth(75))
        assertEquals(0, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(10, maxIntrinsicHeight(0))
        assertEquals(10, maxIntrinsicHeight(35))
        assertEquals(10, maxIntrinsicHeight(70))
        assertEquals(10, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L892 (testWidthHeightModifiers_hasCorrectIntrinsicMeasurements).
  @Test
  fun testWidthHeightModifiers_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(
          Modifier.rcSize(
            minWidth = 10.toDp(),
            maxWidth = 20.toDp(),
            minHeight = 30.toDp(),
            maxHeight = 40.toDp(),
          ),
        ) {
          Container(Modifier.aspectRatio(1f))
        }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(10, minIntrinsicWidth(0))
        assertEquals(15, minIntrinsicWidth(15))
        assertEquals(20, minIntrinsicWidth(50))
        assertEquals(10, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(30, minIntrinsicHeight(0))
        assertEquals(35, minIntrinsicHeight(35))
        assertEquals(40, minIntrinsicHeight(50))
        assertEquals(30, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(10, maxIntrinsicWidth(0))
        assertEquals(15, maxIntrinsicWidth(15))
        assertEquals(20, maxIntrinsicWidth(50))
        assertEquals(10, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(30, maxIntrinsicHeight(0))
        assertEquals(35, maxIntrinsicHeight(35))
        assertEquals(40, maxIntrinsicHeight(50))
        assertEquals(30, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L932 (testMinSizeModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMinSizeModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcSize(minWidth = 20.toDp(), minHeight = 30.toDp())) {
          Container(Modifier.aspectRatio(1f))
        }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(20, minIntrinsicWidth(0))
        assertEquals(20, minIntrinsicWidth(10))
        assertEquals(50, minIntrinsicWidth(50))
        assertEquals(20, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(30, minIntrinsicHeight(0))
        assertEquals(30, minIntrinsicHeight(10))
        assertEquals(50, minIntrinsicHeight(50))
        assertEquals(30, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(20, maxIntrinsicWidth(0))
        assertEquals(20, maxIntrinsicWidth(10))
        assertEquals(50, maxIntrinsicWidth(50))
        assertEquals(20, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(30, maxIntrinsicHeight(0))
        assertEquals(30, maxIntrinsicHeight(10))
        assertEquals(50, maxIntrinsicHeight(50))
        assertEquals(30, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L965 (testMaxSizeModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMaxSizeModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcSize(maxWidth = 40.toDp(), maxHeight = 50.toDp())) {
          Container(Modifier.aspectRatio(1f))
        }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(0, minIntrinsicWidth(0))
        assertEquals(15, minIntrinsicWidth(15))
        assertEquals(40, minIntrinsicWidth(50))
        assertEquals(0, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(0, minIntrinsicHeight(0))
        assertEquals(15, minIntrinsicHeight(15))
        assertEquals(50, minIntrinsicHeight(75))
        assertEquals(0, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(0, maxIntrinsicWidth(0))
        assertEquals(15, maxIntrinsicWidth(15))
        assertEquals(40, maxIntrinsicWidth(50))
        assertEquals(0, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(0, maxIntrinsicHeight(0))
        assertEquals(15, maxIntrinsicHeight(15))
        assertEquals(50, maxIntrinsicHeight(75))
        assertEquals(0, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L998 (testPreferredSizeModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testPreferredSizeModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics({
        Container(Modifier.rcSizeOf(40.toDp(), 50.toDp())) { Container(Modifier.aspectRatio(1f)) }
      }) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(40, minIntrinsicWidth(0))
        assertEquals(40, minIntrinsicWidth(35))
        assertEquals(40, minIntrinsicWidth(75))
        assertEquals(40, minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(50, minIntrinsicHeight(0))
        assertEquals(50, minIntrinsicHeight(35))
        assertEquals(50, minIntrinsicHeight(70))
        assertEquals(50, minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(40, maxIntrinsicWidth(0))
        assertEquals(40, maxIntrinsicWidth(35))
        assertEquals(40, maxIntrinsicWidth(75))
        assertEquals(40, maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(50, maxIntrinsicHeight(0))
        assertEquals(50, maxIntrinsicHeight(35))
        assertEquals(50, maxIntrinsicHeight(70))
        assertEquals(50, maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1934 (testIntrinsicMeasurements_notQueriedWhenConstraintsAreFixed).
  @Test
  fun testIntrinsicMeasurements_notQueriedWhenConstraintsAreFixed() {
    @Composable
    fun ErrorIntrinsicsLayout(modifier: Modifier) {
      Layout(
        {},
        modifier,
        object : MeasurePolicy {
          override fun MeasureScope.measure(
            measurables: List<Measurable>,
            constraints: Constraints,
          ): MeasureResult = layout(0, 0) {}

          override fun IntrinsicMeasureScope.minIntrinsicWidth(
            measurables: List<IntrinsicMeasurable>,
            height: Int,
          ) = error("Error intrinsic")

          override fun IntrinsicMeasureScope.minIntrinsicHeight(
            measurables: List<IntrinsicMeasurable>,
            width: Int,
          ) = error("Error intrinsic")

          override fun IntrinsicMeasureScope.maxIntrinsicWidth(
            measurables: List<IntrinsicMeasurable>,
            height: Int,
          ) = error("Error intrinsic")

          override fun IntrinsicMeasureScope.maxIntrinsicHeight(
            measurables: List<IntrinsicMeasurable>,
            width: Int,
          ) = error("Error intrinsic")
        },
      )
    }

    // The test tests that the measure pass should not crash.
    show {
      Box(Modifier.width(IntrinsicSize.Min)) { ErrorIntrinsicsLayout(Modifier.rcExactWidth(1.dp)) }
      Box(Modifier.width(IntrinsicSize.Max)) { ErrorIntrinsicsLayout(Modifier.rcExactWidth(1.dp)) }
      Box(Modifier.requiredWidth(IntrinsicSize.Min)) {
        ErrorIntrinsicsLayout(Modifier.rcExactWidth(1.dp))
      }
      Box(Modifier.requiredWidth(IntrinsicSize.Max)) {
        ErrorIntrinsicsLayout(Modifier.rcExactWidth(1.dp))
      }
      Box(Modifier.height(IntrinsicSize.Min)) {
        ErrorIntrinsicsLayout(Modifier.rcExactHeight(1.dp))
      }
      Box(Modifier.height(IntrinsicSize.Max)) {
        ErrorIntrinsicsLayout(Modifier.rcExactHeight(1.dp))
      }
      Box(Modifier.requiredHeight(IntrinsicSize.Min)) {
        ErrorIntrinsicsLayout(Modifier.rcExactHeight(1.dp))
      }
      Box(Modifier.requiredHeight(IntrinsicSize.Max)) {
        ErrorIntrinsicsLayout(Modifier.rcExactHeight(1.dp))
      }
    }
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2032 (requiredWidthChangesMinIntrinsicHeight).
  @Test
  fun requiredWidthChangesMinIntrinsicHeight() {
    assertEquals(
      IntSize(10, 10),
      sizeInIntrinsicParent(Modifier.height(IntrinsicSize.Min)) { rcRequiredWidth(it) },
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2060 (requiredWidthChangesMaxIntrinsicHeight).
  @Test
  fun requiredWidthChangesMaxIntrinsicHeight() {
    assertEquals(
      IntSize(10, 10),
      sizeInIntrinsicParent(Modifier.height(IntrinsicSize.Max)) { rcRequiredWidth(it) },
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2088 (requiredHeightChangesMinIntrinsicWidth).
  @Test
  fun requiredHeightChangesMinIntrinsicWidth() {
    assertEquals(
      IntSize(10, 10),
      sizeInIntrinsicParent(Modifier.width(IntrinsicSize.Min)) { rcRequiredHeight(it) },
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2116 (requiredHeightChangesMaxIntrinsicWidth).
  @Test
  fun requiredHeightChangesMaxIntrinsicWidth() {
    assertEquals(
      IntSize(10, 10),
      sizeInIntrinsicParent(Modifier.width(IntrinsicSize.Max)) { rcRequiredHeight(it) },
    )
  }

  /**
   * The body of SizeTest.kt:2032-2140: a 400x400 image under [required] 10 px, in a box sized by
   * [intrinsicParent]. Returns the box's size.
   */
  private fun sizeInIntrinsicParent(
    intrinsicParent: Modifier,
    required: Modifier.(Dp) -> Modifier,
  ): IntSize {
    var coordinates: LayoutCoordinates? = null
    show {
      Box(intrinsicParent.onPlaced { coordinates = it }) {
        Box(Modifier.required(with(density) { 10.toDp() })) {
          Image(painter = SquarePainter, contentDescription = null)
        }
      }
    }
    return assertNotNull(coordinates).size
  }

  /** A painter with a 400x400 intrinsic size, as in SizeTest.kt:2032-2140. */
  private object SquarePainter : Painter() {
    override val intrinsicSize: Size = Size(400f, 400f)

    override fun DrawScope.onDraw() {}
  }
}
