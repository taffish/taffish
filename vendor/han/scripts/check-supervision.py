"""Build and exercise the standalone Han demo. Python observes the parent
and its descriptors. The delivered program only uses CL and Han."""
import argparse
from contextlib import contextmanager
import fcntl
import hashlib
import os
from pathlib import Path
import pty
import re
import select
import shutil
import subprocess
import tempfile
import time


def require(ok, *detail):
    if not ok:
        raise RuntimeError(*detail)


def wait_for(test, seconds=15):
    deadline = time.monotonic() + seconds
    while not test():
        require(time.monotonic() < deadline, "timed out", test)
        time.sleep(0.02)


def line(proc, timeout=15):
    require(select.select([proc.stdout], [], [], timeout)[0], "no protocol response")
    response = proc.stdout.readline()
    if not response and proc.poll() is not None:
        raise RuntimeError(proc.returncode, proc.stderr.read())
    return response


@contextmanager
def parent(binary, root, mode, *fds):
    env = dict(os.environ, HAN_DEMO_ACTION=mode, HAN_DEMO_SELF=str(binary))
    with subprocess.Popen([binary], env=env, cwd=root, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          bufsize=0, pass_fds=fds) as proc:
        try:
            yield proc
            out, err = proc.communicate(timeout=8)
            require((proc.returncode, out, err) == (0, b"", b""), proc.returncode, out, err)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)


def independent(binary, root, exit_first):
    release = root / "release"
    marker = root / "finished"
    lock = root / "sentinel"
    try:
        with lock.open("wb") as sentinel:
            fcntl.flock(sentinel, fcntl.LOCK_EX)
            with parent(binary, root, "parent", sentinel.fileno()) as proc:
                response = line(proc)
                require(response.startswith(b"started "), response)
                pid = int(response.split()[1])
                wait_for((root / "ready").exists)
                require(os.getsid(pid) == pid, "worker did not create a new session")
                proc.stdin.write(b"ping\n")
                require(line(proc) == b"pong\n", "protocol interference")
                if not exit_first:
                    release.touch()
                    wait_for(marker.exists)
                    def reaped():
                        try:
                            os.kill(pid, 0)
                        except ProcessLookupError:
                            return True
                        return False
                    wait_for(reaped)
                proc.stdin.write(b"exit\n")
        if exit_first:
            # Parent pipes have reached EOF, lock must now also be available.
            with lock.open("rb") as observer:
                fcntl.flock(observer, fcntl.LOCK_EX | fcntl.LOCK_NB)
            require(not marker.exists(), "worker did not wait")
            release.touch()
            wait_for(marker.exists)
        require(marker.stat().st_size == 16, marker)
    finally:
        release.touch(exist_ok=True)


def descriptors(pid):
    directory = Path("/proc") / str(pid) / "fd"
    if directory.exists():
        return len(list(directory.iterdir()))
    listing = subprocess.check_output(["/usr/sbin/lsof", "-nP", "-p", str(pid), "-Ff"],
                                      timeout=10)
    return sum(s.startswith(b"f") and s[1:].isdigit() for s in listing.splitlines())


def repeat(binary, root):
    with parent(binary, root, "repeat") as proc:
        require(line(proc) == b"start\n", "missing start")
        before = descriptors(proc.pid)
        proc.stdin.write(b"run\n")
        require(line(proc, 45) == b"done\n", "repeat failed")
        after = descriptors(proc.pid)
        # No test child should remain, even as a zombie.
        processes = subprocess.check_output(["ps", "-axo", "ppid=,pid=,stat="], timeout=5)
        children = [p for p in processes.splitlines() if int(p.split()[0]) == proc.pid]
        require(not children, children)
        require(after <= before + 2, "descriptor growth", before, after)
        print(f"PASS 72 child lifetimes, open descriptors {before} -> {after}", flush=True)
        proc.stdin.write(b"exit\n")


def terminals(binary):
    master, slave = pty.openpty()
    try:
        for bits in ("000", "100", "010", "001", "110", "111"):
            streams = [slave if c == "1" else subprocess.PIPE for c in bits]
            with subprocess.Popen([binary], env=dict(os.environ, HAN_DEMO_ACTION="tty"),
                                  stdin=streams[0], stdout=streams[1], stderr=streams[2]) as p:
                try:
                    out, err = p.communicate(timeout=15)
                finally:
                    if p.poll() is None:
                        p.kill()
                if out is None:
                    require(select.select([master], [], [], 3)[0], "empty tty")
                    out = os.read(master, 1024)
                require(not p.returncode and not err and out.strip() == bits.encode(), bits, out, err)
        with tempfile.TemporaryFile() as redirected:
            p = subprocess.run([binary], env=dict(os.environ, HAN_DEMO_ACTION="tty"),
                               stdin=subprocess.DEVNULL, stdout=redirected,
                               stderr=subprocess.PIPE, timeout=15, check=True)
            redirected.seek(0)
            require(redirected.read() == b"000\n" and not p.stderr, "file redirection")
    finally:
        os.close(master)
        os.close(slave)


def check_launcher(work):
    # Inspect the actual embedded object independently of the Lisp runtime.
    module = work / "launcher.so"
    info = subprocess.check_output(["readelf", "-dW", "-V", module], text=True,
                                   env=dict(os.environ, LC_ALL="C"), timeout=10)
    libraries = re.findall(r"\(NEEDED\).*\[(.*?)\]", info)
    versions = re.findall(r"Name: GLIBC_([^\s]+)", info)
    require(libraries == ["libc.so.6"] and versions, "unexpected launcher dependencies", info)
    require(all(re.fullmatch(r"[0-9]+(?:\.[0-9]+)+", v)
                and tuple(map(int, v.split("."))) <= (2, 17) for v in versions),
            "launcher exceeds glibc 2.17", versions)
    print("PASS launcher", hashlib.sha256(module.read_bytes()).hexdigest(),
          libraries, versions, flush=True)
    module.unlink()  # exercise only the delivered image


def run(binary, work):
    binary = binary.resolve()
    print("Demo", binary.stat().st_size, hashlib.sha256(binary.read_bytes()).hexdigest(), flush=True)
    report = (["otool", "-L"] if os.uname().sysname == "Darwin" else ["ldd"]) + [binary]
    print(subprocess.check_output(report, timeout=10, text=True), flush=True)
    # A regular file cannot be used as a directory even by a privileged user.
    # Keep the surrounding runtime environment for implementations that need it.
    if os.uname().sysname == "Linux":
        if os.uname().machine == "x86_64":
            check_launcher(work)
        blocked = str(binary)
        env = dict(os.environ, HAN_DEMO_ACTION="compatibility",
                   TMPDIR=blocked, TMP=blocked, TEMP=blocked, HOME=blocked)
        test = subprocess.run([binary], cwd="/", env=env, capture_output=True, timeout=30)
        require((test.returncode, test.stdout, test.stderr) == (0, b"PASS Han compatibility\n", b""),
                test.returncode, test.stdout, test.stderr)
        print("PASS Linux launch and entropy with unusable scratch directories", flush=True)
    env = dict(os.environ, HAN_DEMO_ACTION="demo")
    test = subprocess.run([binary], cwd=work, env=env, capture_output=True, timeout=30)
    require((test.returncode, test.stdout, test.stderr) == (0, b"PASS Han demo\n", b""),
            test.returncode, test.stdout, test.stderr)
    print("PASS raw octets, exact environment, limits, timeout, escalation and atomic files", flush=True)
    for first in (True, False):
        folder = work / ("parent-first" if first else "worker-first")
        folder.mkdir()
        independent(binary, folder, first)
        print("PASS", folder.name, flush=True)
    repeat(binary, work)
    terminals(binary)
    print("PASS supervised delivery", flush=True)


def main():
    flags = {"sbcl": ["--noinform", "--no-userinit", "--no-sysinit", "--script"],
             "ecl": ["-norc", "-nodebug", "-shell"], "ccl": ["--no-init", "--batch", "--quiet", "--load"],
             "lispworks": ["-build"]}
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("implementation", choices=flags)
    parser.add_argument("--lisp")
    parser.add_argument("--keep", type=Path, help="save the new demo executable at this unused path")
    args = parser.parse_args()
    impl = args.implementation
    executable = shutil.which(args.lisp or impl)
    if not executable:
        parser.error("Lisp executable not found")
    scripts = Path(__file__).resolve().parent
    with tempfile.TemporaryDirectory(prefix="han-demo-") as temp:
        work = Path(temp).resolve()
        env = dict(os.environ, HAN_CLI_ROOT=str(scripts.parent) + os.sep,
                   HAN_CLI_FIXTURE="supervision", XDG_CACHE_HOME=str(work / "cache"),
                   TMPDIR=str(work) + os.sep)
        build = subprocess.run([executable, *flags[impl], scripts / "build-cli-probe.lisp"],
                               env=env, cwd=work, capture_output=True, timeout=360)
        binary = work / "probe"
        if build.returncode or not binary.is_file():
            raise RuntimeError((build.stdout + build.stderr).decode(errors="replace"))
        if args.keep:
            with args.keep.open("xb") as out, binary.open("rb") as source:
                shutil.copyfileobj(source, out)
            args.keep.chmod(0o700)
        run(binary, work)


if __name__ == "__main__":
    main()
