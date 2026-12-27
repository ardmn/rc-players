package ee.schimke.composeai.rccreation.extensionsample

import kotlin.io.encoding.Base64
import kotlinx.coroutines.runBlocking

/** Prints the card's document, as Base64: `card "Ada Lovelace" "Grace Hopper"`. */
fun main(args: Array<String>) = runBlocking {
  println(Base64.encode(ratingCard(args.toList().ifEmpty { SPEAKERS })))
}

val SPEAKERS = listOf("Ada Lovelace", "Grace Hopper")
