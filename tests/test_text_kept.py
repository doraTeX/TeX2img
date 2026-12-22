#!/usr/bin/env python3
"""テキストを保持する PDF・SVG（--with-text）の文字情報が原本と一致することを，アプリに同梱した CLI で確かめる。

PDFKit で新しい文書へページを加える，PDF コンテキストへ描き直す，Ghostscript の pdfwrite で拡大する，のどれも
フォントを書き直し，見た目は同じまま，検索・コピーの文字を別の文字にしていた（α が ω になる，∑ と ∫ が欠ける）。

- 文字：単一ページと複数ページの原本（pdfLaTeX の Type 1 フォントと LuaLaTeX の CID フォント）を，余白・背景・
  解像度レベル・結合・ページサイズの維持の組み合わせで変換し，PDFKit と Ghostscript の txtwrite で読んだ文字を
  原本と比べる。SVG は mudraw が書く文字（data-text）を比べる。TeX のソースからの変換とソースの埋め込みも確かめる。
- 描画：圧縮形式の異なる画像・タイルパターン・乗算の透明・非表示のレイヤー・回転・原点が 0 でない枠を持つ
  複数ページの PDF を変換し，原本を同じ枠で切り取った（背景を敷いた・3 倍にした）ものと mudraw で描いて比べる。
- 外部へのリンクは残り，拡大するとページの内容と一緒に移動する。文書内のページへのリンクは，出力のページと
  対応しないので残らない。ほかのページの内容は出力に残らない。
- 検索・コピーに関係しない情報（アプリケーションの私的なデータ）が写せなくても，文字は変わらない。
- 本文と共有する注釈の絵，ノックアウトの透明グループ，親から受け継ぐ回転，ページで共有する画像の大きさ。
- フォームの項目（ボタンなど）の絵は，親の項目から種類を受け継ぐものも，拡大しても残る。
- 写せないページ（拡大する内容のデータが外部ファイルにあるもの）も出力され，文字が異なる可能性が警告される。

pdflatex・lualatex（TeX Live）と gs が要る。画面にウインドウを出さない。
Usage: python3 tests/test_text_kept.py --app path/to/TeX2img.app
"""
import argparse
import io
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zlib
from PIL import Image, ImageChops
from pypdf import PdfReader, PdfWriter
from pypdf.generic import (ArrayObject, BooleanObject, DecodedStreamObject, DictionaryObject, FloatObject, NameObject,
                           NumberObject, RectangleObject, StreamObject, TextStringObject)

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--app', type=Path, required=True)
args = parser.parse_args()
app = args.app.resolve()
cli = str(app / 'Contents/SharedSupport/bin/tex2img')
mudraw = str(app / 'Contents/Resources/mupdf/mudraw')
TEXLIVE = '/Applications/TeXLive/2026/bin/universal-darwin'
failures = []

EXTRACT = r'''
import PDFKit
let document = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
for index in 0..<document.pageCount { print(document.page(at: index)?.string ?? "nil", terminator: "\u{0C}") }
'''
SOURCES = {
    'one-pdflatex': ('pdflatex', r'\documentclass{article}\usepackage{amsmath}\begin{document}\pagestyle{empty}'
                                 r'Office $\alpha\beta\gamma\omega\sum\int\infty$ end\end{document}'),
    'many-pdflatex': ('pdflatex', r'\documentclass{article}\usepackage{amsmath}\begin{document}\pagestyle{empty}'
                                  r'Office $\alpha\int$\newpage two $\beta\Gamma\sum$\newpage three $\gamma\infty$\end{document}'),
    'one-lualatex': ('lualatex', r'\documentclass{ltjsarticle}\usepackage{amsmath}\begin{document}\pagestyle{empty}'
                                 r'日本語 $\alpha\beta\gamma\omega\sum\int\infty$ 終\end{document}'),
    'many-lualatex': ('lualatex', r'\documentclass{ltjsarticle}\usepackage{amsmath}\begin{document}\pagestyle{empty}'
                                  r'\thispagestyle{empty}一 $\alpha$\newpage 日本語 $\beta\sum\omega$ 終\newpage 三 $\gamma$\end{document}'),
}
VARIANTS = {
    'plain': [], 'margins': ['--margins', '5'], 'opaque': ['--no-transparent', '--background-color', 'FFEECC'],
    'scaled': ['--resolution', '15'], 'reduced': ['--resolution', '2.5'],
    'scaled-opaque': ['--resolution', '15', '--no-transparent', '--margins', '3'],
    'merged': ['--merge-output-files'],
    'merged-scaled-opaque': ['--merge-output-files', '--resolution', '15', '--no-transparent'],
    'page-size': ['--keep-page-size'], 'page-size-scaled': ['--keep-page-size', '--resolution', '15'],
}


def check(condition, message, result=None):
    if not condition:
        failures.append(message + ('' if result is None else '\n' + result.stdout[-1500:] + result.stderr[-1500:]))


def name(text):
    return NameObject('/' + text)


def numbers(*values):
    return ArrayObject([NumberObject(v) for v in values])


def pdf_with_everything(path):
    """4 ページの PDF。3 ページ目は回転，4 ページ目は原点が 0 でない MediaBox と，その内側の CropBox を持つ。"""
    writer = PdfWriter()

    def stream(data, **entries):
        item = StreamObject()
        item._data = data
        for key, value in entries.items():
            item[name(key)] = value
        return writer._add_object(item)

    checkers = Image.new('1', (64, 64), 1)
    checkers.paste(0, (0, 0, 20, 40))
    checkers.paste(0, (40, 20, 64, 64))
    tiff = io.BytesIO()
    checkers.save(tiff, 'TIFF', compression='group4')
    tags = Image.open(io.BytesIO(tiff.getvalue())).tag_v2
    fax = tiff.getvalue()[tags[273][0]:tags[273][0] + tags[279][0]]
    picture = Image.merge('RGB', [Image.linear_gradient('L').resize((64, 64)), Image.radial_gradient('L').resize((64, 64)),
                                  Image.linear_gradient('L').rotate(90).resize((64, 64))])
    jpeg, jpeg2000 = io.BytesIO(), io.BytesIO()
    picture.save(jpeg, 'JPEG')
    picture.save(jpeg2000, 'JPEG2000')
    raw = picture.tobytes()
    predicted = b''.join(b'\0' + raw[row * 192:row * 192 + 192] for row in range(64))

    def image(filters, data, space=name('DeviceRGB'), bits=8, **entries):
        return stream(data, Type=name('XObject'), Subtype=name('Image'), Width=NumberObject(64), Height=NumberObject(64),
                      ColorSpace=space, BitsPerComponent=NumberObject(bits), Filter=filters, **entries)

    palette = ArrayObject([name('Indexed'), name('DeviceRGB'), NumberObject(1), stream(bytes([255, 40, 41, 13, 10, 92]))])
    images = DictionaryObject({
        name('Fax'): image(name('CCITTFaxDecode'), fax, name('DeviceGray'), 1, DecodeParms=DictionaryObject(
            {name('K'): NumberObject(-1), name('Columns'): NumberObject(64), name('Rows'): NumberObject(64)})),
        name('JPEG'): image(name('DCTDecode'), jpeg.getvalue()),
        name('JPEG2000'): image(name('JPXDecode'), jpeg2000.getvalue()),
        name('Both'): image(ArrayObject([name('FlateDecode'), name('DCTDecode')]), zlib.compress(jpeg.getvalue())),
        name('PNG'): image(name('FlateDecode'), zlib.compress(predicted), DecodeParms=DictionaryObject(
            {name('Predictor'): NumberObject(15), name('Colors'): NumberObject(3), name('Columns'): NumberObject(64)})),
        name('Hex'): image(name('ASCIIHexDecode'), raw.hex().encode() + b'>'),
        name('Palette'): image(name('FlateDecode'), zlib.compress(checkers.tobytes()), palette, 1)})
    font = writer._add_object(DictionaryObject({name('Type'): name('Font'), name('Subtype'): name('Type1'),
                                                name('BaseFont'): name('Helvetica')}))
    layers = [writer._add_object(DictionaryObject({name('Type'): name('OCG'), name('Name'): TextStringObject(n)}))
              for n in ('on', 'off')]
    writer._root_object[name('OCProperties')] = DictionaryObject({
        name('OCGs'): ArrayObject(layers), name('D'): DictionaryObject({name('OFF'): ArrayObject([layers[1]])})})
    tiles = stream(b'1 0 0 rg 0 0 5 5 re f', Type=name('Pattern'), PatternType=NumberObject(1), PaintType=NumberObject(1),
                   TilingType=NumberObject(1), BBox=numbers(0, 0, 10, 10), XStep=NumberObject(10), YStep=NumberObject(10),
                   Resources=DictionaryObject())
    resources = writer._add_object(DictionaryObject({
        name('Font'): DictionaryObject({name('F 1'): font}), name('XObject'): images,
        name('Pattern'): DictionaryObject({name('Tiles'): tiles}),
        name('Properties'): DictionaryObject({name('on'): layers[0], name('off'): layers[1]}),
        name('ExtGState'): DictionaryObject({name('Multiply'): DictionaryObject(
            {name('BM'): name('Multiply'), name('ca'): FloatObject(0.5)})})}))
    pages = [writer.add_blank_page(400, 300) for _ in range(4)]
    pages[2][name('Rotate')] = NumberObject(90)
    pages[3].mediabox = RectangleObject([-50, -40, 350, 260])
    pages[3].cropbox = RectangleObject([-30, -20, 330, 240])
    for index, page in enumerate(pages):
        page[name('Resources')] = resources
        drawn = ' '.join(f'q 50 0 0 50 {10 + 60 * (i % 4)} {10 + 60 * (i // 4)} cm /{n[1:]} Do Q' for i, n in enumerate(images))
        first = f'2 w 5 5 300 220 re S {drawn} /Pattern cs /Tiles scn 190 70 60 60 re f'
        second = (f'0 g /OC /on BDC BT /F#201 14 Tf 20 200 Td (Page{index + 1}) Tj ET EMC '
                  '/OC /off BDC BT /F#201 14 Tf 120 200 Td (HIDDEN) Tj ET EMC q /Multiply gs 0 0 1 rg 230 60 60 90 re f Q')
        page[name('Contents')] = ArrayObject([stream(first.encode()), stream(second.encode())])

        def annotation(subtype, rect, **entries):
            item = DictionaryObject({name('Type'): name('Annot'), name('Subtype'): name(subtype), name('Rect'): rect,
                                     name('P'): page.indirect_reference, name('Border'): numbers(0, 0, 0)})
            for key, value in entries.items():
                item[name(key)] = value
            return writer._add_object(item)
        page[name('Annots')] = ArrayObject([
            annotation('Link', numbers(20, 195, 100, 215), A=DictionaryObject(
                {name('S'): name('URI'), name('URI'): TextStringObject(f'https://example.com/({index + 1})')})),
            annotation('Link', numbers(120, 195, 160, 215),
                       Dest=ArrayObject([pages[(index + 1) % 4].indirect_reference, name('Fit')]))])
    writer.write(path)


with tempfile.TemporaryDirectory(prefix='tex2img-text-kept-') as tmp:
    root = Path(tmp)
    env = dict(os.environ, TMPDIR=str(root), PATH=TEXLIVE + ':/opt/local/bin:/usr/local/bin:' + os.environ.get('PATH', ''))
    (root / 'extract.swift').write_text(EXTRACT)
    subprocess.run(['xcrun', 'swiftc', str(root / 'extract.swift'), '-o', str(root / 'extract')], check=True)

    def run(*arguments):
        return subprocess.run([cli, '--no-preview', '--no-copy-to-clipboard', *arguments], capture_output=True, text=True,
                              timeout=300, cwd=root, env=env)

    def without_spaces(pages):
        return [re.sub(r'\s', '', page) for page in pages]

    def quartz_text(path):
        output = subprocess.run([str(root / 'extract'), str(path)], capture_output=True, check=True).stdout.decode()
        return without_spaces(output.split('\f')[:-1])

    def ghostscript_text(path):
        return without_spaces(subprocess.run(
            ['gs', '-q', '-dNOPAUSE', '-dBATCH', '-dSAFER', '-sDEVICE=txtwrite', f'-dFirstPage={n + 1}', f'-dLastPage={n + 1}',
             '-sOutputFile=-', str(path)], capture_output=True, check=True, env=env).stdout.decode()
            for n in range(len(PdfReader(path).pages)))

    def outputs(path, count, merged=False):
        """The files made for the pages of the input: name.pdf, name-2.pdf, …"""
        if merged or count == 1:
            return [path]
        return [path] + [path.with_name(f'{path.stem}-{n}{path.suffix}') for n in range(2, count + 1)]

    def svg_text(path):
        return re.findall(r'data-text="([^"]*)"', path.read_text())

    # The characters.
    for stem, (compiler, source) in SOURCES.items():
        (root / f'{stem}.tex').write_text(source)
        made = subprocess.run([compiler, '-interaction=batchmode', f'{stem}.tex'], capture_output=True, text=True, cwd=root,
                              env=dict(os.environ, PATH=env['PATH']))
        original = root / f'{stem}.pdf'
        if made.returncode != 0 or not original.exists():
            check(False, f'{compiler} compiles {stem}', made)
            continue
        wanted = quartz_text(original), ghostscript_text(original)
        count = len(wanted[0])
        check('α' in ''.join(wanted[0]) and '∑' in ''.join(wanted[0]), f'{stem}: the original has its characters: {wanted[0]}')
        for variant, options in VARIANTS.items():
            for form, input_name in (('pdf', f'{stem}.pdf'), ('tex', f'{stem}.tex')):
                # From the source: the note with the source is added to the first page.
                if form == 'tex' and variant not in ('plain', 'merged-scaled-opaque'):
                    continue
                output = root / f'{stem}-{form}-{variant}.pdf'
                extra = ['--latex', compiler] if form == 'tex' else []
                result = run('--with-text', *extra, *options, input_name, output.name)
                files = outputs(output, count, 'merged' in variant)
                if result.returncode != 0 or not all(f.exists() for f in files):
                    check(False, f'{input_name} {variant}: every page is written', result)
                    continue
                for reader, original_text, read in (('PDFKit', wanted[0], quartz_text),
                                                    ('Ghostscript', wanted[1], ghostscript_text)):
                    got = [text for f in files for text in read(f)]
                    check(got == original_text, f'{input_name} {variant}: {reader} reads {got}, not {original_text}')
                if form == 'tex':
                    notes = [a.get_object().get('/Contents', '') for a in PdfReader(files[0]).pages[0].get('/Annots', [])]
                    check(any(source in note for note in notes), f'{input_name} {variant}: the source is embedded')
        # SVG: what mudraw writes for the original.
        subprocess.run([mudraw, '-F', 'svg', '-o', str(root / 'original-%d.svg'), str(original)], check=True, capture_output=True)
        wanted_svg = [svg_text(root / f'original-{n + 1}.svg') for n in range(count)]
        check(all(wanted_svg), f'{stem}: mudraw writes the characters of the original: {wanted_svg}')
        for variant in ('plain', 'opaque', 'scaled'):
            output = root / f'{stem}-{variant}.svg'
            result = run('--with-text', *VARIANTS[variant], original.name, output.name)
            files = outputs(output, count)
            if result.returncode != 0 or not all(f.exists() for f in files):
                check(False, f'{original.name} {variant}: every SVG file is written', result)
                continue
            got = [svg_text(f) for f in files]
            check(got == wanted_svg, f'{original.name} {variant}: the characters of the SVG files are {got}, not {wanted_svg}')

    # What is drawn, against the original with the same box.
    def drawing(path, page, resolution):
        subprocess.run([mudraw, '-r', str(resolution), '-o', str(root / 'drawing.png'), str(path), str(page)], check=True,
                       capture_output=True)
        with Image.open(root / 'drawing.png') as picture:
            return picture.convert('RGB')

    def same_drawing(first, second, tolerance=0):
        return first.size == second.size and max(high for _, high in ImageChops.difference(first, second).getextrema()) <= tolerance

    def reference(page, box, color=None):
        """原本のページを box で切り取り，color の背景を敷いたもの。"""
        writer = PdfWriter(clone_from=root / 'everything.pdf')
        target = writer.pages[page - 1]
        target.mediabox = target.cropbox = RectangleObject(box)
        if color:
            fill = DecodedStreamObject()
            fill.set_data(f'q {color} rg -999 -999 9999 9999 re f Q\n'.encode())
            target[name('Contents')] = ArrayObject([writer._add_object(fill), *target['/Contents']])
        writer.write(root / 'reference.pdf')
        return root / 'reference.pdf'

    pdf_with_everything(root / 'everything.pdf')
    rects = [[20, 195, 100, 215]]
    boxes = {}
    for variant in ('plain', 'opaque', 'page-size', 'merged', 'scaled', 'merged-scaled-opaque'):
        output = root / f'everything-{variant}.pdf'
        result = run('--with-text', *VARIANTS[variant], 'everything.pdf', output.name)
        files = outputs(output, 4, 'merged' in variant)
        if result.returncode != 0 or not all(f.exists() for f in files):
            check(False, f'everything.pdf {variant}: every page is written', result)
            continue
        pages = [(f, n + 1, page) for f in files for n, page in enumerate(PdfReader(f).pages)]
        check(len(pages) == 4, f'everything.pdf {variant}: {len(pages)} pages')
        scale = 3 if 'scaled' in variant else 1
        color = {'opaque': '1 0.9333333 0.8', 'merged-scaled-opaque': '1 1 1'}.get(variant)
        for index, (path, number, page) in enumerate(pages, start=1):
            label = f'everything.pdf {variant}, page {index}'
            if scale == 1:
                box = [float(v) for v in page.mediabox]
                boxes.setdefault(index, box)
                check(page.get('/Rotate', 0) == (90 if index == 3 else 0), f'{label}: /Rotate {page.get("/Rotate")}')
            elif index in boxes:
                box = boxes[index]
            else:
                continue
            # The color of a background goes through its profile: a difference of 1 in 255.
            check(same_drawing(drawing(reference(index, box, color), index, 72 * scale), drawing(path, number, 72),
                               1 if color else 0 if scale == 1 else 2), f'{label}: drawn as the original')
            links = [a.get_object() for a in page.get('/Annots', [])]
            check(len(links) == 1 and links[0]['/A']['/URI'] == f'https://example.com/({index})', f'{label}: the links: {links}')
            moved = rects
            if scale == 3 and index == 3:
                moved = [[3 * (r[1] - box[1]), 3 * (box[2] - r[2]), 3 * (r[3] - box[1]), 3 * (box[2] - r[0])] for r in rects]
            elif scale == 3:
                moved = [[3 * (v - box[i % 2]) for i, v in enumerate(r)] for r in rects]
            got = [[float(v) for v in link['/Rect']] for link in links]
            check(all(abs(a - b) < 0.01 for g, m in zip(got, moved) for a, b in zip(g, m)), f'{label}: the links are at {got}')
        if len(files) > 1:
            for index, path in enumerate(files, start=1):
                data = b''.join(o.get_data() for o in (PdfReader(path).get_object(n) for n in range(
                    1, int(PdfReader(path).trailer['/Size']))) if isinstance(o, StreamObject) and '/Width' not in o)
                others = [n for n in range(1, 5) if n != index and f'(Page{n})'.encode() in data]
                check(f'(Page{index})'.encode() in data and not others, f'{path.name}: the contents of the pages {others} are left')

    # A form: the widgets of a field above them, which has their type and holds those of both pages, are still drawn.
    writer = PdfWriter()
    widgets = ArrayObject()
    field = writer._add_object(DictionaryObject({name('FT'): name('Btn'), name('Ff'): NumberObject(65536),
                                                 name('T'): TextStringObject('button'), name('Kids'): widgets}))
    writer._root_object[name('AcroForm')] = DictionaryObject({name('Fields'): ArrayObject([field])})
    for _ in range(2):
        page = writer.add_blank_page(200, 100)
        appearance = StreamObject()
        appearance._data = b'1 0 0 rg 0 0 30 20 re f 0 0 1 rg 0 0 15 20 re f'
        appearance.update({name('Type'): name('XObject'), name('Subtype'): name('Form'), name('BBox'): numbers(0, 0, 30, 20)})
        contents = StreamObject()
        contents._data = b'0 g 10 10 180 5 re f'
        page[name('Contents')] = writer._add_object(contents)
        widgets.append(writer._add_object(DictionaryObject({
            name('Type'): name('Annot'), name('Subtype'): name('Widget'), name('Rect'): numbers(50, 40, 110, 80),
            name('F'): NumberObject(4), name('Parent'): field,
            name('AP'): DictionaryObject({name('N'): writer._add_object(appearance)})})))
        page[name('Annots')] = ArrayObject([widgets[-1]])
    writer.write(root / 'form.pdf')
    for variant in ('page-size', 'page-size-scaled'):
        output = root / f'form-{variant}.pdf'
        result = run('--with-text', *VARIANTS[variant], 'form.pdf', output.name)
        for index, path in enumerate(outputs(output, 2), start=1):
            check(path.exists() and same_drawing(drawing(root / 'form.pdf', index, 72 * (3 if 'scaled' in variant else 1)),
                                                 drawing(path, 1, 72), 2),
                  f'form.pdf {variant}, page {index}: the button is drawn', result)

    # An image with its data in another file, which is not even drawn, does not keep the text from being copied. Contents
    # with their data there cannot be scaled: that page is written by Ghostscript, with a warning, which --quiet keeps.
    writer = PdfWriter(clone_from=root / 'everything.pdf')
    external = StreamObject()
    external._data = b''
    external.update({name('F'): TextStringObject('elsewhere.bin'), name('Type'): name('XObject'), name('Subtype'): name('Image'),
                     name('Width'): NumberObject(1), name('Height'): NumberObject(1), name('BitsPerComponent'): NumberObject(8),
                     name('ColorSpace'): name('DeviceGray')})
    writer.pages[1]['/Resources']['/XObject'][name('External')] = writer._add_object(external)
    writer.write(root / 'external.pdf')
    result = run('--with-text', 'external.pdf', 'external-out.pdf')
    files = outputs(root / 'external-out.pdf', 4)
    check(result.returncode == 0 and all(f.exists() and len(PdfReader(f).pages) == 1 for f in files),
          'a page with an image in another file is written', result)
    check('may not be the same' not in result.stderr, 'a page with an image in another file is copied', result)
    result = run('--with-text', '--resolution', '15', '--no-transparent', '--merge-output-files', 'external.pdf', 'external-merged.pdf')
    check(result.returncode == 0 and len(PdfReader(root / 'external-merged.pdf').pages) == 4,
          'pages with an image in another file are merged', result)
    writer = PdfWriter(clone_from=root / 'one-pdflatex.pdf')
    writer.pages[0]['/Contents'].get_object()[name('F')] = TextStringObject('elsewhere.bin')
    writer.write(root / 'contents.pdf')
    result = run('--with-text', '--quiet', *VARIANTS['page-size-scaled'], 'contents.pdf', 'contents-out.pdf')
    check((root / 'contents-out.pdf').exists() and 'may not be the same' in result.stderr,
          'contents that cannot be copied: the page is written with a warning', result)

    # A field without an appearance: the font and its size come from the form of the document.
    writer = PdfWriter()
    page = writer.add_blank_page(200, 100)
    helvetica = DictionaryObject({name('Type'): name('Font'), name('Subtype'): name('Type1'), name('BaseFont'): name('Helvetica')})
    field = writer._add_object(DictionaryObject({
        name('Type'): name('Annot'), name('Subtype'): name('Widget'), name('FT'): name('Tx'), name('T'): TextStringObject('name'),
        name('V'): TextStringObject('VALUE'), name('F'): NumberObject(4), name('Rect'): numbers(20, 30, 150, 60)}))
    page[name('Annots')] = ArrayObject([field])
    writer._root_object[name('AcroForm')] = DictionaryObject({
        name('Fields'): ArrayObject([field]), name('DA'): TextStringObject('/Helv 12 Tf 0 g'),
        name('DR'): DictionaryObject({name('Font'): DictionaryObject({name('Helv'): writer._add_object(helvetica)})})})
    # Of the flags, 16 (NoRotate) keeps it upright on a turned page, to the lower right of its upper left corner.
    for angle, flags, rect in ((0, 4, (20, 30, 150, 60)), (90, 4, (20, 30, 150, 60)), (180, 4, (20, 30, 150, 60)),
                               (270, 4, (20, 30, 150, 60)), (90, 20, (60, 10, 125, 30)), (180, 20, (90, 30, 155, 50)),
                               (270, 20, (100, 70, 165, 90))):
        page[name('Rotate')] = NumberObject(angle)
        field.get_object().update({name('F'): NumberObject(flags), name('Rect'): numbers(*rect)})
        writer.write(root / 'field.pdf')
        result = run('--with-text', *VARIANTS['page-size-scaled'], 'field.pdf', 'field-out.pdf')
        wide = [ImageChops.invert(drawing(root / f, 1, r)).getbbox() for f, r in (('field.pdf', 216), ('field-out.pdf', 72))]
        check(None not in wide and all(abs(a - b) <= 6 for a, b in zip(*wide)),
              f'the text of the field is scaled on a page turned by {angle}, flags {flags}: {wide}', result)
    check(len(PdfReader(root / 'field-out.pdf').trailer['/Root']['/AcroForm']['/Fields']) == 1, 'the field stays a field', result)

    # A link to a page of the document stays when all its pages are written.
    writer = PdfWriter()
    page = writer.add_blank_page(200, 100)
    contents = StreamObject()
    contents._data = b'0 g 10 10 180 5 re f'
    page[name('Contents')] = writer._add_object(contents)
    page[name('Annots')] = ArrayObject([writer._add_object(DictionaryObject({
        name('Type'): name('Annot'), name('Subtype'): name('Link'), name('Rect'): numbers(20, 30, 150, 60),
        name('Dest'): ArrayObject([page.indirect_reference, name('Fit')])}))])
    writer.write(root / 'link.pdf')
    result = run('--with-text', '--keep-page-size', '--no-transparent', 'link.pdf', 'link-out.pdf')
    links = [a.get_object() for a in PdfReader(root / 'link-out.pdf').pages[0].get('/Annots', [])]
    check(len(links) == 1 and links[0]['/Dest'][0].get_object().get('/Type') == '/Page', f'the link to the page: {links}', result)

    # What is not drawn does not keep the text from being copied, and a font may have any name.
    writer = PdfWriter(clone_from=root / 'many-pdflatex.pdf')
    private = StreamObject()
    private._data = b''
    private[name('F')] = TextStringObject('elsewhere.bin')
    writer.pages[0][name('Private')] = writer._add_object(private)
    fonts = writer.pages[0]['/Resources']['/Font']
    first = next(key for key, font in fonts.items() if 'CMMI' in font.get_object()['/BaseFont'])
    fonts[name('StructParents')] = fonts.raw_get(first)
    del fonts[first]
    contents = DecodedStreamObject()
    contents.set_data(writer.pages[0].get_contents().get_data().replace(first.encode() + b' ', b'/StructParents '))
    writer.pages[0][name('Contents')] = writer._add_object(contents)
    writer.write(root / 'odd.pdf')
    wanted = quartz_text(root / 'odd.pdf')
    check('α' in wanted[0], f'odd.pdf has its characters: {wanted}')
    for variant in ('merged', 'merged-scaled-opaque'):
        output = root / f'odd-{variant}.pdf'
        result = run('--with-text', *VARIANTS[variant], 'odd.pdf', output.name)
        check(output.exists() and quartz_text(output) == wanted, f'odd.pdf {variant}: the characters', result)

    # An appearance that the contents draw too, a group whose objects knock out each other, a rotation of the node above.
    writer = PdfWriter()
    for index in range(3):
        page = writer.add_blank_page(200, 100)
        shape = StreamObject()
        shape._data = b'1 0 0 rg 0 0 60 10 re f 0 0 1 rg 0 0 10 30 re f'
        shape.update({name('Type'): name('XObject'), name('Subtype'): name('Form'), name('BBox'): numbers(0, 0, 60, 30)})
        shape = writer._add_object(shape)
        page[name('Resources')] = DictionaryObject({
            name('XObject'): DictionaryObject({name('S'): shape}),
            name('ExtGState'): DictionaryObject({name('Half'): DictionaryObject({name('ca'): FloatObject(0.5)})})})
        contents = StreamObject()
        contents._data = b'q 1 0 0 1 20 20 cm /S Do Q' if index != 1 else b'/Half gs 1 0 0 rg 20 20 100 50 re f'
        page[name('Contents')] = writer._add_object(contents)
        if index == 0:
            page[name('Rotate')] = NumberObject(90)
            page[name('Annots')] = ArrayObject([writer._add_object(DictionaryObject({
                name('Type'): name('Annot'), name('Subtype'): name('Stamp'), name('Rect'): numbers(110, 50, 170, 80),
                name('F'): NumberObject(4), name('AP'): DictionaryObject({name('N'): shape})}))])
        elif index == 1:
            page[name('Group')] = DictionaryObject({name('S'): name('Transparency'), name('CS'): name('DeviceRGB'),
                                                    name('I'): BooleanObject(True), name('K'): BooleanObject(True)})
    pages = writer._root_object['/Pages']
    turned = DictionaryObject({name('Type'): name('Pages'), name('Parent'): pages.indirect_reference, name('Count'): NumberObject(1),
                               name('Kids'): ArrayObject([pages['/Kids'][2]]), name('Rotate'): NumberObject(270)})
    pages['/Kids'][2] = writer._add_object(turned)
    turned['/Kids'][0].get_object()[name('Parent')] = pages['/Kids'][2]
    writer.write(root / 'shapes.pdf')
    for variant in ('page-size', 'page-size-scaled'):
        output = root / f'shapes-{variant}.pdf'
        result = run('--with-text', *VARIANTS[variant], 'shapes.pdf', output.name)
        for index, path in enumerate(outputs(output, 3), start=1):
            check(path.exists() and same_drawing(drawing(root / 'shapes.pdf', index, 72 * (3 if 'scaled' in variant else 1)),
                                                 drawing(path, 1, 72), 2),
                  f'shapes.pdf {variant}, page {index}: drawn as the original', result)
    result = run('--with-text', '--keep-page-size', '--no-transparent', '--background-color', '00FF00', 'shapes.pdf', 'knockout.pdf')
    subprocess.run(['gs', '-q', '-dSAFER', '-dBATCH', '-dNOPAUSE', '-sDEVICE=pngalpha', '-o', str(root / 'knockout.png'),
                    str(root / 'knockout-2.pdf')], check=True, env=env)
    pixel = Image.open(root / 'knockout.png').getpixel((50, 50))
    check(pixel[3] == 255 and pixel[1] > 100, f'the background is under a group that knocks out: {pixel}', result)

    # The image that all the pages have is written once.
    writer = PdfWriter()
    noise = StreamObject()
    noise._data = os.urandom(256 * 256)
    noise.update({name('Type'): name('XObject'), name('Subtype'): name('Image'), name('Width'): NumberObject(256),
                  name('Height'): NumberObject(256), name('BitsPerComponent'): NumberObject(8), name('ColorSpace'): name('DeviceGray')})
    noise = writer._add_object(noise)
    for index in range(6):
        page = writer.add_blank_page(100, 100)
        page[name('Resources')] = DictionaryObject({name('XObject'): DictionaryObject({name('I'): noise})})
        contents = StreamObject()
        contents._data = f'q {50 + index} 0 0 50 10 10 cm /I Do Q'.encode()
        page[name('Contents')] = writer._add_object(contents)
    writer.write(root / 'shared.pdf')
    result = run('--with-text', '--merge-output-files', 'shared.pdf', 'shared-merged.pdf')
    size = (root / 'shared-merged.pdf').stat().st_size
    check(size < 2 * 256 * 256, f'the image of 6 pages is written once: {size} bytes', result)

if failures:
    print('\n\n'.join(failures))
    sys.exit(1)
print('OK')
