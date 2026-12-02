#!/usr/bin/env python3
"""No two items of MainMenu.xib (English and Japanese) have the same key. View › Enter Full Screen had Control-Command-F,
Next Mark's key; AppKit gives it Globe-F at launch instead and makes a hidden copy of an item that has a key in the nib,
so its item has no key in the nib (TeXShop 6.00). Reads the xib files only; nothing is run.
"""
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
MODIFIERS = ('control', 'option', 'shift', 'command')


def menu_keys(xib):
    """[(path, action, binding)] of the main menu's items that have a key."""
    tree = ET.parse(xib)
    main = next(m for m in tree.iter('menu') if m.get('systemMenu') == 'main')
    result = []

    def visit(menu, path):
        items = menu.find('items')
        for item in ([] if items is None else items.findall('menuItem')):
            title = item.get('title', '')
            full = f'{path} › {title}' if path else title
            submenu = item.find('menu')
            if submenu is not None:
                visit(submenu, full)
                continue
            key = item.get('keyEquivalent', '')
            action = item.find('connections/action')
            if not key or item.get('isSeparatorItem') == 'YES':
                continue
            mask = item.find('modifierMask')
            flags = {'command'} if mask is None else {m for m in MODIFIERS if mask.get(m) == 'YES'}
            # An upper-case key is Shift and the letter, as AppKit reads it.
            if key != key.lower():
                flags.add('shift')
                key = key.lower()
            binding = '+'.join(sorted(flags) + [key])
            result.append((full, None if action is None else action.get('selector'), binding))
    visit(main, '')
    return result


def collisions(keys):
    seen = {}
    found = []
    for path, _, binding in keys:
        if binding in seen:
            found.append(f'{seen[binding]} and {path}: {binding}')
        else:
            seen[binding] = path
    return found


failures = []
for language in ('Base', 'ja'):
    keys = menu_keys(ROOT / f'Resources/{language}.lproj/MainMenu.xib')
    failures += [f'{language}: {c}' for c in collisions(keys)]
    full_screen = [entry for entry in keys if entry[1] == 'toggleFullScreen:']
    if full_screen:
        failures.append(f'{language}: Enter Full Screen has a key in the nib: {full_screen}')
    if 'command+control+f' not in [binding for _, _, binding in keys]:
        failures.append(f'{language}: no item has Control-Command-F (Next Mark)')
    # The check sees the former collision.
    if not collisions(keys + [('View › Enter Full Screen', 'toggleFullScreen:', 'command+control+f')]):
        failures.append(f'{language}: the collision check misses Control-Command-F twice')

if failures:
    print('\n'.join(failures))
    sys.exit(1)
print('Menu keys: no collisions')
