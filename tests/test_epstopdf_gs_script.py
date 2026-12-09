#!/usr/bin/env python3
"""epstopdf (which makes the PDF that previews an output EPS) runs the Ghostscript chosen in the settings, even when it
is a shell script that runs uname and dirname: the PATH it is given keeps the system
commands, and a "gs" elsewhere on the PATH is not used. Through the real Converter, as test_eps_preview.py. Needs gs on
PATH.

The converter takes the temporary folder from FileManager.temporaryDirectory, which ignores TMPDIR. The test compiles
Converter.swift with that one expression replaced by a folder of the test's own; nothing else is changed, and no
file is written outside the test's folder.
"""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from pypdf import PdfReader, PdfWriter

ROOT = Path(__file__).resolve().parents[1]
SYSTEM_TMP_EXPRESSION = 'fileManager.tex2imgTemporaryDirectory.path'


def cli_sources(work):
    """The sources of the command-line tool except its main file; Converter.swift with the temporary folder injected."""
    project = (ROOT / 'TeX2img.xcodeproj/project.pbxproj').read_text()
    target = re.search(r'/\* tex2img \*/ = \{\s*isa = PBXNativeTarget;.*?buildPhases = \((.*?)\);', project, re.S).group(1)
    phase = re.search(r'(\w+) /\* Sources \*/', target).group(1)
    files = re.findall(r'/\* (\S+) in Sources \*/', re.search(phase + r' /\* Sources \*/ = \{.*?files = \((.*?)\);', project, re.S).group(1))
    paths = {p.name: p for p in (ROOT / 'Sources').rglob('*.swift')}
    result = []
    for name in files:
        if name == 'mainc.swift':
            continue
        if name == 'Converter.swift':
            text = paths[name].read_text()
            assert SYSTEM_TMP_EXPRESSION in text
            injected = work / 'Converter.swift'
            injected.write_text(text.replace(SYSTEM_TMP_EXPRESSION, 'ProcessInfo.processInfo.environment["TEX2IMG_TEST_SYSTEM_TMP"]!'))
            result.append(str(injected))
        else:
            result.append(str(paths[name]))
    return result


MAIN = r'''
import AppKit

final class RecordingController: ControllerC {
    var previewed: [String]?
    override func previewFiles(_ files: [String], withApplication app: String) { previewed = files }
    override func showFileGenerationError(_ aPath: String) { print("generation error:", aPath) }
}

@main struct Main {
    static func main() {
        _ = NSApplication.shared
        let arguments = CommandLine.arguments
        let (input, output, gs, epstopdf) = (arguments[1], arguments[2], arguments[3], arguments[4])
        let controller = RecordingController()
        var profile: Profile = [:]
        profile[LatexPathKey] = "/usr/bin/true"
        profile[DviDriverPathKey] = "/usr/bin/true"
        profile[GsPathKey] = gs
        profile[EpstopdfPathKey] = epstopdf
        profile[OutputFileKey] = output
        profile[EncodingKey] = PTEX_ENCODING_NONE
        profile[NumberOfCompilationKey] = 1
        profile[ResolutionKey] = 15
        profile[DPIKey] = 72
        profile[GetOutlineKey] = true
        profile[TransparentKey] = true
        profile[FillColorKey] = NSColor.white.serializedString
        profile[PreviewKey] = true
        profile[DeleteTmpFileKey] = true
        profile[QuietKey] = false
        profile[ControllerKey] = controller
        profile[WorkingDirectoryTypeKey] = Int(WorkingDirectoryFile)
        let converter = Converter(profile: profile)
        let success = withExtendedLifetime(controller) { converter.compileAndConvert(withInputPath: input) }
        print("success:", success)
        print("preview called:", controller.previewed != nil)
        for path in controller.previewed ?? [] { print("previewed:", path) }
    }
}
'''

failures = []
with tempfile.TemporaryDirectory(prefix='tex2img-epstopdf-gs-') as tmp:
    root = Path(tmp).resolve()
    system_tmp = root / 'system-tmp'
    system_tmp.mkdir()
    (root / 'main.swift').write_text(MAIN)
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-module-name', 'EpstopdfGs', *cli_sources(root),
                    str(root / 'main.swift'), '-o', str(root / 'convert')], check=True)
    real_gs = shutil.which('gs')
    if not real_gs:
        sys.exit('gs is needed on PATH')
    writer = PdfWriter()
    writer.add_page(PdfReader(ROOT / 'te st/in put.pdf').pages[1])
    page_pdf = root / 'page.pdf'
    writer.write(page_pdf)

    log = root / 'gs calls.log'
    chosen = root / 'chosen-gs' / 'gs'  # the setting cannot hold a space: arguments follow the path
    chosen.parent.mkdir()
    # A Ghostscript that is a script, as some installations have: it needs uname and dirname from the system.
    chosen.write_text('#!/bin/bash\n'
                      f'arch=$(uname -m) || exit 41\n'
                      f'here=$(dirname "$0") || exit 42\n'
                      f'echo "chosen $arch" >> "{log}"\n'
                      f'exec "{real_gs}" "$@"\n')
    chosen.chmod(0o755)
    decoy_folder = root / 'decoy'
    decoy_folder.mkdir()
    decoy = decoy_folder / 'gs'
    decoy.write_text(f'#!/bin/sh\necho decoy >> "{log}"\nexit 1\n')
    decoy.chmod(0o755)

    output_dir = root / 'out'
    output_dir.mkdir()
    env = dict(os.environ, TEX2IMG_TEST_SYSTEM_TMP=str(system_tmp),
               PATH=f"{decoy_folder}:{ROOT / 'Resources'}:/usr/bin:/bin:/usr/sbin:/sbin")  # the controller looks for epstopdf on the PATH
    result = subprocess.run([str(root / 'convert'), str(page_pdf), str(output_dir / 'fig.eps'), str(chosen),
                             str(ROOT / 'Resources/epstopdf')], capture_output=True, text=True, timeout=300, env=env)
    out = result.stdout + result.stderr
    calls = log.read_text() if log.exists() else ''
    previewed = re.findall(r'^previewed: (.+)$', result.stdout, re.M)
    if 'success: true' not in result.stdout:
        failures.append('the conversion failed\n' + out)
    if 'command not found' in out:
        failures.append('a command was not found while Ghostscript ran\n' + out)
    if 'decoy' in calls:
        failures.append('a "gs" on the PATH was run instead of the chosen one\n' + calls)
    if not previewed or not Path(previewed[0]).is_file() or len(PdfReader(previewed[0]).pages) != 1:
        failures.append(f'epstopdf made no preview PDF: {previewed}\n' + out)
    if calls.count('chosen') < 2:  # once for the EPS, once more through epstopdf
        failures.append('the chosen Ghostscript was not run by epstopdf\n' + calls + out)

if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: epstopdf runs the chosen Ghostscript, a script that needs system commands, and not another gs on the PATH')
