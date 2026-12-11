#!/usr/bin/env python3
"""Checks, with the product's Converter, how the directives of a source that the app makes (its preamble and body,
compileAndConvert(withBody:)) are followed (issue #99):

- the folders of the sources that the app opened (ImportedSourceFolders) and the folders that its preamble came from
  (PreambleSourceFolders) are never searched, also through a link;
- a source with a directive for an engine that reads UTF-8 is written in UTF-8, whatever the encoding of Settings, so
  that characters that Shift JIS lacks do not stop the conversion (B2-7).

Compiles the sources of the command-line tool, except its main file, with a main of the test's own, and runs the
converter with the command-line tool's controller. The real pdflatex and gs are needed on PATH; programs that the
test names are links or scripts in its own folder.
"""
from pathlib import Path
import os
import re
import shutil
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
import AppKit

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL:", message); failures += 1 }
}

let root = CommandLine.arguments[1]
let realPdflatex = CommandLine.arguments[2]
let realGs = CommandLine.arguments[3]
let fm = FileManager.default
let controller = ControllerC()

func convert(latex: String, preamble: String, body: String, encoding: String, imported: [String], output: String,
             preambleFolders: [String] = []) -> Bool {
    var profile: Profile = [:]
    profile[LatexPathKey] = latex
    profile[DviDriverPathKey] = "dvipdfmx"
    profile[GsPathKey] = realGs
    profile[EpstopdfPathKey] = "epstopdf"
    profile[OutputFileKey] = output
    profile[PreambleKey] = preamble
    profile[EncodingKey] = encoding
    profile[NumberOfCompilationKey] = 1
    profile[ResolutionKey] = 15
    profile[DPIKey] = 72
    profile[DeleteTmpFileKey] = true
    profile[EmbedSourceKey] = false
    profile[QuietKey] = false
    profile[ControllerKey] = controller
    profile[WorkingDirectoryTypeKey] = Int(WorkingDirectoryTmp)
    profile[ImportedSourceFoldersKey] = imported
    profile[PreambleSourceFoldersKey] = preambleFolders
    let converter = Converter(profile: profile)
    return withExtendedLifetime(controller) { converter.compileAndConvert(withBody: body) }
}

func write(_ path: String, _ text: String) {
    try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    fm.createFile(atPath: path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o755])
}

// The folder of the settings' compiler, whose pdflatex is the real one.
let bin = root + "/bin"
try! fm.createDirectory(atPath: bin, withIntermediateDirectories: true)
try! fm.createSymbolicLink(atPath: bin + "/pdflatex", withDestinationPath: realPdflatex)
write(bin + "/uplatex", "#!/bin/sh\necho uplatex ran > \"\(root)/uplatex-ran\"\nexit 1\n")

// MARK: A folder of an opened source is never searched

let opened = root + "/opened"
let marker = root + "/xelatex-ran"
write(opened + "/xelatex", "#!/bin/sh\necho ran > \"\(marker)\"\nexit 1\n")
try! fm.createSymbolicLink(atPath: bin + "/xelatex", withDestinationPath: opened + "/xelatex")
let preambleXe = "% LaTeX compiler: xelatex\n\\documentclass{article}\n\\pagestyle{empty}"
_ = convert(latex: bin + "/uplatex", preamble: preambleXe, body: "$x$", encoding: "utf8", imported: [opened],
            output: root + "/xe.pdf")
check(!fm.fileExists(atPath: marker), "the xelatex that leads into the folder of an opened source is not run")
// Without the folder, the same link is followed (the test sees that the check is what stops it).
_ = convert(latex: bin + "/uplatex", preamble: preambleXe, body: "$x$", encoding: "utf8", imported: [],
            output: root + "/xe2.pdf")
check(fm.fileExists(atPath: marker), "without the opened folder, the link is followed")
try! fm.removeItem(atPath: marker)
// The folder that the preamble came from, also when it is no longer among the sources opened last.
_ = convert(latex: bin + "/uplatex", preamble: preambleXe, body: "$x$", encoding: "utf8", imported: [],
            output: root + "/xe3.pdf", preambleFolders: [opened])
check(!fm.fileExists(atPath: marker), "the xelatex that leads into the folder that the preamble came from is not run")

// MARK: The source is written in the encoding of the engine that the directive chose

let preamblePdf = "% LaTeX compiler: pdflatex\n\\documentclass{article}\n\\pagestyle{empty}"
let output = root + "/sjis.pdf"
let converted = convert(latex: bin + "/uplatex", preamble: preamblePdf, body: "$x^2$ % \u{1F600} é", encoding: "sjis",
                        imported: [], output: output)
check(converted && fm.fileExists(atPath: output), "pdflatex of a directive compiles a source with characters outside Shift JIS")
check(!fm.fileExists(atPath: root + "/uplatex-ran"), "the compiler of the settings is not run")

print(failures == 0 ? "PASS: directives of the app's source" : "\(failures) failures")
exit(failures == 0 ? 0 : 1)
'''

pdflatex = shutil.which('pdflatex')
gs = shutil.which('gs')
if not pdflatex or not gs or not shutil.which('kpsewhich'):
    print('SKIP: pdflatex, kpsewhich and gs are needed on PATH')
    sys.exit(0)

with tempfile.TemporaryDirectory(prefix='tex2img-directives-converter-') as tmp:
    root = Path(tmp).resolve()
    (root / 'main.swift').write_text(MAIN)
    subprocess.run(['xcrun', 'swiftc', '-module-name', 'DirectivesConverter', *cli_sources(),
                    str(root / 'main.swift'), '-o', str(root / 'test')], check=True)
    fixtures = root / 'fixtures'
    fixtures.mkdir()
    result = subprocess.run([str(root / 'test'), str(fixtures), pdflatex, gs], capture_output=True, text=True,
                            timeout=300, env=dict(os.environ, TMPDIR=str(root)))
    sys.stdout.write(result.stdout)
    sys.stderr.write(result.stderr)
    sys.exit(result.returncode)
