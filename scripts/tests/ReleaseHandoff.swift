import CryptoKit
import Foundation

@main struct ReleaseHandoff {
  static func main() throws {
    let release = DesktopRelease.forTag("v0.4.1")!
    let sha = String(repeating: "0", count: 64)
    let app = [
      "name": release.name, "browser_download_url": release.asset.absoluteString,
      "digest": "sha256:" + sha,
    ]
    let manifest = [
      "name": "SHA256SUMS.txt", "browser_download_url": release.manifest.absoluteString,
    ]
    var cases = 0
    func expect(_ name: String, _ value: Bool) {
      print(value ? "PASS" : "FAIL", name)
      if !value { exit(1) }
      cases += 1
    }
    func releaseData(_ changes: [String: Any] = [:]) -> DesktopRelease? {
      var j: [String: Any] = [
        "tag_name": "v0.4.1", "html_url": release.page.absoluteString, "assets": [app, manifest],
        "prerelease": false, "draft": false,
      ]
      j.merge(changes) { _, n in n }
      return DesktopRelease.apiRecord(try! JSONSerialization.data(withJSONObject: j))
    }
    expect("stable API metadata", releaseData()?.apiDigest == sha)
    expect("draft refused", releaseData(["draft": true]) == nil)
    expect("prerelease refused", releaseData(["prerelease": true]) == nil)
    expect(
      "different tag identity refused",
      releaseData(["html_url": "https://github.com/aghamorad/MediaDock9/releases/tag/v0.3.0"])
        == nil)
    expect("ambiguous app refused", releaseData(["assets": [app, app, manifest]]) == nil)
    expect("missing manifest refused", releaseData(["assets": [app]]) == nil)
    expect(
      "wrong asset refused",
      releaseData([
        "assets": [
          manifest,
          ["name": "Another-App.zip", "browser_download_url": release.asset.absoluteString],
        ]
      ]) == nil)
    expect(
      "different release URL refused",
      releaseData([
        "assets": [
          manifest,
          ["name": release.name, "browser_download_url": release.manifest.absoluteString],
        ]
      ]) == nil)
    expect(
      "strict redirect",
      DesktopRelease.forPage(release.page)?.name == release.name
        && DesktopRelease.forPage(URL(string: "https://github.com/example/releases/tag/v0.4.1")!)
          == nil
    )
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "mdock-release-fixture-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let dest = root.appendingPathComponent("Downloads")
    try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
    let original = dest.appendingPathComponent("MediaDock9-0.4.1-App.zip")
    try Data("Existing downloaded copy".utf8).write(to: original)
    let supplied = URL(fileURLWithPath: CommandLine.arguments[1])
    let hash = SHA256.hash(data: try Data(contentsOf: supplied)).map { String(format: "%02x", $0) }
      .joined()
    let file = try UpdateChecker.storeVerifiedArchive(
      supplied, release: release, expected: hash, in: dest)
    expect(
      "verified archive byte identical", try Data(contentsOf: file) == Data(contentsOf: supplied))
    expect(
      "previous download preserved",
      try Data(contentsOf: original) == Data("Existing downloaded copy".utf8))
    expect(
      "normal quarantine retained",
      try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil)
    func refused(_ release: DesktopRelease, _ digest: String) -> Bool {
      do {
        _ = try UpdateChecker.storeVerifiedArchive(
          supplied, release: release, expected: digest, in: dest)
        return false
      } catch { return true }
    }
    expect("wrong digest rejected", refused(release, sha))
    expect("wrong embedded version rejected", refused(DesktopRelease.forTag("v0.4.2")!, hash))
    expect(
      "failed stages cleaned; previous files kept",
      try FileManager.default.contentsOfDirectory(atPath: dest.path).count == 2)
    for which in ["noexe", "wrongbundle", "extra"] {
      let other = supplied.deletingLastPathComponent().appendingPathComponent(which + ".zip")
      // The shared suite also runs against the previously published archive.
      guard FileManager.default.fileExists(atPath: other.path) else { continue }
      let otherDigest = SHA256.hash(data: try Data(contentsOf: other)).map {
        String(format: "%02x", $0)
      }.joined()
      do {
        _ = try UpdateChecker.storeVerifiedArchive(
          other, release: release, expected: otherDigest, in: dest)
        expect(which + " rejected", false)
      } catch { expect(which + " rejected", true) }
    }
    print("Release handoff assertions:", cases)
  }
}
