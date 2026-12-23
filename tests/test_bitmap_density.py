#!/usr/bin/env python3
"""Checks that the size of a bitmap image does not depend on the screen: it is that of a Retina screen (2 pixels per
point at the resolution level 5) on a Mac whose screen has the scale factor 1 as well. A margin in px has its number of
pixels, and one in bp is scaled with the image.

The scale factor is replaced in a copy of the command-line tool, signed ad hoc so that it can load the library that does it.

Usage: python3 tests/test_bitmap_density.py --app path/to/TeX2img.app
"""
import argparse
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image

parser = argparse.ArgumentParser()
parser.add_argument('--app', required=True)
tool = Path(parser.parse_args().app) / 'Contents/SharedSupport/bin/tex2img'
failures = 0

LIBRARY = r'''
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
static CGFloat factor(id self, SEL command) { return atof(getenv("TEST_SCALE_FACTOR")); }
__attribute__((constructor)) static void replace(void) {
    method_setImplementation(class_getInstanceMethod(NSScreen.class, @selector(backingScaleFactor)), (IMP)factor);
}
'''
# Draws in an NSImage, whose pixels follow the screen: shows that the library works.
PROBE = r'''
#import <AppKit/AppKit.h>
int main(void) { @autoreleasepool {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(100, 50)];
    [image lockFocus]; [image unlockFocus];
    printf("%ld", (long)[NSBitmapImageRep imageRepWithData:image.TIFFRepresentation].pixelsWide);
} }
'''


def check(ok, name, detail=''):
    global failures
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else f': {detail}'))
    failures += not ok


def pdf(path):
    """A page filled with a 100 x 50 box, with room around it."""
    content = b'0.2 0.4 0.8 rg 50 50 100 50 re f'
    objects = [b'<</Type/Catalog/Pages 2 0 R>>', b'<</Type/Pages/Kids[3 0 R]/Count 1>>',
               b'<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 200]/Contents 4 0 R>>',
               b'<</Length %d>>stream\n%s\nendstream' % (len(content), content)]
    data, offsets = b'%PDF-1.4\n', []
    for number, item in enumerate(objects, 1):
        offsets.append(len(data))
        data += b'%d 0 obj%s endobj\n' % (number, item)
    start = len(data)
    data += b'xref\n0 5\n0000000000 65535 f \n' + b''.join(b'%010d 00000 n \n' % o for o in offsets)
    path.write_bytes(data + b'trailer<</Size 5/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF' % start)


with tempfile.TemporaryDirectory(prefix='tex2img-density-') as tmp:
    root = Path(tmp)
    (root / 'library.m').write_text(LIBRARY)
    (root / 'probe.m').write_text(PROBE)
    copy = root / 'tex2img'
    shutil.copy(tool, copy)
    for command in (['clang', '-dynamiclib', '-arch', 'arm64', '-arch', 'x86_64', '-framework', 'AppKit', 'library.m', '-o', 'library.dylib'],
                    ['clang', '-framework', 'AppKit', 'probe.m', '-o', 'probe'],
                    ['codesign', '--force', '--sign', '-', str(copy)]):
        subprocess.run(command, cwd=root, check=True, capture_output=True)
    pdf(root / 'box.pdf')

    def environment(factor):
        return os.environ | {'HOME': str(root), 'TMPDIR': str(root) + '/', 'DYLD_INSERT_LIBRARIES': str(root / 'library.dylib'),
                             'TEST_SCALE_FACTOR': str(factor)}

    for factor in (1, 2):
        shown = subprocess.run([str(root / 'probe')], env=environment(factor), capture_output=True, text=True).stdout
        check(shown == str(100 * factor), f'the scale factor {factor} is in effect', shown)

    def size(factor, extension, *arguments):
        output = root / f'{factor}-{"".join(arguments).replace(" ", "")}.{extension}'
        result = subprocess.run([str(copy), *arguments, '--no-preview', '--no-copy-to-clipboard', '--keep-page-size', 'box.pdf', output.name],
                                cwd=root, env=environment(factor), capture_output=True, text=True)
        if not output.exists():
            return result.stdout + result.stderr
        listed = subprocess.run(['sips', '-g', 'pixelWidth', '-g', 'pixelHeight', str(output)], capture_output=True, text=True).stdout.split()
        return int(listed[listed.index('pixelWidth:') + 1]), int(listed[listed.index('pixelHeight:') + 1])

    # The page is 300 x 200.
    cases = [((e, '--resolution', '5', *t), (600, 400)) for e in ('png', 'jpg', 'gif', 'tiff', 'bmp') for t in (('--transparent',), ('--no-transparent',))]
    cases += [(('png', '--resolution', '15'), (1800, 1200)),
              (('png', '--resolution', '5', '--margins', '10', '--unit', 'px'), (620, 420)),
              (('png', '--resolution', '15', '--margins', '7', '--unit', 'px'), (1814, 1214)),
              (('jpg', '--resolution', '15', '--margins', '7', '--unit', 'px'), (1814, 1214)),
              (('png', '--resolution', '5', '--margins', '10', '--unit', 'bp'), (640, 440)),
              (('png', '--resolution', '15', '--margins', '10', '--unit', 'bp'), (1920, 1320)),
              # 362.4 x 242.4 points: a part of a pixel at the edge is a pixel.
              (('png', '--resolution', '6', '--margins', '1', '--unit', 'bp', '--transparent'), (725, 485)),
              (('png', '--resolution', '6', '--margins', '1', '--unit', 'bp', '--no-transparent'), (725, 485))]
    # 372 x 252 points and an error of rounding: the background fills the whole image, without a clear line at the edges.
    edge = ('--resolution', '6', '--margins', '5', '--unit', 'bp', '--no-transparent')
    cases += [((e, *edge), (744, 504)) for e in ('png', 'jpg', 'gif', 'tiff', 'bmp')]
    jobs = [(factor, *case) for case in cases for factor in (1, 2)]
    with ThreadPoolExecutor(4) as pool:
        for (factor, arguments, expected), found in zip(jobs, pool.map(lambda job: size(job[0], *job[1]), jobs)):
            check(found == expected, f'scale factor {factor}: {" ".join(arguments)} is {expected[0]} x {expected[1]}', found)

    for factor in (1, 2):
        for extension in ('png', 'gif', 'tiff', 'bmp'):
            with Image.open(root / f'{factor}-{"".join(edge)}.{extension}') as image:
                alpha = image.convert('RGBA').getchannel('A').getextrema()
            check(alpha == (255, 255), f'scale factor {factor}: {extension} {" ".join(edge)} is opaque', alpha)
        # With a part of a pixel at the edge, the colors are converted to sRGB, on every screen.
        for background in ('--transparent', '--no-transparent'):
            with Image.open(root / f'{factor}---resolution6--margins1--unitbp{background}.png') as image:
                check('srgb' in image.info, f'scale factor {factor}: a size that is not whole pixels is in sRGB ({background})', sorted(image.info))

print(f'{failures} failures' if failures else 'All bitmap density checks passed.')
sys.exit(1 if failures else 0)
