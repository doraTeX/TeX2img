#!/usr/bin/env python3
"""Checks the Go to Error button of the output window and the move to the first error on a compile error (#81):
tests/GoToErrorControlsRegression.swift runs the product's methods of ControllerG in a stand-in, with no window
on screen. Each mutation of the product's code must make it fail.
"""
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import controller_actions

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONTROLLER = os.path.join(ROOT, "Sources/Controllers/ControllerG.swift")
METHODS = [
    "    private func currentErrorTargets(",
    "    private func resetErrorJump(",
    "    private func updateGoToErrorButton(",
    "    @discardableResult\n    private func jumpToNextError(",
    "    @IBAction func goToError(",
    "    private func addGoToErrorButton(",
    "    func showCompileError(",
]
MUTATIONS = [
    ("no move before the panel", "            self.jumpToNextError()\n            UtilityG.runErrorPanel(message: NSLocalizedString(\"compileErrorMsg\"",
     "            UtilityG.runErrorPanel(message: NSLocalizedString(\"compileErrorMsg\""),
    ("output not read before the move", "            self.flushPendingOutputOnMainThread()\n            self.errorJumpIndex = 0",
     "            self.errorJumpIndex = 0"),
    ("move after the panel", "            self.jumpToNextError()\n            UtilityG.runErrorPanel(message: NSLocalizedString(\"compileErrorMsg\", comment: \"\"))",
     "            UtilityG.runErrorPanel(message: NSLocalizedString(\"compileErrorMsg\", comment: \"\"))\n            self.jumpToNextError()"),
    ("button enabled by any error", "goToErrorButton?.isEnabled = !errors.isEmpty && !currentErrorTargets().isEmpty",
     "goToErrorButton?.isEnabled = !errors.isEmpty"),
    ("auto move goes on from the manual one", "            self.errorJumpIndex = 0\n            self.jumpToNextError()", "            self.jumpToNextError()"),
    ("no abort check on the main thread", "            if self.generationWasAborted() { return }\n            // The first error", "            // The first error"),
    ("new generation keeps the index", "        errorJumpIndex = 0\n        errorJumpInput = input", "        errorJumpInput = input"),
    ("bottom margin wider", "button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)",
     "button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -40)"),
    ("button updated only on a new number of errors", "        guard errors != errorsOfButton else { return }",
     "        guard errors.count != (errorsOfButton?.count ?? -1) else { return }"),
    ("button enabled at the start", "        button.isEnabled = false\n", ""),
    ("button over the output", "            button.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 8),",
     "            button.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 8),"),
    ("output keeps its fixed frame", "        scrollView.translatesAutoresizingMaskIntoConstraints = false\n", ""),
    ("button runs nothing", "target: self, action: #selector(goToError(_:)))", "target: nil, action: nil)"),
    ("next error not kept", "        errorJumpIndex = errorJumpIndex % targets.count + 1\n", ""),
]


def run(source, work, name):
    with open(os.path.join(ROOT, "tests/GoToErrorControlsRegression.swift"), encoding="utf-8") as f:
        fixture = f.read()
    main = os.path.join(work, "main.swift")
    with open(main, "w", encoding="utf-8") as f:
        marker = controller_actions.MARKER
        # The stand-in's top-level code calls them: they are copied without "private".
        methods = "".join(controller_actions.method(source, start) for start in METHODS).replace("    private func ", "    func ")
        f.write(fixture.replace(marker, methods))
    binary = os.path.join(work, name)
    built = subprocess.run(["xcrun", "swiftc", "-module-name", "TeX2img",
                            os.path.join(ROOT, "Sources/Utility/CompileErrorLocator.swift"), main, "-o", binary],
                           capture_output=True, text=True)
    if built.returncode != 0:
        return None, built.stderr[-2000:]
    ran = subprocess.run([binary], capture_output=True, text=True, timeout=120)
    return ran.returncode == 0, (ran.stdout + ran.stderr).strip()


def main():
    failures = []
    with open(CONTROLLER, encoding="utf-8") as f:
        source = f.read()
    # The product calls the update where the output is read and where a generation starts.
    if "        errorOutputReader?.append(str)\n        updateGoToErrorButton()\n" not in source:
        failures.append("the output that comes does not update the Go to Error button")
    if "        resetErrorJump(input: inputMethod == .direct\n" not in source:
        failures.append("a new generation does not reset Go to Error with the direct input")
    if "        addGoToErrorButton()\n" not in source:
        failures.append("the output window gets no Go to Error button")
    for lang, title in (("en", "Go to Error"), ("ja", "エラー箇所へ移動")):
        with open(os.path.join(ROOT, "Resources/%s.lproj/Localizable.strings" % lang), encoding="utf-8") as f:
            if '"Go to Error" = "%s";' % title not in f.read():
                failures.append("the %s title of the button is not the menu's" % lang)

    with tempfile.TemporaryDirectory(prefix="tex2img-go-to-error-") as work:
        ok, output = run(source, work, "product")
        print(output)
        if ok is not True:
            failures.append("the product's code fails")
        for name, old, new in MUTATIONS:
            if source.count(old) != 1:
                failures.append("mutation '%s' no longer applies" % name)
                continue
            ok, output = run(source.replace(old, new), work, "mutant")
            if ok is None:
                failures.append("mutation '%s' does not build: %s" % (name, output[-300:]))
            elif ok:
                failures.append("mutation '%s' was not detected" % name)
            else:
                print("detected: %s" % name)

    if failures:
        print("\n".join("FAIL: " + f for f in failures), file=sys.stderr)
        return 1
    print("PASS: Go to Error button (%d mutations detected)" % len(MUTATIONS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
