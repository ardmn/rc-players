package ee.schimke.composeai.rcplayer.aot.gradle

import javax.inject.Inject
import org.gradle.api.Action
import org.gradle.api.NamedDomainObjectContainer
import org.gradle.api.model.ObjectFactory
import org.gradle.api.provider.Property

/**
 * `rcAot { … }`: the `.rc` documents a project compiles ahead of time, in named sets.
 *
 * ```
 * rcAot {
 *   documentSets {
 *     register("cards") {              // the .rc files in src/rc/cards
 *       packageName = "com.example.cards"
 *       mode = "player"                // the shared rc-player-compose player
 *     }
 *     register("badge") {              // the .rc files in src/rc/badge
 *       packageName = "com.example.badge"
 *       mode = "compose"               // plain Compose UI, no player
 *     }
 *   }
 * }
 * ```
 *
 * Use `player` when the app plays other documents too, so they share one player; use `compose` for
 * the one or two documents an app plays when it would otherwise carry the player for them alone.
 */
public abstract class RcAotExtension @Inject constructor(objects: ObjectFactory) {
  /** Each set compiles one directory of documents, in one mode, into one package. */
  public val documentSets: NamedDomainObjectContainer<RcAotDocumentSet> =
    objects.domainObjectContainer(RcAotDocumentSet::class.java)

  public fun documentSets(action: Action<NamedDomainObjectContainer<RcAotDocumentSet>>) {
    action.execute(documentSets)
  }

  /**
   * The `ee.schimke.composeai:rc-player-aot` version that compiles the documents. Defaults to the
   * version released with this plugin; the `rcAotCompiler` configuration replaces it entirely.
   */
  public abstract val compilerVersion: Property<String>

  /**
   * The `ee.schimke.composeai:rc-player-compose` version a `player` set adds as an `api`
   * dependency. Defaults to the version released with this plugin.
   */
  public abstract val playerVersion: Property<String>

  /**
   * Whether a `player` set adds `rc-player-compose` to the source set's `api` dependencies. The
   * generated functions name its types, so a library that turns this off must add it itself,
   * through a BOM for instance.
   */
  public abstract val addPlayerDependency: Property<Boolean>
}
