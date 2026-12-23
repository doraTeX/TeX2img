#!/usr/bin/env python3
"""The preamble read from a profile has the source font, also at launch, when its view is still empty.
The function of the app that reads it is compiled as it is and run on text views; no window is shown.
--mutations changes the function and the test must fail."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = Path(__file__).resolve().parents[1]
CONTROLLER = ROOT / "Sources/Controllers/ControllerG.swift"
FONT_LINE = "            setTextViewFont(resolvedSourceFont(), on: textView)\n"

PROBE = '''import AppKit
typealias Profile = [String: Any]
extension Dictionary where Key == String, Value == Any { func stringForKey(_ key: String) -> String? { self[key] as? String } }
final class Host {
    let sourceFont = NSFont.monospacedSystemFont(ofSize: 17, weight: .regular)
    private func resolvedSourceFont() -> NSFont { sourceFont }
    private func setTextViewFont(_ font: NSFont, on textView: NSTextView) { textView.font = font }
    func load(_ view: NSTextView, _ profile: Profile) { loadSetting(for: view, from: profile, key: "preamble") }
@FUNCTION@
}
let host = Host()
var failed = false
let text = "\\\\documentclass{article}\\n% \\u{65E5}\\u{672C}"
for (label, before) in [("an empty view", ""), ("a view with text", "old")] {
    let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    view.isRichText = false
    view.string = before
    view.font = host.sourceFont
    host.load(view, ["preamble": text])
    let font = view.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    if view.string != text { print("FAIL: \\(label): the text is not read"); failed = true }
    if font != host.sourceFont { print("FAIL: \\(label): the font is \\(font?.fontName ?? "none")"); failed = true }
    host.load(view, [:])
    if view.string != text { print("FAIL: \\(label): a profile without the value changed the text"); failed = true }
}
exit(failed ? 1 : 0)
'''


def run(controller):
    start = controller.index("    private func loadSetting(for textView: NSTextView")
    function = controller[start:controller.index("\n    }\n", start) + 7]
    with tempfile.TemporaryDirectory(prefix="tex2img-loaded-font-") as work:
        name = defaults_guard.unique_tool_name("loaded-text-font")
        main, binary, home = Path(work, "main.swift"), Path(work, name), Path(work, "home")
        main.write_text(PROBE.replace("@FUNCTION@", function), encoding="utf-8")
        home.mkdir()
        subprocess.run(["xcrun", "swiftc", str(main), "-o", str(binary)], check=True)
        env = dict(os.environ, CFFIXED_USER_HOME=str(home), HOME=str(home), TMPDIR=work + "/")
        out = subprocess.run([str(binary)], env=env, capture_output=True, text=True)
        return out.returncode or defaults_guard.check_untouched(name), out.stdout + out.stderr


def main():
    controller = CONTROLLER.read_text(encoding="utf-8")
    code, output = run(controller)
    if code:
        print(output, end="")
        return 1
    print("PASS: the preamble read from a profile has the source font")
    if "--mutations" in sys.argv:
        assert controller.count(FONT_LINE) == 1
        code, output = run(controller.replace(FONT_LINE, ""))
        if not code or "FAIL: an empty view: the font is" not in output:
            print("FAIL: the mutation went unnoticed: the font is not set after the text\n" + output)
            return 1
        print("DETECTED the font is not set after the text")
    return 0


if __name__ == "__main__":
    sys.exit(main())
