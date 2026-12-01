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
      testIntrinsics(
        layout = {
          Container(Modifier.rcWidthIn(min = 10.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 10, actual = minIntrinsicWidth(0))
        assertEquals(expected = 10, actual = minIntrinsicWidth(5))
        assertEquals(expected = 50, actual = minIntrinsicWidth(50))
        assertEquals(expected = 10, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 0, actual = minIntrinsicHeight(0))
        assertEquals(expected = 35, actual = minIntrinsicHeight(35))
        assertEquals(expected = 50, actual = minIntrinsicHeight(50))
        assertEquals(expected = 0, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 10, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 10, actual = maxIntrinsicWidth(5))
        assertEquals(expected = 50, actual = maxIntrinsicWidth(50))
        assertEquals(expected = 10, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 0, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 35, actual = maxIntrinsicHeight(35))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(50))
        assertEquals(expected = 0, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L731 (testMaxWidthModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMaxWidthModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcWidthIn(max = 20.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 0, actual = minIntrinsicWidth(0))
        assertEquals(expected = 15, actual = minIntrinsicWidth(15))
        assertEquals(expected = 20, actual = minIntrinsicWidth(50))
        assertEquals(expected = 0, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 0, actual = minIntrinsicHeight(0))
        assertEquals(expected = 15, actual = minIntrinsicHeight(15))
        assertEquals(expected = 50, actual = minIntrinsicHeight(50))
        assertEquals(expected = 0, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 0, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 15, actual = maxIntrinsicWidth(15))
        assertEquals(expected = 20, actual = maxIntrinsicWidth(50))
        assertEquals(expected = 0, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 0, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 15, actual = maxIntrinsicHeight(15))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(50))
        assertEquals(expected = 0, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L764 (testMinHeightModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMinHeightModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcHeightIn(min = 30.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 0, actual = minIntrinsicWidth(0))
        assertEquals(expected = 15, actual = minIntrinsicWidth(15))
        assertEquals(expected = 50, actual = minIntrinsicWidth(50))
        assertEquals(expected = 0, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 30, actual = minIntrinsicHeight(0))
        assertEquals(expected = 30, actual = minIntrinsicHeight(15))
        assertEquals(expected = 50, actual = minIntrinsicHeight(50))
        assertEquals(expected = 30, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 0, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 15, actual = maxIntrinsicWidth(15))
        assertEquals(expected = 50, actual = maxIntrinsicWidth(50))
        assertEquals(expected = 0, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 30, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 30, actual = maxIntrinsicHeight(15))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(50))
        assertEquals(expected = 30, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L797 (testMaxHeightModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMaxHeightModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcHeightIn(max = 40.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 0, actual = minIntrinsicWidth(0))
        assertEquals(expected = 15, actual = minIntrinsicWidth(15))
        assertEquals(expected = 50, actual = minIntrinsicWidth(50))
        assertEquals(expected = 0, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 0, actual = minIntrinsicHeight(0))
        assertEquals(expected = 15, actual = minIntrinsicHeight(15))
        assertEquals(expected = 40, actual = minIntrinsicHeight(50))
        assertEquals(expected = 0, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 0, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 15, actual = maxIntrinsicWidth(15))
        assertEquals(expected = 50, actual = maxIntrinsicWidth(50))
        assertEquals(expected = 0, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 0, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 15, actual = maxIntrinsicHeight(15))
        assertEquals(expected = 40, actual = maxIntrinsicHeight(50))
        assertEquals(expected = 0, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L830 (testWidthModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testWidthModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcExactWidth(10.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 10, actual = minIntrinsicWidth(0))
        assertEquals(expected = 10, actual = minIntrinsicWidth(10))
        assertEquals(expected = 10, actual = minIntrinsicWidth(75))
        assertEquals(expected = 10, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 0, actual = minIntrinsicHeight(0))
        assertEquals(expected = 35, actual = minIntrinsicHeight(35))
        assertEquals(expected = 70, actual = minIntrinsicHeight(70))
        assertEquals(expected = 0, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 10, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 10, actual = maxIntrinsicWidth(15))
        assertEquals(expected = 10, actual = maxIntrinsicWidth(75))
        assertEquals(expected = 10, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 0, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 35, actual = maxIntrinsicHeight(35))
        assertEquals(expected = 70, actual = maxIntrinsicHeight(70))
        assertEquals(expected = 0, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L861 (testHeightModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testHeightModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcExactHeight(10.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 0, actual = minIntrinsicWidth(0))
        assertEquals(expected = 15, actual = minIntrinsicWidth(15))
        assertEquals(expected = 75, actual = minIntrinsicWidth(75))
        assertEquals(expected = 0, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 10, actual = minIntrinsicHeight(0))
        assertEquals(expected = 10, actual = minIntrinsicHeight(35))
        assertEquals(expected = 10, actual = minIntrinsicHeight(70))
        assertEquals(expected = 10, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 0, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 15, actual = maxIntrinsicWidth(15))
        assertEquals(expected = 75, actual = maxIntrinsicWidth(75))
        assertEquals(expected = 0, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 10, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 10, actual = maxIntrinsicHeight(35))
        assertEquals(expected = 10, actual = maxIntrinsicHeight(70))
        assertEquals(expected = 10, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L892 (testWidthHeightModifiers_hasCorrectIntrinsicMeasurements).
  @Test
  fun testWidthHeightModifiers_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(
            Modifier.rcSize(
              minWidth = 10.toDp(),
              maxWidth = 20.toDp(),
              minHeight = 30.toDp(),
              maxHeight = 40.toDp(),
            ),
          ) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 10, actual = minIntrinsicWidth(0))
        assertEquals(expected = 15, actual = minIntrinsicWidth(15))
        assertEquals(expected = 20, actual = minIntrinsicWidth(50))
        assertEquals(expected = 10, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 30, actual = minIntrinsicHeight(0))
        assertEquals(expected = 35, actual = minIntrinsicHeight(35))
        assertEquals(expected = 40, actual = minIntrinsicHeight(50))
        assertEquals(expected = 30, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 10, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 15, actual = maxIntrinsicWidth(15))
        assertEquals(expected = 20, actual = maxIntrinsicWidth(50))
        assertEquals(expected = 10, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 30, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 35, actual = maxIntrinsicHeight(35))
        assertEquals(expected = 40, actual = maxIntrinsicHeight(50))
        assertEquals(expected = 30, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L932 (testMinSizeModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMinSizeModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcSize(minWidth = 20.toDp(), minHeight = 30.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 20, actual = minIntrinsicWidth(0))
        assertEquals(expected = 20, actual = minIntrinsicWidth(10))
        assertEquals(expected = 50, actual = minIntrinsicWidth(50))
        assertEquals(expected = 20, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 30, actual = minIntrinsicHeight(0))
        assertEquals(expected = 30, actual = minIntrinsicHeight(10))
        assertEquals(expected = 50, actual = minIntrinsicHeight(50))
        assertEquals(expected = 30, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 20, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 20, actual = maxIntrinsicWidth(10))
        assertEquals(expected = 50, actual = maxIntrinsicWidth(50))
        assertEquals(expected = 20, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 30, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 30, actual = maxIntrinsicHeight(10))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(50))
        assertEquals(expected = 30, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L965 (testMaxSizeModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testMaxSizeModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcSize(maxWidth = 40.toDp(), maxHeight = 50.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 0, actual = minIntrinsicWidth(0))
        assertEquals(expected = 15, actual = minIntrinsicWidth(15))
        assertEquals(expected = 40, actual = minIntrinsicWidth(50))
        assertEquals(expected = 0, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 0, actual = minIntrinsicHeight(0))
        assertEquals(expected = 15, actual = minIntrinsicHeight(15))
        assertEquals(expected = 50, actual = minIntrinsicHeight(75))
        assertEquals(expected = 0, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 0, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 15, actual = maxIntrinsicWidth(15))
        assertEquals(expected = 40, actual = maxIntrinsicWidth(50))
        assertEquals(expected = 0, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 0, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 15, actual = maxIntrinsicHeight(15))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(75))
        assertEquals(expected = 0, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L998 (testPreferredSizeModifier_hasCorrectIntrinsicMeasurements).
  @Test
  fun testPreferredSizeModifier_hasCorrectIntrinsicMeasurements() =
    with(density) {
      testIntrinsics(
        layout = {
          Container(Modifier.rcSizeOf(width = 40.toDp(), height = 50.toDp())) {
            Container(Modifier.aspectRatio(ratio = 1f))
          }
        },
      ) { minIntrinsicWidth, minIntrinsicHeight, maxIntrinsicWidth, maxIntrinsicHeight ->
        // Min width.
        assertEquals(expected = 40, actual = minIntrinsicWidth(0))
        assertEquals(expected = 40, actual = minIntrinsicWidth(35))
        assertEquals(expected = 40, actual = minIntrinsicWidth(75))
        assertEquals(expected = 40, actual = minIntrinsicWidth(Constraints.Infinity))
        // Min height.
        assertEquals(expected = 50, actual = minIntrinsicHeight(0))
        assertEquals(expected = 50, actual = minIntrinsicHeight(35))
        assertEquals(expected = 50, actual = minIntrinsicHeight(70))
        assertEquals(expected = 50, actual = minIntrinsicHeight(Constraints.Infinity))
        // Max width.
        assertEquals(expected = 40, actual = maxIntrinsicWidth(0))
        assertEquals(expected = 40, actual = maxIntrinsicWidth(35))
        assertEquals(expected = 40, actual = maxIntrinsicWidth(75))
        assertEquals(expected = 40, actual = maxIntrinsicWidth(Constraints.Infinity))
        // Max height.
        assertEquals(expected = 50, actual = maxIntrinsicHeight(0))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(35))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(70))
        assertEquals(expected = 50, actual = maxIntrinsicHeight(Constraints.Infinity))
      }
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1934 (testIntrinsicMeasurements_notQueriedWhenConstraintsAreFixed).
  @Test
  fun testIntrinsicMeasurements_notQueriedWhenConstraintsAreFixed() {
    @Composable
    fun ErrorIntrinsicsLayout(modifier: Modifier) {
      Layout(
        content = {},
        modifier = modifier,
        measurePolicy =
          object : MeasurePolicy {
            override fun MeasureScope.measure(
              measurables: List<Measurable>,
              constraints: Constraints,
            ): MeasureResult = layout(width = 0, height = 0) {}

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
      expected = IntSize(width = 10, height = 10),
      actual =
        sizeInIntrinsicParent(intrinsicParent = Modifier.height(IntrinsicSize.Min)) {
          rcRequiredWidth(it)
        },
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2060 (requiredWidthChangesMaxIntrinsicHeight).
  @Test
  fun requiredWidthChangesMaxIntrinsicHeight() {
    assertEquals(
      expected = IntSize(width = 10, height = 10),
      actual =
        sizeInIntrinsicParent(intrinsicParent = Modifier.height(IntrinsicSize.Max)) {
          rcRequiredWidth(it)
        },
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2088 (requiredHeightChangesMinIntrinsicWidth).
  @Test
  fun requiredHeightChangesMinIntrinsicWidth() {
    assertEquals(
      expected = IntSize(width = 10, height = 10),
      actual =
        sizeInIntrinsicParent(intrinsicParent = Modifier.width(IntrinsicSize.Min)) {
          rcRequiredHeight(it)
        },
    )
  }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L2116 (requiredHeightChangesMaxIntrinsicWidth).
  @Test
  fun requiredHeightChangesMaxIntrinsicWidth() {
    assertEquals(
      expected = IntSize(width = 10, height = 10),
      actual =
        sizeInIntrinsicParent(intrinsicParent = Modifier.width(IntrinsicSize.Max)) {
          rcRequiredHeight(it)
        },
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
    override val intrinsicSize: Size = Size(width = 400f, height = 400f)

    override fun DrawScope.onDraw() {}
  }
}
