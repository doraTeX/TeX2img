import CoreServices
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
        check(PrivacyPermission.alternativesResult([-1743, -1744]) == -1744, "one version refused, the other not asked yet")
        check(PrivacyPermission.alternativesResult([-50, -1743]) == -1743, "refused after an unknown answer")
        check(PrivacyPermission.alternativesResult([-50, -1744]) == -1744, "not asked after an unknown answer")
        check(PrivacyPermission.alternativesResult([0, -50]) == -50, "an unknown answer is not allowed")
        check(PrivacyPermission.automationStatus(0) == .allowed, "allowed")
        check(PrivacyPermission.automationStatus(-1743) == .notAllowed, "refused")
        check(PrivacyPermission.automationStatus(-1744) == .notRequested, "not asked yet")
        check(PrivacyPermission.automationStatus(-600) == .notRunning, "not running")
        check(PrivacyPermission.automationStatus(-50) == .unknown && PrivacyPermission.automationStatus(-1712) == .unknown, "another answer")
        check(PrivacyPermission.automationStatus(PrivacyPermission.alternativesResult([-600, -600])) == .notRunning, "no version runs")

        // One application that does not answer leaves the lamps of the others to their answers; one that is not running is
        // not asked. A and B run; B does not answer until it is released; C does not run; D runs as its second version.
        let lock = NSLock(), release = DispatchSemaphore(value: 0)
        var running: [String: Int32] = ["a": 1, "b": 2, "d2": 4], answers: [String: Int32] = ["a": 0, "b": 0, "d2": -1744], blocked = false
        var asked: [String] = [], shown: [Int: PermissionStatus] = [:]
        func set(_ id: String, _ answer: Int32) { lock.lock(); answers[id] = answer; lock.unlock() }
        func block(_ on: Bool) { lock.lock(); blocked = on; lock.unlock() }
        func count(_ id: String) -> Int { lock.lock(); defer { lock.unlock() }; return asked.filter { $0 == id }.count }
        func spin(_ seconds: TimeInterval = 5, until done: () -> Bool = { false }) {
            let limit = Date(timeIntervalSinceNow: seconds)
            while !done() && Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        }
        // Every process here, by its application.
        let owners: [Int32: String] = [1: "a", 2: "b", 20: "b", 21: "b", 100: "b", 42: "b", 3: "c", 4: "d2",
                                       201: "e", 202: "e", 203: "e", 204: "e", 205: "e"]
        let reader = AutomationStatusReader(applications: [["a"], ["b"], ["c"], ["d1", "d2"]], processes: { running[$0].map { [$0] } ?? [] }, ask: { process in
            let id = owners[process]!
            check(!Thread.isMainThread, "asked on the main thread")
            lock.lock(); asked.append(id); let answer = answers[id] ?? -600, waits = blocked && id == "b"; lock.unlock()
            if waits { release.wait() }
            return answer
        }, patience: 1, show: { index, status in
            check(Thread.isMainThread, "shown off the main thread")
            shown[index] = status
        })
        block(true); reader.read()
        check(shown == [0: .unknown, 1: .unknown, 2: .notRunning, 3: .unknown], "before the answers: \(shown)")
        spin { shown[0] == .allowed && shown[3] == .notRequested }
        check(shown == [0: .allowed, 1: .unknown, 2: .notRunning, 3: .notRequested], "one that does not answer holds the others: \(shown)")
        check(count("c") == 0 && count("d1") == 0, "one that is not running is asked")
        set("a", -1743)
        for _ in 0..<3 { reader.read() }
        spin { shown[0] == .notAllowed }
        check(shown[0] == .notAllowed, "a changed permission is not shown: \(shown)")
        spin(0.2)
        check(count("b") == 1, "one that has not answered is asked again")
        // The answer comes late: it is asked anew, for what changed meanwhile.
        block(false); set("b", 0); release.signal(); spin { shown[1] == .allowed }
        check(shown[1] == .allowed && count("b") == 2, "the late answer: \(shown) \(count("b"))")
        // Allowed before, B does not answer now: its lamp does not go on saying so, and keeps it only for a while.
        block(true); reader.read(); spin(0.2)
        check(shown[1] == .allowed, "the lamp blinks while it is asked: \(shown)")
        spin { shown[1] == .unknown }
        check(shown[1] == .unknown && count("b") == 3, "the last status is left without an answer: \(shown)")
        // B quits and opens anew: the new one is asked without waiting for the old answer, which is not used.
        running["b"] = nil; reader.read()
        check(shown[1] == .notRunning, "one that quits: \(shown)")
        block(false); set("b", -1743); running["b"] = 20; reader.read(); spin { shown[1] == .notAllowed }
        check(shown[1] == .notAllowed && count("b") == 4, "one that opens anew waits for the old answer: \(shown)")
        release.signal(); spin(0.2)
        check(shown[1] == .notAllowed && count("b") == 4, "the old answer is used: \(shown)")
        // Opened anew between two readings.
        block(true); reader.read(); spin { count("b") == 5 }; block(false); set("b", 0); running["b"] = 21; reader.read()
        check(shown[1] == .unknown, "the status of the one that quit: \(shown)")
        spin { shown[1] == .allowed }; release.signal(); spin(0.2)
        check(shown[1] == .allowed && count("b") == 6, "one that opened anew between two readings: \(shown)")
        // C opens; it quits before its answer comes.
        set("c", 0); running["c"] = 3; reader.read(); running["c"] = nil; spin { count("c") == 1 }; spin(0.2)
        check(shown[2] == .notRunning, "an application that quit before its answer: \(shown)")
        // The two versions of an application are asked apart: one that does not answer is not asked again when the other
        // opens and quits, and what the other answers is shown when it is not allowed.
        block(true)
        var versions: [String: Int32] = ["b": 100], pair: PermissionStatus?
        let before = count("b")
        let both = AutomationStatusReader(applications: [["b", "e"]], processes: { versions[$0].map { [$0] } ?? [] }, ask: { process in
            let id = owners[process]!
            lock.lock(); asked.append(id); let answer = answers[id] ?? -600, waits = blocked && id == "b"; lock.unlock()
            if waits { release.wait() }
            return answer
        }, patience: 0.2, show: { pair = $1 })
        set("e", 0); both.read()
        for process in Int32(201)...204 {
            versions["e"] = process; both.read(); spin { count("e") == Int(process) - 200 }; spin(0.05)
            check(pair == .unknown, "allowed for one version, not known for the other: \(String(describing: pair))")
            versions["e"] = nil; both.read()
        }
        check(count("b") == before + 1, "the version that does not answer is asked again: \(count("b") - before)")
        set("e", -1743); versions["e"] = 205; both.read(); spin { pair == .notAllowed }
        check(pair == .notAllowed, "the other version is not allowed: \(String(describing: pair))")
        versions["e"] = nil; set("b", 0); block(false); release.signal(); both.read(); spin { pair == .allowed }
        check(pair == .allowed, "the version that answers at last: \(String(describing: pair))")
        // The list is empty for a moment while B does not answer: not running then, and not asked again when it is back.
        block(true); set("b", 0)
        var listed: [Int32] = [42], one: PermissionStatus?
        let start = count("b")
        let single = AutomationStatusReader(applications: [["b"]], processes: { _ in listed }, ask: { process in
            let id = owners[process]!
            lock.lock(); asked.append(id); let answer = answers[id] ?? -600, waits = blocked; lock.unlock()
            if waits { release.wait() }
            return answer
        }, patience: 0.2, show: { one = $1 })
        single.read(); spin { count("b") == start + 1 }
        for _ in 0..<3 {
            listed = []; single.read(); spin(0.3)
            check(one == .notRunning, "the list is empty: \(String(describing: one))")
            listed = [42]; single.read(); spin(0.05)
            check(one == .unknown, "back in the list, not answered: \(String(describing: one))")
        }
        check(count("b") == start + 1, "asked again after the list was empty: \(count("b") - start)")
        block(false); release.signal(); spin { one == .allowed }
        check(one == .allowed && count("b") == start + 2, "the answer after the list was empty: \(String(describing: one))")
        // Gone from the list and back: its earlier answer is not shown before it answers anew.
        block(true); listed = []; single.read(); listed = [42]; single.read()
        check(one == .unknown, "an earlier answer is shown for one that is back: \(String(describing: one))")
        block(false); release.signal(); spin { one == .allowed }
        // It answers while it is gone from the list: that answer is not shown when it is back.
        block(true); let asks = count("b"); single.read(); spin { count("b") == asks + 1 }
        listed = []; single.read(); block(false); release.signal(); spin(0.1)
        block(true); listed = [42]; single.read()
        check(one == .unknown, "the answer of one that was gone is shown: \(String(describing: one))")
        block(false); release.signal(); spin { one == .allowed }
        // Two processes of one application: one that does not answer holds neither the lamp nor the request of the other.
        block(true)
        var twoAnswers: [Int32: Int32] = [7: 0, 8: -1744], twoAsked: [Int32] = [], two: PermissionStatus?
        let twins = AutomationStatusReader(applications: [["b"]], processes: { _ in [7, 8] }, ask: { process in
            lock.lock(); twoAsked.append(process); let answer = twoAnswers[process]!, waits = blocked && process == 7; lock.unlock()
            if waits { release.wait() }
            return answer
        }, patience: 0.2, show: { two = $1 })
        twins.read(); spin { two == .notRequested }
        check(two == .notRequested && twins.notRequestedProcesses(at: 0) == [8], "one process holds the other: \(String(describing: two))")
        lock.lock(); twoAnswers[8] = 0; lock.unlock(); twins.read(); spin { two == .unknown }
        check(two == .unknown && twins.notRequestedProcesses(at: 0).isEmpty, "allowed for one process, not known for the other: \(String(describing: two))")
        // Asked again while both wait, they do not go on asking.
        block(false); release.signal(); spin { two == .allowed }; spin(0.1)
        lock.lock(); let askedBefore = twoAsked.count; lock.unlock()
        twins.read(); twins.read(); spin(0.3)
        lock.lock(); let askedAfter = twoAsked.count; lock.unlock()
        check(two == .allowed && askedAfter - askedBefore == 4, "asked without end, or not again: \(askedAfter - askedBefore)")
        // Two processes in another order each time they are listed: neither is asked again for that.
        var order: [Int32] = [7, 8], listings = 0
        let shuffled = AutomationStatusReader(applications: [["b"]], processes: { _ in
            listings += 1
            order.reverse()
            return listings < 60 ? order : [7, 8]
        }, ask: { process in lock.lock(); twoAsked.append(process); lock.unlock(); return 0 }, patience: 1, show: { two = $1 })
        lock.lock(); twoAsked = []; lock.unlock(); two = nil
        shuffled.read(); spin { two == .allowed }; spin(0.2)
        lock.lock(); let asksForTwo = twoAsked.count; lock.unlock()
        check(two == .allowed && asksForTwo == 2, "asked again for another order: \(asksForTwo)")
        // One that quit before the button was pressed is not asked about.
        var pressed: [Int32] = [7, 8]
        let quitting = AutomationStatusReader(applications: [["b"]], processes: { _ in pressed }, ask: { _ in -1744 }, patience: 1, show: { two = $1 })
        quitting.read(); spin { quitting.notRequestedProcesses(at: 0) == [7, 8] }
        pressed = [8, 9]
        check(quitting.notRequestedProcesses(at: 0) == [8], "one that quit, or one not read yet, is asked about: \(quitting.notRequestedProcesses(at: 0))")
        // One that opened while another was asked is asked when that one answers.
        pressed = [7]; block(true); two = nil
        let growing = AutomationStatusReader(applications: [["b"]], processes: { _ in pressed }, ask: { process in
            lock.lock(); let waits = blocked; lock.unlock()
            if process == 7 && waits { release.wait() }
            return process == 7 ? 0 : -1743
        }, patience: 1, show: { two = $1 })
        growing.read(); pressed = [7, 8]; block(false); release.signal(); spin { two == .notAllowed }
        check(two == .notAllowed, "one that opened meanwhile is not asked: \(String(describing: two))")
        // The versions of the application pasted into.
        func pastedInto(_ name: String, running: [String] = [], installed: [String] = []) -> [String] {
            PrivacyPermission.bundleIDs(of: name, isRunning: running.contains, isInstalled: installed.contains)
        }
        check(pastedInto("Pages", running: ["com.apple.iWork.Pages"], installed: ["com.apple.Pages", "com.apple.iWork.Pages"]) == ["com.apple.iWork.Pages"], "the version that runs")
        check(pastedInto("Pages", installed: ["com.apple.Pages"]) == ["com.apple.Pages"], "the version installed")
        check(pastedInto("Microsoft Word") == ["com.microsoft.Word"], "an application that is not installed")
        check(pastedInto("Pages") == ["com.apple.Pages", "com.apple.iWork.Pages"], "every version of one that is not installed")
        // Keystrokes go to the version in front.
        func keystrokes(_ name: String, front: String?) -> [String] {
            PrivacyPermission.keystrokeTargets(of: name, frontmost: front, isRunning: { _ in true }, isInstalled: { _ in true })
        }
        check(keystrokes("Pages", front: "com.apple.iWork.Pages") == ["com.apple.iWork.Pages"], "the version in front")
        check(keystrokes("Pages", front: "com.microsoft.Word") == ["com.apple.Pages", "com.apple.iWork.Pages"], "another application in front")
        check(keystrokes("Pages", front: nil) == ["com.apple.Pages", "com.apple.iWork.Pages"], "no application in front")
        // The target that macOS is asked about is the process.
        if var address = PrivacyPermission.address(of: 123_456) {
            var process: Int32 = 0
            check(address.descriptorType == DescType(typeKernelProcessID) && AEGetDescDataSize(&address) == MemoryLayout<Int32>.size
                  && AEGetDescData(&address, &process, MemoryLayout<Int32>.size) == noErr && process == 123_456, "the target is not the process: \(process)")
            AEDisposeDesc(&address)
        } else {
            check(false, "no target for a process")
        }
        if failures.isEmpty { print("PASS: permission lamps") } else {
            for failure in failures { FileHandle.standardError.write("FAIL: \(failure)\n".data(using: .utf8)!) }
            exit(1)
        }
    }
}
