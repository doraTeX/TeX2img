#!/usr/bin/env python3
"""A sheet whose completion handler goes on to another alert (a question or an error) is off the screen before that
alert: AppKit hides a sheet only after its completion handler returns, so it would stay behind the alert until the
alert is answered (seen with the program detection and the Import panel, macOS 27.2).
An alert's sheet is ordered out first. An open or save panel cannot be: orderOut leaves it on screen (Import, 12-10),
so what follows it waits for the next turn of the main queue, when the panel has gone.
Reads the sources; the windows themselves are checked on the real machine.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
ALERTS = [
    ('Sources/Controllers/ControllerG.swift', 'func searchProgramsLogic('),
    ('Sources/Settings/ThemeSettingsController.swift', '@objc func restoreTheme('),
    ('Sources/Settings/ThemeSettingsController.swift', '@objc func deleteTheme('),
    ('Sources/Settings/ThemeSettingsController.swift', 'private func store(_ colors: ThemeColors'),
]
# (file, function, the call that must wait for the panel to go)
PANELS = [
    ('Sources/Controllers/ControllerG.swift', '@IBAction func importSource(', 'self.importSource(fromFilePathOrPDFDocument:'),
    ('Sources/Controllers/ControllerG.swift', '@IBAction func exportSource(', 'UtilityG.runErrorPanel('),
    ('Sources/Settings/ThemeSettingsController.swift', '@objc func exportTheme(', 'self.showListError('),
    ('Sources/Settings/ThemeSettingsController.swift', '@objc func importThemes(', 'self?.importURLs('),
]
failures = []


def body_of(file, function):
    text = (ROOT / file).read_text()
    if function not in text:
        failures.append(f'{file}: {function} not found')
        return None
    start = text.index(function)
    return text[start:text.index('\n    }\n', start)]


for file, function in ALERTS:
    body = body_of(file, function)
    if body is None:
        continue
    if 'completionHandler: finish' in body:
        first = body[body.index('let finish = {'):].split('\n')[1:4]
        if not any(line.strip() == 'alert.window.orderOut(nil)' for line in first):
            failures.append(f'{function}: finish does not order the sheet out first')
        continue
    firsts = re.findall(r'beginSheetModal\(for: \w+\) \{[^\n]*in\n\s*([^\n]*)', body)
    if not firsts:
        failures.append(f'{function} shows no sheet with a completion handler')
    for first in firsts:
        if not first.startswith('alert.window.orderOut(nil)'):
            failures.append(f'{function}: the sheet is not ordered out first ({first.strip()})')

for file, function, call in PANELS:
    body = body_of(file, function)
    if body is None:
        continue
    handler = body[body.index('beginSheetModal('):]
    if call not in handler:
        failures.append(f'{function}: {call} not found in the completion handler')
        continue
    # The call must be inside a block given to DispatchQueue.main.async, not merely after one.
    inside = False
    for match in re.finditer(r'DispatchQueue\.main\.async \{', handler):
        depth, i = 1, match.end()
        while depth and i < len(handler):
            depth += {'{': 1, '}': -1}.get(handler[i], 0)
            i += 1
        if call in handler[match.end():i - 1]:
            inside = True
    if not inside:
        failures.append(f'{function}: {call} runs while the panel is still on screen')
if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print(f'PASS: {len(ALERTS)} alerts and {len(PANELS)} panels are off the screen before what follows')
