#!/usr/bin/env python3
"""Exercise the real update command and MCP in an isolated, offline catalog."""

import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import zipfile


GITHUB = "https://raw.githubusercontent.com/taffish/"
GITEE = "https://gitee.com/taffish-org/"
GH_INDEX = GITHUB + "taffish-index/main/index/index.json"
GE_INDEX = GITEE + "taffish-index/raw/main/index/index.json"
GH_RAW = GITHUB + "interface-catalog/"
GE_RAW = GITEE + "interface-catalog/raw/"
ZIP = "interface.zip"
LEGACY_ZIP = "interface-catalog.zip"
ANCHORS = "app-source-anchors.json"
CWL = Path(__file__).resolve().parents[1] / "taf-project/interface-v1.cwl"


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def encode(data):
    return (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode()


def make_template(doc):
    doc["taffish:status"] = "template"
    doc["taffish:entryCoverage"] = "unknown"
    doc["inputs"] = []
    for key in ("taffish:form", "taffish:evidence", "taffish:coverage"):
        del doc[key]


def metadata(data, path=None):
    result = {"bytes": len(data), "sha256": digest(data)}
    if path is not None:
        result["path"] = path
    return result


def make_archive(cwl, review, mutation):
    """A v2 archive holds exactly two root files, in this order."""
    members = {"interface.cwl": cwl, "review.json": review}
    if mutation == "missing":
        del members["review.json"]
    if mutation == "extra":
        members["extra.json"] = b"{}"
    if mutation in ("traversal", "member", "duplicate-name"):
        substitute = {"traversal": "../review.json", "member": "other.json",
                      "duplicate-name": "duplicate.cwl"}[mutation]
        members[substitute] = members.pop("review.json")
    if mutation == "cwl":
        members["interface.cwl"] = cwl[:-1] + b" "
    if mutation == "order":
        members = dict(reversed(list(members.items())))
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as archive:
        if mutation == "comment":
            archive.comment = b"unexpected"
        for name, data in members.items():
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = (0o120777 if mutation == "symlink" else 0o100644) << 16
            compression = zipfile.ZIP_STORED if mutation == "stored" else zipfile.ZIP_DEFLATED
            archive.writestr(info, data, compress_type=compression)
    raw = out.getvalue()
    if mutation == "duplicate-name":
        raw = raw.replace(b"duplicate.cwl", b"interface.cwl")
    if mutation in ("encrypted", "crc"):
        raw = bytearray(raw)
        offset = 6 if mutation == "encrypted" else 14
        raw[offset] ^= 1
        raw[archive.start_dir + offset + 2] ^= 1
    return bytes(raw)


def release(number, mutation=None, *, source_commit="1" * 40, document=None):
    """Build a single real v2 binding. The catalog commit and CWL revision are independent."""
    doc = json.loads(CWL.read_bytes() if document is None else encode(document))
    app = doc["taffish:app"]
    version, release_number = app["version"].rsplit("-r", 1)
    identity = dict(app=app["appName"], repository=app["repository"], command=app["command"],
                    version_id=app["version"], source={"commit": source_commit},
                    description_revision=doc["taffish:revision"])
    revision = identity["description_revision"]
    directory = f"entries/bio/tools/{identity['app']}/{app['version']}/rev-{revision}/"
    if mutation == "template":
        make_template(doc)
    if mutation == "revision":
        doc["label"] = "Different content with the same revision"
    if mutation == "cwl-version":
        doc["taffish:app"] = dict(app, version="0.1.0-r2")
    if mutation == "cwl-profile":
        doc["taffish:profile"] = "help-v2"
    cwl = encode(doc)
    if mutation == "oversize":
        cwl = cwl.ljust(32 * 1024 * 1024 + 1)
    review = dict(identity, interface={"sha256": digest(cwl)},
                  verification="Checked the command fixture.",
                  limitations="No scientific use.", attribution="Synthetic test data.")
    if mutation == "review-revision":
        review["description_revision"] += 1
    if mutation == "review-content":
        review["verification"] = "A different review for the same bytes."
    if mutation == "review-digest":
        review["interface"]["sha256"] = "0" * 64
    if mutation in ("verification", "limitations", "attribution"):
        review[mutation] = " "
    if mutation == "review-source":
        review["source"] = {"commit": "2" * 40}
    review_raw = encode(review)
    archive = make_archive(cwl, review_raw, mutation)
    entry = dict(identity, interface=metadata(cwl, directory + "interface.cwl"),
                 review=metadata(review_raw, directory + "review.json"),
                 archive=metadata(archive, directory + ZIP))
    binding = dict(entry["archive"], source="catalog", revision=revision,
                   members={"interface.cwl": metadata(cwl), "review.json": metadata(review_raw)})
    if mutation == "whole":
        binding["sha256"] = entry["archive"]["sha256"] = "0" * 64
    if mutation == "source":
        entry["source"] = {"commit": "2" * 40}
    record = dict(name=identity["app"], version_id=app["version"], version=version,
                  release=int(release_number), command={"name": app["command"]},
                  repository_url=app["repository"], source={"commit": source_commit},
                  kind="tool", interface=binding, tag="v" + app["version"],
                  paths={"main": "src/main.taf", "help": "docs/help.md"})
    if mutation == "index":
        record["source"]["commit"] = "3" * 40
    package = dict(name=record["name"], latest=record["version_id"], command=record["command"],
                   repository_url=record["repository_url"], versions={record["version_id"]: record})
    catalog = dict(schema_version=2, profile="help-v1", entries=[entry])
    if mutation == "duplicate-entry":
        catalog["entries"].append(entry)
    if mutation == "profile":
        catalog["profile"] = "help-v2"
    if mutation == "schema":
        catalog["schema_version"] = 1
    if mutation == "directory":
        entry["review"]["path"] = "entries/review.json"
    raw = encode(catalog)
    if mutation == "duplicate":
        raw = b'{"schem\\u0061_version":2,' + raw[1:]
    commit = f"{number:040x}"
    source = dict(repository="https://github.com/taffish/interface-catalog",
                  schema_version=2, profile="help-v1", ref="refs/heads/main",
                  commit=commit, committed_at="2026-12-21T11:32:59Z", version=None,
                  manifest=metadata(raw, "catalog.json"))
    index = dict(schema_version="taffish.index/v1", packages={record["name"]: package},
                 commands={}, interface_source=source)
    return index, {commit + "/catalog.json": raw, commit + "/" + binding["path"]: archive}


def legacy_release(number=1, *, source_commit="1" * 40, document=None):
    """A previously valid v1 whole-library release, for migration and isolation tests."""
    doc = json.loads(CWL.read_bytes()) if document is None else document
    index, files = release(number, source_commit=source_commit, document=doc)
    source = index.pop("interface_source")
    record = version_record(index)
    record.pop("interface")
    row = json.loads(files[source["commit"] + "/catalog.json"])["entries"][0]
    identity = {key: row[key] for key in ("app", "version_id", "command", "source", "repository")}
    anchors = encode([dict(identity, hub_path="bio/tools/" + row["app"])])
    identity.update(profile=doc["taffish:profile"], description_revision=row["description_revision"])
    cwl = encode(doc)
    approval = encode(dict(identity=identity, interface_bytes=len(cwl), interface_sha256=digest(cwl),
                           status="approved", redistribution="cleared", authoring_standard="1.0",
                           approval=dict(reviewer="Tester", date="2026-12-10", evidence="fixture")))
    entry = dict(identity, interface=row["interface"],
                 review=dict(path=row["review"]["path"], sha256=digest(approval)))
    catalog = encode(dict(schema_version=1, entries=[entry]))
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as archive:
        for name, data in (("catalog.json", catalog), (row["interface"]["path"], cwl),
                           (row["review"]["path"], approval)):
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED)
    raw = out.getvalue()
    generation = f"2026-12-10.{number}"
    base = f"{source['commit']}/releases/{generation}/"
    manifest = dict(generation=generation, apps=1, app_versions=1,
                    archive=dict(metadata(raw), filename=LEGACY_ZIP, members=3),
                    app_source_anchors=dict(filename=ANCHORS, sha256=digest(anchors)),
                    catalog_sha256=digest(catalog))
    index["interface_catalog"] = {"manifest_url": GH_RAW + base + "snapshot.json"}
    return index, {base + "snapshot.json": encode(manifest), base + LEGACY_ZIP: raw,
                   base + ANCHORS: anchors}


def version_record(index):
    package, = index["packages"].values()
    return package["versions"][package["latest"]]


def unbind(index):
    """Model an older Index with no per-version interface declaration."""
    del index["interface_source"]
    del version_record(index)["interface"]


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def offline(folder, index, assets):
    for key, data in assets.items():
        write(folder / "interface-catalog" / key, data)
    source = folder / "index.json"
    write(source, encode(index))
    return str(source)


def routes(site, index, assets):
    prefix = GH_RAW if site == GH_INDEX else GE_RAW
    return {site: encode(index), **{prefix + key: data for key, data in assets.items()}}


def mock_curl(args):
    # No requests escape the test even if the program chooses a wrong URL.
    root = Path(os.environ["CATALOG_TEST"])
    url = args[-1]
    with (root / "requests").open("a") as log:
        log.write(url + "\n")
    if url == os.environ.get("PAUSE_URL"):
        (root / "waiting").touch()
        limit = time.monotonic() + 60
        while not (root / "release").exists():
            if time.monotonic() > limit:
                sys.exit(99)
            time.sleep(0.03)
    error = os.environ.get("CATALOG_ERROR")
    if error and url.endswith("/interface.zip"):
        print("429 " if error == "limit" else "000 ", end="")
        sys.exit(22 if error == "limit" else 7)
    data = root / "responses" / digest(url.encode())
    if not data.exists():
        print("404 ", end="")
        sys.exit(22)
    redirect = os.environ.get("REDIRECT_TO") if url == os.environ.get("REDIRECT_FROM") else None
    if "--output" in args:
        dest = Path(args[args.index("--output") + 1])
        if not redirect and "--max-filesize" in args and data.stat().st_size > int(args[args.index("--max-filesize") + 1]):
            print("200 ", end="")
            sys.exit(63)
        dest.write_bytes(b"" if redirect else data.read_bytes())
        status = "203" if url == os.environ.get("HTTP_203_URL") else "200"
        print("302 " + redirect if redirect else status + " ", end="")
    else:
        sys.stdout.buffer.write(data.read_bytes())


def prepare(case):
    global ROOT, USER, SYSTEM, ENV
    ROOT = Path(os.environ["TAFFISH_TEST_TMP_ROOT"]) / ("catalog-" + case)
    USER, SYSTEM = ROOT / "user home", ROOT / "system home"
    ROOT.mkdir()
    ENV = dict(os.environ, TAFFISH_USER_HOME=str(USER), TAFFISH_SYSTEM_HOME=str(SYSTEM),
               CATALOG_TEST=str(ROOT), TAFFISH_CONFIG="", TAFFISH_LANGUAGE="en",
               PATH=str(ROOT / "bin") + os.pathsep + os.environ["PATH"])
    ENV.pop("TAFFISH_INDEX_URL", None)
    ENV["LANG"] = ENV["LC_ALL"] = ENV.get("TAFFISH_TEST_UTF8_LOCALE", "C")
    curl = ROOT / "bin/curl"
    write(curl, (f"#!{sys.executable}\nimport runpy, sys\n"
                 f"runpy.run_path({str(Path(__file__).resolve())!r})['mock_curl'](sys.argv[1:])\n").encode())
    curl.chmod(0o755)
    (ROOT / "requests").touch()


def serve(files):
    for url, raw in files.items():
        write(ROOT / "responses" / digest(url.encode()), raw)


def unavailable(url):
    (ROOT / "responses" / digest(url.encode())).unlink()


def requests():
    path = ROOT / "requests"
    urls = path.read_text().splitlines()
    path.write_bytes(b"")
    return urls


def call(*args, code=0, **env):
    p = subprocess.run([os.environ["TAF_BIN"], *args], cwd=ROOT, env=dict(ENV, **env),
                       timeout=60, capture_output=True, encoding="utf-8")
    assert p.returncode == code and "\x1b" not in p.stdout + p.stderr, (p, p.stdout, p.stderr)
    return p


def warning(p):
    assert "[TAF-WARNING]" in p.stderr and "Could not update interface catalog" in p.stderr, p
    assert "updated TAFFISH index" in p.stdout, p


def custom_config_case():
    """Exercise the real curl with a user-configured, loopback-only index."""
    from http.server import BaseHTTPRequestHandler, HTTPServer
    from threading import Thread

    body = encode(dict(schema_version="taffish.index/v1", packages={}, commands={}))
    transformed = body + b"\n"
    responses = {
        "/original": (200, body, len(body)),
        "/transformed": (203, transformed, len(transformed)),
        "/partial": (206, body, len(body)),
        "/malformed": (203, b"{", 1),
        # Even valid JSON is incomplete if curl did not get every advertised byte.
        "/truncated": (203, body, len(body) + 1),
    }
    observed = []

    class Index(BaseHTTPRequestHandler):
        def do_GET(self):
            observed.append(self.headers.get("User-Agent"))
            if observed[-1] != "TAFFISH-local-mirror":
                self.send_error(400)
                return
            status, content, size = responses[self.path]
            self.send_response(status)
            self.send_header("Content-Length", str(size))
            self.end_headers()
            self.wfile.write(content)

        def log_message(self, *args):
            pass

    config = ROOT / "client"
    config.mkdir()
    options = dict(PATH=os.environ["PATH"], CURL_HOME=str(config),
                   no_proxy="127.0.0.1", NO_PROXY="127.0.0.1")
    with HTTPServer(("127.0.0.1", 0), Index) as server:
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        url = f"http://127.0.0.1:{server.server_port}"
        current = USER / "index/current.json"
        try:
            (config / ".curlrc").write_text('user-agent = "TAFFISH-local-mirror"\n')
            for path, expected in (("/original", body), ("/transformed", transformed)):
                call("update", "--url", url + path, **options)
                assert current.read_bytes() == expected
            for path in ("/partial", "/malformed", "/truncated"):
                call("update", "--url", url + path, code=1, **options)
                assert current.read_bytes() == transformed, path
            assert set(observed) == {"TAFFISH-local-mirror"}, observed
            (config / ".curlrc").write_text('verbose\nuser-agent = "different-client"\n')
            failed = call("update", "--url", url + "/original", code=1, **options)
            assert "different-client" not in failed.stderr
            assert current.read_bytes() == transformed
            assert observed[-1] == "different-client", observed
        finally:
            server.shutdown()
            worker.join()


def active(home, number, assets):
    """Return the manifest's identity and filesystem fingerprint, without consulting a v1 head."""
    raw = assets[f"{number:040x}/catalog.json"]
    path = home / "interface-catalog/manifests" / (digest(raw) + ".json")
    assert path.is_file() and not path.is_symlink() and path.read_bytes() == raw, path
    return path, path.stat().st_ino, path.stat().st_mtime_ns


def check_source(home, index, site, local=None, scope="user"):
    raw = index if isinstance(index, bytes) else encode(index)
    disk = home / "index"
    assert (disk / "current.json").read_bytes() == raw
    record = json.loads((disk / "catalog-source.json").read_bytes())
    trust = "official" if site in ("github", "gitee") else site
    expected = dict(schema="taffish.catalog-source/v2", scope=scope, site=site,
                    trust=trust, index_sha256=digest(raw))
    if local is not None:
        assert Path(record["local_index"]).is_absolute()
        assert Path(record.pop("local_index")).resolve() == Path(local).resolve()
    assert record == expected, (record, expected)


def manifest_url(site, index):
    return (GH_RAW if site == GH_INDEX else GE_RAW) + index["interface_source"]["commit"] + "/catalog.json"


def offline_case():
    folder = ROOT / "离线 镜像"
    index, files = release(1)
    # There is deliberately no archive on this mirror.
    src = offline(folder, index, {k: v for k, v in files.items() if k.endswith("catalog.json")})
    for path in ("apps/contract-demo/0.1.0-r1/install.json",
                 "apps/contract-demo/0.1.0-r1/source/docs/info",
                 "apps/contract-demo/0.1.0-r1/source/target/taf-contract-demo-v0.1.0-r1",
                 "apps/contract-demo/0.1.0-r1/interfaces/current.json",
                 "bin/taf-contract-demo", "logs/history.jsonl", ".repair/pending/journal.json"):
        write(USER / path, b"already installed\n")

    def protected():
        return {str(p): (p.stat().st_mtime_ns, p.read_bytes())
                for key in ("apps", "bin", "logs", ".repair")
                for p in (USER / key).rglob("*") if p.is_file()}

    before = protected()
    p = call("update", "--url", src, TAFFISH_INDEX_URL=GE_INDEX)
    assert "updated interface catalog" in p.stdout and index["interface_source"]["commit"] in p.stdout, p
    first = active(USER, 1, files)
    check_source(USER, index, "local", src)
    p = call("update", "--user", "--url", "file://" + src, "-y")
    assert "interface catalog is up to date" in p.stdout and active(USER, 1, files) == first, p
    check_source(USER, index, "local", src)
    # A different commit with unchanged manifest bytes reuses the cached content.
    index, files = release(2)
    offline(folder, index, {})
    p = call("update", TAFFISH_INDEX_URL=src)
    assert "interface catalog" in p.stdout and active(USER, 2, files) == first, p
    check_source(USER, index, "local", src)
    for broken in (encode(index)[:-4], b'{"schema_version":"taffish.index/v1","packages":[],"commands":{}}',
                   b'{"invalid":"\xff",' + encode(index)[1:],
                   b'{"schema\\u005fversion":"taffish.index/v1",' + encode(index)[1:]):
        write(Path(src), broken)
        call("update", "--url", src, code=1)
        check_source(USER, index, "local", src)
    missing = offline(ROOT / "incomplete", index, {})
    warning(call("update", "--system", "--url", missing))
    check_source(SYSTEM, index, "local", missing, "system")
    assert not list((SYSTEM / "interface-catalog/manifests").glob("*.json"))
    assert protected() == before and active(USER, 2, files) == first
    assert not requests() and not list((USER / "interface-catalog").rglob("*.zip"))


def mcp_payload(sync):
    messages = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-03-26", "capabilities": {},
            "clientInfo": {"name": "catalog-test", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {
            "name": "taffish_update_index", "arguments": {"url": GH_INDEX}}},
    ]
    if sync is not None:
        messages[-1]["params"]["arguments"]["syncInterfaceCatalog"] = sync
    return b"".join(json.dumps(msg).encode() + b"\n" for msg in messages)


def mcp_result(output):
    result = {r["id"]: r for r in map(json.loads, output.splitlines())}[2]["result"]
    content = result["structuredContent"]
    assert not result.get("isError") and content["source"] == GH_INDEX, result
    return content


def mcp_index(expected=None, *, sync=None):
    p = subprocess.run([os.environ["TAFFISH_MCP_BIN"]], cwd=ROOT, env=ENV,
                       input=mcp_payload(True if expected else sync), timeout=60, capture_output=True)
    assert p.returncode == 0 and not p.stderr, p
    content = mcp_result(p.stdout)
    assert Path(content["current_file"]).read_bytes() == Path(content["snapshot_file"]).read_bytes()
    if expected:
        assert content["interface_catalog"]["status"] == expected, content
        return content["interface_catalog"]
    assert set(content) == {"bytes", "current_file", "home", "scope",
                            "snapshot_file", "source", "timestamp"}, content
    assert not (USER / "interface-catalog").exists()
    assert requests() == [GH_INDEX]


def github_case():
    index, files = release(2)
    assets = routes(GH_INDEX, index, files)
    manifest = manifest_url(GH_INDEX, index)
    serve({GH_INDEX: assets[GH_INDEX]})
    call("update", code=1, HTTP_203_URL=GH_INDEX)
    assert requests() == [GH_INDEX] and not (USER / "index/current.json").exists()
    for option in (None, False):
        mcp_index(sync=option)
        check_source(USER, index, "github")
    # Neither a failed manifest request nor a successful HTML response invalidates the Index.
    for failure in ({}, {manifest: b"<html>not a manifest</html>"}):
        serve(failure)
        warning(call("update"))
        assert requests() == [GH_INDEX, manifest]
        check_source(USER, index, "github")
    serve(assets)
    warning(call("update", HTTP_203_URL=manifest))
    assert requests() == [GH_INDEX, manifest]
    assert not list((USER / "interface-catalog/manifests").glob("*.json"))
    for status, expected_requests in (("updated", [GH_INDEX, manifest]), ("unchanged", [GH_INDEX])):
        result = mcp_index(status)
        assert requests() == expected_requests
        assert result["generation"] == index["interface_source"]["commit"], result
        assert result["apps"] == result["versions"] == 1, result
        assert result["reused"] is (status == "unchanged"), result
        assert result["transferred_bytes"] == (len(assets[manifest]) if status == "updated" else 0), result
    first = active(USER, 2, files)
    call("info", "contract-demo", "0.1.0", "--json")
    call("install", "--dry-run", "contract-demo", "0.1.0")
    assert not requests()
    assert active(USER, 2, files) == first
    assert not list((USER / "interface-catalog").rglob("*.zip"))
    # A custom Index is useful for app lookup but grants no secondary HTTP access.
    custom = "https://example.invalid/index.json?token=fixture-private"
    serve({custom: encode(index)})
    failed = call("update", "--url", custom)
    warning(failed)
    assert "fixture-private" not in failed.stdout + failed.stderr and requests() == [custom]
    check_source(USER, index, "unsupported")
    assert active(USER, 2, files) == first


def gitee_case():
    call("config", "init", "--china", "--user", TAFFISH_USER_HOME=str(SYSTEM))
    index, files = release(3)
    assets = routes(GE_INDEX, index, files)
    manifest = manifest_url(GE_INDEX, index)
    redirected = manifest.replace("gitee.com", "raw.giteeusercontent.com") + "?signature=test"
    serve({GE_INDEX: assets[GE_INDEX]})
    warning(call("update", "-s"))
    assert requests() == [GE_INDEX, manifest]
    serve({**assets, redirected: assets[manifest]})
    for bad in (redirected.replace("raw.giteeusercontent.com", "example.invalid"),
                redirected.replace("catalog.json", "different.json"), redirected + "&other=value"):
        warning(call("update", "-s", REDIRECT_FROM=manifest, REDIRECT_TO=bad))
        assert requests() == [GE_INDEX, manifest]
    p = call("update", "-s", REDIRECT_FROM=manifest, REDIRECT_TO=redirected)
    assert requests() == [GE_INDEX, manifest, redirected]
    assert "signature=" not in p.stdout + p.stderr
    old = active(SYSTEM, 3, files)
    check_source(SYSTEM, index, "gitee", scope="system")
    assert not (USER / "interface-catalog").exists()
    # An explicit URL overrides profile and environment. Same bytes, different authorization.
    serve(routes(GH_INDEX, index, files))
    call("update", "-s", "--url", GH_INDEX, TAFFISH_INDEX_URL=GE_INDEX)
    assert requests() == [GH_INDEX]
    check_source(SYSTEM, index, "github", scope="system")
    assert active(SYSTEM, 3, files) == old
    call("update", "--url", GE_INDEX)
    assert requests() == [GE_INDEX, manifest]
    check_source(USER, index, "gitee")
    active(USER, 3, files)


def integrity_case():
    index, files = release(1)
    serve(routes(GH_INDEX, index, files))
    mcp_index("updated")
    assert requests() == [GH_INDEX, manifest_url(GH_INDEX, index)]
    original = active(USER, 1, files)
    for i, field in enumerate(("commit", "profile", "repository", "path", "mixed"), 10):
        invalid, _ = release(i)
        source = invalid["interface_source"]
        if field == "mixed":
            invalid["interface_catalog"] = legacy_release()[0]["interface_catalog"]
        elif field == "path":
            source["manifest"]["path"] = "../catalog.json"
        else:
            source[field] = {"commit": "main", "profile": "help-v2",
                             "repository": "https://other.invalid/catalog"}[field]
        serve({GH_INDEX: encode(invalid)})
        mcp_index("failed")
        assert requests() == [GH_INDEX], field
        check_source(USER, invalid, "github")
    for i, mutation in enumerate(("duplicate", "schema", "profile", "duplicate-entry", "directory",
                                  "source", "index"), 20):
        invalid, bad_files = release(i, mutation)
        serve(routes(GH_INDEX, invalid, bad_files))
        result = mcp_index("failed")
        urls = requests()
        if mutation == "index":
            # The manifest itself is a cache hit. Membership must still be verified.
            assert urls == [GH_INDEX] and result["reason"] == "manifest-binding", (result, urls)
        else:
            assert urls == [GH_INDEX, manifest_url(GH_INDEX, invalid)], (mutation, urls)
        check_source(USER, invalid, "github")
        assert active(USER, 1, files) == original
    assert not list((USER / "interface-catalog").rglob("*.zip"))


def seed_receipt(cache, index, files, validator):
    url = index["interface_catalog"]["manifest_url"]
    manifest_raw = files[url[len(GH_RAW):]]
    manifest = json.loads(manifest_raw)
    archive = next(raw for path, raw in files.items() if path.endswith(LEGACY_ZIP))
    anchors = next(raw for path, raw in files.items() if path.endswith(ANCHORS))
    directory = cache / "snapshots" / ("7" * 64)
    receipt = dict(schema="taffish.interface-cache/v1", validator=validator,
                   nested_bindings_checked=True, site="local", manifest_url=url,
                   manifest_sha256=digest(manifest_raw), generation=manifest["generation"],
                   archive_sha256=digest(archive), archive_bytes=len(archive),
                   anchors_sha256=digest(anchors), catalog_sha256=manifest["catalog_sha256"],
                   apps=1, app_versions=manifest["app_versions"], verified_at="2026-12-11T00:00:00Z")
    if validator == 7:
        del receipt["nested_bindings_checked"]
    pointer = encode(dict(snapshot_id=directory.name, receipt_sha256=digest(encode(receipt)),
                          generation=manifest["generation"], archive_sha256=digest(archive)))
    write(directory / "receipt.json", encode(receipt))
    write(directory / "snapshot.json", manifest_raw)
    write(directory / ANCHORS, anchors)
    write(cache / "objects" / (digest(archive) + ".zip"), archive)
    write(cache / "current.json", pointer)
    return pointer


def history_case():
    # A previously valid whole-library head cannot authorize another fetch.
    old_index, old_files = legacy_release()
    cache = USER / "interface-catalog"
    seed_receipt(cache, old_index, old_files, validator=6)
    saved = {p: (p.read_bytes(), p.stat().st_mtime_ns) for p in cache.rglob("*") if p.is_file()}
    serve(routes(GH_INDEX, old_index, old_files))
    mcp_index("not_advertised")
    assert requests() == [GH_INDEX]
    check_source(USER, old_index, "github")
    # Absence, explicit null and each status must survive refresh and lookup.
    plain = json.loads(encode(old_index))
    del plain["interface_catalog"]
    cwl = encode(json.loads(CWL.read_bytes()))
    bundled = dict(metadata(cwl, "docs/interface.cwl"), source="bundled", revision=1)
    for binding in ("missing", None, {"status": "unknown"}, {"status": "conflict"}, bundled):
        record = version_record(plain)
        if binding != "missing":
            record["interface"] = binding
        serve({GH_INDEX: encode(plain)})
        mcp_index("not_advertised")
        check_source(USER, plain, "github")
        result = json.loads(call("info", "contract-demo", "--json").stdout)
        assert result.get("interface", "missing") == binding, result
        assert requests() == [GH_INDEX]
    # A clean v2 manifest may coexist with old evidence. Refresh never migrates it.
    index, files = release(2)
    serve(routes(GH_INDEX, index, files))
    mcp_index("updated")
    assert requests() == [GH_INDEX, manifest_url(GH_INDEX, index)]
    active(USER, 2, files)
    for path, original in saved.items():
        assert (path.read_bytes(), path.stat().st_mtime_ns) == original, path


def head_recovery_case():
    index, assets = release(6)
    serve(routes(GH_INDEX, index, assets))
    mcp_index("updated")
    manifest = manifest_url(GH_INDEX, index)
    assert requests() == [GH_INDEX, manifest]
    path, _, _ = active(USER, 6, assets)
    path.write_bytes(b"x" * path.stat().st_size)
    unavailable(manifest)
    mcp_index("failed")
    assert requests() == [GH_INDEX, manifest]
    check_source(USER, index, "github")
    serve(routes(GH_INDEX, index, assets))
    mcp_index("updated")
    assert requests() == [GH_INDEX, manifest]
    active(USER, 6, assets)
    path.unlink()
    mcp_index("updated")
    assert requests() == [GH_INDEX, manifest]
    active(USER, 6, assets)
    # A malformed origin record can be replaced, but an unsafe location cannot.
    origin = USER / "index/catalog-source.json"
    origin.write_bytes(b"{")
    mcp_index("unchanged")
    assert requests() == [GH_INDEX]
    check_source(USER, index, "github")
    origin.unlink()
    origin.mkdir()
    changed = dict(index, title="Different index")
    serve({GH_INDEX: encode(changed)})
    call("update", code=1)
    assert requests() == [GH_INDEX] and origin.is_dir()
    assert (USER / "index/current.json").read_bytes() == encode(index)


def origin_race_case():
    index, assets = release(42)
    official = routes(GH_INDEX, index, assets)
    local = offline(ROOT / "offline", index, assets)
    disk = USER / "index/current.json"
    origin = USER / "index/catalog-source.json"
    waiting, resume = ROOT / "waiting", ROOT / "release"
    newer = release(43)

    def slow_update(other_source, expected_code):
        waiting.unlink(missing_ok=True)
        resume.unlink(missing_ok=True)
        serve(routes(GH_INDEX, *newer))
        proc = subprocess.Popen([os.environ["TAF_BIN"], "update", "--url", GH_INDEX],
                                cwd=ROOT, env=dict(ENV, PAUSE_URL=GH_INDEX),
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            limit = time.monotonic() + 40
            while not waiting.exists():
                assert proc.poll() is None and time.monotonic() < limit, "Index request did not pause"
                time.sleep(0.03)
            if other_source == GH_INDEX:
                serve(official)
            call("update", "--url", other_source)
            assert disk.read_bytes() == encode(index)
            serve(routes(GH_INDEX, *newer))
        finally:
            resume.touch()
            output, errors = proc.communicate(timeout=60)
        assert proc.returncode == expected_code, (output, errors)
        if expected_code:
            assert "Another update changed this index" in errors, errors

    serve(official)
    call("update", "--url", GH_INDEX)
    slow_update(local, 1)
    assert json.loads(origin.read_bytes())["trust"] == "local"
    assert disk.read_bytes() == encode(index)
    active(USER, 42, assets)
    serve(official)
    call("update", "--url", GH_INDEX)
    slow_update(GH_INDEX, 0)
    assert disk.read_bytes() == encode(newer[0]) and json.loads(origin.read_bytes())["trust"] == "official"
    active(USER, 43, newer[1])


def race_case():
    # A stalled manifest request cannot hold the Index lock or publish after a refresh.
    index, assets = release(2)
    serve(routes(GH_INDEX, index, assets))
    pause = manifest_url(GH_INDEX, index)
    proc = subprocess.Popen([os.environ["TAFFISH_MCP_BIN"]], cwd=ROOT, env=dict(ENV, PAUSE_URL=pause),
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        proc.stdin.write(mcp_payload(True))
        proc.stdin.flush()
        limit = time.monotonic() + 40
        while not (ROOT / "waiting").exists():
            assert proc.poll() is None and time.monotonic() < limit, "first update did not reach catalog.json"
            time.sleep(0.03)
        check_source(USER, index, "github")
        doc = json.loads(CWL.read_bytes())
        doc["taffish:revision"] += 1
        latest, files = release(3, document=doc)
        serve(routes(GH_INDEX, latest, files))
        call("update")
        new = active(USER, 3, files)
    finally:
        (ROOT / "release").touch()
        out, err = proc.communicate(timeout=60)
    assert proc.returncode == 0 and not err, (out, err)
    assert mcp_result(out)["interface_catalog"]["status"] == "superseded", out
    assert requests() == [GH_INDEX, pause, GH_INDEX, manifest_url(GH_INDEX, latest)]
    assert active(USER, 3, files) == new
    assert not (new[0].parent / (index["interface_source"]["manifest"]["sha256"] + ".json")).exists()
    check_source(USER, latest, "github")


if __name__ == "__main__":
    prepare(sys.argv[1])
    {"offline": offline_case, "github": github_case, "gitee": gitee_case, "custom-config": custom_config_case,
     "integrity": integrity_case, "race": race_case,
     "history": history_case, "origin-race": origin_race_case,
     "head-recovery": head_recovery_case}[sys.argv[1]]()
