#!/usr/bin/env python3
"""Checks how the command-line tool chooses the LaTeX compiler and the DVI driver: --latex > a directive at the beginning
of the source > $TEX2IMG_LATEX > pdflatex (and likewise for the DVI driver), and how a program that a directive names is
run (issue #99, C2-2, C2-3).

Programs named by the test are scripts in the test's own folder: they record their arguments and the environment
they were given, and write a PDF that the test made. The real pdflatex (and platex for a Japanese source) is needed on
PATH, and gs.

Usage: python3 tests/test_cli_compiler_choice.py --app path/to/TeX2img.app
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--app', type=Path, required=True)
args = parser.parse_args()
cli = str(args.app.resolve() / 'Contents/SharedSupport/bin/tex2img')
failures = []


def check(condition, message, result=None):
    if not condition:
        failures.append(message + ('' if result is None else '\n' + result.stdout + result.stderr))


FAKE = r'''#!/bin/sh
# A fake TeX program: records how it was run, and makes the PDF of the source it was given.
log="$(dirname "$0")/../calls.log"
{
  printf 'program=%s\n' "$0"
  for a in "$@"; do printf 'arg=%s\n' "$a"; done
  printf 'PATH=%s\n' "$PATH"
  printf 'TEXINPUTS=%s\n' "${TEXINPUTS-<unset>}"
  printf 'MARKER=%s\n' "${TEX2IMG_TEST_MARKER-<unset>}"
  printf -- '--\n'
} >> "$log"
for a in "$@"; do last="$a"; done
case "$last" in
  *.tex) sleep 1; cp "$(dirname "$0")/../page.pdf" "${last%.tex}.pdf" ;;
esac
exit 0
'''


def make_fake(folder, name):
    path = folder / name
    path.write_text(FAKE)
    path.chmod(0o755)
    return path


def calls(root):
    """What the fake programs recorded, with /tmp and /private/tmp written alike."""
    log = root / 'calls.log'
    text = log.read_text() if log.exists() else ''
    log.unlink(missing_ok=True)
    return [block.replace('/private/tmp/', '/tmp/') for block in text.split('--\n') if block.strip()]


def same(path):
    return str(path).replace('/private/tmp/', '/tmp/')


def ran(block, path):
    """Whether a recorded block is of the program at `path` (links of the folders resolved: a program found through a
    relative folder of PATH is run by the folder the system resolves)."""
    return block.startswith('program=') and os.path.realpath(block.split('\n', 1)[0][len('program='):]) == os.path.realpath(path)


def told(result, kind, source):
    """The line in which the converter tells the compiler (kind 'LaTeX compiler') or the DVI driver that runs, and where
    it was taken from; '' when there is none."""
    for line in same(result.stdout).splitlines():
        if line.startswith(f'TeX2img: {kind}: ') and f'(from {source})' in line:
            return line
    return ''


TEXBIN = Path('/Library/TeX/texbin')


with tempfile.TemporaryDirectory(prefix='tex2img-compiler-choice-') as tmp:
    root = Path(tmp)
    env = {key: value for key, value in os.environ.items() if not key.startswith('TEX2IMG_')}
    env['TEX2IMG_TEST_MARKER'] = 'kept'

    def run(*arguments, extra=None, cwd=root):
        environment = dict(env, **(extra or {}))
        return subprocess.run([cli, '--no-preview', *arguments], capture_output=True, text=True, timeout=300, cwd=cwd,
                              env=environment)

    (root / 'plain.tex').write_text('\\documentclass{article}\\pagestyle{empty}\\begin{document}$x^2$\\end{document}\n')
    result = run('--kanji', 'utf8', 'plain.tex', 'plain.pdf')
    check(result.returncode == 0 and (root / 'plain.pdf').exists(), 'the default compiles with pdflatex', result)
    check('/pdflatex' in told(result, 'LaTeX compiler', 'the default') and 'dvipdfmx' in told(result, 'DVI driver', 'the default'),
          'the output tells that the programs are the defaults', result)
    check('-kanji' not in result.stdout, 'the default pdflatex is not given -kanji, also with --kanji', result)
    check(result.stdout.count('-interaction=nonstopmode') >= 1 and '/pdflatex' in result.stdout, 'pdflatex runs', result)

    # $TEX2IMG_LATEX: the compiler as before (platex), with -kanji; an empty value is not set.
    (root / 'ja.tex').write_text('\\documentclass{jsarticle}\\pagestyle{empty}\\begin{document}あ\\end{document}\n')
    if shutil.which('platex', path=env['PATH']):
        result = run('--kanji', 'utf8', 'ja.tex', 'ja.pdf', extra={'TEX2IMG_LATEX': 'platex'})
        check(result.returncode == 0 and (root / 'ja.pdf').exists(), 'TEX2IMG_LATEX=platex compiles a Japanese source', result)
        check('(from $TEX2IMG_LATEX)' in result.stdout and '-kanji=utf8' in result.stdout,
              'platex from the environment, with -kanji', result)
    result = run('ja.tex', 'ja2.pdf', extra={'TEX2IMG_LATEX': ''})
    check(result.returncode != 0 and 'from the default' in result.stdout, 'an empty TEX2IMG_LATEX is the default', result)
    check('TEX2IMG_LATEX' in result.stderr and '--latex' in result.stderr,
          'a failure with the default pdflatex tells how to choose another compiler', result)

    # A directive: the program next to the compiler of the environment, run directly with the shell's environment.
    page = root / 'page.pdf'
    shutil.copy(root / 'plain.pdf', page)
    bin_folder = root / 'bin'
    bin_folder.mkdir()
    for name in ('pdflatex', 'lualatex', 'uplatex', 'platex', 'dvips', 'dvipdfmx'):
        make_fake(bin_folder, name)
    source_folder = root / 'src dir'
    source_folder.mkdir()
    (source_folder / 'lua.tex').write_text('% LaTeX compiler: lualatex\n% 日本語\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    environment_latex = {'TEX2IMG_LATEX': f'{bin_folder}/uplatex -synctex=1'}
    result = run('--kanji', 'utf8', 'lua.tex', 'lua.pdf', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(result.returncode == 0, 'a directive is followed', result)
    check(told(result, 'LaTeX compiler', 'a directive in the source') == f'TeX2img: LaTeX compiler: {same(bin_folder)}/lualatex (from a directive in the source)'
          and f'lualatex ({same(bin_folder)}/lualatex)' in same(result.stdout), 'the output tells the directive and the path', result)
    check('uplatex' not in same(result.stdout).split('TeX2img: LaTeX compiler:')[0].split('Input  file:')[-1],
          'the settings shown before the conversion do not show a compiler that does not run', result)
    check(recorded and recorded[0].startswith(f'program={same(bin_folder)}/lualatex\n'), f'lualatex of the same folder runs: {recorded}')
    if recorded:
        first = recorded[0]
        check('arg=-synctex=1' not in first and 'arg=-kanji=utf8' not in first,
              f'neither the arguments of the environment nor -kanji go to lualatex: {first}')
        check('arg=-interaction=nonstopmode' in first, f'the arguments of TeX2img: {first}')
        check(f'TEXINPUTS={same(source_folder)}:' in first and 'TEXINPUTS=' in first and '/tex/{lualatex,' in first,
              f'TEXINPUTS as the shell exports it, with the folder of the source and the paths for lualatex: {first}')
        path = first.split('PATH=')[1].split('\n')[0]
        check(path.startswith(env['PATH'].replace('/private/tmp/', '/tmp/') + ':') and f':{same(bin_folder)}:' in path,
              f'PATH as the shell exports it: the PATH, then the folders of the compiler and of gs: {path}')
        check('MARKER=kept' in first, f'the rest of the environment is kept: {first}')

    # The same name as the compiler of the environment: the directive takes its place, without its arguments (as %#!).
    (source_folder / 'up.tex').write_text('% LaTeX compiler: uplatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--kanji', 'utf8', 'up.tex', 'up.pdf', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(told(result, 'LaTeX compiler', 'a directive in the source') == f'TeX2img: LaTeX compiler: {same(bin_folder)}/uplatex -kanji=utf8 (from a directive in the source)',
          'a directive with the name of the compiler of the environment takes its place', result)
    check(recorded and recorded[0].startswith(f'program={same(bin_folder)}/uplatex\n')
          and 'arg=-synctex=1' not in recorded[0] and 'arg=-kanji=utf8' in recorded[0],
          f'the program of the environment runs without its arguments, with -kanji of TeX2img: {recorded}')

    # -shell-escape of a directive goes with the compiler: on the compiler line, and on a parameter line.
    (source_folder / 'se.tex').write_text('% LaTeX compiler: uplatex -shell-escape -synctex=1\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--kanji', 'utf8', 'se.tex', 'se.pdf', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(recorded and 'arg=-shell-escape' in recorded[0] and 'arg=-synctex=1' not in recorded[0],
          f'-shell-escape of the compiler line, and no other argument of it: {recorded}')
    check('TeX2img: Compiling with -shell-escape, as a directive in the source says.' in result.stdout
          and 'TeX2img: Ignored on the line "% LaTeX compiler: uplatex -shell-escape -synctex=1": "-synctex=1" (a directive gives only -shell-escape).' in result.stdout,
          'the output tells -shell-escape and the argument ignored', result)
    (source_folder / 'pa.tex').write_text('% !TEX parameter = -shell-escape\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--kanji', 'utf8', 'pa.tex', 'pa.pdf', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(recorded and 'arg=-shell-escape' in recorded[0] and 'arg=-synctex=1' in recorded[0],
          f'a parameter line alone adds -shell-escape to the compiler of the environment, with its arguments: {recorded}')
    check(told(result, 'LaTeX compiler', '$TEX2IMG_LATEX') == f'TeX2img: LaTeX compiler: {same(bin_folder)}/uplatex -synctex=1 -shell-escape -kanji=utf8 (from $TEX2IMG_LATEX)',
          'the command is told in the order in which it runs', result)
    (source_folder / 'pa2.tex').write_text('% !TEX parameter = -synctex=1 -shell-escape\n% LaTeX compiler: uplatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--latex', f'{bin_folder}/uplatex', 'pa2.tex', 'pa2.pdf', extra=environment_latex, cwd=source_folder)
    calls(root)
    check('Ignored on the line' not in result.stdout, 'lines of the compiler set aside by --latex tell nothing', result)
    # A compiler of a directive that is not found (one that neither the folder of the test nor /Library/TeX/texbin has).
    absent = next((n for n in ('xelatex', 'latex', 'platex', 'lualatex', 'pdflatex', 'uplatex')
                   if not (bin_folder / n).exists() and not (TEXBIN / n).exists()), None)
    if absent is None:
        print('SKIP: every compiler is in /Library/TeX/texbin; a directive of a compiler not found is not checked')
    else:
        (source_folder / 'missing.tex').write_text(f'% LaTeX compiler: {absent} -shell-escape -synctex=1\n\\documentclass{{article}}\n\\begin{{document}}x\\end{{document}}\n')
        result = run('missing.tex', 'missing.pdf', extra=environment_latex, cwd=source_folder)
        calls(root)
        check(result.returncode != 0 and f'Ignored on the line "% LaTeX compiler: {absent} -shell-escape -synctex=1": "-synctex=1"' in result.stdout
              and 'Compiling with -shell-escape' not in result.stdout,
              'the arguments ignored are told also when the compiler is not found, and compiling with -shell-escape is not', result)
    # A parameter line alone, with a compiler of the environment that is not there: nothing is compiled.
    (source_folder / 'pmissing.tex').write_text('% !TEX parameter = -shell-escape -synctex=1\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('pmissing.tex', 'pmissing.pdf', extra=dict(environment_latex, TEX2IMG_LATEX='/nonexistent/uplatex'), cwd=source_folder)
    recorded = calls(root)
    check(result.returncode != 0 and not recorded and 'Compiling with -shell-escape' not in result.stdout
          and 'Ignored on the line "% !TEX parameter = -shell-escape -synctex=1": "-synctex=1"' in result.stdout,
          'a compiler of the environment that is not there: the arguments ignored are told, compiling with -shell-escape is not', result)
    result = run('pmissing.tex', 'pmissing.xyz', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(result.returncode != 0 and not recorded and 'Compiling with -shell-escape' not in result.stdout
          and 'Ignored on the line "% !TEX parameter = -shell-escape -synctex=1": "-synctex=1"' in result.stdout
          and 'extension of output file' in result.stderr,
          'an output extension that cannot be made: the arguments ignored and the error are told, compiling with -shell-escape is not', result)
    result = run('pmissing.tex', 'pmissing.pdf', extra=environment_latex, cwd=source_folder)
    calls(root)
    check(result.returncode == 0 and 'TeX2img: Compiling with -shell-escape, as a directive in the source says.' in result.stdout,
          'a compiler that is there: compiling with -shell-escape is told', result)
    (source_folder / 'unknown.tex').write_text('% LaTeX compiler: foolatex\n% DVI driver: foodvi\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--latex', f'{bin_folder}/pdflatex', 'unknown.tex', 'unknown.pdf', extra=environment_latex, cwd=source_folder)
    calls(root)
    check(result.returncode == 0 and '"% LaTeX compiler: foolatex" was ignored' not in result.stdout
          and '"% DVI driver: foodvi" was ignored' in result.stdout,
          'with --latex, a line of the compiler is not told, and a line of the DVI driver still is', result)
    many = ' '.join(['-x'] * 128)
    (source_folder / 'many.tex').write_text(f'% !TEX parameter = {many}\n\\documentclass{{article}}\n\\begin{{document}}x\\end{{document}}\n')
    result = run('many.tex', 'many.pdf', extra=environment_latex, cwd=source_folder)
    calls(root)
    check(result.stdout.count('% !TEX parameter') == 1, 'a line with many arguments is told once', result)
    result = run('--latex', f'{bin_folder}/uplatex', '--kanji', 'utf8', 'pa.tex', 'pa.pdf', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(recorded and 'arg=-shell-escape' not in recorded[0] and 'Compiling with -shell-escape' not in result.stdout,
          f'--latex reads no directive, -shell-escape neither: {recorded}')

    # --latex wins over a directive.
    result = run('--latex', f'{bin_folder}/pdflatex', 'lua.tex', 'lua2.pdf', cwd=source_folder)
    recorded = calls(root)
    check(told(result, 'LaTeX compiler', '--latex').endswith(f'{same(bin_folder)}/pdflatex (from --latex)') and recorded and recorded[0].startswith(f'program={same(bin_folder)}/pdflatex'),
          f'--latex wins over a directive: {recorded}', result)

    # platex and uplatex that a directive chose take -kanji.
    (source_folder / 'p.tex').write_text('% !TEX program = platex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--kanji', 'euc', 'p.tex', 'p.pdf', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(recorded and recorded[0].startswith(f'program={same(bin_folder)}/platex') and 'arg=-kanji=euc' in recorded[0],
          f'platex of a directive takes -kanji: {recorded}', result)

    # A name that is not taken is ignored, with a message.
    (source_folder / 'bad.tex').write_text('% LaTeX compiler: foolatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('bad.tex', 'bad.pdf', extra=environment_latex, cwd=source_folder)
    calls(root)
    check('"% LaTeX compiler: foolatex" was ignored' in result.stdout, 'an unknown name is told', result)

    # A directive whose program is not there stops with its name; the compiler of the environment is not run instead.
    # With /Library/TeX/texbin/xelatex (MacTeX), that one may run instead.
    (source_folder / 'xe.tex').write_text('% LaTeX compiler: foolatex\n% LaTeX compiler: xelatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('xe.tex', 'xe.pdf', extra=environment_latex, cwd=source_folder)
    recorded = calls(root)
    check(not recorded, f'the compiler of the environment is not run instead: {recorded}', result)
    if not (TEXBIN / 'xelatex').exists():
        check(result.returncode != 0 and 'xelatex' in result.stderr,
              'a missing program of a directive stops the conversion', result)
        check('"% LaTeX compiler: foolatex" was ignored' in result.stdout,
              'an ignored line is told also when the conversion stops', result)

    # A program in the folder of the source is never run (one in /Library/TeX/texbin may be).
    make_fake(source_folder, 'pdflatex')
    make_fake(source_folder, 'lualatex')
    result = run('lua.tex', 'lua3.pdf', extra={'TEX2IMG_LATEX': f'{source_folder}/pdflatex'}, cwd=source_folder)
    recorded = calls(root)
    check(not recorded, f'the folder of the source is not searched: {recorded}', result)
    if not (TEXBIN / 'lualatex').exists():
        check(result.returncode != 0 and 'lualatex' in result.stderr, 'the folder of the source gives no lualatex', result)

    # The DVI driver: a directive, and the fixed default looked for only when a DVI file needs it.
    (source_folder / 'dvi.tex').write_text('% DVI driver: dvips\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('dvi.tex', 'dvi.pdf', extra=dict(environment_latex, TEX2IMG_DVIDRIVER=f'{bin_folder}/dvipdfmx -vv'), cwd=source_folder)
    calls(root)
    check(told(result, 'DVI driver', 'a directive in the source; looked for when a DVI file needs it')
          == 'TeX2img: DVI driver: dvips (from a directive in the source; looked for when a DVI file needs it)'
          and 'Converting the DVI file' not in result.stdout,
          'a DVI driver of a directive is told, and not run when the compiler makes PDF', result)

    # When a DVI file needs it, the DVI driver of a directive is looked for next to that of the environment.
    dvi_folder = root / 'dvibin'
    dvi_folder.mkdir()
    make_fake(dvi_folder, 'dvips')
    dvi_compiler = dvi_folder / 'uplatex'
    dvi_compiler.write_text(FAKE.replace('cp "$(dirname "$0")/../page.pdf" "${last%.tex}.pdf"', ': > "${last%.tex}.dvi"'))
    dvi_compiler.chmod(0o755)
    dvi_driver = dvi_folder / 'dvipdfmx'
    dvi_driver.write_text(FAKE.replace('*.tex) sleep 1; cp "$(dirname "$0")/../page.pdf" "${last%.tex}.pdf" ;;',
                                       '*.dvi) cp "$(dirname "$0")/../page.pdf" "${last%.dvi}.pdf" ;;'))
    dvi_driver.chmod(0o755)
    (source_folder / 'dvipdfmx.tex').write_text('% DVI driver: dvipdfmx\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    dvi_environment = {'TEX2IMG_LATEX': f'{dvi_folder}/uplatex', 'TEX2IMG_DVIDRIVER': f'{dvi_folder}/dvips'}
    result = run('dvipdfmx.tex', 'dvipdfmx.pdf', extra=dvi_environment, cwd=source_folder)
    recorded = calls(root)
    check(result.returncode == 0 and len(recorded) >= 2 and recorded[-1].startswith(f'program={same(dvi_folder)}/dvipdfmx')
          and f'Converting the DVI file with dvipdfmx ({same(dvi_folder)}/dvipdfmx)' in same(result.stdout),
          f'the DVI driver of a directive converts the DVI file: {recorded}', result)
    # The same name as the DVI driver of the environment: run without its arguments, as a directive says.
    result = run('dvipdfmx.tex', 'dvipdfmx3.pdf', extra=dict(dvi_environment, TEX2IMG_DVIDRIVER=f'{dvi_folder}/dvipdfmx -vv'), cwd=source_folder)
    recorded = calls(root)
    check(result.returncode == 0 and recorded and recorded[-1].startswith(f'program={same(dvi_folder)}/dvipdfmx') and 'arg=-vv' not in recorded[-1]
          and 'DVI driver: dvipdfmx (from a directive in the source' in result.stdout,
          f'a DVI driver of the same name runs without the arguments of the environment: {recorded}', result)
    if not (TEXBIN / 'dvipdfmx').exists():
        result = run('dvipdfmx.tex', 'dvipdfmx2.pdf', extra=dict(dvi_environment, TEX2IMG_DVIDRIVER='/nonexistent/dvips'),
                     cwd=source_folder)
        recorded = calls(root)
        check(result.returncode != 0 and 'dvipdfmx' in result.stderr and recorded
              and recorded[0].startswith(f'program={same(dvi_folder)}/uplatex'),
              f'a DVI driver of a directive that is not there stops the conversion once a DVI file needs it: {recorded}', result)

    # A compiler of a directive that makes PDF needs no DVI driver: one that cannot be found stops nothing.
    (source_folder / 'pdfdvi.tex').write_text('% LaTeX compiler: pdflatex\n% DVI driver: dvips\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('pdfdvi.tex', 'pdfdvi.pdf', extra=dict(environment_latex, TEX2IMG_DVIDRIVER='/nonexistent/dvipdfmx'), cwd=source_folder)
    recorded = calls(root)
    check(result.returncode == 0 and recorded and recorded[0].startswith(f'program={same(bin_folder)}/pdflatex'),
          f'a DVI driver that no DVI file needs is not looked for: {recorded}', result)
    result = run('--dvidriver', '/nonexistent/dvipdfmx', 'pdfdvi.tex', 'pdfdvi2.pdf', extra=environment_latex, cwd=source_folder)
    calls(root)
    check(result.returncode == 0, 'nor one named with an option', result)
    # The same name as the compiler of the settings: the compiler stays as it is, and the DVI driver waits all the same.
    (source_folder / 'samepdf.tex').write_text('% LaTeX compiler: pdflatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--latex', f'{bin_folder}/pdflatex', '--dvidriver', '/nonexistent/dvipdfmx', 'samepdf.tex', 'samepdf.pdf', cwd=source_folder)
    calls(root)
    check(result.returncode != 0, 'with --latex, the directive is not followed and the DVI driver of the option is checked first', result)
    result = run('--dvidriver', '/nonexistent/dvipdfmx', 'samepdf.tex', 'samepdf2.pdf',
                 extra={'TEX2IMG_LATEX': f'{bin_folder}/pdflatex'}, cwd=source_folder)
    calls(root)
    check(result.returncode == 0, 'a directive with the name of the compiler also lets the DVI driver wait', result)

    # A source given through a link: the folder of the file it leads to is not searched either.
    real_folder = root / 'real'
    real_folder.mkdir()
    (real_folder / 'real.tex').write_text('% LaTeX compiler: lualatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    make_fake(real_folder, 'lualatex')
    link_bin = root / 'linkbin'
    link_bin.mkdir()
    make_fake(link_bin, 'uplatex')
    (link_bin / 'lualatex').symlink_to(real_folder / 'lualatex')
    (source_folder / 'link.tex').symlink_to(real_folder / 'real.tex')
    result = run('link.tex', 'link.pdf', extra={'TEX2IMG_LATEX': f'{link_bin}/uplatex'}, cwd=source_folder)
    recorded = calls(root)
    check(not any(block.startswith(f'program={same(real_folder)}/') or block.startswith(f'program={same(link_bin)}/lualatex')
                  for block in recorded),
          f'a program that leads into the folder of the real source file is not run: {recorded}', result)

    # A DVI driver found on PATH through a relative folder is the one of the folder where tex2img was started, also
    # when the conversion works in the folder of the source (where another one is), with or without a directive.
    launch = root / 'launch'
    (launch / 'relbin').mkdir(parents=True)
    good = launch / 'relbin' / 'dvipdfmx'
    good.write_text(dvi_driver.read_text().replace('$(dirname "$0")/..', str(root)))
    good.chmod(0o755)
    work = root / 'work'
    (work / 'relbin').mkdir(parents=True)
    bad = work / 'relbin' / 'dvipdfmx'
    # Records that it ran (as the other fake programs do), and fails.
    bad.write_text(f'#!/bin/sh\nprintf \'program=BAD %s\\n--\\n\' "$0" >> "{root}/calls.log"\nexit 1\n')
    bad.chmod(0o755)
    (work / 'nodirective.tex').write_text('\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    (work / 'samename.tex').write_text('% LaTeX compiler: uplatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    for name in ('nodirective', 'samename'):
        result = run('--workingdir', 'file', f'{work}/{name}.tex', f'{work}/{name}.pdf', cwd=launch,
                     extra={'TEX2IMG_LATEX': f'{dvi_folder}/uplatex', 'PATH': 'relbin:' + env['PATH']})
        recorded = calls(root)
        check(result.returncode == 0 and recorded and ran(recorded[-1], good),
              f'{name}: the DVI driver of the folder where tex2img was started: {recorded}', result)

    # A DVI driver from the environment, checked before compiling (no directive), from the folder where tex2img was
    # started as well.
    result = run('--workingdir', 'file', f'{work}/nodirective.tex', f'{work}/nodirective-env.pdf', cwd=launch,
                 extra={'TEX2IMG_LATEX': f'{dvi_folder}/uplatex', 'TEX2IMG_DVIDRIVER': 'dvipdfmx -vv',
                        'PATH': 'relbin:' + env['PATH']})
    recorded = calls(root)
    check(result.returncode == 0 and recorded and ran(recorded[-1], good) and 'arg=-vv' in recorded[-1],
          f'a DVI driver of the environment, from the folder where tex2img was started: {recorded}', result)
    # Not found from there, it is not taken from the working folder: neither when it is checked before compiling nor
    # when a DVI file needs it.
    elsewhere = root / 'elsewhere'
    (elsewhere / 'relbin').mkdir(parents=True)
    no_driver_path = 'relbin:' + ':'.join(p for p in env['PATH'].split(':') if not (Path(p) / 'dvipdfmx').exists())
    for name, extra in (('nodirective', {'TEX2IMG_DVIDRIVER': 'dvipdfmx'}), ('nodirective', {}), ('samename', {})):
        result = run('--workingdir', 'file', f'{work}/{name}.tex', f'{work}/{name}-none.pdf', cwd=elsewhere,
                     extra=dict(extra, TEX2IMG_LATEX=f'{dvi_folder}/uplatex', PATH=no_driver_path))
        recorded = calls(root)
        check(result.returncode != 0 and 'dvipdfmx' in result.stderr
              and not any(block.startswith('program=BAD') for block in recorded),
              f'{name} {extra}: a DVI driver not found from the folder where tex2img was started stops the conversion: {recorded}', result)
        if extra:
            check(not recorded, f'a DVI driver of the environment is checked before compiling: {recorded}', result)
        else:
            check(len(recorded) == 1 and recorded[0].startswith(f'program={same(dvi_folder)}/uplatex')
                  and (work / f'{name}-none.pdf').exists() is False,
                  f'{name}: the default DVI driver is looked for once the compiler has made a DVI file: {recorded}', result)

    # A program found on PATH through a relative folder is run by its full path, also from the temporary folder where
    # the conversion works (TeXShop 6.01): the folder is resolved from the folder where tex2img was started, links and
    # '..' in the order they come, and the name that was looked for is kept.
    rel_launch = root / 'rellaunch'
    (rel_launch / 'real' / 'bin').mkdir(parents=True)
    (rel_launch / 'link').symlink_to(rel_launch / 'real' / 'bin')
    rel_compiler = rel_launch / 'real' / 'pdflatex'
    rel_compiler.write_text(FAKE.replace('$(dirname "$0")/..', str(root)))
    rel_compiler.chmod(0o755)
    rel_driver = rel_launch / 'real' / 'dvipdfmx'
    rel_driver.write_text(dvi_driver.read_text().replace('$(dirname "$0")/..', str(root)))
    rel_driver.chmod(0o755)
    # Where '..' of link/.. would be without following the link: it must not be run.
    decoy = rel_launch / 'dvipdfmx'
    decoy.write_text(f'#!/bin/sh\nprintf \'program=BAD %s\\n--\\n\' "$0" >> "{root}/calls.log"\nexit 1\n')
    decoy.chmod(0o755)
    (rel_launch / 'rel.tex').write_text('\\documentclass{article}\n\\begin{document}x\\end{document}\n')

    def program_of(block):
        return block.split('\n', 1)[0][len('program='):]

    for folder in ('real', 'link/..', './link/../'):
        result = run('rel.tex', 'rel.pdf', cwd=rel_launch, extra={'PATH': folder + ':' + env['PATH']})
        recorded = calls(root)
        program = program_of(recorded[-1]) if recorded else ''
        check(result.returncode == 0 and program.startswith('/') and '/link' not in program and '/./' not in program
              and os.path.realpath(program) == os.path.realpath(rel_compiler),
              f'a compiler found through the relative folder {folder} of PATH runs by its full path: {recorded}', result)
    result = run('rel.tex', 'reldvi.pdf', cwd=rel_launch, extra={'TEX2IMG_LATEX': f'{dvi_folder}/uplatex', 'PATH': 'link/..:' + env['PATH']})
    recorded = calls(root)
    program = program_of(recorded[-1]) if recorded else ''
    check(result.returncode == 0 and not any(block.startswith('program=BAD') for block in recorded)
          and os.path.realpath(program) == os.path.realpath(rel_driver) and '/link' not in program,
          f'a DVI driver found through link/.. of PATH is the one the link leads to: {recorded}', result)

    # A compiler whose name ends with a line feed (kept, as which gives it) or has a quote is given TEXINPUTS as any
    # other: its name is one quoted word of the kpsewhich command that reads TEXINPUTS.
    odd_folder = root / 'oddbin'
    odd_folder.mkdir()
    odd_real = make_fake(odd_folder, 'pdflatex')
    for name in ('pdflatex\n', "it's"):
        (odd_folder / name).symlink_to(odd_real)
        result = run('--latex', '"' + name + '"', 'plain.tex', 'odd.pdf', extra={'PATH': f'{odd_folder}:' + env['PATH']})
        recorded = calls(root)
        inputs = [line[len('TEXINPUTS='):] for block in recorded for line in block.splitlines() if line.startswith('TEXINPUTS=')]
        check(result.returncode == 0 and inputs and ':.' in inputs[-1] and not inputs[-1].endswith(':')
              and 'command not found' not in result.stdout + result.stderr,
              f'the compiler {name!r} is given the TEXINPUTS that kpsewhich reads: {inputs}', result)

    # An output format that is not taken: the ignored lines are told all the same.
    result = run('bad.tex', 'bad.xyz', extra=environment_latex, cwd=source_folder)
    calls(root)
    check(result.returncode != 0 and '"% LaTeX compiler: foolatex" was ignored' in result.stdout,
          'an ignored line is told also when the output format stops the conversion', result)

    # A source file is written as it is: what pdflatex of a directive writes is read in the encoding of --kanji.
    sjis_folder = root / 'sjis'
    sjis_folder.mkdir()
    make_fake(sjis_folder, 'uplatex')
    sjis_compiler = sjis_folder / 'pdflatex'
    sjis_compiler.write_bytes(b'#!/bin/sh\nprintf \'' + ''.join('\\%03o' % b for b in '監査用出力'.encode('cp932')).encode()
                              + b'\\n\'\n' + FAKE.split('\n', 1)[1].encode())
    sjis_compiler.chmod(0o755)
    (source_folder / 'sjis.tex').write_text('% LaTeX compiler: pdflatex\n\\documentclass{article}\n\\begin{document}x\\end{document}\n')
    result = run('--kanji', 'sjis', 'sjis.tex', 'sjis.pdf', extra={'TEX2IMG_LATEX': f'{sjis_folder}/uplatex'}, cwd=source_folder)
    calls(root)
    check(result.returncode == 0 and '監査用出力' in result.stdout,
          'the output of a compiler of a directive is read in the encoding of --kanji for a source file', result)
    # The default dvipdfmx is looked for only when a DVI file needs it: a PATH with pdflatex and gs but no dvipdfmx.
    only = root / 'only'
    only.mkdir()
    for name in ('pdflatex', 'kpsewhich', 'gs'):
        found = shutil.which(name, path=env['PATH'])
        if found:
            (only / name).symlink_to(found)
    result = run('plain.tex', 'plain2.pdf', extra={'PATH': f'{only}:/usr/bin:/bin'})
    check(result.returncode == 0 and 'DVI driver: dvipdfmx (from the default)' in result.stdout,
          'the default DVI driver is not looked for when no DVI file needs it', result)
    # One from the environment is looked for before the conversion, as one from an option.
    result = run('plain.tex', 'plain2b.pdf', extra={'TEX2IMG_DVIDRIVER': '/nonexistent/dvidriver'})
    check(result.returncode != 0 and 'dvidriver' in result.stderr, 'a DVI driver from the environment must exist', result)
    result = run('--dvidriver', '/nonexistent/dvidriver', 'plain.tex', 'plain3.pdf')
    check(result.returncode != 0 and 'dvidriver' in result.stderr, 'a DVI driver named with an option must exist', result)

    # The help tells the order, the variables, the directives and how to compile as before.
    help_text = subprocess.run([cli, '--help'], capture_output=True, text=True, env=env).stdout
    for text in ('Choosing the compiler:', 'export TEX2IMG_LATEX=platex', '--latex platex', 'TEX2IMG_DVIDRIVER',
                 '% LaTeX compiler: NAME', '% !TEX program = NAME', '% DVI driver: NAME', 'default: pdflatex',
                 'Unlike TeXShop', 'first 20 lines', 'checked before compiling',
                 'passed to the compiler of --latex or $TEX2IMG_LATEX'):
        check(text in help_text, f'the help tells {text!r}')

if failures:
    print('\n\n'.join('FAIL: ' + failure for failure in failures), file=sys.stderr)
    sys.exit(1)
print('PASS: choosing the compiler')
