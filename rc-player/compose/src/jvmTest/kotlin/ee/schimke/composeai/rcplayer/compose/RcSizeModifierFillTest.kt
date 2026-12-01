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

import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Compose's `SizeTest` defaultMinSize and fill cases, with [rcSize]'s required forms as the bounds.
 */
class RcSizeModifierFillTest : RcSizeLayoutTest() {
  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L617 (testDefaultMinSize):
  // the required forms bound Compose's `defaultMinSize`, or pass its constraints through.
  @Test
  fun testDefaultMinSize() =
    with(density) {
      var laidOut = 0
      show {
        // Constraints are applied.
        Layout(
          content = {},
          modifier =
            Modifier.wrapContentSize()
              .rcRequiredSizeIn(
                minWidth = Dp.Unspecified,
                minHeight = Dp.Unspecified,
                maxWidth = 30.toDp(),
                maxHeight = 40.toDp(),
              )
              .defaultMinSize(minWidth = 10.toDp(), minHeight = 20.toDp()),
        ) { _, constraints ->
          assertEquals(expected = 10, actual = constraints.minWidth)
          assertEquals(expected = 20, actual = constraints.minHeight)
          assertEquals(expected = 30, actual = constraints.maxWidth)
          assertEquals(expected = 40, actual = constraints.maxHeight)
          laidOut++
          layout(width = 0, height = 0) {}
        }
        // Constraints are not applied.
        Layout(
          content = {},
          modifier =
            Modifier.rcRequiredSizeIn(
                minWidth = 10.toDp(),
                minHeight = 20.toDp(),
                maxWidth = 100.toDp(),
                maxHeight = 110.toDp(),
              )
              .defaultMinSize(minWidth = 50.toDp(), minHeight = 50.toDp()),
        ) { _, constraints ->
          assertEquals(expected = 10, actual = constraints.minWidth)
          assertEquals(expected = 20, actual = constraints.minHeight)
          assertEquals(expected = 100, actual = constraints.maxWidth)
          assertEquals(expected = 110, actual = constraints.maxHeight)
          laidOut++
          layout(width = 0, height = 0) {}
        }
        // Defaults values are not changing.
        Layout(
          content = {},
          modifier =
            Modifier.rcRequiredSizeIn(
                minWidth = 10.toDp(),
                minHeight = 20.toDp(),
                maxWidth = 100.toDp(),
                maxHeight = 110.toDp(),
              )
              .defaultMinSize(),
        ) { _, constraints ->
          assertEquals(expected = 10, actual = constraints.minWidth)
          assertEquals(expected = 20, actual = constraints.minHeight)
          assertEquals(expected = 100, actual = constraints.maxWidth)
          assertEquals(expected = 110, actual = constraints.maxHeight)
          laidOut++
          layout(width = 0, height = 0) {}
        }
      }

      assertEquals(expected = 3, actual = laidOut)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L676 (testDefaultMinSize_withCoercingMaxConstraints).
  @Test
  fun testDefaultMinSize_withCoercingMaxConstraints() =
    with(density) {
      var laidOut = false
      show {
        Layout(
          content = {},
          modifier =
            Modifier.wrapContentSize()
              .rcRequiredSizeIn(
                minWidth = Dp.Unspecified,
                minHeight = Dp.Unspecified,
                maxWidth = 30.toDp(),
                maxHeight = 40.toDp(),
              )
              .defaultMinSize(minWidth = 70.toDp(), minHeight = 80.toDp()),
        ) { _, constraints ->
          assertEquals(expected = 30, actual = constraints.minWidth)
          assertEquals(expected = 40, actual = constraints.minHeight)
          assertEquals(expected = 30, actual = constraints.maxWidth)
          assertEquals(expected = 40, actual = constraints.maxHeight)
          laidOut = true
          layout(width = 0, height = 0) {}
        }
      }

      assertTrue(laidOut)
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1031 (testFillModifier_correctSize).
  @Test
  fun testFillModifier_correctSize() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier =
        Modifier.rcRequiredSize(width = parentWidth.toDp(), height = parentHeight.toDp())
      val childWidth = 40
      val childHeight = 30
      val childModifier = Modifier.rcSizeOf(width = childWidth.toDp(), height = childHeight.toDp())

      assertEquals(
        expected = IntSize(width = childWidth, height = childHeight),
        actual = calculateSizeFor(parentModifier = parentModifier, modifier = childModifier),
      )
      assertEquals(
        expected = IntSize(width = parentWidth, height = childHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxWidth().then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = childWidth, height = parentHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxHeight().then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = parentWidth, height = parentHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxSize().then(childModifier),
          ),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1088 (testFractionalFillModifier_correctSize_whenSmallerChild).
  @Test
  fun testFractionalFillModifier_correctSize_whenSmallerChild() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier =
        Modifier.rcRequiredSize(width = parentWidth.toDp(), height = parentHeight.toDp())
      val childWidth = 40
      val childHeight = 30
      val childModifier = Modifier.rcSizeOf(width = childWidth.toDp(), height = childHeight.toDp())

      assertEquals(
        expected = IntSize(width = childWidth, height = childHeight),
        actual = calculateSizeFor(parentModifier = parentModifier, modifier = childModifier),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = childHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxWidth(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = childWidth, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxHeight(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxSize(fraction = 0.5f).then(childModifier),
          ),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1116 (testFractionalFillModifier_correctSize_whenLargerChild).
  @Test
  fun testFractionalFillModifier_correctSize_whenLargerChild() =
    with(density) {
      val parentWidth = 100
      val parentHeight = 80
      val parentModifier =
        Modifier.rcRequiredSize(width = parentWidth.toDp(), height = parentHeight.toDp())
      val childWidth = 70
      val childHeight = 50
      val childModifier = Modifier.rcSizeOf(width = childWidth.toDp(), height = childHeight.toDp())

      assertEquals(
        expected = IntSize(width = childWidth, height = childHeight),
        actual = calculateSizeFor(parentModifier = parentModifier, modifier = childModifier),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = childHeight),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxWidth(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = childWidth, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxHeight(fraction = 0.5f).then(childModifier),
          ),
      )
      assertEquals(
        expected = IntSize(width = parentWidth / 2, height = parentHeight / 2),
        actual =
          calculateSizeFor(
            parentModifier = parentModifier,
            modifier = Modifier.fillMaxSize(fraction = 0.5f).then(childModifier),
          ),
      )
    }

  // Ported from
  // https://github.com/androidx/androidx/blob/66ea9cc404a4/compose/foundation/foundation-layout/src/androidDeviceTest/kotlin/androidx/compose/foundation/layout/SizeTest.kt#L1144 (testFractionalFillModifier_coerced).
  @Test
  fun testFractionalFillModifier_coerced() =
    with(density) {
      val childMinWidth = 40
      val childMinHeight = 30
      val childMaxWidth = 60
      val childMaxHeight = 50
      val childModifier =
        Modifier.rcRequiredSizeIn(
          minWidth = childMinWidth.toDp(),
          minHeight = childMinHeight.toDp(),
          maxWidth = childMaxWidth.toDp(),
          maxHeight = childMaxHeight.toDp(),
        )

      assertEquals(
        expected = IntSize(width = childMinWidth, height = childMinHeight),
        actual =
          calculateSizeFor(
            parentModifier = Modifier,
            modifier = childModifier.then(Modifier.fillMaxSize(fraction = -0.1f)),
          ),
      )
      assertEquals(
        expected = IntSize(width = childMinWidth, height = childMinHeight),
        actual =
          calculateSizeFor(
            parentModifier = Modifier,
            modifier = childModifier.then(Modifier.fillMaxSize(fraction = 0.1f)),
          ),
      )
      assertEquals(
        expected = IntSize(width = childMaxWidth, height = childMaxHeight),
        actual =
          calculateSizeFor(
            parentModifier = Modifier,
            modifier = childModifier.then(Modifier.fillMaxSize(fraction = 1.2f)),
          ),
      )
    }
}
