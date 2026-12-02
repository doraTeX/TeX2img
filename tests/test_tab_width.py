#!/usr/bin/env python3
"""Runs the real TeXTextView.fixupTabs() on an NSTextView off screen: a tab is "tab width" spaces wide in
proportional fonts too (glyph number 32 was measured, which is not the space in most proportional fonts).
"""
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def extract_method(source, marker):
    text = source.read_text()
    start = text.index(marker)
    end = text.index("{", start) + 1
    depth = 1
    while depth:
        depth += (text[end] == "{") - (text[end] == "}")
        end += 1
    return text[start:end]


method = extract_method(ROOT / 'Sources/Editor/TeXTextView.swift', 'func fixupTabs()')
MAIN = r'''
import AppKit
let TabWidthKey = "TabWidth"
var savedWidth = 4
struct Profile { func integerForKey(_ key: String) -> Int { savedWidth } }
final class FakeController { func currentProfile() -> Profile { Profile() } }
final class Probe: NSTextView {
    let controller = FakeController()
    __METHOD__
}
var failures = 0
for name in ["HiraginoSans-W3", "Helvetica", "Menlo-Regular", "Osaka-Mono"] {
    guard let font = NSFont(name: name, size: 13) else { continue }
    let view = Probe(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
    view.font = font
    view.string = "a\tb"
    view.fixupTabs()
    let expected = 4 * (" " as NSString).size(withAttributes: [.font: font]).width
    let actual = view.defaultParagraphStyle?.defaultTabInterval ?? 0
    if abs(actual - expected) > 0.01 { print("FAIL \(name): tab \(actual), 4 spaces \(expected)"); failures += 1 }
}
// A saved width out of the settings' 1...100 is the nearest one, or 4 when it is not positive.
for (saved, width) in [(1000, 100), (-2, 4)] {
    savedWidth = saved
    let font = NSFont.userFixedPitchFont(ofSize: 13) ?? NSFont.systemFont(ofSize: 13)
    let view = Probe(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
    view.font = font
    view.fixupTabs()
    let expected = CGFloat(width) * (" " as NSString).size(withAttributes: [.font: font]).width
    let actual = view.defaultParagraphStyle?.defaultTabInterval ?? 0
    if abs(actual - expected) > 0.01 { print("FAIL saved width \(saved): tab \(actual), \(width) spaces \(expected)"); failures += 1 }
}
// The theme's text color stays on the text and on what is typed next (TeXShop 6.00 ede1e4ed: a new source lost it there).
do {
    savedWidth = 4
    let view = Probe(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
    view.font = NSFont.userFixedPitchFont(ofSize: 13) ?? NSFont.systemFont(ofSize: 13)
    for text in ["", "a\tb"] {
        view.string = text
        let themeColor = NSColor(srgbRed: 0.8, green: 0.1, blue: 0.2, alpha: 1)
        view.textColor = themeColor
        view.fixupTabs()
        let typed = view.typingAttributes[.foregroundColor] as? NSColor
        let stored = text.isEmpty ? typed : view.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        if typed != themeColor || stored != themeColor || view.typingAttributes[.font] as? NSFont != view.font {
            print("FAIL the theme text color is lost when the tabs are fixed (\(text.isEmpty ? "empty" : "text")): \(String(describing: typed)) \(String(describing: stored))")
            failures += 1
        }
    }
}
if failures > 0 { exit(1) }
print("PASS: a tab is as wide as the tab width in spaces, and the text keeps its color")
'''.replace('__METHOD__', method)

with tempfile.TemporaryDirectory(prefix='tex2img-tab-width-') as tmp:
    work = Path(tmp)
    (work / 'main.swift').write_text(MAIN)
    subprocess.run(['xcrun', 'swiftc', str(ROOT / 'Sources/Extensions/Foundation/String-Extension.swift'),
                    str(ROOT / 'Sources/NSString/NSString-Extension.swift'),
                    str(ROOT / 'Sources/Extensions/Foundation/NSDictionary-Extension.swift'),
                    str(ROOT / 'Sources/Extensions/AppKit/NSColor-Extension.swift'), str(work / 'main.swift'), '-o', str(work / 'tab')], check=True)
    result = subprocess.run([str(work / 'tab')], capture_output=True, text=True, timeout=60)
    print(result.stdout + result.stderr, end='')
    sys.exit(0 if result.returncode == 0 else 1)
