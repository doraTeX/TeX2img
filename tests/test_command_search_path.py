#!/usr/bin/env python3
"""Checks the PATH that the commands of a generation are given (TeXShop 6.01): the shell's PATH, the TeX and
Ghostscript folders of the settings, then /opt/homebrew/bin, /opt/local/bin and the folders of /etc/paths and
/etc/paths.d (the files read in the order of their names, numbers by their value) that are not among them. The two
functions are taken from Sources/Converter/Converter.swift; the paths files are the test's own, in a temporary folder.
A command run by /bin/sh with that PATH finds a program only in a fallback folder. With --mutations, checks that broken
versions fail.
"""
import os
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONVERTER = os.path.join(ROOT, "Sources/Converter/Converter.swift")
STRINGS = os.path.join(ROOT, "Sources/Extensions/Foundation/String-Extension.swift")

HARNESS = r'''
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition { failures += 1; print("FAIL: \(message)") }
}

let work = CommandLine.arguments[1]
let home = work + "/given-home"  // not $HOME, so that ~ is read with the home given
let paths = work + "/paths"
let pathsD = work + "/paths.d"
try! FileManager.default.createDirectory(atPath: pathsD, withIntermediateDirectories: true)
try! "/usr/local/bin\n/usr/bin\n\n  /bin  \nrelative/bin\n/usr/bin\n".write(toFile: paths, atomically: true, encoding: .utf8)
try! "/from/ten\n/opt/Example:bin\n/opt/Example::/opt/end\n/opt/Example:\u{0301}bin\n".write(toFile: pathsD + "/10-ten", atomically: true, encoding: .utf8)
try! "/from/two\n~/mine/bin\n~\n/a/./b/../c\n".write(toFile: pathsD + "/2-two", atomically: true, encoding: .utf8)
try! "/from/zero\n".write(toFile: pathsD + "/02-two", atomically: true, encoding: .utf8)

let folders = Probe.fallbackSearchFolders(pathsFile: paths, pathsDirectory: pathsD, home: home)
let expected = ["/opt/homebrew/bin", "/opt/local/bin", "/usr/local/bin", "/usr/bin", "/bin",
                "/from/zero", "/from/two", home + "/mine/bin", home, "/a/c", "/from/ten"]
check(folders == expected, "the fallback folders, in order, absolute, once each, none with a colon: \(folders)")
check(Probe.fallbackSearchFolders(pathsFile: work + "/none", pathsDirectory: work + "/none.d", home: home)
      == ["/opt/homebrew/bin", "/opt/local/bin"], "without the paths files, Homebrew and MacPorts")

let command = Probe.searchPathCommand(texFolder: "/Library/TeX/texbin", gsFolder: "/usr/local/bin",
                                      shellPath: "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
                                      fallbackFolders: ["/opt/homebrew/bin", "/opt/local/bin", "/usr/bin", "/Library/TeX/texbin", "/Library/Apple/usr/bin"])
check(command == "export PATH=$PATH:\"/Library/TeX/texbin\":\"/usr/local/bin\":\"/opt/homebrew/bin\":\"/opt/local/bin\":\"/Library/Apple/usr/bin\";",
      "the TeX and Ghostscript folders first, then the fallback folders not in the PATH: \(command)")
let colons = Probe.searchPathCommand(texFolder: "/T", gsFolder: "/G", shellPath: "/usr/bin", fallbackFolders: ["/x:y", "", "/ok", "/ok", "/x:\u{0301}y", "/x:\u{3099}y"])
check(colons == "export PATH=$PATH:\"/T\":\"/G\":\"/ok\";", "a fallback folder that is empty or has a colon is left out, and none twice: \(colons)")
let quoted = Probe.searchPathCommand(texFolder: "/T", gsFolder: "/G", shellPath: "", fallbackFolders: ["/a b/$x"])
check(quoted == "export PATH=$PATH:\"/T\":\"/G\":\"/a b/\\$x\";", "folders are quoted for the shell: \(quoted)")

// A program only in a fallback folder is found by a command of the shell.
let bin = work + "/fallback bin"
try! FileManager.default.createDirectory(atPath: bin, withIntermediateDirectories: true)
let tool = bin + "/tex2img-probe-tool"
try! "#!/bin/sh\necho found\n".write(toFile: tool, atomically: true, encoding: .utf8)
try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool)
let line = Probe.searchPathCommand(texFolder: "/nonexistent/tex", gsFolder: "/nonexistent/gs", shellPath: "/usr/bin:/bin",
                                   fallbackFolders: [bin]) + "tex2img-probe-tool"
let task = Process()
task.executableURL = URL(fileURLWithPath: "/bin/sh")
task.arguments = ["-c", line]
task.environment = ["PATH": "/usr/bin:/bin"]
let pipe = Pipe()
task.standardOutput = pipe
task.standardError = pipe
try! task.run()
task.waitUntilExit()
let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
check(task.terminationStatus == 0 && output == "found\n", "the shell finds a program in a fallback folder: \(output)")

exit(failures == 0 ? 0 : 1)
'''


def extract(converter):
    """The two functions, from their comments to the end of searchPathCommand."""
    start = converter.find("    /// The places where package managers and /etc/paths and /etc/paths.d put programs")
    end_marker = '+ ";"\n    }\n'
    end = converter.find(end_marker, converter.find("    static func searchPathCommand("))
    if start < 0 or end < 0:
        raise SystemExit("FAIL: the functions are not found in Converter.swift")
    return converter[start:end + len(end_marker)]


def quoting():
    """quotingWithDoubleQuotations and escapingForShellDoubleQuotes, as String-Extension.swift has them."""
    strings = open(STRINGS).read()
    start = strings.find("    func quotingWithDoubleQuotations() -> String {")
    end = strings.find("        return result\n    }\n", start)
    if start < 0 or end < 0:
        raise SystemExit("FAIL: the quoting functions are not found in String-Extension.swift")
    return "extension String {\n" + strings[start:end + len("        return result\n    }\n")] + "}\n"


def run(converter):
    work = tempfile.mkdtemp(prefix="tex2img-search-path-", dir=os.path.expanduser("~/Library/Developer") if os.path.isdir(os.path.expanduser("~/Library/Developer")) else None)
    try:
        probe = os.path.join(work, "probe.swift")
        with open(probe, "w") as f:
            f.write("import Foundation\n\n" + quoting() + "\nenum Probe {\n" + extract(converter) + "}\n")
        main_file = os.path.join(work, "main.swift")
        with open(main_file, "w") as f:
            f.write(HARNESS)
        name = defaults_guard.unique_tool_name("search-path")
        binary = os.path.join(work, name)
        subprocess.run(["xcrun", "swiftc", "-module-name", "SearchPathTest", probe, main_file, "-o", binary], check=True)
        data = os.path.join(work, "data")
        os.makedirs(data)
        out = subprocess.run([binary, data], capture_output=True, text=True, timeout=120,
                             env=dict(os.environ, HOME=data + "/home", CFFIXED_USER_HOME=data + "/home"))
        return out.returncode or defaults_guard.check_untouched(name), out.stdout + out.stderr
    finally:
        shutil.rmtree(work, ignore_errors=True)


MUTATIONS = [
    ("no fallback folders", 'var folders = ["/opt/homebrew/bin", "/opt/local/bin"]', "var folders: [String] = []"),
    ("names in plain order", "let numeric = first.compare(second, options: .numeric)", "let numeric = first.compare(second, options: .literal)"),
    ("relative folders kept", '                guard folder.hasPrefix("/") else { continue }\n', ""),
    ("~ not expanded", '} else if folder.hasPrefix("~/") {', '} else if false {'),
    ("folders twice", "if !folders.contains(folder) { folders.append(folder) }", "folders.append(folder)"),
    ("fallback before TeX", "        var added = [texFolder, gsFolder]\n", "        var added = fallbackFolders + [texFolder, gsFolder]\n"),
    ("the shell's folders again", " && !given.contains(folder) && ", " && "),
    ("colons kept", '                guard !folder.utf8.contains(0x3A) else { continue }\n', ""),
    ("colons kept in the command", 'where !folder.isEmpty && !folder.utf8.contains(0x3A) &&', "where !folder.isEmpty &&"),
    ("a colon before a combining mark kept", "guard !folder.utf8.contains(0x3A) else", 'guard !folder.contains(":") else'),
    ("a colon before a combining mark kept in the command", "where !folder.isEmpty && !folder.utf8.contains(0x3A) &&", 'where !folder.isEmpty && !folder.contains(":") &&'),
    ("unquoted", "added.map { $0.quotingWithDoubleQuotations() }", "added.map { $0 }"),
]


def main():
    converter = open(CONVERTER).read()
    if "shellPath: controller?.commandSearchPath ?? \"\"" not in converter or "fallbackFolders: shown ? [] : Self.fallbackSearchFolders()" not in converter:
        print("FAIL: the commands are not given the fallback folders")
        return 1
    # The output shows the commands without the fallback folders: each of the three commands run with them is shown
    # as preliminaryCommandsForEnvironmentVariables(shown: true) gives it.
    if converter.count("preliminaryCommandsForEnvironmentVariables() + ") != 3 or converter.count("preliminaryCommandsForEnvironmentVariables(shown: true) + ") != 3 \
            or converter.count("shownAs: shown") != 3:
        print("FAIL: a command run with the fallback folders is shown with them")
        return 1
    for controller in ("Sources/Controllers/ControllerG.swift", "Sources/Controllers/ControllerC.swift"):
        text = open(os.path.join(ROOT, controller)).read()
        if 'arguments: ["-c", command + tail]' not in text or "display: shown + tail" not in text:
            print(f"FAIL: {controller} does not run the command and show the shown one")
            return 1
    code, output = run(converter)
    print(output, end="")
    failed = code != 0
    if not failed:
        print("command search path checks passed")
    if "--mutations" in sys.argv:
        for name, old, new in MUTATIONS:
            if converter.count(old) != 1:
                print(f"FAIL: mutation '{name}' does not apply")
                failed = True
                continue
            bad = run(converter.replace(old, new))[0] != 0
            print(f"{'PASS' if bad else 'FAIL'}: {'detected' if bad else 'missed'} mutation: {name}")
            failed = failed or not bad
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
