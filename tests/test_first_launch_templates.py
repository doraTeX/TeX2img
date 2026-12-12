#!/usr/bin/env python3
"""Checks the first launch's choice of the programs with the product's FirstLaunchTemplates and EnginePathDiscovery
(ControllerG-Extension.swift) (C2-1):

- the order of the targets for Japanese (the language code "ja", "ja-US" too) and for other languages;
- the table of the files each template reads equals the \\documentclass and \\usepackage of the templates (xcolor where
  a template reads it only when it is there, as pdfLaTeX and LaTeX + dvips + gs do, excepted);
- kpsewhich next to the engine, else next to its real file, asked once for all the files, within a time limit;
- a path that does not pass leaves its place to another path of the same file.

The engines and kpsewhich are scripts in the test's own folder. The window itself is checked on the real machine.
"""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]

MAIN = r'''
import Foundation

var failures = 0
func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL:", message); failures += 1 }
}
@main struct Main {
    static func main() {
        let templates = CommandLine.arguments[1]
        let root = (CommandLine.arguments[2] as NSString).standardizingPath
        let fm = FileManager.default

        // MARK: The order of the targets
        for (languages, expected) in [(["ja"], [3, 2, 5, 4, 1, 6]), (["ja-JP"], [3, 2, 5, 4, 1, 6]), (["ja-US", "en"], [3, 2, 5, 4, 1, 6]),
                                      (["en-JP", "ja"], [1, 6]), (["en"], [1, 6]), (["fr-FR"], [1, 6]), ([], [1, 6])] {
            check(FirstLaunchTemplates.targetTags(preferredLanguages: languages) == expected, "the targets for \(languages)")
        }
        check(FirstLaunchTemplates.programs(ofTarget: "upLaTeX + dvipdfmx") == ("uplatex", "dvipdfmx"), "upLaTeX + dvipdfmx")
        check(FirstLaunchTemplates.programs(ofTarget: "LaTeX + dvips + gs") == ("latex", "dvips"), "LaTeX + dvips + gs")
        check(FirstLaunchTemplates.programs(ofTarget: "LuaLaTeX (Japanese)") == ("lualatex", nil), "LuaLaTeX (Japanese)")
        check(FirstLaunchTemplates.programs(ofTarget: "pdfLaTeX") == ("pdflatex", nil), "pdfLaTeX")

        // MARK: The table and the templates
        let names = (try? fm.contentsOfDirectory(atPath: templates))?.filter { $0.hasSuffix(".tex") } ?? []
        check(Set(names.map { String($0.dropLast(4)) }) == Set(FirstLaunchTemplates.requiredFiles.keys), "a table entry for each template")
        let use = try! NSRegularExpression(pattern: #"^\\(documentclass|usepackage)(?:\[[^\]]*\])?\{([^}]*)\}"#, options: .anchorsMatchLines)
        for name in names {
            let text = try! String(contentsOfFile: templates + "/" + name, encoding: .utf8)
            var files = Set<String>()
            for match in use.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let kind = String(text[Range(match.range(at: 1), in: text)!])
                for file in text[Range(match.range(at: 2), in: text)!].split(separator: ",") {
                    files.insert(file.trimmingCharacters(in: .whitespaces) + (kind == "documentclass" ? ".cls" : ".sty"))
                }
            }
            let title = String(name.dropLast(4))
            check(Set(FirstLaunchTemplates.requiredFiles[title] ?? []) == files, "the table for \(title): \(files.sorted())")
            let alternatives = text.contains("\\IfFileExists{xcolor.sty}{\\usepackage{xcolor}}{\\usepackage{color}}")
            check(alternatives == (title == "pdfLaTeX" || title == "LaTeX + dvips + gs"), "\(title) reads xcolor when it is there")
            check((FirstLaunchTemplates.alternativeFiles[title] ?? []) == (alternatives ? [["xcolor.sty", "color.sty"]] : []),
                  "the alternatives of \(title)")
        }

        // MARK: kpsewhich
        func write(_ path: String, _ text: String) {
            try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o755])
        }
        let engine = "#!/bin/sh\necho 'This is pdfTeX, Version 3.141592653-2.6-1.40.28 (TeX Live 2026) (preloaded format=pdflatex)'\n"
        // Records its arguments, and finds the files whose names the folder's "found" file lists.
        let kpsewhich = "#!/bin/sh\nd=$(dirname \"$0\")\nprintf '%s\\n' \"$*\" >> \"$d/kpsewhich.log\"\n"
            + "for a in \"$@\"; do case \"$a\" in -*) ;; *) grep -qx \"$a\" \"$d/found\" 2>/dev/null && echo \"/texmf/tex/$a\" ;; esac; done\nexit 1\n"
        let a = root + "/a"
        write(a + "/pdflatex", engine)
        write(a + "/kpsewhich", kpsewhich)
        write(a + "/found", "article.cls\namsmath.sty\n")
        let files = ["article.cls", "amsmath.sty", "graphicx.sty"]
        check(FirstLaunchTemplates.check(engine: a + "/pdflatex", files: files) == .missing(["graphicx.sty"]), "the files missing")
        let asked = (try? String(contentsOfFile: a + "/kpsewhich.log", encoding: .utf8)) ?? ""
        check(asked == "-progname=pdflatex article.cls amsmath.sty graphicx.sty\n", "kpsewhich is asked once for all the files: \(asked)")
        write(a + "/found", "article.cls\namsmath.sty\ngraphicx.sty\n")
        check(FirstLaunchTemplates.check(engine: a + "/pdflatex", files: files) == .passed, "all the files found")
        // xcolor or color: one of them at least.
        let colors = [["xcolor.sty", "color.sty"]]
        check(FirstLaunchTemplates.check(engine: a + "/pdflatex", files: files, alternatives: colors) == .missing(["xcolor.sty/color.sty"]),
              "neither xcolor nor color")
        write(a + "/found", "article.cls\namsmath.sty\ngraphicx.sty\ncolor.sty\n")
        check(FirstLaunchTemplates.check(engine: a + "/pdflatex", files: files, alternatives: colors) == .passed, "color without xcolor")
        write(a + "/found", "article.cls\namsmath.sty\ngraphicx.sty\n")

        // A link without kpsewhich next to it takes the kpsewhich of its real file's folder.
        let b = root + "/b"
        try! fm.createDirectory(atPath: b, withIntermediateDirectories: true)
        try! fm.createSymbolicLink(atPath: b + "/pdflatex", withDestinationPath: a + "/pdflatex")
        check(FirstLaunchTemplates.check(engine: b + "/pdflatex", files: files) == .passed, "kpsewhich of the real file's folder")
        let c = root + "/c"
        write(c + "/pdflatex", engine)
        check(FirstLaunchTemplates.check(engine: c + "/pdflatex", files: files) == .noKpsewhich, "no kpsewhich")
        let d = root + "/d"
        write(d + "/pdflatex", engine)
        write(d + "/kpsewhich", "#!/bin/sh\nexec sleep 30\n")
        let start = Date()
        check(FirstLaunchTemplates.check(engine: d + "/pdflatex", files: files, timeout: 0.5) == .timedOut, "a kpsewhich that does not end")
        check(Date().timeIntervalSince(start) < 5, "the time limit")
        check(FirstLaunchTemplates.kpsewhichTimeout == 2, "the time limit of the first launch is 2 seconds")
        check(FirstLaunchTemplates.note(for: .missing(["article.cls"]), japanese: true) == "article.clsがありません", "the note in Japanese")
        check(FirstLaunchTemplates.note(for: .timedOut, japanese: true) == "確認できません（時間切れ）", "the note of a time-out")
        check(FirstLaunchTemplates.note(for: .noKpsewhich, japanese: true) == "確認できません（kpsewhichがありません）", "the note without kpsewhich")

        // MARK: A path that does not pass leaves its place to another path of the same file
        let e = root + "/e"
        try! fm.createDirectory(atPath: e, withIntermediateDirectories: true)
        try! fm.createSymbolicLink(atPath: e + "/pdflatex", withDestinationPath: a + "/pdflatex")
        let all = EnginePathDiscovery.candidates(program: "pdflatex", paths: [e, a]).map(\.path)
        check(all == [e + "/pdflatex"], "without a check, the paths of one file are one candidate: \(all)")
        let accepted = EnginePathDiscovery.candidates(program: "pdflatex", paths: [e, a], accepts: { !$0.hasPrefix(e + "/") }).map(\.path)
        check(accepted == [a + "/pdflatex"], "a path that does not pass leaves the place to the next: \(accepted)")
        var askedPaths = [String]()
        let first = EnginePathDiscovery.candidates(program: "pdflatex", paths: [e, a], accepts: { askedPaths.append($0); return true }).map(\.path)
        check(first == [e + "/pdflatex"] && askedPaths == [e + "/pdflatex", a + "/pdflatex"],
              "every path is checked before the paths of one file are one candidate: \(first) \(askedPaths)")
        let none = EnginePathDiscovery.candidates(program: "pdflatex", paths: [e, a], accepts: { _ in false })
        check(none.isEmpty, "no path passes")
        var noted = EnginePathDiscovery.Candidate(path: "/x/pdflatex", version: "3.14", year: 2026)
        noted.note = "article.cls not found"
        check(noted.label == "TeX Live 2026 3.14 — article.cls not found — /x/pdflatex", "the note comes before the path: \(noted.label)")

        print(failures == 0 ? "PASS: first launch templates" : "\(failures) failures")
        exit(failures == 0 ? 0 : 1)
    }
}
'''

with tempfile.TemporaryDirectory(prefix='tex2img-first-launch-') as tmp:
    root = Path(tmp).resolve()
    (root / 'main.swift').write_text(MAIN)
    build = subprocess.run(['xcrun', 'swiftc', '-parse-as-library', str(ROOT / 'Sources/Controllers/ControllerG-Extension.swift'),
                            str(root / 'main.swift'), '-o', str(root / 'test')], capture_output=True, text=True)
    if build.returncode:
        sys.stderr.write(build.stdout + build.stderr)
        sys.exit(1)
    fixtures = root / 'fixtures'
    fixtures.mkdir()
    result = subprocess.run([str(root / 'test'), str(ROOT / 'Resources/Templates'), str(fixtures)], capture_output=True,
                            text=True, timeout=120, env=dict(os.environ, TMPDIR=str(root), PATH='/usr/bin:/bin'))
    sys.stdout.write(result.stdout)
    sys.stderr.write(result.stderr)
    sys.exit(result.returncode)
