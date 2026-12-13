#!/usr/bin/env python3
"""Check package boundaries in Han's runtime source (including inactive branches)."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# Preserve line numbers, ignoring CL strings, line comments, character literals
# and nested block comments. Escaped characters cannot start a comment.
SKIP = re.compile(r'#[|]|[|]#|;[^\n]*|"(?:\\.|[^"\\])*"|#\\(?:[a-zA-Z0-9_-]+|.)|\\.', re.S)
BLOCK = re.compile(r'#[|]|[|]#')
REFERENCE = re.compile(r'(?<![\w.#-])([\w.-]+)(::?)(?!:)', re.ASCII)


def code_only(text):
    out, pos, depth = [], 0, 0
    while match := (BLOCK if depth else SKIP).search(text, pos):
        end = match.end()
        out.append(text[pos:match.start()] if not depth else '')
        ignored = text[pos:end] if depth else match.group()
        out.append(' ' + '\n' * ignored.count('\n'))
        if match.group() == '#|':
            depth += 1
        elif match.group() == '|#':
            depth -= 1
        pos = end
    if depth:
        raise ValueError("Unbalanced block comment")
    return ''.join(out) + text[pos:]


def violations(package, line, known):
    if package != 'han.host' and re.search(r'#[+-]', line):
        yield 'reader conditional outside han.host'
    for name, separator in REFERENCE.findall(line.lower()):
        if name in known:
            if separator == '::' and name != package:
                yield f'private dependency on {name}'
        elif name.startswith('han.') or (package != 'han.host' and name not in ('cl', 'common-lisp')):
            yield f'unexpected runtime package {name}'


def main():
    packages = {f.parent: 'han.' + f.parent.name for f in ROOT.glob('*/package.lisp')}
    if not packages or 'han.host' not in packages.values():
        raise SystemExit('Cannot find Han runtime packages.')
    errors, checked = [], 0
    for directory, package in sorted(packages.items()):
        for source in sorted(directory.rglob('*.lisp')):
            if source.name == 'test.lisp':
                continue
            checked += 1
            for number, line in enumerate(code_only(source.read_text(encoding='utf-8')).splitlines(), 1):
                for problem in violations(package, line, packages.values()):
                    errors.append(f'{source.relative_to(ROOT)}:{number}: {problem}')
    if errors:
        raise SystemExit('\n'.join(errors))
    print(f'Checked {checked} runtime sources in {len(packages)} packages.')


if __name__ == '__main__':
    main()
