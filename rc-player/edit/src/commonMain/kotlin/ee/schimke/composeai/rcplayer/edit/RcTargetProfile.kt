package ee.schimke.composeai.rcplayer.edit

import ee.schimke.composeai.rcplayer.protocol.RcDimensionType
import ee.schimke.composeai.rcplayer.protocol.RcDocument
import ee.schimke.composeai.rcplayer.protocol.RcDocumentCodec
import ee.schimke.composeai.rcplayer.protocol.RcHeader
import ee.schimke.composeai.rcplayer.protocol.RcHeaderValue
import ee.schimke.composeai.rcplayer.protocol.RcProfileOperations
import ee.schimke.composeai.rcplayer.protocol.RcTextLayout
import ee.schimke.composeai.rcplayer.protocol.RcWireLimits

/**
 * The AndroidX profile bits a document declares in its header (`DOC_PROFILES`), and that select
 * which operations a player decodes. Mirrors AndroidX's `RcProfiles`.
 */
public object RcProfiles {
  /** The standard set for an API level, supported by every player at that level. */
  public const val BASELINE: Int = 0x0

  /** Additive: operations beyond the profile's own set that only some players support. */
  public const val EXPERIMENTAL: Int = 0x1

  /** Additive: operations removed from the baseline after some API level. */
  public const val DEPRECATED: Int = 0x2

  /** Additive: reserved for a specific OEM player by external agreement. */
  public const val OEM: Int = 0x4

  /** Additive: a subset of the baseline for low-power devices or states. */
  public const val LOW_POWER: Int = 0x8

  /** The Android platform (launcher widget) player's set. */
  public const val WIDGETS: Int = 0x100

  /** The AndroidX embedded player's set. */
  public const val ANDROIDX: Int = 0x200

  /** A non-public Android native player's set. */
  public const val ANDROID_NATIVE: Int = 0x400

  /** Wear widgets (Tiles): a selected subset of the baseline. */
  public const val WEAR_WIDGETS: Int = 0x800
}

/**
 * A player a document is meant for: the document API level it reads, the profile bits it decodes
 * with, and so the exact set of operations it accepts.
 *
 * The named profiles in [RcTargetProfiles] mirror AndroidX's creation profiles
 * (`RcPlatformProfiles`); [of] builds the profile any `(apiLevel, profiles)` pair selects, as
 * AndroidX's `Operations.getOperations` does.
 */
public class RcTargetProfile
internal constructor(
  /** A short human-readable name, used in violation messages. */
  public val name: String,
  /** The document API level the player reads: 6 is Android 16 (Baklava), 7 and 8 are AndroidX. */
  public val apiLevel: Int,
  /** The [RcProfiles] bits a document written for this player declares. */
  public val profiles: Int,
  /** Every opcode the player decodes. An operation outside this set fails the document. */
  public val supportedOpcodes: Set<Int>,
  /**
   * Whether the player decodes with [supportedOpcodes] whatever the document's header declares — an
   * allow-list like Wear's — rather than with the set the header's own level and bits select.
   */
  internal val fixedOperations: Boolean = false,
  /**
   * What the player gets wrong in operations it does decode: forms of them it can't play, which
   * [adaptTo] writes another way and [validateFor] reports. Empty for every AndroidX profile.
   */
  public val missingFeatures: Set<RcPlayerFeature> = emptySet(),
) {
  /**
   * Decodes [bytes] as this player would: a `Skip` guard is resolved against this profile's API
   * level and bits, so content a writer guarded for newer or other players is dropped here exactly
   * as the target drops it.
   */
  public fun decode(bytes: ByteArray, limits: RcWireLimits = RcWireLimits()): RcDocument =
    RcDocumentCodec.decode(bytes, limits, libraryApiLevel = apiLevel, profile = profiles)

  override fun toString(): String =
    "RcTargetProfile($name, apiLevel=$apiLevel, profiles=$profiles" +
      (if (missingFeatures.isEmpty()) ")" else ", missing=$missingFeatures)")

  /**
   * This player without [opcodes]: the same level, bits and decoding, for a host that can't yet
   * read some of what its profile lists (a launcher that can't take core text, say), so adapting a
   * document to it rewrites or reports those operations as for any target lacking them.
   */
  public fun without(
    vararg opcodes: Int,
    name: String = "${this.name} without ${opcodes.toList()}",
  ): RcTargetProfile =
    RcTargetProfile(
      name,
      apiLevel,
      profiles,
      supportedOpcodes - opcodes.toSet(),
      fixedOperations,
      missingFeatures,
    )

  /**
   * This player without [features]: the same operations, for a player that decodes them but gets
   * some of their forms wrong (an embedded player that reads a padding only as a literal, say), so
   * adapting a document to it writes those forms another way and validating reports what is left.
   */
  public fun without(
    vararg features: RcPlayerFeature,
    name: String = "${this.name} without ${features.toList()}",
  ): RcTargetProfile =
    RcTargetProfile(
      name,
      apiLevel,
      profiles,
      supportedOpcodes,
      fixedOperations,
      missingFeatures + features,
    )

  /**
   * Whether the player reads an image's alpha, a text's size, a padding, and a background's or
   * border's float fields only as literals: below API level 7, and wherever
   * [RcPlayerFeature.VARIABLE_FLOAT_FIELDS] is missing.
   */
  internal val readsLiteralFloatFieldsOnly: Boolean
    get() = apiLevel < 7 || RcPlayerFeature.VARIABLE_FLOAT_FIELDS in missingFeatures

  /**
   * Whether the player reads a background's or border's colour only as the colour, not by id: below
   * API level 7, and wherever [RcPlayerFeature.MODIFIER_COLOR_REFERENCES] is missing.
   */
  internal val readsLiteralModifierColorsOnly: Boolean
    get() = apiLevel < 7 || RcPlayerFeature.MODIFIER_COLOR_REFERENCES in missingFeatures

  /**
   * Whether the player reads a `TextLayout`'s colour only as the colour, not by id: below API level
   * 7, whose player ignores [RcTextLayout.FLAG_DYNAMIC_COLOR] and draws the id as an ARGB value, so
   * nothing shows; and wherever [RcPlayerFeature.DYNAMIC_TEXT_COLOR] is missing.
   */
  internal val readsLiteralTextColorsOnly: Boolean
    get() = apiLevel < 7 || RcPlayerFeature.DYNAMIC_TEXT_COLOR in missingFeatures

  /**
   * Whether the player reads the fraction of a [RcDimensionType.FILL] size only as a literal, as
   * Android 17's platform widget player does: it lays a variable fraction out as the whole of the
   * parent. Android 16's reads no fraction at all ([ignoresFillFractions]).
   */
  internal val readsLiteralFillFractionsOnly: Boolean
    get() = isLauncherWidget

  /**
   * Whether the player lays every [RcDimensionType.FILL] size out as the whole of the parent,
   * whatever its fraction: Android 16's platform widget player, which has no fraction.
   */
  internal val ignoresFillFractions: Boolean
    get() = isLauncherWidget && apiLevel < 7

  /**
   * Whether the document plays in Android 16's platform widget player, which reads a few things its
   * successors read another way: see `RcAndroid16Forms.kt`.
   */
  internal val isAndroid16Widget: Boolean
    get() = isLauncherWidget && apiLevel < 7

  /**
   * Whether the player reads a row, column or flow layout's `spacedBy` only as a literal float:
   * launcher widgets, Wear widgets, and any player missing
   * [RcPlayerFeature.VARIABLE_LAYOUT_SPACING] (such as [RcTargetProfiles.ANDROIDX_VIEW]).
   */
  internal val readsLiteralLayoutSpacingOnly: Boolean
    get() =
      isLauncherWidget ||
        profiles and RcProfiles.WEAR_WIDGETS != 0 ||
        RcPlayerFeature.VARIABLE_LAYOUT_SPACING in missingFeatures

  /**
   * The newest `FEATURE_MEASURE_VERSION` (header key 17) the player lays a document out with:
   * [RcHeader.MEASURE_VERSION_COMPOSITIONAL] (5) for AndroidX's own players, which have it from
   * `remote-core` 1.0.0-alpha26 (androidx-main also made it their default for a document that
   * declares none; alpha26 still reads one as 4); [RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS]
   * (4) for every other player — launcher widgets (the Android 16 platform player), Wear widgets,
   * and any profile not naming AndroidX's — which predate version 5 or are not known to have it.
   *
   * [adaptTo] declares it in a header that declares none, so the document is laid out the same on
   * every player that has it whatever that player's default, and reports a document declaring a
   * newer one in [RcProfileAdaptation.notices].
   */
  public val measureVersion: Int
    get() =
      if (profiles and RcProfiles.ANDROIDX != 0) RcHeader.MEASURE_VERSION_COMPOSITIONAL
      else RcHeader.MEASURE_VERSION_ENFORCE_CONSTRAINTS

  public companion object {
    /**
     * The profile a player built from AndroidX's own tables would apply to a document declaring
     * [apiLevel] and [profiles] — `Operations.getOperations(apiLevel, profiles)`.
     *
     * Several intersected profiles (`ANDROIDX or WIDGETS`) give the operations every one of them
     * supports, so a document valid for the result plays on each.
     */
    public fun of(apiLevel: Int, profiles: Int): RcTargetProfile =
      RcTargetProfile(
        name = "api $apiLevel, profiles 0x${profiles.toString(16)}",
        apiLevel = apiLevel,
        profiles = profiles,
        supportedOpcodes = RcProfileOperations.of(apiLevel, profiles),
      )
  }
}

/** The players AndroidX's creation API writes for, by the name it gives them. */
public object RcTargetProfiles {
  /**
   * Launcher widgets on Android 16 (Baklava): document API level 6, the platform player's original
   * set. AndroidX `RcPlatformProfiles.WIDGETS_V6`. Its writer also refuses dynamic image alpha,
   * dynamic text size and float-expression operators added after level 6; [validateFor] checks
   * those too.
   */
  public val WIDGETS_V6: RcTargetProfile =
    RcTargetProfile.of(6, RcProfiles.BASELINE).named("Launcher widgets (Android 16, API level 6)")

  /** Launcher widgets at document API level 7. AndroidX `RcPlatformProfiles.WIDGETS_V7`. */
  public val WIDGETS_V7: RcTargetProfile =
    RcTargetProfile.of(7, RcProfiles.WIDGETS).named("Launcher widgets (API level 7)")

  /** The AndroidX embedded player. AndroidX `RcPlatformProfiles.ANDROIDX`. */
  public val ANDROIDX: RcTargetProfile =
    RcTargetProfile.of(8, RcProfiles.ANDROIDX).named("AndroidX player")

  /**
   * The AndroidX View player (`RemoteComposePlayer`): the same operations as [ANDROIDX], without
   * [RcPlayerFeature.VARIABLE_LAYOUT_SPACING], since `RowLayout` / `ColumnLayout` in `remote-core`
   * read `mSpacedBy` only as a literal float.
   */
  public val ANDROIDX_VIEW: RcTargetProfile =
    ANDROIDX.without(RcPlayerFeature.VARIABLE_LAYOUT_SPACING, name = "AndroidX View player")

  /**
   * The AndroidX embedded player with its experimental operations — macros, custom layouts, sound,
   * 2D meshes. The set the CMP player itself decodes, but for AndroidX's `MODIFIER_EVENT_HANDLER`,
   * which has no codec here.
   */
  public val ANDROIDX_EXPERIMENTAL: RcTargetProfile =
    RcTargetProfile.of(8, RcProfiles.ANDROIDX or RcProfiles.EXPERIMENTAL)
      .named("AndroidX player, experimental")

  /**
   * Wear OS widgets (Tiles): document API level 8 and an explicit allow-list, a subset of the
   * baseline without `CoreText`. AndroidX `RcPlatformProfiles.WEAR_WIDGETS`.
   */
  public val WEAR_WIDGETS: RcTargetProfile =
    RcTargetProfile(
      name = "Wear widgets",
      apiLevel = 8,
      profiles = RcProfiles.WEAR_WIDGETS,
      supportedOpcodes = RcProfileOperations.WEAR_WIDGETS,
      fixedOperations = true,
    )

  private fun RcTargetProfile.named(name: String): RcTargetProfile =
    RcTargetProfile(name, apiLevel, profiles, supportedOpcodes, fixedOperations, missingFeatures)
}

/**
 * A form of an operation a player decodes but can't play: what [RcTargetProfile.without] takes off
 * a profile, beside the operations [RcTargetProfile.supportedOpcodes] lists. An operation is in a
 * player's set or not; a feature is how a player it does decode may carry a value.
 */
public enum class RcPlayerFeature {
  /**
   * A variable in a float field AndroidX reads as either: an image's alpha, a text's size, a
   * padding, a background's or border's colour components, a border's width and corner. API level 6
   * has none; a player without it resolves such a field to nothing (a padding of NaN, and the
   * component it lays out with it). [adaptTo] writes each constant one as the literal it is, and
   * [validateFor] reports any that change while playing.
   */
  VARIABLE_FLOAT_FIELDS,

  /**
   * A background's or border's colour given as a colour id rather than as the colour. API level 6
   * has none; a player without it draws the components written beside the id, transparent.
   * [adaptTo] writes each constant one as the colour, and [validateFor] reports the rest.
   */
  MODIFIER_COLOR_REFERENCES,

  /**
   * A `TextLayout` colour given as a colour id ([RcTextLayout.FLAG_DYNAMIC_COLOR]) rather than as
   * the colour. API level 6 has none; a player without it draws the id as an ARGB value, near
   * transparent. [adaptTo] writes each constant one as the colour, and [validateFor] reports any
   * that change.
   */
  DYNAMIC_TEXT_COLOR,

  /**
   * A row, column or flow layout's `spacedBy` given as a variable (such as a `RemoteDensity.Host`
   * expression over the display's density). AndroidX's `CoreDocument` layout managers — used by the
   * AndroidX View player (`RemoteComposePlayer`), the Android 16 and 17 platform widget players,
   * and Wear widgets — read `mSpacedBy` only as a literal float, turning a variable id into `NaN`
   * layout dimensions (and failing downstream `FloatExpression`s that read measured sizes). Only
   * the Compose embedded players (`RcPlayer` and `RcComposePlayer`) resolve it. [adaptTo] writes
   * each constant spacing as a pixel literal ([hardcodeLayoutSpacing]), and [validateFor] reports
   * any that stay variable.
   */
  VARIABLE_LAYOUT_SPACING,
}

/**
 * The document API level this header declares, as AndroidX reads it from the version (`1.2` is 8,
 * `1.1` is 7, `1.0` is 6), or null for a version no AndroidX player reads.
 */
public val RcHeader.apiLevel: Int?
  get() =
    when {
      version.major == 1 && version.minor == 2 -> 8
      version.major == 1 && version.minor == 1 -> 7
      version.major == 1 && version.minor == 0 -> 6
      version.major == 0 && version.minor <= 3 -> 6
      else -> null
    }

/** The [RcProfiles] bits this header declares; a pre-level-7 header has none. */
public val RcHeader.profiles: Int
  get() =
    properties
      .lastOrNull { it.key == DOC_PROFILES }
      ?.let { (it.value as? RcHeaderValue.IntValue)?.value } ?: RcProfiles.BASELINE

/** AndroidX `Header.DOC_PROFILES`. */
internal const val DOC_PROFILES: Int = 14
