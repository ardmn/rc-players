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

// Adapted from Compose foundation-layout `SizeTest` and its `LayoutTest` helpers, androidx-main
// 66ea9cc404a4:
// https://cs.android.com/androidx/platform/frameworks/support/+/androidx-main:compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt
// Ported: every case that drives `SizeNode` through the forms `rcSize` covers (width, height,
// size, widthIn, heightIn, sizeIn and their `required` forms). Each test names its source test and
// line; the expected values are Compose's. Changed: an `ImageComposeScene` replaces the activity,
// and `Container` keeps only the parameters these tests use. Not ported, not `SizeNode`: fill,
// wrapContent, defaultMinSize, aligned and inspector tests.

package ee.schimke.composeai.rcplayer.compose

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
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
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.constrain
import androidx.compose.ui.unit.dp
import kotlin.math.max
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Compose's own `SizeTest` cases, run against [rcSize]: the adapted `SizeNode` sizes as Compose's
 * does for every size a `Constraints` holds. Sizes past it are `RcHostValueEdgeRenderTest`'s and
 * `RcFlatLayoutSizeEdgeTest`'s.
 */
class RcSizeModifierTest {

  /** SizeTest.kt:89 `testPreferredSize_withWidthSizeModifiers`. */
  @Test
  fun testPreferredSize_withWidthSizeModifiers() =
    with(density) {
      val sizeDp = 50.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(6) { Ref<IntSize>() }
      val position = MutableList(6) { Ref<Offset>() }
      show {
        Box {
          Column {
            Container(
              Modifier.rcWidthIn(min = sizeDp, max = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[0], position[0]),
            )
            Container(
              Modifier.rcWidthIn(max = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[1], position[1]),
            )
            Container(
              Modifier.rcWidthIn(min = sizeDp)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[2], position[2]),
            )
            Container(
              Modifier.rcWidthIn(max = sizeDp)
                .rcWidthIn(min = sizeDp * 2)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[3], position[3]),
            )
            Container(
              Modifier.rcWidthIn(min = sizeDp * 2)
                .rcWidthIn(max = sizeDp)
                .rcExactHeight(sizeDp)
                .saveLayoutInfo(size[4], position[4]),
            )
            Container(Modifier.rcSizeOf(sizeDp).saveLayoutInfo(size[5], position[5]))
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].value)
      assertEquals(Offset.Zero, position[0].value)

      assertEquals(IntSize(0, sizeIpx), size[1].value)
      assertEquals(Offset(0f, sizeIpx.toFloat()), position[1].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].value)
      assertEquals(Offset(0f, (sizeIpx * 2).toFloat()), position[2].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[3].value)
      assertEquals(Offset(0f, (sizeIpx * 3).toFloat()), position[3].value)

      assertEquals(IntSize((sizeDp * 2).roundToPx(), sizeIpx), size[4].value)
      assertEquals(Offset(0f, (sizeIpx * 4).toFloat()), position[4].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[5].value)
      assertEquals(Offset(0f, (sizeIpx * 5).toFloat()), position[5].value)
    }

  /** SizeTest.kt:156 `testPreferredSize_withHeightSizeModifiers`. */
  @Test
  fun testPreferredSize_withHeightSizeModifiers() =
    with(density) {
      val sizeDp = 10.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(6) { Ref<IntSize>() }
      val position = MutableList(6) { Ref<Offset>() }
      show {
        Box {
          Row {
            Container(
              Modifier.rcHeightIn(min = sizeDp, max = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[0], position[0]),
            )
            Container(
              Modifier.rcHeightIn(max = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[1], position[1]),
            )
            Container(
              Modifier.rcHeightIn(min = sizeDp)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[2], position[2]),
            )
            Container(
              Modifier.rcHeightIn(max = sizeDp)
                .rcHeightIn(min = sizeDp * 2)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[3], position[3]),
            )
            Container(
              Modifier.rcHeightIn(min = sizeDp * 2)
                .rcHeightIn(max = sizeDp)
                .rcExactWidth(sizeDp)
                .saveLayoutInfo(size[4], position[4]),
            )
            Container(
              Modifier.rcExactHeight(sizeDp)
                .then(Modifier.rcExactWidth(sizeDp))
                .then(Modifier.saveLayoutInfo(size[5], position[5])),
            )
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].value)
      assertEquals(Offset.Zero, position[0].value)

      assertEquals(IntSize(sizeIpx, 0), size[1].value)
      assertEquals(Offset(sizeIpx.toFloat(), 0f), position[1].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].value)
      assertEquals(Offset((sizeIpx * 2).toFloat(), 0f), position[2].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[3].value)
      assertEquals(Offset((sizeIpx * 3).toFloat(), 0f), position[3].value)

      assertEquals(IntSize(sizeIpx, (sizeDp * 2).roundToPx()), size[4].value)
      assertEquals(Offset((sizeIpx * 4).toFloat(), 0f), position[4].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[5].value)
      assertEquals(Offset((sizeIpx * 5).toFloat(), 0f), position[5].value)
    }

  /** SizeTest.kt:226 `testPreferredSize_withSizeModifiers`. */
  @Test
  fun testPreferredSize_withSizeModifiers() =
    with(density) {
      val sizeDp = 50.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(5) { Ref<IntSize>() }
      val position = MutableList(5) { Ref<Offset>() }
      show {
        Box {
          Row {
            val maxSize = sizeDp * 2
            Container(
              Modifier.rcSize(maxWidth = maxSize, maxHeight = maxSize)
                .rcSize(minWidth = sizeDp, minHeight = sizeDp)
                .saveLayoutInfo(size[0], position[0]),
            )
            Container(
              Modifier.rcSize(maxWidth = sizeDp, maxHeight = sizeDp)
                .rcSize(minWidth = sizeDp * 2, minHeight = sizeDp)
                .saveLayoutInfo(size[1], position[1]),
            )
            val maxSize1 = sizeDp * 2
            Container(
              Modifier.rcSize(minWidth = sizeDp, minHeight = sizeDp)
                .rcSize(maxWidth = maxSize1, maxHeight = maxSize1)
                .saveLayoutInfo(size[2], position[2]),
            )
            val minSize = sizeDp * 2
            Container(
              Modifier.rcSize(minWidth = minSize, minHeight = minSize)
                .rcSize(maxWidth = sizeDp, maxHeight = sizeDp)
                .saveLayoutInfo(size[3], position[3]),
            )
            Container(Modifier.rcSizeOf(sizeDp).saveLayoutInfo(size[4], position[4]))
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].value)
      assertEquals(Offset.Zero, position[0].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[1].value)
      assertEquals(Offset(sizeIpx.toFloat(), 0f), position[1].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].value)
      assertEquals(Offset((sizeIpx * 2).toFloat(), 0f), position[2].value)

      assertEquals(IntSize(sizeIpx * 2, sizeIpx * 2), size[3].value)
      assertEquals(Offset((sizeIpx * 3).toFloat(), 0f), position[3].value)

      assertEquals(IntSize(sizeIpx, sizeIpx), size[4].value)
      assertEquals(Offset((sizeIpx * 5).toFloat(), 0f), position[4].value)
    }

  /** SizeTest.kt:286 `testPreferredSizeModifiers_respectMaxConstraint`. */
  @Test
  fun testPreferredSizeModifiers_respectMaxConstraint() =
    with(density) {
      val sizeDp = 100.toDp()
      val size = sizeDp.roundToPx()
      val constrainedBoxSize = Ref<IntSize>()
      val childSize = Ref<IntSize>()
      val childPosition = Ref<Offset>()
      show {
        Box {
          Container(width = sizeDp, height = sizeDp) {
            Container(
              Modifier.rcExactWidth(sizeDp * 2).rcExactHeight(sizeDp * 3).onGloballyPositioned {
                coordinates: LayoutCoordinates ->
                constrainedBoxSize.value = coordinates.size
              },
            ) {
              Container(
                expanded = true,
                modifier = Modifier.saveLayoutInfo(childSize, childPosition),
              )
            }
          }
        }
      }

      assertEquals(IntSize(size, size), constrainedBoxSize.value)
      assertEquals(IntSize(size, size), childSize.value)
      assertEquals(Offset.Zero, childPosition.value)
    }

  /** SizeTest.kt:326 `testMaxModifiers_withInfiniteValue`. */
  @Test
  fun testMaxModifiers_withInfiniteValue() =
    with(density) {
      val sizeDp = 20.toDp()
      val sizeIpx = sizeDp.roundToPx()
      val size = MutableList(4) { Ref<IntSize>() }
      val position = MutableList(4) { Ref<Offset>() }
      show {
        Box {
          Row {
            Container(Modifier.rcWidthIn(max = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size[0], position[0]),
              )
            }
            Container(Modifier.rcHeightIn(max = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size[1], position[1]),
              )
            }
            Container(
              Modifier.rcExactWidth(sizeDp)
                .rcExactHeight(sizeDp)
                .rcWidthIn(max = Dp.Infinity)
                .rcHeightIn(max = Dp.Infinity)
                .saveLayoutInfo(size[2], position[2]),
            )
            Container(Modifier.rcSize(maxWidth = Dp.Infinity, maxHeight = Dp.Infinity)) {
              Container(
                width = sizeDp,
                height = sizeDp,
                modifier = Modifier.saveLayoutInfo(size[3], position[3]),
              )
            }
          }
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), size[0].value)
      assertEquals(IntSize(sizeIpx, sizeIpx), size[1].value)
      assertEquals(IntSize(sizeIpx, sizeIpx), size[2].value)
      assertEquals(IntSize(sizeIpx, sizeIpx), size[3].value)
    }

  /** SizeTest.kt:382 `testSize_smallerInLarger`. */
  @Test
  fun testSize_smallerInLarger() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Ref<IntSize>()
      val boxPosition = Ref<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(Alignment.TopStart)
            .rcRequiredSize(sizeDp * 2)
            .rcRequiredSize(sizeDp)
            .saveLayoutInfo(boxSize, boxPosition),
        )
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), boxSize.value)
      assertEquals(Offset((sizeIpx / 2).toFloat(), (sizeIpx / 2).toFloat()), boxPosition.value)
    }

  /** SizeTest.kt:408 `testSize_smallerBoxInLargerBox`. */
  @Test
  fun testSize_smallerBoxInLargerBox() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Ref<IntSize>()
      val boxPosition = Ref<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(Alignment.TopStart).rcRequiredSize(sizeDp * 2),
          propagateMinConstraints = true,
        ) {
          Box(Modifier.rcRequiredSize(sizeDp).saveLayoutInfo(boxSize, boxPosition))
        }
      }

      assertEquals(IntSize(sizeIpx, sizeIpx), boxSize.value)
      assertEquals(Offset((sizeIpx / 2).toFloat(), (sizeIpx / 2).toFloat()), boxPosition.value)
    }

  /** SizeTest.kt:440 `testSize_largerInSmaller`. */
  @Test
  fun testSize_largerInSmaller() =
    with(density) {
      val sizeIpx = 64
      val sizeDp = sizeIpx.toDp()
      val boxSize = Ref<IntSize>()
      val boxPosition = Ref<Offset>()
      show {
        Box(
          Modifier.wrapContentSize(Alignment.TopStart)
            .rcRequiredSize(sizeDp)
            .rcRequiredSize(sizeDp * 2)
            .saveLayoutInfo(boxSize, boxPosition),
        )
      }

      assertEquals(IntSize(sizeIpx * 2, sizeIpx * 2), boxSize.value)
      assertEquals(Offset((-sizeIpx / 2).toFloat(), (-sizeIpx / 2).toFloat()), boxPosition.value)
    }

  /** SizeTest.kt:466 `testMeasurementConstraints_preferredSatisfiable`. */
  @Test
  fun testMeasurementConstraints_preferredSatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcExactWidth(20.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcExactHeight(20.toDp()),
        Constraints(10, 30, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeOf(20.toDp()),
        Constraints(20, 20, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcWidthIn(20.toDp(), 25.toDp()),
        Constraints(20, 25, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcHeightIn(20.toDp(), 25.toDp()),
        Constraints(10, 30, 20, 25),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeIn(20.toDp(), 20.toDp(), 25.toDp(), 25.toDp()),
        Constraints(20, 25, 20, 25),
      )
    }

  /** SizeTest.kt:501 `testMeasurementConstraints_preferredUnsatisfiable`. */
  @Test
  fun testMeasurementConstraints_preferredUnsatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(20, 40, 15, 35),
        Modifier.rcExactWidth(15.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcExactHeight(10.toDp()),
        Constraints(10, 30, 15, 15),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeOf(40.toDp()),
        Constraints(30, 30, 35, 35),
      )
      assertConstraints(
        Constraints(20, 30, 15, 35),
        Modifier.rcWidthIn(10.toDp(), 15.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcHeightIn(5.toDp(), 10.toDp()),
        Constraints(10, 30, 15, 15),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcSizeIn(40.toDp(), 50.toDp(), 45.toDp(), 55.toDp()),
        Constraints(30, 30, 35, 35),
      )
    }

  /** SizeTest.kt:536 `testMeasurementConstraints_compulsorySatisfiable`. */
  @Test
  fun testMeasurementConstraints_compulsorySatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredWidth(20.toDp()),
        Constraints(20, 20, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeight(20.toDp()),
        Constraints(10, 30, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSize(20.toDp()),
        Constraints(20, 20, 20, 20),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredWidthIn(20.toDp(), 25.toDp()),
        Constraints(20, 25, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeightIn(20.toDp(), 25.toDp()),
        Constraints(10, 30, 20, 25),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSizeIn(20.toDp(), 20.toDp(), 25.toDp(), 25.toDp()),
        Constraints(20, 25, 20, 25),
      )
    }

  /** SizeTest.kt:571 `testMeasurementConstraints_compulsoryUnsatisfiable`. */
  @Test
  fun testMeasurementConstraints_compulsoryUnsatisfiable() =
    with(density) {
      assertConstraints(
        Constraints(20, 40, 15, 35),
        Modifier.rcRequiredWidth(15.toDp()),
        Constraints(15, 15, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeight(10.toDp()),
        Constraints(10, 30, 10, 10),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSize(40.toDp()),
        Constraints(40, 40, 40, 40),
      )
      assertConstraints(
        Constraints(20, 30, 15, 35),
        Modifier.rcRequiredWidthIn(10.toDp(), 15.toDp()),
        Constraints(10, 15, 15, 35),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredHeightIn(5.toDp(), 10.toDp()),
        Constraints(10, 30, 5, 10),
      )
      assertConstraints(
        Constraints(10, 30, 15, 35),
        Modifier.rcRequiredSizeIn(40.toDp(), 50.toDp(), 45.toDp(), 55.toDp()),
        Constraints(40, 45, 50, 55),
      )
      // When one dimension is unspecified and the other contradicts the incoming constraint.
      assertConstraints(
        Constraints(10, 10, 10, 10),
        Modifier.rcRequiredSizeIn(20.toDp(), 30.toDp(), Dp.Unspecified, Dp.Unspecified),
        Constraints(20, 20, 30, 30),
      )
      assertConstraints(
        Constraints(40, 40, 40, 40),
        Modifier.rcRequiredSizeIn(Dp.Unspecified, Dp.Unspecified, 20.toDp(), 30.toDp()),
        Constraints(20, 20, 30, 30),
      )
    }

  /** SizeTest.kt:698 `testMinWidthModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:731 `testMaxWidthModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:764 `testMinHeightModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:797 `testMaxHeightModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:830 `testWidthModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:861 `testHeightModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:892 `testWidthHeightModifiers_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:932 `testMinSizeModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:965 `testMaxSizeModifier_hasCorrectIntrinsicMeasurements`. */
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

  /** SizeTest.kt:998 `testPreferredSizeModifier_hasCorrectIntrinsicMeasurements`. */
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

  /**
   * SizeTest.kt:1864 `testModifiers_doNotCauseUnnecessaryRemeasure`, for the `size` and
   * `requiredSize` forms.
   */
  @Test
  fun testModifiers_doNotCauseUnnecessaryRemeasure() {
    var first by mutableStateOf(true)
    var totalMeasures = 0
    var secondBranchComposed = false
    @Composable
    fun CountMeasures(modifier: Modifier) {
      Layout(
        content = {},
        modifier = modifier,
        // remember the measurePolicy so it doesn't change and cause a relayout when recomposed
        measurePolicy =
          remember {
            { _, _ ->
              ++totalMeasures
              layout(0, 0) {}
            }
          },
      )
    }
    val scene =
      ImageComposeScene(width = SCENE_SIZE, height = SCENE_SIZE, density = density) {
        Box {
          if (first) Box {} else Row { secondBranchComposed = true }
          CountMeasures(Modifier.rcSizeOf(10.dp))
          CountMeasures(Modifier.rcRequiredSize(10.dp))
        }
      }
    try {
      scene.render(0L)
      assertEquals(2, totalMeasures)
      first = false
      scene.render(FRAME_NANOS)
      assertTrue(secondBranchComposed, "the state change recomposed the box")
      assertEquals(2, totalMeasures)
    } finally {
      scene.close()
    }
  }

  /** SizeTest.kt:1910 `testModifiers_equals`, for the `size` and `requiredSize` forms. */
  @Test
  fun testModifiers_equals() {
    assertEquals(Modifier.rcSizeOf(10.dp, 20.dp), Modifier.rcSizeOf(10.dp, 20.dp))
    assertEquals(Modifier.rcRequiredSize(10.dp, 20.dp), Modifier.rcRequiredSize(10.dp, 20.dp))

    assertNotEquals(Modifier.rcSizeOf(10.dp, 20.dp), Modifier.rcSizeOf(20.dp, 10.dp))
    assertNotEquals(Modifier.rcRequiredSize(10.dp, 20.dp), Modifier.rcRequiredSize(20.dp, 10.dp))
  }

  /** SizeTest.kt:1934 `testIntrinsicMeasurements_notQueriedWhenConstraintsAreFixed`. */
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

  /**
   * SizeTest.kt:2011 `sizeModifiers_doNotCauseCrashesWhenCreatingConstraints`. Unlike Compose, an
   * infinite min fills rather than being dropped (RcSizeBounds); this case only asserts no crash.
   */
  @Test
  fun sizeModifiers_doNotCauseCrashesWhenCreatingConstraints() {
    show {
      Box(Modifier.rcSize(minWidth = (-1).dp))
      Box(Modifier.rcSize(minWidth = 10.dp, maxWidth = 5.dp))
      Box(Modifier.rcSize(minHeight = (-1).dp))
      Box(Modifier.rcSize(minHeight = 10.dp, maxHeight = 5.dp))
      Box(
        Modifier.rcSize(
          minWidth = Dp.Infinity,
          maxWidth = Dp.Infinity,
          minHeight = Dp.Infinity,
          maxHeight = Dp.Infinity,
        ),
      )
    }
  }

  /** SizeTest.kt:2032 `requiredWidthChangesMinIntrinsicHeight`. */
  @Test
  fun requiredWidthChangesMinIntrinsicHeight() {
    assertEquals(
      IntSize(10, 10),
      sizeInIntrinsicParent(Modifier.height(IntrinsicSize.Min)) { rcRequiredWidth(it) },
    )
  }

  /** SizeTest.kt:2060 `requiredWidthChangesMaxIntrinsicHeight`. */
  @Test
  fun requiredWidthChangesMaxIntrinsicHeight() {
    assertEquals(
      IntSize(10, 10),
      sizeInIntrinsicParent(Modifier.height(IntrinsicSize.Max)) { rcRequiredWidth(it) },
    )
  }

  /** SizeTest.kt:2088 `requiredHeightChangesMinIntrinsicWidth`. */
  @Test
  fun requiredHeightChangesMinIntrinsicWidth() {
    assertEquals(
      IntSize(10, 10),
      sizeInIntrinsicParent(Modifier.width(IntrinsicSize.Min)) { rcRequiredHeight(it) },
    )
  }

  /** SizeTest.kt:2116 `requiredHeightChangesMaxIntrinsicWidth`. */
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

  /** SizeTest.kt:1392 `assertConstraints`: the constraints [modifier] hands its content. */
  private fun assertConstraints(
    incomingConstraints: Constraints,
    modifier: Modifier,
    expectedConstraints: Constraints,
  ) {
    var actualConstraints: Constraints? = null
    show {
      Layout({ BoxWithConstraints(modifier) { actualConstraints = constraints } }) { measurables, _
        ->
        measurables[0].measure(incomingConstraints)
        layout(0, 0) {}
      }
    }
    assertEquals(expectedConstraints, actualConstraints)
  }

  /**
   * LayoutTest.kt `testIntrinsics`: hands [test] the four intrinsics of [layout]'s first child, as
   * `(minWidth(height), minHeight(width), maxWidth(height), maxHeight(width))`.
   */
  private fun testIntrinsics(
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
        layout(0, 0) {}
      }
    }
    assertTrue(tested, "the intrinsics were queried")
  }

  /** One frame of [content]; a measure or layout failure throws from here. */
  private fun show(content: @Composable () -> Unit) {
    val scene = ImageComposeScene(SCENE_SIZE, SCENE_SIZE, density, content = content)
    try {
      scene.render(0L)
    } finally {
      scene.close()
    }
  }

  /** LayoutTest.kt `Ref`: a value a layout callback records. */
  private class Ref<T> {
    var value: T? = null
  }

  /** LayoutTest.kt `saveLayoutInfo`: the size and root position of the node. */
  private fun Modifier.saveLayoutInfo(size: Ref<IntSize>, position: Ref<Offset>): Modifier =
    onGloballyPositioned { coordinates ->
      size.value = coordinates.size
      position.value = coordinates.positionInRoot()
    }

  /**
   * LayoutTest.kt `Container`, with the parameters these tests use: a box of [width] x [height]
   * (each within the incoming constraints), filling them when [expanded], else wrapping its child,
   * which it centres.
   */
  @Composable
  private fun Container(
    modifier: Modifier = Modifier,
    expanded: Boolean = false,
    width: Dp? = null,
    height: Dp? = null,
    content: @Composable () -> Unit = {},
  ) {
    Layout(content, modifier) { measurables, incomingConstraints ->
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
          max(placeable?.width ?: 0, containerConstraints.minWidth)
        }
      val containerHeight =
        if (
          (containerConstraints.hasFixedHeight || expanded) && containerConstraints.hasBoundedHeight
        ) {
          containerConstraints.maxHeight
        } else {
          max(placeable?.height ?: 0, containerConstraints.minHeight)
        }
      layout(containerWidth, containerHeight) {
        placeable?.let {
          val position =
            Alignment.Center.align(
              IntSize(it.width, it.height),
              IntSize(containerWidth, containerHeight),
              layoutDirection,
            )
          it.place(position.x, position.y)
        }
      }
    }
  }

  /** A painter with a 400x400 intrinsic size, as in SizeTest.kt:2032-2140. */
  private object SquarePainter : Painter() {
    override val intrinsicSize: Size = Size(400f, 400f)

    override fun DrawScope.onDraw() {}
  }

  private companion object {
    /** A non-integer density, as on the devices Compose's tests run on, so dp and px differ. */
    val density = Density(2.625f)
    const val SCENE_SIZE = 1000
    const val FRAME_NANOS = 16_000_000L
  }
}

// Compose's size forms, as `rcSize` takes them (RcComposePlayer's applyWidthRange and
// applyHeightRange map a document's sizes to the same calls).

/** `size(width, height)`. */
private fun Modifier.rcSizeOf(width: Dp, height: Dp = width) =
  rcSize(minWidth = width, maxWidth = width, minHeight = height, maxHeight = height)

/** `widthIn(min, max)`. */
private fun Modifier.rcWidthIn(min: Dp = Dp.Unspecified, max: Dp = Dp.Unspecified) =
  rcSize(minWidth = min, maxWidth = max)

/** `heightIn(min, max)`. */
private fun Modifier.rcHeightIn(min: Dp = Dp.Unspecified, max: Dp = Dp.Unspecified) =
  rcSize(minHeight = min, maxHeight = max)

/** `sizeIn(minWidth, minHeight, maxWidth, maxHeight)`, in Compose's argument order. */
private fun Modifier.rcSizeIn(minWidth: Dp, minHeight: Dp, maxWidth: Dp, maxHeight: Dp) =
  rcSize(minWidth = minWidth, maxWidth = maxWidth, minHeight = minHeight, maxHeight = maxHeight)

/** `requiredWidth(width)`. */
private fun Modifier.rcRequiredWidth(width: Dp) =
  rcSize(minWidth = width, maxWidth = width, enforceIncoming = false)

/** `requiredHeight(height)`. */
private fun Modifier.rcRequiredHeight(height: Dp) =
  rcSize(minHeight = height, maxHeight = height, enforceIncoming = false)

/** `requiredSize(width, height)`. */
private fun Modifier.rcRequiredSize(width: Dp, height: Dp = width) =
  rcSize(
    minWidth = width,
    maxWidth = width,
    minHeight = height,
    maxHeight = height,
    enforceIncoming = false,
  )

/** `requiredWidthIn(min, max)`. */
private fun Modifier.rcRequiredWidthIn(min: Dp, max: Dp) =
  rcSize(minWidth = min, maxWidth = max, enforceIncoming = false)

/** `requiredHeightIn(min, max)`. */
private fun Modifier.rcRequiredHeightIn(min: Dp, max: Dp) =
  rcSize(minHeight = min, maxHeight = max, enforceIncoming = false)

/** `requiredSizeIn(minWidth, minHeight, maxWidth, maxHeight)`, in Compose's argument order. */
private fun Modifier.rcRequiredSizeIn(minWidth: Dp, minHeight: Dp, maxWidth: Dp, maxHeight: Dp) =
  rcSize(
    minWidth = minWidth,
    maxWidth = maxWidth,
    minHeight = minHeight,
    maxHeight = maxHeight,
    enforceIncoming = false,
  )
