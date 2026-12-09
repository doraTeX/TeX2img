#!/usr/bin/env python3
"""TeX2img works in a folder of its own in the temporary folder, $TMPDIR/<bundle identifier>, not in $TMPDIR itself: the
working directory "tmp", the EPS preview folder, Settings' Open in Finder, the status printed and the command-line tool
(which shares the application's folder). Reads the sources."""
from pathlib import Path
import os
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
failures = []
extension = (ROOT / 'Sources/Extensions/Foundation/FileManager-Extension.swift').read_text()
if 'parent.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.loveinequality.TeX2img", isDirectory: true)' not in extension:
    failures.append('the folder is not $TMPDIR/<bundle identifier>, shared by the command-line tool')
if 'attributes: [.posixPermissions: 0o700]' not in extension or 'try? setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)' not in extension:
    failures.append('the folder is not private to the user')
if 'access(folder.path, W_OK | X_OK) == 0 else { return parent }' not in extension:
    failures.append('a folder where files cannot be made is used')
if 'ProcessInfo.processInfo.environment["TMPDIR"]' not in extension:
    failures.append('$TMPDIR is not followed')
uses = {
    'Sources/Converter/Converter.swift': ['workingDirectory = fileManager.tex2imgTemporaryDirectory.path',
                                          'let previewDirectory = fileManager.tex2imgTemporaryDirectory.path'],
    'Sources/Controllers/ControllerG.swift': ['currentProfile[WorkingDirectoryPathKey] = FileManager.default.tex2imgTemporaryDirectory.path',
                                              'Utility.openFolderInFinder(FileManager.default.tex2imgTemporaryDirectory.path)',
                                              'output += FileManager.default.tex2imgTemporaryDirectory.path'],
    'Sources/CLI/mainc.swift': ['print(FileManager.default.tex2imgTemporaryDirectory.path, terminator: "")'],
}
for path, needles in uses.items():
    text = (ROOT / path).read_text()
    for needle in needles:
        if needle not in text:
            failures.append(f'{path}: {needle}')
    # Only the current directory of the administrator commands may still be $TMPDIR itself.
    for line in text.splitlines():
        if re.search(r'\btemporaryDirectory\b|NSTemporaryDirectory', line) and 'sudoCommand' not in line \
                and 'applicationSupportDirectory ??' not in line:
            failures.append(f'{path}: $TMPDIR itself: {line.strip()}')

# The getter itself, in a temporary folder of the test's own: $TMPDIR is followed, a new folder and one that was there are
# kept to the user, and a file in the way sends the work to $TMPDIR itself.
PROBE = r'''
import Foundation
@main struct Probe {
    static func main() {
        let mode = CommandLine.arguments[1]
        let tmp = ProcessInfo.processInfo.environment["TMPDIR"]!
        let folder = (tmp as NSString).appendingPathComponent("com.loveinequality.TeX2img")
        switch mode {
        case "loose": try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        case "readonly": try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o500])
        case "file": FileManager.default.createFile(atPath: folder, contents: Data())
        default: break
        }
        let url = FileManager.default.tex2imgTemporaryDirectory
        let permissions = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
        print(url.standardizedFileURL.path, String(permissions, radix: 8))
    }
}
'''
with tempfile.TemporaryDirectory(prefix='tex2img-temporary-folder-') as directory:
    work = Path(directory)
    (work / 'Probe.swift').write_text(PROBE)
    # The product's getters, without the rest of the file (it needs the other extensions of the application).
    i = extension.index('    func isDirectory(atPath path: String) -> Bool {')
    j = extension.index('    func isRegularFile(atPath')
    k = extension.index('    /// The temporary folder:')
    l = extension.index('    var applicationSupportDirectory: String? {')
    (work / 'Getters.swift').write_text('import Foundation\nextension FileManager {\n' + extension[i:j] + extension[k:l] + '}\n')
    build = subprocess.run(['xcrun', 'swiftc', '-parse-as-library', str(work / 'Probe.swift'), str(work / 'Getters.swift'),
                            '-o', str(work / 'probe')], capture_output=True, text=True)
    if build.returncode:
        failures.append('the probe does not build: ' + build.stderr[-500:])
    else:
        for mode, expect_folder in [('new', True), ('loose', True), ('readonly', True), ('file', False)]:
            tmp = (work / mode).resolve()
            tmp.mkdir()
            result = subprocess.run([str(work / 'probe'), mode], capture_output=True, text=True,
                                    env={'TMPDIR': str(tmp) + '/', 'PATH': '/usr/bin:/bin'})
            path, _, permissions = result.stdout.strip().rpartition(' ')
            expected = str(tmp / 'com.loveinequality.TeX2img') if expect_folder else str(tmp)
            if os.path.realpath(path) != os.path.realpath(expected):
                failures.append(f'{mode}: works in {path}, not in {expected}')
            elif expect_folder and permissions != '700':
                failures.append(f'{mode}: the folder is {permissions}, not 700')
            if expect_folder and not failures:
                probe_file = Path(expected) / 'probe'
                try:
                    probe_file.write_text('x')
                except OSError as error:
                    failures.append(f'{mode}: no file can be made in the folder: {error}')
if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: TeX2img works in its own folder of $TMPDIR')
