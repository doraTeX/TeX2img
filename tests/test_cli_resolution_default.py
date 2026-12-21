#!/usr/bin/env python3
"""Checks the resolution level of the command-line tool: --resolution, else $TEX2IMG_RESOLUTION (an empty value counts
as not set), else 5, the actual size. A value of the variable that is not a number stops the conversion with a message.

Converts a PDF with a box of 100 x 50 bp (made with Ghostscript) to PDF and PNG and reads their sizes. No TeX is run.
Usage: python3 tests/test_cli_resolution_default.py --app path/to/TeX2img.app
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from pypdf import PdfReader

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--app', type=Path, required=True)
args = parser.parse_args()
cli = str(args.app.resolve() / 'Contents/SharedSupport/bin/tex2img')
failures = []


def check(condition, message, result=None):
    if not condition:
        failures.append(message + ('' if result is None else '\n' + result.stdout + result.stderr))


with tempfile.TemporaryDirectory(prefix='tex2img-cli-resolution-') as tmp:
    root = Path(tmp)
    environment = {k: v for k, v in os.environ.items() if k != 'TEX2IMG_RESOLUTION'}
    environment.update(HOME=str(root), TMPDIR=str(root) + '/')

    def run(*arguments, resolution=None):
        env = dict(environment)
        if resolution is not None:
            env['TEX2IMG_RESOLUTION'] = resolution
        return subprocess.run([cli, '--no-preview', *arguments], capture_output=True, text=True, timeout=300, cwd=root, env=env)

    gs = shutil.which('gs')
    if gs is None:
        print('FAIL: gs is needed on PATH', file=sys.stderr)
        sys.exit(1)
    (root / 'box.ps').write_text('%!PS\n<< /PageSize [200 200] >> setpagedevice\n10 10 moveto 100 0 rlineto 0 50 rlineto -100 0 rlineto closepath fill\nshowpage\n')
    subprocess.run([gs, '-q', '-dBATCH', '-dNOPAUSE', '-sDEVICE=pdfwrite', '-o', str(root / 'box.pdf'), str(root / 'box.ps')], check=True)

    def pdf_size(name):
        box = PdfReader(root / name).pages[0].mediabox
        return round(float(box.width)), round(float(box.height))

    def png_width(name):
        out = subprocess.run(['/usr/bin/sips', '-g', 'pixelWidth', str(root / name)], capture_output=True, text=True).stdout
        return int(out.split()[-1]) if 'pixelWidth' in out else None

    # The sizes are compared with those of --resolution 5 (the box Ghostscript finds is a little larger than the box).
    result = run('--resolution', '5', 'box.pdf', 'actual.pdf')
    actual = pdf_size('actual.pdf') if result.returncode == 0 else None
    check(actual is not None and abs(actual[0] - 100) <= 4 and abs(actual[1] - 50) <= 4, f'--resolution 5 is the actual size: {actual}', result)
    run('--resolution', '5', 'box.pdf', 'actual.png')
    actual_png = png_width('actual.png')

    def scaled(size, factor):
        return actual is not None and size is not None and all(abs(s - a * factor) <= 2 for s, a in zip(size, actual))

    result = run('box.pdf', 'default.pdf')
    check(result.returncode == 0 and scaled(pdf_size('default.pdf'), 1) and 'Resolution level: 5.000000' in result.stdout,
          'the default level is 5, the actual size', result)
    result = run('box.pdf', 'default.png')
    check(result.returncode == 0 and png_width('default.png') == actual_png, 'a PNG at the default level', result)

    result = run('box.pdf', 'env.pdf', resolution='15')
    check(result.returncode == 0 and scaled(pdf_size('env.pdf'), 3) and 'Resolution level: 15.000000' in result.stdout,
          '$TEX2IMG_RESOLUTION=15 makes the image 3 times as large', result)
    result = run('box.pdf', 'env.png', resolution=' 15 ')
    check(result.returncode == 0 and actual_png and abs(png_width('env.png') - 3 * actual_png) <= 3,
          'spaces around the value of the variable are read past', result)

    result = run('--resolution', '10', 'box.pdf', 'option.pdf', resolution='15')
    check(result.returncode == 0 and scaled(pdf_size('option.pdf'), 2), '--resolution wins over $TEX2IMG_RESOLUTION', result)

    result = run('box.pdf', 'empty.pdf', resolution='')
    check(result.returncode == 0 and scaled(pdf_size('empty.pdf'), 1), 'an empty $TEX2IMG_RESOLUTION counts as not set', result)

    for bad in ('fifteen', '0', '-1', 'inf', 'nan', '1e-99'):
        result = run('box.pdf', 'bad.pdf', resolution=bad)
        check(result.returncode != 0 and not (root / 'bad.pdf').exists() and 'Resolution level:' not in result.stdout
              and f'$TEX2IMG_RESOLUTION must be a positive number (the resolution level), not "{bad}"' in result.stderr,
              f'$TEX2IMG_RESOLUTION={bad} stops the conversion with a message, before anything is made', result)
    result = run('--resolution', '10', 'box.pdf', 'override.pdf', resolution='fifteen')
    check(result.returncode == 0 and scaled(pdf_size('override.pdf'), 2), '--resolution makes a bad $TEX2IMG_RESOLUTION unused', result)

    # A level that makes no image is an error, and an output already there is kept (with margins, it was replaced
    # by an empty image and the conversion succeeded). Each case starts from the PNG and writes a new file of its own.
    run('--resolution', '5', 'box.pdf', 'kept.png')
    before = (root / 'kept.png').read_bytes()
    cases = [(['--resolution', v], None, v) for v in ('0', '-1', '1e-45', '0.0001')] + [([], v, v) for v in ('0', '1e-45', '0.0001')]
    for number, (args, env, value) in enumerate(cases):
        for unit in ('px', 'bp'):
            (root / 'kept.png').write_bytes(before)
            result = run(*args, '--margins', '5', '--unit', unit, 'box.pdf', 'kept.png', resolution=env)
            check(result.returncode != 0 and (root / 'kept.png').read_bytes() == before,
                  f'a level of {args or env} with margins in {unit} keeps the PNG that was there', result)
            if value in ('1e-45', '0.0001'):
                check('The image size may be too small.' in result.stderr and 'Try a higher resolution level.' in result.stderr,
                      f'a level of {value} tells that the image is too small', result)
            new = f'new-{number}-{unit}.png'
            result = run(*args, '--margins', '5', '--unit', unit, 'box.pdf', new, resolution=env)
            check(result.returncode != 0 and not (root / new).exists(),
                  f'a level of {args or env} with margins in {unit} makes no new PNG', result)

    # A narrow page is drawn when part of it shows: a page 7 or 3 bp wide at the level 0.625 is 0.875 or 0.375 pt wide,
    # less than a point (they were refused as too small), and antialiasing still draws it. A margin on one side only
    # that leaves the page outside the image is an error, and a PNG already there is kept (it was replaced by a clear
    # image). Each case writes a file of its own.
    def opaque_box(name):
        out = subprocess.run(['swift', '-'], capture_output=True, text=True, input=f"""
import AppKit
let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "{root / name}")))!
var xs = [Int](), ys = [Int]()
for y in 0..<rep.pixelsHigh {{ for x in 0..<rep.pixelsWide {{ if (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {{ xs.append(x); ys.append(y) }} }} }}
print(rep.pixelsWide, rep.pixelsHigh, xs.isEmpty ? 0 : xs.max()! - xs.min()! + 1, ys.isEmpty ? 0 : ys.max()! - ys.min()! + 1)
""").stdout.split()
        return tuple(int(v) for v in out) if len(out) == 4 else None

    for width in (8, 7, 3):
        (root / f'thin{width}.ps').write_text(f'%!PS\n<< /PageSize [{width} 16] >> setpagedevice\n0 0 {width} 16 rectfill\nshowpage\n')
        subprocess.run([gs, '-q', '-dBATCH', '-dNOPAUSE', '-sDEVICE=pdfwrite', '-o', str(root / f'thin{width}.pdf'),
                        str(root / f'thin{width}.ps')], check=True)
        for unit in ('px', 'bp'):
            name = f'thin-{width}-{unit}.png'
            result = run('--quick', '--keep-page-size', '--pagebox', 'media', '--resolution', '0.625', '--margins', '8',
                         '--unit', unit, f'thin{width}.pdf', name)
            box = opaque_box(name) if result.returncode == 0 else None
            check(box is not None and box[2] >= 1 and box[3] >= 1,
                  f'a page {width} bp wide with margins in {unit} is drawn: {box}', result)
    (root / 'wide7.ps').write_text('%!PS\n<< /PageSize [16 7] >> setpagedevice\n0 0 16 7 rectfill\nshowpage\n')
    subprocess.run([gs, '-q', '-dBATCH', '-dNOPAUSE', '-sDEVICE=pdfwrite', '-o', str(root / 'wide7.pdf'), str(root / 'wide7.ps')], check=True)
    # Margins are left, top, right, bottom: the left margin pushes a narrow page, the bottom one a low page, outside.
    for margins, page in (('8 0 0 0', 'thin7.pdf'), ('0 0 0 8', 'wide7.pdf')):
        for unit in ('px', 'bp'):
            (root / 'kept.png').write_bytes(before)
            arguments = ['--quick', '--keep-page-size', '--pagebox', 'media', '--resolution', '0.625', '--margins', margins,
                         '--unit', unit, page]
            result = run(*arguments, 'kept.png')
            check(result.returncode != 0 and (root / 'kept.png').read_bytes() == before
                  and 'The image size may be too small.' in result.stderr,
                  f'margins "{margins}" in {unit} that leave the page outside keep the PNG that was there', result)
            new = f'outside-{margins.replace(" ", "")}-{unit}.png'
            result = run(*arguments, new)
            check(result.returncode != 0 and not (root / new).exists(),
                  f'margins "{margins}" in {unit} that leave the page outside make no new PNG', result)
    # What decides is the drawn image: a black page of 1 x 1 bp at the level 0.2 leaves no pixel (an error, and the PNG
    # already there is kept), a margin of 9 bp on one side leaves part of a column (drawn), and a blank page small
    # enough to leave nothing is written as it is.
    (root / 'tiny.ps').write_text('%!PS\n<< /PageSize [1 1] >> setpagedevice\n0 0 1 1 rectfill\nshowpage\n')
    (root / 'blank.ps').write_text('%!PS\n<< /PageSize [1 1] >> setpagedevice\nshowpage\n')
    for name in ('tiny', 'blank'):
        subprocess.run([gs, '-q', '-dBATCH', '-dNOPAUSE', '-sDEVICE=pdfwrite', '-o', str(root / f'{name}.pdf'), str(root / f'{name}.ps')], check=True)
    page_options = ['--quick', '--keep-page-size', '--pagebox', 'media']
    for quick in (True, False):
        options = page_options if quick else page_options[1:]
        mode = 'quick' if quick else 'not quick'
        (root / 'kept.png').write_bytes(before)
        result = run(*options, '--resolution', '0.2', '--margins', '8', '--unit', 'px', 'tiny.pdf', 'kept.png')
        check(result.returncode != 0 and (root / 'kept.png').read_bytes() == before and 'The image size may be too small.' in result.stderr,
              f'a page that leaves no pixel keeps the PNG that was there ({mode})', result)
        for margins, page in (('9 0 0 0', 'thin7.pdf'), ('0 0 0 9', 'wide7.pdf')):
            name = f'part-{margins.replace(" ", "")}-{mode.replace(" ", "")}.png'
            result = run(*options, '--resolution', '0.625', '--margins', margins, '--unit', 'bp', page, name)
            box = opaque_box(name) if result.returncode == 0 else None
            check(box is not None and box[2] >= 1 and box[3] >= 1, f'margins "{margins}" in bp leave part of the page ({mode}): {box}', result)
        name = f'blank-{mode.replace(" ", "")}.png'
        result = run(*options, '--resolution', '0.2', '--margins', '8', '--unit', 'px', 'blank.pdf', name)
        check(result.returncode == 0 and (root / name).exists(), f'a blank page is written as it is ({mode})', result)

    result = run('--resolution', '0', 'box.pdf', 'zero.pdf')
    check(result.returncode != 0 and 'The resolution level must be a positive number' in result.stderr and not (root / 'zero.pdf').exists(),
          '--resolution 0 is an error', result)

    help_text = subprocess.run([cli, '--help'], capture_output=True, text=True, env=environment).stdout
    check('--resolution RESOLUTION    : set the resolution level (default: 5, or $TEX2IMG_RESOLUTION if set)' in help_text
          and 'export TEX2IMG_RESOLUTION=15' in help_text, 'the help tells the default and the variable')

if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: resolution level of the command-line tool')
