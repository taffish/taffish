# External conformance tests for real taf project workflows.
# This file is sourced by test/run-tests.sh.

_taf_project_artifact_fingerprint() {
  wrapper=$1
  snapshot=$2
  {
    printf 'wrapper '
    cksum "$wrapper"
    find "$snapshot" -type d -print | LC_ALL=C sort | sed 's/^/directory /'
    find "$snapshot" -type f -print | LC_ALL=C sort | while IFS= read -r file; do
      printf 'file '
      cksum "$file"
    done
  } | LC_ALL=C sort
}

_taf_project_mtime() {
  path=$1
  case "$(uname -s)" in
    Darwin) stat -f '%m' "$path" ;;
    Linux) stat -c '%Y' "$path" ;;
    *) return 1 ;;
  esac
}

_taf_project_case_new_check_compile_from_nested() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-nested
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new external-flow --flow >/dev/null || exit 1
    cd external-flow/src || exit 1
    "$TAF_BIN" check >/dev/null || exit 1
    shell=$("$TAF_BIN" compile) || exit 1
    output=$(printf '%s\n' "$shell" | sh) || exit 1
    assert_eq "<flow>[external-flow: 0.1.0] Hello, World!" "$output" \
      "taf compile from nested project" || exit 1
  )
}

_taf_project_case_flow_dependency_identity() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-dependency-identity
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new parent --flow >/dev/null || exit 1
    cd parent || exit 1
    cp taffish.toml "$dir/base.toml" || exit 1
    printf '%s\n' '<taffish>' '[[taf: taf-demo-v1-v2-r1 ]]' > src/main.taf
    printf '\n[dependencies]\ntaf-demo = "1-v2-r1"\n' >> taffish.toml
    "$TAF_BIN" check >/dev/null || exit 1
    "$TAF_BIN" build >/dev/null || exit 1
    grep -Fx 'taf-demo = "1-v2-r1"' taffish.toml || exit 1
    cmp taffish.toml target/.taf-parent-v0.1.0-r1/taffish.toml || exit 1
    "$TAF_BIN" check >/dev/null || exit 1

    printf 'taf-demo-v1 = "2-r1"\n' >> taffish.toml
    cp taffish.toml "$dir/ambiguous.toml" || exit 1
    for action in check build; do
      capture_command "$TAF_BIN" "$action"
      assert_capture_failure "ambiguous flow dependency on $action" || exit 1
      assert_contains "$TAFFISH_CAPTURE_OUTPUT" "taf-demo-v1-v2-r1" "ambiguous command" || exit 1
      cmp taffish.toml "$dir/ambiguous.toml" || exit 1
    done

    # Rebuilding a bare call alongside a pinned one must keep both dependencies.
    export PATH="$dir:$PATH" TAF_HISTORY_MODE=off
    for cmd in taf-demo taf-demo-v1.0-r1; do
      cat > "$dir/$cmd" <<'SH'
#!/bin/sh
[ "$1" = --compile ] || exit 1
printf '#!/bin/sh\necho %s\n' "${0##*/}"
SH
      chmod +x "$dir/$cmd" || exit 1
    done
    for first in taf-demo taf-demo-v1.0-r1; do
      if [ "$first" = taf-demo ]; then
        second=taf-demo-v1.0-r1
        expected='taf-demo = ["latest", "1.0-r1"]'
      else
        second=taf-demo
        expected='taf-demo = ["1.0-r1", "latest"]'
      fi
      cp "$dir/base.toml" taffish.toml || exit 1
      printf '%s\n' '<taffish>' "[[taf: $first ]]" "[[taf: $second ]]" > src/main.taf
      "$TAF_BIN" build >/dev/null || exit 1
      grep -Fx "$expected" taffish.toml || exit 1
      cp taffish.toml "$dir/once.toml" || exit 1
      "$TAF_BIN" build >/dev/null || exit 1
      cmp "$dir/once.toml" taffish.toml || exit 1
      cmp taffish.toml target/.taf-parent-v0.1.0-r1/taffish.toml || exit 1
      "$TAF_BIN" check >/dev/null || exit 1
      output=$(target/taf-parent-v0.1.0-r1) || exit 1
      assert_eq "$(printf '%s\n' "$first" "$second")" "$output" "mixed dependency order" || exit 1
    done
  )
}

_taf_project_case_interface_author_check() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-interface
  fixture=$TAFFISH_TEST_REPO_ROOT/test/taf-project/interface-v1.cwl
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    export TAFFISH_LANGUAGE=en
    "$TAF_BIN" new contract-demo --tool >/dev/null || exit 1
    cd contract-demo/src || exit 1
    interface=../docs/interface.cwl
    [ -s "$interface" ] || { harness_fail "new --tool did not create docs/interface.cwl"; exit 1; }
    [ -s ../docs/help.md ] || { harness_fail "new --tool omitted docs/help.md"; exit 1; }

    capture_command "$TAF_BIN" check
    assert_capture_success "new template from nested directory" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "template" "new interface status" || exit 1
    python3 - "$interface" <<'PY' || exit 1
import json, pathlib, sys
template = json.loads(pathlib.Path(sys.argv[1]).read_bytes())
assert template["taffish:profile"] == "help-v1"
assert template["taffish:baseLanguage"] == "en"
assert template["taffish:app"]["appName"] == "contract-demo"
PY
    shell=$("$TAF_BIN" compile) || exit 1

    cp "$fixture" "$interface" || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_success "ready interface" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "ready" "author status" || exit 1
    cmp "$fixture" "$interface" || exit 1
    wrapper=../target/taf-contract-demo-v0.1.0-r1
    "$TAF_BIN" build >/dev/null || exit 1
    cp "$wrapper" "$dir/wrapper" || exit 1

    sed 's/0\.1\.0-r1/0.1.0-r2/' "$fixture" >"$interface" || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_failure "different packaging revision" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "interface.cwl" "diagnostic path" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "version" "diagnostic field" || exit 1
    compiled=$("$TAF_BIN" compile) || exit 1
    assert_eq "$shell" "$compiled" "compile with rejected optional description" || exit 1
    # Local installation consumes the executable project even when authoring
    # checks reject its optional description. Use this case's own user home.
    capture_command env TAFFISH_USER_HOME="$dir/installed" "$TAF_BIN" install --user --from ..
    assert_capture_success "local installation with invalid optional interface" || exit 1
    [ -x "$dir/installed/bin/taf-contract-demo" ] || exit 1

    sed 's/help-v1/help-v1-future/' "$fixture" >"$interface" || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_failure "unknown profile" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "unsupported at /taffish:profile" "unknown profile category" || exit 1
    compiled=$("$TAF_BIN" compile) || exit 1
    assert_eq "$shell" "$compiled" "compile with unsupported interface" || exit 1
    "$TAF_BIN" build >/dev/null || exit 1
    cmp "$wrapper" "$dir/wrapper" || exit 1

    mv "$interface" "$dir/unsupported.cwl" || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_success "legacy project without interface" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "missing" "legacy interface status" || exit 1
    compiled=$("$TAF_BIN" compile) || exit 1
    assert_eq "$shell" "$compiled" "compile without interface" || exit 1
    "$TAF_BIN" build >/dev/null || exit 1
    cmp "$wrapper" "$dir/wrapper" || exit 1
    [ ! -e "$interface" ] || exit 1
  )
}

_taf_project_case_smoke_placeholder_boundary() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-smoke-placeholder
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new autodock4 --tool --docker --no-actions >/dev/null || exit 1
    toml=autodock4/taffish.toml
    sed \
      -e 's/exist = \["TODO"\]/exist = ["autodock4"]/' \
      -e 's/test = \["TODO --help"\]/test = ["autodock4 --help"]/' \
      "$toml" > "$toml.tmp" || exit 1
    mv "$toml.tmp" "$toml" || exit 1

    cd autodock4 || exit 1
    capture_command env TAFFISH_LANGUAGE=en "$TAF_BIN" check
    assert_capture_success "smoke command containing TODO substring" || exit 1

    sed 's/exist = \["autodock4"\]/exist = ["TODO"]/' \
      taffish.toml > taffish.toml.tmp || exit 1
    mv taffish.toml.tmp taffish.toml || exit 1
    capture_command env TAFFISH_LANGUAGE=en "$TAF_BIN" check
    assert_capture_failure "exact smoke TODO placeholder" || exit 1
    output=$TAFFISH_CAPTURE_OUTPUT
    expected='contains TODO placeholder: "TODO".
  Replace default smoke checks'
    assert_contains "$output" "$expected" \
      "smoke placeholder diagnostic preserves line break" || exit 1
    assert_not_contains "$output" '.n  Replace default smoke checks' \
      "smoke placeholder diagnostic has no literal n escape" || exit 1
  )
}

_taf_project_case_build_wrapper_run_compile_help() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-build-wrapper
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    # This case tests the wrapper. Finish its history write before temporary-home cleanup.
    export TAF_HISTORY_MODE=sync
    "$TAF_BIN" new wrapper-flow --flow >/dev/null || exit 1
    cd wrapper-flow || exit 1
    cat > docs/help.md <<'HELP'
# wrapper-flow help

This help text is frozen into the built wrapper.
HELP
    "$TAF_BIN" build >/dev/null || exit 1
    wrapper=target/taf-wrapper-flow-v0.1.0-r1
    assert_executable "$wrapper" || exit 1

    help_output=$("$wrapper" --help) || exit 1
    assert_contains "$help_output" "wrapper-flow help" "built wrapper help" || exit 1

    compile_output=$("$wrapper" --compile) || exit 1
    assert_contains "$compile_output" "<flow>[wrapper-flow: 0.1.0] Hello, World!" \
      "built wrapper compile" || exit 1

    run_output=$("$wrapper") || exit 1
    assert_eq "<flow>[wrapper-flow: 0.1.0] Hello, World!" "$run_output" \
      "built wrapper run" || exit 1
  )
}

_taf_project_case_build_uses_frozen_snapshot() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-frozen
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new frozen-flow --flow >/dev/null || exit 1
    cd frozen-flow || exit 1
    "$TAF_BIN" build >/dev/null || exit 1
    wrapper=target/taf-frozen-flow-v0.1.0-r1
    assert_executable "$wrapper" || exit 1

    cat > src/main.taf <<'TAF'
<taffish>
echo 'LIVE SOURCE CHANGED'
TAF

    run_output=$("$wrapper") || exit 1
    assert_eq "<flow>[frozen-flow: 0.1.0] Hello, World!" "$run_output" \
      "built wrapper uses frozen snapshot" || exit 1

    live_shell=$("$TAF_BIN" compile) || exit 1
    assert_contains "$live_shell" "LIVE SOURCE CHANGED" "live project compile sees changed source" || exit 1
  )
}

_taf_project_case_wrapper_pipeline_concurrency() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-wrapper-pipeline
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new pipe-tool --tool >/dev/null || exit 1
    cd pipe-tool || exit 1
    cat > src/main.taf <<'TAF'
<taf-app:shell>
::*ARGV*::
TAF
    "$TAF_BIN" build >/dev/null || exit 1
    wrapper=$PWD/target/taf-pipe-tool-v0.1.0-r1
    assert_executable "$wrapper" || exit 1

    pids=
    for worker in 1 2 3 4 5 6
    do
      (
        TAF_HISTORY_MODE=off "$wrapper" echo "pipeline-$worker" |
          TAF_HISTORY_MODE=off "$wrapper" cat
      ) >"$dir/pipeline-$worker.log" 2>&1 &
      pids="$pids $!"
    done

    failed=0
    worker=1
    for pid in $pids
    do
      if ! wait "$pid"; then
        failed=1
      fi
      expected="pipeline-$worker"
      actual=$(cat "$dir/pipeline-$worker.log")
      if [ "$actual" != "$expected" ]; then
        printf 'wrapper pipeline %s expected %s, got:\n%s\n' \
          "$worker" "$expected" "$actual" >&2
        failed=1
      fi
      worker=$((worker + 1))
    done
    [ "$failed" -eq 0 ] || exit 1
  )
}

_taf_project_case_wrapper_history_concurrency() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-wrapper-history
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    TAF_HISTORY_MODE=off "$TAF_BIN" new history-tool --tool >/dev/null || exit 1
    cd history-tool || exit 1
    cat > src/main.taf <<'TAF'
<taf-app:shell>
::*ARGV*::
TAF
    TAF_HISTORY_MODE=off "$TAF_BIN" build >/dev/null || exit 1
    wrapper=$PWD/target/taf-history-tool-v0.1.0-r1
    assert_executable "$wrapper" || exit 1
    env LC_ALL="$TAFFISH_TEST_UTF8_LOCALE" LANG="$TAFFISH_TEST_UTF8_LOCALE" \
      python3 "$TAFFISH_TEST_REPO_ROOT/test/taf-project/history-concurrency.py" "$wrapper" "$dir"
  )
}

_taf_project_case_unicode_build_and_history() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-unicode/项目目录
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    env LC_ALL="$TAFFISH_TEST_UTF8_LOCALE" LANG="$TAFFISH_TEST_UTF8_LOCALE" \
      TAF_HISTORY_MODE=off "$TAF_BIN" new unicode-flow --flow >/dev/null || exit 1
    cd unicode-flow || exit 1
    mkdir -p src/数据 docs/说明
    printf '%s\n' '冻结的数据文件' > src/数据/输入.txt
    printf '\000\377\r\n' > src/数据/原始.bin || exit 1
    printf '%s\n' '构建说明' > docs/说明/构建.md
    [ -s docs/interface.cwl ] || exit 1
    printf ' \r\n' >> docs/interface.cwl || exit 1
    cat > src/main.taf <<'TAF'
<taffish>
printf '%s\n' '你好，构建'
TAF

    build_output=$(env LC_ALL="$TAFFISH_TEST_UTF8_LOCALE" \
      LANG="$TAFFISH_TEST_UTF8_LOCALE" TAF_HISTORY_MODE=sync \
      "$TAF_BIN" build) || exit 1
    assert_contains "$build_output" "built command" "Unicode project build" || exit 1

    wrapper=target/taf-unicode-flow-v0.1.0-r1
    snapshot=target/.taf-unicode-flow-v0.1.0-r1
    assert_executable "$wrapper" || exit 1
    [ -f "$snapshot/src/数据/输入.txt" ] || \
      harness_fail "Unicode source file was not frozen"
    [ -f "$snapshot/docs/说明/构建.md" ] || \
      harness_fail "Unicode docs file was not frozen"
    cmp src/数据/原始.bin "$snapshot/src/数据/原始.bin" || exit 1
    cmp docs/interface.cwl "$snapshot/docs/interface.cwl" || exit 1

    output=$(env LC_ALL="$TAFFISH_TEST_UTF8_LOCALE" \
      LANG="$TAFFISH_TEST_UTF8_LOCALE" TAF_HISTORY_MODE=off "$wrapper") || exit 1
    assert_eq "你好，构建" "$output" "Unicode built wrapper output" || exit 1

    history_file=$TAFFISH_USER_HOME/logs/history.jsonl
    [ -f "$history_file" ] || harness_fail "Unicode build history is missing"
    python3 - "$history_file" "$PWD" "$snapshot" "$wrapper" <<'PY'
import hashlib
import json
import os
from pathlib import Path
import sys

path, project_root, snapshot, wrapper = sys.argv[1:]
# Independently check the persisted v1 hashes, including Unicode name lengths.
root = Path(snapshot)
manifest = json.loads((root / ".taf-build.json").read_text(encoding="utf-8"))
assert manifest["schema"] == "taffish.build/v1", manifest
entries = []
for item in root.rglob("*"):
    name = item.relative_to(root).as_posix()
    if name == ".taf-build.json":
        continue
    if item.is_dir():
        line = f"D:{len(name)}:{name}\n"
    else:
        digest = hashlib.sha256(item.read_bytes()).hexdigest()
        line = f"F:{len(name)}:{name}:{digest}\n"
    entries.append((name, line))
inventory = "".join(line for _, line in sorted(entries)).encode("utf-8")
assert manifest["source_sha256"] == hashlib.sha256(inventory).hexdigest(), manifest
assert manifest["wrapper_sha256"] == hashlib.sha256(Path(wrapper).read_bytes()).hexdigest(), manifest

with open(path, "r", encoding="utf-8") as handle:
    records = [json.loads(line) for line in handle if line.strip()]
matches = [record for record in records if record.get("event") == "build"]
assert matches, records
expected_root = os.path.realpath(project_root)
assert any(
    os.path.realpath(record.get("project_root", "")) == expected_root
    for record in matches
), matches
PY
  )
}

_taf_project_case_utf8_project_writes() {
  env LC_ALL="$TAFFISH_TEST_UTF8_LOCALE" LANG="$TAFFISH_TEST_UTF8_LOCALE" \
    TAF_HISTORY_MODE=off python3 - <<'PY'
import os
from pathlib import Path
import stat
import subprocess

root = Path(os.environ["TAFFISH_TEST_TMP_ROOT"]) / "项目 目录"
root.mkdir()
taf = os.environ["TAF_BIN"]
subprocess.run([taf, "new", "write-flow", "--flow"], cwd=root, check=True)
project = root / "write-flow"
manifest = project / "taffish.toml"
main = project / "src/入口.taf"
(project / "src/main.taf").rename(main)
text = "中文 café 𝄞".encode("utf-8")
original = b"# " + text + b"\n" + manifest.read_bytes().replace(b"src/main.taf", "src/入口.taf".encode())
manifest.write_bytes(original)
manifest.chmod(0o640)
main.write_bytes(b"<shell>\nprintf '%s' '" + text + b"'\n")
assert subprocess.check_output([taf, "run"], cwd=project) == text
subprocess.run([taf, "build"], cwd=project, check=True)
assert subprocess.check_output(["target/taf-write-flow-v0.1.0-r1"], cwd=project) == text
assert manifest.read_bytes() == original

# Pipes carry bytes, even when there is no trailing newline.
main.write_bytes(b"<shell>\ncat\nprintf '%s' '" + text + b"' >&2\nexit 17\n")
data = text + b"\x00\xff"
result = subprocess.run([taf, "run"], cwd=project, input=data, capture_output=True, timeout=15)
assert (result.returncode, result.stdout, result.stderr) == (17, data, text), result

# Change dependencies once, then prove that an unchanged build skips the write.
main.write_bytes(b"<taffish>\n[[taf: taf-demo-v1.2-r1 ]]\n")
subprocess.run([taf, "build"], cwd=project, check=True)
expected = original.rstrip(b"\n") + b'\n\n[dependencies]\ntaf-demo = "1.2-r1"\n'
assert manifest.read_bytes() == expected
assert stat.S_IMODE(manifest.stat().st_mode) == 0o640
os.utime(manifest, (946684800, 946684800))
before = manifest.stat()
subprocess.run([taf, "build"], cwd=project, check=True)
after = manifest.stat()
assert manifest.read_bytes() == expected
assert (before.st_ino, before.st_mtime_ns) == (after.st_ino, after.st_mtime_ns), (before, after)
PY
}

_taf_project_case_run_stdin_process_boundary() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-run-stdin
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new stdin-flow --flow >/dev/null || exit 1
    cd stdin-flow || exit 1
    cat > src/main.taf <<'TAF'
RUN
<shell>
cat
TAF

    TAF_BIN="$TAF_BIN" PROJECT_DIR="$PWD" python3 - <<'PY'
import os
import pty
import subprocess
import tempfile

taf = os.environ["TAF_BIN"]
project = os.environ["PROJECT_DIR"]
env = os.environ.copy()

without_input = subprocess.run(
    [taf, "run"],
    cwd=project,
    env=env,
    stdin=subprocess.DEVNULL,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    timeout=10,
    check=False,
)
assert without_input.returncode == 0, without_input.stderr.decode(errors="replace")
assert without_input.stdout == b"", (
    f"taf run with /dev/null produced {without_input.stdout!r}; "
    f"stderr={without_input.stderr!r}"
)

terminal_master, terminal_slave = pty.openpty()
try:
    terminal_input = subprocess.run(
        [taf, "run"],
        cwd=project,
        env=env,
        stdin=terminal_slave,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=10,
        check=False,
    )
finally:
    os.close(terminal_slave)
    os.close(terminal_master)
assert terminal_input.returncode == 0, terminal_input.stderr.decode(errors="replace")
assert terminal_input.stdout == b"", (
    f"taf run inherited terminal stdin unexpectedly: "
    f"stdout={terminal_input.stdout!r}; stderr={terminal_input.stderr!r}"
)

with tempfile.TemporaryFile() as redirected_input:
    redirected_input.write(b"file-data\nsecond-file-line\n")
    redirected_input.seek(0)
    with_file = subprocess.run(
        [taf, "run"],
        cwd=project,
        env=env,
        stdin=redirected_input,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=10,
        check=False,
    )
assert with_file.returncode == 0, with_file.stderr.decode(errors="replace")
assert with_file.stdout == b"file-data\nsecond-file-line\n", (
    f"taf run did not forward file stdin: stdout={with_file.stdout!r}; "
    f"stderr={with_file.stderr!r}"
)

with_input = subprocess.run(
    [taf, "run"],
    cwd=project,
    env=env,
    input=b"pipe-data\nsecond-line\n",
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    timeout=10,
    check=False,
)
assert with_input.returncode == 0, with_input.stderr.decode(errors="replace")
assert with_input.stdout == b"pipe-data\nsecond-line\n", (
    f"taf run did not forward piped stdin: stdout={with_input.stdout!r}; "
    f"stderr={with_input.stderr!r}"
)

# CCL 1.14 can fail before Lisp starts if fd 0 is closed. Probe startup
# independently of run. Official builds must exercise actual closed fds.
boot = subprocess.run(["/bin/sh", "-c", 'exec "$1" --version <&-', "sh", taf],
                      env=env, capture_output=True, timeout=15)
redirect = ("<&-", ">&-", "2>&-")
if boot.returncode == 255 and boot.stderr.startswith(b"Couldn't load lisp heap image from "):
    print("CCL cannot start with closed stdin. Testing explicit /dev/null redirections.")
    redirect = ("</dev/null", ">/dev/null", "2>/dev/null")
else:
    assert boot.returncode == 0, boot

# Closing one stream must not disturb the other two or start the script twice.
with open("src/main.taf", "w") as source:
    source.write("RUN\n<shell>\nprintf x >> ran\ncat\nprintf diagnostic >&2\nexit 23\n")
data = b"raw\x00\xff\n"
for mask in range(8):
    close = " ".join(redir for bit, redir in enumerate(redirect) if mask & (1 << bit))
    result = subprocess.run(
        ["/bin/sh", "-c", 'exec "$1" run ' + close, "sh", taf],
        cwd=project, env=dict(env, TAF_HISTORY_MODE="off"),
        input=data, capture_output=True, timeout=20,
    )
    assert result.returncode == 23, (mask, result)
    assert result.stdout == (b"" if mask & 3 else data), (mask, result)
    assert result.stderr == (b"" if mask & 4 else b"diagnostic"), (mask, result)
    with open("ran", "rb") as marker:
        assert marker.read() == b"x" * (mask + 1), mask
PY
  )
}

_taf_project_case_run_concurrent_temp_directories() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-run-concurrent
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new overlapping --flow >/dev/null || exit 1
    cat > overlapping/src/main.taf <<'TAF'
RUN
<shell>
printf '%s\n' "$0" > "$RUN_MARKER"
while [ ! -f "$RUN_RELEASE" ]; do sleep 0.05; done
test -f "$0" || exit 23
printf '%s\n' "$RUN_NAME"
if [ "$RUN_NAME" = second ]; then echo 'second diagnostic' >&2; exit 17; fi
TAF
    python3 "$TAFFISH_TEST_REPO_ROOT/test/taf-project/run-concurrency.py" "$TAF_BIN" "$dir"
  )
}

_taf_project_case_build_nested_documents() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-build-nested-documents
  mkdir -p "$dir" || return 1
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new nested-docs --flow >/dev/null || exit 1
    cd nested-docs || exit 1
    # A pre-interface App with empty directories, repeated leaf names and binary data.
    rm docs/interface.cwl || exit 1
    mkdir -p 'docs/empty section/child' || exit 1
    i=0
    while [ "$i" -lt 60 ]; do
      chapter="docs/guide $i"
      mkdir "$chapter" || exit 1
      printf '%s\000%s\n' "$i" 'chapter' > "$chapter/chapter.txt" || exit 1
      i=$((i + 1))
    done
    printf 'ordinary nested document\n' > 'docs/guide 0/.taf-build.json' || exit 1
    snapshot=target/.taf-nested-docs-v0.1.0-r1
    output=$(TAFFISH_LANGUAGE=en "$TAF_BIN" build) || exit 1
    assert_contains "$output" "built command" "first nested build" || exit 1
    diff -r docs "$snapshot/docs" || exit 1
    output=$(TAFFISH_LANGUAGE=en "$TAF_BIN" build) || exit 1
    assert_contains "$output" "command is up to date" "unchanged nested build" || exit 1
    printf 'modified\n' >> 'docs/guide 59/chapter.txt' || exit 1
    output=$(TAFFISH_LANGUAGE=en "$TAF_BIN" build) || exit 1
    assert_contains "$output" "built command" "nested source change" || exit 1
    diff -r docs "$snapshot/docs" || exit 1
  )
}

_taf_project_case_build_literal_document_paths() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-build-literal-documents
  mkdir -p "$dir" || return 1
  (
    cd "$dir" || exit 1
    old=${TAFFISH_TEST_V012_BIN:-}
    if [ -n "$old" ]; then
      TAFFISH="$old/taffish" "$old/taf" new legacy-docs --flow >/dev/null || exit 1
    else
      "$TAF_BIN" new legacy-docs --flow >/dev/null || exit 1
    fi
    cd legacy-docs || exit 1
    rm -f docs/interface.cwl || exit 1
    mkdir 'docs/[draft]' || exit 1
    printf 'literal file\n' > 'docs/notes[1].md' || exit 1
    printf 'literal directory\n' > 'docs/[draft]/part.md' || exit 1
    snapshot=target/.taf-legacy-docs-v0.1.0-r1
    export TAFFISH_LANGUAGE=en
    "$TAF_BIN" check >/dev/null || exit 1
    output=$("$TAF_BIN" build) || exit 1
    assert_contains "$output" "built command" "cold literal path build" || exit 1
    diff -r docs "$snapshot/docs" || exit 1
    if [ -n "$old" ]; then
      mv target ../candidate-target || exit 1
      TAFFISH="$old/taffish" "$old/taf" build >/dev/null || exit 1
      diff -r docs "$snapshot/docs" || exit 1
    fi
    output=$("$TAF_BIN" build) || exit 1
    assert_contains "$output" "command is up to date" "reuse literal path snapshot" || exit 1
    printf 'changed\n' >> 'docs/[draft]/part.md' || exit 1
    output=$("$TAF_BIN" build) || exit 1
    assert_contains "$output" "built command" "changed literal document" || exit 1
    diff -r docs "$snapshot/docs" || exit 1
  )
}

_taf_project_case_build_is_idempotent_and_exact() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-build-idempotent
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new idempotent-flow --flow >/dev/null || exit 1
    cd idempotent-flow || exit 1

    sed 's/version = "0.1.0"/version = "492"/' \
      taffish.toml > taffish.toml.tmp || exit 1
    mv taffish.toml.tmp taffish.toml || exit 1

    first_output=$(TAFFISH_LANGUAGE=en "$TAF_BIN" build) || exit 1
    wrapper=target/taf-idempotent-flow-v492-r1
    snapshot=target/.taf-idempotent-flow-v492-r1
    manifest=$snapshot/.taf-build.json
    assert_contains "$first_output" "built command" "first build status" || exit 1
    assert_executable "$wrapper" || exit 1
    [ -f "$manifest" ] || {
      printf 'build manifest is missing: %s\n' "$manifest" >&2
      exit 1
    }
    build_residue=$(find target \( -name '*wrapper-tmp-*' \
      -o -name '*wrapper-backup-*' -o -name '*build-tmp-*' \
      -o -name '*build-backup-*' \) -print)
    [ -z "$build_residue" ] || {
      printf 'first dotless-version build left transaction residue:\n%s\n' \
        "$build_residue" >&2
      exit 1
    }

    fingerprint_before=$(_taf_project_artifact_fingerprint "$wrapper" "$snapshot") || exit 1
    wrapper_mtime_before=$(_taf_project_mtime "$wrapper") || exit 1
    manifest_mtime_before=$(_taf_project_mtime "$manifest") || exit 1
    printf 'legacy residue\n' > target/taf-idempotent-flow-v492-r1.wrapper-tmp-legacy
    sleep 1
    second_output=$(TAFFISH_LANGUAGE=en "$TAF_BIN" build) || exit 1
    fingerprint_after=$(_taf_project_artifact_fingerprint "$wrapper" "$snapshot") || exit 1
    assert_contains "$second_output" "command is up to date" \
      "second build status" || exit 1
    assert_eq "$fingerprint_before" "$fingerprint_after" \
      "second build preserves artifact content" || exit 1
    assert_eq "$wrapper_mtime_before" "$(_taf_project_mtime "$wrapper")" \
      "second build preserves wrapper mtime" || exit 1
    assert_eq "$manifest_mtime_before" "$(_taf_project_mtime "$manifest")" \
      "second build preserves manifest mtime" || exit 1
    [ ! -e target/taf-idempotent-flow-v492-r1.wrapper-tmp-legacy ] || {
      printf 'build did not remove legacy non-hidden wrapper residue\n' >&2
      exit 1
    }

    printf 'unexpected residue\n' > "$snapshot/help2.md"
    mkdir -p "$snapshot/docs2/nested" "$snapshot/src2"
    cleanup_output=$(TAFFISH_LANGUAGE=en "$TAF_BIN" build) || exit 1
    assert_contains "$cleanup_output" "built command" \
      "abnormal snapshot is rebuilt" || exit 1
    [ ! -e "$snapshot/help2.md" ] || {
      printf 'build preserved unexpected help2.md\n' >&2
      exit 1
    }
    [ ! -e "$snapshot/docs2" ] || {
      printf 'build preserved unexpected docs2 directory\n' >&2
      exit 1
    }
    [ ! -e "$snapshot/src2" ] || {
      printf 'build preserved unexpected src2 directory\n' >&2
      exit 1
    }

    cat > src/main.taf <<'TAF'
<taffish>
echo 'REBUILT SOURCE'
TAF
    cat > docs/help.md <<'HELP'
# idempotent-flow rebuilt help
HELP
    changed_output=$(TAFFISH_LANGUAGE=en "$TAF_BIN" build) || exit 1
    assert_contains "$changed_output" "built command" "changed source rebuild" || exit 1
    compile_output=$(TAF_HISTORY_MODE=off "$wrapper" --compile) || exit 1
    help_output=$("$wrapper" --help) || exit 1
    run_output=$(TAF_HISTORY_MODE=off "$wrapper") || exit 1
    assert_contains "$compile_output" "REBUILT SOURCE" \
      "rebuilt wrapper compile" || exit 1
    assert_contains "$help_output" "idempotent-flow rebuilt help" \
      "rebuilt wrapper help" || exit 1
    assert_eq "REBUILT SOURCE" "$run_output" "rebuilt wrapper run" || exit 1
    build_residue=$(find target \( -name '*wrapper-tmp-*' \
      -o -name '*wrapper-backup-*' -o -name '*build-tmp-*' \
      -o -name '*build-backup-*' \) -print)
    [ -z "$build_residue" ] || {
      printf 'rebuilt dotless-version project left transaction residue:\n%s\n' \
        "$build_residue" >&2
      exit 1
    }
  )
}

_taf_project_case_new_docker_workflow_contract() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-project-native-actions
  mkdir -p "$dir"
  (
    cd "$dir" || exit 1
    "$TAF_BIN" new native-actions --tool --docker >/dev/null || exit 1
    workflow=native-actions/.github/workflows/build-image.yml
    if [ ! -f "$workflow" ]; then
      printf 'taf new did not generate workflow: %s\n' "$workflow" >&2
      exit 1
    fi

    for required in \
      "actions/checkout@v6" \
      "docker/setup-buildx-action@v4" \
      "docker/login-action@v4" \
      "docker/build-push-action@v7" \
      "ubuntu-24.04-arm" \
      "source_ref:" \
      "platforms:" \
      'ref: ${{ env.SOURCE_REF }}' \
      "fromJSON(needs.prepare.outputs.matrix)" \
      "source_commit=" \
      'ref: ${{ needs.prepare.outputs.source_commit }}' \
      "docker buildx imagetools inspect" \
      "final manifest is missing declared platforms"
    do
      assert_contains "$(cat "$workflow")" "$required" \
        "generated native Actions workflow: $required" || exit 1
    done

    for forbidden in \
      "docker/setup-qemu-action" \
      "continue-on-error: true" \
      "publishing amd64-only manifest" \
      "signac"
    do
      if grep -F "$forbidden" "$workflow" >/dev/null 2>&1; then
        printf 'generated workflow contains forbidden legacy behavior: %s\n' "$forbidden" >&2
        exit 1
      fi
    done

    "$TAF_BIN" new native-no-actions --tool --docker --no-actions >/dev/null || exit 1
    if [ -e native-no-actions/.github/workflows/build-image.yml ]; then
      printf 'taf new --no-actions unexpectedly generated build-image.yml\n' >&2
      exit 1
    fi

    command -v python3 >/dev/null 2>&1 || {
      printf 'python3 is required to validate generated workflow scripts\n' >&2
      exit 1
    }

    extract_python_block() {
      wanted=$1
      output_file=$2
      awk -v wanted="$wanted" '
        /^          import json$/ { seen += 1 }
        seen == wanted && !capture { capture = 1 }
        capture && /^          PY$/ { exit }
        capture { sub(/^          /, ""); print }
      ' "$workflow" > "$output_file"
    }

    extract_python_block 1 native-actions/.workflow-prepare.py
    extract_python_block 3 native-actions/.workflow-verify-manifest.py
    python3 -m py_compile native-actions/.workflow-prepare.py || exit 1
    python3 -m py_compile native-actions/.workflow-verify-manifest.py || exit 1

    cd native-actions || exit 1
    cp taffish.toml .workflow-taffish.toml.original || exit 1
    source_commit=0123456789abcdef0123456789abcdef01234567

    set_build_platforms() {
      value=$1
      awk -v value="$value" '
        /^build_platforms = / {
          print "build_platforms = \"" value "\""
          found = 1
          next
        }
        { print }
        END { if (!found) exit 2 }
      ' taffish.toml > .workflow-taffish.toml.next || return 1
      mv .workflow-taffish.toml.next taffish.toml
    }

    restore_toml() {
      cp .workflow-taffish.toml.original taffish.toml
    }

    run_prepare() {
      source_ref=$1
      requested_platforms=$2
      env SOURCE_REF="$source_ref" \
          SOURCE_COMMIT="$source_commit" \
          REQUESTED_PLATFORMS="$requested_platforms" \
          python3 .workflow-prepare.py
    }

    expect_prepare_failure() {
      expected_message=$1
      source_ref=$2
      requested_platforms=$3
      set +e
      failure_output=$(run_prepare "$source_ref" "$requested_platforms" 2>&1)
      failure_status=$?
      set -e
      if [ "$failure_status" -eq 0 ]; then
        printf 'workflow prepare unexpectedly succeeded: %s\n' "$expected_message" >&2
        return 1
      fi
      assert_contains "$failure_output" "$expected_message" \
        "workflow prepare failure" || return 1
    }

    prepare_output=$(run_prepare refs/tags/v0.1.0-r1 "") || exit 1
    assert_contains "$prepare_output" '"runner":"ubuntu-24.04"' \
      "default amd64 native runner" || exit 1
    assert_contains "$prepare_output" '"runner":"ubuntu-24.04-arm"' \
      "default arm64 native runner" || exit 1
    assert_contains "$prepare_output" "taffish-amd64-$source_commit" \
      "default amd64 commit image" || exit 1
    assert_contains "$prepare_output" "taffish-arm64-$source_commit" \
      "default arm64 commit image" || exit 1

    set_build_platforms linux/amd64 || exit 1
    prepare_output=$(run_prepare refs/tags/v0.1.0-r1 "") || exit 1
    assert_contains "$prepare_output" '"runner":"ubuntu-24.04"' \
      "amd64-only native runner" || exit 1
    assert_not_contains "$prepare_output" 'ubuntu-24.04-arm' \
      "amd64-only excludes arm64 runner" || exit 1
    assert_not_contains "$prepare_output" 'taffish-arm64-' \
      "amd64-only excludes arm64 image" || exit 1

    restore_toml || exit 1
    prepare_output=$(run_prepare refs/tags/v0.1.0-r1 linux/arm64) || exit 1
    prepare_matrix=$(printf '%s\n' "$prepare_output" | sed -n 's/^matrix=//p')
    platform_images=$(printf '%s\n' "$prepare_output" | sed -n 's/^platform_images=//p')
    assert_contains "$prepare_matrix" '"runner":"ubuntu-24.04-arm"' \
      "arm64 recovery matrix" || exit 1
    assert_not_contains "$prepare_matrix" '"runner":"ubuntu-24.04"' \
      "arm64 recovery skips amd64 build" || exit 1
    assert_contains "$platform_images" "taffish-amd64-$source_commit" \
      "arm64 recovery keeps amd64 manifest prerequisite" || exit 1
    assert_contains "$platform_images" "taffish-arm64-$source_commit" \
      "arm64 recovery keeps arm64 manifest prerequisite" || exit 1

    run_prepare main "" >/dev/null || {
      printf 'manual branch source_ref was incorrectly treated as a release tag\n' >&2
      exit 1
    }

    set_build_platforms linux/amd64,linux/amd64 || exit 1
    expect_prepare_failure "build platforms must be non-empty and unique" \
      refs/tags/v0.1.0-r1 "" || exit 1
    set_build_platforms "" || exit 1
    expect_prepare_failure "build platforms must be non-empty and unique" \
      refs/tags/v0.1.0-r1 "" || exit 1
    set_build_platforms linux/s390x || exit 1
    expect_prepare_failure "unsupported native build platforms: linux/s390x" \
      refs/tags/v0.1.0-r1 "" || exit 1

    restore_toml || exit 1
    expect_prepare_failure "requested platforms are not declared: linux/s390x" \
      refs/tags/v0.1.0-r1 linux/s390x || exit 1
    expect_prepare_failure "source tag v0.2.0-r1 does not match v0.1.0-r1" \
      refs/tags/v0.2.0-r1 "" || exit 1

    awk '
      /^image = / {
        print "image = \"ghcr.io/taffish/native-actions:0.1.0-r2\""
        next
      }
      { print }
    ' taffish.toml > .workflow-taffish.toml.next || exit 1
    mv .workflow-taffish.toml.next taffish.toml || exit 1
    expect_prepare_failure "container image tag must be 0.1.0-r1" \
      refs/tags/v0.1.0-r1 "" || exit 1
    restore_toml || exit 1

    manifest_dir=$PWD/.workflow-manifest
    mkdir -p "$manifest_dir"
    cat > "$manifest_dir/taffish-final-manifest.json" <<'JSON'
{"schemaVersion":2,"manifests":[{"platform":{"os":"linux","architecture":"amd64"}},{"platform":{"os":"linux","architecture":"arm64"}},{"platform":{"os":"unknown","architecture":"unknown"}}]}
JSON
    RUNNER_TEMP="$manifest_dir" \
      DECLARED_PLATFORMS='["linux/amd64","linux/arm64"]' \
      python3 .workflow-verify-manifest.py >/dev/null || exit 1

    cat > "$manifest_dir/taffish-final-manifest.json" <<'JSON'
{"schemaVersion":2,"manifests":[{"platform":{"os":"linux","architecture":"amd64"}}]}
JSON
    set +e
    manifest_output=$(RUNNER_TEMP="$manifest_dir" \
      DECLARED_PLATFORMS='["linux/amd64","linux/arm64"]' \
      python3 .workflow-verify-manifest.py 2>&1)
    manifest_status=$?
    set -e
    [ "$manifest_status" -ne 0 ] || {
      printf 'manifest verification accepted a missing declared platform\n' >&2
      exit 1
    }
    assert_contains "$manifest_output" \
      "final manifest is missing declared platforms: linux/arm64" \
      "missing manifest platform" || exit 1

    cat > "$manifest_dir/taffish-final-manifest.json" <<'JSON'
{"schemaVersion":2,"manifests":[{"platform":{"os":"linux","architecture":"amd64"}},{"platform":{"os":"linux","architecture":"arm64"}},{"platform":{"os":"linux","architecture":"s390x"}}]}
JSON
    set +e
    manifest_output=$(RUNNER_TEMP="$manifest_dir" \
      DECLARED_PLATFORMS='["linux/amd64","linux/arm64"]' \
      python3 .workflow-verify-manifest.py 2>&1)
    manifest_status=$?
    set -e
    [ "$manifest_status" -ne 0 ] || {
      printf 'manifest verification accepted an unexpected platform\n' >&2
      exit 1
    }
    assert_contains "$manifest_output" \
      "final manifest has unexpected platforms: linux/s390x" \
      "unexpected manifest platform" || exit 1
  )
}

_taf_project_setup_fake_publish_commands() {
  fake_root=$1
  fake_bin=$fake_root/bin
  fake_state=$fake_root/state
  mkdir -p "$fake_bin" "$fake_state"
  : > "$fake_state/commands.log"
  : > "$fake_state/mutations.log"
  : > "$fake_state/local-git-results.log"
  : > "$fake_state/git-results.log"
  : > "$fake_state/gh-results.log"

  REAL_GIT=$(command -v git) || return 1
  export REAL_GIT
  export FAKE_PUBLISH_STATE=$fake_state
  export FAKE_PUBLISH_BIN=$fake_bin

  cat > "$fake_bin/git-impl" <<'SH'
#!/bin/sh
set -eu

state=$FAKE_PUBLISH_STATE
root=$PWD
if [ "${1:-}" = "-C" ]; then
  root=$2
  shift 2
fi
command=${1:-}
printf 'git %s\n' "$*" >> "$state/commands.log"

require_noninteractive() {
  [ "${GIT_TERMINAL_PROMPT:-}" = 0 ] || {
    printf 'fake git expected GIT_TERMINAL_PROMPT=0\n' >&2
    exit 90
  }
}

case "$command" in
  ls-remote|push)
    if [ -n "${TEST_PUBLISH_BARE:-}" ]; then
      # Keep the declared origin visible to taf; route Git transport to a real local peer.
      require_noninteractive
      exec "$REAL_GIT" -C "$root" -c protocol.allow=never -c protocol.file.allow=always \
        -c "url.file://$TEST_PUBLISH_BARE.insteadOf=$TEST_PUBLISH_URL" "$@"
    fi
    ;;
esac

case "$command" in
  ls-remote)
    require_noninteractive
    if [ -f "$state/outage-git" ]; then
      printf 'fatal: connection reset by peer\n' >&2
      exit 128
    fi
    if [ ! -f "$state/repository" ]; then
      printf 'remote: Repository not found.\n' >&2
      exit 128
    fi
    mode=${2:-}
    if [ "$mode" = "--heads" ]; then
      if [ -f "$state/remote-branch" ]; then
        commit=$(cat "$state/remote-branch")
        ref=${4:-refs/heads/main}
        printf '%s\t%s\n' "$commit" "$ref"
      fi
    elif [ "$mode" = "--tags" ]; then
      if [ -p "$state/pause-tags" ]; then
        printf 'ready\n' > "$state/pause-tags"
        IFS= read -r _ < "$state/resume-tags"
      fi
      if [ -f "$state/other-tags" ]; then
        cat "$state/other-tags"
      fi
      if [ -f "$state/remote-tag" ]; then
        commit=$(cat "$state/remote-tag")
        tag=$(cat "$state/remote-tag-name")
        printf '%s\trefs/tags/%s\n' "$commit" "$tag"
      fi
    fi
    ;;
  push)
    require_noninteractive
    [ "$#" -eq 4 ] && [ "$2" = --no-follow-tags ] && [ "$3" = origin ] || exit 2
    refspec=${4:?expected an explicit publish refspec}
    source=${refspec%%:*}
    target=${refspec#*:}
    if [ -f "$state/move-branch-before-push" ]; then
      rm "$state/move-branch-before-push"
      head=$("$REAL_GIT" -C "$root" rev-parse HEAD)
      tree=$("$REAL_GIT" -C "$root" rev-parse "$head^{tree}")
      moved=$("$REAL_GIT" -C "$root" commit-tree "$tree" -p "$head" -m 'concurrent local commit')
      "$REAL_GIT" -C "$root" update-ref HEAD "$moved" "$head"
      printf '%s' "$head" > "$state/verified-before-move"
      printf '%s' "$moved" > "$state/moved-branch"
    fi
    commit=$("$REAL_GIT" -C "$root" rev-parse --verify "$source^{commit}") || exit 1
    case "$target" in
    refs/heads/*)
      "$REAL_GIT" -C "$root" update-ref "refs/remotes/origin/${target#refs/heads/}" "$commit" || exit 1
      printf '%s' "$commit" > "$state/remote-branch"
      printf 'branch-push\n' >> "$state/mutations.log"
      if [ -f "$state/fail-after-branch" ]; then
        rm -f "$state/fail-after-branch"
        : > "$state/outage-git"
        printf 'fatal: connection reset by peer\n' >&2
        exit 128
      fi
      ;;
    refs/tags/*)
      tag=${target#refs/tags/}
      printf '%s' "$commit" > "$state/remote-tag"
      printf '%s' "$tag" > "$state/remote-tag-name"
      printf 'remote-tag-push\n' >> "$state/mutations.log"
      if [ -f "$state/fail-after-remote-tag" ]; then
        rm -f "$state/fail-after-remote-tag"
        : > "$state/outage-git"
        printf 'fatal: connection reset by peer\n' >&2
        exit 128
      fi
      ;;
    *) printf 'unexpected fake push destination: %s\n' "$target" >&2; exit 2 ;;
    esac
    ;;
  *)
    stdout_file=$state/local-git-$$.stdout
    stderr_file=$state/local-git-$$.stderr
    set +e
    "$REAL_GIT" -C "$root" "$@" >"$stdout_file" 2>"$stderr_file"
    status=$?
    set -e
    if [ "$command" = show-ref ] && [ "$status" -eq 1 ] && \
       [ -f "$state/localized-missing-tag" ]; then
      printf 'fatal: se necesita una sola revision\n' > "$stderr_file"
    fi
    printf 'status=%s git -C %s %s\n' "$status" "$root" "$*" \
      >> "$state/local-git-results.log"
    cat "$stdout_file"
    cat "$stderr_file" >&2
    rm -f "$stdout_file" "$stderr_file"
    exit "$status"
    ;;
esac
SH

  cat > "$fake_bin/git" <<'SH'
#!/bin/sh
set -u

state=$FAKE_PUBLISH_STATE
stdout_file=$state/fake-git-$$.stdout
stderr_file=$state/fake-git-$$.stderr

fake_state_snapshot() {
  separator=
  for marker in \
    repository immutable-releases ruleset remote-branch remote-tag \
    release-tag outage-git outage-gh fail-after-repository \
    fail-after-immutable fail-after-ruleset fail-after-branch \
    fail-after-remote-tag fail-after-release localized-missing-tag
  do
    if [ -e "$state/$marker" ]; then
      printf '%s%s' "$separator" "$marker"
      separator=,
    fi
  done
  [ -n "$separator" ] || printf '(none)'
}

before_state=$(fake_state_snapshot)
"$FAKE_PUBLISH_BIN/git-impl" "$@" >"$stdout_file" 2>"$stderr_file"
status=$?
after_state=$(fake_state_snapshot)

{
  printf 'status=%s command=git' "$status"
  for arg in "$@"; do
    printf ' <%s>' "$arg"
  done
  printf '\n'
  printf 'before-state=%s\n' "$before_state"
  printf 'after-state=%s\n' "$after_state"
  for value_file in visibility remote-branch remote-tag remote-tag-name release-tag; do
    if [ -f "$state/$value_file" ]; then
      printf 'state-value[%s]=' "$value_file"
      cat "$state/$value_file"
      printf '\n'
    fi
  done
  printf 'stdout:\n'
  if [ -s "$stdout_file" ]; then
    sed 's/^/  /' "$stdout_file"
  else
    printf '  (empty)\n'
  fi
  printf 'stderr:\n'
  if [ -s "$stderr_file" ]; then
    sed 's/^/  /' "$stderr_file"
  else
    printf '  (empty)\n'
  fi
  printf '%s\n' '---'
} >> "$state/git-results.log"

cat "$stdout_file"
cat "$stderr_file" >&2
rm -f "$stdout_file" "$stderr_file"
exit "$status"
SH

  cat > "$fake_bin/gh-impl" <<'SH'
#!/bin/sh
set -eu

state=$FAKE_PUBLISH_STATE
printf 'gh %s\n' "$*" >> "$state/commands.log"
[ "${GH_PROMPT_DISABLED:-}" = 1 ] || {
  printf 'fake gh expected GH_PROMPT_DISABLED=1\n' >&2
  exit 90
}

if [ -f "$state/outage-gh" ]; then
  printf 'connection reset by peer\n' >&2
  exit 1
fi

case "${1:-} ${2:-}" in
  "repo view")
    if [ ! -f "$state/repository" ]; then
      printf 'Could not resolve to a Repository\n' >&2
      exit 1
    fi
    slug=$3
    visibility=$(cat "$state/visibility")
    printf '{"nameWithOwner":"%s","visibility":"%s","url":"https://github.com/%s"}\n' \
      "$slug" "$visibility" "$slug"
    ;;
  "repo create")
    slug=$3
    visibility=PUBLIC
    for arg in "$@"; do
      [ "$arg" != "--private" ] || visibility=PRIVATE
    done
    : > "$state/repository"
    printf '%s' "$visibility" > "$state/visibility"
    printf 'repository-create\n' >> "$state/mutations.log"
    printf 'https://github.com/%s\n' "$slug"
    if [ -f "$state/fail-after-repository" ]; then
      rm -f "$state/fail-after-repository"
      : > "$state/outage-gh"
      printf 'connection reset by peer\n' >&2
      exit 1
    fi
    ;;
  "release view")
    if [ ! -f "$state/release-tag" ]; then
      printf 'release not found\n' >&2
      exit 1
    fi
    tag=$(cat "$state/release-tag")
    title=$(cat "$state/release-title")
    body=$(cat "$state/release-notes")
    prerelease=$(cat "$state/release-prerelease")
    draft=false
    [ ! -f "$state/release-draft" ] || draft=true
    # GitHub's release API can return a final LF even when the local reader
    # supplied the same notes without one.
    printf '{"tagName":"%s","name":"%s","body":"%s\\n","isDraft":%s,"isPrerelease":%s,"targetCommitish":"main"}\n' \
      "$tag" "$title" "$body" "$draft" "$prerelease"
    ;;
  "release create")
    tag=$3
    shift 3
    title=
    notes_file=
    prerelease=false
    latest=
    verify_tag=false
    while [ "$#" -gt 0 ]; do
      case "$1" in
        --repo) shift ;;
        --title) shift; title=$1 ;;
        --notes-file) shift; notes_file=$1 ;;
        --prerelease) prerelease=true ;;
        --latest) latest=true ;;
        --latest=false) latest=false ;;
        --verify-tag) verify_tag=true ;;
        *) printf 'unsupported fake release option: %s\n' "$1" >&2; exit 2 ;;
      esac
      shift
    done
    [ "$verify_tag" = true ] && [ -n "$latest" ] || {
      printf 'release requires verify-tag and explicit latest policy\n' >&2
      exit 2
    }
    [ -f "$state/remote-tag-name" ] && \
      [ "$(cat "$state/remote-tag-name")" = "$tag" ] || {
      printf 'remote tag missing; fake gh will not synthesize a tag\n' >&2
      exit 1
    }
    [ ! -f "$state/release-tag" ] || {
      printf 'release already exists; refusing duplicate create\n' >&2
      exit 1
    }
    [ "$prerelease:$latest" != true:true ] || exit 2
    printf '%s' "$tag" > "$state/release-tag"
    printf '%s' "$title" > "$state/release-title"
    cat "$notes_file" > "$state/release-notes"
    printf '%s' "$prerelease" > "$state/release-prerelease"
    printf '%s' "$latest" > "$state/release-latest-policy"
    [ "$latest" != true ] || printf '%s' "$tag" > "$state/latest-tag"
    printf 'release-create\n' >> "$state/mutations.log"
    if [ -f "$state/fail-after-release" ]; then
      rm -f "$state/fail-after-release"
      : > "$state/outage-gh"
      printf 'connection reset by peer\n' >&2
      exit 1
    fi
    ;;
  "api -X")
    method=$3
    endpoint=$4
    case "$method:$endpoint" in
      PUT:*immutable-releases)
        : > "$state/immutable-releases"
        printf 'immutable-put\n' >> "$state/mutations.log"
        printf '{"enabled":true}\n'
        if [ -f "$state/fail-after-immutable" ]; then
          rm -f "$state/fail-after-immutable"
          : > "$state/outage-gh"
          printf 'connection reset by peer\n' >&2
          exit 1
        fi
        ;;
      POST:*rulesets)
        : > "$state/ruleset"
        printf 'ruleset-post\n' >> "$state/mutations.log"
        printf '{"id":1}\n'
        if [ -f "$state/fail-after-ruleset" ]; then
          rm -f "$state/fail-after-ruleset"
          : > "$state/outage-gh"
          printf 'connection reset by peer\n' >&2
          exit 1
        fi
        ;;
      *)
        printf 'unsupported fake gh mutation: %s %s\n' "$method" "$endpoint" >&2
        exit 2
        ;;
    esac
    ;;
  api*)
    endpoint=$2
    case "$endpoint" in
      */immutable-releases)
        if [ -f "$state/immutable-releases" ]; then
          printf '{"enabled":true}\n'
        else
          printf '{"enabled":false}\n'
        fi
        ;;
      */rulesets/1)
        printf '{"id":1,"name":"TAFFISH release tag lock","target":"tag","enforcement":"active","conditions":{"ref_name":{"include":["refs/tags/v*"],"exclude":[]}},"rules":[{"type":"update"},{"type":"deletion"}]}\n'
        ;;
      */rulesets)
        if [ -f "$state/ruleset" ]; then
          printf '[{"id":1,"name":"TAFFISH release tag lock"}]\n'
        else
          printf '[]\n'
        fi
        ;;
      *)
        printf 'unsupported fake gh query: %s\n' "$endpoint" >&2
        exit 2
        ;;
    esac
    ;;
  *)
    printf 'unsupported fake gh command: %s\n' "$*" >&2
    exit 2
    ;;
esac
SH

  cat > "$fake_bin/gh" <<'SH'
#!/bin/sh
set -u

state=$FAKE_PUBLISH_STATE
stdout_file=$state/fake-gh-$$.stdout
stderr_file=$state/fake-gh-$$.stderr

fake_state_snapshot() {
  separator=
  for marker in \
    repository immutable-releases ruleset remote-branch remote-tag \
    release-tag outage-git outage-gh fail-after-repository \
    fail-after-immutable fail-after-ruleset fail-after-branch \
    fail-after-remote-tag fail-after-release
  do
    if [ -e "$state/$marker" ]; then
      printf '%s%s' "$separator" "$marker"
      separator=,
    fi
  done
  [ -n "$separator" ] || printf '(none)'
}

before_state=$(fake_state_snapshot)
"$FAKE_PUBLISH_BIN/gh-impl" "$@" >"$stdout_file" 2>"$stderr_file"
status=$?
after_state=$(fake_state_snapshot)

{
  printf 'status=%s command=gh' "$status"
  for arg in "$@"; do
    printf ' <%s>' "$arg"
  done
  printf '\n'
  printf 'before-state=%s\n' "$before_state"
  printf 'after-state=%s\n' "$after_state"
  for value_file in visibility remote-branch remote-tag remote-tag-name release-tag; do
    if [ -f "$state/$value_file" ]; then
      printf 'state-value[%s]=' "$value_file"
      cat "$state/$value_file"
      printf '\n'
    fi
  done
  printf 'stdout:\n'
  if [ -s "$stdout_file" ]; then
    sed 's/^/  /' "$stdout_file"
  else
    printf '  (empty)\n'
  fi
  printf 'stderr:\n'
  if [ -s "$stderr_file" ]; then
    sed 's/^/  /' "$stderr_file"
  else
    printf '  (empty)\n'
  fi
  printf '%s\n' '---'
} >> "$state/gh-results.log"

cat "$stdout_file"
cat "$stderr_file" >&2
rm -f "$stdout_file" "$stderr_file"
exit "$status"
SH

  chmod +x "$fake_bin/git" "$fake_bin/git-impl" \
    "$fake_bin/gh" "$fake_bin/gh-impl"
  PATH=$fake_bin:$PATH
  export PATH
  export GIT_AUTHOR_NAME='TAFFISH Test'
  export GIT_AUTHOR_EMAIL='taffish-test@example.invalid'
  export GIT_COMMITTER_NAME=$GIT_AUTHOR_NAME
  export GIT_COMMITTER_EMAIL=$GIT_AUTHOR_EMAIL
}

_taf_project_publish_diagnostics() {
  printf '%s\n' '--- publish diagnostics ---' >&2
  for diagnostic_file in \
    commands.log mutations.log git-results.log gh-results.log \
    local-git-results.log
  do
    diagnostic_path=$FAKE_PUBLISH_STATE/$diagnostic_file
    printf '%s:\n' "$diagnostic_path" >&2
    if [ -s "$diagnostic_path" ]; then
      sed 's/^/  /' "$diagnostic_path" >&2
    else
      printf '  (empty)\n' >&2
    fi
  done
  if [ -n "${REAL_GIT:-}" ]; then
    printf 'local git status:\n' >&2
    "$REAL_GIT" -C "$PWD" status --short --branch 2>&1 | \
      sed 's/^/  /' >&2 || true
  fi
  if [ -d "$TAFFISH_USER_HOME/history/publish" ]; then
    printf 'publish journals:\n' >&2
    find "$TAFFISH_USER_HOME/history/publish" -type f -print 2>/dev/null | \
      LC_ALL=C sort | while IFS= read -r diagnostic_path; do
        printf '  %s:\n' "$diagnostic_path" >&2
        sed 's/^/    /' "$diagnostic_path" >&2
      done
  fi
  printf '%s\n' '--- end publish diagnostics ---' >&2
}

_taf_project_require_publish_success() {
  publish_label=$1
  if assert_capture_success "$publish_label"; then
    return 0
  fi
  _taf_project_publish_diagnostics
  return 1
}

_taf_project_require_publish_failure() {
  publish_label=$1
  if assert_capture_failure "$publish_label"; then
    return 0
  fi
  _taf_project_publish_diagnostics
  return 1
}

_taf_project_assert_publish_interruption() {
  publish_output=$1
  publish_operation=$2
  publish_stage=$3
  publish_label=$4
  assert_contains "$publish_output" "[publish:unavailable]" \
    "$publish_label classification" || return 1
  assert_contains "$publish_output" \
    "could not confirm whether $publish_operation completed" \
    "$publish_label operation" || return 1
  assert_contains "$publish_output" \
    "Last confirmed stage: $publish_stage" \
    "$publish_label last confirmed stage" || return 1
  assert_contains "$publish_output" "rerun the same taf publish command" \
    "$publish_label retry guidance" || return 1
}

_taf_project_assert_mutation_count() {
  mutation=$1
  expected=$2
  label=$3
  actual=$(grep -c "^$mutation\$" "$FAKE_PUBLISH_STATE/mutations.log" || true)
  assert_eq "$expected" "$actual" "$label"
}

_taf_project_prepare_publish_project() {
  parent=$1
  name=$2
  mkdir -p "$parent"
  cd "$parent" || return 1
  "$TAF_BIN" new "$name" "${4:---flow}" --version "${3:-0.1.0}" >/dev/null || return 1
  cd "$name" || return 1
  if [ "${5:-ready}" = ready ]; then
    _taf_project_write_publish_interface "$name" "${3:-0.1.0}" || return 1
  fi
  printf '# offline publish recovery' > release.md
}

_taf_project_write_publish_interface() {
  # Fixture names and versions use the CLI's restricted test identifiers.
  sed -e "s/contract-demo/$1/g" -e "s/0\.1\.0-r1/$2-r1/g" \
    "$TAFFISH_TEST_REPO_ROOT/test/taf-project/interface-v1.cwl" > docs/interface.cwl
}

_taf_project_assert_built_source_tree() {
  build_commit=$1
  command_path=$2
  snapshot_path=$3
  assert_executable "$command_path" || return 1
  assert_eq target/.gitkeep "$("$REAL_GIT" ls-tree -r --name-only "$build_commit" -- target)" \
    "generated command and frozen snapshot remain local" || return 1
  "$REAL_GIT" show "$build_commit:docs/interface.cwl" > "$dir/published.cwl" || return 1
  cmp docs/interface.cwl "$dir/published.cwl" || return 1
  cmp "$snapshot_path/docs/interface.cwl" "$dir/published.cwl"
}

_taf_project_assert_interface_refused() {
  capture_command env TAFFISH_LANGUAGE=en "$TAF_BIN" publish "$@"
  _taf_project_require_publish_failure "publish interface gate ($*)" || return 1
  assert_contains "$TAFFISH_CAPTURE_OUTPUT" 'interface.cwl' "identify the rejected file" || return 1
  assert_eq '' "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" \
    "no remote writes after interface rejection" || return 1
}

_taf_project_case_publish_interface_gate() {
  for defect in template missing invalid unknown ignored symlink; do
    (
      dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-interface-$defect
      _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
      _taf_project_prepare_publish_project "$dir/work" "gate-$defect" 0.1.0 --tool template || exit 1
      case "$defect" in
        missing) rm docs/interface.cwl || exit 1 ;;
        invalid) printf '{invalid json\n' > docs/interface.cwl ;;
        unknown)
          _taf_project_write_publish_interface "gate-$defect" 0.1.0 || exit 1
          sed 's/help-v1/help-v1-draft5/' docs/interface.cwl > "$dir/rejected.cwl" || exit 1
          cp "$dir/rejected.cwl" docs/interface.cwl || exit 1
          ;;
        ignored)
          _taf_project_write_publish_interface "gate-$defect" 0.1.0 || exit 1
          printf '\n/docs/interface.cwl\n' >> .gitignore
          ;;
        symlink)
          _taf_project_write_publish_interface "gate-$defect" 0.1.0 || exit 1
          mv docs/interface.cwl "$dir/valid.cwl" || exit 1
          ln -s "$dir/valid.cwl" docs/interface.cwl || exit 1
          ;;
      esac
      cd src || exit 1
      _taf_project_assert_interface_refused --release --create-repo || exit 1
      [ ! -e ../.git ] || { harness_fail "dry-run created the source repository ($defect)"; exit 1; }
      _taf_project_assert_interface_refused --yes --build --create-repo || exit 1
      if [ "$defect" = unknown ]; then
        assert_contains "$TAFFISH_CAPTURE_OUTPUT" "unsupported at /taffish:profile" "unknown profile" || exit 1
        cmp "$dir/rejected.cwl" ../docs/interface.cwl || exit 1
      fi
    ) || return 1
  done
}

_taf_project_case_publish_interface_git_tree() {
  (
    dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-interface-git-tree
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" candidate-tree 0.1.0 --tool || exit 1
    "$REAL_GIT" init -q || exit 1
    "$REAL_GIT" remote add origin https://github.com/taffish/candidate-tree || exit 1
    # The candidate tree can differ from a valid worktree even after git add.
    cat > .git/hooks/pre-commit <<'SH'
#!/bin/sh
set -eu
bad_blob=$(printf 'not a CWL document\n' | "$REAL_GIT" hash-object -w --stdin)
"$REAL_GIT" update-index --cacheinfo "100644,$bad_blob,docs/interface.cwl"
SH
    # Keep Git's clean-worktree check satisfied: only inspection of the
    # committed blob can distinguish it from the valid file left on disk.
    cat > .git/hooks/post-commit <<'SH'
#!/bin/sh
exec "$REAL_GIT" update-index --assume-unchanged docs/interface.cwl
SH
    chmod +x .git/hooks/pre-commit .git/hooks/post-commit || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_success "valid interface in the worktree" || exit 1
    _taf_project_assert_interface_refused --yes --release --create-repo || exit 1
    assert_eq 'not a CWL document' "$("$REAL_GIT" show HEAD:docs/interface.cwl)" \
      "hook changed the candidate bytes" || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_success "candidate refusal preserves the working copy" || exit 1

    # A clean tracked project with an ignored descriptor must not borrow the
    # working copy to justify a pre-existing tag whose tree lacks that file.
    _taf_project_prepare_publish_project "$dir/work" legacy-tree 0.1.0 --tool || exit 1
    "$REAL_GIT" init -q || exit 1
    "$REAL_GIT" remote add origin https://github.com/taffish/legacy-tree || exit 1
    printf '\n/docs/interface.cwl\n' >> .gitignore
    "$REAL_GIT" add -A || exit 1
    "$REAL_GIT" commit -qm 'historical tag without a descriptor' || exit 1
    "$REAL_GIT" tag v0.1.0-r1 || exit 1
    tag_before=$("$REAL_GIT" rev-parse v0.1.0-r1) || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_success "working copy alone still checks" || exit 1
    _taf_project_assert_interface_refused --dry-run --create-repo || exit 1
    _taf_project_assert_interface_refused --yes --create-repo || exit 1
    assert_eq "$tag_before" "$("$REAL_GIT" rev-parse v0.1.0-r1)" "retain locked tag" || exit 1

    # A retry must validate the tagged descriptor even with a valid file on disk.
    _taf_project_prepare_publish_project "$dir/work" unknown-tree 0.1.0 --tool || exit 1
    "$REAL_GIT" init -q || exit 1
    "$REAL_GIT" remote add origin https://github.com/taffish/unknown-tree || exit 1
    cp docs/interface.cwl "$dir/ready.cwl" || exit 1
    sed 's/help-v1/help-v1-draft5/' "$dir/ready.cwl" > docs/interface.cwl || exit 1
    "$REAL_GIT" add -A || exit 1
    "$REAL_GIT" commit -qm 'unknown profile in the tagged source' || exit 1
    "$REAL_GIT" tag v0.1.0-r1 || exit 1
    tag_before=$("$REAL_GIT" rev-parse v0.1.0-r1) || exit 1
    "$REAL_GIT" update-index --assume-unchanged docs/interface.cwl || exit 1
    cp "$dir/ready.cwl" docs/interface.cwl || exit 1
    capture_command "$TAF_BIN" check
    assert_capture_success "valid descriptor in the working copy" || exit 1
    _taf_project_assert_interface_refused --dry-run --create-repo || exit 1
    _taf_project_assert_interface_refused --yes --create-repo || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "unsupported at /taffish:profile" "tagged profile" || exit 1
    assert_eq "$tag_before" "$("$REAL_GIT" rev-parse v0.1.0-r1)" "retain rejected tag" || exit 1
    cmp "$dir/ready.cwl" docs/interface.cwl || exit 1
  )
}

_taf_project_case_publish_preview_index() {
  (
    export LC_ALL="$TAFFISH_TEST_UTF8_LOCALE" LANG="$TAFFISH_TEST_UTF8_LOCALE"
    dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-preview-index
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/预演 path" index-preview 0.1.0 --tool || exit 1
    "$REAL_GIT" init -q || exit 1
    # Hold the stat fields Git uses constant. Give both files and their real
    # index one timestamp in the past, so a fresh byte copy loses Git's
    # same-tick protection deterministically, without sleeping.
    "$REAL_GIT" config core.trustctime false || exit 1
    "$REAL_GIT" config core.checkStat minimal || exit 1
    python3 - "$REAL_GIT" <<'PY' || exit 1
import os, pathlib, subprocess, sys
edits = (("taffish.toml", b"release = 1", b"release = 2"),
         ("docs/interface.cwl", b"0.1.0-r1", b"0.1.0-r2"))
stamp = 1600000000
for path, _, _ in edits:
    os.utime(path, (stamp, stamp))
subprocess.run([sys.argv[1], "add", "-A"], check=True)
os.utime(".git/index", (stamp, stamp))
for path, old, new in edits:
    file = pathlib.Path(path)
    original = file.read_bytes()
    assert old in original and len(old) == len(new)
    file.write_bytes(original.replace(old, new))
    os.utime(path, (stamp, stamp))
PY
    cp .git/index "$dir/before-index" || exit 1
    capture_command env TAFFISH_LANGUAGE=en "$TAF_BIN" publish --dry-run --create-repo
    _taf_project_require_publish_success "same-tick preview in a non-ASCII path" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" 'publish-complete: planned' "dry-run only" || exit 1
    cmp .git/index "$dir/before-index" || exit 1
    for path in taffish.toml docs/interface.cwl; do
      oid=$("$REAL_GIT" hash-object "$path") || exit 1
      if "$REAL_GIT" cat-file -e "$oid"; then
        harness_fail "preview wrote $path to the author's object store"
        exit 1
      fi
    done
    # A clean filter can turn a valid working copy into a bad release object.
    printf 'docs/interface.cwl filter=bad-preview\n' > .gitattributes
    "$REAL_GIT" config filter.bad-preview.clean 'sed s/0.1.0-r2/0.1.0-r3/g' || exit 1
    _taf_project_assert_interface_refused --dry-run --create-repo || exit 1
    cmp .git/index "$dir/before-index" || exit 1
    "$REAL_GIT" config filter.bad-preview.clean 'sed s/help-v1/help-v2/g' || exit 1
    _taf_project_assert_interface_refused --dry-run --create-repo || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "unsupported at /taffish:profile" "preview profile" || exit 1
    cmp .git/index "$dir/before-index" || exit 1

    : > .gitattributes
    "$REAL_GIT" add -A || exit 1
    "$REAL_GIT" update-index --split-index || exit 1
    cp .git/index "$dir/split-index" || exit 1
    cksum .git/sharedindex.* > "$dir/shared-before" || exit 1
    capture_command "$TAF_BIN" publish --dry-run --create-repo
    _taf_project_require_publish_success "private preview with split index" || exit 1
    cmp .git/index "$dir/split-index" || exit 1
    cksum .git/sharedindex.* > "$dir/shared-after" || exit 1
    cmp "$dir/shared-before" "$dir/shared-after" || exit 1
  )
}

_taf_project_case_publish_pins_source() {
  (
    dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-pinned-source
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" pinned-source 0.1.0 --tool || exit 1
    : > "$FAKE_PUBLISH_STATE/move-branch-before-push"
    capture_command "$TAF_BIN" publish --yes --build --create-repo
    pinned=$(cat "$FAKE_PUBLISH_STATE/verified-before-move") || exit 1
    moved=$(cat "$FAKE_PUBLISH_STATE/moved-branch") || exit 1
    [ "$pinned" != "$moved" ] || { harness_fail "branch did not move"; exit 1; }
    assert_eq "$moved" "$("$REAL_GIT" rev-parse HEAD)" "concurrent local change retained" || exit 1
    assert_eq "$pinned" "$(cat "$FAKE_PUBLISH_STATE/remote-branch")" \
      "only the verified commit was pushed" || exit 1
    _taf_project_assert_built_source_tree "$pinned" \
      target/taf-pinned-source-v0.1.0-r1 target/.taf-pinned-source-v0.1.0-r1 || exit 1
    if [ -f "$FAKE_PUBLISH_STATE/remote-tag" ]; then
      assert_eq "$pinned" "$(cat "$FAKE_PUBLISH_STATE/remote-tag")" \
        "remote tag names the verified commit" || exit 1
    else
      assert_capture_failure "ref change stopped the transaction before tagging" || exit 1
    fi
  )
}

_taf_project_case_publish_enclosing_worktree() {
  # Include both an unborn parent and a parent with existing history.
  for parent_state in unborn committed; do
    (
      dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-enclosing-$parent_state
      outer=$dir/outer
      _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
      mkdir -p "$outer"
      "$REAL_GIT" -C "$outer" init -q || exit 1
      if [ "$parent_state" = committed ]; then
        "$REAL_GIT" -C "$outer" commit --allow-empty -qm parent || exit 1
      fi
      printf 'staged parent change\n' > "$outer/staged.txt"
      "$REAL_GIT" -C "$outer" add staged.txt || exit 1
      printf 'untracked parent notes\n' > "$outer/notes.txt"
      _taf_project_prepare_publish_project "$outer" nested-app 0.1.0 --tool || exit 1
      cp "$outer/.git/index" "$dir/before-index" || exit 1
      cp "$outer/.git/config" "$dir/before-config" || exit 1
      cp "$outer/.git/HEAD" "$dir/before-head" || exit 1
      "$REAL_GIT" -C "$outer" for-each-ref > "$dir/before-refs" || exit 1
      cd src || exit 1
      for mode in --dry-run --yes; do
        if [ "$parent_state" = committed ]; then
          # Without an explicit worktree, inherited GIT_DIR can make Git report an empty prefix.
          capture_command env TAFFISH_USER_HOME="$dir/home" GIT_DIR="$outer/.git" GIT_INDEX_FILE="$outer/.git/index" \
            "$TAF_BIN" publish "$mode" --create-repo --build
        else
          capture_command env TAFFISH_USER_HOME="$dir/home" "$TAF_BIN" publish "$mode" --create-repo --build
        fi
        assert_capture_failure "enclosing repository ($parent_state $mode)" || exit 1
        assert_contains "$TAFFISH_CAPTURE_OUTPUT" 'enclosing Git worktree' "explain project boundary" || exit 1
        assert_contains "$TAFFISH_CAPTURE_OUTPUT" 'git init' "explain standalone repository setup" || exit 1
        cmp "$outer/.git/index" "$dir/before-index" || exit 1
        cmp "$outer/.git/config" "$dir/before-config" || exit 1
        cmp "$outer/.git/HEAD" "$dir/before-head" || exit 1
        "$REAL_GIT" -C "$outer" for-each-ref > "$dir/after-refs" || exit 1
        cmp "$dir/before-refs" "$dir/after-refs" || exit 1
        assert_eq 'untracked parent notes' "$(cat "$outer/notes.txt")" "retain parent worktree" || exit 1
        [ ! -e ../.git ] && [ ! -e ../target/taf-nested-app-v0.1.0-r1 ] || exit 1
        [ ! -e "$dir/home/history/publish" ] || exit 1
        assert_eq '' "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "no remote writes" || exit 1
      done
    ) || return 1
  done
}

_taf_project_case_publish_explicit_ref() {
  (
    phase=$1
    dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-explicit-$phase
    export TEST_PUBLISH_BARE="$dir/remote.git"
    export TEST_PUBLISH_URL="https://github.com/taffish/explicit-$phase"
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    "$REAL_GIT" init --bare -q "$TEST_PUBLISH_BARE" || exit 1
    # This app has its own repository inside a workspace tracked by its parent.
    "$REAL_GIT" init -q "$dir/work" || exit 1
    printf 'parent index sentinel\n' > "$dir/work/staged.txt"
    "$REAL_GIT" -C "$dir/work" add staged.txt || exit 1
    cp "$dir/work/.git/index" "$dir/parent-index" || exit 1
    cp "$dir/work/.git/config" "$dir/parent-config" || exit 1
    "$REAL_GIT" -C "$dir/work" count-objects > "$dir/parent-objects" || exit 1
    _taf_project_prepare_publish_project "$dir/work" "explicit-$phase" 0.1.0 --tool || exit 1
    "$REAL_GIT" init -q || exit 1
    "$REAL_GIT" config push.followTags true || exit 1
    "$REAL_GIT" remote add origin "$TEST_PUBLISH_URL" || exit 1
    "$REAL_GIT" add -A || exit 1
    "$REAL_GIT" commit -qm 'ready source' || exit 1
    "$REAL_GIT" branch -M main || exit 1
    "$REAL_GIT" tag -a local-review-only -m 'local checkpoint' || exit 1
    if [ "$phase" = tag ]; then
      # The branch already matches. Publish must send just the requested annotated tag.
      "$REAL_GIT" push --no-follow-tags "$TEST_PUBLISH_BARE" HEAD:refs/heads/main || exit 1
      "$REAL_GIT" tag -a v0.1.0-r1 -m 'release' || exit 1
    else
      # A new commit requires a real index write in the app's own repository.
      printf 'release edit\n' >> README.md
    fi
    cd src || exit 1
    capture_command env TAFFISH_USER_HOME="$dir/home" GIT_DIR="$dir/work/.git" GIT_WORK_TREE="$dir/work" \
      GIT_COMMON_DIR="$dir/work/.git" GIT_INDEX_FILE="$dir/work/.git/index" \
      GIT_OBJECT_DIRECTORY="$dir/work/.git/objects" "$TAF_BIN" publish --yes
    _taf_project_require_publish_success "publish $phase from nested app/src" || exit 1
    "$REAL_GIT" show HEAD:README.md > "$dir/published-readme" || exit 1
    cmp ../README.md "$dir/published-readme" || exit 1
    assert_eq 'v0.1.0-r1' "$("$REAL_GIT" --git-dir="$TEST_PUBLISH_BARE" tag --list)" \
      "$phase push excludes the local review tag" || exit 1
    for ref in refs/heads/main refs/tags/v0.1.0-r1; do
      assert_eq "$("$REAL_GIT" rev-parse --verify "$ref")" \
        "$("$REAL_GIT" --git-dir="$TEST_PUBLISH_BARE" rev-parse --verify "$ref")" \
        "exact remote object for $ref" || exit 1
    done
    "$REAL_GIT" show-ref --verify --quiet refs/tags/local-review-only || exit 1
    assert_eq true "$("$REAL_GIT" config --get push.followTags)" "retain user configuration" || exit 1
    cmp "$dir/parent-index" "$dir/work/.git/index" || exit 1
    cmp "$dir/parent-config" "$dir/work/.git/config" || exit 1
    "$REAL_GIT" -C "$dir/work" count-objects > "$dir/parent-objects-after" || exit 1
    cmp "$dir/parent-objects" "$dir/parent-objects-after" || exit 1
    assert_eq '' "$("$REAL_GIT" -C "$dir/work" for-each-ref)" "no changes to enclosing refs" || exit 1
  )
}

_taf_project_case_publish_resumes_remote_tag() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-remote-tag
  mkdir -p "$dir"
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-remote-tag || exit 1
    : > "$FAKE_PUBLISH_STATE/fail-after-remote-tag"

    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_failure \
      "publish remote-tag interruption" || exit 1
    first_output=$TAFFISH_CAPTURE_OUTPUT
    _taf_project_assert_publish_interruption "$first_output" \
      "CREATE-REMOTE-TAG" "LOCAL-TAG-READY" \
      "remote tag interruption" || {
      _taf_project_publish_diagnostics
      exit 1
    }
    git_results=$(cat "$FAKE_PUBLISH_STATE/git-results.log")
    assert_contains "$git_results" "status=128" \
      "fake git records interrupted status" || exit 1
    assert_contains "$git_results" "after-state=" \
      "fake git records post-command state" || exit 1
    assert_contains "$git_results" "outage-git" \
      "fake git records outage marker" || exit 1
    assert_contains "$git_results" "fatal: connection reset by peer" \
      "fake git records interrupted stderr" || exit 1
    [ ! -f "$FAKE_PUBLISH_STATE/release-tag" ] || {
      printf 'release was created before remote tag confirmation\n' >&2
      exit 1
    }

    rm -f "$FAKE_PUBLISH_STATE/outage-git"
    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_success \
      "publish remote-tag recovery" || exit 1
    second_output=$TAFFISH_CAPTURE_OUTPUT
    assert_contains "$second_output" "outcome : resumed" \
      "remote tag resumed outcome" || exit 1
    _taf_project_assert_mutation_count remote-tag-push 1 \
      "remote tag push count after recovery" || exit 1
    _taf_project_assert_mutation_count repository-create 1 \
      "repository create count after remote-tag recovery" || exit 1
    [ -f "$FAKE_PUBLISH_STATE/release-tag" ] || {
      printf 'release was not created after remote tag recovery\n' >&2
      exit 1
    }
  )
}

_taf_project_case_publish_build_resumes_without_rebuild() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-build-resume
  mkdir -p "$dir"
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-build-resume || exit 1
    : > "$FAKE_PUBLISH_STATE/fail-after-remote-tag"

    wrapper=target/taf-publish-build-resume-v0.1.0-r1
    snapshot=target/.taf-publish-build-resume-v0.1.0-r1
    manifest=$snapshot/.taf-build.json
    capture_command env TAFFISH_LANGUAGE=en "$TAF_BIN" publish \
      --yes --release --create-repo --build
    _taf_project_require_publish_failure \
      "publish --build remote-tag interruption" || exit 1
    first_output=$TAFFISH_CAPTURE_OUTPUT
    _taf_project_assert_publish_interruption "$first_output" \
      "CREATE-REMOTE-TAG" "LOCAL-TAG-READY" \
      "publish --build remote tag interruption" || {
      _taf_project_publish_diagnostics
      exit 1
    }
    assert_contains "$first_output" "built command" \
      "publish performs initial build" || exit 1
    assert_executable "$wrapper" || exit 1
    [ -f "$manifest" ] || {
      printf 'publish --build did not create build manifest\n' >&2
      exit 1
    }
    published_sha=$(cat "$FAKE_PUBLISH_STATE/remote-tag") || exit 1
    assert_eq "$published_sha" "$(cat "$FAKE_PUBLISH_STATE/remote-branch")" \
      "branch and tag point to the same verified commit" || exit 1
    _taf_project_assert_built_source_tree "$published_sha" "$wrapper" "$snapshot" || exit 1
    fingerprint_before=$(_taf_project_artifact_fingerprint "$wrapper" "$snapshot") || exit 1
    wrapper_mtime_before=$(_taf_project_mtime "$wrapper") || exit 1
    manifest_mtime_before=$(_taf_project_mtime "$manifest") || exit 1

    rm -f "$FAKE_PUBLISH_STATE/outage-git"
    sleep 1
    capture_command env TAFFISH_LANGUAGE=en "$TAF_BIN" publish \
      --yes --release --create-repo --build
    _taf_project_require_publish_success \
      "publish --build remote-tag recovery" || exit 1
    second_output=$TAFFISH_CAPTURE_OUTPUT
    fingerprint_after=$(_taf_project_artifact_fingerprint "$wrapper" "$snapshot") || exit 1
    assert_contains "$second_output" "outcome : resumed" \
      "publish --build resumed outcome" || exit 1
    assert_contains "$second_output" "build was skipped" \
      "publish --build established identity" || exit 1
    assert_eq "$fingerprint_before" "$fingerprint_after" \
      "publish resume preserves build artifacts" || exit 1
    assert_eq "$wrapper_mtime_before" "$(_taf_project_mtime "$wrapper")" \
      "publish resume preserves wrapper mtime" || exit 1
    assert_eq "$manifest_mtime_before" "$(_taf_project_mtime "$manifest")" \
      "publish resume preserves manifest mtime" || exit 1
    _taf_project_assert_mutation_count remote-tag-push 1 \
      "remote tag push count after publish --build recovery" || exit 1
    _taf_project_assert_mutation_count release-create 1 \
      "release create count after publish --build recovery" || exit 1

    mutations_before=$(wc -l < "$FAKE_PUBLISH_STATE/mutations.log")
    cat > src/main.taf <<'TAF'
<taffish>
echo 'DIRTY AFTER RELEASE'
TAF
    capture_command env TAFFISH_LANGUAGE=en "$TAF_BIN" publish \
      --yes --release --create-repo --build
    _taf_project_require_publish_failure \
      "publish --build dirty identity" || exit 1
    dirty_output=$TAFFISH_CAPTURE_OUTPUT
    assert_contains "$dirty_output" "[publish:conflict]" \
      "dirty release identity conflict" || exit 1
    assert_eq "$fingerprint_after" \
      "$(_taf_project_artifact_fingerprint "$wrapper" "$snapshot")" \
      "dirty resume preserves build artifacts" || exit 1
    assert_eq "$wrapper_mtime_before" "$(_taf_project_mtime "$wrapper")" \
      "dirty resume preserves wrapper mtime" || exit 1
    assert_eq "$manifest_mtime_before" "$(_taf_project_mtime "$manifest")" \
      "dirty resume preserves manifest mtime" || exit 1
    assert_eq "$mutations_before" \
      "$(wc -l < "$FAKE_PUBLISH_STATE/mutations.log")" \
      "dirty resume performs no remote mutation" || exit 1
  )
}

_taf_project_case_publish_resumes_early_remote_boundaries() {
  for boundary in repository immutable ruleset branch; do
    dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-$boundary
    mkdir -p "$dir"
    (
      _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
      _taf_project_prepare_publish_project "$dir/work" "publish-$boundary" || exit 1
      : > "$FAKE_PUBLISH_STATE/fail-after-$boundary"

      capture_command "$TAF_BIN" publish --yes --release --create-repo
      _taf_project_require_publish_failure \
        "publish $boundary interruption" || exit 1
      first_output=$TAFFISH_CAPTURE_OUTPUT
      case "$boundary" in
        repository)
          operation=
          stage=REPOSITORY-READY
          mutation=repository-create
          ;;
        immutable)
          operation=CREATE-POLICY
          stage=REPOSITORY-READY
          mutation=immutable-put
          ;;
        ruleset)
          operation=CREATE-POLICY
          stage=REPOSITORY-READY
          mutation=ruleset-post
          ;;
        branch)
          operation=CREATE-BRANCH
          stage=REPOSITORY-POLICY-READY
          mutation=branch-push
          ;;
      esac
      if [ "$boundary" = repository ]; then
        assert_contains "$first_output" "[publish:unavailable]" \
          "repository interruption classification" || exit 1
        assert_contains "$first_output" \
          "failed to inspect GitHub repository metadata" \
          "repository post-create metadata inspection" || exit 1
        assert_contains "$first_output" \
          "Last confirmed stage: $stage" \
          "repository interruption last confirmed stage" || exit 1
        assert_contains "$first_output" \
          "rerun the same taf publish command" \
          "repository interruption retry guidance" || exit 1
        gh_results=$(cat "$FAKE_PUBLISH_STATE/gh-results.log")
        assert_contains "$gh_results" "status=1" \
          "fake gh records interrupted status" || exit 1
        assert_contains "$gh_results" "after-state=" \
          "fake gh records post-command state" || exit 1
        assert_contains "$gh_results" "outage-gh" \
          "fake gh records outage marker" || exit 1
        assert_contains "$gh_results" "connection reset by peer" \
          "fake gh records interrupted stderr" || exit 1
      else
        _taf_project_assert_publish_interruption "$first_output" \
          "$operation" "$stage" "$boundary interruption" || {
          _taf_project_publish_diagnostics
          exit 1
        }
      fi

      rm -f "$FAKE_PUBLISH_STATE/outage-git" "$FAKE_PUBLISH_STATE/outage-gh"
      capture_command "$TAF_BIN" publish --yes --release --create-repo
      _taf_project_require_publish_success \
        "publish $boundary recovery" || exit 1
      second_output=$TAFFISH_CAPTURE_OUTPUT
      assert_contains "$second_output" "outcome : resumed" \
        "$boundary resumed outcome" || exit 1
      _taf_project_assert_mutation_count "$mutation" 1 \
        "$boundary mutation count after recovery" || exit 1
      _taf_project_assert_mutation_count repository-create 1 \
        "$boundary repository create count" || exit 1
      _taf_project_assert_mutation_count release-create 1 \
        "$boundary release create count" || exit 1
    ) || return 1
  done
}

_taf_project_case_publish_resumes_release_and_noops() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-release
  mkdir -p "$dir"
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-release || exit 1
    : > "$FAKE_PUBLISH_STATE/fail-after-release"

    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_failure \
      "publish release interruption" || exit 1
    first_output=$TAFFISH_CAPTURE_OUTPUT
    _taf_project_assert_publish_interruption "$first_output" \
      "CREATE-RELEASE" "REMOTE-TAG-READY" \
      "release interruption" || {
      _taf_project_publish_diagnostics
      exit 1
    }

    rm -f "$FAKE_PUBLISH_STATE/outage-gh"
    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_success \
      "publish release recovery" || exit 1
    second_output=$TAFFISH_CAPTURE_OUTPUT
    assert_contains "$second_output" "outcome : resumed" \
      "release resumed outcome" || exit 1
    mutations_before=$(wc -l < "$FAKE_PUBLISH_STATE/mutations.log")
    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_success \
      "completed publish no-op" || exit 1
    third_output=$TAFFISH_CAPTURE_OUTPUT
    mutations_after=$(wc -l < "$FAKE_PUBLISH_STATE/mutations.log")
    assert_contains "$third_output" "outcome : skipped" \
      "completed publish no-op outcome" || exit 1
    assert_eq "$mutations_before" "$mutations_after" \
      "completed publish has no repeated mutations" || exit 1
    _taf_project_assert_mutation_count release-create 1 \
      "release create count after no-op" || exit 1
  )
}

_taf_project_case_publish_retry_create_repo() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-retry-create
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-retry-create || exit 1
    journal=$TAFFISH_USER_HOME/history/publish/taffish--publish-retry-create/v0.1.0-r1.json

    capture_command "$TAF_BIN" publish --release --yes
    _taf_project_require_publish_failure "missing repository without creation permission" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "--create-repo" "missing repository guidance" || exit 1
    [ ! -e "$journal" ] || { harness_fail "failed preflight pinned publish intent"; exit 1; }
    [ ! -e .git ] || { harness_fail "failed preflight initialized Git"; exit 1; }
    assert_eq '' "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "preflight remote writes" || exit 1

    capture_command "$TAF_BIN" publish --release --create-repo --dry-run
    _taf_project_require_publish_success "preview with creation permission" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "outcome : planned" "corrected preview" || exit 1
    if [ -e "$journal" ] || [ -e .git ]; then
      harness_fail "preview wrote local state"
      exit 1
    fi
    assert_eq '' "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "preview remote writes" || exit 1

    capture_command "$TAF_BIN" publish --release --create-repo --yes
    _taf_project_require_publish_success "corrected publish" || exit 1
    [ -s "$journal" ] || { harness_fail "missing journal after publish"; exit 1; }
    _taf_project_assert_mutation_count repository-create 1 "repository created once" || exit 1
    _taf_project_assert_mutation_count release-create 1 "release created once" || exit 1
    before=$(cat "$FAKE_PUBLISH_STATE/mutations.log")
    capture_command "$TAF_BIN" publish --release --create-repo --yes
    _taf_project_require_publish_success "repeat corrected publish" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" "outcome : skipped" "repeat outcome" || exit 1
    assert_eq "$before" "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "no repeated mutations" || exit 1
  )
}

_taf_project_case_publish_concurrent_channels() {
  for mode in normal interrupted; do
    (
      dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-concurrent-$mode
      export TAFFISH_USER_HOME=$dir/home
      _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
      _taf_project_prepare_publish_project "$dir/work" concurrent 0.1.0 --tool || exit 1
      : > "$FAKE_PUBLISH_STATE/repository"
      printf PUBLIC > "$FAKE_PUBLISH_STATE/visibility"
      python3 -I - "$mode" <<'PY'
import json
import os
from pathlib import Path
import select
import subprocess
import sys

state = Path(os.environ["FAKE_PUBLISH_STATE"])
journal = Path(os.environ["TAFFISH_USER_HOME"]) / "history/publish/taffish--concurrent/v0.1.0-r1.json"
command = [os.environ["TAF_BIN"], "publish", "--release"]
interrupted = sys.argv[1] == "interrupted"

def publish(*args, timeout=30):
    return subprocess.run(command + list(args), capture_output=True, text=True, timeout=timeout)

# Stop only the first tag query, after entering preflight but before a journal exists.
pause, resume = state / "pause-tags", state / "resume-tags"
os.mkfifo(pause)
os.mkfifo(resume)
ready = os.open(pause, os.O_RDWR)
go = os.open(resume, os.O_RDWR)
owner = subprocess.Popen(command + ["--yes"], stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True)
try:
    if not select.select([ready], [], [], 15)[0]:
        raise TimeoutError("publish did not reach tag preflight")
    pause.unlink()
    assert not journal.exists()
    contender = publish("--pre", "--yes", timeout=15)
    assert contender.returncode != 0 and "[publish:conflict]" in contender.stderr, contender
    assert "in progress" in contender.stderr, contender
    lock = journal.with_suffix(".json.lock")
    inode = lock.stat().st_ino
    preview = publish("--pre", "--dry-run")
    assert preview.returncode == 0 and "outcome : planned" in preview.stdout, preview
    assert not journal.exists() and not Path(".git").exists()
    assert not (state / "mutations.log").read_bytes()
    if interrupted:
        (state / "fail-after-remote-tag").touch()
finally:
    os.write(go, b"go\n")
    try:
        output, _ = owner.communicate(timeout=30)
    except subprocess.TimeoutExpired:
        owner.kill()
        owner.wait()
        raise
    finally:
        os.close(ready)
        os.close(go)
        resume.unlink()

if interrupted:
    assert owner.returncode != 0 and "[publish:unavailable]" in output, output
    assert not (state / "release-tag").exists()
    (state / "outage-git").unlink()
else:
    assert owner.returncode == 0, output
saved = journal.read_bytes()
record = json.loads(saved)
assert record["channel"] == "latest", record
assert record["status"] == ("unavailable" if interrupted else "ready"), record
wrong = publish("--pre", "--dry-run")
assert wrong.returncode != 0 and "[publish:conflict]" in wrong.stderr, wrong
assert journal.read_bytes() == saved
retry = publish("--yes")
outcome = "resumed" if interrupted else "skipped"
assert retry.returncode == 0 and "outcome : " + outcome in retry.stdout, retry
assert lock.stat().st_ino == inode
assert (state / "release-prerelease").read_text() == "false"
assert (state / "release-latest-policy").read_text() == "true"
mutations = (state / "mutations.log").read_text().splitlines()
assert mutations == ["branch-push", "remote-tag-push", "release-create"], mutations
PY
    ) || return 1
  done
}

_taf_project_case_publish_dry_run_and_conflict() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-conflict
  mkdir -p "$dir"
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-conflict || exit 1

    capture_command "$TAF_BIN" publish --dry-run --release --create-repo --build
    _taf_project_require_publish_success "publish dry-run" || exit 1
    dry_output=$TAFFISH_CAPTURE_OUTPUT
    assert_contains "$dry_output" "outcome : planned" "publish dry-run outcome" || exit 1
    if [ -s "$FAKE_PUBLISH_STATE/mutations.log" ]; then
      printf 'dry-run executed fake remote mutations\n' >&2
      exit 1
    fi
    journal=$TAFFISH_USER_HOME/history/publish/taffish--publish-conflict/v0.1.0-r1.json
    [ ! -e "$journal" ] || {
      printf 'dry-run created a publish journal: %s\n' "$journal" >&2
      exit 1
    }
    [ ! -e target/taf-publish-conflict-v0.1.0-r1 ] || {
      printf 'dry-run --build created a command wrapper\n' >&2
      exit 1
    }
    [ ! -e target/.taf-publish-conflict-v0.1.0-r1 ] || {
      printf 'dry-run --build created a frozen snapshot\n' >&2
      exit 1
    }

    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_success \
      "publish before conflict fixture" || exit 1
    printf '%040d' 0 > "$FAKE_PUBLISH_STATE/remote-tag"
    mutations_before=$(wc -l < "$FAKE_PUBLISH_STATE/mutations.log")
    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_failure \
      "publish conflicting remote tag" || exit 1
    conflict_output=$TAFFISH_CAPTURE_OUTPUT
    assert_contains "$conflict_output" "[publish:conflict]" \
      "publish conflict classification" || exit 1
    mutations_after=$(wc -l < "$FAKE_PUBLISH_STATE/mutations.log")
    assert_eq "$mutations_before" "$mutations_after" \
      "conflict performs no further mutations" || exit 1
  )
}

_taf_project_case_publish_local_tag_locale_independent() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-localized-tag
  mkdir -p "$dir"
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project \
      "$dir/work" publish-localized-tag || exit 1
    : > "$FAKE_PUBLISH_STATE/localized-missing-tag"

    capture_command "$TAF_BIN" publish --yes --release --create-repo
    _taf_project_require_publish_success \
      "publish with localized missing-tag diagnostic" || {
      _taf_project_publish_diagnostics
      exit 1
    }
    output=$TAFFISH_CAPTURE_OUTPUT
    assert_contains "$output" "outcome : created" \
      "localized missing-tag publish outcome" || exit 1
    git_results=$(cat "$FAKE_PUBLISH_STATE/git-results.log")
    assert_contains "$git_results" "show-ref" \
      "localized missing-tag uses exact ref inspection" || exit 1
    assert_contains "$git_results" "se necesita una sola revision" \
      "fake git emitted non-English missing-tag diagnostic" || exit 1
    _taf_project_assert_mutation_count repository-create 1 \
      "localized missing-tag repository create count" || exit 1
    _taf_project_assert_mutation_count release-create 1 \
      "localized missing-tag release create count" || exit 1
  )
}

_taf_project_case_publish_channel_policy() {
  for policy in latest pre no-latest; do
    (
      dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-policy-$policy
      mkdir -p "$dir"
      _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
      case "$policy" in
        latest) set --; version=2.0.0-a.7.10; previous=2.0.0-a.7.3 ;;
        pre) set -- --pre; version=2.0.0-rc.10; previous=2.0.0 ;;
        no-latest) set -- --no-latest; version=1.9.0; previous=2.0.0 ;;
      esac
      _taf_project_prepare_publish_project \
        "$dir/work" "publish-policy-$policy" "$version" || exit 1
      : > "$FAKE_PUBLISH_STATE/repository"
      printf '%040d\trefs/tags/v%s-r1\n' 1 "$previous" > "$FAKE_PUBLISH_STATE/other-tags"
      printf 'v%s-r1' "$previous" > "$FAKE_PUBLISH_STATE/latest-tag"
      local_before=$(find . -type f -exec cksum {} \; | LC_ALL=C sort)
      capture_command "$TAF_BIN" publish --release --build --dry-run "$@"
      _taf_project_require_publish_success "channel $policy dry-run" || exit 1
      planned=$TAFFISH_CAPTURE_OUTPUT
      assert_contains "$planned" '--verify-tag' "channel verifies remote tag" || exit 1
      local_after=$(find . -type f -exec cksum {} \; | LC_ALL=C sort)
      assert_eq "$local_before" "$local_after" "channel dry-run leaves project intact" || exit 1
      [ ! -s "$FAKE_PUBLISH_STATE/mutations.log" ] || exit 1
      journal=$TAFFISH_USER_HOME/history/publish/taffish--publish-policy-$policy/v$version-r1.json
      [ ! -e "$journal" ] || exit 1

      capture_command "$TAF_BIN" publish --release --build --yes "$@"
      _taf_project_require_publish_success "channel $policy execution" || exit 1
      create_command=$(grep '^gh release create ' "$FAKE_PUBLISH_STATE/commands.log")
      # Plans show a project-relative notes path; execution uses its absolute path.
      notes_and_flags=${create_command#* --notes-file }
      assert_eq "$(pwd -P)/release.md" "${notes_and_flags%% --verify-tag*}" \
        "execution notes file" || exit 1
      normalized_command="${create_command%% --notes-file *} --notes-file release.md --verify-tag${create_command#* --verify-tag}"
      assert_contains "$planned" "$normalized_command" "plan/execution channel command" || exit 1
      expected_pre=false
      [ "$policy" != pre ] || expected_pre=true
      assert_eq "$expected_pre" "$(cat "$FAKE_PUBLISH_STATE/release-prerelease")" \
        "channel prerelease state" || exit 1
      if [ "$policy" = latest ]; then
        assert_eq "v$version-r1" "$(cat "$FAKE_PUBLISH_STATE/latest-tag")" \
          "default explicitly promotes alpha-named version" || exit 1
      else
        assert_eq "v$previous-r1" "$(cat "$FAKE_PUBLISH_STATE/latest-tag")" \
          "non-latest channel preserves recommendation" || exit 1
      fi
      # Model another release becoming Latest after this transaction completes.
      printf 'v99.0.0-r1' > "$FAKE_PUBLISH_STATE/latest-tag"
      before=$(cat "$FAKE_PUBLISH_STATE/mutations.log")
      capture_command "$TAF_BIN" publish --release --build --yes "$@"
      _taf_project_require_publish_success "channel $policy no-op" || exit 1
      assert_eq "$before" "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" \
        "channel no-op does not mutate" || exit 1
      assert_eq v99.0.0-r1 "$(cat "$FAKE_PUBLISH_STATE/latest-tag")" \
        "retry does not reclaim Latest" || exit 1
    ) || return 1
  done
}

_taf_project_case_publish_channel_resume_and_journal() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-channel-resume
  mkdir -p "$dir"
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-channel-resume || exit 1
    : > "$FAKE_PUBLISH_STATE/fail-after-release"
    capture_command "$TAF_BIN" publish --release --pre --yes --create-repo
    _taf_project_require_publish_failure "pre-release transport interruption" || exit 1
    _taf_project_assert_publish_interruption "$TAFFISH_CAPTURE_OUTPUT" \
      CREATE-RELEASE REMOTE-TAG-READY "pre-release interruption" || exit 1
    before=$(cat "$FAKE_PUBLISH_STATE/mutations.log")
    capture_command "$TAF_BIN" publish --release --no-latest --yes --create-repo
    _taf_project_require_publish_failure "channel intent changed during outage" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" '[publish:conflict]' "journal channel conflict" || exit 1
    assert_eq "$before" "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "conflict does not mutate" || exit 1
    rm -f "$FAKE_PUBLISH_STATE/outage-gh"
    capture_command "$TAF_BIN" publish --release --pre --yes --create-repo
    _taf_project_require_publish_success "pre-release recovery" || exit 1
    assert_eq true "$(cat "$FAKE_PUBLISH_STATE/release-prerelease")" "recovered prerelease" || exit 1
    _taf_project_assert_mutation_count release-create 1 "recovery avoids duplicate Release" || exit 1
    journal=$TAFFISH_USER_HOME/history/publish/taffish--publish-channel-resume/v0.1.0-r1.json
    # Old journals lack channel fields. Remote facts must still enforce type.
    sed '/"channel"/d; /"latest_policy"/d' "$journal" > "$dir/legacy.json"
    cp "$dir/legacy.json" "$journal"
    capture_command "$TAF_BIN" publish --release --yes --create-repo
    _taf_project_require_publish_failure "legacy journal remote type conflict" || exit 1
    assert_contains "$TAFFISH_CAPTURE_OUTPUT" '[publish:conflict]' "remote type conflict" || exit 1
    assert_eq "$before" "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "legacy conflict does not mutate" || exit 1
    capture_command "$TAF_BIN" publish --release --pre --yes --create-repo
    _taf_project_require_publish_success "legacy journal matching pre-release" || exit 1
    rm "$journal"
    capture_command "$TAF_BIN" publish --release --pre --yes --create-repo
    _taf_project_require_publish_success "no journal matching pre-release" || exit 1
    _taf_project_assert_mutation_count release-create 1 "no-journal recovery avoids duplicates" || exit 1
  )
}

_taf_project_case_publish_release_identity() {
  dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-release-identity
  mkdir -p "$dir"
  (
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-release-identity || exit 1
    capture_command "$TAF_BIN" publish --release --yes --create-repo
    _taf_project_require_publish_success "release identity fixture" || exit 1
    before=$(cat "$FAKE_PUBLISH_STATE/mutations.log")
    for defect in prerelease draft title notes incomplete; do
      cp "$FAKE_PUBLISH_STATE/release-title" "$dir/title"
      cp "$FAKE_PUBLISH_STATE/release-notes" "$dir/notes"
      case "$defect" in
        prerelease) printf true > "$FAKE_PUBLISH_STATE/release-prerelease" ;;
        draft) : > "$FAKE_PUBLISH_STATE/release-draft" ;;
        title) printf 'different title' > "$FAKE_PUBLISH_STATE/release-title" ;;
        notes) printf 'different notes' > "$FAKE_PUBLISH_STATE/release-notes" ;;
        incomplete) printf null > "$FAKE_PUBLISH_STATE/release-prerelease" ;;
      esac
      capture_command "$TAF_BIN" publish --release --yes --create-repo
      _taf_project_require_publish_failure "release $defect is rejected" || exit 1
      category=conflict
      [ "$defect" != incomplete ] || category=unavailable
      assert_contains "$TAFFISH_CAPTURE_OUTPUT" "[publish:$category]" "release $defect category" || exit 1
      assert_eq "$before" "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "release $defect no overwrite" || exit 1
      printf false > "$FAKE_PUBLISH_STATE/release-prerelease"
      rm -f "$FAKE_PUBLISH_STATE/release-draft"
      cp "$dir/title" "$FAKE_PUBLISH_STATE/release-title"
      cp "$dir/notes" "$FAKE_PUBLISH_STATE/release-notes"
    done
  )
}

_taf_project_case_publish_tag_only_and_channel_options() {
  for language in en zh; do
    capture_command env TAFFISH_LANGUAGE="$language" "$TAF_BIN" publish --help
    _taf_project_require_publish_success "publish $language help" || return 1
    for flag in --latest --pre --no-latest --release --dry-run --yes; do
      assert_contains "$TAFFISH_CAPTURE_OUTPUT" "$flag" "publish $language help flag" || return 1
    done
  done
  for policy in latest pre no-latest; do
    (
      dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-tag-only-$policy
      mkdir -p "$dir"
      _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
      _taf_project_prepare_publish_project "$dir/work" "publish-tag-only-$policy" || exit 1
      # A tag-only publish neither needs release.md nor creates a Release.
      rm release.md
      capture_command "$TAF_BIN" publish --yes --create-repo "--$policy"
      _taf_project_require_publish_success "tag-only $policy" || exit 1
      assert_contains "$TAFFISH_CAPTURE_OUTPUT" 'tag-only' "explicit tag-only summary" || exit 1
      [ ! -e "$FAKE_PUBLISH_STATE/release-tag" ] || exit 1
      _taf_project_assert_mutation_count release-create 0 "tag-only release count" || exit 1
      for second in latest pre no-latest; do
        [ "$policy" != "$second" ] || continue
        before=$(cat "$FAKE_PUBLISH_STATE/mutations.log")
        capture_command "$TAF_BIN" publish --yes "--$policy" "--$second"
        _taf_project_require_publish_failure "incompatible channel options" || exit 1
        assert_contains "$TAFFISH_CAPTURE_OUTPUT" '--' "channel conflict diagnostic" || exit 1
        assert_eq "$before" "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "CLI rejection is read-only" || exit 1
      done
    ) || return 1
  done
}

_taf_project_case_publish_stage_output() {
  (
    dir=$TAFFISH_TEST_TMP_ROOT/taf-publish-stage-output
    mkdir -p "$dir"
    _taf_project_setup_fake_publish_commands "$dir/fake" || exit 1
    _taf_project_prepare_publish_project "$dir/work" publish-stage-output || exit 1
    "$TAF_BIN" publish --dry-run --release --create-repo >"$dir/preview.out" 2>"$dir/preview.err" || exit 1
    assert_contains "$(cat "$dir/preview.err")" "Checking release commit" "early publish status" || exit 1
    assert_not_contains "$(cat "$dir/preview.err")" "Applying publish step" "dry-run does not claim writes" || exit 1
    [ ! -s "$FAKE_PUBLISH_STATE/mutations.log" ] || exit 1

    "$TAF_BIN" publish --yes --build --release --create-repo >"$dir/publish.out" 2>"$dir/publish.err" || {
      cat "$dir/publish.err" >&2
      _taf_project_publish_diagnostics
      exit 1
    }
    assert_contains "$(cat "$dir/publish.out")" "outcome : created" "publish outcome" || exit 1
    assert_not_contains "$(cat "$dir/publish.out")" "[TAF] Checking release commit" "status is not stdout" || exit 1
    _taf_project_assert_mutation_count repository-create 1 "one repository" || exit 1
    _taf_project_assert_mutation_count release-create 1 "one release" || exit 1
    before=$(cat "$FAKE_PUBLISH_STATE/mutations.log")
    "$TAF_BIN" publish --yes --build --release --create-repo >"$dir/noop.out" 2>"$dir/noop.err" || exit 1
    assert_eq "$before" "$(cat "$FAKE_PUBLISH_STATE/mutations.log")" "notices cannot cause writes" || exit 1
    assert_not_contains "$(cat "$dir/noop.err")" "Applying publish step" "matching state is not a mutation" || exit 1
  )
}

run_taf_project_conformance() {
  run_case "taf-project/inline-source-boundaries" \
    python3 "$TAFFISH_TEST_REPO_ROOT/test/taffish/argument-contract.py" project-boundaries
  run_case "taf-project/publish-stage-output" _taf_project_case_publish_stage_output
  run_case "taf-project/publish-interface-gate" _taf_project_case_publish_interface_gate
  run_case "taf-project/publish-interface-git-tree" _taf_project_case_publish_interface_git_tree
  run_case "taf-project/publish-preview-index" _taf_project_case_publish_preview_index
  run_case "taf-project/publish-pins-source" _taf_project_case_publish_pins_source
  run_case "taf-project/publish-enclosing-worktree" _taf_project_case_publish_enclosing_worktree
  run_case "taf-project/publish-explicit-branch" _taf_project_case_publish_explicit_ref branch
  run_case "taf-project/publish-explicit-tag" _taf_project_case_publish_explicit_ref tag
  run_case "taf-project/new-check-compile-from-nested" _taf_project_case_new_check_compile_from_nested
  run_case "taf-project/flow-dependency-identity" _taf_project_case_flow_dependency_identity
  run_case "taf-project/flow-backend" \
    python3 "$TAFFISH_TEST_REPO_ROOT/test/taf-project/flow-backend.py"
  run_case "taf-project/interface-author-check" _taf_project_case_interface_author_check
  run_case "taf-project/interface-regression" \
    python3 "$TAFFISH_TEST_REPO_ROOT/test/taf-project/interface-regression.py" \
    "$TAF_BIN" "$TAFFISH_TEST_TMP_ROOT"
  run_case "taf-project/smoke-placeholder-boundary" \
    _taf_project_case_smoke_placeholder_boundary
  run_case "taf-project/build-wrapper-run-compile-help" _taf_project_case_build_wrapper_run_compile_help
  run_case "taf-project/build-uses-frozen-snapshot" _taf_project_case_build_uses_frozen_snapshot
  run_case "taf-project/wrapper-pipeline-concurrency" \
    _taf_project_case_wrapper_pipeline_concurrency
  run_case "taf-project/wrapper-history-concurrency" \
    _taf_project_case_wrapper_history_concurrency
  run_case "taf-project/unicode-build-and-history" \
    _taf_project_case_unicode_build_and_history
  run_case "taf-project/utf8-project-writes" _taf_project_case_utf8_project_writes
  run_case "taf-project/run-stdin-process-boundary" \
    _taf_project_case_run_stdin_process_boundary
  run_case "taf-project/run-concurrent-temp-directories" _taf_project_case_run_concurrent_temp_directories
  run_case "taf-project/build-nested-documents" _taf_project_case_build_nested_documents
  run_case "taf-project/build-literal-document-paths" _taf_project_case_build_literal_document_paths
  run_case "taf-project/build-is-idempotent-and-exact" _taf_project_case_build_is_idempotent_and_exact
  run_case "taf-project/new-docker-native-actions" _taf_project_case_new_docker_workflow_contract
  run_case "taf-project/publish-resumes-early-remote-boundaries" _taf_project_case_publish_resumes_early_remote_boundaries
  run_case "taf-project/publish-resumes-remote-tag" _taf_project_case_publish_resumes_remote_tag
  run_case "taf-project/publish-build-resumes-without-rebuild" _taf_project_case_publish_build_resumes_without_rebuild
  run_case "taf-project/publish-resumes-release-and-noops" _taf_project_case_publish_resumes_release_and_noops
  run_case "taf-project/publish-retry-create-repo" _taf_project_case_publish_retry_create_repo
  run_case "taf-project/publish-concurrent-channels" _taf_project_case_publish_concurrent_channels
  run_case "taf-project/publish-dry-run-and-conflict" _taf_project_case_publish_dry_run_and_conflict
  run_case "taf-project/publish-local-tag-locale-independent" \
    _taf_project_case_publish_local_tag_locale_independent
  run_case "taf-project/publish-channel-policy" _taf_project_case_publish_channel_policy
  run_case "taf-project/publish-channel-resume-and-journal" _taf_project_case_publish_channel_resume_and_journal
  run_case "taf-project/publish-release-identity" _taf_project_case_publish_release_identity
  run_case "taf-project/publish-tag-only-and-channel-options" _taf_project_case_publish_tag_only_and_channel_options
}
