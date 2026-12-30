package ee.schimke.composeai.rcvisibility.edit

import ee.schimke.composeai.rclowering.RcExtensionLowering
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rclowering.RcLoweringScope
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension
import ee.schimke.composeai.rcvisibility.RcPartVisibilityExtension
import ee.schimke.composeai.rcvisibility.RcReportVisibility

/**
 * Takes the reports of what is visible out of a document. No built-in operation tells an app what
 * is on the screen, and a component looks the same without one.
 */
public object RcPartVisibilityLowering : RcExtensionLowering {
  override val extension: RcWireExtension
    get() = RcPartVisibilityExtension

  override fun lower(operation: RcExtensionOperation, scope: RcLoweringScope) {
    val name = (operation as RcReportVisibility).name
    scope.note(Change.Removed, "the app isn't told when the part \"$name\" is visible")
  }
}
