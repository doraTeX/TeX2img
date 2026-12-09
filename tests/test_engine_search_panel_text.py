#!/usr/bin/env python3
"""The program detection panel asks the user to choose the programs, and says nothing on how it works; the pop-up of a
missing program says only "Not found" / "見つかりません", as TeXShop's automatic setup does (28e9f2f5).
The panel is a sheet of the settings window (of the main window at the first launch), as in TeXShop: an alert of its
own gives the keyboard to the window behind it each time one of its pop-ups closes (macOS 27.2). The sheet is taken
away before the preamble question, which would otherwise show it behind that alert.
Reads the source of ControllerG.searchProgramsLogic; the panel itself is checked on the real machine.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
text = (ROOT / 'Sources/Controllers/ControllerG.swift').read_text()
start = text.index('func searchProgramsLogic(')
body = text[start:text.index('@IBAction func searchPrograms(', start)]
failures = []
added = re.findall(r'menu\.addItem\(withTitle: japanese \? "([^"]*)" : "([^"]*)"\)', body)
if added != [('見つかりません', 'Not found')]:
    failures.append(f'the pop-up of a missing program: {added}')
if 'alert.informativeText = NSLocalizedString("Choose the path of each program to use.", comment: "")' not in body:
    failures.append('the panel does not ask the user to choose the programs')
if '新しいバージョンを優先' in body or 'newest detected versions' in body:
    failures.append('the panel explains how it works')
if 'alert.beginSheetModal(for: parent, completionHandler: finish)' not in body:
    failures.append('the panel is not a sheet')
if 'let parent = initial ? self.mainWindow : self.settingsWindowController.window' not in body:
    failures.append('the sheet is not on the settings window, or on the main window at the first launch')
if body.count('runModal()') != 1 or 'finish(alert.runModal())' not in body:
    failures.append('the panel runs as an alert of its own besides the fallback')
if 'guard let self, response == .alertFirstButtonReturn,\n                          generation == self.engineSearchGeneration,' not in body:
    failures.append('the choice is applied after the settings changed')
finish = body[body.index('let finish = {'):]
if 'alert.window.orderOut(nil)' not in finish or finish.index('alert.window.orderOut(nil)') > finish.index('guard let self'):
    failures.append('the sheet stays on screen behind the preamble question')
if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: detection panel texts')
