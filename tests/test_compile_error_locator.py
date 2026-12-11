#!/usr/bin/env python3
"""Checks Go to Error (issue #81): CompileErrorLocator reads the errors of the output, keeps those in the input, and
finds their places in the preamble and the body (tests/CompileErrorLocatorRegression.swift). Then, if uplatex is
found, compiles a document with errors in the preamble, the body, at \\end{document} and in a style file it loads,
and reads its real output. Converter must still compose the file as CompileErrorLocator.composedSource does.
No window is shown; TeX runs in a temporary folder with HOME and TMPDIR there.
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def find_uplatex():
    for folder in ("/usr/local/tetex/bin", "/Library/TeX/texbin"):
        path = os.path.join(folder, "uplatex")
        if os.access(path, os.X_OK):
            return path
    return shutil.which("uplatex")


def main():
    failures = []
    with open(os.path.join(ROOT, "Sources/Converter/Converter.swift"), encoding="utf-8") as f:
        converter = f.read()
    if 'String(format: "%@\\n\\\\begin{document}\\n%@\\n\\\\end{document}", preambleStr, texBodyStr)' not in converter:
        failures.append("Converter.compileAndConvert(withBody:) no longer composes the file as CompileErrorLocator does")
    with open(os.path.join(ROOT, "Sources/Controllers/ControllerG.swift"), encoding="utf-8") as f:
        controller = f.read()
    if "CompileErrorLocator.composedSource(" not in controller or "@IBAction func goToError(" not in controller:
        failures.append("ControllerG has no Go to Error that uses CompileErrorLocator")

    work = tempfile.mkdtemp(prefix="tex2img-error-locator-")
    try:
        main_file = os.path.join(work, "main.swift")
        shutil.copy(os.path.join(ROOT, "tests/CompileErrorLocatorRegression.swift"), main_file)
        constants = os.path.join(work, "constants.swift")
        with open(os.path.join(ROOT, "Sources/Core/GlobalConstants.swift")) as source, open(constants, "w") as target:
            for line in source:
                if re.match(r'let PTEX_ENCODING_\w+ = "[^"]*"', line):
                    target.write(line)
        binary = os.path.join(work, "locator")
        subprocess.run(["xcrun", "swiftc", "-module-name", "ErrorLocator",
                        os.path.join(ROOT, "Sources/Utility/CompileErrorLocator.swift"),
                        os.path.join(ROOT, "Sources/Utility/ConsoleOutputDecoder.swift"),
                        constants, main_file, "-o", binary], check=True)
        if subprocess.run([binary]).returncode != 0:
            failures.append("CompileErrorLocatorRegression")

        uplatex = find_uplatex()
        if uplatex is None:
            print("SKIP: uplatex not found; the real output is not checked")
        else:
            failures += check_real_output(binary, uplatex, work)
    finally:
        shutil.rmtree(work, ignore_errors=True)

    if failures:
        print("\n".join("FAIL: " + f for f in failures), file=sys.stderr)
        return 1
    print("PASS: Go to Error")
    return 0


def check_real_output(binary, uplatex, work):
    tex = os.path.join(work, "tex")
    home = os.path.join(work, "home")
    os.makedirs(tex)
    os.makedirs(home)
    # Line 5 of the style file has an error, as has line 5 of the compiled file (body line 1).
    with open(os.path.join(tex, "bad.sty"), "w") as f:
        f.write("\\ProvidesPackage{bad}\n%\n%\n\\def\\x{}\n\\PackageError{bad}{Bad option}{}\n")
    preamble = "\\documentclass{article}\n\\usepackage{bad}\n\\newcommand{\\foo}{}\\undefinedA"
    body = "Hello \\undefinedB world\r\n\\begin{itemize}\\item a\n¥undefinedC x\n日本語\\undefinedD"
    composed = "%s\n\\begin{document}\n%s\n\\end{document}" % (preamble, body)
    with open(os.path.join(tex, "temp123-ABC.tex"), "w", encoding="utf-8") as f:
        f.write(composed.replace("¥", "\\"))
    for name, text in (("preamble", preamble), ("body", body)):
        with open(os.path.join(work, name), "w", encoding="utf-8", newline="") as f:
            f.write(text)
    env = dict(os.environ, HOME=home, TMPDIR=home)
    run = subprocess.run([uplatex, "-interaction=nonstopmode", "temp123-ABC.tex"], cwd=tex, env=env,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, timeout=120)
    with open(os.path.join(work, "output"), "wb") as f:
        f.write(run.stdout)
    result = subprocess.run([binary, os.path.join(work, "preamble"), os.path.join(work, "body"),
                             os.path.join(work, "output")], stdout=subprocess.PIPE, text=True, check=True)
    got = result.stdout.splitlines()
    expected = [
        "preamble:3\t\\newcommand{\\foo}{}\\undefinedA",
        "body:1\tHello \\undefinedB",
        "body:3\t¥undefinedC",
        "body:4\t日本語\\undefinedD",
        "body:end\t",
    ]
    if got != expected:
        return ["real output: expected %r, got %r\n%s" % (expected, got, run.stdout.decode("utf-8", "replace"))]
    print("PASS: real uplatex output")
    return []


if __name__ == "__main__":
    sys.exit(main())
