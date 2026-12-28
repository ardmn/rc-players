/// The bytes of a document as a digest of 16 hex digits: FNV-1a, 64 bits
/// (http://www.isthe.com/chongo/tech/comp/fnv/#FNV-param).
func fnv1aDigest(of bytes: some Sequence<UInt8>) -> String {
  let offsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
  let prime: UInt64 = 0x100_0000_01b3
  let hash = bytes.reduce(offsetBasis) { hash, byte in (hash ^ UInt64(byte)) &* prime }
  let hexDigits = 16
  let hex = String(hash, radix: hexDigits)
  return String(repeating: "0", count: hexDigits - hex.count) + hex
}
