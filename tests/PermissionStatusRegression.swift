import Foundation

@main
struct PermissionStatusRegression {
    static func main() {
        var failures: [String] = []
        func check(_ ok: Bool, _ message: String) { if !ok { failures.append(message) } }
        let applications = PrivacyPermission.automationApplications
        check(applications.map(\.name) == ["Microsoft Word", "Microsoft PowerPoint", "Pages", "Numbers", "Keynote", "Adobe Illustrator", "System Events"],
              "the applications in the order of the destinations of pasting, then Illustrator and System Events")
        check(applications.map(\.bundleIDs) == [["com.microsoft.Word"], ["com.microsoft.Powerpoint"], ["com.apple.Pages", "com.apple.iWork.Pages"],
                                                ["com.apple.Numbers", "com.apple.iWork.Numbers"], ["com.apple.Keynote", "com.apple.iWork.Keynote"],
                                                ["com.adobe.illustrator"], ["com.apple.systemevents"]],
              "the identifiers, Creator Studio and iWork for Pages, Numbers and Keynote: \(applications.map(\.bundleIDs))")
        check(PrivacyPermission.alternativesResult([-600, 0]) == 0, "the version that runs")
        check(PrivacyPermission.alternativesResult([-600, -600]) == -600, "none runs")
        check(PrivacyPermission.alternativesResult([0, -1743]) == -1743, "both run, one refused")
        check(PrivacyPermission.alternativesResult([-1744, -600]) == -1744, "not asked yet")
        check(PrivacyPermission.alternativesResult([-50, -1743]) == -1743, "refused after an unknown answer")
        check(PrivacyPermission.alternativesResult([-50, -1744]) == -1744, "not asked after an unknown answer")
        check(PrivacyPermission.alternativesResult([0, -50]) == -50, "an unknown answer is not allowed")
        check(PrivacyPermission.automationStatus(0) == .allowed, "allowed")
        check(PrivacyPermission.automationStatus(-1743) == .notAllowed, "refused")
        check(PrivacyPermission.automationStatus(-1744) == .notAllowed, "not asked yet")
        check(PrivacyPermission.automationStatus(-600) == .notRunning, "not running")
        check(PrivacyPermission.automationStatus(-50) == .unknown && PrivacyPermission.automationStatus(-1712) == .unknown, "another answer")
        check(PrivacyPermission.automationStatus(PrivacyPermission.alternativesResult([-600, -600])) == .notRunning, "no version runs")

        // One application that never answers leaves the lamps of the others to their answers; one that is not running is
        // not asked. A and B run; B does not answer until it is released; C does not run; D runs as its second version.
        let lock = NSLock(), release = DispatchSemaphore(value: 0)
        var running: Set<String> = ["a", "b", "d2"], answers: [String: Int32] = ["a": 0, "b": 0, "d2": -1744], asked: [String] = [], shown: [Int: PermissionStatus] = [:]
        func count(_ id: String) -> Int { lock.lock(); defer { lock.unlock() }; return asked.filter { $0 == id }.count }
        func spin(_ seconds: TimeInterval = 5, until done: () -> Bool = { false }) {
            let limit = Date(timeIntervalSinceNow: seconds)
            while !done() && Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        }
        let reader = AutomationStatusReader(applications: [["a"], ["b"], ["c"], ["d1", "d2"]], isRunning: { running.contains($0) }, ask: { id in
            check(!Thread.isMainThread, "asked on the main thread")
            lock.lock(); asked.append(id); let answer = answers[id] ?? -600; lock.unlock()
            if id == "b" { release.wait() }
            return answer
        }, show: { index, status in
            check(Thread.isMainThread, "shown off the main thread")
            shown[index] = status
        })
        reader.read()
        check(shown == [0: .unknown, 1: .unknown, 2: .notRunning, 3: .unknown], "before the answers: \(shown)")
        spin { shown[0] == .allowed && shown[3] == .notAllowed }
        check(shown == [0: .allowed, 1: .unknown, 2: .notRunning, 3: .notAllowed], "one that does not answer holds the others: \(shown)")
        check(count("c") == 0 && count("d1") == 0, "one that is not running is asked")
        lock.lock(); answers["a"] = -1743; lock.unlock()
        for _ in 0..<3 { reader.read() }
        spin { shown[0] == .notAllowed }
        check(shown[0] == .notAllowed, "a changed permission is not shown: \(shown)")
        spin(0.2)
        check(count("b") == 1, "one that has not answered is asked again")
        // B quits while it is asked, then opens again: its lamp says so, and is asked anew after the late answer.
        running.remove("b"); reader.read()
        check(shown[1] == .notRunning, "one that quits: \(shown)")
        running.insert("b"); reader.read()
        check(shown[1] == .unknown && count("b") == 1, "one that opens again before the answer: \(shown)")
        lock.lock(); answers["b"] = -1743; lock.unlock()
        release.signal(); spin { count("b") == 2 }
        check(count("b") == 2 && shown[1] == .unknown, "the late answer is shown for the new one: \(shown)")
        release.signal(); spin { shown[1] == .notAllowed }
        check(shown[1] == .notAllowed, "the new answer: \(shown)")
        // C opens; it quits before its answer comes.
        lock.lock(); answers["c"] = 0; lock.unlock()
        running.insert("c"); reader.read(); running.remove("c"); spin { count("c") == 1 }; spin(0.2)
        check(shown[2] == .notRunning, "an application that quit before its answer: \(shown)")
        if failures.isEmpty { print("PASS: permission lamps") } else {
            for failure in failures { FileHandle.standardError.write("FAIL: \(failure)\n".data(using: .utf8)!) }
            exit(1)
        }
    }
}
