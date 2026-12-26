import AppKit
import CryptoKit
import Foundation
import SwiftUI

/// Stable release identity and checksum are fixed when the available update is shown.
struct DesktopRelease: Equatable {
  let version: String, name: String
  let page: URL, asset: URL, manifest: URL
  let apiDigest: String?
  static let base = "https://github.com/aghamorad/MediaDock9/releases"

  static func numbers(_ input: String) -> [Int]? {
    let v = input.first == "v" ? String(input.dropFirst()) : input
    let p = v.split(separator: ".", omittingEmptySubsequences: false)
    guard p.count == 3,
      p.allSatisfy({
        !$0.isEmpty && $0.count <= 9 && ($0.count == 1 || $0.first != "0")
          && $0.utf8.allSatisfy({ (48...57).contains($0) })
      })
    else { return nil }
    return p.compactMap { Int($0) }
  }
  static func hash(_ text: String) -> Bool {
    text.utf8.count == 64
      && text.utf8.allSatisfy {
        (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
      }
  }
  static func forTag(_ tag: String, manifest: String = "SHA256SUMS.txt", apiDigest: String? = nil)
    -> Self?
  {
    guard numbers(tag) != nil, ["SHA256SUMS.txt", "CHECKSUMS.txt"].contains(manifest) else {
      return nil
    }
    let v = tag.first == "v" ? String(tag.dropFirst()) : tag
    let name = "MediaDock9-\(v)-App.zip"
    let prefix = "\(base)/download/\(tag)/"
    return Self(
      version: v, name: name, page: URL(string: "\(base)/tag/\(tag)")!,
      asset: URL(string: prefix + name)!, manifest: URL(string: prefix + manifest)!,
      apiDigest: apiDigest)
  }
  static func apiRecord(_ data: Data) -> Self? {
    guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let tag = j["tag_name"] as? String, let r = forTag(tag),
      j["prerelease"] as? Bool == false, j["draft"] as? Bool == false,
      j["html_url"] as? String == r.page.absoluteString,
      let rows = j["assets"] as? [[String: Any]]
    else { return nil }
    let exact = rows.filter { $0["name"] as? String == r.name }
    guard exact.count == 1, exact[0]["browser_download_url"] as? String == r.asset.absoluteString
    else { return nil }
    var digest: String?
    if let field = exact[0]["digest"] as? String {
      guard field.hasPrefix("sha256:"), hash(String(field.dropFirst(7))) else { return nil }
      digest = String(field.dropFirst(7)).lowercased()
    }
    for m in ["SHA256SUMS.txt", "CHECKSUMS.txt"] {
      let entries = rows.filter { $0["name"] as? String == m }
      guard !entries.isEmpty else { continue }
      guard let checked = forTag(tag, manifest: m, apiDigest: digest), entries.count == 1,
        entries[0]["browser_download_url"] as? String == checked.manifest.absoluteString
      else { return nil }
      return checked
    }
    return nil
  }
  static func forPage(_ url: URL) -> Self? {
    guard let r = forTag(url.lastPathComponent), url.absoluteString == r.page.absoluteString else {
      return nil
    }
    return r
  }
}

private final class ReleaseRedirectPolicy: NSObject, URLSessionTaskDelegate {
  static func allowed(_ u: URL) -> Bool {
    guard u.scheme == "https", u.user == nil, u.password == nil, u.port == nil,
      let host = u.host?.lowercased()
    else { return false }
    return [
      "api.github.com", "github.com", "release-assets.githubusercontent.com",
      "objects.githubusercontent.com",
    ].contains(host)
  }
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(newRequest.url.map(Self.allowed) == true ? newRequest : nil)
  }
}

@MainActor
final class UpdateChecker: ObservableObject {
  enum State: Equatable {
    case idle, checking, current, ahead, stale
    case updating(String)
    case ready(URL)
    case unknown
    case failed(String)
  }
  private static let api = URL(
    string: "https://api.github.com/repos/aghamorad/MediaDock9/releases/latest")!
  private static let fallback = URL(string: DesktopRelease.base + "/latest")!
  private static let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.httpShouldSetCookies = false
    c.httpCookieStorage = nil
    c.urlCredentialStorage = nil
    c.requestCachePolicy = .reloadIgnoringLocalCacheData
    return URLSession(configuration: c, delegate: ReleaseRedirectPolicy(), delegateQueue: nil)
  }()
  @Published private(set) var state: State = .idle
  @Published private(set) var latest: String?
  private var reviewed: (DesktopRelease, String)?
  private var inFlight: Task<Void, Never>?
  var version: String? {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
  }
  var hasUpdate: Bool { state == .stale }
  var isUpdating: Bool {
    if case .updating = state { return true }
    return false
  }
  var stamp: String {
    if isUpdating { return "VERIFYING…" }
    if case .ready = state { return "UPDATE DOWNLOADED" }
    if hasUpdate, let latest { return "UPDATE v\(latest)" }
    return version.map { "MEDIA UTILITY · v\($0)" } ?? "MEDIA UTILITY"
  }
  nonisolated static func isAllowedUpdateURL(_ url: URL) -> Bool {
    ReleaseRedirectPolicy.allowed(url)
  }
  nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
    guard let a = DesktopRelease.numbers(candidate), let b = DesktopRelease.numbers(current) else {
      return false
    }
    return b.lexicographicallyPrecedes(a)
  }
  nonisolated static func parseExpectedSha256(_ text: String, assetName: String) -> String? {
    var match: String?
    for line in text.components(separatedBy: .newlines) {
      let p = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
      guard p.count == 2 else { continue }
      var file = p[1].drop(while: { $0 == " " || $0 == "\t" })
      if file.first == "*" { file = file.dropFirst() }
      guard file == assetName else { continue }
      let value = String(p[0])
      guard match == nil, DesktopRelease.hash(value) else { return nil }
      match = value.lowercased()
    }
    return match
  }
  private func small(_ u: URL, method: String = "GET") async throws -> (Data, HTTPURLResponse) {
    var q = URLRequest(url: u, timeoutInterval: 10)
    q.httpMethod = method
    if u == Self.api { q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept") }
    q.setValue("MediaDock9/\(version ?? "unknown")", forHTTPHeaderField: "User-Agent")
    let (bytes, response) = try await Self.session.bytes(for: q)
    guard let h = response as? HTTPURLResponse, h.url.map(Self.isAllowedUpdateURL) == true else {
      throw URLError(.badServerResponse)
    }
    var data = Data()
    for try await b in bytes {
      guard data.count < 524288 else { throw URLError(.dataLengthExceedsMaximum) }
      data.append(b)
    }
    return (data, h)
  }
  func recheck() {
    if case .ready = state {
      state = .idle
      check()
    }
  }
  func check() {
    guard !isUpdating, inFlight == nil else { return }
    if case .ready = state { return }
    reviewed = nil
    latest = nil
    guard let version, DesktopRelease.numbers(version) != nil else {
      state = .unknown
      return
    }
    state = .checking
    inFlight = Task {
      defer { inFlight = nil }
      do {
        let (data, response) = try await small(Self.api)
        let release: DesktopRelease?
        switch response.statusCode {
        case 200: release = DesktopRelease.apiRecord(data)
        case 403, 429:
          let (_, head) = try await small(Self.fallback, method: "HEAD")
          release = head.statusCode == 200 ? head.url.flatMap(DesktopRelease.forPage) : nil
        default: release = nil
        }
        guard let r = release else {
          state = .unknown
          return
        }
        latest = r.version
        if DesktopRelease.numbers(version) == DesktopRelease.numbers(r.version) {
          state = .current
          return
        }
        guard Self.isNewer(r.version, than: version) else {
          state = .ahead
          return
        }
        let (contents, manifestResponse) = try await small(r.manifest)
        guard manifestResponse.statusCode == 200,
          let text = String(data: contents, encoding: .utf8),
          let hash = Self.parseExpectedSha256(text, assetName: r.name),
          r.apiDigest == nil || r.apiDigest == hash
        else {
          state = .failed(
            "The release has no matching verified checksum. Your copy has not changed.")
          return
        }
        reviewed = (r, hash)
        state = .stale
      } catch { state = .unknown }
    }
  }

  /// The public build is ad-hoc signed. The release checksum establishes bytes,
  /// not publisher identity. Never remove quarantine or replace the running app.
  func installUpdate() {
    guard state == .stale, let (r, expected) = reviewed, let version,
      Self.isNewer(r.version, than: version)
    else { return }
    state = .updating("Downloading v\(r.version)…")
    Task {
      do {
        var q = URLRequest(url: r.asset, timeoutInterval: 240)
        q.setValue("MediaDock9/\(version)", forHTTPHeaderField: "User-Agent")
        let (temp, response) = try await Self.session.download(for: q)
        guard let h = response as? HTTPURLResponse, h.statusCode == 200,
          h.url.map(Self.isAllowedUpdateURL) == true
        else { throw URLError(.badServerResponse) }
        state = .updating("Verifying the archive…")
        guard
          let destination = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)
            .first
        else { throw URLError(.fileDoesNotExist) }
        let file = try await Task.detached(priority: .utility) {
          try Self.storeVerifiedArchive(temp, release: r, expected: expected, in: destination)
        }.value
        state = .ready(file)
      } catch {
        state = .failed(
          "Update could not be saved: \(error.localizedDescription) Your installed app has not changed."
        )
      }
    }
  }
  nonisolated static func storeVerifiedArchive(
    _ source: URL, release: DesktopRelease, expected: String, in dir: URL
  ) throws -> URL {
    let folder = dir.appendingPathComponent(
      "MediaDock 9 Update " + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let target = folder.appendingPathComponent(release.name)
    let staged = folder.appendingPathComponent(".verifying")
    var saved = false
    defer {
      // Only our staging file. Never recursively remove a folder a user may have added to.
      if !saved {
        _ = unlink(staged.path)
        _ = rmdir(folder.path)
      }
    }
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    guard
      FileManager.default.createFile(
        atPath: staged.path, contents: nil, attributes: [.posixPermissions: 0o600])
    else { throw URLError(.cannotCreateFile) }
    let output = try FileHandle(forWritingTo: staged)
    defer { try? output.close() }
    var hash = SHA256()
    var count = 0
    while let block = try input.read(upToCount: 1_048_576), !block.isEmpty {
      count += block.count
      guard count <= 268_435_456 else { throw URLError(.dataLengthExceedsMaximum) }
      try output.write(contentsOf: block)
      hash.update(data: block)
    }
    try output.synchronize()
    guard count > 0, hash.finalize().map({ String(format: "%02x", $0) }).joined() == expected else {
      throw URLError(.cannotDecodeRawData)
    }
    // A release checksum alone does not establish that the package even contains the app.
    func inspect(_ args: [String], limit: Int) throws -> Data {
      let reader = Process()
      let p = Pipe()
      reader.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
      reader.arguments = args
      reader.standardOutput = p
      reader.standardError = FileHandle.nullDevice
      try reader.run()
      defer { p.fileHandleForReading.closeFile() }
      var bytes = Data()
      while let block = try p.fileHandleForReading.read(upToCount: 16384), !block.isEmpty {
        guard bytes.count + block.count <= limit else {
          if reader.isRunning { reader.terminate() }
          p.fileHandleForReading.closeFile()
          reader.waitUntilExit()
          throw URLError(.cannotDecodeContentData)
        }
        bytes.append(block)
      }
      reader.waitUntilExit()
      guard reader.terminationStatus == 0 else { throw URLError(.cannotDecodeContentData) }
      return bytes
    }
    let members = try inspect(["-Z1", staged.path], limit: 262144)
    guard
      let names = String(data: members, encoding: .utf8)?.split(separator: "\n").map(String.init),
      names.count == Set(names).count,
      names.allSatisfy({
        ($0.hasPrefix("MediaDock 9.app/") || $0.hasPrefix("__MACOSX/"))
          && !$0.split(separator: "/").contains("..")
      }),
      names.contains("MediaDock 9.app/Contents/Info.plist"),
      names.contains("MediaDock 9.app/Contents/MacOS/MediaDock9")
    else { throw URLError(.cannotDecodeContentData) }
    let bytes = try inspect(
      ["-p", staged.path, "MediaDock 9.app/Contents/Info.plist"], limit: 65536)
    guard
      let info = (try? PropertyListSerialization.propertyList(from: bytes, format: nil))
        as? [String: Any],
      info["CFBundleIdentifier"] as? String == "com.morad.mediadock9",
      info["CFBundleExecutable"] as? String == "MediaDock9",
      info["CFBundleShortVersionString"] as? String == release.version
    else { throw URLError(.cannotDecodeContentData) }
    var stagedURL = staged
    // Explicitly preserve normal Finder/Gatekeeper checks for the handoff.
    var values = URLResourceValues()
    values.quarantineProperties = [
      kLSQuarantineAgentNameKey as String: "MediaDock 9",
      kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
      kLSQuarantineDataURLKey as String: release.asset,
    ]
    try stagedURL.setResourceValues(values)
    guard
      (try stagedURL.resourceValues(forKeys: [.quarantinePropertiesKey])).quarantineProperties
        != nil
    else { throw URLError(.cannotCreateFile) }
    try FileManager.default.moveItem(at: staged, to: target)
    saved = true
    return target
  }
}
// MARK: - The stamp

struct UpdateStamp: View {
  @EnvironmentObject private var updates: UpdateChecker
  @State private var showsCard = false
  @State private var showsAlert = false
  @State private var promptedVersion = ""

  var body: some View {
    Button {
      showsCard = true
    } label: {
      HStack(spacing: 6) {
        if updates.hasUpdate || updates.isUpdating {
          StatusLight(color: RetroPalette.amber)
        }
        Text(updates.stamp)
          .font(
            .system(
              size: 9, weight: (updates.hasUpdate || updates.isUpdating) ? .bold : .medium,
              design: .monospaced)
          )
          .foregroundStyle(
            (updates.hasUpdate || updates.isUpdating)
              ? RetroPalette.amber : RetroPalette.ink.opacity(0.72))
        Spacer(minLength: 0)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(
      updates.hasUpdate
        ? "A newer MediaDock 9 is ready. Click to download a verified update."
        : "Which version this is, and whether a newer one is ready."
    )
    .sheet(isPresented: $showsCard) {
      UpdateCard()
        .environmentObject(updates)
    }
    .onChange(of: updates.state) { _, newState in
      if newState == .stale, let ver = updates.latest, promptedVersion != ver {
        promptedVersion = ver
        showsAlert = true
      }
    }
    .alert("MediaDock 9 v\(updates.latest ?? "") is Ready", isPresented: $showsAlert) {
      Button("Download verified update") {
        showsAlert = false
        updates.installUpdate()
      }
      Button("Later", role: .cancel) {
        showsAlert = false
      }
    } message: {
      Text(
        "A newer version of MediaDock 9 is ready (you are on v\(updates.version ?? "unknown")). Download the verified archive. Your installed copy stays unchanged until you replace it yourself."
      )
    }
  }
}

// MARK: - The card

struct UpdateCard: View {
  @EnvironmentObject private var updates: UpdateChecker
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("UPDATES")
        .font(.retro(10, weight: .bold))
        .tracking(0.8)

      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text("Version")
          .font(.retro(12, weight: .semibold))
          .frame(width: 122, alignment: .trailing)
        Text(updates.version.map { "v\($0)" } ?? "unknown")
          .font(.system(size: 12, design: .monospaced))
        Spacer(minLength: 0)
      }

      Text(statusSentence)
        .font(.retro(12))
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(
          updates.hasUpdate || updates.isUpdating ? RetroPalette.amber : RetroPalette.ink)

      HStack(spacing: 10) {
        if updates.hasUpdate {
          Button("Download verified v\(updates.latest ?? "")") { updates.installUpdate() }
            .buttonStyle(RetroButtonStyle(prominent: true))
        } else if case .ready(let file) = updates.state {
          Button("Show download in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([file])
          }.buttonStyle(RetroButtonStyle(prominent: true))
          Button("Check again") { updates.recheck() }.buttonStyle(RetroButtonStyle())
        } else if updates.isUpdating {
          ProgressView().controlSize(.small)
        } else {
          Button(updates.state == .checking ? "Checking…" : "Check for updates") { updates.check() }
            .buttonStyle(RetroButtonStyle())
            .disabled(updates.state == .checking)
        }
        Spacer()
        Button("Close") { dismiss() }
          .buttonStyle(RetroButtonStyle())
          .keyboardShortcut(.cancelAction)
      }
    }
    .padding(18)
    .frame(width: 520)
    .background(RetroPalette.paper)
  }

  private var statusSentence: String {
    switch updates.state {
    case .idle:
      return "MediaDock 9 checks for stable releases and can save a verified archive to Downloads."
    case .checking:
      return "Checking for updates…"
    case .ahead: return "Your build is newer than the latest stable release."
    case .ready(let file):
      return
        "Verified download: \(file.lastPathComponent). Show it in Finder, quit MediaDock 9, then replace the app when ready."
    case .current:
      return "You already have the newest version of MediaDock 9 (v\(updates.version ?? ""))."
    case .stale:
      return
        "MediaDock 9 v\(updates.latest ?? "") is ready (you are on v\(updates.version ?? "unknown")). Download its verified archive. Your installed copy will not be replaced."
    case .updating(let detail):
      return detail
    case .failed(let reason):
      return reason
    case .unknown:
      return "Could not reach GitHub right now. MediaDock 9 keeps working normally offline."
    }
  }
}
