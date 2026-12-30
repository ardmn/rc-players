package ee.schimke.composeai.rcmedia.edit

import ee.schimke.composeai.rclowering.RcExtensionLowering
import ee.schimke.composeai.rclowering.RcFloats
import ee.schimke.composeai.rclowering.RcLoweringNote.Change
import ee.schimke.composeai.rclowering.RcLoweringScope
import ee.schimke.composeai.rcmedia.ExperimentalRcLiveMedia
import ee.schimke.composeai.rcmedia.RcDrawMedia
import ee.schimke.composeai.rcmedia.RcLiveMedia
import ee.schimke.composeai.rcmedia.RcMediaAge
import ee.schimke.composeai.rcmedia.RcMediaCommandAction
import ee.schimke.composeai.rcmedia.RcMediaCommandEnabled
import ee.schimke.composeai.rcmedia.RcMediaCustomCommandAction
import ee.schimke.composeai.rcmedia.RcMediaCustomCommandEnabled
import ee.schimke.composeai.rcmedia.RcMediaCustomState
import ee.schimke.composeai.rcmedia.RcMediaCustomType
import ee.schimke.composeai.rcmedia.RcMediaOperation
import ee.schimke.composeai.rcmedia.RcMediaPlaybackState
import ee.schimke.composeai.rcmedia.RcMediaProperty
import ee.schimke.composeai.rcmedia.RcMediaSource
import ee.schimke.composeai.rcmedia.RcMediaStatus
import ee.schimke.composeai.rcmedia.RcMediaValue
import ee.schimke.composeai.rcplayer.protocol.RcDrawBitmapScaled
import ee.schimke.composeai.rcplayer.protocol.RcExtensionOperation
import ee.schimke.composeai.rcplayer.protocol.RcFloatConstant
import ee.schimke.composeai.rcplayer.protocol.RcFloatWord
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedAction
import ee.schimke.composeai.rcplayer.protocol.RcHostNamedActionValue
import ee.schimke.composeai.rcplayer.protocol.RcImageAttribute
import ee.schimke.composeai.rcplayer.protocol.RcWireExtension

/**
 * Leaves live media to the app: no built-in operation plays any. The app sets each new picture and
 * what it says of the player by name, and gets commands as named actions; [RcLoweredMediaNames] has
 * the names. Until it does, a document is as in a player with nothing to play: the still shows, and
 * no control is enabled.
 */
@ExperimentalRcLiveMedia
public object RcLiveMediaLowering : RcExtensionLowering {
  override val extension: RcWireExtension
    get() = RcLiveMedia

  override fun lower(operation: RcExtensionOperation, scope: RcLoweringScope) {
    when (operation as RcMediaOperation) {
      is RcMediaSource -> {
        val source = operation as RcMediaSource
        val names = names(source.mediaId, scope)
        scope.emitNamedInt(source.mediaId, names.status, RcMediaStatus.None.wireValue)
        scope.note(Change.Approximate, "nothing plays unless the app sets \"${names.picture}\"")
        if (scope.constantInteger(source.playId).let { it == null || it == 0 }) {
          scope.note(Change.Removed, "the document doesn't pause it by itself")
        }
      }
      is RcMediaAge -> {
        val age = operation as RcMediaAge
        scope.emitNamedInt(age.ageId, names(age.mediaId, scope).age, -1)
        scope.note(Change.Approximate, SET_BY_APP)
      }
      is RcDrawMedia -> draw(operation as RcDrawMedia, scope)
      is RcMediaCommandEnabled -> {
        val enabled = operation as RcMediaCommandEnabled
        val name = names(enabled.mediaId, scope).isEnabled(enabled.command)
        scope.emitNamedInt(enabled.enabledId, name, 0)
        scope.note(Change.Approximate, SET_BY_APP)
      }
      is RcMediaCustomCommandEnabled -> {
        val enabled = operation as RcMediaCustomCommandEnabled
        val names = names(enabled.mediaId, scope)
        scope.emitNamedInt(
          enabled.enabledId,
          names.isCustomEnabled(textOf(enabled.actionId, scope)),
          0,
        )
        scope.note(Change.Approximate, SET_BY_APP)
      }
      is RcMediaValue -> value(operation as RcMediaValue, scope)
      is RcMediaCustomState -> {
        val state = operation as RcMediaCustomState
        val name = names(state.mediaId, scope).customState(textOf(state.keyId, scope))
        when (state.type) {
          RcMediaCustomType.Boolean,
          RcMediaCustomType.Integer -> scope.emitNamedInt(state.valueId, name, 0)
          RcMediaCustomType.Float -> scope.emitNamedFloat(state.valueId, name, 0f)
          RcMediaCustomType.Text -> scope.emitNamedText(state.valueId, name)
        }
        scope.note(Change.Approximate, SET_BY_APP)
      }
      is RcMediaCommandAction -> {
        val action = operation as RcMediaCommandAction
        val value =
          action.value?.let { RcHostNamedActionValue.FloatValue(floatId(it, scope)) }
            ?: RcHostNamedActionValue.None
        val name = names(action.mediaId, scope).action(action.command)
        scope.emit(RcHostNamedAction(scope.text(name), value))
        scope.note(Change.Approximate, HANDLED_BY_APP)
      }
      is RcMediaCustomCommandAction -> {
        val action = operation as RcMediaCustomCommandAction
        val names = names(action.mediaId, scope)
        val command = textOf(action.actionId, scope)
        // An action has one value, so each argument goes ahead of the command in one of its own.
        for (argument in action.arguments) {
          val name = names.customArgument(command, textOf(argument.keyId, scope))
          val value =
            when (argument.type) {
              RcMediaCustomType.Boolean,
              RcMediaCustomType.Integer -> RcHostNamedActionValue.IntegerValue(argument.valueId)
              RcMediaCustomType.Float -> RcHostNamedActionValue.FloatValue(argument.valueId)
              RcMediaCustomType.Text -> RcHostNamedActionValue.TextValue(argument.valueId)
            }
          scope.emit(RcHostNamedAction(scope.text(name), value))
        }
        val name = scope.text(names.customAction(command))
        scope.emit(RcHostNamedAction(name, RcHostNamedActionValue.None))
        scope.note(Change.Approximate, HANDLED_BY_APP)
      }
    }
  }

  private fun value(operation: RcMediaValue, scope: RcLoweringScope) {
    val name = names(operation.mediaId, scope).value(operation.property)
    when (operation.property) {
      RcMediaProperty.PlaybackState ->
        scope.emitNamedInt(operation.valueId, name, RcMediaPlaybackState.Idle.wireValue)
      RcMediaProperty.ShowPause,
      RcMediaProperty.ShuffleModeEnabled,
      RcMediaProperty.RepeatMode -> scope.emitNamedInt(operation.valueId, name, 0)
      RcMediaProperty.Duration -> scope.emitNamedFloat(operation.valueId, name, -1f)
      RcMediaProperty.Title,
      RcMediaProperty.Artist -> scope.emitNamedText(operation.valueId, name)
      RcMediaProperty.Speed,
      RcMediaProperty.Volume -> scope.emitNamedFloat(operation.valueId, name, 1f)
      else -> scope.emitNamedFloat(operation.valueId, name, 0f)
    }
    scope.note(Change.Approximate, SET_BY_APP)
  }

  private fun draw(operation: RcDrawMedia, scope: RcLoweringScope) {
    val picture = scope.namedPicture(names(operation.mediaId, scope).picture)
    val (width, height) = scope.drawnSize()
    val pictureWidth = scope.newId()
    val pictureHeight = scope.newId()
    // The app's pictures have a size of their own.
    scope.emit(RcImageAttribute(pictureWidth, picture, RcImageAttribute.IMAGE_WIDTH, emptyList()))
    scope.emit(RcImageAttribute(pictureHeight, picture, RcImageAttribute.IMAGE_HEIGHT, emptyList()))
    scope.emit(
      RcDrawBitmapScaled(
        imageId = picture,
        srcLeft = ZERO,
        srcTop = ZERO,
        srcRight = RcFloats.value(pictureWidth),
        srcBottom = RcFloats.value(pictureHeight),
        dstLeft = ZERO,
        dstTop = ZERO,
        dstRight = width,
        dstBottom = height,
        scaleType = operation.scale.wireValue,
        scaleFactor = RcFloats.literal(1f),
        contentDescriptionId = 0,
      ),
    )
  }

  private fun names(mediaId: Int, scope: RcLoweringScope): RcLoweredMediaNames {
    val source =
      scope.document.operations.firstNotNullOfOrNull {
        (it as? RcMediaSource)?.takeIf { it.mediaId == mediaId }
      }
    return RcLoweredMediaNames(source?.let { textOf(it.sourceId, scope) } ?: "#$mediaId")
  }

  /** The text [id], or its number when it can change: a name can't. */
  private fun textOf(id: Int, scope: RcLoweringScope): String {
    scope.constantText(id)?.let {
      return it
    }
    scope.note(Change.Approximate, "a name that can change is \"#$id\" to the app")
    return "#$id"
  }

  private fun floatId(word: RcFloatWord, scope: RcLoweringScope): Int =
    word.referencedId ?: scope.newId().also { scope.declare(RcFloatConstant(it, word)) }

  private val ZERO = RcFloats.literal(0f)
  private const val SET_BY_APP = "stays as it is with nothing to play until the app sets it"
  private const val HANDLED_BY_APP = "the app gets a named action, also while it isn't enabled"
}
