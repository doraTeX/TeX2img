import Foundation

// Checks CompileErrorLocator (Go to Error, issue #81). Run through tests/test_compile_error_locator.py.
// With arguments (preamble file, body file, raw output file, TeX's working folder) it prints the targets of a real compilation instead.

func check(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

typealias L = CompileErrorLocator

func describe(_ target: L.Target) -> String {
    let field = target.field == .preamble ? "preamble" : "body"
    switch target.place {
    case .line(let n): return "\(field):\(n)"
    case .end: return "\(field):end"
    }
}

let arguments = CommandLine.arguments
if arguments.count == 5 {
    let preamble = try! String(contentsOfFile: arguments[1], encoding: .utf8)
    let body = try! String(contentsOfFile: arguments[2], encoding: .utf8)
    let output = ConsoleOutputDecoder.displayString(try! Data(contentsOf: URL(fileURLWithPath: arguments[3])), encoding: .utf8)
    let source = L.composedSource(preamble: preamble, body: body).replacingOccurrences(of: "\u{00A5}", with: "\\")
    let input = L.Input(preamble: preamble, body: body, sources: [source])
    var reader = L.OutputReader(workingDirectory: arguments[4]) {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: $0, isDirectory: &isDirectory) && !isDirectory.boolValue
    }
    reader.append(output)
    for target in L.targets(for: reader.errorsSoFar(), input: input) {
        let text = target.field == .preamble ? preamble : body
        let range = L.selection(for: target, in: text)
        print("\(describe(target))\t\((text as NSString).substring(with: range))")
    }
    exit(0)
}

// Lines as TeX reads them.
check(L.lines(of: "a\nb\r\nc\rd") == ["a", "b", "c", "d"], "\\n, \\r\\n and \\r end lines")
check(L.lines(of: "a\u{2028}b\u{0085}c") == ["a\u{2028}b\u{0085}c"], "U+2028 and NEL do not end a line")
check(L.lines(of: "") == [""], "an empty text is one line")
check(L.lines(of: "a\n") == ["a", ""], "a text ending with a line ending has an empty last line")

// The file Converter compiles: the test also reads Converter.swift for the same format.
check(L.composedSource(preamble: "P1\nP2", body: "B1") == "P1\nP2\n\\begin{document}\nB1\n\\end{document}", "composed source")

// Places: preamble of 2 lines, body of 3 lines.
let preamble = "\\documentclass{article}\n\\usepackage{amsmath}"
let body = "first\nsecond \\foo here\nthird"
check(L.place(ofLine: 1, preamble: preamble, body: body)! == (.preamble, .line(1)), "line 1 is in the preamble")
check(L.place(ofLine: 2, preamble: preamble, body: body)! == (.preamble, .line(2)), "line 2 is in the preamble")
check(L.place(ofLine: 3, preamble: preamble, body: body)! == (.preamble, .end), "\\begin{document} is the end of the preamble")
check(L.place(ofLine: 4, preamble: preamble, body: body)! == (.body, .line(1)), "line 4 is body line 1")
check(L.place(ofLine: 6, preamble: preamble, body: body)! == (.body, .line(3)), "line 6 is body line 3")
check(L.place(ofLine: 7, preamble: preamble, body: body)! == (.body, .end), "\\end{document} is the end of the body")
check(L.place(ofLine: 8, preamble: preamble, body: body) == nil, "past the file")
check(L.place(ofLine: 0, preamble: preamble, body: body) == nil, "line 0")
check(L.place(ofLine: 1, preamble: "", body: "x")! == (.preamble, .line(1)), "an empty preamble is one line")
check(L.place(ofLine: 3, preamble: "", body: "x")! == (.body, .line(1)), "body after an empty preamble")
check(L.place(ofLine: 4, preamble: "a\r\nb", body: "x\ry")! == (.body, .line(1)), "CR LF and CR count as TeX counts them")

check(L.place(ofLine: 3, preamble: "a\r", body: "x")! == (.body, .line(1)),
      "a CR at the end of the preamble and the LF after it end one line")
check(L.place(ofLine: 2, preamble: "a\r", body: "x")! == (.preamble, .end), "\\begin{document} after a final CR")
check(L.place(ofLine: 3, preamble: "a\n", body: "x")! == (.preamble, .end), "a final LF gives an empty preamble line")
check(L.place(ofLine: 2, preamble: "a\n", body: "x")! == (.preamble, .line(2)), "the empty last line of the preamble")
check(L.place(ofLine: 5, preamble: "a", body: "x\ry\r")! == (.body, .end), "\\end{document} after a final CR of the body")

// Reading the output: errors at depth 1 (the compiled file) only.
let output = """
$ export PATH=$PATH:/Library/TeX/texbin;uplatex -interaction=nonstopmode "/tmp/temp1-AB.tex"
This is e-upTeX, Version 3.141592653 (TeX Live 2024) (preloaded format=uplatex)
(/tmp/temp1-AB.tex
(/texmf/article.cls
Document Class: article (Standard LaTeX document class)
(/texmf/size10.clo))
! Undefined control sequence.
l.5 second \\foo
                 here(
> \\bar=macro:
->x(.
l.4 \\show\\bar

Overfull \\hbox (5.0pt too wide) in paragraph at lines 4--5
[]\\OT1/cmr/m/n/10 (unbalanced
(./child.tex
! Undefined control sequence.
l.2 \\childError
                (
)
! Undefined control sequence.
l.5 second \\foo
                 here(
! Extra ), or forgotten $.
<recently read> )

l.6 third)

./temp1-AB.tex:6: Missing $ inserted.
<inserted text>
                $
l.6 third

! LaTeX Error: Something.

See the LaTeX manual or LaTeX Companion for explanation.
Type  H <return>  for immediate help.
 ...

l.2 ...ery long line cut at the left side of the error
                                                       (
! Emergency stop.
<*> /tmp/temp1-AB.tex

$ export PATH=$PATH;uplatex -interaction=nonstopmode "/tmp/temp1-AB.tex"
> \\relax=\\relax.
l.1 \\show\\relax

(/tmp/temp1-AB.tex
! Undefined control sequence.
l.3 value:42: \\badOne
                     (
! Undefined control sequence.
l.7 abc\u{2028}\\badTwo

"""
let errors = L.errors(inOutput: output)
check(errors == [L.OutputError(line: 5, context: "second \\foo"),
                 L.OutputError(line: 6, context: "third)"),
                 L.OutputError(line: 6, context: "third"),
                 L.OutputError(line: 2, context: "ery long line cut at the left side of the error"),
                 L.OutputError(line: 3, context: "value:42: \\badOne"),
                 L.OutputError(line: 7, context: "abc\u{2028}\\badTwo")],
      "errors read: \(errors)")
check(L.errors(inOutput: "(/t.tex\nl.3 \\show\\x\n") == [L.OutputError(line: 3, context: "\\show\\x")],
      "an l. line after no \\show block is read")
check(L.errors(inOutput: "(/t.tex\n> \\x=macro:\n->a.\nl.3 \\show\\x\n") == [], "the l. line of \\show is not an error")
check(L.errors(inOutput: "(/t.tex\n! Error.\nl.3\n") == [L.OutputError(line: 3, context: "")], "l.N with no text")
check(L.errors(inOutput: "(/t.tex\n! Error.\nl.3 ...\u{FFFD}\u{FFFD}abc\n") == [L.OutputError(line: 3, context: "abc")],
      "a character cut by ... is dropped")
check(L.errors(inOutput: "(/t.tex\n! Error.\nl.12a\n") == [], "l. needs a number and a space")
check(L.errors(inOutput: "! Error.\nl.3 x\n") == [L.OutputError(line: 3, context: "x")],
      "no file seen open: the error is kept, for its text to decide")
// A file-line-error header that TeX broke in two: the l.N line still counts.
check(L.errors(inOutput: "(/very/long/path/temp.tex\n/very/long/path/temp.\ntex:3: Undefined control sequence.\nl.3 \\badOne\n")
      == [L.OutputError(line: 3, context: "\\badOne")], "a broken file-line-error header")
// Only a parenthesis followed by a path opens a file; a ")" with no file open is ignored.
let box76 = "\\OT1/cmr/m/n/10 " + String(repeating: "a", count: 60)
check(box76.utf8.count == 76, "a box line of 76 bytes")
check(L.errors(inOutput: "(/t.tex\nOverfull \\hbox (1pt too wide) detected at line 4\n\(box76)\n(./child.tex\n! E.\nl.5 \\badChild\n\n)\n! E.\nl.7 \\undefinedB\n")
      == [L.OutputError(line: 7, context: "\\undefinedB")], "only the line after a box is its contents")
check(L.errors(inOutput: "(/t.tex\nOverfull \\hbox (1pt too wide) in paragraph at lines 1--1\n[]x (\n(./b.tex\n! E.\nl.1 x\n") == [],
      "the line after a box line is counted")
check(L.errors(inOutput: "(/t.tex\nRunaway argument?\n{(abc\n! Paragraph ended before \\test was complete.\n<to be read again>\n                   \\par\nl.6\n\n! E.\nl.7 \\undefinedA\n")
      == [L.OutputError(line: 6, context: ""), L.OutputError(line: 7, context: "\\undefinedA")], "a runaway argument's parenthesis")
check(L.errors(inOutput: "(/t.tex\nMissing character: There is no ( in font nullfont!\n! E.\nl.3 \\undefinedA\n")
      == [L.OutputError(line: 3, context: "\\undefinedA")], "a missing character warning's parenthesis")
check(L.errors(inOutput: "(/t.tex (./a)b.tex\n! E.\nl.2 \\inChild\n\n)\n! E.\nl.4 \\undefinedA\n")
      == [L.OutputError(line: 4, context: "\\undefinedA")], "a file name with a )")
check(L.errors(inOutput: "(/t.tex (./a(b.tex)\n! E.\nl.4 \\undefinedA\n") == [L.OutputError(line: 4, context: "\\undefinedA")],
      "a file name with a (")
check(L.errors(inOutput: "(/t.tex (\"./child file.tex\"\n! E.\nl.4 \\badChild\n\n)\n! E.\nl.3 \\undefinedA\n")
      == [L.OutputError(line: 3, context: "\\undefinedA")], "a name in quotation marks")
check(L.errors(inOutput: "(\"/my dir/t.tex\" (./child.tex\n! E.\nl.4 \\badChild\n\n)\n! E.\nl.3 \\undefinedA\n")
      == [L.OutputError(line: 3, context: "\\undefinedA")], "the compiled file in quotation marks")
check(L.errors(inOutput: "(/t.tex [1 (./x.tex)] (./y.tex){/map/pdftex.map}\n! E.\nl.3 \\undefinedA\n")
      == [L.OutputError(line: 3, context: "\\undefinedA")], "a file closed before ] or {")
check(L.errors(inOutput: "(/x(y/t.tex\n! E.\nl.4 \\undefinedA\n") == [L.OutputError(line: 4, context: "\\undefinedA")],
      "a ( in the path of the compiled file")
check(L.errors(inOutput: "(/t.tex (/sty/a.sty (./b.tex\n! E.\nl.2 x\n\n))\n! E.\nl.3 y\n") == [L.OutputError(line: 3, context: "y")],
      "files in files")

// A file name broken by TeX at the end of a line goes on in the next.
let longStart = "(/t.tex (\"./a " + String(repeating: "b", count: 70)
check(L.errors(inOutput: "\(longStart)\nbbbbbb(c.tex\")\n! E.\nl.3 \\undefinedA\n") == [L.OutputError(line: 3, context: "\\undefinedA")],
      "a quoted name on two lines")
let unquoted = "(/t.tex (./" + String(repeating: "d", count: 79 - 11)
check(unquoted.utf8.count == 79, "a broken line is 79 bytes")
check(L.errors(inOutput: "\(unquoted)\nddd(e.tex)\n! E.\nl.3 \\undefinedA\n") == [L.OutputError(line: 3, context: "\\undefinedA")],
      "a name without quotation marks on two lines")
check(L.errors(inOutput: "(/t.tex (./short.tex\n(x\n! E.\nl.3 \\undefinedA\n") == [],
      "a name in a line that is not broken does not go on")

func errors(_ output: String, files: Set<String>) -> [L.OutputError] {
    var reader = L.OutputReader(workingDirectory: "/w") { files.contains($0) }
    reader.append(output)
    return reader.errorsSoFar()
}
check(errors("(/t.tex (./a b(c.tex)\n! E.\nl.3 \\undefinedA\n", files: ["/w/a b(c.tex"]) == [L.OutputError(line: 3, context: "\\undefinedA")],
      "a name with a space, without quotation marks: the file there")
check(errors("(/t.tex (status (./child.tex label)ok)\n! E.\nl.3 \\undefinedA\n", files: ["/w/child.tex"])
      == [L.OutputError(line: 3, context: "\\undefinedA")], "a message after a name: the file there")
check(L.errors(inOutput: "(/t.tex (status (./child.tex label)ok)\n! E.\nl.3 \\undefinedA\n") == [L.OutputError(line: 3, context: "\\undefinedA")],
      "a message after a name: no file there, the name ends at the space")
check(errors("(/t.tex (/s/x y.sty) (./c.tex)\n! E.\nl.3 \\undefinedA\n", files: ["/s/x y.sty", "/w/c.tex"])
      == [L.OutputError(line: 3, context: "\\undefinedA")], "an absolute name with a space")
check(errors("(/t.tex (~/m y.tex)\n! E.\nl.3 \\undefinedA\n", files: [("~/m y.tex" as NSString).expandingTildeInPath])
      == [L.OutputError(line: 3, context: "\\undefinedA")], "a name from ~")
check(L.errors(inOutput: "(/t.tex (./x.tex [1] (./y.tex)\n! E.\nl.3 \\inX\n") == [],
      "a space and [ end a name")

// A name ending with ")" is not taken: that ")" closes the file.
check(errors("(/t.tex (./child.tex)\n! E.\nl.2 \\undefinedA\n", files: ["/w/child.tex", "/w/child.tex)"])
      == [L.OutputError(line: 2, context: "\\undefinedA")], "a file named child.tex) is not the name")
// A line TeX broke is counted with the next: a name is looked for whole.
let p76 = String(repeating: "a", count: 76)
check("(./\(p76)".utf8.count == 79, "79 bytes")
check(errors("(/t.tex\n(./\(p76)\nb(c.tex)\n! E.\nl.2 \\undefinedA\n", files: ["/w/\(p76)", "/w/\(p76)b(c.tex"])
      == [L.OutputError(line: 2, context: "\\undefinedA")], "a name broken at 79 bytes, its first part a file too")
// A line of 79 bytes followed by a diagnostic is counted before it.
let closing = "(./x.tex" + String(repeating: " ", count: 70) + ")"
check(closing.utf8.count == 79, "79 bytes with the close")
check(errors("(/t.tex\n\(closing)\n! E.\nl.2 \\undefinedA\n", files: ["/w/x.tex"])
      == [L.OutputError(line: 2, context: "\\undefinedA")], "a long line before an error is counted first")
// The decoder moves a character TeX broke to the next line: a line of 77 bytes is joined too.
let moved = "(./" + String(repeating: "c", count: 74)
check(errors("(/t.tex\n\(moved)\n\u{3042}(d.tex)\n! E.\nl.2 \\undefinedA\n", files: ["/w/" + String(repeating: "c", count: 74) + "\u{3042}(d.tex"])
      == [L.OutputError(line: 2, context: "\\undefinedA")], "a line broken before a character")

// Read as it comes: the beginning dropped by the output window still counts, and a CR LF may come in two pieces.
var reader = L.OutputReader()
for piece in ["$ uplatex t.tex\r", "\n(/t.tex (./child", ".tex\r", "\n! E.\r\nl.2 \\inChild\r\n\r\n)\r\n! E.\r\nl.", "4 \\undefinedA"] {
    reader.append(piece)
}
check(reader.errorsSoFar() == [L.OutputError(line: 4, context: "\\undefinedA")], "pieces: \(reader.errorsSoFar())")
reader.append("\r\n\r\n! E.\nl.4 \\undefinedA\n")
check(reader.errorsSoFar() == [L.OutputError(line: 4, context: "\\undefinedA")], "the line not yet ended is read once")

// The ^^ notation.
check(L.decodingCaretNotation("^^c3^^a9x") == "\u{00E9}x", "^^ bytes from 80 on are UTF-8")
check(L.decodingCaretNotation("^^e9x") == "\u{00E9}x", "a byte that is not UTF-8 is its character")
check(L.decodingCaretNotation("a^^Ib^^5c^^M") == "a\tb\\\r", "^^I, ^^5c and ^^M")

// Checking the text of the line.
let source = L.composedSource(preamble: preamble, body: body)
let input = L.Input(preamble: preamble, body: body, sources: [source])
check(input.contextMatches("second \\foo", line: 5), "the text is in its line")
check(!input.contextMatches("second \\foo", line: 4), "not in another line")
check(input.contextMatches("second\\foo", line: 5), "spaces do not count")
check(input.contextMatches("", line: 5), "no text: the line number alone")
check(!input.contextMatches("", line: 99), "no text past the file")
check(L.Input(preamble: "a\tb", body: "", sources: ["a\tb"]).contextMatches("a^^Ib", line: 1), "^^I is a tab")
check(L.Input(preamble: "x\\y", body: "", sources: ["x\\y"]).contextMatches("x^^5cy", line: 1), "^^5c is a backslash")
check(L.Input(preamble: "\u{00E9}\\u", body: "", sources: ["\u{00E9}\\u"]).contextMatches("^^c3^^a9\\u", line: 1), "UTF-8 bytes")
check(L.Input(preamble: "^^e3x", body: "", sources: ["^^e3x"]).contextMatches("^^e3x", line: 1), "^^ written in the source")
check(L.Input(preamble: "\u{20B9F}", body: "", sources: ["\u{20B9F}", "\\UTF{20B9F}"]).contextMatches("\\UTF{20B9F}", line: 1),
      "the \\UTF form of the file")

let targets = L.targets(inOutput: output, input: input)
check(targets.map(describe) == ["body:2", "body:3"], "targets: \(targets.map(describe))")

// Selection: TeXShop's rule.
func selected(_ context: String, line: Int, in text: String) -> String {
    let range = L.selection(for: L.Target(field: .body, place: .line(line), context: context), in: text)
    return (text as NSString).substring(with: range)
}
check(selected("second \\foo", line: 2, in: body) == "second \\foo", "a text of 5 or more is selected")
check(selected("ab", line: 1, in: "xxab cdef\nz") == "ab cd", "a short text: 5 characters from it")
check(selected("ab", line: 1, in: "xxab\nz") == "xxab", "a short text near the end: the line")
check(selected("nothere", line: 1, in: "xxab\nz") == "xxab", "a text not found: the line")
check(selected("", line: 2, in: "a\r\nline two\r\n") == "line two", "the line without its CR LF")
check(selected("\\foo bar", line: 1, in: "\u{00A5}foo bar!") == "\u{00A5}foo bar", "¥ is looked for as \\")
check(selected("^^c3^^a9\\unknown", line: 1, in: "\u{00E9}\\unknown x") == "\u{00E9}\\unknown", "^^ read back")
// Generated with e + U+0301, then made é: the length found is used, in the line.
check(selected("e\u{0301}\\unknown", line: 1, in: "\u{00E9}\\unknown\nnext") == "\u{00E9}\\unknown", "a canonically equal text")
check(selected("ab", line: 1, in: "abcd\u{1F600}x") == "abcd\u{1F600}", "5 characters do not cut a surrogate pair")
let shortened = L.selection(for: L.Target(field: .body, place: .line(9), context: "x"), in: "abc")
check(shortened == NSRange(location: 3, length: 0), "a line the text no longer has: the end")
let end = L.selection(for: L.Target(field: .preamble, place: .end, context: ""), in: "abc\n")
check(end == NSRange(location: 4, length: 0), "the end place: the end of the text")

print("PASS: CompileErrorLocator")
