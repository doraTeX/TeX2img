#!/usr/bin/env python3
"""Builds Character Info off screen in English and Japanese and checks what it shows (tests/GlyphPopoverRegression.swift):
names from ICU (corrected names, control characters, private use and unassigned code points), variation sequences
and emoji modifiers, the code points of a character made of several (scrolling, at most 64), what can be copied, glyphs
whole in their box and long sequences by how they begin, the counts and first code points of several characters with
their plural forms, the lines of a selection read only around it, the credits of the first Character Info, and the layout
in light and dark appearance.

Usage: python3 tests/test_glyph_popover.py [--images DIR] [--mutation NAME | --all-mutations]
  --images DIR      also write the popovers, light and dark, as PNG files
  --mutation NAME   check that the test fails with a known mistake in the product code
No window is shown; the tool runs with a HOME and TMPDIR of its own.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import defaults_guard  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONTROLLER = "Sources/Controllers/MyGlyphPopoverController.swift"
SOURCES = [
    CONTROLLER,
    "Sources/NSString/NSString-Unicode.swift",
    "Sources/NSString/NSString-Extension.swift",
    "Sources/Extensions/Foundation/String-Extension.swift",
]

# Mistakes the test must catch: name, (old, new) in the controller.
MUTATIONS = {
    # A character of several code points shows its text as a name again, without the gray label around it.
    "no-tag": ("var parts: [NSView] = [described ? name : tag(around: name)]", "var parts: [NSView] = [name]"),
    # Control characters lose their names: TAB is "<control-0009>".
    "no-control-names": ('    if let pictureName, pictureName.hasPrefix("SYMBOL FOR ") { return String(pictureName.dropFirst("SYMBOL FOR ".count)) }\n', ""),
    # C1 controls are "Unknown" instead of ICU's label.
    "no-c1-label": ("    if generalCategory(c) == Int32(U_CONTROL_CHAR.rawValue) { return icuName(c, U_EXTENDED_CHAR_NAME) }\n", ""),
    # The misspelled original name of U+FE18 ("BRAKCET") instead of its correction.
    "no-correction": ("icuName(c, U_CHAR_NAME_ALIAS) ?? icuName(c, U_UNICODE_CHAR_NAME)", "icuName(c, U_UNICODE_CHAR_NAME)"),
    # A variation sequence is taken for a character of several code points.
    "no-variant": ("let modifier = codePoints.count == 2 ? modifierDescription(codePoints[0], codePoints[1]) : nil", "let modifier: String? = nil"),
    # A skin tone after anything is taken for the tone of what comes before it.
    "tone-after-anything": ("hasBinaryProperty(c, emojiModifierProperty) && hasBinaryProperty(base, emojiModifierBaseProperty)",
                            "hasBinaryProperty(c, emojiModifierProperty)"),
    # The box of a glyph follows the line height only: stacked marks are cut off.
    "ink-ignored": ("    return (inked ? typographic.union(ink) : typographic, inked)", "    return (typographic, inked)"),
    # The box takes a size rounded up as it is, a point larger than the largest box at times.
    "box-unbounded": ("boxSize = NSSize(width: min(maximum, max(minimum, ceil(covered.width) + 2 * Info.glyphPadding)),\n"
                      "                         height: min(maximum, max(minimum, ceil(covered.height) + 2 * Info.glyphPadding)))",
                      "boxSize = NSSize(width: max(minimum, ceil(covered.width) + 2 * Info.glyphPadding),\n"
                      "                         height: max(minimum, ceil(covered.height) + 2 * Info.glyphPadding))"),
    # A long sequence is drawn whole, cut off by its box, instead of how it begins.
    "no-beginning": ("            for beginning in beginningTexts(character) {", "            for beginning in [NSString]() {"),
    # Only what comes before the first joiner is tried: a thumb with 800 skin tones is drawn with all of them, cut off.
    "longest-beginning-only": ("    for end in ends where end > 0", "    for end in ends.prefix(1) where end > 0"),
    # A beginning is made smaller than the readable size: a thumb with 800 skin tones at a fraction of a point.
    "tiny-beginning": ("pointSize: pointSize, beginning: true), room: room, smallest: smallest)",
                       "pointSize: pointSize, beginning: true), room: room, smallest: 1)"),
    # A glyph too large for its box draws beyond it.
    "no-clip": ("        context.clip(to: bounds)\n", ""),
    # The beginnings are cut from what is drawn, after the dotted circle before a mark: 40 vowel signs become "◌…".
    "beginning-of-drawn": ("for beginning in beginningTexts(character) {", "for beginning in beginningTexts(drawnText(character).text as NSString) {"),
    # A first code point is cut from what says how it is drawn: a keycap becomes "1…", a heart with emoji style "❤…".
    "unstyled-beginning": ("NSMaxRange(text.rangeOfComposedCharacterSequence(at: 0)) : 0, styled, firstCodePoint]",
                           "NSMaxRange(text.rangeOfComposedCharacterSequence(at: 0)) : 0, 0, firstCodePoint]"),
    # A beginning with no ink of its own is not drawn as a dotted square: a joiner before vowel signs shows "…" alone.
    "beginning-not-squared": ("    if text.isEmpty || drawsNothing(glyphString(text, pointSize: pointSize, color: color)) {",
                              "    if !beginning && (text.isEmpty || drawsNothing(glyphString(text, pointSize: pointSize, color: color))) {"),
    # A beginning is drawn in the color of text whatever it is: the symbol for SPACE as dark as a glyph.
    "beginning-one-color": ("    var color: NSColor = drawn.pictured ? .secondaryLabelColor : .labelColor",
                            "    var color: NSColor = drawn.pictured && !beginning ? .secondaryLabelColor : .labelColor"),
    # The first joiner is searched for by characters, which finds none after an emoji with a skin tone: "👩…".
    "joiner-by-characters": ('text.range(of: "\\u{200D}", options: .literal)', 'text.range(of: "\\u{200D}")'),
    # Whether a sequence is shortened is told by the estimate on the way down, before the readable size itself is
    # measured: copyright and 11 hearts, which fit at 9 points, become "©…".
    "estimate-only": ("        pointSize = max(smallest, pointSize * room / largest * (round > 0 ? 0.95 : 1))\n",
                      "        if pointSize * room / largest * (round > 0 ? 0.95 : 1) < smallest { break }\n"
                      "        pointSize = pointSize * room / largest * (round > 0 ? 0.95 : 1)\n"),
    # The glyph is not drawn at all.
    "no-draw": ("        CTLineDraw(line, context)\n", ""),
    # A character without ink of its own (a joiner, EM SPACE) leaves its box empty.
    "empty-box": ("    if text.isEmpty || drawsNothing(glyphString(text, pointSize: pointSize, color: color)) {", "    if text.isEmpty {"),
    # The surrogates of a code point cannot be copied.
    "surrogates-not-copyable": ('line.append(infoCopyable(infoLabel(surrogates, font: Info.codeFont, color: .secondaryLabelColor, identifier: prefix + "surrogates")))',
                                'line.append(infoLabel(surrogates, font: Info.codeFont, color: .secondaryLabelColor, identifier: prefix + "surrogates"))'),
    # A block name switched to the name of Unicode is translated again when its code point is closed and opened.
    "forget-switched-block": ("                if unicode { setInfoText(value, englishBlock, width: valueWidth) }\n", ""),
    # The tooltip of a block name stays the name of Unicode after a click.
    "tooltip-unchanged": ("        field.toolTip = unicode ? names.translation : names.unicode\n", ""),
    # Closing one code point closes them all.
    "close-all": ("            openCodePoints.remove(index)", "            openCodePoints.removeAll()"),
    # A character of many code points lists more than the first 64 (one more: all of them would take minutes to build).
    "no-row-limit": ("let cut = total > Info.codePointsShown\n", "let cut = total > Info.codePointsShown + 1\n"),
    # The last row of a long character does not count the code points left out.
    "more-uncounted": ("infoLabel(moreCodePointsText(total - Info.codePointsShown), font:", 'infoLabel("\\u{2026}", font:'),
    # The list of one character grows with its rows instead of scrolling.
    "list-never-scrolls": ("min(ceil(size.height), Info.codePointRowsMaximumHeight)", "ceil(size.height)"),
    # Several characters list every code point of the selection.
    "several-unlimited": ("firstCodePoints(text, ranges, limit: Info.codePointsShown)", "firstCodePoints(text, ranges, limit: Int.max)"),
    # The code points of several characters break into lines anywhere.
    "break-anywhere": ("        codePointStarts.contains(charIndex)\n", "        true\n"),
    # The lines of the selection forget a CR LF that ends just at a range: they differ from those numbered from the start.
    "nearby-crlf": ("        var ends = previous == 0x0D && text.character(at: from) == 0x0A ? 1 : 0\n", "        var ends = 0\n"),
    # The lines of the selection are numbered from the start of the text again, which reads the text before it.
    "lines-from-start": ("        var point = firstRange.location\n", "        var point = 0\n"),
    # A range that starts before the end of an earlier one is taken to start on the line where that one ends.
    "overlap-steps-back": ("                firstLine = line - linesBetween(text, from: first, to: point)\n", "                firstLine = line\n"),
    # The plural rules of the language are not used.
    "no-plurals": ("    return String(format: countsFormat, locale: countsLocale(),", '    return String(format: "\\(countsFormat)", locale: countsLocale(),'),
}


def credits_name_the_origin():
    """The credits name CEGlyphPopoverController by 1024jp, on which the first Character Info was based (TeXShop 8ffe38bee)."""
    credits = open(os.path.join(ROOT, "Resources/Credits.rtf"), encoding="utf-8").read()
    if "CEGlyphPopoverController" in credits and "1024jp" in credits:
        return True
    print("FAIL: the credits do not name CEGlyphPopoverController by 1024jp")
    return False


def build(work, mutation):
    sources = [os.path.join(ROOT, s) for s in SOURCES]
    if mutation:
        old, new = MUTATIONS[mutation]
        text = open(os.path.join(ROOT, CONTROLLER), encoding="utf-8").read()
        if text.count(old) != 1:
            sys.exit(f"BROKEN: mutation {mutation} does not match the controller once")
        mutated = os.path.join(work, "MyGlyphPopoverController.swift")
        with open(mutated, "w", encoding="utf-8") as f:
            f.write(text.replace(old, new))
        sources[0] = mutated
    binary_dir = os.path.join(work, "bin")
    os.makedirs(binary_dir)
    name = defaults_guard.unique_tool_name("glyph-popover")
    binary = os.path.join(binary_dir, name)
    main_file = os.path.join(work, "main.swift")
    shutil.copy(os.path.join(ROOT, "tests/GlyphPopoverRegression.swift"), main_file)
    built = subprocess.run(["xcrun", "swiftc", "-import-objc-header", os.path.join(ROOT, "Sources/Core/Bridging-Header-G.h"),
                            *sources, main_file, "-licucore", "-o", binary], capture_output=True, text=True)
    if built.returncode:
        sys.exit("BROKEN: the probe did not compile:\n" + built.stderr[-3000:])
    # Bundle.main of a command-line tool is its directory: give it the localizations.
    for language in ("en", "ja"):
        shutil.copytree(os.path.join(ROOT, f"Resources/{language}.lproj"), os.path.join(binary_dir, f"{language}.lproj"),
                        ignore=shutil.ignore_patterns("*.xib"))
    return name, binary


def run(work, binary, output, images):
    home = os.path.join(work, "home")
    tmp = os.path.join(work, "tmp")
    os.makedirs(os.path.join(home, "Library/Preferences"), exist_ok=True)
    os.makedirs(tmp, exist_ok=True)
    env = dict(os.environ, HOME=home, CFFIXED_USER_HOME=home, TMPDIR=tmp + "/")
    lines = []
    failed = False
    for language in ("en", "ja"):
        result = subprocess.run([binary, output, language, *(["--images"] if images else []), "-AppleLanguages", f"({language})"],
                                capture_output=True, text=True, timeout=600, env=env)
        sys.stdout.write(result.stdout)
        sys.stderr.write(result.stderr[-3000:])
        lines += [line for line in result.stdout.splitlines() if line.startswith("FAIL")]
        if result.returncode:
            if not lines:
                sys.exit(f"BROKEN: the probe ended with status {result.returncode} without a failed check")
            failed = True
    return failed, lines


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--images")
    parser.add_argument("--mutation", choices=sorted(MUTATIONS))
    parser.add_argument("--all-mutations", action="store_true")
    args = parser.parse_args()
    if args.all_mutations:
        status = 0
        for mutation in sorted(MUTATIONS):
            result = subprocess.run([sys.executable, os.path.abspath(__file__), "--mutation", mutation], capture_output=True, text=True)
            print(result.stdout.splitlines()[-1] if result.stdout.strip() else result.stderr[-500:])
            status |= result.returncode
        return status
    work = tempfile.mkdtemp(prefix="tex2img-glyph-")
    try:
        output = os.path.abspath(args.images) if args.images else os.path.join(work, "images")
        os.makedirs(output, exist_ok=True)
        if not args.mutation and not credits_name_the_origin():
            return 1
        name, binary = build(work, args.mutation)
        failed, lines = run(work, binary, output, bool(args.images))
        if defaults_guard.check_untouched(name):
            return 1
        if args.mutation:
            if not failed:
                print(f"FAIL: mutation {args.mutation} was not detected")
                return 1
            print(f"PASS: detected mutation {args.mutation}: {lines[0]}")
            return 0
        if failed:
            return 1
        if args.images:
            print("Images:", output)
        return 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
