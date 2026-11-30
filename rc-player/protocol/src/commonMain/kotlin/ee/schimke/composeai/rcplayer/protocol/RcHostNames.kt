package ee.schimke.composeai.rcplayer.protocol

/** How a host's name for a named variable maps onto the names a document declares. */
public object RcHostNames {
  /**
   * The namespace of the variables a document's author declares (`USER:count`): AndroidX
   * `RemoteState.Domain.User`, vendored as `state/RemoteState.kt` under
   * `third_party/remote-creation-compose/expression/upstream/remote-creation-expression`.
   */
  public const val USER_NAMESPACE: String = "USER"

  /** Separates a variable's namespace from its name. */
  public const val NAMESPACE_SEPARATOR: Char = ':'

  /** Whether [name] says its namespace. */
  public fun isNamespaced(name: String): Boolean = NAMESPACE_SEPARATOR in name

  /** [name] in [USER_NAMESPACE]. */
  public fun userName(name: String): String = "$USER_NAMESPACE$NAMESPACE_SEPARATOR$name"

  /** [name] as written when it says its namespace, otherwise in [USER_NAMESPACE]. */
  public fun qualified(name: String): String = if (isNamespaced(name)) name else userName(name)

  /**
   * The declared name a host's [name] addresses: a name with a namespace as written, otherwise
   * `USER:name` when [declaredNames] has it, then [name]. The result may still be undeclared.
   */
  public fun resolve(name: String, declaredNames: Set<String>): String {
    val userName = userName(name)
    return when {
      isNamespaced(name) -> name
      userName in declaredNames -> userName
      else -> name
    }
  }

  /** [resolve]'s answer when [declaredNames] declares it; null otherwise. */
  public fun declaredName(name: String, declaredNames: Set<String>): String? =
    resolve(name, declaredNames).takeIf { it in declaredNames }
}
