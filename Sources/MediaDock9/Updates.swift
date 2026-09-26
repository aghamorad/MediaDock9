import Foundation
import SwiftUI

/// Is this a stale cut of MediaDock 9?
///
/// One question to GitHub when the window opens: what is the newest release? If
/// it is newer than the version this build was cut at, the sidebar footer says so
/// — quietly, in the margin — and the card behind it carries the rest.
///
/// Nothing here ever interrupts a download. A notice that halted a job would be
/// worse than the stale build it was warning about, so the answer only ever
/// decorates a corner the reader is already looking at.
///
/// Failure is the ordinary case, not the exception: no network, a firewall, or
/// GitHub throttled to a crawl all land on `.unknown`, and the app carries on
/// exactly as it did before. There is deliberately no error a reader can see —
/// "we could not check" is our problem, not theirs.
///
/// The build's version is read from the bundle, which is the one number
/// `scripts/build_app.sh` ships. The checker never guesses it: a build that
/// cannot say what version it is says nothing at all rather than calling itself
/// out of date.
@MainActor
final class UpdateChecker: ObservableObject {
    enum State: Equatable {
        case idle, checking, current, stale, unknown
    }

    static let repository = "aghamorad/MediaDock9"
    private static let api = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    private static let fallback = URL(string: "https://github.com/\(repository)/releases/latest")!

    /// GitHub answers, or it does not; a throttled connection can leave the
    /// request open for minutes. Nothing is waiting on the answer, so cut it
    /// loose and call that "unknown" rather than letting a check sit in flight.
    private static let timeout: TimeInterval = 9

    @Published private(set) var state: State = .idle
    @Published private(set) var latest: String?
    @Published private(set) var releaseURL: URL?

    private var inFlight: Task<Void, Never>?

    /// The version this build was cut at, or nil when there is no bundle to ask.
    var version: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var hasUpdate: Bool { state == .stale }

    /// The line in the sidebar footer. Before the check answers it is the plain
    /// version stamp; it only ever becomes a notice once it knows something.
    var stamp: String {
        guard let version else { return "MEDIA UTILITY" }
        if let latest, hasUpdate { return "v\(latest) IS OUT" }
        return "MEDIA UTILITY · v\(version)"
    }

    func check() {
        guard inFlight == nil else { return }

        // Without a version of our own there is nothing honest to compare, so
        // the check is skipped rather than run and misread.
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
                // The API's own media type: it is the documented way to ask, and
                // it keeps the response on the versioned shape.
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.cachePolicy = .reloadIgnoringLocalCacheData

                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    throw URLError(.badServerResponse)
                }
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = object["tag_name"] as? String else {
                    throw URLError(.cannotParseResponse)
                }

                // The tag arrives dressed as `v0.3.3`, and every string that
                // shows it writes its own `v` in front. Keep the number here so
                // the copy owns the prefix and the two cannot double up.
                let released = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                latest = released
                if let html = object["html_url"] as? String, let url = URL(string: html) {
                    releaseURL = url
                }
                state = Self.isNewer(released, than: version) ? .stale : .current
            } catch {
                // Deliberately quiet. The reader was not doing anything wrong and
                // the app still works; a failure notice would be noise.
                state = .unknown
            }
        }
    }

    func openRelease() {
        NSWorkspace.shared.open(releaseURL ?? Self.fallback)
    }

    /// `0.3.3` and `v0.3.3` are the same number, and a tag carrying more parts
    /// than we expect compares on the parts it has rather than throwing.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parts(candidate), b = parts(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func parts(_ value: String) -> [Int] {
        let bare = value.hasPrefix("v") || value.hasPrefix("V") ? String(value.dropFirst()) : value
        return bare.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }
}

// MARK: - The stamp

/// The version in the sidebar's bottom corner, and the door to the card. It is a
/// button in every state, because asking "am I current?" is a fair question
/// whether or not anything turned up.
struct UpdateStamp: View {
    @EnvironmentObject private var updates: UpdateChecker
    @State private var showsCard = false

    var body: some View {
        Button { showsCard = true } label: {
            HStack(spacing: 6) {
                if updates.hasUpdate {
                    StatusLight(color: RetroPalette.amber)
                }
                Text(updates.stamp)
                    .font(.system(size: 9, weight: updates.hasUpdate ? .bold : .medium, design: .monospaced))
                    .foregroundStyle(updates.hasUpdate ? RetroPalette.amber : RetroPalette.ink.opacity(0.72))
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(updates.hasUpdate
              ? "A newer MediaDock 9 has been cut. Click for the version and where to get it."
              : "Which version this is, and whether a newer one has been cut.")
        .sheet(isPresented: $showsCard) {
            UpdateCard()
                .environmentObject(updates)
        }
    }
}

// MARK: - The card

/// Reached only from the stamp, and never opened on its own: a card that threw
/// itself over the window on launch would be the app interrupting a download to
/// talk about itself.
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
                .foregroundStyle(updates.hasUpdate ? RetroPalette.amber : RetroPalette.ink)

            HStack(spacing: 10) {
                if updates.hasUpdate {
                    Button("Get v\(updates.latest ?? "")") { updates.openRelease() }
                        .buttonStyle(RetroButtonStyle(prominent: true))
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

    /// What the check found, said plainly. An unanswered check is never dressed
    /// up as good news: "could not reach the shelf" is its own sentence, and the
    /// app runs the same either way.
    private var statusSentence: String {
        switch updates.state {
        case .idle:
            return "MediaDock 9 has not asked yet. Checking reaches GitHub once; nothing is downloaded and nothing is installed."
        case .checking:
            return "Asking GitHub which release is newest…"
        case .current:
            return "Newest cut. You already have it — whatever is wrong is not our bug."
        case .stale:
            return "A newer cut is out — v\(updates.latest ?? ""). You are running v\(updates.version ?? "unknown")."
        case .unknown:
            return "Could not reach the shelf. The app runs the same either way, and releases are listed on the project page."
        }
    }
}
