#!/usr/bin/env python3
"""Keeps the Mac app on its one type scale.

Fails when a view sets a font size with a number, `.system(size: 12)` or
`NX.mono(10.5)`, rather than a step of `NXType` (openlist/Next/NextTheme.swift),
an `NXEditor` size for text that lines up with the document, or an `NXGlyph`
size for a symbol drawn to fixed geometry. The scale itself lives in
NextTheme.swift, and the files in ALLOWED may set sizes of their own.

    Tools/TypeScaleChecks/main.py [folder...]
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
FOLDERS = ['openlist/Next', 'openlist/Views']
ALLOWED = {
    # Where the scale is defined.
    'openlist/Next/NextTheme.swift',
    # The document's own typography, which the editor checks measure.
    'openlist/Next/NextEditorTypography.swift',
}
# A number straight after `.system(size:` or `NX.mono(`, as `12`, `12.5` or `.5`.
LITERAL = re.compile(r'(\.system\(\s*size:|NX\.mono\()\s*[-+]?(\d|\.\d)')


def main(argv):
    folders = argv or FOLDERS
    failures = []
    files = 0
    for folder in folders:
        for path in sorted((ROOT / folder).rglob('*.swift')):
            rel = path.relative_to(ROOT).as_posix()
            if rel in ALLOWED:
                continue
            files += 1
            for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
                if LITERAL.search(line):
                    failures.append(f'{rel}:{number}: {line.strip()}')
    for failure in failures:
        print(f'FAIL  {failure}')
    if failures:
        print(f'{len(failures)} font size{"s" if len(failures) != 1 else ""} off the type scale. '
              'Use a step of NXType, an NXEditor size where the text lines up with the document, '
              'or an NXGlyph size for a symbol drawn to fixed geometry.')
        return 1
    print(f'Type scale: {files} files, no literal font sizes')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
