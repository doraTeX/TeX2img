#!/usr/bin/env python3
"""ベクター画像の倍率（解像度レベル ÷ 5）で EPS・SVG を書き換える関数そのものを，製品のソースから
コンパイルして確かめる（アプリは起動しない）。

- EPS：ヘッダーは余白の処理（bboxOf・isHeaderComment）と同じ規則で読む。`%GBDNodeName:` のような
  `%` 1 つのコメントもヘッダーに含め，`% prolog` のように `%` の次が空白の行で終わる。
  `save s s scale` はヘッダーを終えた行が %%EndComments ならその後，そうでなければその前に入れ，
  `restore` は最後の空白でない行 %%EOF の前に入れる。本文（圧縮データなど）はバイト列のまま保つ。
  %%BoundingBox は左下を floor・右上を ceil，%%HiResBoundingBox は実数で s 倍。
  BoundingBox がない・(atend)・ヘッダーに ASCII でないバイト・%%EOF で終わらないものは読めない。
- SVG：外側の <svg> の width・height の数値だけを s 倍し（単位なしのまま），viewBox は変えない。
  寸法のない SVG（表示サイズを削除）はそのまま。
- PDF（gs が PATH にあるとき）：scalePDF を取り出して gs pdfwrite で拡大する。表示枠（CropBox と
  MediaBox の共通部分に /Rotate を当てたもの）が s 倍の大きさ・原点 (0,0)・/Rotate なしのページに
  なり，描画は回転を焼き込んで同じ所に s 倍で描かれる。原点が 0 でない MediaBox，0・90・180・270 度，
  文字の抽出，透明を照合する。CropBox が MediaBox の外ならページ全体を使う。
"""
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    bounding = (ROOT / 'Sources/Converter/Converter-BoundingBox.swift').read_text()
    start = bounding.index('    func bboxOf(data:')
    header_functions = bounding[start:bounding.index('    /// gsが出力', start)]
    scaling = bounding[bounding.index('/// The result of scaling an EPS file.'):]
    code = r'''import Foundation
extension String {
    func substring(with range: NSRange) -> String { (self as NSString).substring(with: range) }
    var nsLength: Int { (self as NSString).length }
}
final class Converter {
''' + header_functions + '''}
''' + scaling + r'''
var failures = 0
func expect(_ name: String, _ ok: Bool) { if !ok { print("FAIL \(name)"); failures += 1 } }
func eps(_ text: String, _ scale: Double = 3, _ scaleText: String = "3.0") -> EPSScaleResult {
    scaledEPS(Data(text.utf8), by: scale, scaleText: scaleText)
}
func text(_ result: EPSScaleResult) -> String? {
    if case .scaled(let data) = result { return String(decoding: data, as: UTF8.self) }
    return nil
}

@main struct Main {
    static func main() {
        // The plain case: the boxes are scaled (floor/ceil, negative numbers too), save after %%EndComments,
        // restore before %%EOF (after %%Trailer: restore before %%Trailer is an invalidrestore).
        let plain = "%!PS-Adobe-3.0 EPSF-3.0\n%%Creator: test\n%%BoundingBox: -3 1 10 11\n"
            + "%%HiResBoundingBox: -2.500000 1.250000 9.750000 10.500000\n%%EndComments\n%%BeginProlog\n%%EndProlog\n"
            + "0 0 moveto\n%%Trailer\n%%EOF\n"
        expect("plain: \(text(eps(plain, 1.5, "1.5")) ?? "nil")", text(eps(plain, 1.5, "1.5")) ==
               "%!PS-Adobe-3.0 EPSF-3.0\n%%Creator: test\n%%BoundingBox: -5 1 15 17\n"
               + "%%HiResBoundingBox: -3.750000 1.875000 14.625000 15.750000\n%%EndComments\nsave 1.5 1.5 scale\n"
               + "%%BeginProlog\n%%EndProlog\n0 0 moveto\n%%Trailer\nrestore\n%%EOF\n")
        // No %%HiResBoundingBox: only the integer box.
        expect("no hires box", text(eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n")) ==
               "%!PS\n%%BoundingBox: 0 0 30 30\n%%EndComments\nsave 3.0 3.0 scale\nrestore\n%%EOF\n")
        // The header ends at a later part without %%EndComments: save goes before that line.
        expect("no %%EndComments", text(eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%BeginProlog\n%%EndProlog\n%%EOF\n")) ==
               "%!PS\n%%BoundingBox: 0 0 30 30\nsave 3.0 3.0 scale\n%%BeginProlog\n%%EndProlog\nrestore\n%%EOF\n")
        // %%EndComments with spaces after it is %%EndComments.
        expect("%%EndComments with spaces", text(eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%EndComments \t\nx\n%%EOF\n")) ==
               "%!PS\n%%BoundingBox: 0 0 30 30\n%%EndComments \t\nsave 3.0 3.0 scale\nx\nrestore\n%%EOF\n")
        // DSC 3.0, 5.1: a comment of one % and a printable character is in the header (the box after it is read).
        let gbd = "%!PS-Adobe-3.0 EPSF-3.0\n%GBDNodeName: node\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n"
        expect("%GBDNodeName: \(text(eps(gbd)) ?? "nil")", text(eps(gbd)) ==
               "%!PS-Adobe-3.0 EPSF-3.0\n%GBDNodeName: node\n%%BoundingBox: 0 0 30 30\n%%EndComments\nsave 3.0 3.0 scale\nrestore\n%%EOF\n")
        // The margins read the same header: the box after %GBDNodeName: (it was not read before).
        expect("bboxOf after %GBDNodeName:", Converter().bboxOf(data: Data(gbd.utf8), hires: false)?.content == "0 0 10 10")
        // "% prolog" (one % and a space) ends the header: a box after it is not the header's.
        let implicit = "%!PS\n% prolog\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n"
        expect("% prolog ends the header", eps(implicit) == .unreadable)
        expect("bboxOf: % prolog ends the header", Converter().bboxOf(data: Data(implicit.utf8), hires: false) == nil)
        expect("% tab ends the header", eps("%!PS\n%\tx\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n") == .unreadable)
        // A box that is not there, at the end, or not four numbers.
        expect("no box", eps("%!PS\n%%Creator: x\n%%EndComments\n%%EOF\n") == .unreadable)
        expect("(atend)", eps("%!PS\n%%BoundingBox: (atend)\n%%EndComments\n%%Trailer\n%%BoundingBox: 0 0 1 1\n%%EOF\n") == .unreadable)
        expect("three numbers", eps("%!PS\n%%BoundingBox: 0 0 10\n%%EndComments\n%%EOF\n") == .unreadable)
        expect("hires box that cannot be read", eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%HiResBoundingBox: a b c d\n%%EndComments\n%%EOF\n") == .unreadable)
        // A header that does not begin with %!, or that is not ASCII.
        expect("no %!", eps("%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n") == .unreadable)
        expect("non-ASCII header", eps("%!PS\n%%Title: \u{00e9}\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n") == .unreadable)
        // A file that does not end with %%EOF (blank lines after it are fine).
        expect("no %%EOF", eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%EndComments\nshowpage\n") == .unreadable)
        expect("%%EOF not last", eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\nshowpage\n") == .unreadable)
        expect("blank lines after %%EOF", text(eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n\n  \r\n")) ==
               "%!PS\n%%BoundingBox: 0 0 30 30\n%%EndComments\nsave 3.0 3.0 scale\nrestore\n%%EOF\n\n  \r\n")
        expect("header to the end", eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%Creator: x\n") == .unreadable)
        // A header that %%EOF ends: save and restore both go before it.
        expect("%%EOF ends the header", text(eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%EOF")) ==
               "%!PS\n%%BoundingBox: 0 0 30 30\nsave 3.0 3.0 scale\nrestore\n%%EOF")
        // CR LF lines.
        expect("CR LF", text(eps("%!PS\r\n%%BoundingBox: 0 0 10 10\r\n%%EndComments\r\nx\r\n%%EOF\r\n")) ==
               "%!PS\r\n%%BoundingBox: 0 0 30 30\r\n%%EndComments\r\nsave 3.0 3.0 scale\nx\r\nrestore\n%%EOF\r\n")
        // The body is kept byte for byte: compressed data, bytes that are not text, CR, a %%EOF inside it.
        var binary = Data("%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: 0 0 10 10\n%%EndComments\n".utf8)
        let body = Data([0x00, 0xFF, 0x0D, 0x25, 0x25, 0x45, 0x4F, 0x46, 0x0A, 0x80, 0xC3, 0x28, 0x0A])
        binary.append(body)
        binary.append(Data("%%EOF\n".utf8))
        if case .scaled(let data) = scaledEPS(binary, by: 2, scaleText: "2.0") {
            var wanted = Data("%!PS-Adobe-3.0 EPSF-3.0\n%%BoundingBox: 0 0 20 20\n%%EndComments\nsave 2.0 2.0 scale\n".utf8)
            wanted.append(body)
            wanted.append(Data("restore\n%%EOF\n".utf8))
            expect("the body is kept as bytes", data == wanted)
        } else {
            expect("binary body", false)
        }
        // A box out of the integers of PostScript.
        // The integer box from the decimal numbers: 100 x 1.1 is 110, not 111 (binary 110.00000000000001).
        expect("decimal box: \(text(eps("%!PS\n%%BoundingBox: -5 0 100 50\n%%EndComments\n%%EOF\n", 1.1, "1.1")) ?? "nil")",
               text(eps("%!PS\n%%BoundingBox: -5 0 100 50\n%%EndComments\n%%EOF\n", 1.1, "1.1"))?
                .hasPrefix("%!PS\n%%BoundingBox: -6 0 110 55\n") == true)
        // A tiny factor: the HiRes box is not written as 0.
        let tiny = text(eps("%!PS\n%%BoundingBox: 0 0 100 50\n%%HiResBoundingBox: 0 0 100 50\n%%EndComments\n%%EOF\n", 3e-9, "3e-09"))
        expect("tiny: \(tiny ?? "nil")", tiny?.hasPrefix("%!PS\n%%BoundingBox: 0 0 1 1\n%%HiResBoundingBox: 0.000000 0.000000 3e-07 1.5e-07\n") == true)
        expect("tiny svg", scaledSVG("<svg width=\"100\" height=\"50\">", by: 3e-9) == .scaled("<svg width=\"3e-07\" height=\"1.5e-07\">"))
        expect("svg too small", scaledSVG("<svg width=\"1\" height=\"1\">", by: 1e-50) == .tooLarge)
        expect("too large", eps("%!PS\n%%BoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n", 1e9, "1e+09") == .tooLarge)
        expect("too large hires", eps("%!PS\n%%BoundingBox: 0 0 1 1\n%%HiResBoundingBox: 0 0 10 10\n%%EndComments\n%%EOF\n", 1e9, "1e+09") == .tooLarge)

        // SVG: only the numbers of the width and height of the outer element; the viewBox and inner elements stay.
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" version=\"1.1\" width=\"97.5\" height=\"26\" viewBox=\"0 0 97.5 26\">\n"
            + "<svg width=\"5\" height=\"5\"/><rect width=\"10\" height=\"10\"/></svg>\n"
        expect("svg", scaledSVG(svg, by: 3) == .scaled(svg.replacingOccurrences(of: "width=\"97.5\" height=\"26\"",
                                                                                with: "width=\"292.5\" height=\"78\"")))
        expect("svg 1/3", scaledSVG("<svg width=\"1\" height=\"2\">", by: 1.0 / 3) == .scaled("<svg width=\"0.333333\" height=\"0.666667\">"))
        expect("svg size", outerSVGSize(of: svg).map { [$0.width, $0.height] } == [97.5, 26])
        // No size (the display size removed): nothing changes.
        let sizeless = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"><rect width=\"10\" height=\"10\"/></svg>"
        expect("svg without a size", scaledSVG(sizeless, by: 3) == .scaled(sizeless))
        expect("svg without a size has none", outerSVGSize(of: sizeless) == nil)
        // A unit or a percentage is not a plain number.
        expect("svg with a unit", scaledSVG("<svg width=\"10pt\" height=\"10\">", by: 3) == .unreadable)
        expect("svg with a percentage", scaledSVG("<svg width=\"100%\" height=\"10\">", by: 3) == .unreadable)
        expect("no svg", scaledSVG("<html/>", by: 3) == .unreadable)
        expect("svg too large", scaledSVG("<svg width=\"1e38\" height=\"1\">", by: 10) == .tooLarge)
        expect("svg number", svgNumberString(360) == "360" && svgNumberString(0.5) == "0.5" && svgNumberString(-0.0000001) == "-1e-07"
               && svgNumberString(0.000123456789) == "0.000123457" && svgNumberString(0.0012345) == "0.001234")

        if failures > 0 { exit(1) }
        print("OK")
    }
}
'''
    with tempfile.TemporaryDirectory(prefix='vector-scale-units-') as directory:
        path = Path(directory)
        (path / 'Test.swift').write_text(code)
        subprocess.run(['xcrun', 'swiftc', '-parse-as-library', str(path / 'Test.swift'), '-o', str(path / 'test')],
                       check=True)
        result = subprocess.run([str(path / 'test')], capture_output=True, text=True)
        print(result.stdout, end='')
        print(result.stderr, end='', file=sys.stderr)
        status = result.returncode
        if shutil.which('gs'):
            status = scale_pdf(path) or status
        else:
            print('SKIP the PDF scaling (no gs on PATH)')
        return status


SCALE_HARNESS = r'''import Quartz
let maximumScaledPDFSide = 838_860.0
let minimumScaledPDFSide = 0.1
enum VectorScaleError { case tooSmallPDF(String) }
extension String {
    var pathExtension: String { (self as NSString).pathExtension }
    func appendingPathComponent(_ a: String) -> String { (self as NSString).appendingPathComponent(a) }
    func quotingWithDoubleQuotations() -> String { "\"" + self + "\"" }
}
final class Controller {
    var errors = [String]()
    func showImageSizeError() { errors.append("size") }
    func showVectorScaleError(_ error: VectorScaleError) { errors.append("small") }
    func showExecError(_ command: String) { errors.append("exec") }
    func showFileGenerationError(_ path: String) { errors.append("file") }
    func appendOutputAndScroll(_ text: String, quiet: Bool) {}
    func execCommand(_ command: String, atDirectory path: String, withArguments arguments: [String], quiet: Bool) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", ([command] + arguments).joined(separator: " ") + " >/dev/null 2>&1"]
        process.currentDirectoryURL = URL(fileURLWithPath: path)
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
final class Shell {
    let workingDirectory: String
    init(_ directory: String) { workingDirectory = directory }
    let fileManager = FileManager.default
    let tempFileBaseName = "temp"
    var leaveTextFlag = true
    var keepsText = true
    let scale = 3.0
    let scaleText = "3.0"
    let quietFlag = true
    let gsPath = "gs"
    let controller: Controller? = Controller()
    func showTextMayDiffer() {}
'''


def scale_pdf(path):
    """Builds scalePDF with a controller that runs the commands, and checks the pages it scales."""
    from pypdf import PdfReader, PdfWriter
    from pypdf.generic import DecodedStreamObject, DictionaryObject, FloatObject, NameObject, RectangleObject
    converter = (ROOT / 'Sources/Converter/Converter.swift').read_text()
    start = converter.index('    private func scalePDF(')
    method = converter[start:converter.index('\n    }\n', start) + 7].replace('private func', 'func')
    code = SCALE_HARNESS + method + '''}
let shell = Shell(CommandLine.arguments[1])
shell.leaveTextFlag = CommandLine.arguments[3] != "outline"
shell.keepsText = CommandLine.arguments[3] == "text"
let ok = shell.scalePDF(atPath: CommandLine.arguments[1] + "/" + CommandLine.arguments[2], outputPath: "out.pdf")
print(ok ? "OK" : "FAILED \\(shell.controller!.errors)")
'''
    (path / 'main.swift').write_text(code)
    subprocess.run(['xcrun', 'swiftc', str(path / 'main.swift'), str(ROOT / 'Sources/Extensions/PDF/PDFPageCopier.swift'),
                    '-o', str(path / 'scale')], check=True)

    failures = []
    media, crop = [-50, -40, 250, 160], [-30, -20, 230, 140]
    drawn = [-20, -10, 200, 120]  # the union of the two rectangles; the text is inside it

    def shown(rotation):
        """What is drawn, on the page shown at the actual size: the CropBox turned clockwise."""
        x0, y0, x1, y1 = crop
        corners = [(drawn[0], drawn[1]), (drawn[2], drawn[3])]
        turn = {0: lambda x, y: (x - x0, y - y0), 90: lambda x, y: (y - y0, x1 - x),
                180: lambda x, y: (x1 - x, y1 - y), 270: lambda x, y: (y1 - y, x - x0)}[rotation]
        points = [turn(x, y) for x, y in corners]
        return [min(p[0] for p in points), min(p[1] for p in points), max(p[0] for p in points), max(p[1] for p in points)]

    for rotation in (0, 90, 180, 270):
        # The text kept (without Ghostscript), as Ghostscript writes a page that cannot be copied, and outlined.
        for text in ('text', 'ghostscript', 'outline'):
            writer = PdfWriter()
            page = writer.add_blank_page(100, 100)
            page.mediabox = RectangleObject(media)
            page.cropbox = RectangleObject(crop)
            if rotation:
                page.rotation = rotation
            stream = DecodedStreamObject()
            stream.set_data(b'1 0 0 rg -20 -10 100 50 re f BT /F1 12 Tf 10 80 Td (ScaleMe) Tj ET '
                            b'/GS1 gs 0 0 1 rg 120 60 80 60 re f')
            page[NameObject('/Contents')] = writer._add_object(stream)
            font = DictionaryObject({NameObject('/Type'): NameObject('/Font'), NameObject('/Subtype'): NameObject('/Type1'),
                                     NameObject('/BaseFont'): NameObject('/Helvetica')})
            state = DictionaryObject({NameObject('/Type'): NameObject('/ExtGState'), NameObject('/ca'): FloatObject(0.5)})
            page[NameObject('/Resources')] = DictionaryObject({
                NameObject('/Font'): DictionaryObject({NameObject('/F1'): font}),
                NameObject('/ExtGState'): DictionaryObject({NameObject('/GS1'): state})})
            name = f'page-{rotation}-{text}.pdf'
            writer.write(path / name)
            result = subprocess.run([str(path / 'scale'), str(path), name, text], capture_output=True, text=True)
            label = f'rotation {rotation}, {text}'
            if result.stdout.strip() != 'OK':
                failures.append(f'{label}: {result.stdout}{result.stderr}')
                continue
            scaled = PdfReader(path / name).pages[0]
            width, height = crop[2] - crop[0], crop[3] - crop[1]
            if rotation in (90, 270):
                width, height = height, width
            box = [float(v) for v in scaled.mediabox]
            if box != [0, 0, 3 * width, 3 * height] or [float(v) for v in scaled.cropbox] != box:
                failures.append(f'{label}: the page is {box}, not 3 times the page shown {width} x {height}')
            if scaled.get('/Rotate', 0) != 0:
                failures.append(f'{label}: /Rotate is left: {scaled.get("/Rotate")}')
            bbox = subprocess.run(['gs', '-q', '-dNOPAUSE', '-dBATCH', '-sDEVICE=bbox', str(path / name)],
                                  capture_output=True, text=True).stderr
            match = re.search(r'%%HiResBoundingBox: ([-\d.]+) ([-\d.]+) ([-\d.]+) ([-\d.]+)', bbox)
            wanted = [3 * v for v in shown(rotation)]
            got = [float(v) for v in match.groups()] if match else None
            if not got or any(abs(a - b) > 1.5 for a, b in zip(got, wanted)):
                failures.append(f'{label}: drawn at {got}, not {wanted}')
            if text != 'outline' and 'ScaleMe' not in scaled.extract_text():
                failures.append(f'{label}: the text is not kept: {scaled.extract_text()!r}')
            resources = scaled['/Resources']
            if text == 'text':
                # The page is drawn as a form.
                resources = resources['/XObject']['/Page']['/Resources']
            states = resources.get('/ExtGState', {})
            if not any(abs(float(s.get_object().get('/ca', 1)) - 0.5) < 0.01 for s in states.values()):
                failures.append(f'{label}: the transparency is not kept: {states}')

    # A CropBox outside the MediaBox: the whole page.
    writer = PdfWriter()
    page = writer.add_blank_page(200, 100)
    page.cropbox = RectangleObject([500, 500, 600, 600])
    writer.write(path / 'outside.pdf')
    result = subprocess.run([str(path / 'scale'), str(path), 'outside.pdf', 'text'], capture_output=True, text=True)
    box = [float(v) for v in PdfReader(path / 'outside.pdf').pages[0].mediabox]
    if result.stdout.strip() != 'OK' or box != [0, 0, 600, 300]:
        failures.append(f'a CropBox outside the MediaBox: {result.stdout} {box}')

    for failure in failures:
        print('FAIL ' + failure)
    if not failures:
        print('OK (PDF scaling)')
    return 1 if failures else 0


if __name__ == '__main__':
    sys.exit(main())
