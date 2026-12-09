import Foundation

@main
struct PermissionStatusRegression {
    static func main() {
        var failures: [String] = []
        func check(_ ok: Bool, _ message: String) { if !ok { failures.append(message) } }
        let se = PrivacyPermission.systemEventsBundleID, ai = PrivacyPermission.illustratorBundleID
        check(PrivacyPermission.automationTargets(pasteDestination: nil, placesInIllustrator: false).isEmpty, "nothing on controls something")
        check(PrivacyPermission.automationTargets(pasteDestination: 1, placesInIllustrator: false) == [["com.microsoft.Word"], [se]], "Word")
        check(PrivacyPermission.automationTargets(pasteDestination: 2, placesInIllustrator: true) == [["com.microsoft.Powerpoint"], [se], [ai]], "PowerPoint and Illustrator")
        check(PrivacyPermission.automationTargets(pasteDestination: 5, placesInIllustrator: false) == [["com.apple.Keynote", "com.apple.iWork.Keynote"], [se]], "Keynote of Creator Studio and of iWork")
        check(PrivacyPermission.automationTargets(pasteDestination: 3, placesInIllustrator: false) == [["com.apple.Pages", "com.apple.iWork.Pages"], [se]], "Pages")
        check(PrivacyPermission.automationTargets(pasteDestination: 4, placesInIllustrator: false) == [["com.apple.Numbers", "com.apple.iWork.Numbers"], [se]], "Numbers")
        check(PrivacyPermission.automationTargets(pasteDestination: nil, placesInIllustrator: true) == [[ai]], "Illustrator")
        check(PrivacyPermission.alternativesResult([-600, 0]) == 0, "the version that runs")
        check(PrivacyPermission.alternativesResult([-600, -600]) == -600, "none runs")
        check(PrivacyPermission.alternativesResult([0, -1743]) == -1743, "both run, one refused")
        check(PrivacyPermission.alternativesResult([-1744, -600]) == -1744, "not asked yet")
        check(PrivacyPermission.alternativesResult([-50, -1743]) == -1743, "refused after an unknown answer")
        check(PrivacyPermission.alternativesResult([-50, -1744]) == -1744, "not asked after an unknown answer")
        check(PrivacyPermission.alternativesResult([0, -50]) == -50, "an unknown answer is not allowed")
        check(PrivacyPermission.automationStatus([]) == nil, "no application: a lamp")
        check(PrivacyPermission.automationStatus([0, 0]) == .allowed, "all allowed")
        check(PrivacyPermission.automationStatus([0, -1743]) == .notAllowed, "refused")
        check(PrivacyPermission.automationStatus([-1744, 0]) == .notAllowed, "not asked yet")
        check(PrivacyPermission.automationStatus([-600, 0]) == .unknown, "not running")
        check(PrivacyPermission.automationStatus([-600, -1743]) == .notAllowed, "refused wins over not running")
        if failures.isEmpty { print("PASS: permission lamps") } else {
            for failure in failures { FileHandle.standardError.write("FAIL: \(failure)\n".data(using: .utf8)!) }
            exit(1)
        }
    }
}
