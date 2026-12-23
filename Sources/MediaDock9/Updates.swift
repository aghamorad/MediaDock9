import AppKit
import CryptoKit
import Foundation
import SwiftUI

/// True 1-click in-app self-updater for MediaDock 9 (75-Year-Old Rule).
///
/// Quietly checks `aghamorad/MediaDock9/releases/latest` after launch. When a newer
/// cut exists, clicking **Update & Install** downloads `MediaDock9-*-App.zip` right
/// inside the app, verifies SHA-256 against `SHA256SUMS.txt` / `CHECKSUMS.txt`,
/// unpacks via `ditto`, clears `com.apple.quarantine`, swaps the running `.app` via
/// a detached helper script with automatic rollback (moving the previous copy to
/// `~/.Trash`), and reopens MediaDock 9 automatically.
@MainActor
final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle, checking, current, stale, updating(String), unknown, failed(String)
    }

    static let repository = "aghamorad/MediaDock9"
    private static let api = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    private static let fallback = URL(string: "https://github.com/\(repository)/releases/latest")!
    private static let timeout: TimeInterval = 9

    @Published private(set) var state: State = .idle
    @Published private(set) var latest: String?
    @Published private(set) var releaseURL: URL?
    @Published private(set) var assetName: String?
    @Published private(set) var downloadURL: URL?
    @Published private(set) var checksumsURL: URL?

    private var inFlight: Task<Void, Never>?

    var version: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var hasUpdate: Bool { state == .stale }

    var isUpdating: Bool {
        if case .updating = state { return true }
        return false
    }

    var stamp: String {
        guard let version else { return "MEDIA UTILITY" }
        if case .updating = state { return "UPDATING…" }
        if let latest, hasUpdate { return "UPDATE v\(latest)" }
        return "MEDIA UTILITY · v\(version)"
    }

    func check() {
        guard inFlight == nil, !isUpdating else { return }
        guard let version else {
            state = .unknown
            return
        }

        state = .checking

        inFlight = Task { [weak self] in
            guard let self else { return }
            defer { inFlight = nil }
            do {
                var request = URLRequest(url: Self.api, timeoutInterval: Self.timeout)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("MediaDock9/\(version)", forHTTPHeaderField: "User-Agent")
                request.cachePolicy = .reloadIgnoringLocalCacheData

                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw URLError(.badServerResponse)
                }
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = object["tag_name"] as? String else {
                    throw URLError(.cannotParseResponse)
                }

                let released = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
                latest = released
                if let html = object["html_url"] as? String, let url = URL(string: html) {
                    releaseURL = url
                }

                var foundApp: (String, URL)?
                var foundSums: URL?
                if let assets = object["assets"] as? [[String: Any]] {
                    for asset in assets {
                        let name = (asset["name"] as? String) ?? ""
                        guard let dl = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)) else { continue }
                        let low = name.lowercased()
                        if low == "sha256sums.txt" || low == "checksums.txt" {
                            foundSums = dl
                        } else if low.hasSuffix(".zip") && !low.contains("source") && (low.contains("app") || low.contains("mediadock")) {
                            foundApp = (name, dl)
                        }
                    }
                }
                assetName = foundApp?.0
                downloadURL = foundApp?.1
                checksumsURL = foundSums
                state = Self.isNewer(released, than: version) ? .stale : .current
            } catch {
                if let fallbackState = await checkViaRedirect(version: version) {
                    state = fallbackState
                } else {
                    state = .unknown
                }
            }
        }
    }

    /// Zero-API-quota fallback when `api.github.com` returns 403/429.
    private func checkViaRedirect(version: String) async -> State? {
        var headReq = URLRequest(url: Self.fallback, timeoutInterval: Self.timeout)
        headReq.httpMethod = "HEAD"
        headReq.setValue("MediaDock9/\(version)", forHTTPHeaderField: "User-Agent")
        guard let (_, response) = try? await URLSession.shared.data(for: headReq),
              let http = response as? HTTPURLResponse,
              (200...399).contains(http.statusCode),
              let finalURL = http.url else { return nil }
        let comps = finalURL.pathComponents
        guard let idx = comps.firstIndex(of: "tag"), idx + 1 < comps.count else { return nil }
        let tag = comps[idx + 1]
        let released = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        guard !released.isEmpty else { return nil }
        latest = released
        releaseURL = finalURL
        guard Self.isNewer(released, than: version) else { return .current }
        guard let sumsURL = URL(string: "https://github.com/\(Self.repository)/releases/download/\(tag)/SHA256SUMS.txt"),
              let (sumsData, sumsResp) = try? await URLSession.shared.data(from: sumsURL),
              let sHttp = sumsResp as? HTTPURLResponse, (200..<300).contains(sHttp.statusCode),
              let sumsText = String(data: sumsData, encoding: .utf8) else { return nil }
        for raw in sumsText.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n") {
            let parts = raw.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let name = String(parts.last!).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            let low = name.lowercased()
            if low.hasSuffix(".zip") && !low.contains("source") && (low.contains("app") || low.contains("mediadock")),
               let dl = URL(string: "https://github.com/\(Self.repository)/releases/download/\(tag)/\(name)") {
                assetName = name
                downloadURL = dl
                checksumsURL = sumsURL
                return .stale
            }
        }
        return nil
    }

    nonisolated static func isAllowedUpdateURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else { return false }
        return host == "github.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com"
    }

    func installUpdate() {
        guard !isUpdating else { return }
        guard let latest, let downloadURL, let assetName else {
            openRelease()
            return
        }
        guard Self.isAllowedUpdateURL(downloadURL) else {
            state = .failed("The update download link is not from an official GitHub HTTPS host; update aborted.")
            return
        }
        guard let sumsURL = self.checksumsURL, Self.isAllowedUpdateURL(sumsURL) else {
            state = .failed("This release is missing SHA256SUMS.txt; refusing to install an unverified update.")
            return
        }
        let targetApp = Bundle.main.bundleURL.path.hasSuffix(".app")
            ? Bundle.main.bundleURL.standardizedFileURL
            : URL(fileURLWithPath: "/Applications/MediaDock 9.app")
        let parentDir = targetApp.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            state = .failed("Move MediaDock 9.app into Applications first to update automatically.")
            return
        }

        state = .updating("Downloading MediaDock 9 v\(latest)…")
        Task { [weak self] in
            guard let self else { return }
            let stageDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("MediaDock9-Update-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
                let zipURL = stageDir.appendingPathComponent(assetName)
                let extractDir = stageDir.appendingPathComponent("extracted", isDirectory: true)
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

                var dlReq = URLRequest(url: downloadURL, timeoutInterval: 240)
                dlReq.setValue("MediaDock9/\(self.version ?? "0")", forHTTPHeaderField: "User-Agent")
                let (tmpZip, dlResp) = try await URLSession.shared.download(for: dlReq)
                guard let http = dlResp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    self.state = .failed("Could not download the update right now.")
                    return
                }
                try FileManager.default.moveItem(at: tmpZip, to: zipURL)

                self.state = .updating("Verifying download integrity (SHA-256)…")
                guard let (sumData, sumResp) = try? await URLSession.shared.data(from: sumsURL),
                      let sumHTTP = sumResp as? HTTPURLResponse, (200..<300).contains(sumHTTP.statusCode),
                      let sumText = String(data: sumData, encoding: .utf8),
                      let expected = Self.parseExpectedSha256(sumText, assetName: assetName) else {
                    try? FileManager.default.removeItem(at: stageDir)
                    self.state = .failed("Could not verify SHA-256 checksum; update aborted safely.")
                    return
                }
                let actual = try Self.sha256Hex(of: zipURL)
                guard actual.lowercased() == expected.lowercased() else {
                    try? FileManager.default.removeItem(at: stageDir)
                    self.state = .failed("Update failed SHA-256 verification and was discarded.")
                    return
                }

                self.state = .updating("Unpacking MediaDock 9 v\(latest)…")
                let unzip = Process()
                unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                unzip.arguments = ["-x", "-k", zipURL.path, extractDir.path]
                try unzip.run()
                unzip.waitUntilExit()

                let entries = (try? FileManager.default.contentsOfDirectory(at: extractDir, includingPropertiesForKeys: nil)) ?? []
                guard unzip.terminationStatus == 0,
                      let newApp = entries.first(where: { $0.pathExtension == "app" }),
                      FileManager.default.isExecutableFile(atPath: newApp.appendingPathComponent("Contents/MacOS/MediaDock9").path) else {
                    self.state = .failed("Downloaded archive did not contain a valid MediaDock 9.app.")
                    return
                }

                let xattr = Process()
                xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattr.arguments = ["-dr", "com.apple.quarantine", newApp.path]
                try? xattr.run()
                xattr.waitUntilExit()

                let pid = ProcessInfo.processInfo.processIdentifier
                let backupApp = parentDir.appendingPathComponent(".MediaDock9-backup-\(UUID().uuidString).app")
                let scriptURL = stageDir.appendingPathComponent("apply-update.sh")
                let script = """
                #!/bin/sh
                PID=\(pid)
                TARGET=\(Self.shellQuote(targetApp.path))
                BACKUP=\(Self.shellQuote(backupApp.path))
                NEWAPP=\(Self.shellQuote(newApp.path))
                STAGE=\(Self.shellQuote(stageDir.path))
                i=0
                while kill -0 "$PID" 2>/dev/null && [ $i -lt 30 ]; do
                  sleep 0.3
                  i=$((i+1))
                done
                if [ -e "$TARGET" ]; then
                  mv "$TARGET" "$BACKUP" || exit 1
                fi
                if mv "$NEWAPP" "$TARGET"; then
                  if [ -e "$BACKUP" ]; then
                    mv "$BACKUP" "$HOME/.Trash/MediaDock9-replaced-$(date +%s).app" 2>/dev/null || true
                  fi
                  open "$TARGET"
                else
                  if [ -e "$BACKUP" ]; then mv "$BACKUP" "$TARGET"; fi
                fi
                rm -rf "$STAGE"
                """
                try script.write(to: scriptURL, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

                self.state = .updating("Installing v\(latest) and reopening…")
                let launcher = Process()
                launcher.executableURL = URL(fileURLWithPath: "/bin/sh")
                launcher.arguments = [scriptURL.path]
                launcher.standardInput = FileHandle.nullDevice
                launcher.standardOutput = FileHandle.nullDevice
                launcher.standardError = FileHandle.nullDevice
                try launcher.run()

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    NSApp.terminate(nil)
                }
            } catch {
                try? FileManager.default.removeItem(at: stageDir)
                self.state = .failed("Update failed: \(error.localizedDescription)")
            }
        }
    }

    func openRelease() {
        NSWorkspace.shared.open(releaseURL ?? Self.fallback)
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parts(candidate), b = parts(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    static func parseExpectedSha256(_ text: String, assetName: String) -> String? {
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n") {
            let parts = raw.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let hash = String(parts[0]).lowercased()
            let file = String(parts.last!).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            let base = URL(fileURLWithPath: file).lastPathComponent
            if (file.caseInsensitiveCompare(assetName) == .orderedSame || base.caseInsensitiveCompare(assetName) == .orderedSame),
               hash.count == 64 {
                return hash
            }
        }
        return nil
    }

    private static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1024 * 1024)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func parts(_ value: String) -> [Int] {
        let bare = value.hasPrefix("v") || value.hasPrefix("V") ? String(value.dropFirst()) : value
        return bare.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }
}

// MARK: - The stamp

struct UpdateStamp: View {
    @EnvironmentObject private var updates: UpdateChecker
    @State private var showsCard = false
    @State private var showsAlert = false
    @State private var promptedVersion = ""

    var body: some View {
        Button { showsCard = true } label: {
            HStack(spacing: 6) {
                if updates.hasUpdate || updates.isUpdating {
                    StatusLight(color: RetroPalette.amber)
                }
                Text(updates.stamp)
                    .font(.system(size: 9, weight: (updates.hasUpdate || updates.isUpdating) ? .bold : .medium, design: .monospaced))
                    .foregroundStyle((updates.hasUpdate || updates.isUpdating) ? RetroPalette.amber : RetroPalette.ink.opacity(0.72))
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(updates.hasUpdate
              ? "A newer MediaDock 9 is ready. Click to update and install automatically."
              : "Which version this is, and whether a newer one is ready.")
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
            Button("Update & Install") {
                showsAlert = false
                updates.installUpdate()
            }
            Button("Later", role: .cancel) {
                showsAlert = false
            }
        } message: {
            Text("A newer version of MediaDock 9 is ready (you are on v\(updates.version ?? "unknown")). Press Update & Install to download, verify, and reopen automatically — no GitHub needed.")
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
                .foregroundStyle(updates.hasUpdate || updates.isUpdating ? RetroPalette.amber : RetroPalette.ink)

            HStack(spacing: 10) {
                if updates.hasUpdate {
                    Button("Update & Install v\(updates.latest ?? "")") { updates.installUpdate() }
                        .buttonStyle(RetroButtonStyle(prominent: true))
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
            return "MediaDock 9 checks automatically on launch and updates itself right inside the app."
        case .checking:
            return "Checking for updates…"
        case .current:
            return "You already have the newest version of MediaDock 9 (v\(updates.version ?? ""))."
        case .stale:
            return "MediaDock 9 v\(updates.latest ?? "") is ready (you are on v\(updates.version ?? "unknown")). Press Update & Install to download, verify, and reopen automatically."
        case .updating(let detail):
            return detail
        case .failed(let reason):
            return reason
        case .unknown:
            return "Could not reach GitHub right now. MediaDock 9 keeps working normally offline."
        }
    }
}
