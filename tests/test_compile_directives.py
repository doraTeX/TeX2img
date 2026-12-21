#!/usr/bin/env python3
"""Checks, with the product's own code, how the directives at the beginning of a source are read (CompileDirectives),
how the program that a directive names is found (DirectedProgramResolver), and how a command is split into its
program and its arguments (programPath, argumentsString, quotingCommandPathIfNeeded) (issue #99).

Compiles the sources of the command-line tool, except its main file, with a main of the test's own. The programs found
are files the test makes in its own temporary folder; nothing is run but the test itself.
"""
from pathlib import Path
import os
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def cli_sources():
    """The sources of the command-line tool except its main file, as the project lists them."""
    project = (ROOT / 'TeX2img.xcodeproj/project.pbxproj').read_text()
    target = re.search(r'/\* tex2img \*/ = \{\s*isa = PBXNativeTarget;.*?buildPhases = \((.*?)\);', project, re.S).group(1)
    phase = re.search(r'(\w+) /\* Sources \*/', target).group(1)
    files = re.findall(r'/\* (\S+) in Sources \*/', re.search(phase + r' /\* Sources \*/ = \{.*?files = \((.*?)\);', project, re.S).group(1))
    paths = {p.name: p for p in (ROOT / 'Sources').rglob('*.swift')}
    return [str(paths[name]) for name in files if name != 'mainc.swift']


MAIN = r'''
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL:", message); failures += 1 }
}
func parse(_ bytes: [UInt8]) -> CompileDirectives { CompileDirectives.parse(Data(bytes)) }
func parse(_ text: String) -> CompileDirectives { CompileDirectives.parse(Data(text.utf8)) }

// MARK: Reading the directives

var d = parse("% LaTeX compiler: lualatex\n% DVI driver: dvips\n\\documentclass{article}\n")
check(d.compiler == "lualatex" && d.driver == "dvips" && d.ignored.isEmpty, "the two forms of TeX2img's templates: \(d)")
d = parse("%!TEX program = XeLaTeX\n")
check(d.compiler == "xelatex" && !d.shellEscape, "%!TEX without a space, and a name in capitals: \(d)")
d = parse("% !TEX TS-program = uplatex\n")
check(d.compiler == "uplatex", "% !TEX TS-program: \(d)")
d = parse("% ! TEX program = pdflatex\n")
check(d.compiler == nil && d.ignored.isEmpty, "a space between ! and TEX is not a directive: \(d)")
d = parse("% !TEX program = lualatex\n% latex COMPILER :  platex  \n")
check(d.compiler == "platex", "% LaTeX compiler: comes before % !TEX program, whatever their order: \(d)")
d = parse("% LaTeX compiler: platex\n% LaTeX compiler: lualatex\n")
check(d.compiler == "platex", "the first valid line of a kind: \(d)")
d = parse("% LaTeX compiler: foolatex\n% LaTeX compiler: pdflatex\n")
check(d.compiler == "pdflatex" && d.ignored == [CompileDirectives.Ignored(line: "% LaTeX compiler: foolatex", name: "foolatex", kind: .compiler)],
      "a name that is not taken is ignored and told, and the next line is read: \(d)")
d = parse("% LaTeX compiler: lualatex -shell-escape\n% DVI driver: dvipdfmx -vv\n")
check(d.compiler == "lualatex" && d.shellEscape && d.ignoredArguments.isEmpty, "-shell-escape after the name of the compiler: \(d)")
check(d.driver == nil && d.ignored.count == 1 && d.ignored[0].kind == .driver, "a DVI driver with arguments is not taken: \(d)")
d = parse("% LaTeX compiler: uplatex --shell-escape -kanji=sjis -cnf-line=shell_escape=t\n")
check(d.compiler == "uplatex" && d.shellEscape
      && d.ignoredArguments.flatMap(\.arguments) == ["-kanji=sjis", "-cnf-line=shell_escape=t"], "--shell-escape, and the other arguments ignored and told: \(d)")
d = parse("% LaTeX compiler: uplatex -no-shell-escape -shell-escape-commands=ls\n")
check(d.compiler == "uplatex" && !d.shellEscape && d.ignoredArguments.count == 1 && d.ignoredArguments[0].arguments.count == 2,
      "only -shell-escape and --shell-escape turn it on; the arguments ignored are told once for their line: \(d)")
// The source that the app composes, as the converter reads it.
check(CompileDirectives.composedSource(preamble: "P", body: "B") == "P\n\\begin{document}\nB\n\\end{document}", "the composed source")
check(CompileDirectives.parse(preamble: "\u{00A5}% !TEX parameter = -shell-escape\n", body: "x").isEmpty,
      "a line that a yen sign begins is not a directive, also once the yen sign is a backslash")
check(CompileDirectives.parse(preamble: "% LaTeX compiler: uplatex\u{9AD9}\n% !TEX program = lualatex -shell-escape\n", body: "x").shellEscape,
      "a line of the compiler with a character outside ASCII is passed over, and the next line is taken")
d = parse("% !TEX parameter = -shell-escape\n")
check(d.shellEscape && d.compiler == nil && !d.isEmpty, "a parameter line alone: \(d)")
for line in ["%!TEX parameter = --shell-escape", "% !TEX TS-parameter = -shell-escape", "% !tex PARAMETER=-shell-escape"] {
    check(parse(line + "\n").shellEscape, "the forms of the parameter line: \(line)")
}
d = parse("% !TEX parameter = -synctex=1 -shell-escape\n% LaTeX compiler: lualatex\n")
check(d.shellEscape && d.compiler == "lualatex" && d.ignoredArguments.flatMap(\.arguments) == ["-synctex=1"], "a parameter line goes with the compiler line: \(d)")
d = parse("% !TEX parameter = -synctex=1\n")
check(!d.shellEscape && d.ignoredArguments.count == 1, "a parameter line without -shell-escape: \(d)")
d = parse("% !TEX program = lualatex -shell-escape\n% LaTeX compiler: platex\n")
check(d.compiler == "platex" && !d.shellEscape, "-shell-escape on the % !TEX program line that is not taken: \(d)")
d = parse("% !TEX program = lualatex -shell-escape\n")
check(d.compiler == "lualatex" && d.shellEscape, "-shell-escape on the % !TEX program line that is taken: \(d)")
d = parse("% LaTeX compiler: platex\n% LaTeX compiler: lualatex -shell-escape\n")
check(d.compiler == "platex" && !d.shellEscape, "-shell-escape on a second compiler line that is not taken: \(d)")
d = parse("% LaTeX compiler: foolatex -shell-escape\n")
check(d.compiler == nil && !d.shellEscape && d.ignored.count == 1, "-shell-escape after a name that is not taken: \(d)")
d = parse("% DVI driver: xdvipdfmx\n")
check(d.driver == nil && d.ignored.first?.kind == .driver, "a DVI driver that is not taken: \(d)")
d = parse("% 日本語のコメント\n% LaTeX compiler: uplatex\n")
check(d.compiler == "uplatex", "a comment in Japanese is passed over: \(d)")
d = parse("% LaTeX compiler: uplatex 日本語\n")
check(d.compiler == nil && d.ignored.isEmpty, "a line with characters outside ASCII matches no form: \(d)")
d = parse("\u{FEFF}% LaTeX compiler: lualatex\r\n% DVI driver: dvips\r\n")
check(d.compiler == "lualatex" && d.driver == "dvips", "a byte order mark and CRLF: \(d)")
d = parse("% LaTeX compiler: lualatex\r% DVI driver: dvips\r")
check(d.compiler == "lualatex" && d.driver == "dvips", "CR: \(d)")
d = parse("% comment\n\n% LaTeX compiler: lualatex\n")
check(d.isEmpty, "an empty line ends the reading: \(d)")
d = parse("\\documentclass{article}\n% LaTeX compiler: lualatex\n")
check(d.isEmpty, "a line that does not begin with % ends the reading: \(d)")
d = parse(" % LaTeX compiler: lualatex\n")
check(d.isEmpty, "a line must begin with %: \(d)")
d = parse("% LaTeX compiler: lualatex trailing\n")
check(d.compiler == "lualatex" && d.ignoredArguments.flatMap(\.arguments) == ["trailing"], "a word after the name is an argument, ignored and told: \(d)")
d = parse("%% LaTeX compiler: lualatex\n")
check(d.compiler == nil, "%% is not the form: \(d)")
// Shift_JIS: "% 表" is 0x25 0x20 0x95 0x5C; the line matches nothing and the next is read.
d = parse([0x25, 0x20, 0x95, 0x5C, 0x0A] + Array("% LaTeX compiler: platex\n".utf8))
check(d.compiler == "platex", "a line in Shift_JIS is passed over: \(d)")
d = parse([0xFF, 0xFE, 0x25, 0x00])
check(d.isEmpty, "UTF-16 is not read: \(d)")

// MARK: Splitting a command

check("/usr/bin/platex -kanji=utf8".programPath == "/usr/bin/platex", "an unquoted program")
check("/usr/bin/platex -kanji=utf8 -x".argumentsString == "-kanji=utf8 -x", "the arguments of an unquoted program")
check("platex\t-x".programPath == "platex" && "platex\t-x".argumentsString == "-x", "a tab ends the program")
check("\"/opt/My TeX/bin/platex\" -x".programPath == "/opt/My TeX/bin/platex", "a program in double quotes")
check("\"/opt/My TeX/bin/platex\" -x".argumentsString == "-x", "the arguments after a quoted program")
check("'/opt/My TeX/platex'".programPath == "/opt/My TeX/platex" && "'/opt/My TeX/platex'".argumentsString.isEmpty,
      "a program in single quotes")
check("\"/a\\\"b\\$c\\\\d\\x\"".programPath == "/a\"b$c\\d\\x", "backslashes in double quotes, as the shell reads them")
check("'/a\\$b'".programPath == "/a\\$b", "single quotes take everything as it is")
check("\"/opt/My TeX/platex -x".programPath == "", "a quote not closed gives no program")
check("/opt/My TeX/platex".programPath == "/opt/My", "a space without quotes ends the program, as the shell reads it")
for path in ["/opt/My TeX/bin/platex", "/a\"b$c`d\\e", "/日本語/platex", "/usr/bin/platex"] {
    let word = path.quotingCommandPathIfNeeded()
    check(word.programPath == path, "a path written by quotingCommandPathIfNeeded is read back: \(path) -> \(word)")
    check((word + " -vv").argumentsString == "-vv", "the arguments after a quoted path: \(word)")
}
check("/usr/bin/platex".quotingCommandPathIfNeeded() == "/usr/bin/platex", "a plain path stays as it is")
check("/日本語/platex".quotingCommandPathIfNeeded() == "/日本語/platex", "characters outside ASCII need no quotes")

// MARK: Finding the program that a directive names

let root = CommandLine.arguments[1]
let fm = FileManager.default
func makeProgram(_ path: String, executable: Bool = true) {
    try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    fm.createFile(atPath: path, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: executable ? 0o755 : 0o644])
}
let tex = root + "/tex/bin"
let texBin = root + "/texbin"
makeProgram(tex + "/pdflatex")
makeProgram(tex + "/lualatex")
makeProgram(tex + "/dvips", executable: false)
makeProgram(texBin + "/dvips")
makeProgram(texBin + "/xelatex")
let source = root + "/source"
makeProgram(source + "/uplatex")
try! fm.createSymbolicLink(atPath: tex + "/uplatex", withDestinationPath: source + "/uplatex")
let work = root + "/work"
try! fm.createDirectory(atPath: work, withIntermediateDirectories: true)
let excluded = [source, work, root + "/tmp"]
typealias R = DirectedProgramResolver
func resolve(_ name: String, _ setting: String) -> R.Resolution {
    R.resolve(name: name, settingProgram: setting, excludedFolders: excluded, texBin: texBin)
}

check(resolve("lualatex", tex + "/pdflatex") == .found(tex + "/lualatex"), "the folder of the program of the settings: \(resolve("lualatex", tex + "/pdflatex"))")
check(resolve("pdflatex", tex + "/pdflatex") == .found(tex + "/pdflatex"), "the program of the settings, run without its arguments")
check(resolve("PDFLaTeX", tex + "/pdflatex") == .found(tex + "/pdflatex"), "the same name, in any case")
check(resolve("pdflatex", "/elsewhere/pdflatex") == .notFound(reasons: [.notIn(name: "pdflatex", folders: [texBin])]),
      "the same name of a program of the settings that does not exist is looked for as any name")
makeProgram(texBin + "/pdflatex")
check(resolve("pdflatex", "pdflatex") == .found(texBin + "/pdflatex"), "the same name without a folder is looked for as any name")
check(resolve("xelatex", tex + "/pdflatex") == .found(texBin + "/xelatex"), "then /Library/TeX/texbin")
check(resolve("dvips", tex + "/pdflatex") == .found(texBin + "/dvips"), "a file that cannot be run is passed over")
if case .notFound(let reasons) = resolve("uplatex", tex + "/pdflatex") {
    check(reasons.contains { $0.description.contains("leads to") }, "a link into the folder of the source is told: \(reasons)")
} else {
    check(false, "a link into the folder of the source is not run")
}
check(resolve("uplatex", source + "/pdflatex") != .found(source + "/uplatex"), "the folder of the source is never searched")
makeProgram(source + "/pdflatex")
if case .notFound(let reasons) = resolve("uplatex", source + "/pdflatex") {
    check(reasons.contains { $0.description.contains("is in") }, "a folder of the settings inside the folder of the source is told: \(reasons)")
} else {
    check(false, "a folder of the settings inside the folder of the source is not searched")
}
makeProgram(work + "/lualatex")
makeProgram(work + "/pdflatex")
if case .notFound(let reasons) = resolve("lualatex", work + "/pdflatex") {
    check(reasons.first?.description == "\(work) is in \(R.realPath(work)!)", "the working folder is told: \(reasons) \(work) \(R.realPath(work)!)")
} else {
    check(false, "the working folder is never searched")
}
check(resolve("lualatex", "pdflatex") == .notFound(reasons: [.notIn(name: "lualatex", folders: [texBin])]),
      "a program of the settings without its folder gives no folder (PATH is not searched)")
check(resolve("lualatex", "") == .notFound(reasons: [.notIn(name: "lualatex", folders: [texBin])]), "no program in the settings")
check(resolve("lualatex", tex + "/missing") == .notFound(reasons: [.notIn(name: "lualatex", folders: [texBin])]),
      "a program of the settings that does not exist gives no folder")
check(R.Reason.notIn(name: "lualatex", folders: ["/a", texBin]).description == "lualatex is not in /a or \(texBin)",
      "the English of the command-line tool")
check(R.isInside("/a/b", "/a") && R.isInside("/a", "/a") && !R.isInside("/ab", "/a") && R.isInside("/x", "/"), "isInside")

// MARK: The environment that env -0 writes

let environment = Utility.environment(fromNullSeparated: Data("A=1\u{0}PATH=/x:/y\u{0}E=\u{0}V=a=b\u{0}".utf8))
check(environment == ["A": "1", "PATH": "/x:/y", "E": "", "V": "a=b"], "env -0: \(environment)")

print(failures == 0 ? "PASS: compile directives" : "\(failures) failures")
exit(failures == 0 ? 0 : 1)
'''

def check_reason_strings():
    """The app's error panel tells the reasons in the user's language; the command-line tool keeps its English."""
    problems = []
    counts = {'FolderInside': 2, 'NotExecutable': 1, 'LeadsInside': 3, 'NotIn': 2, 'FolderSeparator': 0}
    for language in ('en', 'ja'):
        strings = (ROOT / f'Resources/{language}.lproj/Localizable.strings').read_text()
        for name, count in counts.items():
            found = re.search(rf'^"directiveReason{name}" = "(.*)";$', strings, re.M)
            if not found:
                problems.append(f'{language}: no directiveReason{name}')
            elif len(re.findall(r'%(?:\d\$)?@', found.group(1))) != count:
                problems.append(f'{language}: directiveReason{name} does not take {count} values: {found.group(1)}')
    app = (ROOT / 'Sources/Controllers/ControllerG.swift').read_text()
    tool = (ROOT / 'Sources/Controllers/ControllerC.swift').read_text()
    if 'reasons.map(\\.localizedDescription)' not in app:
        problems.append('the error panel of the app does not tell the reasons in the user\'s language')
    if 'reasons.map(\\.description)' not in tool:
        problems.append('the command-line tool does not tell the reasons in English')
    # A source that turns shell escape on with a directive is always asked about, with a word on it (also when the
    # file is opened without the question).
    if ('let parts = importedParts(contents)' not in app
            or 'CompileDirectives.parse(preamble: parts.preamble ?? preambleTextView.string,\n'
               '                                                      body: parts.body ?? sourceTextView.string).shellEscape' not in app
            or 'placeImportedSource(parts)' not in app
            or 'NSLocalizedString("shellEscapeDirectiveMsg", comment: "")' not in app
            or '(skipConfirm && !shellEscape) || UtilityG.runConfirmPanel(message: message)' not in app):
        problems.append('reading a source that turns shell escape on is not asked about with a word on it')
    for language in ('en', 'ja'):
        strings = (ROOT / f'Resources/{language}.lproj/Localizable.strings').read_text()
        if not re.search(r'^"shellEscapeDirectiveMsg" = ".*-shell-escape.*";$', strings, re.M):
            problems.append(f'{language}: no shellEscapeDirectiveMsg')
    converter = (ROOT / 'Sources/Converter/Converter.swift').read_text()
    if 'String(format: "%@\\n\\\\begin{document}\\n%@\\n\\\\end{document}", preambleStr, texBodyStr)' not in converter:
        problems.append('the converter composes the source otherwise than CompileDirectives.composedSource')
    for problem in problems:
        print('FAIL:', problem)
    return not problems


if not check_reason_strings():
    sys.exit(1)

with tempfile.TemporaryDirectory(prefix='tex2img-compile-directives-') as tmp:
    root = Path(tmp).resolve()
    (root / 'main.swift').write_text(MAIN)
    subprocess.run(['xcrun', 'swiftc', '-module-name', 'Directives', *cli_sources(),
                    str(root / 'main.swift'), '-o', str(root / 'test')], check=True)
    fixtures = root / 'fixtures'
    fixtures.mkdir()
    result = subprocess.run([str(root / 'test'), str(fixtures)], capture_output=True, text=True, timeout=120,
                            env=dict(os.environ, TMPDIR=str(root)))
    sys.stdout.write(result.stdout)
    sys.stderr.write(result.stderr)
    sys.exit(result.returncode)
