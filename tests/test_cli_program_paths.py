#!/usr/bin/env python3
"""Checks how the command-line tool gives a program found on PATH (UtilityC.getPath, absoluteProgramPath), as
TeXShop 6.01 does: a program found in a relative folder is given by its full path from the folder it was looked for
from, its folder resolved (links and '..' in order) and the name looked for after it; the folder as given when it cannot
be resolved, when the path would be too long (measured as the system takes it), or when the folder resolved has a colon
that the one given has not. Only the line feed that which ends its line with is taken away. Also that the helpers of the
command-line tool are looked for from the folder where it was started. Nothing is shown, no defaults are written. With
--mutations, checks that broken versions fail.
"""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = Path(__file__).resolve().parents[1]
UTILITY = ROOT / 'Sources/Utility/UtilityC.swift'
CONTROLLER = ROOT / 'Sources/Controllers/ControllerC.swift'
OTHERS = ['Sources/Extensions/Foundation/String-Extension.swift', 'Sources/Extensions/Foundation/Pipe-Extension.swift',
          'Sources/NSString/NSString-Extension.swift']

PROBE = r'''import Foundation
var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition { failures += 1; print("FAIL: \(message)") }
}
@main struct Probe {
    static func main() {
        let launch = CommandLine.arguments[1]
        let fm = FileManager.default
        func real(_ path: String) -> String { (path as NSString).resolvingSymlinksInPath }

        // Folders whose names begin with a space and a line feed, beside folders of the same names without them.
        for name in [" abc", "\nabc"] {
            let found = UtilityC.getPath("t2iprobe", atDirectory: launch, path: name + ":/usr/bin:/bin")
            check(found == real(launch) + "/" + name + "/t2iprobe", "a folder beginning with \(name.debugDescription) is kept: \(found ?? "nil")")
        }
        let trailing = UtilityC.getPath("t2iprobe ", atDirectory: launch, path: "abc:/usr/bin:/bin")
        check(trailing == real(launch) + "/abc/t2iprobe ", "a program name ending with a space is kept: \(trailing ?? "nil")")

        // Links and '..' resolved in order; the name looked for kept (the program itself a link to another name).
        for folder in ["real", "link/..", "./link/../"] {
            let found = UtilityC.getPath("t2iprobe", atDirectory: launch, path: folder + ":/usr/bin:/bin")
            check(found == real(launch) + "/real/t2iprobe", "\(folder): the folder resolved and the name kept: \(found ?? "nil")")
            check(found.map { fm.isExecutableFile(atPath: $0) } == true, "\(folder): the path reaches the program")
        }
        check(UtilityC.getPath("/usr/bin/true") == "/usr/bin/true", "a full path is kept")

        // A folder that resolves to a name with a colon is kept as given.
        let colon = UtilityC.getPath("t2iprobe", atDirectory: launch, path: "pick:/usr/bin:/bin")
        check(colon == launch + "/pick/t2iprobe", "a folder resolved to a name with a colon is kept as given: \(colon ?? "nil")")
        check(UtilityC.absoluteProgramPath("missing/../x", from: launch) == launch + "/missing/../x", "a folder that cannot be resolved is kept as given")

        // The length is measured as the system takes it: precomposed パ is longer decomposed.
        let lengths = CommandLine.arguments[2...].map { Int($0)! }
        for (index, length) in lengths.enumerated() {
            let link = "s\(index)"
            let found = UtilityC.absoluteProgramPath(link + "/t2iprobe", from: launch)
            let resolved = (real(launch + "/" + link) as NSString).appendingPathComponent("t2iprobe")
            let system = strlen(fm.fileSystemRepresentation(withPath: resolved))
            check(system == length, "the length of case \(index) is \(length) as the system takes it: \(system)")
            let expected = length < Int(PATH_MAX) ? resolved : launch + "/" + link + "/t2iprobe"
            check(found == expected, "a path of \(length) bytes (\(found.utf8.count) in UTF-8) is given \(length < Int(PATH_MAX) ? "resolved" : "through the short link"): \(found)")
        }
        if failures > 0 { exit(1) }
        print("PASS: program paths")
    }
}
'''


def make(folder, name):
    path = folder / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text('#!/bin/sh\nexit 0\n')
    path.chmod(0o755)
    return path


def run(utility_text):
    work = Path(tempfile.mkdtemp(prefix='tex2img-program-paths-', dir=os.path.expanduser('~/Library/Developer')))
    try:
        source = work / 'UtilityC.swift'
        # getPath takes the PATH of the test through a parameter added here, so that the test's own process keeps its
        # environment; the rest is the source as it is.
        source.write_text(utility_text.replace(
            'static func getPath(_ cmdName: String, atDirectory directory: String? = nil) -> String? {',
            'static func getPath(_ cmdName: String, atDirectory directory: String? = nil, path: String? = nil) -> String? {').replace(
            '        task.environment = processEnvironment()\n',
            '        task.environment = processEnvironment()\n        if let path { task.environment?["PATH"] = path }\n'))
        probe = work / 'Probe.swift'
        probe.write_text(PROBE)
        name = defaults_guard.unique_tool_name('program-paths')
        binary = work / name
        subprocess.run(['xcrun', 'swiftc', '-parse-as-library', str(probe), str(source), *[str(ROOT / f) for f in OTHERS],
                        '-o', str(binary)], check=True, capture_output=True)
        launch = work / 'launch'
        for folder in (' abc', '\nabc', 'abc', 'real'):
            (launch / folder).mkdir(parents=True)
        make(launch, ' abc/t2iprobe')
        make(launch, '\nabc/t2iprobe')
        make(launch, 'abc/t2iprobe')
        make(launch, 'abc/t2iprobe ')
        (launch / 'real' / 'bin').mkdir()
        (launch / 'real' / 't2iprobe').symlink_to('/usr/bin/true')
        (launch / 'link').symlink_to(launch / 'real' / 'bin')
        (launch / 'lift:aux').mkdir()
        make(launch, 'lift:aux/t2iprobe')
        (launch / 'pick').symlink_to(launch / 'lift:aux')
        # Folders whose resolved path with /t2iprobe is 1023, 1024 and 1025 bytes decomposed, with three パ in them.
        real_launch = os.path.realpath(launch)
        lengths = []
        for index, target in enumerate((1023, 1024, 1025)):
            base = Path(real_launch) / f'long{index}' / ('パパパ')
            # Decomposed, パ is 6 bytes (ハ and the combining mark) instead of 3.
            used = len(os.fsencode(str(base))) + 9 + len('/t2iprobe')
            remaining = target - used
            folder = base
            while remaining > 0:
                part = min(remaining - 1, 180)
                if remaining - (part + 1) in range(1, 2):
                    part -= 1
                folder = folder / ('a' * part)
                remaining -= part + 1
            folder.mkdir(parents=True)
            make(folder, 't2iprobe')
            (launch / f's{index}').symlink_to(folder)
            lengths.append(str(target))
        out = subprocess.run([str(binary), str(launch), *lengths], capture_output=True, text=True, timeout=120,
                             env=dict(os.environ, HOME=str(work), CFFIXED_USER_HOME=str(work)))
        return out.returncode or defaults_guard.check_untouched(name), out.stdout + out.stderr
    finally:
        shutil.rmtree(work, ignore_errors=True)


MUTATIONS = [
    ('both ends trimmed', '        if output.last == "\\n" { output.removeLast() }\n',
     '        output = String(output).trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars\n'),
    ('relative kept', '        guard !found.hasPrefix("/") else { return found }\n', '        return found\n'),
    ('the program resolved', 'let resolved = (resolvedFolder as NSString).appendingPathComponent(name)',
     'let resolved = ((resolvedFolder as NSString).appendingPathComponent(name) as NSString).resolvingSymlinksInPath'),
    ('a colon let in', '        if resolvedFolder.utf8.contains(0x3A) && !folder.utf8.contains(0x3A) { return given }\n', ''),
    ('length in UTF-8', 'return strlen(FileManager.default.fileSystemRepresentation(withPath: resolved)) < Int(PATH_MAX) ? resolved : given',
     'return resolved.utf8.count < Int(PATH_MAX) ? resolved : given'),
]


def structure():
    text = CONTROLLER.read_text()
    problems = []
    for helper in ('epstopdfExists', 'mudrawExists', 'pdftopsExists'):
        body = text[text.find(f'func {helper}()'):]
        body = body[:body.find('\n    }\n')]
        if 'pathFromLaunchDirectory(' not in body or 'checkWhich' in body:
            problems.append(f'{helper} does not look from the folder where tex2img was started')
    return problems


def main():
    utility = UTILITY.read_text()
    code, output = run(utility)
    print(output, end='')
    problems = structure()
    for problem in problems:
        print(f'FAIL: {problem}')
    failed = code != 0 or bool(problems)
    if '--mutations' in sys.argv:
        for name, old, new in MUTATIONS:
            if utility.count(old) != 1:
                print(f"FAIL: mutation '{name}' does not apply")
                failed = True
                continue
            bad = run(utility.replace(old, new))[0] != 0
            print(f"{'PASS' if bad else 'FAIL'}: {'detected' if bad else 'missed'} mutation: {name}")
            failed = failed or not bad
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
