import AppKit
import Combine
import Darwin
import SwiftUI

private final class WeakView { weak var value: NSView?; init(_ v:NSView?) {value=v} }

@main @MainActor struct LeanConsoleProof {
    static func cpu() -> Double {
        var r = rusage()
        precondition(getrusage(RUSAGE_SELF, &r) == 0)
        return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) +
            Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec)/1e6
    }
    static func memory() -> (Double, Double) {
        var r = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &r) { p in p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }}
        precondition(rc == 0)
        return (Double(r.ri_phys_footprint)/1048576, Double(r.ri_lifetime_max_phys_footprint)/1048576)
    }
    static func pause(_ ms: Int) async { try? await Task.sleep(nanoseconds: UInt64(ms)*1_000_000) }
    static func idle(_ label: String) async {
        let start = ProcessInfo.processInfo.systemUptime, used = cpu(); await pause(5100)
        print(String(format: "%@ idle %.5f%% physical %.3f MiB peak %.3f", label, 100*(cpu()-used)/(ProcessInfo.processInfo.systemUptime-start), memory().0,memory().1))
    }
    static func descend<T: NSView>(_ v: NSView,_ type:T.Type) -> T? {
        if let m=v as? T { return m }
        for child in v.subviews { if let m=descend(child,type) { return m } };return nil
    }
    static func distance(_ sv:NSScrollView) -> CGFloat {
        guard let doc=sv.documentView else {return .infinity}
        return doc.isFlipped ? doc.bounds.maxY - sv.documentVisibleRect.maxY : sv.documentVisibleRect.minY-doc.bounds.minY
    }
    static func main() async {
        let home=ProcessInfo.processInfo.environment["MD9_CONSOLE_FIXTURE"] ?? ""
        precondition(home.hasPrefix("/private/tmp/") && URL(fileURLWithPath:NSHomeDirectory()).resolvingSymlinksInPath() == URL(fileURLWithPath:home).resolvingSymlinksInPath())
        NSApplication.shared.setActivationPolicy(.prohibited)
        let suite="MediaDock9.console.QA."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let model=AppModel(defaults:defaults,allowMachineProbes:false), runner=model.runner
        runner.onBatchFinished=nil
        var rootEvents=0
        let token=model.objectWillChange.sink {rootEvents+=1}
        var failures=0
        func check(_ pass:Bool,_ name:String) { print("\(pass ? "PASS":"FAIL") \(name)"); if !pass {failures+=1} }
        let start=ProcessInfo.processInfo.systemUptime
        for cycle in 1...4 {
            runner.qaSet([], nil)
            var win:NSWindow?=NSWindow(contentRect:NSRect(x:0,y:0,width:740,height:224),styleMask:[.titled],backing:.buffered,defer:false)
            win!.isReleasedWhenClosed=false
            var host:NSHostingView<AnyView>?=NSHostingView(rootView:qaConsole(model))
            win!.contentView=host!
            host!.layoutSubtreeIfNeeded();await pause(60)
            let rows=(0..<5000).map {LogEntry(date:Date(timeIntervalSince1970:0),text:"Synthetic \(cycle) row \($0) — آزمایش",kind:.output)}
            let r0=rootEvents
            runner.qaSet(rows,nil)
            host!.layoutSubtreeIfNeeded();await pause(140)
            guard let scroll=descend(host!,NSScrollView.self), let doc=scroll.documentView else {print("FAIL no real console scroll view"); exit(2)}
            let mountTime=ProcessInfo.processInfo.systemUptime
            // A real content update at constant retention size has a new tail identity.
            let top=doc.isFlipped ? 0 : max(0,doc.bounds.height-scroll.contentSize.height)
            scroll.contentView.scroll(to:NSPoint(x:0,y:top))
            scroll.reflectScrolledClipView(scroll.contentView)
            await pause(25)
            let before=distance(scroll)
            let last=LogEntry(date:Date(timeIntervalSince1970:1),text:"Synthetic new tail \(cycle)",kind:.success)
            let expected = Array(rows.dropFirst()) + [last]
            runner.qaSet(expected,nil)
            host!.layoutSubtreeIfNeeded();await pause(190)
            let dist=distance(scroll)
            check(before>100 && dist<15,"fixed-size rolling history follows the new tail in the real scroll view (away \(Int(before)), final \(Int(dist)))")
            check(runner.entries.count==5000 && runner.entries.map(\.id)==expected.map(\.id) && runner.entries.map(\.text)==expected.map(\.text),"retains all 5,000 rows and actual order")
            check(rootEvents==r0,"console-only updates do not wake unrelated shell observers")
            let begin=cpu(), wall=ProcessInfo.processInfo.systemUptime, eventStart=rootEvents
            for i in 0..<64 { runner.qaDetail("Fixture status \(i)"); host!.layoutSubtreeIfNeeded() }
            print(String(format:"cycle %d 64 output-only updates %.3fms wall %.3fms cpu parent notifications %d rollout %.1fms footprint %.2f MiB",cycle,(ProcessInfo.processInfo.systemUptime-wall)*1000,(cpu()-begin)*1000,rootEvents-eventStart,(wall-mountTime)*1000,memory().0))
            check(rootEvents==eventStart,"status detail does not invalidate outer model")
            let beforeBusy=rootEvents; runner.qaSet(nil,true);runner.qaSet(nil,false)
            check(rootEvents==beforeBusy+2,"busy/idle changes reach shell controls")
            if cycle==4 {await idle("mounted")}
            let oldHost=WeakView(host)
            win!.contentView=nil;win!.close();host=nil;win=nil;await pause(80)
            check(oldHost.value==nil,"departed native host released")
            print(String(format:"closed cycle %d footprint %.3f MiB",cycle,memory().0))
        }
        await idle("closed");withExtendedLifetime(token){}
        print(String(format:"total %.2fs; failures %d",ProcessInfo.processInfo.systemUptime-start,failures))
        exit(failures == 0 ? 0:1)
    }
}
