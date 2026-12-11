import Foundation

// Checks CompileErrorLocator (Go to Error, issue #81). Run through tests/test_compile_error_locator.py.
// With arguments (preamble file, body file, raw output file) it prints the targets of a real compilation instead.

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
if arguments.count == 4 {
    let preamble = try! String(contentsOfFile: arguments[1], encoding: .utf8)
    let body = try! String(contentsOfFile: arguments[2], encoding: .utf8)
    let output = ConsoleOutputDecoder.displayString(try! Data(contentsOf: URL(fileURLWithPath: arguments[3])), encoding: .utf8)
    let source = L.composedSource(preamble: preamble, body: body).replacingOccurrences(of: "\u{00A5}", with: "\\")
    for target in L.targets(inOutput: output, preamble: preamble, body: body, sources: [source]) {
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

// Reading the output.
let output = """
This is e-upTeX
(./temp1-AB.tex
! Undefined control sequence.
l.5 second \\foo
                 here
> \\bar=macro:
->x.
l.4 \\show\\bar

! Undefined control sequence.
l.5 second \\foo
                 here
! Emergency stop.
<*> ./temp1-AB.tex

./temp1-AB.tex:6: Missing $ inserted.
<inserted text>
                $
l.6 third

! LaTeX Error: Something.
l.2 ...ery long line cut at the left side of the error
"""
let errors = L.errors(inOutput: output)
check(errors == [L.OutputError(line: 5, context: "second \\foo"),
                 L.OutputError(line: 6, context: "third"),
                 L.OutputError(line: 2, context: "ery long line cut at the left side of the error")],
      "errors read: \(errors)")
check(L.errors(inOutput: "l.3 \\show\\x\n") == [], "an l. line without an error is not one")
check(L.errors(inOutput: "! Error.\nl.3\n") == [L.OutputError(line: 3, context: "")], "l.N with no text")
check(L.errors(inOutput: "! Error.\nl.3 ...\u{FFFD}\u{FFFD}abc\n") == [L.OutputError(line: 3, context: "abc")],
      "a character cut by ... is dropped")
check(L.errors(inOutput: "! Error.\nl.12a\n") == [], "l. needs a number and a space")

// Checking the text of the line.
let source = L.composedSource(preamble: preamble, body: body)
check(L.contextMatches("second \\foo", line: 5, sources: [source]), "the text is in its line")
check(!L.contextMatches("second \\foo", line: 4, sources: [source]), "not in another line")
check(L.contextMatches("second\\foo", line: 5, sources: [source]), "spaces do not count")
check(L.contextMatches("", line: 5, sources: [source]), "no text: the line number alone")
check(!L.contextMatches("", line: 99, sources: [source]), "no text past the file")
check(L.contextMatches("a^^Ib", line: 1, sources: ["a\tb"]), "^^I is a tab")
check(L.contextMatches("x^^5cy", line: 1, sources: ["x\\y"]), "^^5c is a backslash")
check(L.contextMatches("\\UTF{20B9F}", line: 1, sources: ["\u{20B9F}", "\\UTF{20B9F}"]), "the \\UTF form of the file")

// A style file's error with the same line number is not taken for the body's.
let styleOutput = "(/texmf/tex/latex/foo/foo.sty\n! Package foo Error: Bad.\nl.5 \\PackageError{foo}{Bad}{}\n"
check(L.targets(inOutput: styleOutput, preamble: preamble, body: body, sources: [source]) == [],
      "an error in a style file is not in the input")
let targets = L.targets(inOutput: output, preamble: preamble, body: body, sources: [source])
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
let shortened = L.selection(for: L.Target(field: .body, place: .line(9), context: "x"), in: "abc")
check(shortened == NSRange(location: 3, length: 0), "a line the text no longer has: the end")
let end = L.selection(for: L.Target(field: .preamble, place: .end, context: ""), in: "abc\n")
check(end == NSRange(location: 4, length: 0), "the end place: the end of the text")

print("PASS: CompileErrorLocator")
