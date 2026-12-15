#!/usr/bin/env python3
"""Check Han's paired Markdown pages and run examples outside the symbol reference."""

import argparse
from functools import cache
from pathlib import Path
import re
import subprocess
import unicodedata
from urllib.parse import unquote


ROOT = Path(__file__).resolve().parents[1]
ZH = ".zh-CN.md"
FENCE = re.compile(r"^```([^\n]*)\n(.*?)^```[ \t]*$", re.M | re.S)
LINK = re.compile(r"\]\(([^\s)]+)\)")
SUCCESS = "HAN-REFERENCE-EXAMPLE-PASSED"
FAILURES = tuple((ROOT / "scripts/example-diagnostics.txt").read_text(encoding="utf-8").splitlines())


def counterpart(path):
    if path.name.endswith(ZH):
        return path.with_name(path.name.removesuffix(ZH) + ".md")
    return path.with_suffix(ZH)


@cache
def prose(page):
    return FENCE.sub("", page.read_text(encoding="utf-8"))


@cache
def headings(page):
    # Han uses ATX headings with unique, plain-text or inline-code anchors.
    result = set()
    for title in re.findall(r"^#{1,6} (.+)$", prose(page), re.M):
        slug = "".join(c for c in title.lower().strip()
                       if c in " _-" or unicodedata.category(c)[0] in "LMN")
        result.add(slug.replace(" ", "-"))
    return result


def check_links(page):
    other = counterpart(page)
    links = set()
    for url in LINK.findall(prose(page)):
        if url.startswith(("https:", "http:", "mailto:")):
            continue
        path, _, anchor = unquote(url).partition("#")
        target = (page.parent / path).resolve() if path else page
        if not target.is_relative_to(ROOT) or not target.exists():
            raise ValueError(f"{page}: missing or out-of-tree link {url}")
        if target.suffix == ".md":
            if target != other and target.name.endswith(ZH) != page.name.endswith(ZH):
                raise ValueError(f"{page}: wrong language for {url}")
            if anchor and anchor not in headings(target):
                raise ValueError(f"{page}: no heading for {url}")
        elif anchor:
            match = re.fullmatch(r"L(\d+)(?:-L(\d+))?", anchor)
            if not match or not (1 <= int(match[1]) <= int(match[2] or match[1])
                                 <= len(target.read_bytes().splitlines())):
                raise ValueError(f"{page}: invalid source lines for {url}")
        links.add(target)
    if other not in links:
        raise ValueError(f"{page}: missing language link to {other.name}")
    if page.parent == ROOT / "docs/user" and not page.name.startswith("README."):
        package = page.name.split(".")[0]
        for symbol in (ROOT / "docs/reference" / package).glob("*.md"):
            if symbol.name.endswith(ZH) == page.name.endswith(ZH) and symbol not in links:
                raise ValueError(f"{page}: missing link to {symbol.name}")
    return {counterpart(p) if p.name.endswith(ZH) else p for p in links - {other}}


def blocks(page):
    text = page.read_text(encoding="utf-8")
    found = list(FENCE.finditer(text))
    if len(found) * 2 != len(re.findall(r"^```", text, re.M)):
        raise ValueError(f"{page}: unclosed code block")
    return [(m[1], m[2]) for m in found if m[1].split()[:1] == ["lisp"]]


def worker_output_ok(status, stdout, stderr):
    out = stdout.splitlines()
    return (status == 0 and out[-1:] == [SUCCESS] and out.count(SUCCESS) == 1
            and not any(line.lstrip(" \t").startswith(FAILURES)
                        for line in out + stderr.splitlines()))


def run_guides(pages, command):
    count = 0
    for page in sorted(pages):
        if page.name.endswith(ZH) or ROOT / "docs/reference" in page.parents:
            continue  # check-reference.lisp already checks and runs symbol examples.
        examples = blocks(page)
        if examples != blocks(counterpart(page)):
            raise ValueError(f"{page}: Lisp examples or expectations differ by language")
        for number, (kind, body) in enumerate(examples, 1):
            if kind == "lisp manual":
                continue
            if kind != "lisp":
                raise ValueError(f"{page}: unexpected Lisp fence {kind!r}")
            result = subprocess.run(command, cwd=ROOT, input=body, encoding="utf-8",
                                    capture_output=True)
            if not worker_output_ok(result.returncode, result.stdout, result.stderr):
                raise ValueError(f"{page}: example {number} failed (status {result.returncode})"
                                 f"\nstdout\n{result.stdout}\nstderr\n{result.stderr}")
            count += 1
    if not count:
        raise ValueError("No executable guide examples found")
    print(f"PASS {count} matching README and guide examples.")


def check_worker_output():
    fault = "  Condition of type: SEGMENTATION-VIOLATION\n"
    assert worker_output_ok(0, SUCCESS, "Compiler note")
    assert not worker_output_ok(0, SUCCESS, fault)
    assert not worker_output_ok(0, fault + SUCCESS, "")
    assert not worker_output_ok(0, SUCCESS + "\n" + SUCCESS, "")
    assert not worker_output_ok(1, SUCCESS, "")


def main():
    check_worker_output()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--implementation", choices=("sbcl", "ecl", "ccl"), default="sbcl")
    parser.add_argument("--lisp", help="path to the Lisp executable")
    args = parser.parse_args()
    pages = set(ROOT.glob("README*.md"))
    for folder in ("docs", "zip/fixtures"):
        pages.update((ROOT / folder).rglob("*.md"))
    targets = {page: check_links(page) for page in sorted(pages)}
    for page, links in targets.items():
        different = links ^ targets[counterpart(page)]
        if different:
            raise ValueError(f"{page}: local link targets differ by language: {different}")
    print(f"PASS local links and language pairs in {len(pages)} Markdown files.", flush=True)

    flags = {"sbcl": ["--noinform", "--no-sysinit", "--no-userinit", "--script"],
             "ecl": ["-norc", "-nodebug", "-shell"],
             "ccl": ["--no-init", "--batch", "--quiet", "--load"]}
    impl = args.implementation
    command = [args.lisp or impl, *flags[impl], "scripts/check-reference.lisp"]
    if impl != "sbcl":
        command.append("--")
    run_guides(pages, [*command, "--example"])


if __name__ == "__main__":
    main()
