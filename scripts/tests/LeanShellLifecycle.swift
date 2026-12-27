import AppKit
import Combine
import CryptoKit
import Darwin
import SwiftUI

/// Non-activating native shell fixture. No app entrypoint, provider URL, updater check, or machine/credential probe.
@main
struct LeanShellLifecycle {
    static func usage() -> (cpu: Double, physical: Double, peak: Double) {
        var ru = rusage()
        precondition(getrusage(RUSAGE_SELF, &ru) == 0)
        var r = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &r) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        precondition(rc == 0)
        return (Double(ru.ru_utime.tv_sec + ru.ru_stime.tv_sec) +
                Double(ru.ru_utime.tv_usec + ru.ru_stime.tv_usec) / 1e6,
                Double(r.ri_phys_footprint)/1048576, Double(r.ri_lifetime_max_phys_footprint)/1048576)
    }
    @MainActor static func idle(_ label: String) async {
        let start = ProcessInfo.processInfo.systemUptime, u = usage()
        try? await Task.sleep(nanoseconds: 5_100_000_000)
        let dt = ProcessInfo.processInfo.systemUptime - start, v = usage()
        print(String(format: "%@ %.2fs CPU %.4f%% physical %.3f MiB peak %.3f MiB", label, dt, (v.cpu-u.cpu)*100/dt,v.physical,v.peak))
    }

    @MainActor static func main() async {
        guard let path = ProcessInfo.processInfo.environment["MD9_FIXTURE_HOME"], path.hasPrefix("/private/tmp/"),
              let given = realpath(path, nil), let actual = realpath(FileManager.default.homeDirectoryForCurrentUser.path, nil),
              String(cString: given) == String(cString: actual) else {
            fatalError("Run only inside the isolated fixture launcher")
        }
        free(given); free(actual)
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let suite = "MD9.Shell.QA." + UUID().uuidString
        let d = UserDefaults(suiteName:suite)!
        defer { d.removePersistentDomain(forName: suite) }
        for k in ["youtubeFolder", "spotifyFolder", "appleMusicFolder"] { d.set(path+"/empty",forKey:k) }
        let model = AppModel(defaults:d, allowMachineProbes:false), updates = UpdateChecker()
        model.section = .troubleshooting
        var notifications = 0, failures = 0
        let token = model.objectWillChange.sink { _ in notifications += 1 }
        for cycle in 1...4 {
            weak var oldHost: NSView?, oldWindow: NSWindow?
            do {
                let w = NSWindow(contentRect: NSRect(x:0,y:0,width:980,height:760),
                                 styleMask:[.titled,.resizable,.closable],backing:.buffered,defer:false)
                w.isReleasedWhenClosed = false
                let h = NSHostingView(rootView: RootView().environmentObject(model).environmentObject(updates)
                    .preferredColorScheme(.light).frame(minWidth:980,minHeight:760))
                oldWindow = w; oldHost = h
                let start = ProcessInfo.processInfo.systemUptime
                w.contentView = h; h.layoutSubtreeIfNeeded()
                try? await Task.sleep(nanoseconds:30_000_000)
                let mount = (ProcessInfo.processInfo.systemUptime-start)*1000
                let t = ProcessInfo.processInfo.systemUptime, c = usage().cpu
                let n = notifications
                for _ in 0..<24 {
                    model.section = .troubleshooting
                    h.layoutSubtreeIfNeeded()
                    await Task.yield()
                }
                let changes = notifications-n
                let ms = (ProcessInfo.processInfo.systemUptime-t)*1000, cpu = (usage().cpu-c)*1000
                let n2 = notifications
                model.section = .download
                h.layoutSubtreeIfNeeded()
                model.section = .troubleshooting
                h.layoutSubtreeIfNeeded()
                if changes != 0 || notifications-n2 != 2 || model.section != .troubleshooting ||
                    w.isVisible || h.bounds.width < 980 || h.bounds.height < 760 { failures += 1 }
                print(String(format:"cycle %d: mount+30ms settle %.2fms; 24 unchanged selections %.3fms (%.3fms CPU), notifications %d; two changed selections %d; footprint %.3f MiB; bounds %.0fx%.0f",
                             cycle,mount,ms,cpu,changes,notifications-n2,usage().physical,h.bounds.width,h.bounds.height))
                if cycle == 4 { await idle("hidden mounted root") }
                w.contentView = nil; w.close()
            }
            try? await Task.sleep(nanoseconds:200_000_000)
            if oldHost != nil || oldWindow != nil { failures += 1 }
            print(String(format:"closed %d: physical %.3f MiB host released %@ window released %@",cycle,usage().physical,oldHost == nil ? "yes":"no",oldWindow == nil ? "yes":"no"))
        }
        await idle("after fourth close")
        // Separate raster witnesses after timing. This is native SwiftUI offscreen output, not Finder/AX proof.
        @MainActor func witness(_ route: AppSection) -> String {
            model.section = route
            let r = ImageRenderer(content: RootView().environmentObject(model).environmentObject(updates)
                .preferredColorScheme(.light).frame(width: 980, height: 760))
            r.scale = 1
            guard let cg = r.cgImage, cg.width == 980, cg.height == 760, let bytes = cg.dataProvider?.data else {
                fatalError("Missing offscreen route pixels")
            }
            return SHA256.hash(data:bytes as Data).map { String(format:"%02x", $0) }.joined()
        }
        let first = witness(.troubleshooting), other = witness(.download), again = witness(.troubleshooting)
        print("route pixels:", first, other, again)
        guard first != other && first == again else { fatalError("Rendered content did not change/restore") }
        withExtendedLifetime(token) {}
        print("unchanged/current, changed routes, non-activating layout: \(4-failures)/4")
        if failures > 0 { exit(1) }
    }
}
