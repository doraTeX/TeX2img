import Foundation

@main
struct PermissionStatusRegression {
    static func main() {
        var failures: [String] = []
        func check(_ ok: Bool, _ message: String) { if !ok { failures.append(message) } }
        let se = PrivacyPermission.systemEventsBundleID, ai = PrivacyPermission.illustratorBundleID
        check(PrivacyPermission.automationTargets(pasteDestination: nil, placesInIllustrator: false).isEmpty, "nothing on controls something")
        check(PrivacyPermission.automationTargets(pasteDestination: 1, placesInIllustrator: false) == ["com.microsoft.Word", se], "Word")
        check(PrivacyPermission.automationTargets(pasteDestination: 2, placesInIllustrator: true) == ["com.microsoft.Powerpoint", se, ai], "PowerPoint and Illustrator")
        check(PrivacyPermission.automationTargets(pasteDestination: 5, placesInIllustrator: false) == ["com.apple.iWork.Keynote", se], "Keynote")
        check(PrivacyPermission.automationTargets(pasteDestination: nil, placesInIllustrator: true) == [ai], "Illustrator")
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
