"""Run generated shell with recording backends, never real engines or shared caches."""

import os
from pathlib import Path
import subprocess
import sys


backend, scenario = sys.argv[1:]
root = Path(os.environ["TAFFISH_TEST_TMP_ROOT"]).resolve() / f"runtime-{backend}-{scenario}"
bin_dir = root / "bin"
bin_dir.mkdir(parents=True)
home = root / ("""home [1]$1"it's""" if scenario == "paths" else "home")
home.mkdir()
cache = root / "images/sif/probe_1.sif"
cache.parent.mkdir(parents=True)
events = root / "events"
apptainer = backend == "apptainer"
probe = [] if apptainer else ["image"]
start = "exec" if apptainer else "run"
env = dict(os.environ, HOME=str(home), PATH=f"{bin_dir}:/usr/bin:/bin",
           LC_ALL=os.environ["TAFFISH_TEST_UTF8_LOCALE"], TAFFISH_CONTAINER_BACKEND=backend,
           TAFFISH_USER_HOME=str(root/"user"), TAFFISH_SYSTEM_HOME=str(root),
           RECORD=str(root), CACHE=str(cache), PULL_RC="0", TOOL_RC="0")

stub = r'''#!/bin/sh
[ "$1" != --quiet ] || shift
echo "$1" >> "$RECORD/events"
case "$1" in
    image) [ -f "$CACHE" ] ;;
    pull)
        echo pull-out
        echo pull-err >&2
        [ "$PULL_RC" -eq 0 ] || exit "$PULL_RC"
        : > "$CACHE" ;;
    run|exec)
        printf '%s\000' "$HOME" "$@" > "$RECORD/args"
        echo tool-err >&2
        cat
        exit "$TOOL_RC" ;;
    *) exit 92 ;;
esac
'''
for name in ("docker", "podman", "apptainer", "mksquashfs"):
    path = bin_dir / name
    path.write_text(stub if name == backend else "#!/bin/sh\nexit 93\n")
    path.chmod(0o700)


def compile_script(cwd, extra=""):
    source = "<container:probe:1>\ncat\n" + extra
    script = cwd / "run.sh"
    events.write_bytes(b"")
    with script.open("wb") as output:
        subprocess.run([env["TAFFISH_BIN"]], cwd=cwd, env=env, input=source.encode(),
                       stdout=output, check=True, timeout=30)
    assert not events.read_bytes(), "backend invoked during compilation"
    subprocess.run(["sh", "-n", script], check=True)
    return script


def execute(script, operations, data=b"", status=0, merged=False):
    events.write_bytes(b"")
    p = subprocess.run(["sh", script], cwd=script.parent, env=env, input=data,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT if merged else subprocess.PIPE,
                       timeout=30)
    trace = events.read_text().splitlines()
    assert (p.returncode, trace) == (status, probe + operations), (p, trace)
    if merged:
        assert p.stdout.endswith(data) and b"pull-out\n" in p.stdout, p
        return
    assert p.stdout == data, p
    for marker in (b"pull-out\n", b"pull-err\n"):
        assert p.stderr.count(marker) == int("pull" in operations), p
    assert p.stderr.count(b"tool-err\n") == int(start in operations), p


if scenario == "streams":
    script = compile_script(root)
    for payload in (b"DATA\t42\n", b"", b"NO-LF"):
        cache.unlink(missing_ok=True)
        execute(script, ["pull", start], payload)
        execute(script, [start], payload)
    cache.unlink()
    execute(script, ["pull", start], b"DATA\n", merged=True)
    cache.unlink()
    env["TOOL_RC"] = "17"
    execute(script, ["pull", start], b"partial", status=17)
elif scenario == "pull-failure":
    env["PULL_RC"] = "23"
    script = compile_script(root, '<shell>\necho continued >> "$RECORD/events"\n')
    execute(script, ["pull"], status=1 if apptainer else 23)
elif scenario == "paths":
    cache.touch()
    for name in ("run$1", "run[1]", 'run"1', "run'1", "test 中文"):
        cwd = root / name
        cwd.mkdir()
        execute(compile_script(cwd), [start])
        args = (root / "args").read_bytes().decode().split("\0")
        work, mount = ("--pwd", "--bind") if apptainer else ("-w", "-v")
        assert args[args.index(work) + 1] == str(cwd), args
        assert [v for k, v in zip(args, args[1:]) if k == mount] == [
            f"{home}:{home}", f"{cwd}:{cwd}"
        ], args
        if apptainer:
            assert args[0] == str(home), args
        else:
            assert f"HOME={home}" in args, args
else:
    raise ValueError(scenario)
