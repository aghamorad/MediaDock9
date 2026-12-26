import AppKit
import Foundation

@main struct PrivateModelChecks {
    @MainActor static func main() throws {
        let suite="MediaDock-fixture-\(UUID())", defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let model=AppModel(defaults:defaults, allowMachineProbes:false); var fails=0
        func check(_ name:String,_ ok:Bool){ print("\(ok ? "PASS" : "FAIL") \(name)"); if !ok{fails += 1} }
        model.sourceChoice = .youtube; model.useYouTubeCookies=true; model.browserChoice = .chrome; model.browserProfileDirectory="QA-private-profile"
        let violations=["https://example.invalid/a","https://www.youtube.com@example.invalid/a","https://www.youtube.com:8443/a","https://someone@www.youtube.com/a","https://music.apple.com/a","http://www.youtube.com/a"]
        for (i,u) in violations.enumerated() {
            model.urlText=u
            check("private source refuses unexpected origin \(i+1)",(try? model.makeDownloadCommand(requireInstalledTool:false))==nil)
        }
        model.sourceChoice = .appleMusic; model.urlText="https://example.invalid/a"
        check("manual second source also refuses foreign host", (try? model.makeDownloadCommand(requireInstalledTool:false))==nil)
        let summary=model.diagnosticSummary()
        check("shared diagnostic excludes private profile and app location",!summary.contains("QA-private-profile") && !summary.contains(Bundle.main.bundleURL.path))
        check("synthetic actions did not touch browser/scan state", model.browserAccessState==nil && !model.isScanning)
        exit(fails==0 ? 0 : 1)
    }
}
