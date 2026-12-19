#!/usr/bin/env python3
"""Checks the default source font (SF Mono), what stands in for it, saved fonts and their sizes, the name Settings
shows, and that Settings has Restore Default beside the font, which gives SF Mono at 13 points and is dimmed when the
font is that already (TeXShop 6.01). No window is shown.
With --mutations, checks that broken versions fail."""
import os
import re
import shutil
import subprocess
import sys
import tempfile

import defaults_guard

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "Sources/Utility/SourceFont.swift")
CONTROLLER = os.path.join(ROOT, "Sources/Controllers/ControllerG.swift")
SETTINGS = os.path.join(ROOT, "Sources/Settings/ControllerG+Settings.swift")


def run_probe(source_text):
    work = tempfile.mkdtemp(prefix="tex2img-source-font-")
    try:
        source = os.path.join(work, "SourceFont.swift")
        with open(source, "w") as f:
            f.write(source_text)
        main_file = os.path.join(work, "main.swift")
        shutil.copy(os.path.join(ROOT, "tests/SourceFontRegression.swift"), main_file)
        name = defaults_guard.unique_tool_name("source-font")
        binary = os.path.join(work, name)
        subprocess.run(["xcrun", "swiftc", "-module-name", "TeX2img", source, main_file, "-o", binary], check=True)
        home = os.path.join(work, "home")
        os.makedirs(home)
        env = dict(os.environ, CFFIXED_USER_HOME=home, HOME=home, TMPDIR=work + "/")
        out = subprocess.run([binary], env=env, capture_output=True, text=True)
        return out.returncode or defaults_guard.check_untouched(name), out.stdout + out.stderr
    finally:
        shutil.rmtree(work, ignore_errors=True)


def structure(controller, settings):
    """The failures in how the app uses SourceFont."""
    problems = []
    if not re.search(r'makeButton\(label\("Restore Default"\), target: self, action: #selector\(restoreDefaultSourceFont\(_:\)\)\)', settings):
        problems.append("Settings has no Restore Default button for the font")
    if "SettingsUI.hstack([fontTextField, fontDefaultButton, fontButton])" not in settings:
        problems.append("the font row is not name, Restore Default, Select… (as TeXShop)")
    body = controller[controller.find("func restoreDefaultSourceFont"):]
    body = body[:body.find("\n    }\n")]
    if "defaultSourceFont(size: SourceFont.defaultSize)" not in body:
        problems.append("Restore Default does not give the default size (13 points)")
    if "fontDefaultButton?.isEnabled = !SourceFont.isDefault(font)" not in controller:
        problems.append("Restore Default is not dimmed for the default font at the default size")
    if 'fontRow.searchKeywords = [label("Select…"), label("Restore Default")]' not in settings:
        problems.append("the search of Settings does not find the font row by its buttons")
    if "fontTextField.widthAnchor.constraint(lessThanOrEqualToConstant: 240)" not in settings:
        problems.append("a long font name takes the room of the row's title")
    if "applySourceFont(font)" not in body:
        problems.append("Restore Default does not give the font to the editors and Settings")
    if "manager.target === self" not in body:
        problems.append("Restore Default changes a Font panel another window uses")
    if "SourceFont.displayName(font)" not in controller:
        problems.append("Settings does not name the font by SourceFont.displayName")
    if "SourceFont.saved(name:" not in controller:
        problems.append("saved fonts are not read by SourceFont.saved")
    change = controller[controller.find("private func changeFont(_ sender: Any)"):]
    change = change[:change.find("\n    }\n")]
    if "NSFontManager.shared.convert(current)" not in change or "NSFontManager.shared.selectedFont" in change:
        problems.append("a change in the Font panel is not taken from the font in use (it would come one change late)")
    show = controller[controller.find("func showFontPanelOfSource(_ sender: Any)"):]
    show = show[:show.find("\n    }\n")]
    if "fontMgr.setSelectedFont(font, isMultiple: false)" not in show:
        problems.append("the font manager does not have the source font when the panel opens")
    if "SourceFont.size(selected.pointSize)" not in controller:
        problems.append("a size from the Font panel is not kept between 1 and 288")
    return problems


def main():
    source = open(SOURCE).read()
    controller = open(CONTROLLER).read()
    settings = open(SETTINGS).read()
    code, output = run_probe(source)
    print(output, end="")
    problems = structure(controller, settings)
    for p in problems:
        print(f"FAIL: {p}")
    failed = code != 0 or bool(problems)
    if "--mutations" in sys.argv:
        mutations = [
            ("source", "the default skips the system font", "if let system = present(systemFont), let stable", "if false, let system = present(systemFont), let stable"),
            # Removing the Menlo step is not detected where the user's fixed-pitch font is Menlo (the macOS default).
            ("source", "Menlo stands in when the Font panel lacks it", 'present(NSFont(name: "Menlo-Regular", size: size)), available.contains(menlo.fontName)', 'present(NSFont(name: "Menlo-Regular", size: size)), !available.isEmpty || true'),
            ("source", "sizes are not capped", "return min(max(size, 1), 288)", "return max(size, 1)"),
            ("source", "a non-finite size is kept", "guard size.isFinite else { return defaultSize }", "guard size.isFinite || true else { return defaultSize }"),
            ("source", "the display name keeps the dot", 'return "SF Mono \\(face)"', 'return font.displayName ?? ""'),
            ("source", "Osaka-Mono stays", 'name != "Osaka-Mono", ', ""),
            ("source", "a saved size is not kept to 288", "let size = Self.size(size ?? defaultSize)", "let size = size ?? defaultSize"),
            ("controller", "Restore Default keeps the size in use", "defaultSourceFont(size: SourceFont.defaultSize)", "defaultSourceFont(size: resolvedSourceFont().pointSize)"),
            ("controller", "Restore Default is never dimmed", "fontDefaultButton?.isEnabled = !SourceFont.isDefault(font)", "fontDefaultButton?.isEnabled = true"),
            ("source", "the default at another size counts as the default", "return font.fontName == standard.fontName && font.pointSize == standard.pointSize", "return font.fontName == standard.fontName"),
            ("source", "another weight counts as the default", "return font.fontName == standard.fontName && font.pointSize == standard.pointSize", "return isSystemMonospaced(font) && font.pointSize == standard.pointSize"),
            ("settings", "the font row is not found by Restore Default", 'fontRow.searchKeywords = [label("Select…"), label("Restore Default")]', 'fontRow.searchKeywords = [label("Select…")]'),
            ("settings", "long font names are not kept short", "fontTextField.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true", "_ = 240"),
            ("controller", "the Font panel's change read from selectedFont", "NSFontManager.shared.convert(current)", "NSFontManager.shared.selectedFont"),
            ("controller", "the panel opens without the source font", "        fontMgr.setSelectedFont(font, isMultiple: false)\n", ""),
            ("controller", "Restore Default takes another window's Font panel", "manager.target === self", "manager.target !== nil"),
            ("settings", "no Restore Default button", "SettingsUI.hstack([fontTextField, fontDefaultButton, fontButton])", "SettingsUI.hstack([fontTextField, fontButton])"),
        ]
        for kind, name, old, new in mutations:
            texts = {"source": source, "controller": controller, "settings": settings}
            if texts[kind].count(old) != 1:
                print(f"FAIL: mutation '{name}' does not apply")
                failed = True
                continue
            texts[kind] = texts[kind].replace(old, new)
            if kind == "source":
                bad = run_probe(texts["source"])[0] != 0
            else:
                bad = bool(structure(texts["controller"], texts["settings"]))
            print(f"{'PASS' if bad else 'FAIL'}: {'detected' if bad else 'missed'} mutation: {name}")
            failed = failed or not bad
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
