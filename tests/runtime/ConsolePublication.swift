import Combine
import Darwin
import Foundation

@main struct ConsolePublication {
    static func resources() -> (Double, Double, Double) {
        var usage = rusage()
        precondition(getrusage(RUSAGE_SELF, &usage) == 0)
        let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) +
          Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        var info = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &info) {
          $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
          }
        }
        precondition(rc == 0)
        return (cpu,Double(info.ri_phys_footprint)/1048576,Double(info.ri_lifetime_max_phys_footprint)/1048576)
    }
    @MainActor static func main() async {
        let runner = CommandRunner()
        var updates = 0, latestCount = 0, retainedSnapshots = 0, largestSnapshot = 0
        let pub = runner.$entries.dropFirst().sink { entries in
            updates += 1
            largestSnapshot = max(largestSnapshot, entries.count)
            if !entries.isEmpty { latestCount = entries.count; retainedSnapshots += entries.count }
        }
        let count = 7000
        var failures=0
        for turn in 1...4 {
            runner.clear()
            let update0=updates, work0=retainedSnapshots
            largestSnapshot = 0
            let a=resources(), start=ProcessInfo.processInfo.systemUptime
            // Only a synthetic plaintext logger, no files, media, accounts or network.
            let code = """
              BEGIN { for (i=1;i<=\(count);i++) printf "invented row %05d text فارسی\\n", i; print "Authorization: Bearer QA-secret-marker"; print "ordinary https://example.invalid/path"; print "tail-fixture" }
              """
            runner.run([CommandSpec(name:"Synthetic bench", executable:"/usr/bin/awk", arguments:[code], explanation:"Synthetic fixture",displayOverride:"Fixture")])
            var maxBeat=0.0, last=ProcessInfo.processInfo.systemUptime
            while runner.isRunning && ProcessInfo.processInfo.systemUptime-start<20 {
                try? await Task.sleep(nanoseconds: 10_000_000)
                let now=ProcessInfo.processInfo.systemUptime;maxBeat=max(maxBeat,(now-last)*1000);last=now
            }
            let b=resources(), lines=runner.entries.map(\.text), fixture=lines.filter{$0.hasPrefix("invented row ")}
            let correct = !runner.isRunning && runner.lastExitCode==0 && latestCount==5000 && lines.count==5000 &&
              runner.lastRunLines == Array(lines.suffix(2000)) && fixture.last=="invented row 07000 text فارسی" && fixture.first=="invented row 02006 text فارسی" &&
              lines.contains("[Private console line omitted]") && lines.contains("ordinary [link]") &&
              !runner.plainTextLog.contains("QA-secret-marker") && lines.contains("tail-fixture")
            // Existing retained-log limits stay unchanged. Verify exact order of all visible rows.
            let expected = Array(2006...7000).map { String(format:"invented row %05d text فارسی",$0) }
            let ordered = fixture==expected
            let n=updates-update0
            let ok=correct && ordered && n<1200 && largestSnapshot<=5000
            if !ok{failures += 1}
            print(String(format:"turn %d cpu %.3fms wall %.3fms heartbeat_max %.3fms physical %.3fMiB peak %.3fMiB updates %d cumulative_published_rows %d largest_snapshot %d correctness %@ order %@ gate %@",turn,(b.0-a.0)*1000,(ProcessInfo.processInfo.systemUptime-start)*1000,maxBeat,b.1,b.2,n,retainedSnapshots-work0,largestSnapshot,correct ? "PASS":"FAIL",ordered ? "PASS":"FAIL",ok ? "PASS":"FAIL"))
        }
        runner.clear()
        let a=resources(), t=ProcessInfo.processInfo.systemUptime
        try? await Task.sleep(nanoseconds:5_100_000_000)
        let b=resources()
        print(String(format:"5s idle CPU %.5f%% physical %.3fMiB peak %.3fMiB",100*(b.0-a.0)/(ProcessInfo.processInfo.systemUptime-t),b.1,b.2))
        withExtendedLifetime(pub){}
        if failures>0{exit(1)}
    }
}
