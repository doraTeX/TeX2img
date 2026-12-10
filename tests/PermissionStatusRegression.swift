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
        if failures.isEmpty { print("PASS: permission lamps") } else {
            for failure in failures { FileHandle.standardError.write("FAIL: \(failure)\n".data(using: .utf8)!) }
            exit(1)
        }
    }
}
