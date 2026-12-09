#!/usr/bin/env python3
"""The program detection panel asks the user to choose the programs, and says nothing on how it works; the pop-up of a
missing program says only "Not found" / "見つかりません", as TeXShop's automatic setup does (28e9f2f5).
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
if failures:
    print('\n'.join('FAIL: ' + f for f in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: detection panel texts')
