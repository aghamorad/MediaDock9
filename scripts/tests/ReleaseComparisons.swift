import Foundation

@main struct ReleaseComparisons {
  @MainActor static func main() {
    let a = String(repeating: "a", count: 64)
    let b = String(repeating: "b", count: 64)
    let name = "MediaDock9-1.0.0-App.zip"
    let cases: [(String, Bool)] = [
      ("stable move forward", UpdateChecker.isNewer("v1.0.0", than: "0.4.1")),
      ("prerelease not stable", !UpdateChecker.isNewer("1.0.0-beta.2", than: "0.4.1")),
      ("invalid version ignored", !UpdateChecker.isNewer("1.foo.3", than: "0.4.1")),
      ("malformed current ignored", !UpdateChecker.isNewer("1.0.0", than: "unknown")),
      ("exact manifest", UpdateChecker.parseExpectedSha256(a + "  " + name, assetName: name) == a),
      ("binary manifest", UpdateChecker.parseExpectedSha256(a + " *" + name, assetName: name) == a),
      (
        "no conflicting entry",
        UpdateChecker.parseExpectedSha256(a + "  " + name + "\n" + b + "  " + name, assetName: name)
          == nil
      ),
      (
        "path is not exact release asset",
        UpdateChecker.parseExpectedSha256(a + "  old/" + name, assetName: name) == nil
      ),
      (
        "reject nonhex",
        UpdateChecker.parseExpectedSha256(
          String(repeating: "q", count: 64) + "  " + name, assetName: name) == nil
      ),
      (
        "case-sensitive asset",
        UpdateChecker.parseExpectedSha256(a + "  " + name.lowercased(), assetName: name) == nil
      ),
    ]
    for (k, v) in cases { print(v ? "PASS" : "FAIL", k) }
    if cases.contains(where: { !$0.1 }) { exit(1) }
  }
}
