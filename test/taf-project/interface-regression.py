"""Exercise the author checks through the development CLI, without publishing."""
import json
import os
from pathlib import Path
import subprocess
import sys


taf = Path(sys.argv[1]).resolve()
root = Path(sys.argv[2]).resolve() / "taf-project-interface-regression"
root.mkdir()
project = root / "contract-demo"
doc = project / "docs/interface.cwl"
fixture = Path(__file__).with_name("interface-v1.cwl").resolve()
ready = fixture.read_bytes()
env = dict(os.environ, TAFFISH_LANGUAGE="en", GIT_ALLOW_PROTOCOL="file")


def expect(code, marker, *args, cwd=project, language="en"):
    result = subprocess.run([taf, *args], cwd=cwd, env=dict(env, TAFFISH_LANGUAGE=language), timeout=30,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    text = result.stdout.decode("utf-8", errors="replace")
    assert result.returncode == code and marker in text, (args, result.returncode, text)
    return text


def check(document, error=None, *, publish=False):
    # Check both author entry points against exactly the same input bytes.
    data = document if isinstance(document, bytes) else json.dumps(document).encode("utf-8")
    doc.write_bytes(data)
    expect(1 if error else 0, error or "interface: ready (help-v1,", "check")
    if publish:
        expect(1 if error else 0, error or "publish-complete: planned",
               "publish", "--dry-run", "--create-repo")
    assert doc.read_bytes() == data


expect(0, "contract-demo", "new", "contract-demo", "--flow", cwd=root)
template = json.loads(doc.read_bytes())
assert template["taffish:profile"] == "help-v1"
assert template["taffish:app"]["appName"] == "contract-demo"
assert template["taffish:status"] == "template"
assert template["taffish:baseLanguage"] == "en"
assert template["taffish:entryCoverage"] == "unknown"
for coverage in ("unknown", "partial", "complete"):
    body = json.dumps({**template, "taffish:entryCoverage": coverage}).encode()
    doc.write_bytes(body)
    expect(0, "interface: template", "check")
    expect(1, "still a template", "publish", "--dry-run", "--create-repo")
    assert doc.read_bytes() == body
check({**template, "taffish:entryCoverage": "other"}, "invalid at /taffish:entryCoverage")
check({**template, "taffish:entryBasis": "\u3000"}, "invalid at /taffish:entryBasis")
doc.unlink()
expect(0, "missing", "check")
for target in (root / "missing.cwl", fixture):
    doc.symlink_to(target)
    expect(1, "regular file", "check")
    doc.unlink()
doc.mkdir()
expect(1, "regular file", "check")
doc.rmdir()
os.mkfifo(doc)
expect(1, "regular file", "check")
doc.unlink()
doc.write_bytes(ready)
doc.parent.rename(project / "actual-docs")
doc.parent.symlink_to("actual-docs")
expect(1, "regular file", "check")
doc.unlink()
expect(0, "missing", "check")
expect(1, "docs must be included as a regular file", "publish", "--dry-run")
doc.symlink_to("absent.cwl")
expect(1, "regular file", "check")
doc.unlink()
doc.parent.unlink()
doc.parent.symlink_to("missing-docs")
expect(1, "docs/help.md", "check")
doc.parent.unlink()
(project / "actual-docs").rename(doc.parent)

# Only the decoded string is significant. Neither a valid body nor a template
# may cause an unknown profile to fall through to another interpretation.
check(ready, publish=True)
escaped = ready.replace(b'"help-v1"', br'"help-\u00761"')
assert escaped != ready
check(escaped)
# Description text and each input section require content beyond whitespace.
case = json.loads(ready)
check({**case, "label": "\u00a0"}, "invalid at /label", publish=True)
check({**case, "doc": "\u2002"}, "invalid at /doc")
check({**case, "doc": "\u2002Résumé of the example.\u3000"})
check({**case, "taffish:streams": {"stdout": {"role": "data", "doc": "\u202f"}}},
      "invalid at /taffish:streams/stdout/doc")
check({**case, "taffish:verification": [{"kind": "documentation", "result": "pass",
       "scope": ["\u205f"], "evidence": ["fixture"], "date": "2026-12-16"}]},
      "invalid at /taffish:verification/0/scope/0")
case["inputs"][0]["doc"] = case["inputs"][0]["doc"].replace("A nonnegative integer in items.", "\u3000\n\u2003")
check(case, "invalid at /inputs/0/doc", publish=True)
for base in (json.loads(ready), template):
    for profile in ("help-v1-draft2", "help-v1-draft3", "help-v1-draft4", "help-v1-draft5",
                    "help-v2", " help-v1", "help-v1 ", "Help-v1", "", "xhelp-v1", "help-v10"):
        check({**base, "taffish:profile": profile}, "unsupported at /taffish:profile: only help-v1",
              publish=profile == "help-v1-draft5")
invalid = json.loads(ready)
del invalid["taffish:profile"]
check(invalid, "invalid at /taffish:profile")
for item, reason in ((invalid, "缺少必填字段 taffish:profile"),
                     ({**invalid, "taffish:profile": None}, "taffish:profile 必须是字符串"),
                     ({**invalid, "taffish:profile": "help-future"}, "只支持 help-v1 格式的参数描述")):
    doc.write_bytes(json.dumps(item).encode())
    assert "/taffish:profile" in expect(1, reason, "check", language="zh")
for value in (None, [], {}, False, 1):
    check({**invalid, "taffish:profile": value}, "invalid at /taffish:profile")
check(ready.replace(b'"help-v1"', b'"help-v1", "taffish:profile": "help-v1"'), "invalid at JSON")
check(ready.replace(b"help-v1", b"help-\xff"), "invalid at UTF-8")
check(ready.replace(b'"appName"', b'"name"'), "invalid at /taffish:app/name", publish=True)
invalid = json.loads(ready)
invalid["taffish:app"]["appName"] = "different"
check(invalid, "invalid at /taffish:app/appName")
invalid = json.loads(ready)
scene = invalid["taffish:form"]["scenarios"][0]
scene["examples"][0]["completeness"] = "partial"
check(invalid, "requires a complete example")
scene["examples"][0]["completeness"] = "complete"
scene["inputs"][1]["input"] = "unknown"
check(invalid, "/scenarios/count/inputs/1")

# Two real entries, no default. Navigation only groups their public IDs.
packed = json.loads(ready)
process = {key: packed.pop(key) for key in ("class", "id", "label", "doc", "baseCommand",
                                           "inputs", "outputs", "taffish:form", "taffish:coverage")}
packed["$graph"] = [dict(process, id="#" + name, baseCommand=["taf-contract-demo", name])
                    for name in ("first", "second")]
packed["taffish:navigation"] = [{"key": "group", "label": "Operations",
                                 "targets": ["#first", "#second"]}]
check(packed, publish=True)
packed["taffish:navigation"][0]["targets"][0] = "#main"
check(packed, "/taffish:navigation/group")

# Suggestions are typed, in-scope hints. Only explicit example values and
# effective defaults participate in checking hard conditions.
bad_example = "/scenarios/count/examples/zero"
case = json.loads(ready)
form = case["taffish:form"]
scene = form["scenarios"][0]
values = scene["examples"][0]["values"]
ref = {"input": "sample_count"}
values[0]["value"] = -1
check(case, bad_example, publish=True)
values[0]["value"] = 0
rule = dict(form["rules"][0], key="zero", doc="Use zero for this example.")
rule["assert"] = {"op": "eq", "ref": ref, "value": 0}
scene["rules"] = [rule]
scene["suggestions"] = [{"ref": ref, "value": "6", "doc": "Suggested count."}]
check(case, "suggestions/0/value", publish=True)
scene["suggestions"][0]["value"] = 0
check(case)
values[0]["value"] = 6
check(case, bad_example, publish=True)
rule["assert"] = {"op": "any", "args": [rule["assert"],
                  {"op": "eq", "ref": {"input": "quiet"}, "value": True}]}
values.append({"ref": {"input": "quiet"}, "value": True})
check(case)
form["rules"][0]["assert"] = {"op": "ne", "ref": ref, "value": 1}
values.pop(0)
check(case, bad_example)  # count defaults to 1, not the suggestion of 0
case["inputs"][0]["default"] = "1"
check(case, "inputs/0/default")

# Spelling metadata never replaces the actual boolean binding.
case = json.loads(ready)
flag = case["inputs"][1]
flag["taffish:cli"] = {"long": "--quiet", "short": "-q", "origin": "local"}
scene = case["taffish:form"]["scenarios"][0]
scene["examples"][0]["values"].append({"ref": {"input": "quiet"}, "value": True})
rule = dict(case["taffish:form"]["rules"][0], key="quiet-argument", doc="Emit the switch.")
rule["assert"] = {"op": "emitted", "ref": {"input": "quiet"}}
scene["rules"] = [rule]
flag["inputBinding"] = {}
check(case, bad_example, publish=True)
for prefix in ("--quiet", "-q"):
    flag["inputBinding"] = {"position": 2, "prefix": prefix}
    check(case)
flag["taffish:cli"]["origin"] = "unknown"
check(case, "taffish:cli/origin")


def parameter(key, name, kind, example):
    return {key: name, "type": kind, "label": name,
            "doc": f"Purpose: Test {name} binding.\nValue: See the declared type."
                   f"\nIf omitted: No fallback value.\nConditions: Used in count.\nExample: {example}"}


# Boolean arrays lack an automatic binding in help-v1. Neither emitted nor
# its negation can be proved. Supported lists distinguish empty from nonempty.
case = json.loads(ready)
ref = {"input": "features"}
field = parameter("id", "features", "boolean[]", "[false, false]")
case["inputs"].append(field)
form = case["taffish:form"]
scene = form["scenarios"][0]
scene["inputs"].append(ref)
pair = {"ref": ref, "value": [False, False]}
scene["examples"][0]["values"].append(pair)
emitted = {"op": "emitted", "ref": ref}
silent = {"op": "not", "arg": emitted}
rule = dict(form["rules"][0], key="extra-argument", doc="Check the extra argument.")
form["rules"].append(rule)
for binding in ({"position": 5}, {"prefix": "--features"}, {"itemSeparator": ","}):
    field["inputBinding"] = binding
    for assertion in (emitted, silent):
        rule["assert"] = assertion
        check(case, bad_example)
field.update(parameter("id", "features", "int[]", "[0, 1]"))
for binding in ({"prefix": "--features"}, {"itemSeparator": ","}):
    field["inputBinding"] = binding
    pair["value"] = [0, 1]
    rule["assert"] = emitted
    check(case)
    pair["value"] = []
    check(case, bad_example)
    rule["assert"] = silent
    check(case)

# Resource hints prove presence but supply no path or emitted word. Exercise
# both signed position boundaries independently of automatic binding support.
hint = {"resourceHint": "missing example.txt"}
rule["assert"] = {"op": "defined", "ref": ref}
for kind, value, binding, error in (
        ("File", hint, {"position": -2147483648}, None),
        ("File", {"resourceHint": "\u3000"}, {"position": 0}, "values/1/value"),
        ("Directory", hint, {"prefix": "--dir", "position": 2147483647}, None),
        ("File[]", [hint], {"prefix": "--files"}, None),
        ("Directory[]", [hint], {"position": 0}, None),
        ("File", {"class": "File", "path": "example.txt"}, {"position": 0}, "values/1/value"),
        ("File", {"class": "File", "location": "example.txt"}, {"position": 0}, "values/1/value"),
        ("File", hint, {"position": -2147483649}, "signed 32-bit integer"),
        ("File", hint, {"position": 2147483648}, "signed 32-bit integer")):
    field.update(parameter("id", "features", kind, "Supply a resource of this type."))
    field["inputBinding"] = binding
    pair["value"] = value
    check(case, error, publish=True)
field["inputBinding"] = {"position": 5}
rule["assert"] = emitted
check(case, bad_example, publish=True)

# Full coverage needs every record leaf bound. Partial coverage explicitly
# identifies a gap. Dots in a segment are literal and arrays use a single Ref.
for array in (False, True):
    case = json.loads(ready)
    field = parameter("name", "run.threads", "int", "3")
    field["taffish:cli"] = {"long": "--threads", "origin": "local"}
    note = parameter("name", "note", "string?", "a note")
    note["inputBinding"] = {"prefix": "--note", "position": 4}
    record = {"type": "record", "fields": [field, note]}
    schema = {"type": "array", "items": record} if array else record
    case["inputs"].append(parameter("id", "sample", ["null", schema], "A sample with three threads."))
    form = case["taffish:form"]
    scene = form["scenarios"][0]
    ref = {"input": "sample"}
    scene["inputs"].append(ref)
    if not array:
        scene["inputs"].extend([dict(ref, segments=["run.threads"]), dict(ref, segments=["note"])])
    item = {"run.threads": 3}
    scene["examples"][0]["values"].append({"ref": ref, "value": [item] if array else item})
    coverage = case["taffish:coverage"]
    coverage.update(bindings="partial", gaps=[{"key": "threads", "area": "bindings",
                                               "impact": "binding", "doc": "Missing threads binding."}])
    check(case)
    del coverage["gaps"]
    coverage["bindings"] = "complete"
    check(case, "inputs/2/run.threads", publish=True)
    field["inputBinding"] = {"prefix": "--threads", "position": 3}
    check(case)
    if not array:
        leaf = {"input": "sample", "segments": ["note"]}
        rule = dict(form["rules"][0], key="note-state")
        rule["assert"] = {"op": "all", "args": [
            {"op": "eq", "ref": leaf, "value": None},
            {"op": "not", "arg": {"op": "supplied", "ref": leaf}},
        ]}
        scene["rules"] = [rule]
        check(case)
        item["note"] = None
        check(case, bad_example)
        scene["examples"][0]["values"].pop()
        check(case, bad_example)
        leaf["path"] = leaf.pop("segments")
        check(case, "/ref/path")

# Padding is valid JSON whitespace. Crossing the limit is the only difference.
limit = 32 * 1024 * 1024
doc.write_bytes(ready.ljust(limit, b" "))
expect(0, "ready", "check")
with doc.open("ab") as stream:
    stream.write(b" ")
expect(1, str(limit), "check")
expect(1, str(limit), "publish", "--dry-run")
