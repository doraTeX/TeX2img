import CoreFoundation
import Foundation

// Runs outside Full_Composition_Exclusion. ICU supplies the property from the OS Unicode data,
// so the set follows new Unicode versions.
private let composableRunRegex = try? NSRegularExpression(pattern: #"\P{Full_Composition_Exclusion}+"#, options: [])

extension NSString {
    /// Apple modified NFC: only runs outside Full_Composition_Exclusion are composed; excluded
    /// characters such as CJK compatibility ideographs stay as they are. Text made only of excluded characters is returned unchanged.
    func normalizedStringWithModifiedNFC() -> String {
        guard let regex = composableRunRegex else { return self as String }
        let result = NSMutableString(string: self)
        let matches = regex.matches(in: self as String, options: [], range: NSRange(location: 0, length: length))
        for match in matches.reversed() {
            result.replaceCharacters(in: match.range, with: self.substring(with: match.range).precomposedStringWithCanonicalMapping)
        }
        return result as String
    }

    func normalizedStringWithModifiedNFD() -> String {
        let sourceStr = self as CFString
        let bufferLength = CFStringGetMaximumSizeOfFileSystemRepresentation(sourceStr)
        let destStr = UnsafeMutablePointer<CChar>.allocate(capacity: bufferLength)
        defer { destStr.deallocate() }

        let success = CFStringGetFileSystemRepresentation(sourceStr, destStr, bufferLength)
        if success {
            return String(cString: destStr)
        }
        return self as String
    }

    func normalizedStringWithNFKC_CF() -> String {
        var error = U_ZERO_ERROR

        guard let normalizer = unorm2_getInstance(UnsafeMutablePointer<CChar>(bitPattern: 0), "nfkc_cf", UNORM2_COMPOSE, &error) else {
            NSLog("unorm2_getInstance failed - %s", u_errorName(error))
            return self as String
        }

        if error.rawValue > 0 {
            NSLog("unorm2_getInstance failed - %s", u_errorName(error))
            return self as String
        }

        // UTF-16 with its length: no NUL ends the text early, and the buffer is as long as ICU says it must be
        // (a guessed 256 times the UTF-8 length overflowed Int32 for long texts).
        let source = Array((self as String).utf16)
        guard !source.isEmpty, source.count <= Int(Int32.max) else { return self as String }
        let length = unorm2_normalize(normalizer, source, Int32(source.count), nil, 0, &error)
        if error == U_BUFFER_OVERFLOW_ERROR {
            error = U_ZERO_ERROR
        } else if error.rawValue > 0 {
            NSLog("unorm2_normalize failed - %s", u_errorName(error))
            return self as String
        }

        var destination = [UChar](repeating: 0, count: Int(length))
        let written = unorm2_normalize(normalizer, source, Int32(source.count), &destination, length, &error)
        if error.rawValue > 0 {
            NSLog("unorm2_normalize failed - %s", u_errorName(error))
            return self as String
        }
        return String(utf16CodeUnits: destination, count: Int(written))
    }
}
