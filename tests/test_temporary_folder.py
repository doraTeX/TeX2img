#!/usr/bin/env python3
"""TeX2img works in a folder of its own in the temporary folder, $TMPDIR/<bundle identifier>, not in $TMPDIR itself: the
working directory "tmp", the EPS preview folder, Settings' Open in Finder, the status printed and the command-line tool
(which shares the application's folder). Reads the sources."""
from pathlib import Path
import os
import stat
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
if 'ProcessInfo.processInfo.environment["TMPDIR"], path.hasPrefix("/")' not in extension:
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
        // "parent": only the temporary folder, so that nothing is made in that of macOS; "foundation": that of macOS.
        let argument = CommandLine.arguments.dropFirst().first
        let url = argument == "parent" ? FileManager.default.userTemporaryDirectory
            : argument == "foundation" ? FileManager.default.temporaryDirectory : FileManager.default.tex2imgTemporaryDirectory
        let permissions = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
        print(url.standardizedFileURL.path, String(permissions, radix: 8))
    }
}
'''
NAME = 'com.loveinequality.TeX2img'
with tempfile.TemporaryDirectory(prefix='tex2img-temporary-folder-') as directory:
    work = Path(directory).resolve()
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
        def prepare(mode, tmp):
            folder = tmp / NAME
            if mode == 'loose':
                folder.mkdir(mode=0o755); os.chmod(folder, 0o755)
            elif mode == 'readonly':
                folder.mkdir(); os.chmod(folder, 0o500)
            elif mode == 'appendonly':
                folder.mkdir(); os.chmod(folder, 0o755); os.chflags(folder, stat.UF_APPEND)
            elif mode == 'file':
                folder.write_text('')
            elif mode == 'link':
                other = tmp.parent / (tmp.name + '-other')
                other.mkdir(); os.chmod(other, 0o755)
                folder.symlink_to(other)
                return other
        # mode, where the work goes: the folder, or the temporary folder itself.
        for mode, expect_folder in [('new', True), ('loose', True), ('readonly', True), ('file', False), ('link', False), ('appendonly', False)]:
            tmp = work / mode
            tmp.mkdir()
            other = prepare(mode, tmp)
            result = subprocess.run([str(work / 'probe')], capture_output=True, text=True,
                                    env={'TMPDIR': str(tmp) + '/', 'PATH': '/usr/bin:/bin'})
            path, _, permissions = result.stdout.strip().rpartition(' ')
            expected = tmp / NAME if expect_folder else tmp
            if os.path.realpath(path) != os.path.realpath(expected) or (mode == 'link' and path.endswith(NAME)):
                failures.append(f'{mode}: works in {path}, not in {expected}')
                continue
            if expect_folder:
                if permissions != '700':
                    failures.append(f'{mode}: the folder is {permissions}, not 700')
                try:
                    (expected / 'probe').write_text('x')
                except OSError as error:
                    failures.append(f'{mode}: no file can be made in the folder: {error}')
            if other is not None and oct(os.stat(other).st_mode & 0o777) != '0o755':
                failures.append(f'{mode}: the folder the link points to was changed')
        # A relative $TMPDIR changes with the current directory: the temporary folder of macOS is used.
        relative = work / 'relative'
        (relative / 'tmp').mkdir(parents=True)
        result = subprocess.run([str(work / 'probe'), 'parent'], capture_output=True, text=True, cwd=relative,
                                env={'TMPDIR': 'tmp', 'PATH': '/usr/bin:/bin'})
        foundation = subprocess.run([str(work / 'probe'), 'foundation'], capture_output=True, text=True, cwd=relative,
                                    env={'TMPDIR': 'tmp', 'PATH': '/usr/bin:/bin'})
        chosen = result.stdout.strip().rpartition(' ')[0]
        if result.returncode or foundation.returncode or not chosen \
                or os.path.realpath(chosen) != os.path.realpath(foundation.stdout.strip().rpartition(' ')[0]):
            failures.append(f'a relative $TMPDIR: {chosen!r} is not the temporary folder of macOS')
        # Flags are taken off, so that the folder can be removed with the test's.
        for mode in ['appendonly']:
            target = work / mode / NAME
            if target.exists():
                os.chflags(target, 0)
if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: TeX2img works in its own folder of $TMPDIR')
