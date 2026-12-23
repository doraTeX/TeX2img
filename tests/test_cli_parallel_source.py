#!/usr/bin/env python3
"""Conversions that run at the same time and write PDF files of the same name in different folders each keep their own
source in the output. (PDFDocument.write(to:) goes through a file named after the output in the temporary folder that
all processes share: the annotation with the source was lost, or was that of another conversion, with exit code 0.)

An output is written once, with its source: in a folder where files can be made but not removed, no other file is left.

The "TeX" is a script that copies a PDF of three pages; nothing is typeset. gs is needed on PATH.
Usage: python3 tests/test_cli_parallel_source.py --app path/to/TeX2img.app
"""
import argparse
import getpass
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from pypdf import PdfReader, PdfWriter

ROOT = Path(__file__).resolve().parents[1]
HEADER = '%%TeX2img Document\n'
PROCESSES, ROUNDS, PAGES = 6, 4, 3

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--app', type=Path, required=True)
args = parser.parse_args()
cli = str(args.app.resolve() / 'Contents/SharedSupport/bin/tex2img')
env = {key: value for key, value in os.environ.items() if not key.startswith('TEX2IMG_')}
failures = []


def sources(path):
    """The sources kept in the annotations of each page."""
    return [[a.get_object()['/Contents'].removeprefix(HEADER) for a in page.get('/Annots', [])
             if str(a.get_object().get('/Contents', '')).startswith(HEADER)] for page in PdfReader(path).pages]


with tempfile.TemporaryDirectory(prefix='tex2img-parallel-source-') as tmp:
    root = Path(tmp)
    writer = PdfWriter()
    for _ in range(PAGES):
        writer.add_page(PdfReader(ROOT / 'te st/in put.pdf').pages[1])
    writer.write(root / 'pages.pdf')
    fake = root / 'fake-latex'
    fake.write_text('#!/bin/sh\nfor a in "$@"; do last="$a"; done\n'
                    'case "$last" in *.tex) cp "$(dirname "$0")/pages.pdf" "${last%.tex}.pdf" ;; esac\n')
    fake.chmod(0o755)

    # Each page to a file of its own, and all pages to one file.
    for merge, names in (('--no-merge-output-files', ['out.pdf', *(f'out-{i}.pdf' for i in range(2, PAGES + 1))]),
                         ('--merge-output-files', ['out.pdf'])):
        for number in range(ROUNDS):
            running = []
            for i in range(PROCESSES):
                folder = root / f'{merge}-{number}-{i}'
                folder.mkdir()
                source = f'% 原稿 {i}\n\\documentclass{{article}}\\begin{{document}}{i}\\end{{document}}\n'
                (folder / 'in.tex').write_text(source)
                process = subprocess.Popen([cli, '--no-preview', '--no-copy-to-clipboard', '--workingdir', 'current',
                                            '--with-text', merge, '--latex', str(fake), 'in.tex', 'out.pdf'],
                                           cwd=folder, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                running.append((folder, source, process))
            for folder, source, process in running:
                output = process.communicate(timeout=120)[0]
                if process.returncode != 0:
                    failures.append(f'{folder.name}: exit {process.returncode}\n{output[-2000:]}')
                    continue
                for name in names:
                    if not (folder / name).is_file():
                        failures.append(f'{folder.name}/{name} was not made\n{output[-2000:]}')
                        continue
                    first, *others = sources(folder / name)
                    if first != [source]:
                        failures.append(f'{folder.name}/{name}: ' + ('the source is missing' if not first else f'another source: {first}'))
                    if any(others):
                        failures.append(f'{folder.name}/{name}: a source on a page after the first')

    # Files made in this folder cannot be removed or replaced.
    for merge, names in (('--no-merge-output-files', ['out-2.pdf', 'out-3.pdf', 'out.pdf']), ('--merge-output-files', ['out.pdf'])):
        folder = root / f'no-delete{merge}'
        output = folder / 'output'
        output.mkdir(parents=True)
        source = '% 原稿\n\\documentclass{article}\\begin{document}\\end{document}\n'
        (folder / 'in.tex').write_text(source)
        subprocess.run(['/bin/chmod', '+a', f'user:{getpass.getuser()} deny delete,file_inherit', str(output)], check=True)
        try:
            result = subprocess.run([cli, '--no-preview', '--no-copy-to-clipboard', '--with-text', merge, '--latex', str(fake),
                                     'in.tex', 'output/out.pdf'], cwd=folder, env=env, capture_output=True, text=True, timeout=120)
            made = sorted(p.name for p in output.iterdir())
            if result.returncode != 0 or made != names or any(sources(output / n)[0] != [source] for n in names):
                failures.append(f'{folder.name}: exit {result.returncode}, {made}\n{(result.stdout + result.stderr)[-2000:]}')
        finally:
            subprocess.run(['/bin/chmod', '-N', *map(str, output.iterdir()), str(output)], check=True)

if failures:
    print('\n'.join(failures))
    sys.exit(f'FAIL: {len(failures)}')
print(f'PASS: {PROCESSES} conversions at the same time keep their own sources, {ROUNDS} times for separate and merged pages')
