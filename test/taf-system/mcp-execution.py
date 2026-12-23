"""Offline stdio dispatch tests. --oci explicitly opts into a local, pinned
engine for these generated echo/cat fixtures only. No user plans or data."""
import hashlib
import importlib
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
RUNNER = Path(os.environ["TAFFISH_MCP_BIN"]).resolve()
REAL = sys.argv[1:] == ["--oci"]
PLAN = "taffish_plan_invocation"
CHECK = "taffish_check_execution"
SUMMARY = "taffish_get_plan_summary"
REVIEW = "taffish_request_run_review"
START = "taffish_start_approved_run"
RUN = "taffish_run_plan"
RESULT = "taffish_get_run_result"
DEMO = "<taffish>\ncat 'demo reads.txt' > summary.txt\nprintf 'ok\\n'\n"
PAYLOAD = b"alpha\nbeta\n"
FILE = dict(kind="file", path="demo.taf", inputs=["demo reads.txt"], outputs=["summary.txt"])

# Deliberately does not evaluate a script. It records dispatch attempts and
# supplies a few deterministic engine responses for protocol and fault tests.
STUB = r'''#!/usr/bin/env python3
import json, os, sys, time
from pathlib import Path
root = Path(__file__).parent
assert not any(k.startswith(("TAFFISH_", "TAF_")) for k in os.environ)
assert sys.stdin.buffer.read() == b""
if sys.argv[1] == "context":
    print(json.dumps([{"Endpoints": {"docker": {"Host": "unix:///fixture-only"}}}]))
elif sys.argv[1] == "image":
    info = root / "image.json"
    print(info.read_text() if info.exists() else json.dumps([dict(Id="a"*64, Config={})]))
elif sys.argv[1] == "run":
    with (root/"calls").open("a") as f:
        f.write(json.dumps(sys.argv)+"\n")
    mount = sys.argv[sys.argv.index("--mount")+1].split(",")[1][4:]
    assert "--network=none" in sys.argv and "--read-only" in sys.argv
    base = root / ("allowlist-state" if (root/"allowlist-state").exists() else "state")
    assert "--pull=never" in sys.argv and Path(mount).resolve().parent.parent == base.resolve()
    assert "--user=65534:65534" in sys.argv
    assert "--cap-drop=ALL" in sys.argv
    assert "--security-opt=no-new-privileges" in sys.argv
    assert os.environ["DOCKER_HOST"] == "unix:///fixture-only"
    assert (Path(mount)/"program").stat().st_mode & 0o777 == 0o444
    text = (Path(mount)/"program").read_text()
    if "CPU=2" in text:
        assert "--cpus=2" in sys.argv and "--memory=768m" in sys.argv
        assert "--pids-limit=72" in sys.argv
    else:
        assert "--cpus=1" in sys.argv and "--memory=512m" in sys.argv
        assert "--pids-limit=64" in sys.argv
    if "broken-frame" in text: print("0\n5"); sys.exit(0)
    if "sleep" in text: time.sleep(20)
    if "huge" in text: sys.stderr.buffer.write(b"a"*9000000)
    elif "exit 5" in text: print("5\n0")
    elif "missing" in text: print("0\n0\n-1")
    elif "empty" in text: print("0\n0\n0")
    elif sys.argv[-1] == "/job/driver": print("0\n0")
    else: sys.stdout.buffer.write(b"0\n3\nok\n11\nalpha\nbeta\n")
'''


class Client:
    def __init__(self, cwd, env):
        self.proc = subprocess.Popen([os.environ["TAFFISH_MCP_BIN"]], cwd=cwd, env=env,
                                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.seq = 0

    def request(self, method, params, notify=False):
        self.seq += 1
        msg = dict(jsonrpc="2.0", method=method, params=params)
        if not notify:
            msg["id"] = self.seq
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()
        if not notify:
            assert select.select([self.proc.stdout], [], [], 35)[0], method
            row = json.loads(self.proc.stdout.readline())
            assert row["id"] == self.seq, row
            return row["result"]

    def call(self, tool, args, error=False):
        row = self.request("tools/call", {"name": tool, "arguments": args})
        if error is not None:
            assert row["isError"] is error, row
        return row.get("structuredContent", {})

    def close(self):
        self.proc.stdin.close()
        assert self.proc.wait(20) == 0
        assert not self.proc.stdout.read()


def done(c, rid, expected):
    for _ in range(100):
        row = c.call(RESULT, dict(requestKey=rid), error=None)
        if row["executionStatus"] != "running":
            if row["executionStatus"] != expected and "stderrPath" in row:
                print(Path(row["stderrPath"]).read_bytes()[-1000:])
            assert row["executionStatus"] == expected, row
            print(expected, rid, row["artifactStatus"], row.get("exitCode"), flush=True)
            return row
        time.sleep(.15)
    raise AssertionError(rid)


def install_tool(image, *, case="mcp-tool"):
    """Real taf new --tool, pinned local Git source. The only command is echo."""
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(ROOT / "test/taf-hub"))
    fixture = importlib.import_module("install-interface")
    f = fixture.Fixture(case)
    name, version = fixture.APP, image.rsplit(":", 1)[1]
    upstream, revision = version.rsplit("-r", 1)
    f.cli("new", name, "--tool", "--version", upstream, "--release", revision,
          "--image", image, cwd=f.root)
    repo = f.root / name
    manifest = repo / "taffish.toml"
    manifest.write_text(manifest.read_text().replace("TODO --help", "echo fixed").replace("TODO", "echo"))
    doc = json.loads(fixture.catalog.CWL.read_bytes())
    doc["taffish:app"]["version"] = version
    doc["baseCommand"] = ["taf-" + name, "echo", "fixed"]
    raw = fixture.catalog.encode(doc)
    (repo / "docs/interface.cwl").write_bytes(raw)
    f.git_command("init", "--quiet", cwd=repo)
    f.git_command("add", "--all", cwd=repo)
    f.git_command("commit", "--quiet", "-m", "Test tool", cwd=repo)
    f.git_command("tag", "v" + version, cwd=repo)
    commit = f.git_command("rev-parse", "HEAD", cwd=repo).stdout.strip()
    f.index, _ = fixture.catalog.release(1, source_commit=commit, document=doc)
    fixture.catalog.unbind(f.index)
    record = f.record(name, version)
    record.update(kind="tool", tag="v" + version, license="Apache-2.0",
                  paths={"main": "src/main.taf", "help": "docs/help.md"})
    record["source"].update(local_path=str(repo), repository_url=repo.as_uri(), ref="v" + version)
    f.save()
    f.cli("install", name, version)
    assert (f.manifest(name, version).parent / "src/main.taf").read_bytes() == (repo / "src/main.taf").read_bytes()
    return f, dict(kind="app", appRef=f"taf-{name}-v{version}", entry="main", scenario="count",
                   values={"sample_count": 1}, interfaceSha256=hashlib.sha256(raw).hexdigest())


def suite(root):
    state, work = root / "state", root / "workspace"
    state.mkdir(mode=0o700)
    work.mkdir()
    text, data = work / "demo.taf", work / "demo reads.txt"
    text.write_text(DEMO)
    data.write_bytes(PAYLOAD)
    env = {k: v for k, v in os.environ.items() if not k.startswith("TAFFISH_MCP_")}
    env.update(TAFFISH_MCP_MODE="execute", TAFFISH_MCP_RUNNER=str(RUNNER),
               TAFFISH_MCP_STATE=str(state), TAFFISH_CONFIG="",
               TAFFISH_USER_HOME=str(root / "user"), TAFFISH_SYSTEM_HOME=str(root / "system"))
    if REAL:
        engine, image = os.environ["TEST_OCI_ENGINE"], os.environ["TEST_OCI_IMAGE"]
        sys.dont_write_bytecode = True
        sys.path.insert(0, str(ROOT / "test/taf-hub"))
        fixture = importlib.import_module("install-interface")
        raw = fixture.catalog.CWL.read_bytes()
        f = fixture.Installation("mcp-oci", bundled=raw)
        f.install(fixture.APP, fixture.VERSION)
        env.update(TAFFISH_USER_HOME=str(f.home), TAFFISH_SYSTEM_HOME=str(f.system))
        app = dict(kind="app", appRef="taf-contract-demo-v0.1.0-r1", entry="main",
                   scenario="count", values={"sample_count": 1},
                   interfaceSha256=hashlib.sha256(raw).hexdigest())
        f.cli("new", "demoflow", "--flow", cwd=work)
        (work / "demoflow/src/main.taf").write_text(DEMO)
    else:
        engine, image = root / "docker", "a" * 64
        engine.write_text(STUB)
        engine.chmod(0o700)
    env.update(TAFFISH_MCP_ENGINE=str(engine), TAFFISH_MCP_IMAGE=image)
    if not REAL:
        # Another executable with a plausible name must not expose execution.
        foreign = root / "taffish-mcp-other"
        foreign.symlink_to(engine)
        other = Client(work, dict(env, TAFFISH_MCP_RUNNER=str(foreign)))
        tools = {t["name"] for t in other.request("tools/list", {})["tools"]}
        assert not tools.intersection({RUN, RESULT, SUMMARY, REVIEW, START})
        assert other.call(CHECK, {})["status"] == "disabled"
        for tool in [SUMMARY, REVIEW, START]:
            other.call(tool, {}, error=True)
        other.close()
        unavailable = Client(work, dict(env, TAFFISH_MCP_STATE=str(work),
                                        TAFFISH_MCP_ENGINE="", TAFFISH_MCP_LIMITS='{"cpus":0}'))
        check = unavailable.call(CHECK, {})
        assert check["status"] == "blocked" and check["execution_enabled"]
        assert {i["code"] for i in check["issues"]} == {
            "state_unavailable", "invalid_limits", "engine_unavailable"}
        unavailable.close()
    c = Client(work, env)
    assert not c.call(PLAN, FILE)["executionEligible"]
    if REAL:
        assert not c.call(PLAN, app)["executionEligible"]
    c.close()
    env["TAFFISH_MCP_ALLOW_CODE"] = "1"
    c = Client(work, env)
    names = {row["name"] for row in c.request("tools/list", {})["tools"]}
    assert {CHECK, RESULT, SUMMARY, REVIEW, START, RUN} <= names and "taffish_install_app" not in names
    c.call(CHECK, {"mode":"classic"}, error=True)
    checked = c.call(CHECK, {})
    assert checked["status"] == "checked" and checked["issues"] == [], checked
    assert checked["resources"]["timeout"] == 60 and checked["codeAllowed"]
    if not REAL:
        for invalid in [None, False, [], {"cpus":2}, {"memoryMiB":True}, {"timeout":0}, {"shell":1}]:
            c.call(PLAN, dict(FILE, resources=invalid), error=True)
        for bad in [{"Id":"a"*64}, {"Id":"b"*64, "Config":{}},
                    {"Id":"a"*64, "Config":{"Volumes":{"/v":{}}}}]:
            (root/"image.json").write_text(json.dumps([bad]))
            assert c.call(CHECK, {})["issues"][0]["code"] == "image_unavailable"
            assert not c.call(PLAN, FILE)["executionEligible"]
        (root/"image.json").unlink()
        # The session window is bounded. Reading a summary does not renew it.
        old = c.call(PLAN, FILE)
        stale = {k:old[k] for k in ("planId","requestKey")}
        for _ in range(15):
            assert c.call(PLAN, FILE)["executionEligible"]
        assert c.call(SUMMARY, {"planId":old["planId"]})["expires"] == old["expires"]
        assert c.call(PLAN, FILE)["executionEligible"]
        for tool in (REVIEW, START, RUN):
            c.call(tool, stale, error=True)
        c.call(SUMMARY, {"planId":old["planId"]}, error=True)
    assert not list(state.iterdir())

    def stage(args, deny=False, via=RUN):
        p = c.call(PLAN, args)
        assert p["executionEligible"] and not p["executed"], p
        pair = dict(planId=p["planId"], requestKey=p["requestKey"])
        summary = c.call(SUMMARY, {"planId":p["planId"]})
        assert summary["planDigest"] == p["planDigest"] and summary["policy"] == p["policy"]
        assert "program" not in summary and summary["argv"] == p["argv"]
        assert summary["policy"]["resources"] == p["resources"]
        for tool in [RUN, START, REVIEW]:
            c.call(tool, dict(pair, approved=True), error=True)
        c.call(START, pair, error=True)
        assert not (state/p["planId"]).exists()
        first = c.call(via, pair)
        assert first["executionStatus"] == "awaiting_approval" and first["approvalStatus"] == "pending", first
        assert first["resources"] == p["resources"]
        for tool in [RUN, START, REVIEW]:
            assert c.call(tool, pair)["executionStatus"] == "awaiting_approval"
        # Test-only private state in this new temporary directory. Never
        # interact with a real user's approval state or terminal.
        path = state / first["runId"]
        frozen = json.loads((path / "request.json").read_bytes())
        assert frozen["digest"] == p["planDigest"] == first["planDigest"]
        assert frozen["expires"] == p["expires"] == first["expires"]
        if args["kind"] == "app":
            assert frozen["snapshot"]["plan"]["entry"] == summary["entry"] == "#main"
            assert frozen["snapshot"]["plan"]["scenario"] == summary["scenario"] == "count"
        assert not (path / "claimed").exists()
        if deny:
            proc = subprocess.run([RUNNER, "approve", first["runId"]], input=b"yes\n",
                                  env=env, cwd=work, capture_output=True)
            assert proc.returncode and not (path / "approved").exists()
        else:
            with (path / "approved").open("x") as f:
                os.fchmod(f.fileno(), 0o600)
                f.write(first["planDigest"])
            assert c.call(REVIEW, pair)["approvalStatus"] == "approved"
            assert c.call(RESULT, {"runId":p["planId"]})["approvalStatus"] == "approved"
            assert not (path / "claimed").exists()
        return pair

    if not REAL:
        # Exercise independent terminal review using an explicit *denial*.
        # Test plans and the state directory are freshly generated fixtures.
        declined = stage(FILE, deny=True)
        review_id = declined["planId"]
        master, slave = os.openpty()
        try:
            proc = subprocess.Popen([RUNNER, "approve", review_id], cwd=work, env=env,
                                    stdin=slave, stdout=slave, stderr=subprocess.PIPE)
            try:
                display = bytearray()
                deadline = time.monotonic() + 15
                while b"To allow this exact plan once, type " not in display:
                    assert time.monotonic() < deadline and proc.poll() is None, display
                    if select.select([master], [], [], .2)[0]:
                        display.extend(os.read(master, 4096))
                assert b"program" in display and b"demo reads.txt" in display, display
                os.write(master, b"deny\n")
                _, err = proc.communicate(timeout=15)
                assert proc.returncode == 0, err
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
        finally:
            os.close(slave)
            os.close(master)
        for tool in [RUN, REVIEW, START]:
            assert c.call(tool, declined, error=True)["executionStatus"] == "denied"
        assert not (state / review_id / "approved").exists()
        assert not c.call(PLAN, dict(FILE, stdin="other.txt"))["executionEligible"]
        assert not c.call(PLAN, dict(FILE, outputs=["DEMO READS.TXT"]))["executionEligible"]
        alias = work / "alias"
        alias.symlink_to(data)
        assert not c.call(PLAN, dict(FILE, inputs=["alias"]))["executionEligible"]

    pending = stage(FILE, deny=True)
    if not REAL:
        worker = subprocess.run([RUNNER, "_worker", pending["planId"]], cwd=work, env=env,
                                capture_output=True, timeout=15)
        assert worker.returncode != 0 and not (state / pending["planId"] / "claimed").exists()
        # A waiting or an expired request must not grant permission.
        frozen = state / pending["planId"] / "request.json"
        expired = json.loads(frozen.read_bytes())
        expired["expires"] = 0
        frozen.write_text(json.dumps(expired))
        c.call(RUN, pending, error=True)
    changed = stage(FILE, via=REVIEW)
    data.write_bytes(b"replaced")
    c.call(RUN, changed, error=True)
    c.call(START, changed, error=True)
    assert not (state / changed["planId"] / "claimed").exists()
    data.write_bytes(PAYLOAD)
    if not REAL:
        assert not (root / "calls").exists()
    jobs = [FILE]
    if REAL:
        jobs += [dict(kind="project", startDir="demoflow", inputs=FILE["inputs"],
                      outputs=FILE["outputs"]), app]
    for job in jobs:
        pair = stage(job, via=REVIEW)
        rid = pair["planId"]
        assert c.call(START, pair)["executionStatus"] == "running"
        report = done(c, rid, "completed")
        assert report["exitCode"] == 0 and report["artifactStatus"] == "collected"
        for tool in [RUN, START, REVIEW]:
            assert c.call(tool, pair) == report
        folder = Path(report["resultDirectory"])
        expected = b"contract-demo 0.1.0-r1\n" if job["kind"] == "app" else b"ok\n"
        assert (folder / ".stdout").read_bytes() == expected
        if job["kind"] != "app":
            assert (folder / "summary.txt").read_bytes() == PAYLOAD
        assert not (work / "summary.txt").exists() and data.read_bytes() == PAYLOAD
        print("verified", job["kind"], report["artifacts"], flush=True)
    c.close()
    c = Client(work, env)
    assert c.call(RESULT, dict(runId=rid)) == report
    c.call(RUN, pair, error=True)
    c.call(START, pair, error=True)
    c.call(SUMMARY, {"planId":rid}, error=True)
    if not REAL:
        assert len((root / "calls").read_text().splitlines()) == 1
        c.close()
        limits = {"cpus":3, "memoryMiB":768, "timeout":150, "pids":72}
        c = Client(work, dict(env, TAFFISH_MCP_LIMITS=json.dumps(limits)))
        text.write_text(DEMO + "echo CPU=::*CPUS*::\n")
        reduced = dict(FILE, resources={"cpus":2, "timeout":130})
        pair = stage(reduced)
        snapshot = json.loads((state/pair["planId"]/"request.json").read_bytes())["snapshot"]
        assert "CPU=2" in snapshot["plan"]["program"] and snapshot["timeout"] == 130
        c.call(START, pair)
        rec = done(c, pair["planId"], "completed")
        assert rec["resources"] == snapshot["resources"] and rec["resources"]["cpus"] == 2
        c.close()
        c = Client(work, env)
        for command, status, output, artifact in [
                ("exit 5", "failed", [], "partial"), ("echo missing", "completed", ["missing"], "missing"),
                ("echo empty", "completed", ["empty"], "collected"),
                ("echo huge", "output_limit", [], "unverified")]:
            text.write_text("<taffish>\n" + command + "\n")
            pair = stage(dict(FILE, outputs=output))
            c.call(RUN, pair)
            rec = done(c, pair["planId"], status)
            assert rec["artifactStatus"] == artifact
    text.write_text("<taffish>\nsleep 15\n")
    pair = stage(dict(FILE, outputs=[]))
    if not REAL:
        original_client, c = c, Client(work, env)
        other = stage(dict(FILE, outputs=[]))
        contender, c = c, original_client
    c.call(RUN, pair)
    original = c.seq
    time.sleep(1)
    if not REAL:
        contender.call(RUN, other, error=True)
        assert not (state / other["planId"] / "claimed").exists()
        contender.close()
    assert c.call(RUN, pair)["executionStatus"] == "running"
    c.request("ping", {})
    c.request("notifications/cancelled", dict(requestId=original, reason="test"), notify=True)
    done(c, pair["planId"], "cancelled")
    if not REAL:
        text.write_text("<taffish>\necho broken-frame\n")
        broken = stage(dict(FILE, outputs=[]))
        c.call(RUN, broken)
        rec = done(c, broken["planId"], "unknown")
        assert rec["artifactStatus"] == "unverified" and "resultDirectory" not in rec
        assert not (state / broken["planId"] / "results").exists()
        before = (root / "calls").read_bytes()
        again = subprocess.run([RUNNER, "_worker", broken["planId"]], cwd=work, env=env,
                               capture_output=True, timeout=15)
        assert again.returncode and (root / "calls").read_bytes() == before
    c.close()

    if not REAL or os.environ.get("TEST_OCI_TOOL_IMAGE"):
        env.pop("TAFFISH_MCP_ALLOW_CODE")
        image = os.environ["TEST_OCI_TOOL_IMAGE"] if REAL else "example.invalid/echo:0.1.0-r1"
        tool, args = install_tool(image)
        env.update(TAFFISH_USER_HOME=str(tool.home), TAFFISH_SYSTEM_HOME=str(tool.system),
                   TAFFISH_MCP_IMAGE=os.environ["TEST_OCI_TOOL_ID"] if REAL else "a" * 64)
        c = Client(work, env)
        preview = c.call(PLAN, args)
        assert preview.get("image") == image and preview["executionEligible"], preview
        assert preview["argv"][1:] == ["echo", "fixed", "--count", "1"]
        # All three selectors resolve to the declared ID. Planning and
        # reading each summary require neither review nor a launch.
        implicit = {key: value for key, value in args.items() if key != "entry"}
        for plan in (preview, c.call(PLAN, implicit), c.call(PLAN, dict(args, entry="#main"))):
            summary = c.call(SUMMARY, {"planId": plan["planId"]})
            assert summary["entry"] == "#main" and summary["scenario"] == "count", summary
            assert summary["argv"] == preview["argv"]
            assert summary["program_sha256"] == preview["program_sha256"]
            assert not (state / plan["planId"]).exists()
        if not REAL:
            # Losing the verified copy invalidates both an unsubmitted plan
            # and a pending request. Only the temporary engine stub is used.
            frozen = stage(args, via=REVIEW)
            current = tool.install_root("contract-demo", "0.1.0-r1") / "interfaces/current.json"
            saved = current.with_suffix(".saved")
            current.rename(saved)
            try:
                pending = {k: preview[k] for k in ("planId", "requestKey")}
                c.call(REVIEW, pending, error=True)
                c.call(START, frozen, error=True)
                assert not (state / pending["planId"]).exists()
                assert not (state / frozen["planId"] / "claimed").exists()
            finally:
                saved.rename(current)
        if REAL:
            pair = stage(args)
            c.call(RUN, pair)
            rec = done(c, pair["planId"], "completed")
            assert (Path(rec["resultDirectory"]) / ".stdout").read_bytes() == b"fixed --count 1\n"
            print("verified installed tool with code permission off", rec["artifacts"])
        c.close()
        if not REAL:
            # An allowlist cannot stand in for an undeclared image. An
            # in-policy tag change still invalidates this specific approval.
            del env["TAFFISH_MCP_IMAGE"]
            state = root / "allowlist-state"
            state.mkdir(mode=0o700)
            env["TAFFISH_MCP_STATE"] = str(state)
            env["TAFFISH_MCP_IMAGES"] = "a"*64 + "," + "b"*64
            c = Client(work, dict(env, TAFFISH_MCP_ALLOW_CODE="1"))
            assert c.call(CHECK, {})["status"] == "needs_plan"
            assert not c.call(PLAN, FILE)["executionEligible"]
            c.close()
            c = Client(work, env)
            pair = stage(args, via=REVIEW)
            for new_id, config in [("b",{}), ("a",{"Entrypoint":["other"]}), ("c",{})]:
                (root/"image.json").write_text(json.dumps([dict(Id=new_id*64, Config=config)]))
                c.call(START, pair, error=True)
                assert not (state / pair["planId"] / "claimed").exists()
            assert not (state / "active.json").exists()
            (root/"image.json").unlink()
            valid = stage(args)
            c.call(START, valid)
            assert done(c, valid["planId"], "completed")["image"] == "a"*64
            c.close()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=Path(os.environ["TAFFISH_TEST_TMP_ROOT"]).resolve()) as tmp:
        suite(Path(tmp))
    print("MCP execution checks passed", "local OCI" if REAL else "offline engine fixture")
