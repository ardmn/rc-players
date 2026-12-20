package ee.schimke.composeai.rcplayer.aot.gradle

import javax.inject.Inject
import org.gradle.api.Named
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.provider.Property

/** One directory of `.rc` documents, compiled in one [mode] into one [packageName]. */
public abstract class RcAotDocumentSet @Inject constructor(private val setName: String) : Named {
  override fun getName(): String = setName

  /** The package the players are generated in. Required, and different for every set. */
  public abstract val packageName: Property<String>

  /**
   * `player` (the default): each document becomes a function over the shared `rc-player-compose`
   * player, with its bytes embedded. Plays every document, and every document shares one player.
   *
   * `compose`: each document becomes plain Compose UI with no player at runtime. Smaller and faster
   * for an app that plays only these documents, but it covers a subset of the format: a document it
   * cannot compile fails the build, naming the document and the feature.
   */
  public abstract val mode: Property<String>

  /**
   * `public` (the default) or `internal`: the visibility of every generated top-level declaration.
   * `internal` suits a library that wraps the players in its own API.
   */
  public abstract val visibility: Property<String>

  /** The directory the set's `.rc` files are read from. Defaults to `src/rc/<name>`. */
  public abstract val sourceDirectory: DirectoryProperty

  /** Shorthand for `mode = "player"`. */
  public fun player() {
    mode.set(MODE_PLAYER)
  }

  /** Shorthand for `mode = "compose"`. */
  public fun compose() {
    mode.set(MODE_COMPOSE)
  }

  public companion object {
    public const val MODE_PLAYER: String = "player"
    public const val MODE_COMPOSE: String = "compose"
  }
}
