"""Check that run-ios-core-checks.sh still type-checks every line of the iOS targets."""
from pathlib import Path
import re
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[2]
# What Debug, Dev and Release define (see the project).
CONFIGURATIONS = ({'DEBUG'}, {'DEBUG', 'OPENLIST_DEV'}, set())


def holds(condition, defined):
    """Whether an #if condition is true on iOS with these conditions defined."""
    words = re.sub(r'\bos\((\w+)\)', lambda m: str(m[1] == 'iOS'), condition)
    words = re.sub(r'\bcanImport\((UIKit|AppKit)\)', lambda m: str(m[1] == 'UIKit'), words)
    words = re.sub(r'\b(?!(?:True|False)\b)[A-Za-z_]\w*\b(?!\()', lambda m: str(m[0] in defined), words)
    words = words.replace('&&', ' and ').replace('||', ' or ').replace('!', ' not ')
    if not re.fullmatch(r'(?:True|False|and|or|not|[()\s])+', words):
        raise ValueError(f'Teach {Path(__file__).name} to read this condition: #if {condition}')
    return eval(words)


def compiled(source, defined):
    """The numbers of the lines that compile with these conditions defined."""
    lines, nested = set(), []  # [this branch is on, a branch has been on] for each open #if
    for number, line in enumerate(source.splitlines(), 1):
        directive = re.match(r'\s*#(if|elseif|else|endif)\b\s*(.*?)\s*(?://.*)?$', line)
        if not directive:
            if all(on for on, _ in nested):
                lines.add(number)
        elif directive[1] == 'if':
            on = holds(directive[2], defined)
            nested.append([on, on])
        elif directive[1] == 'endif':
            nested.pop()
        else:
            on = not nested[-1][1] and (directive[1] == 'else' or holds(directive[2], defined))
            nested[-1] = [on, nested[-1][1] or on]
    return lines


def missed(files, passes):
    """The lines of each {path: source} that a configuration compiles and no pass does."""
    def lines(source, configurations):
        return set().union(*(compiled(source, defined) for defined in configurations))
    found = {path: sorted(lines(source, CONFIGURATIONS) - lines(source, passes)) for path, source in files.items()}
    return {path: numbers for path, numbers in found.items() if numbers}


class PassTests(unittest.TestCase):
    def test_the_suite_type_checks_every_line(self):
        script = (ROOT / 'Tools/run-ios-core-checks.sh').read_text()
        loop = re.search(r'^ +for conditions in (.*); do$', script, re.M)[1]
        passes = [set(re.findall(r'-D(\w+)', flags)) for flags in re.findall(r'"([^"]*)"', loop)]
        for target in re.search(r'^for target in (.*); do$', script, re.M)[1].split():
            files = subprocess.check_output(['python3', '-B', 'Tools/ios-sources.py', target], cwd=ROOT, text=True).splitlines()
            with self.subTest(target=target):
                self.assertEqual(missed({path: (ROOT / path).read_text() for path in files}, passes), {},
                                 'Add the conditions that compile these lines to the loop in run-ios-core-checks.sh')

    def test_it_notices_a_line_only_plain_debug_compiles(self):
        for source, lines in (('#if DEBUG && !OPENLIST_DEV\na\n#endif\n', [2]),
                              ('#if DEBUG\n#if OPENLIST_DEV\na\n#else\nb\n#endif\n#endif\n', [5]),
                              ('#if OPENLIST_DEV\na\n#elseif DEBUG\nb\n#endif\n', [4])):
            with self.subTest(source=source):
                self.assertEqual(missed({'a.swift': source}, [{'DEBUG', 'OPENLIST_DEV'}, set()]), {'a.swift': lines})

    def test_platform_conditions_are_read_as_ios(self):
        source = '#if os(macOS)\na\n#elseif canImport(UIKit) && !os(macOS)\nb\n#else\nc\n#endif\n'
        self.assertEqual(compiled(source, set()), {4})

    def test_a_condition_it_cannot_read_fails(self):
        for condition in ('swift(>=7)', 'targetEnvironment(simulator)', 'canImport(ActivityKit)', 'compiler(>=6.4) && DEBUG'):
            with self.subTest(condition=condition), self.assertRaises(ValueError):
                compiled(f'#if {condition}\na\n#endif\n', set())


if __name__ == '__main__':
    unittest.main()
