package ee.schimke.composeai.rccreation.compose.capture

import de.infix.testBalloon.framework.core.testSuite
import kotlin.test.assertIs
import platform.darwin.NSObject

val AppleCollectedImagesTest by testSuite {
    test("an Objective-C object has a strong key") {
        assertIs<StrongKey>(CollectedImages().keyOf(NSObject()))
    }
}
