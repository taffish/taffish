"""Follow a backend request through real Flow launchers without running containers."""

import os
from pathlib import Path
import subprocess


root = Path(os.environ["TAFFISH_TEST_TMP_ROOT"]).resolve() / "flow-backend"
commands = root / "bin"
commands.mkdir(parents=True)
events = root / "events"
taf = os.environ["TAF_BIN"]
env = dict(os.environ, PATH=f"{commands}:/usr/bin:/bin", FLOW_ROOT=str(root),
           TAFFISH=os.environ["TAFFISH_BIN"], TAF_HISTORY_MODE="off")
env.pop("TAFFISH_INTERNAL_FLOW_BACKEND", None)


def stub(name, body):
    path = commands / name
    path.write_text("#!/bin/sh\n" + body)
    path.chmod(0o700)


# Docker and Podman see a cache hit. Reject any unexpected backend operation.
for engine in ("docker", "podman", "apptainer"):
    stub(engine, r'''
case "$1" in
    image) exit 0 ;;
    run)
        for step do :; done
        printf '%s %s\n' "${0##*/}" "$step" ;;
    *) echo "Unexpected backend call: $0 $*" >&2; exit 92 ;;
esac
''')


def project(name, kind, source):
    cwd = root / name
    subprocess.run([taf, "new", name, kind], cwd=root, env=env, check=True, timeout=30)
    (cwd / "src/main.taf").write_text(source)
    subprocess.run([taf, "build"], cwd=cwd, env=env, check=True, timeout=30)
    # Observe each argument, then delegate to the unmodified generated wrapper.
    stub(f"taf-{name}-v0.1.0-r1", r'''
name=${0##*/}
{
    printf '%s\t%s' "$name" "${TAFFISH_INTERNAL_FLOW_BACKEND-unset}"
    printf '\t%s' "$@"
    printf '\n'
} >> "$FLOW_ROOT/events"
exec "$FLOW_ROOT/@name@/target/$name" "$@"
'''.replace("@name@", name))
    return cwd


def call(name):
    return f"""<taffish>
[[taf: taf-{name}-v0.1.0-r1 'two words' '' --backend app ]]
echo "shell=${{TAFFISH_CONTAINER_BACKEND}}/${{TAFFISH_INTERNAL_FLOW_BACKEND-unset}}"
"""


project("leaf", "--tool", "<container:probe:1>\nprintf leaf\n")
project("bridge", "--flow", """<docker:probe:1>
printf fixed
<docker/container:probe:1>
printf mixed
""" + call("leaf"))
parent = project("parent", "--flow", call("bridge"))


def check(ambient, *args, exported=None):
    events.write_text("")
    context = dict(env, TAFFISH_CONTAINER_BACKEND=ambient)
    output = subprocess.check_output([taf, *args], cwd=parent, env=context, timeout=30)
    if exported:
        # Exported scripts must resolve child defaults when the script runs.
        context["TAFFISH_CONTAINER_BACKEND"] = ambient = exported
        output = subprocess.check_output(["sh"], input=output, cwd=parent, env=context, timeout=30)

    request = args[2] if len(args) == 3 else "unset"
    selected = ambient if request == "unset" else request
    expected = (f"docker fixed\n{selected} mixed\n{selected} leaf\n"
                + f"shell={ambient}/unset\n" * 2).encode()
    invocations = [line.split("\t") for line in events.read_text().splitlines()]
    assert output == expected, (args, expected, output, invocations)
    assert invocations == [
        [f"taf-{name}-v0.1.0-r1", request, "--compile", "two words", "", "--backend", "app"]
        for name in ("bridge", "leaf")
    ], (args, invocations)


check("docker", "run", "-b", "podman")
check("docker", "run", "--backend", "podman")
check("podman", "run", "--backend", "docker")
check("podman", "run")
check("docker", "compile", exported="podman")

# A swallowed option would run the Flow with the default backend.
for flag in ("-b", "--backend"):
    events.write_text("")
    result = subprocess.run([taf, "run", flag], cwd=parent, env=env,
                            capture_output=True, timeout=30)
    assert result.returncode == 1 and b"--backend" in result.stderr, result
    assert not events.read_bytes(), flag
