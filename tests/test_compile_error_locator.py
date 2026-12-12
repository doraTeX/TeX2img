#!/usr/bin/env python3
"""Checks Go to Error (issue #81): CompileErrorLocator reads the errors of the output, keeps those in the input, and
finds their places in the preamble and the body (tests/CompileErrorLocatorRegression.swift). Then, if uplatex is
found, compiles a document with errors in the preamble, the body, at \\end{document} and in a style file it loads,
and reads its real output (and that of pdflatex and lualatex). Converter must still compose the file as CompileErrorLocator.composedSource does.
No window is shown; TeX runs in a temporary folder with HOME and TMPDIR there.
"""
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def engine_candidates(name):
    folders = ["/usr/local/tetex/bin", "/Library/TeX/texbin"] + sorted(glob.glob("/Applications/TeXLive/*/bin/*"), reverse=True)
    found = [os.path.join(folder, name) for folder in folders if os.access(os.path.join(folder, name), os.X_OK)]
    if shutil.which(name):
        found.append(shutil.which(name))
    return found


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

        cases = 0
        engines = {}
        for engine, case in (("uplatex", UPLATEX_CASE), ("pdflatex", PDFLATEX_CASE), ("lualatex", PDFLATEX_CASE),
                             ("uplatex", NAMES_CASE), ("pdflatex", NAMES_CASE), ("lualatex", NAMES_CASE),
                             ("uplatex", STRAY_CASE), ("pdflatex", STRAY_CASE), ("lualatex", STRAY_CASE),
                             ("uplatex", PAIR_CASE), ("pdflatex", PAIR_CASE), ("lualatex", PAIR_CASE)):
            if engine not in engines:
                engines[engine] = next((c for i, c in enumerate(engine_candidates(engine))
                                        if compiles(c, os.path.join(work, "%s-probe-%d" % (engine, i)))), None)
            path = engines[engine]
            if path is None:
                print("SKIP: no %s that compiles a plain document; its real output is not checked" % engine)
            else:
                failures += check_real_output(binary, path, work, "%s-%d" % (engine, cases), *case)
                cases += 1
    finally:
        shutil.rmtree(work, ignore_errors=True)

    if failures:
        print("\n".join("FAIL: " + f for f in failures), file=sys.stderr)
        return 1
    print("PASS: Go to Error")
    return 0


# Line 5 of the style file has an error, as has line 5 of the compiled file (body line 1). Line 10 of child.tex has
# an error, and line 10 of the compiled file is a comment with the same text. The preamble ends with a CR, which
# ends one line with the LF after it. A box has parentheses that are not closed, and \show is not an error.
# A runaway argument and a missing character print a parenthesis that is not closed.
UPLATEX_CASE = (
    "\\documentclass{article}\n\\usepackage{bad}\n\\newcommand{\\foo}{}\\undefinedA\r",
    "Hello \\undefinedB world\r\n\\begin{itemize}\\item a\n¥undefinedC x\n日本語\\undefinedD\n\\input{child}\n"
    "% \\childError\n\\hbox to 1pt{(((}\n\\show\\relax\né\\undefinedE",
    {"child.tex": "x\n" * 9 + "\\childError\n"},
    [
        "preamble:3\t\\newcommand{\\foo}{}\\undefinedA",
        "body:1\tHello \\undefinedB",
        "body:3\t¥undefinedC",
        "body:4\t日本語\\undefinedD",
        "body:9\té\\undefinedE",
        "body:end\t",
    ],
)
PDFLATEX_CASE = (
    "\\documentclass{article}\n\\usepackage{bad}\r",
    "é\\undefinedE\n\\input{child}\n% \\childError\n\\hbox to 1pt{(((}\n\\undefinedF\n\\def\\test#1{}\n\\test{(abc\n\n"
    "\\undefinedG\n\\tracinglostchars=2 \\setbox0=\\hbox{\\nullfont (}\\undefinedH",
    {"child.tex": "x\n" * 5 + "\\childError\n"},
    [
        "body:1\té\\undefinedE",
        "body:5\t\\undefinedF",
        "body:8\t",
        "body:9\t\\undefinedG",
        "body:10\ts=2 \\setbox0=\\hbox{\\nullfont (}\\undefinedH",
    ],
)

# Files whose names have a space (written in quotation marks by LuaTeX) or a parenthesis, and long names that
# TeX breaks at the end of a line. A message with parentheses follows the name of a file. Line 4 of "child file.tex"
# has an error, and line 4 of the compiled file is a comment with the same text.
NAMES_CASE = (
    "\\documentclass{article}",
    "\\input{\"child file.tex\"}\n% \\badChild\n\\undefinedA\n\\input{a(b}\n\\undefinedB\n"
    "\\input{\"a " + "b" * 86 + "(c.tex\"}\n\\undefinedC\n\\input{" + "d" * 86 + "(e}\n\\undefinedD\n"
    "\\message{(status}\\input{msg}\n\\undefinedE\n\\input{\"a (b.tex\"}\n\\undefinedF",
    {"child file.tex": "x\n" * 3 + "\\badChild\n", "a(b.tex": "% a comment\n",
     "a " + "b" * 86 + "(c.tex": "% a comment\n", "d" * 86 + "(e.tex": "% a comment\n",
     "msg.tex": "\\message{label)ok}\n", "a (b.tex": "% a comment\n"},
    [
        "body:3\t\\undefinedA",
        "body:5\t\\undefinedB",
        "body:7\t\\undefinedC",
        "body:9\t\\undefinedD",
        "body:11\t\\undefinedE",
        "body:13\t\\undefinedF",
    ],
)

# A file named "child.tex)" beside child.tex, and one named with the first 76 characters of a long name: the ")"
# after child.tex closes it, and the long name, broken by TeX, is looked for whole.
STRAY_CASE = (
    "\\documentclass{article}",
    "\\input{child}\n\\undefinedA\n\\input{" + "a" * 76 + "b(c}\n\\undefinedB",
    {"child.tex": "% a comment\n", "child.tex)": "% not read\n",
     "a" * 76 + "b(c.tex": "% a comment\n", "a" * 76: "% not read\n"},
    [
        "body:2\t\\undefinedA",
        "body:4\t\\undefinedB",
    ],
)

# Lines of 76 bytes or more that TeX did not break, ending with an unclosed "(", before a file opened and closed in
# the next line: the ")" closes the file, not the "(" of the line before.
PAIR_CASE = (
    "\\documentclass{article}",
    "\\immediate\\write16{" + "a" * 75 + "(}\n\\input{child}\n\\undefinedB\n"
    "\\immediate\\write16{" + "あ" * 25 + "(}\n\\input{child}\n\\undefinedC\n"
    "\\hbox to 1pt{" + "a" * 61 + "(}\n\\input{child}\n\\undefinedD",
    {"child.tex": "% a comment\n"},
    [
        "body:3\t\\undefinedB",
        "body:6\t\\undefinedC",
        "body:9\t\\undefinedD",
    ],
)


def compiles(engine, folder):
    os.makedirs(folder)
    with open(os.path.join(folder, "probe.tex"), "w") as f:
        f.write("\\documentclass{article}\n\\begin{document}\nx\n\\end{document}\n")
    env = dict(os.environ, HOME=folder, TMPDIR=folder)
    run = subprocess.run([engine, "-interaction=nonstopmode", "probe.tex"], cwd=folder, env=env,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, timeout=120)
    return run.returncode == 0


def check_real_output(binary, engine, work, name, preamble, body, files, expected):
    tex = os.path.join(work, name, "tex")
    home = os.path.join(work, name, "home")
    os.makedirs(tex)
    os.makedirs(home)
    with open(os.path.join(tex, "bad.sty"), "w") as f:
        f.write("\\ProvidesPackage{bad}\n%\n%\n\\def\\x{}\n\\PackageError{bad}{Bad option}{}\n")
    for file, text in files.items():
        with open(os.path.join(tex, file), "w") as f:
            f.write(text)
    composed = "%s\n\\begin{document}\n%s\n\\end{document}" % (preamble, body)
    with open(os.path.join(tex, "temp123-ABC.tex"), "w", encoding="utf-8", newline="") as f:
        f.write(composed.replace("¥", "\\"))
    for part, text in (("preamble", preamble), ("body", body)):
        with open(os.path.join(work, name, part), "w", encoding="utf-8", newline="") as f:
            f.write(text)
    env = dict(os.environ, HOME=home, TMPDIR=home)
    run = subprocess.run([engine, "-interaction=nonstopmode", os.path.join(tex, "temp123-ABC.tex")], cwd=tex, env=env,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, timeout=120)
    with open(os.path.join(work, name, "output"), "wb") as f:
        f.write(b"$ " + engine.encode() + b"\n" + run.stdout)
    result = subprocess.run([binary, os.path.join(work, name, "preamble"), os.path.join(work, name, "body"),
                             os.path.join(work, name, "output"), tex], stdout=subprocess.PIPE, text=True, check=True)
    got = result.stdout.splitlines()
    if got != expected:
        return ["%s: expected %r, got %r\n%s" % (name, expected, got, run.stdout.decode("utf-8", "replace"))]
    print("PASS: real %s output" % name)
    return []


if __name__ == "__main__":
    sys.exit(main())
