#!/usr/bin/env python3
"""Exercise the root loader's target/ contract without using the checkout's target/."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
PROGRAMS = ("taf", "taffish", "taffish-mcp")


def trace_compilation(src):
    # Count compiler visits only in the copied tree, independently of log
    # verbosity. Loading an existing FASL never runs :compile-toplevel.
    for system, source in (("han", "vendor/han/test/package.lisp"),
                           ("taffish", "taffish-i18n/package.lisp")):
        with (src / source).open("a") as stream:
            stream.write(f'''
(eval-when (:compile-toplevel)
  (with-open-file (log (uiop:parse-native-namestring (uiop:getenv "TAFFISH_TEST_COMPILE_LOG"))
                       :direction :output :if-exists :append :if-does-not-exist :create)
    (format log "{system} ~A~%" (uiop:native-namestring
      (asdf:apply-output-translations (compile-file-pathname *compile-file-truename*))))))
''')


def check_loader(implementation, work):
    src = work / "source with spaces"
    target = src / "target"
    target.mkdir(parents=True)
    for name in ("taffish.asd", "load-taffish.lisp"):
        shutil.copy2(ROOT / name, src / name)
    for name in ("vendor/han", "taffish-i18n", "taffish-core", "taf-core",
                 "taffish-cli", "taf-cli", "taffish-mcp", "scripts", "docs/standards/en"):
        shutil.copytree(ROOT / name, src / name)
    version = re.search(r'^\s*:version "([^"]+)"', (src / "taffish.asd").read_text(), re.M)[1]

    compiler = os.environ.get(implementation.upper()) or implementation
    flags = {
        "sbcl": ["--no-userinit", "--no-sysinit", "--disable-debugger", "--load"],
        "lispworks": ["-build"],
        "ccl": ["--no-init", "--batch", "--load"],
        "ecl": ["-norc", "-nodebug", "-shell"],
    }
    command = [compiler, *flags[implementation], str(src / "load-taffish.lisp")]
    if implementation in ("ccl", "ecl"):
        command.append("--")

    cache = work / "user cache"
    cache.mkdir()
    sentinel = cache / "keep"
    sentinel.write_text("unrelated")
    stage = target / ".taffish-build"
    trace = work / "compilations"
    env = dict(os.environ, XDG_CACHE_HOME=str(cache), TAFFISH_TEST_COMPILE_LOG=str(trace))

    native = implementation in ("sbcl", "lispworks")
    if native:
        trace_compilation(src)

    def run_loader(option, *, expect_failure=False, occupied=False):
        trace.write_text("")
        result = subprocess.run(command + [option], cwd=work, env=env, stdin=subprocess.DEVNULL,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
        if (result.returncode != 0) != expect_failure:
            raise RuntimeError(f"{option}: unexpected exit {result.returncode}\n"
                               + result.stdout.decode(errors="replace"))
        if occupied:
            assert not trace.read_bytes()
            return result.stdout
        if native:
            visits = [line.split(" ", 1) for line in trace.read_text().splitlines()]
            print(option, "compiler visits:", visits, flush=True)
            assert sorted(system for system, _ in visits) == ["han", "taffish"], visits
            for _, path in visits:
                assert (stage / "cache").resolve() in Path(path).resolve().parents, path
            assert list(cache.iterdir()) == [sentinel] and sentinel.read_text() == "unrelated"
        assert not stage.exists(), option
        return result.stdout

    def check_versions():
        for name in PROGRAMS:
            result = subprocess.check_output([str(target / name), "--version"], text=True, timeout=30)
            assert result.split() == [name, version], (name, result)
        if implementation == "ccl":
            # A stock CCL kernel interprets -I before MCP can answer --version.
            result = subprocess.check_output([str(target / "taffish-mcp"), "--version", "-I"],
                                             text=True, timeout=30)
            assert result.split() == ["taffish-mcp", version], result

    def fingerprint(name):
        path = target / name
        metadata = path.stat()
        return (metadata.st_ino, metadata.st_mtime_ns, metadata.st_mode, hashlib.sha256(path.read_bytes()).digest())

    protected = ("taf-linux-amd64-0.11.0", "ARCHIVE-SHA256SUMS", "ARCHIVE-SHA256SUMS.asc")
    for name in (*PROGRAMS, *protected):
        (target / name).write_text(f"preexisting {name}\n")
    original = {name: fingerprint(name) for name in protected}
    # A second invocation must not borrow or clean another build's cache.
    stage.mkdir()
    owner = stage / "owner"
    owner.write_text("busy")
    assert b"could not reserve staging directory" in run_loader(
        "--compile", expect_failure=True, occupied=True)
    assert owner.read_text() == "busy"
    owner.unlink()
    stage.rmdir()
    run_loader("--compile")
    check_versions()

    # Require a real rebuild of the selected program while preserving its neighbors.
    untouched = {name: fingerprint(name) for name in ("taf", "taffish")}
    (target / "taffish-mcp").write_text("stale MCP executable\n")
    run_loader("--compile-mcp")
    check_versions()
    assert untouched == {name: fingerprint(name) for name in untouched}

    before_failure = {name: fingerprint(name) for name in PROGRAMS}
    if native:
        # Reject the last child after its siblings have written staged binaries.
        with (src / "taffish-i18n/package.lisp").open("a") as stream:
            stream.write('''
(eval-when (:load-toplevel)
  (when (equal "taffish-mcp" (uiop:getenv "TAFFISH_BUILD_PROGRAM"))
    (error "TAFFISH-LOADER-LAST-CHILD-ERROR")))
''')
        assert b"TAFFISH-LOADER-LAST-CHILD-ERROR" in run_loader("--compile", expect_failure=True)
        assert before_failure == {name: fingerprint(name) for name in PROGRAMS}

    fault = "TAFFISH-LOADER-REGRESSION-COMPILE-ERROR"
    # An error in the copied source must reach the shell, leaving all usable output intact.
    bad_source = src / "taffish-i18n/package.lisp"
    with bad_source.open("a") as stream:
        stream.write(f'\n(eval-when (:compile-toplevel :load-toplevel) (error "{fault}"))\n')
    # A cache retained from the previous build could hide this older edit.
    os.utime(bad_source, (1000000000, 1000000000))
    assert fault.encode() in run_loader("--compile", expect_failure=True)
    assert before_failure == {name: fingerprint(name) for name in PROGRAMS}
    assert original == {name: fingerprint(name) for name in protected}
    assert set(p.name for p in target.iterdir()) == set((*PROGRAMS, *protected))
    print(f"PASS {implementation}: root loader build, selected rebuild, failed build and preserved target files.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("implementation", choices=("sbcl", "lispworks", "ecl", "ccl"))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="taffish-loader-test-") as tmp:
        check_loader(args.implementation, Path(tmp))
