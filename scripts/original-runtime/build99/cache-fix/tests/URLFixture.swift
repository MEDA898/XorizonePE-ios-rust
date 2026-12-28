import Foundation
func hpeExternalWebTarget(_ raw: String) -> URL? {
    guard !raw.isEmpty, raw.utf8.count <= 8192,
          raw.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !CharacterSet.whitespacesAndNewlines.contains($0) }),
          let parts = URLComponents(string: raw),
          let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
          let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
          let url = parts.url else { return nil }
    return url
}
@main struct URLFixture {
 static func main() {
  let ok = ["https://github.com/horizon/example?x=a%2Bb", "http://example.invalid/path", "HTTPS://example.invalid/"]
  for raw in ok { precondition(hpeExternalWebTarget(raw) != nil) }
  for raw in ["file:///tmp/x", "incy://abc", "javascript:alert(1)", "https://", "https:///path", "https://user:pass@example.invalid", "https://user@example.invalid", "https://a b", "https://a\n.example", String(repeating:"x",count:8193)] {
   precondition(hpeExternalWebTarget(raw) == nil, raw)
  }
  precondition(hpeExternalWebTarget(ok[0])?.absoluteString == ok[0])
  print("PASS native Foundation URL policy: HTTP(S), valid host, no credentials/schemes/control, unchanged escaped query")
 }
}
