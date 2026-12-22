#!/usr/bin/env python3
"""ベクター画像（PDF・EPS・SVG・SVGZ）で解像度レベルを倍率（レベル ÷ 5）として使うことを，
アプリに同梱した CLI で確かめる（#120）。

- レベル 5 は今の経路のまま（拡大しない）。レベル 15 では，切り抜き・余白・背景・アウトライン化を
  原寸で済ませた後に，ページごとに 1 回だけ 3 倍にする：PDF は gs pdfwrite（表示枠を拡大し，回転は
  描画に焼き込む。テキストを保持する PDF は gs を使用せず，内容をフォームとして拡大する），EPS は中身の書き換え，SVG は width・height の数値だけ。
- 合否はファイルの寸法：原寸 120×80 bp・余白なし・レベル 15 なら PDF は 360×240 bp，PNG は
  360×240 ピクセル・72 dpi。
- 回転・原点が 0 でない・非対称な余白・大きさの違うページの結合・透明・文字の抽出・フォーム付き PDF
  （s≠1 ではフォームを保たない）・拡大の後のソースの埋め込み（gs が注釈の改行を CR にしても復元できる）。
- 倍率が有限・正でない，大きすぎる，古い gs は，出力の前にエラー。速度優先のアウトライン化の
  解像度は floor(720s) を 72〜20016 に収める。

pdflatex（TeX Live）と gs が要る。画面にウインドウを出さない。
Usage: python3 tests/test_vector_scale.py --app path/to/TeX2img.app
"""
import argparse
import gzip
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from pypdf import PdfReader, PdfWriter
from pypdf.generic import (ArrayObject, BooleanObject, DecodedStreamObject, DictionaryObject, FloatObject,
                           NameObject, NumberObject, RectangleObject, TextStringObject)
from PIL import Image

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--app', type=Path, required=True)
args = parser.parse_args()
ROOT = Path(__file__).resolve().parents[1]
cli = str(args.app.resolve() / 'Contents/SharedSupport/bin/tex2img')
failures = []
TEXLIVE = '/Applications/TeXLive/2026/bin/universal-darwin'


def check(condition, message, result=None):
    if not condition:
        failures.append(message + ('' if result is None else '\n' + result.stdout[-1500:] + result.stderr[-1500:]))


def close(a, b, tolerance=1.0):
    return a is not None and b is not None and len(a) == len(b) and all(abs(x - y) <= tolerance for x, y in zip(a, b))


def page_with(writer, media, contents, crop=None, rotate=0, resources=None):
    page = writer.add_blank_page(100, 100)
    page.mediabox = RectangleObject(media)
    if crop:
        page.cropbox = RectangleObject(crop)
    if rotate:
        page.rotation = rotate
    stream = DecodedStreamObject()
    stream.set_data(contents.encode())
    page[NameObject('/Contents')] = writer._add_object(stream)
    if resources:
        page[NameObject('/Resources')] = resources
    return page


def resources():
    font = DictionaryObject({NameObject('/Type'): NameObject('/Font'), NameObject('/Subtype'): NameObject('/Type1'),
                             NameObject('/BaseFont'): NameObject('/Helvetica')})
    gs = DictionaryObject({NameObject('/Type'): NameObject('/ExtGState'), NameObject('/ca'): FloatObject(0.5)})
    return DictionaryObject({NameObject('/Font'): DictionaryObject({NameObject('/F1'): font}),
                             NameObject('/ExtGState'): DictionaryObject({NameObject('/GS1'): gs})})


with tempfile.TemporaryDirectory(prefix='tex2img-vector-scale-') as tmp:
    root = Path(tmp)
    env = dict(os.environ, HOME=str(root), TMPDIR=str(root),
               PATH=TEXLIVE + ':/opt/local/bin:/usr/local/bin:' + os.environ.get('PATH', ''))

    def run(*arguments):
        return subprocess.run([cli, '--no-preview', *arguments], capture_output=True, text=True, timeout=300,
                              cwd=root, env=env)

    def gs_bbox(path, crop=False):
        result = subprocess.run(['gs', '-q', '-dNOPAUSE', '-dBATCH', '-sDEVICE=bbox']
                                + (['-dUseCropBox'] if crop else []) + [str(path)],
                                capture_output=True, text=True, cwd=root, env=env)
        match = re.search(r'%%HiResBoundingBox: ([-\d.]+) ([-\d.]+) ([-\d.]+) ([-\d.]+)', result.stderr)
        return [float(v) for v in match.groups()] if match else None

    def pdf_size(path):
        page = PdfReader(path).pages[0]
        return [float(v) for v in page.mediabox]

    def eps_box(path, hires=False):
        data = Path(path).read_bytes()
        name = b'%%HiResBoundingBox:' if hires else b'%%BoundingBox:'
        match = re.search(re.escape(name) + rb' *([-\d.]+) ([-\d.]+) ([-\d.]+) ([-\d.]+)', data)
        return [float(v) for v in match.groups()] if match else None

    def svg_size(path):
        text = gzip.decompress(Path(path).read_bytes()).decode() if str(path).endswith('z') else Path(path).read_text()
        tag = re.search(r'<svg\b[^>]*>', text).group(0)
        values = {name: re.search(rf'\s{name}="([^"]*)"', tag) for name in ('width', 'height', 'viewBox')}
        return {name: match.group(1) if match else None for name, match in values.items()}

    def size_of(path):
        """The width and height of an output file."""
        suffix = Path(path).suffix
        if suffix == '.pdf':
            # The page shown: turned by /Rotate.
            page = PdfReader(path).pages[0]
            box = [float(v) for v in page.cropbox]
            size = [box[2] - box[0], box[3] - box[1]]
            return size[::-1] if page.get('/Rotate', 0) % 180 == 90 else size
        if suffix == '.eps':
            box = eps_box(path)
            return [box[2] - box[0], box[3] - box[1]]
        if suffix in ('.svg', '.svgz'):
            size = svg_size(path)
            return [float(size['width']), float(size['height'])] if size['width'] else None
        with Image.open(path) as image:
            return list(image.size)

    def rendered_size(path):
        """The width and height of what is drawn (Ghostscript's bounding box), for PDF and EPS."""
        box = gs_bbox(path)
        return [box[2] - box[0], box[3] - box[1]] if box else None

    # The fixture of the issue: a rectangle of 120 x 80 bp on a page.
    writer = PdfWriter()
    page_with(writer, [0, 0, 200, 200], '0 0 1 rg 10 10 120 80 re f')
    writer.write(root / 'rect.pdf')

    # The size of each file at level 5 is the box Ghostscript finds (a little larger than the rectangle); at level 15
    # it is 3 times that: the PDF and the PNG image have the same size, the PNG image at 72 dpi.
    base = {}
    for level, factor in (('5', 1), ('15', 3)):
        for name, options in (('rect.pdf', []), ('rect-text.pdf', ['--with-text']), ('rect.eps', []),
                              ('rect-plain.eps', ['--plain-text']), ('rect.svg', []), ('rect-text.svg', ['--with-text']),
                              ('rect.svgz', []), ('rect.png', []), ('rect-opaque.eps', ['--no-transparent']),
                              ('rect-opaque.pdf', ['--no-transparent'])):
            output = root / f'{level}-{name}'
            result = run('--resolution', level, *options, 'rect.pdf', output.name)
            check(result.returncode == 0 and output.exists(), f'level {level}: {name}', result)
            if not output.exists():
                continue
            size = size_of(output)
            if factor == 1:
                base[name] = size
                if output.suffix != '.png':
                    check(close(size, [120, 80], 3), f'level 5: {name} is the rectangle: {size}')
            elif name in base:
                check(close(size, [3 * v for v in base[name]], 1 if name.endswith(('.eps', '.png')) else 0.01),
                      f'level 15: {name} is 3 times {base[name]}: {size}')
            scaled_now = 'Scaling the PDF' in result.stdout
            check(scaled_now == (factor != 1 and name.endswith('.pdf')),
                  f'level {level}: {name} is scaled by Ghostscript only when the level is not 5', result)
            if output.suffix == '.png':
                with Image.open(output) as image:
                    dpi = image.info.get('dpi')
                check(dpi is not None and round(dpi[0]) == 72, f'level {level}: the PNG image is 72 dpi: {dpi}')
                # As large as the PDF, in pixels for its bp, times the scale of the screen (the image is drawn with
                # it, as before).
                pdf = root / f'{level}-rect.pdf'
                if pdf.exists():
                    ratios = [p / b for p, b in zip(size, size_of(pdf))]
                    check(any(close(ratios, [k, k], 0.02) for k in (1, 2)),
                          f'level {level}: the PNG image ({size} pixels) is as large as the PDF ({size_of(pdf)} bp)')
            if output.suffix in ('.pdf', '.eps'):
                drawn = rendered_size(output)
                check(close(drawn, [120 * factor, 80 * factor], 1.5), f'level {level}: {name} draws {drawn}')
            if output.suffix == '.pdf':
                page = PdfReader(output).pages[0]
                check('/Rotate' not in page or page['/Rotate'] == 0, f'level {level}: {name} has no /Rotate')
                check([float(v) for v in page.cropbox] == [float(v) for v in page.mediabox],
                      f'level {level}: {name}: the CropBox is the MediaBox')
            if output.suffix in ('.svg', '.svgz') and 'svg' in [n.split('.')[-1] for n in base]:
                viewbox = svg_size(output)['viewBox']
                check(factor == 1 or viewbox == svg_size(root / f'5-{name}')['viewBox'],
                      f'level {level}: {name} keeps its viewBox: {viewbox}')
            if output.suffix == '.eps':
                text = output.read_bytes()
                check((b'save 3.0 3.0 scale\n' in text and b'restore\n%%EOF' in text) == (factor != 1),
                      f'level {level}: {name} is wrapped only when it is scaled')

    # A page turned by /Rotate, with a MediaBox whose origin is not 0, a CropBox inside it, text, and a transparent
    # rectangle: each level 15 file is the level 5 one, 3 times as large, drawn the same.
    writer = PdfWriter()
    page_with(writer, [-50, -40, 250, 160],
              '1 0 0 rg -20 -10 100 50 re f BT /F1 12 Tf 10 80 Td (ScaleMe) Tj ET /GS1 gs 0 0 1 rg 120 60 80 60 re f',
              crop=[-30, -20, 230, 140], rotate=90, resources=resources())
    writer.write(root / 'turned.pdf')
    variants = (('turned.pdf', ['--with-text']), ('turned-outline.pdf', []), ('turned.eps', []),
                ('turned-plain.eps', ['--plain-text']), ('turned.svg', ['--with-text']), ('turned-outline.svg', []))
    for keep in ([], ['--keep-page-size', '--pagebox', 'crop']):
        for margins in ([], ['--margins', '1 2 3 4']):
            for name, options in variants:
                if keep and 'plain' in name:
                    continue
                label = f'{name} {" ".join(keep + margins)}'
                outputs = {}
                for level in ('5', '15'):
                    output = root / f'{level}-{len(keep)}-{len(margins)}-{name}'
                    result = run('--resolution', level, *keep, *margins, *options, 'turned.pdf', output.name)
                    check(result.returncode == 0 and output.exists(), f'level {level}: {label}', result)
                    outputs[level] = output if output.exists() else None
                if not all(outputs.values()):
                    continue
                small, large = size_of(outputs['5']), size_of(outputs['15'])
                check(small is not None and close(large, [3 * v for v in small], 3 if name.endswith('.eps') else 0.01),
                      f'{label}: 3 times as large: {small} -> {large}')
                if keep and name.endswith('.pdf'):
                    # The CropBox turned (160 x 260), with the margins (left 1 + right 3, top 2 + bottom 4).
                    extra = [4, 6] if margins else [0, 0]
                    check(close(small, [160 + extra[0], 260 + extra[1]], 0.01),
                          f'{label}: the page size is kept: {small} -> {large}')
                if not margins and not keep and name.endswith('.pdf'):
                    check(not close(small, [160, 260], 0.01), f'{label}: cropped to what is drawn: {small}')
                if name.endswith(('.pdf', '.eps')):
                    drawn_small, drawn_large = gs_bbox(outputs['5']), gs_bbox(outputs['15'])
                    origin_small = eps_box(outputs['5'])[:2] if name.endswith('.eps') else [0, 0]
                    origin_large = eps_box(outputs['15'])[:2] if name.endswith('.eps') else [0, 0]
                    check(drawn_small is not None and drawn_large is not None and close(
                        [v - origin_large[i % 2] for i, v in enumerate(drawn_large)],
                        [3 * (v - origin_small[i % 2]) for i, v in enumerate(drawn_small)], 4),
                        f'{label}: drawn 3 times as large at the same place: {drawn_small} -> {drawn_large}')
                if name == 'turned.pdf':
                    page = PdfReader(outputs['15']).pages[0]
                    check('ScaleMe' in page.extract_text(), f'{label}: the text is kept: {page.extract_text()!r}')
                    check('/Rotate' not in page or page['/Rotate'] == 0, f'{label}: the rotation is drawn in the page')
                    # The page is drawn as a form.
                    states = page['/Resources']['/XObject']['/Page']['/Resources'].get('/ExtGState', {})
                    check(any(abs(float(state.get_object().get('/ca', 1)) - 0.5) < 0.01 for state in states.values()),
                          f'{label}: the transparency is kept: {states}')

    # Pages of different sizes merged: each page is scaled; the animated SVG is as large as its largest frame.
    writer = PdfWriter()
    page_with(writer, [0, 0, 200, 200], '1 0 0 rg 10 10 100 50 re f')
    page_with(writer, [0, 0, 200, 200], '0 1 0 rg 10 10 60 120 re f')
    writer.write(root / 'two.pdf')
    merged = {}
    for level, factor in (('5', 1), ('15', 3)):
        output = root / f'{level}-two.pdf'
        result = run('--resolution', level, '--merge-output-files', 'two.pdf', output.name)
        sizes = [[float(v) for v in page.mediabox] for page in PdfReader(output).pages] if output.exists() else None
        merged[level] = sizes
        check(sizes is not None and len(sizes) == 2 and (factor == 1 or sizes == [[3 * v for v in box] for box in merged['5']]),
              f'level {level}: merged pages, each 3 times as large: {sizes}', result)
        for name in ('two.svg', 'two.svgz'):
            output = root / f'{level}-{name}'
            result = run('--resolution', level, '--merge-output-files', 'two.pdf', output.name)
            check(result.returncode == 0 and output.exists(), f'level {level}: animated {name}', result)
            if not output.exists():
                continue
            text = gzip.decompress(output.read_bytes()).decode() if name.endswith('z') else output.read_text()
            outer = re.search(r'<svg\b[^>]*>', text[text.index('<svg'):]).group(0)
            frames = re.findall(r'<svg id="[^"]*"[^>]*>', text)
            frame_sizes = [[float(re.search(rf'\s{n}="([^"]*)"', f).group(1)) for n in ('width', 'height')] for f in frames]
            pages = merged.get('5') or [[0, 0, 0, 0], [0, 0, 0, 0]]
            wanted = [[factor * (box[2] - box[0]), factor * (box[3] - box[1])] for box in pages]
            check(frame_sizes == wanted, f'level {level}: {name}: the frames are scaled: {frame_sizes}, {wanted}')
            if factor == 1:
                check('width=' not in outer and 'height=' not in outer, f'level {level}: {name}: no size, as before: {outer}')
            else:
                largest = f' width="{max(w for w, _ in wanted):g}" height="{max(h for _, h in wanted):g}"'
                check(largest in outer, f'level {level}: {name}: the largest frame {largest}: {outer}')

    # A form: kept at level 5 (as before), not kept at other levels (A-u4); the size is scaled.
    writer = PdfWriter()
    page = page_with(writer, [0, 0, 100, 60], '0 0 0 rg 5 5 90 50 re S')
    field = DictionaryObject({NameObject('/FT'): NameObject('/Tx'), NameObject('/T'): TextStringObject('Name'),
                              NameObject('/V'): TextStringObject('Audit'), NameObject('/Type'): NameObject('/Annot'),
                              NameObject('/Subtype'): NameObject('/Widget'),
                              NameObject('/Rect'): ArrayObject([NumberObject(10), NumberObject(20), NumberObject(90),
                                                                NumberObject(40)]),
                              NameObject('/DA'): TextStringObject('/Helv 10 Tf 0 g')})
    field_ref = writer._add_object(field)
    field[NameObject('/P')] = page.indirect_reference
    page[NameObject('/Annots')] = ArrayObject([field_ref])
    writer._root_object[NameObject('/AcroForm')] = DictionaryObject({
        NameObject('/Fields'): ArrayObject([field_ref]), NameObject('/NeedAppearances'): BooleanObject(True)})
    writer.write(root / 'form.pdf')
    for level, factor in (('5', 1), ('15', 3)):
        output = root / f'{level}-form.pdf'
        result = run('--resolution', level, '--with-text', '--keep-page-size', '--pagebox', 'media', 'form.pdf', output.name)
        check(result.returncode == 0 and output.exists(), f'level {level}: a PDF with a form', result)
        if output.exists():
            reader = PdfReader(output)
            check(size_of(output) == [100 * factor, 60 * factor], f'level {level}: the form PDF is scaled: {size_of(output)}')
            if factor == 1:
                check('/AcroForm' in reader.trailer['/Root'], f'level {level}: the form is kept')

    # A page in units of 2 bp (/UserUnit): 100 x 50 units is 200 x 100 bp, scaled to 600 x 300 bp at level 15.
    writer = PdfWriter()
    page = page_with(writer, [0, 0, 100, 50], '0 0 1 rg 10 10 80 30 re f')
    page[NameObject('/UserUnit')] = FloatObject(2)
    writer.pdf_header = b'%PDF-1.7'
    writer.write(root / 'unit.pdf')
    sizes = {}
    for level in ('5', '15'):
        output = root / f'{level}-unit.pdf'
        result = run('--resolution', level, '--with-text', '--keep-page-size', '--pagebox', 'media', 'unit.pdf', output.name)
        check(result.returncode == 0 and output.exists(), f'level {level}: a page with /UserUnit', result)
        if output.exists():
            page = PdfReader(output).pages[0]
            box = [float(v) for v in page.cropbox]
            unit = float(page.get('/UserUnit', 1))
            sizes[level] = [(box[2] - box[0]) * unit, (box[3] - box[1]) * unit]
    check(close(sizes.get('5'), [200, 100], 0.01) and close(sizes.get('15'), [600, 300], 0.01),
          f'a page with /UserUnit 2 is scaled in bp: {sizes}')

    # The source is embedded after scaling, in the PDF (a note) and in the extended attribute.
    source = '\\documentclass{article}\\pagestyle{empty}\\begin{document}Scaled source\n\\end{document}\n'
    (root / 'source.tex').write_text(source)
    for level in ('5', '15'):
        for name in ('source.pdf', 'source.eps', 'source.svg'):
            output = root / f'{level}-{name}'
            result = run('--latex', 'pdflatex', '--num', '1', '--no-guess-compile', '--resolution', level,
                         '--with-text', 'source.tex', output.name)
            check(result.returncode == 0 and output.exists(), f'level {level}: {name} from a source', result)
            attribute = subprocess.run(['xattr', '-p', 'com.loveinequality.TeX2img', str(output)], capture_output=True,
                                       text=True)
            check(attribute.returncode == 0 and 'Scaled source' in attribute.stdout,
                  f'level {level}: {name} has the source in its extended attribute')
            if name.endswith('.pdf') and output.exists():
                notes = [a.get_object().get('/Contents', '') for a in PdfReader(output).pages[0].get('/Annots', [])]
                check(any('Scaled source' in note for note in notes), f'level {level}: the PDF has the source note')

    # A PDF made by TeX2img (with its note) scaled again: Ghostscript, which writes an outlined PDF, writes the line
    # breaks of the note as CR; a PDF with its text keeps them. The source is restored from the PDF alone (without the
    # extended attribute), with LF.
    again = {'again.pdf': ('--no-with-text', b'CR'), 'again-text.pdf': ('--with-text', b'LF')}
    for name, (option, _) in again.items():
        result = run('--resolution', '15', option, '5-source.pdf', name)
        check(result.returncode == 0 and (root / name).exists(), f'a TeX2img PDF scaled again: {name}', result)
    if all((root / name).exists() for name in again):
        for name in again:
            subprocess.run(['xattr', '-c', str(root / name)])
        utility = (ROOT / 'Sources/Utility/Utility.swift').read_text()
        controller = (ROOT / 'Sources/Controllers/ControllerG.swift').read_text()
        start = utility.index('    static func isTeX2imgAnnotation')
        extract = controller.index('    private func extractTeXSourceString')
        harness = r'''import Quartz
private let annotationHeader = "%%TeX2img Document\n"
let AnnotationHeader = annotationHeader
enum UtilityG { static func runErrorPanel(message: String) {} }
extension String { func substring(from i: Int) -> String { String(dropFirst(i)) } }
enum Utility {
''' + utility[start:utility.index('\n    }\n', start) + 7] + '''}
struct Reader {
''' + controller[extract:controller.index('\n    }\n', extract) + 7] + r'''
    func read(_ path: String) -> String? { extractTeXSourceString(fromAnnotationOf: PDFDocument(url: URL(fileURLWithPath: path))) }
}
let raw = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))?.page(at: 0)?.annotations.compactMap(\.contents) ?? []
print(raw.contains { $0.contains("\r") && !$0.contains("\n") } ? "CR" : "LF")
print(Reader().read(CommandLine.arguments[1]) ?? "nil", terminator: "")
'''
        (root / 'restore.swift').write_text(harness)
        subprocess.run(['xcrun', 'swiftc', str(root / 'restore.swift'), '-o', str(root / 'restore')], check=True,
                       env=dict(os.environ))
        # As bytes: text=True would turn CR into LF before the comparison.
        for name, (_, line_break) in again.items():
            restored = subprocess.run([str(root / 'restore'), str(root / name)], capture_output=True)
            lines = restored.stdout.split(b'\n', 1)
            check(lines[0] == line_break, f'{name}: the line breaks of the note are {lines[0]!r}, not {line_break!r}')
            check(len(lines) == 2 and lines[1] == source.encode('utf-8'),
                  f'{name}: the source restored with LF, byte for byte: {restored.stdout!r}')

    # A factor that is not a finite positive number, and too large an image, are errors before any output.
    for level in ('nan', 'inf', '0', '-5'):
        for name in ('bad.pdf', 'bad.eps', 'bad.svg'):
            output = root / f'bad{level}-{name}'
            result = run('--resolution', level, 'rect.pdf', output.name)
            # Rejected with the options, before anything is made.
            check(result.returncode != 0 and not output.exists() and 'The resolution level must be a positive number' in result.stderr,
                  f'--resolution {level} to {name} is an error', result)
    for level, name in (('1e7', 'huge.pdf'), ('1e9', 'huge.eps'), ('1e38', 'huge.svg')):
        output = root / f'large{level}-{name}'
        result = run('--resolution', level, 'rect.pdf', output.name)
        check(result.returncode != 0 and not output.exists() and 'image size may be too large' in result.stderr,
              f'--resolution {level} to {name} is too large', result)

    writer = PdfWriter()
    page_with(writer, [0, 0, 100, 50], '0 0 1 rg 10 10 80 30 re f')
    writer.write(root / 'box.pdf')
    # A side under 0.1 bp: Ghostscript would write it to 0.01 bp (0.012 x 0.006 as 0.01 x 0.01): an error, no output.
    for level in ('0.0003', '0.000003', '0.0006', '0.004', '0.0099'):
        output = root / f'tiny{level}.pdf'
        result = run('--resolution', level, '--with-text', '--keep-page-size', '--pagebox', 'media', 'box.pdf', output.name)
        check(result.returncode != 0 and not output.exists() and 'shorter than 0.1 bp' in result.stderr,
              f'--resolution {level} makes a side under 0.1 bp: an error', result)
    # 0.01: 0.2 x 0.1 bp (0.099999995 in single precision, 0.1 as written for Ghostscript): the limit, written.
    output = root / 'limit0.01.pdf'
    result = run('--resolution', '0.01', '--with-text', '--keep-page-size', '--pagebox', 'media', 'box.pdf', output.name)
    check(result.returncode == 0 and output.exists() and close(size_of(output), [0.2, 0.1], 0.0051),
          f'--resolution 0.01: a page of 0.2 x 0.1 bp: {output.exists() and size_of(output)}', result)
    # 0.1: 2 x 1 bp, small but written as it is.
    output = root / 'small0.1.pdf'
    result = run('--resolution', '0.1', '--with-text', '--keep-page-size', '--pagebox', 'media', 'box.pdf', output.name)
    check(result.returncode == 0 and output.exists() and close(size_of(output), [2, 1], 0.001),
          f'--resolution 0.1: a page of 2 x 1 bp: {output.exists() and size_of(output)}', result)
    # A rule (101 x 1 bp at level 5) at about 1/3 and 1/5: its short side is rounded to 0.01 bp, but written.
    writer = PdfWriter()
    page_with(writer, [0, 0, 101, 1], '0 g 0 0 101 1 re f')
    writer.write(root / 'rule.pdf')
    # 0.5250005 and 0.624999: 0.1050001 and 0.1249999 bp, written for Ghostscript as 0.105 and 0.125 bp, which it
    # rounds to 0.01 bp.
    for level, factor in (('1.666667', 1.666667 / 5), ('1.02', 1.02 / 5), ('1', 0.2), ('0.5250005', 0.5250005 / 5),
                          ('0.624999', 0.624999 / 5)):
        output = root / f'rule{level}.pdf'
        result = run('--resolution', level, '--with-text', '--keep-page-size', '--pagebox', 'media', 'rule.pdf', output.name)
        check(result.returncode == 0 and output.exists() and close(size_of(output), [101 * factor, factor], 0.0051),
              f'--resolution {level}: a rule of {101 * factor} x {factor} bp: {output.exists() and size_of(output)}', result)
    # The integer BoundingBox of an EPS file from the decimal numbers: 100 x 50 at 1.1 is 110 x 55, not 111 x 56.
    output = root / 'box.eps'
    result = run('--resolution', '5.5', '--keep-page-size', '--pagebox', 'media', 'box.pdf', output.name)
    check(result.returncode == 0 and output.exists() and eps_box(output) == [0, 0, 110, 55]
          and close(eps_box(output, hires=True), [0, 0, 110, 55], 0.0001),
          f'--resolution 5.5: the EPS box is 0 0 110 55: {output.exists() and eps_box(output)}', result)

    # The resolution of the speed priority outline: floor(720 s), from 72 to 20016.
    for level, resolution, factor in (('0.1', 72, 0.02), ('15', 2160, 3), ('200', 20016, 40)):
        output = root / f'quick-{level}.pdf'
        result = run('--quick', '--resolution', level, 'rect.pdf', output.name)
        check(result.returncode == 0 and f'-r{resolution} ' in result.stdout and output.exists() and 'rect.pdf' in base
              and close(size_of(output), [factor * v for v in base['rect.pdf']], 0.01),
              f'--quick --resolution {level}: -r{resolution}, {120 * factor} x {80 * factor}', result)

    # An old Ghostscript (before 9.15) cannot scale: every vector format is an error before any output.
    fake = root / 'old-gs'
    fake.write_text('#!/bin/sh\nif [ "$1" = "--version" ]; then echo 9.10; exit 0; fi\nexec gs "$@"\n')
    fake.chmod(0o755)
    for name in ('old.pdf', 'old.eps', 'old.svg', 'old.svgz'):
        result = run('--gs', str(fake), '--resolution', '15', 'rect.pdf', name)
        check(result.returncode != 0 and not (root / name).exists() and 'too old to scale' in result.stderr,
              f'an old Ghostscript and {name}', result)

    # The display size removed: the SVG file has no size to scale.
    result = run('--resolution', '15', '--delete-display-size', 'rect.pdf', 'sizeless.svg')
    check(result.returncode == 0 and svg_size(root / 'sizeless.svg')['width'] is None, 'a SVG file without a size', result)

    # An empty page is still left out as before (judged at the actual size).
    writer = PdfWriter()
    page_with(writer, [0, 0, 200, 200], '0 0 1 rg 10 10 120 80 re f')
    page_with(writer, [0, 0, 200, 200], '')
    writer.write(root / 'blank.pdf')
    for level in ('5', '15'):
        result = run('--resolution', level, 'blank.pdf', f'blank{level}.pdf')
        check(result.returncode == 0 and (root / f'blank{level}.pdf').exists() and not (root / f'blank{level}-2.pdf').exists()
              and '1 file was generated' in result.stdout, f'level {level}: the empty page is left out', result)

if failures:
    print('\n\n'.join(failures))
    sys.exit(1)
print('OK')
