"""Read-only Flow understanding. No child calls, external services or real data."""
import importlib
import json
import os
import sys

sys.dont_write_bytecode = True
m = importlib.import_module("mcp-interface")
catalog = m.fixture.catalog
raw = catalog.CWL.read_bytes()
child = json.loads(raw)["taffish:app"]
pinned = f"taf-{m.APP}-v{m.VERSION}"


def content(row):
    assert not row["isError"], row
    return row["structuredContent"]


def check_preview_boundary(f):
    args = dict(target=pinned, args=["--count", "-1"])
    preview, = m.tool_calls(f, "taffish_compile_app_invocation", args)
    body = content(preview)
    assert body["ok"] and body["compiled"] and body["args"] == args["args"]
    assert body["executed"] is False and body["app_option_validity"] == "unknown"
    assert "unknown" in preview["content"][0]["text"] and "planId" not in body
    plan, = m.tool_calls(f, "taffish_plan_invocation", dict(
        kind="app", appRef=pinned, entry="#main", scenario="count",
        interfaceSha256=catalog.digest(raw), values={"sample_count": -1}))
    assert content(plan)["status"] == "invalid" and not content(plan)["executionEligible"]
    bad, = m.tool_calls(f, "taffish_validate_source", dict(
        source="ARGS\n<!(--/-i)input>\nRUN\n<taffish>\n: ::input::\n"))
    assert not content(bad)["ok"] and "input" in content(bad)["error"]["message"]
    assert "input" in bad["content"][0]["text"] and "failed" in bad["content"][0]["text"]


def check_compile_context(f):
    source = "<taffish>\n[[taf: taf-child ::$1:: ]] > ::$2::\necho CPU=::*CPUS*::\n"
    path = f.root / "positions.taf"
    path.write_text(source, encoding="utf-8")
    args = ["one", "out.txt"]
    cli = f.command([os.environ["TAFFISH_BIN"], str(path), *args], cwd=f.root)
    cpu, = [line for line in cli.stdout.splitlines() if line.startswith("echo CPU=")]
    assert int(cpu.split("=")[1]) > 0
    for kind, request in (("source", dict(source=source)), ("file", dict(path=str(path)))):
        def query_tool(verb, **extra):
            row, = m.tool_calls(f, "taffish_" + verb + "_" + kind, dict(request, **extra))
            return content(row)

        step, = query_tool("summarize")["flow"]["steps"]
        assert step["arguments"][0]["name"] == 1
        assert step["redirects"][0]["kind"] == "parameter"
        assert step["streams"] is None
        assert query_tool("validate", args=args)["ok"]
        assert not query_tool("validate", args=[])["ok"]
        assert cpu in query_tool("compile", args=args)["shell"].splitlines()
    assert not (f.root / "out.txt").exists()

    # PATH search must skip a non-executable file before trying another probe.
    first, second = f.root / "first", f.root / "second"
    first.mkdir()
    second.mkdir()
    (first / "getconf").write_text("not executable")
    for program, number in (("getconf", 37), ("nproc", 21)):
        stub = second / program
        stub.write_text(f"#!/bin/sh\necho warning >&2\necho {number}\n")
        stub.chmod(0o755)
    original = f.env
    try:
        f.env = dict(original, PATH=os.pathsep.join([str(first), str(second), original["PATH"]]))
        cli = f.command([os.environ["TAFFISH_BIN"], str(path), *args], cwd=f.root)
        assert "echo CPU=37" in cli.stdout.splitlines()
        f.env["TMPDIR"] = str(f.root / "no scratch")
        preview, = m.tool_calls(f, "taffish_compile_source", dict(source=source, args=args))
        assert "echo CPU=37" in content(preview)["shell"].splitlines()
    finally:
        f.env = original


def check_container_tags(f):
    tags = [("docker:demo", ["docker"]), ("container:demo", ["container"]),
            ("docker/podman:demo", ["docker", "podman"]), ("'docker:demo", ["docker"]),
            ("taf-app:docker:demo", ["docker"]), ("taf-app:container:demo", ["container"])]
    source = "".join(f"<{tag}>\necho ok\n" for tag, _ in tags) + "<shell>\necho end\n"
    path = f.root / "tags.taf"
    path.write_text(source, encoding="utf-8")
    for tool, request in (("taffish_summarize_source", dict(source=source)),
                          ("taffish_summarize_file", dict(path=str(path)))):
        row, = m.tool_calls(f, tool, request)
        view = content(row)
        assert view["containers"] == view["blocks"][:-1]
        assert [(b["tag"], b["backend_kinds"]) for b in view["containers"]] == tags
        assert [b["backend"] for b in view["blocks"]] == ["docker", False, False, "docker", "docker", False, False]
    row, = m.tool_calls(f, "taffish_summarize_source", dict(
        source="<docker:example/::$1::>\necho ok\n<::$2:::demo>\necho ok\n"))
    fixed, dynamic = content(row)["blocks"]
    assert fixed["backend"] == "docker" and not dynamic["backend_kinds"]


def check_steps(f):
    source = """ARGS
<!(--/-n)number>
RUN
<taffish>
# [[taf: taf-not-a-call ]]
[[taf: taf-contract-demo --compile --quiet --count "::number::" ]] | [[taf: %s --count 3 ]] > 'out file' 2>&1
[[taf: taf-not-installed ]] || [[taf: taf-contract-demo --unknown --quiet ]]
""" % pinned
    args = dict(source=source)
    rows = m.tool_calls(f, "taffish_summarize_source", args, dict(args, step=1, scenario="count"),
                        dict(args, step=2), dict(args, step=3), dict(args, step=4),
                        dict(args, step=0), dict(args, step=2, scenario="typo"))
    view = content(rows[0])
    flow = view["flow"]
    assert len(view["taf_calls"]) == 2 and len(flow["steps"]) == 4, view
    assert flow["phase"] == "compile-before-body" and "child" not in flow
    a, b, c, d = flow["steps"]
    assert a["explicit_compile"] and a["pipe_to"] == 2 and b["pipe_from"] == 1
    assert [r["effect"] for r in b["redirects"]] == ["truncate", "duplicate"]
    assert b["redirects"][0]["target"] == "out file"
    assert a["streams"] is None and a["shell"] == "partial"
    target = dict(kind="file", path="out file", effect="truncate")
    assert b["streams"] == dict(stdin=dict(kind="pipe"), stdout=target, stderr=target)
    assert c["after"] == d["before"] == "||" and d["pipe_from"] is None
    local, exact, missing, partial = [content(r)["flow"]["child"] for r in rows[1:5]]
    assert local["version_source"] == "local-alias" and local["app_ref"] == pinned, local
    assert exact["version_source"] == "explicit" and exact["help_query"] == local["help_query"]
    count, quiet = local["inputs"]
    assert count["source"] == "parameter" and count["words"][0]["name"] == "number", count
    assert quiet["listed"] and quiet["words"][0]["value"] is True
    assert not local["override_proven"] and exact["inputs"][0]["words"][0]["value"] == "3"
    assert missing["status"] == "unavailable" and partial["inputs"][1]["source"] == "unknown"
    assert rows[5]["isError"] and rows[6]["isError"]
    path = f.root / "input.taf"
    path.write_text(source)
    row, = m.tool_calls(f, "taffish_summarize_file", dict(path=str(path), step=2))
    assert content(row)["flow"]["child"] == exact
    row, = m.tool_calls(f, "taffish_summarize_source", dict(
        source="<taffish>\n[[taf: taf-first ]] | [[taf: taf-second ]] < other.txt\n"))
    flow = content(row)["flow"]
    second = flow["steps"][1]
    assert second["pipe_from"] is None and second["redirects"][0]["target"] == "other.txt"
    assert flow["steps"][0]["streams"]["stdout"] == dict(kind="pipe")
    assert second["streams"]["stdin"] == dict(kind="file", path="other.txt", effect="read")
    assert "stdin" in flow["notice"] and "Static" in row["content"][0]["text"]


def check_step_homes(f):
    path = f.root / "child home.taf"
    source = f"<taffish>\n[[taf: {pinned} --count 1 ]]\n"
    path.write_text(source)
    other = f.root / "other home"
    receipt = other / "apps" / m.APP / m.VERSION / "install.json"
    receipt.parent.mkdir(parents=True)
    receipt.write_text("{")
    for name, fields in (("taffish_summarize_source", dict(source=source)),
                         ("taffish_summarize_file", dict(path=str(path)))):
        args = dict(fields, step=1)
        roots = dict(userHome=str(f.system), systemHome=str(other))
        rows = m.tool_calls(f, name, args, dict(args, **roots), dict(args, scope="system"),
                            dict(args, scope="system", **roots), mode="classic")
        default, user, system, changed = [content(r)["flow"]["child"] for r in rows]
        assert default["app_ref"] == pinned and user.get("reason") == "not-installed", user
        assert system["reason"] == "not-installed" and changed.get("reason") == "installation", changed
        for mode in ("readonly", "execute"):
            denied, = m.tool_calls(f, name, dict(args, **roots), mode=mode)
            assert denied["isError"] and "classic" in denied["content"][0]["text"], denied


def check_streams(f):
    source = """<taffish>
[[taf: taf-first ]] 2>&1 >> log
[[taf: taf-second ]] >> log 2>&1
[[taf: taf-third ]] 2>&1 >> log | [[taf: taf-fourth ]] < other
[[taf: taf-fifth ]] > "$OUT"
[[taf: taf-sixth ]] 2>&3
"""
    row, = m.tool_calls(f, "taffish_summarize_source", dict(source=source))
    a, b, c, d, dynamic, unsupported = content(row)["flow"]["steps"]
    log = dict(kind="file", path="log", effect="append")
    assert a["streams"] == dict(stdin=dict(kind="inherited", channel="stdin"),
                                stdout=log, stderr=dict(kind="inherited", channel="stdout"))
    assert b["streams"]["stdout"] == b["streams"]["stderr"] == log
    assert c["streams"]["stdout"] == log and c["streams"]["stderr"] == dict(kind="pipe")
    assert c["pipe_to"] is None and d["pipe_from"] is None
    assert d["streams"]["stdin"] == dict(kind="file", path="other", effect="read")
    assert d["streams"]["stderr"] == dict(kind="inherited", channel="stderr")
    assert dynamic["streams"] is None and unsupported["streams"] is None
    assert not (f.root / "log").exists()

    source = r"""<taffish>
[[taf: taf-a ]] > 'log\[1\].txt'
[[taf: taf-b ]] > "log\[2\].txt"
[[taf: taf-a ]] |
  [[taf: taf-b ]]
printf a | \
  [[taf: taf-c ]]
cat <<'EOF'
[[taf: taf-d ]] > ghost
EOF
[[taf: taf-e ]]2>log
[[taf: taf-f ]]>last
"""
    summary, = m.tool_calls(f, "taffish_summarize_source", dict(source=source))
    preview, = m.tool_calls(f, "taffish_compile_source", dict(source=source))
    view = content(preview)
    flow = content(summary)["flow"]
    assert view["ok"] and view["summary"]["flow"] == flow
    steps = flow["steps"]
    assert len(steps) == 8
    for number, quote in enumerate(("'", '"'), 1):
        path = f"log[{number}].txt"
        step = steps[number - 1]
        assert f"> {quote}{path}{quote}" in view["shell"]
        assert step["redirects"][0]["target"] == path
        assert step["streams"]["stdout"] == dict(kind="file", path=path, effect="truncate")
    for step in steps[3:7]:
        assert step["shell"] == "partial" and step["streams"] is None, step
        assert not step["redirects"] and step["pipe_from"] is None
    assert steps[-1]["streams"]["stdout"]["path"] == "last"


def check_heredocs(f):
    for body in ("cat <<'EOF' |\ndata\nEOF\n[[taf: taf-a ]] > out\n",
                 "cat <<EOF\nfirst \\\nEOF\n[[taf: taf-a ]] > ghost\nEOF\n"):
        body += "[[taf: taf-b ]] > last\n"
        args = dict(source="<taffish>\n" + body)
        summary, = m.tool_calls(f, "taffish_summarize_source", args)
        preview, = m.tool_calls(f, "taffish_compile_source", args)
        view = content(preview)
        flow = content(summary)["flow"]
        assert view["ok"] and view["summary"]["flow"] == flow and not flow["issues"]
        a, b = flow["steps"]
        assert (a["id"], a["command"], b["id"], b["command"]) == (1, "taf-a", 2, "taf-b")
        assert a["shell"] == "partial" and a["streams"] is None and not a["redirects"], a
        assert all(s["pipe_from"] is None and s["pipe_to"] is None for s in (a, b))
        assert b["shell"] == "simple" and b["redirects"][0]["target"] == "last"
        assert b["streams"]["stdin"] == dict(kind="inherited", channel="stdin")
        assert b["streams"]["stdout"] == dict(kind="file", path="last", effect="truncate")
        expected = body.replace("[[taf: taf-a ]]", '"$taffish_step_1"')
        expected = expected.replace("[[taf: taf-b ]]", '"$taffish_step_2"')
        assert view["shell"].endswith(expected)


def parent_project(f, target=child):
    doc = json.loads(raw)
    app = dict(appName="parent", command="taf-parent", version="1.0.0-r1",
               repository="https://github.com/taffish/parent")
    doc["taffish:app"] = app
    doc["baseCommand"] = [app["command"]]
    form = doc["taffish:form"]
    form["entry"] = dict(origin="taffish-native", dispatch="flow")

    def slot(key, target, provided="sample_count", entry="#main"):
        return dict(key=key, marker="@"+key+":", uses=["count"], evidence=["fixture"],
                    doc="The parent supplies a count.", target=dict(target, entry=entry),
                    provided=[dict(input=provided)])
    form["slots"] = [slot("one", target), slot("two", target),
                     slot("old", dict(target, version="0.1.0-r2")),
                     slot("foreign", dict(target, repository="https://github.com/other/"+m.APP)),
                     slot("typo", target, "missing"), slot("self", app),
                     slot("badentry", target, entry="#missing")]
    f.cli("new", "parent", "--flow", "--version", "1.0.0", "--repo", app["repository"], cwd=f.root)
    folder = f.root / "parent"
    (folder / "src/main.taf").write_text(f.source_text("parent", app["version"]))
    data = catalog.encode(doc)
    (folder / "docs/interface.cwl").write_bytes(data)
    f.cli("install", "--from", str(folder))
    return dict(target="parent", entry="#main", scenario="count", interfaceSha256=catalog.digest(data))


def check_slots(f, args):
    keys = ("one", "two", "old", "foreign", "typo", "self", "badentry")
    rows = m.query(f, *(dict(args, slot=k) for k in keys))
    view = content(rows[0])
    one, two, old, foreign, typo, cycle, bad_entry = [content(row)["slotResolution"] for row in rows]
    assert one["helpResolved"] and one["helpQuery"] == two["helpQuery"] and two["slot"] == "two"
    assert one["provided"] == [{"input": "sample_count"}] and len(one["trail"]) == 1
    assert not one["overrideProven"] and not one["forwarded"]
    assert not old["helpResolved"] and "helpQuery" not in old
    assert foreign["reason"] == "target-mismatch" and typo["reason"] == "provided-mismatch"
    assert bad_entry["reason"] == "target-mismatch" and "helpQuery" not in bad_entry
    assert cycle["cycle"] and not cycle["helpResolved"]
    child_page, misplaced, repeated, bad, no_hash = m.query(
        f, one["helpQuery"], dict(one["helpQuery"], trail=one["trail"]),
        dict(args, slot="one", trail=one["trail"]), dict(args, slot="absent"),
        dict(target="parent", entry="#main", scenario="count", slot="one"))
    assert content(child_page)["appRef"] == pinned
    assert misplaced["isError"] and "slot" in misplaced["content"][0]["text"]
    assert content(repeated)["slotResolution"]["cycle"] and bad["isError"] and no_hash["isError"]
    plan = dict(kind="app", appRef=view["appRef"], interfaceSha256=args["interfaceSha256"],
                entry="#main", scenario="count", values={"sample_count": 3})
    plain, transfer, unknown = m.tool_calls(f, "taffish_plan_invocation", plan,
                                            dict(plan, context={"slot": "one"}),
                                            dict(plan, context={"slot": "missing"}))
    assert content(plain)["binding"]["assessment"]["callScope"] == "parent-only"
    report = content(transfer)
    assert not report["assessment"]["fullCall"] and not report["assessment"]["predict"]
    assert report["argv"] == [] and not report["executionEligible"] and "planId" not in report
    assert unknown["isError"]


def check_slot_version(f, parent, version, data, *, both=False):
    artifact = "taf-" + m.APP + "-v" + version
    # A leading lowercase v in a selector is a tag prefix. A bare v-prefixed
    # ID therefore asks for the numeric version, even when both are installed.
    targets = [dict(target=artifact), dict(target=m.APP, version="v" + version),
               dict(target=m.APP, version=version)]
    located = m.tool_calls(f, "taffish_locate_app", *targets)
    *pages, lookup = m.query(f, *(dict(t, entry="#main") for t in targets), dict(parent, slot="one"))
    expected = [version, version, version]
    if version.startswith("v"):
        expected[-1] = m.VERSION if both else None
    for location, page, wanted in zip(located, pages, expected):
        if wanted is None:
            assert location["isError"] and page["structuredContent"]["reason"] == "not-installed"
            continue
        name = "taf-" + m.APP + "-v" + wanted
        assert content(location)["version_id"] == content(page)["app"]["version"] == wanted
        assert content(location)["artifact_name"] == content(page)["appRef"] == name
    slot = content(lookup)["slotResolution"]
    assert slot["target"]["version"] == version and slot["helpResolved"], slot
    assert slot["helpQuery"]["target"] == artifact, slot
    followed, = m.query(f, slot["helpQuery"])
    for row in (*pages[:2], followed):
        page = content(row)
        assert page["appRef"] == artifact and page["interfaceSha256"] == catalog.digest(data), page


def check_slot_changes():
    f = m.fixture.Installation("mcp-slot-changes", bundled=raw)
    f.cli("install", m.APP, m.VERSION)
    parent = parent_project(f)
    request = dict(parent, slot="one")

    def resolve(args):
        row, = m.query(f, args)
        view = content(row)
        slot = view["slotResolution"]
        assert view["appRef"] == "taf-parent-v1.0.0-r1" and slot["helpResolved"], view
        assert not slot["forwarded"] and not slot["overrideProven"] and len(slot["trail"]) == 1
        query = slot["helpQuery"]
        assert query["target"] == pinned and query["provenanceSha256"] == slot["provenanceSha256"]
        child_page, = m.query(f, query)
        child_view = content(child_page)
        assert child_view["appRef"] == pinned and child_view["app"]["version"] == m.VERSION
        assert query["interfaceSha256"] == child_view["interfaceSha256"]
        for field in ("review", "reviewSha256", "source", "revision", "provenanceSha256"):
            assert child_view[field] == slot[field], (field, slot)
        return view, query

    first, bundled = resolve(request)
    request["provenanceSha256"] = first["provenanceSha256"]
    assert first["slotResolution"]["review"] == "not-attested"
    last_query = bundled
    for revision, reason in ((1, "provenance-changed"), (2, "interface-changed")):
        f.sync(revision)
        f.cli("upgrade", "--interfaces", m.APP, m.VERSION, "--yes")
        updated, child_query = resolve(request)
        assert updated["provenanceSha256"] == first["provenanceSha256"]
        assert updated["slotResolution"]["review"] == "verified"
        assert child_query["interfaceSha256"] == catalog.digest(f.raw)
        old, = m.query(f, last_query)
        assert old["isError"] and old["structuredContent"]["reason"] == reason, old
        last_query = child_query

    # Replacing the private parent invalidates its old request independently
    # of the still-valid child. A new lookup preserves the child's identity.
    project = f.root / "parent"
    path = project / "docs/interface.cwl"
    doc = json.loads(path.read_bytes())
    doc["taffish:revision"] = 2
    path.write_bytes(catalog.encode(doc))
    f.cli("install", "--from", str(project), "--force")
    stale, = m.query(f, request)
    assert stale["isError"] and stale["structuredContent"]["reason"] == "interface-changed", stale
    current, resolved = resolve(dict(parent, slot="one", interfaceSha256=catalog.digest(path.read_bytes())))
    assert current["revision"] == 2 and current["provenanceSha256"] != first["provenanceSha256"]
    assert resolved == last_query


def check_unsupported_child():
    doc = json.loads(raw)
    doc["taffish:profile"] = "help-future"
    f = m.fixture.Installation("mcp-unknown-child", bundled=catalog.encode(doc))
    f.install(m.APP, m.VERSION)
    parent = parent_project(f)
    lookup, direct = m.query(f, dict(parent, slot="one"), {"target": pinned})
    result = content(lookup)["slotResolution"]
    assert result["target"]["command"] == child["command"]
    assert not result["helpResolved"] and "helpQuery" not in result
    assert not result["forwarded"] and not result["overrideProven"]
    assert direct["isError"] and direct["structuredContent"]["issue"] == "unsupported", direct


def check_prefixed_slots():
    # Separate homes keep the two letter cases distinct on case-insensitive filesystems.
    for case, prefix in (("lower", "v"), ("upper", "V")):
        f = m.fixture.Installation("mcp-flow-" + case, bundled=raw)
        version = prefix + m.VERSION
        doc = json.loads(raw)
        doc["taffish:app"]["version"] = version
        data = catalog.encode(doc)
        folder = f.root / "prefixed"
        folder.mkdir()
        f.cli("new", m.APP, "--tool", "--version", version.split("-r")[0],
              "--repo", child["repository"], cwd=folder)
        project = folder / m.APP
        (project / "docs/interface.cwl").write_bytes(data)
        f.cli("install", "--from", str(project))
        parent = parent_project(f, doc["taffish:app"])
        f.index_path.unlink()
        check_slot_version(f, parent, version, data)
        if prefix == "v":
            f.cli("install", "--from", str(f.repo))
            check_slot_version(f, parent, version, data, both=True)


if __name__ == "__main__":
    installation = m.fixture.Installation("mcp-flow", bundled=raw)
    installation.install(m.APP, m.VERSION)
    original = installation.env
    installation.env = dict(original, TMPDIR=str(installation.root / "no scratch"))
    check_preview_boundary(installation)
    installation.env = original
    parent = parent_project(installation)
    installation.index_path.unlink()
    check_compile_context(installation)
    check_container_tags(installation)
    check_steps(installation)
    check_step_homes(installation)
    check_streams(installation)
    check_heredocs(installation)
    installation.env["TMPDIR"] = str(installation.root / "no scratch")
    check_slots(installation, parent)
    check_slot_version(installation, parent, m.VERSION, raw)
    check_slot_changes()
    check_unsupported_child()
    check_prefixed_slots()
    print("Flow: source, dataflow, installed child, slot identity and parent-only plans passed")
