#!/usr/bin/env python3
"""TeX2img works in a folder of its own in the temporary folder, $TMPDIR/<bundle identifier>, not in $TMPDIR itself: the
working directory "tmp", the EPS preview folder, Settings' Open in Finder, the status printed and the command-line tool
(which shares the application's folder). Reads the sources."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
failures = []
extension = (ROOT / 'Sources/Extensions/Foundation/FileManager-Extension.swift').read_text()
if 'temporaryDirectory.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.loveinequality.TeX2img", isDirectory: true)' not in extension:
    failures.append('the folder is not $TMPDIR/<bundle identifier>, shared by the command-line tool')
if 'attributes: [.posixPermissions: 0o700]' not in extension:
    failures.append('the folder is not private to the user')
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
if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: TeX2img works in its own folder of $TMPDIR')
