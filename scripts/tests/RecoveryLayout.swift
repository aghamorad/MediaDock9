import AppKit
import SwiftUI

@main
struct RecoveryLayout {
    @MainActor static func main() throws {
        let suite = "MediaDock9.layout.qa.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(defaults: defaults, allowMachineProbes: false)
        let short = MediaDockErrorDiagnosis(
            category: .commandFailed, headline: "Synthetic command stopped",
            explanation: "This test process finished without producing a file.",
            nextStep: "Review the local test fixture and retry.",
            actions: [.openSetup, .rescanTools])
        let stress = MediaDockErrorDiagnosis(
            category: .commandFailed, headline: "Synthetic service error",
            explanation: String(repeating: "A local synthetic diagnostic message that must remain readable after resizing. ", count: 100),
            nextStep: "Review the local fixture. No account is involved.",
            actions: [.openSetup, .rescanTools, .updateTools, .revealAppInFinder])
        for (name, diagnosis) in [("Normal", short), ("Long", stress)] {
            let view = RecoveryBanner(diagnosis: diagnosis)
                .environmentObject(model).frame(width: 801)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            guard let cg = renderer.cgImage else { fatalError("Render failed") }
            let height = cg.height
            let bitmap = NSBitmapImageRep(cgImage: cg)
            if let folder = ProcessInfo.processInfo.environment["MEDIADOCK_LAYOUT_PROOF"], let png = bitmap.representation(using: .png, properties: [:]) {
                try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
            }
            print("\(name): \(cg.width) × \(height)")
            guard height <= 240 else {
                print("FAIL: Recovery banner displaces the reading/download workspace at the minimum window size")
                exit(1)
            }
        }
        print("PASS: native hosted recovery banner remains bounded")
    }
}
