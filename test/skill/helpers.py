"""Run helpers.py [--installed SKILL_DIRECTORY] against a source or installed Skill."""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
import random
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[2] / "skills/reproducible-bioinformatics/scripts"


class SkillHelpers(unittest.TestCase):
    def setUp(self):
        space = tempfile.TemporaryDirectory(prefix="skill checks ")
        self.addCleanup(space.cleanup)
        self.root = Path(space.name)
        self.scratch = self.root / "private scratch"
        self.scratch.mkdir()

    def invoke(self, script, *args, expected=0):
        tool = SCRIPTS / script
        self.assertTrue(os.access(tool, os.X_OK))
        result = subprocess.run(
            ["/bin/sh", tool, *args], cwd=self.root,
            env=dict(PATH="/usr/bin:/bin", TMPDIR=str(self.scratch)),
            capture_output=True, timeout=10,
        )
        self.assertEqual(result.returncode, expected, (args, result))
        self.assertEqual(list(self.scratch.iterdir()), [])
        if expected == 2:
            self.assertEqual(result.stdout, b"")
            self.assertTrue(result.stderr)
        else:
            self.assertEqual(result.stderr, b"")
        return result.stdout

    def test_declaring_file(self):
        for source, link, path in [
            ("index.json", "1-r1/lookup.json", "1-r1/lookup.json"),
            ("1-r1/lookup.json", "../read/a.md", "read/a.md"),
            ("1-r1/commands/check.md", "../../read/a.md", "read/a.md"),
            ("1-r1/lookup.json", "./lookup.2.json", "1-r1/lookup.2.json"),
            ("1-r1/lookup.json", "/ai/pkg/read/a.md", "read/a.md"),
            ("read/a.md", "b.md", "read/b.md"),
        ]:
            with self.subTest(source=source, link=link):
                out = self.invoke("hub-path.sh", "/ai/pkg/" + source, link)
                self.assertEqual(out, ("/ai/pkg/" + path + "\n").encode())

    def test_unsupported_links(self):
        for ref in [
            "/elsewhere/a.json", "//host/ai/a.md", "https://host/ai/a.md",
            "../../../ai/other/a.md", "a//b.md", "%2e%2e/name.md", "a.json#section",
            "a.md?query=x", "$(touch flag).md", "a\nb.md", "file.txt", "", "/",
        ]:
            with self.subTest(link=ref):
                self.invoke("hub-path.sh", "/ai/pkg/index.json", ref, expected=2)
        self.invoke("hub-path.sh", "https://host/ai/pkg/index.json", "x.md", expected=2)
        self.invoke("hub-path.sh", expected=2)
        self.assertFalse((self.root / "flag").exists())

    def compare(self, old, new, header=False, status=0):
        files = {"--header": old, "a = $(touch flag) 表": new}
        for name, data in files.items():
            (self.root / name).write_bytes(data)
        flags = ["--header"] if header else []
        out = self.invoke("compare-rows.sh", *flags, "--", *files, expected=status)
        self.assertFalse((self.root / "flag").exists())
        for name, data in files.items():
            self.assertEqual((self.root / name).read_bytes(), data)
        if status != 2:
            result = json.loads(out)
            self.assertEqual(result["result"], "different" if status else "equal")
            return result

    def test_header_and_duplicate_counts(self):
        old = b"id\treads\nA\t2\nA\t2\nB\t5\n"
        changed = b"id\treads\nB\t5\nA\t2\nB\t5\n"
        self.assertEqual(self.compare(old, changed, True, 1),
                         dict(result="different", header="equal", baseline=3, new=3, missing=1, extra=1))
        same = b"id\treads\nB\t5\nA\t2\nA\t2"
        self.assertEqual(self.compare(old, same, True),
                         dict(result="equal", header="equal", baseline=3, new=3, missing=0, extra=0))
        self.assertEqual(self.compare(old, same.replace(b"id", b"ID"), True, 1),
                         dict(result="different", header="different", baseline=3, new=3, missing=0, extra=0))
        self.compare(b"id\nA\n", b"A\nid\n")
        self.compare(b"id\nA\n", b"A\nid\n", True, 1)
        self.compare(b"id\n", b"id\n", True)

    def test_empty_and_literal_rows(self):
        self.assertEqual(self.compare(b"", b""),
                         dict(result="equal", header="none", baseline=0, new=0, missing=0, extra=0))
        self.assertEqual(self.compare(b"", b"\n", status=1)["extra"], 1)
        self.assertEqual(self.compare(b"\n", b"", status=1)["missing"], 1)
        self.compare(b"01\n", b"1\n", status=1)
        self.compare(b"1.0\n", b"1\n", status=1)
        self.compare(b"1\n", b"1 \n", status=1)
        self.compare(b"a\r\n", b"a\n", status=1)
        self.compare(b"0\t\n", b"0\n", status=1)
        self.compare(b"a" * 80000 + b"b", b"a" * 80000 + b"c", status=1)

    def test_against_counter(self):
        rng = random.Random(207)
        choices = ["", "0", "01", "1", "1e2", "100", "x\t0", "x\t", "x ", "样本", "a=b"]
        for i in range(10):
            a = rng.choices(choices, k=40)
            b = list(a) if i % 2 else rng.choices(choices, k=50)
            rng.shuffle(b)
            old, new = Counter(a), Counter(b)
            left, right = sum((old - new).values()), sum((new - old).values())
            out = self.compare(("".join(x + "\n" for x in a)).encode(),
                               ("".join(x + "\n" for x in b)).encode(), status=int(old != new))
            self.assertEqual((out["missing"], out["extra"]), (left, right))

    def test_no_verdict(self):
        self.compare(b"", b"x", header=True, status=2)
        self.compare(b"", b"", header=True, status=2)
        self.compare(b"a\0b", b"a\0b", status=2)
        for args in [(), ("file",), ("missing", "missing"), (".", ".")]:
            self.invoke("compare-rows.sh", *args, expected=2)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--installed", type=Path)
    options, remaining = parser.parse_known_args()
    if options.installed:
        SCRIPTS = options.installed.absolute() / "scripts"
    unittest.main(argv=[sys.argv[0], *remaining], verbosity=2)
