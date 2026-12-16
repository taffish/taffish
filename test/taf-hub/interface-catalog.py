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
ZIP = "interface-catalog.zip"
ANCHORS = "app-source-anchors.json"
CWL = Path(__file__).resolve().parents[1] / "taf-project/interface-v1.cwl"
HELP_V1_MANIFEST = "ca3d5ffbc1e2a2ccdcfd03d680db16db937c0cfe334620d042154fccbd1cfa2b"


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


def package_entry(mutation, source_commit, document):
    """Mutate inner data before recomputing the outer digests."""
    doc = json.loads(CWL.read_bytes()) if document is None else document
    app = doc["taffish:app"]
    app_name = app["appName"]
    source = {"commit": source_commit}
    version, release = app["version"].rsplit("-r", 1)
    record = dict(name=app_name, version_id=app["version"], version=version,
                  release=int(release), command={"name": app["command"]},
                  repository_url=app["repository"], source=source, kind="tool")
    identity = dict(app=app_name, repository=app["repository"], source=source,
                    command=app["command"], version_id=app["version"])
    anchor = dict(identity, hub_path="bio/tools/" + app_name)
    if mutation == "source":
        anchor["source"] = {"commit": "2" * 40}
    if mutation == "index":
        record["source"] = {"commit": "3" * 40}
    if mutation == "template":
        doc["taffish:revision"] += 1
        make_template(doc)
    if mutation == "revision":
        doc["label"] = "Different content with the same revision"
    if mutation == "cwl-version":
        # Even a matching review of these bytes cannot change the package identity.
        doc["taffish:app"] = dict(app, version="0.1.0-r2")
    identity.update(profile=doc["taffish:profile"], description_revision=doc["taffish:revision"])
    if mutation == "cwl-profile":
        doc["taffish:profile"] = "help-v2"
    raw = encode(doc)
    if mutation == "oversize":
        # Valid trailing JSON whitespace. Metadata, review and ZIP all agree.
        raw = raw.ljust(32 * 1024 * 1024 + 1, b" ")
    folder = f"entries/{anchor['hub_path']}/{app['version']}/rev-{doc['taffish:revision']}/"
    cwl_path, review_path = folder + "interface.cwl", folder + "review.json"
    review = dict(identity=identity, interface_bytes=len(raw), interface_sha256=digest(raw),
                  status="approved", redistribution="cleared", authoring_standard="1.0",
                  approval=dict(reviewer="Tester", date="2026-12-10", evidence="fixture"))
    if mutation == "approval":
        review["redistribution"] = "pending"
    if mutation in ("pending", "withdrawn"):
        review["status"] = mutation
    if mutation == "review-profile":
        review["identity"] = dict(identity, profile="help-v2")
    if mutation == "review-standard":
        review["manifest_sha256"] = HELP_V1_MANIFEST
    if mutation == "wrong-standard":
        review["manifest_sha256"] = "0" * 64
    if mutation == "null-standard":
        review["manifest_sha256"] = None
    if mutation == "review-revision":
        review["identity"] = dict(identity, description_revision=1)
    if mutation == "review-digest":
        review["interface_sha256"] = digest(raw[:-1] + b" ")
    approval = encode(review)
    entry = dict(identity, interface=dict(path=cwl_path, bytes=len(raw), sha256=digest(raw)),
                 review=dict(path=review_path, sha256=digest(approval)))
    if mutation == "entry-profile":
        entry["profile"] = "help-v2"
    return record, anchor, entry, {cwl_path: raw, review_path: approval}


def package(mutation, *, source_commit="1" * 40, document=None):
    record, anchor, entry, documents = package_entry(mutation, source_commit, document)
    anchors, entries = [anchor], [entry]
    cwl_path, review_path = entry["interface"]["path"], entry["review"]["path"]
    if mutation in ("mixed-profile", "mixed-review", "mixed-standard"):
        other = json.loads(CWL.read_bytes())
        other["taffish:app"]["version"] = "0.1.0-r2"
        if mutation == "mixed-profile":
            other["taffish:profile"] = "help-v2"
        defect = {"mixed-review": "review-profile", "mixed-standard": "wrong-standard"}.get(mutation)
        _, row, item, extra = package_entry(defect, source_commit, other)
        anchors.append(row)
        entries.append(item)
        documents.update(extra)
    catalog = encode(dict(schema_version=1, entries=entries))
    if mutation == "duplicate":
        catalog = b'{"schem\\u0061_version":1,' + catalog[1:]
    members = {"catalog.json": catalog, **documents}
    if mutation == "member":
        members["unlisted.json"] = members.pop(review_path)
    if mutation == "extra":
        members["extra.json"] = b"{}"
    if mutation == "missing":
        del members[review_path]
    if mutation == "traversal":
        members["../outside.json"] = members.pop(review_path)
    if mutation == "duplicate-name":
        members["copylog.json"] = members.pop(review_path)
    if mutation == "cwl":
        members[cwl_path] = members[cwl_path][:-1] + b" "
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as archive:
        for name, content in members.items():
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            if mutation == "symlink" and name == review_path:
                info.external_attr = 0o120777 << 16
            archive.writestr(info, content, compress_type=zipfile.ZIP_DEFLATED)
    data = out.getvalue()
    if mutation == "duplicate-name":
        # Equal-length names preserve local and central header offsets.
        data = data.replace(b"copylog.json", b"catalog.json")
    if mutation in ("encrypted", "crc"):
        # Change the same field in both headers of the first member.
        data = bytearray(data)
        offset = 6 if mutation == "encrypted" else 14
        data[offset] ^= 1
        data[archive.start_dir + offset + 2] ^= 1
    return record, encode(anchors), catalog, bytes(data)


def release(number, mutation=None, *, legacy=False, source_commit="1" * 40, document=None):
    """The modern manifest reuses an older ZIP with separately pinned parts."""
    record, anchors, catalog, raw = package(mutation, source_commit=source_commit, document=document)
    generation = f"2026-12-10.{number}"
    commit = f"{number:040x}"
    payload = "releases/2026-12-10.1/"
    archive_commit = commit if legacy else "b" * 40
    parts_commit = "c" * 40
    assets = {}

    def asset(oid, name, data):
        path = payload + name
        assets[f"{oid}/{path}"] = data
        return dict(commit=oid, path=path)

    versions = len(json.loads(anchors))
    archive = dict(filename=ZIP, bytes=len(raw), sha256=digest(raw), members=1 + 2 * versions)
    if mutation == "whole":
        # All per-part digests still agree. The reassembled object must not.
        archive["sha256"] = "0" * 64
    source = dict(filename=ANCHORS, sha256=digest(anchors))
    zip_ref = asset(archive_commit, ZIP, raw)
    anchor_ref = asset(archive_commit, ANCHORS, anchors)
    snapshot = dict(generation=generation, apps=1, app_versions=versions, archive=archive,
                    app_source_anchors=source, catalog_sha256=digest(catalog))
    if legacy:
        assert number == 1
    else:
        snapshot["locations_version"] = 1
        archive["source"], source["source"] = zip_ref, anchor_ref
        size = (len(raw) + 2) // 3
        table = b""
        for i, suffix in enumerate(("aa", "ab", "ac")):
            name = ZIP + ".part-" + suffix
            chunk = raw[size * i:size * (i + 1)]
            asset(parts_commit, name, chunk)
            table += f"{digest(chunk)}  {name}\n".encode()
        if mutation == "order":
            table = table.replace(b"part-aa", b"part-ab")
        archive["parts"] = dict(source=asset(parts_commit, ZIP + ".parts", table),
                                sha256=digest(table), bytes=len(table), part_bytes=size, count=3)
    manifest = f"{commit}/releases/{generation}/snapshot.json"
    assets[manifest] = encode(snapshot)
    pkg = dict(name=record["name"], latest=record["version_id"], command=record["command"],
               repository_url=record["repository_url"], versions={record["version_id"]: record})
    if versions == 2:
        pkg["versions"]["0.1.0-r2"] = dict(record, release=2, version_id="0.1.0-r2")
    index = dict(schema_version="taffish.index/v1", packages={pkg["name"]: pkg}, commands={},
                 interface_catalog={"manifest_url": GH_RAW + manifest})
    return index, assets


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
    data = root / "responses" / digest(url.encode())
    if not data.exists():
        print("404 ", end="")
        sys.exit(22)
    redirect = os.environ.get("REDIRECT_TO") if url == os.environ.get("REDIRECT_FROM") else None
    if "--output" in args:
        dest = Path(args[args.index("--output") + 1])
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
    assert "[TAF-WARNING]" in p.stderr and "interface catalog" in p.stderr.lower(), p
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
    cache = home / "interface-catalog"
    pointer = cache / "current.json"
    current = json.loads(pointer.read_bytes())
    assert current["generation"] == f"2026-12-10.{number}", current
    obj = cache / "objects" / (current["archive_sha256"] + ".zip")
    assert obj.read_bytes() == next(raw for name, raw in assets.items() if name.endswith(".zip"))
    snap = cache / "snapshots" / current["snapshot_id"]
    receipt = (snap / "receipt.json").read_bytes()
    assert digest(receipt) == current["receipt_sha256"]
    record = json.loads(receipt)
    assert record["archive_sha256"] == current["archive_sha256"] == digest(obj.read_bytes())
    for name, field in (("snapshot.json", "manifest_sha256"), (ANCHORS, "anchors_sha256")):
        raw = (snap / name).read_bytes()
        assert raw == next(data for key, data in assets.items() if key.endswith("/" + name))
        assert digest(raw) == record[field]
    return pointer.read_bytes(), pointer.stat().st_mtime_ns, obj.stat().st_ino


def offline_case():
    folder = ROOT / "离线 镜像"
    index, files = release(1, legacy=True)
    src = offline(folder, index, files)
    for path in ("apps/contract-demo/0.1.0-r1/install.json",
                 "apps/contract-demo/0.1.0-r1/source/docs/info",
                 "apps/contract-demo/0.1.0-r1/source/target/taf-contract-demo-v0.1.0-r1",
                 "bin/taf-contract-demo", "logs/history.jsonl", ".repair/pending/journal.json"):
        write(USER / path, b"already installed\n")

    def protected():
        return {str(p): (p.stat().st_mtime_ns, p.read_bytes())
                for key in ("apps", "bin", "logs", ".repair")
                for p in (USER / key).rglob("*") if p.is_file()}

    before = protected()
    p = call("update", "--url", src, TAFFISH_INDEX_URL=GE_INDEX)
    assert "interface catalog" in p.stdout.lower() and "2026-12-10.1" in p.stdout, p
    first = active(USER, 1, files)
    index, files = release(2)
    # Even though this manifest pins a different Git commit, its ZIP is unchanged.
    offline(folder, index, {k: v for k, v in files.items() if k.endswith(".json")})
    call("update", "--user", "--url", "file://" + src, "-y")
    second = active(USER, 2, files)
    assert first[2] == second[2], "same ZIP was replaced"
    p = call("update", TAFFISH_INDEX_URL=src)
    assert "up to date" in p.stdout.lower(), p
    assert active(USER, 2, files) == second
    # Same ZIP, but a different Index now claims a different source commit.
    changed, _ = release(2, "index")
    write(Path(src), encode(changed))
    warning(call("update", "--url", src))
    assert active(USER, 2, files) == second
    del index["interface_catalog"]
    write(Path(src), encode(index))
    p = call("update", "--url", src)
    assert "interface catalog" not in (p.stdout + p.stderr).lower(), p
    assert active(USER, 2, files) == second
    for broken in (encode(index)[:-4], b'{"schema_version":"taffish.index/v1","packages":[],"commands":{}}',
                   b'{"invalid":"\xff",' + encode(index)[1:],
                   b'{"schema\\u005fversion":"taffish.index/v1",' + encode(index)[1:]):
        write(Path(src), broken)
        call("update", "--url", src, code=1)
        assert json.loads((USER / "index/current.json").read_bytes()) == index
    missing = offline(ROOT / "incomplete", release(3)[0], {})
    warning(call("update", "--system", "--url", missing))
    assert not (SYSTEM / "interface-catalog/current.json").exists()
    assert protected() == before and active(USER, 2, files) == second
    assert not requests()
    # A new description revision preserves the outer App identity.
    frozen = json.loads(CWL.read_bytes())
    frozen["taffish:revision"] = 2
    index, files = release(4, document=frozen)
    src = offline(folder, index, files)
    call("update", "--url", src)
    active(USER, 4, files)
    assert protected() == before and not requests()


def mcp_index(expected=None):
    messages = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-03-26", "capabilities": {},
            "clientInfo": {"name": "catalog-test", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {
            "name": "taffish_update_index", "arguments": {"url": GH_INDEX}}},
    ]
    if expected:
        messages[-1]["params"]["arguments"]["syncInterfaceCatalog"] = True
    p = subprocess.run([os.environ["TAFFISH_MCP_BIN"]], cwd=ROOT, env=ENV,
                       input=b"".join(json.dumps(msg).encode() + b"\n" for msg in messages),
                       timeout=60, capture_output=True)
    assert p.returncode == 0 and not p.stderr, p
    result = {r["id"]: r for r in map(json.loads, p.stdout.splitlines())}[2]["result"]
    content = result["structuredContent"]
    assert not result.get("isError") and content["source"] == GH_INDEX, result
    if expected:
        assert content["interface_catalog"]["status"] == expected, content
        return content["interface_catalog"]
    assert set(content) == {"bytes", "current_file", "home", "scope",
                            "snapshot_file", "source", "timestamp"}, content
    assert Path(content["current_file"]).read_bytes() == Path(content["snapshot_file"]).read_bytes()
    assert not (USER / "interface-catalog").exists()
    assert requests() == [GH_INDEX]


def github_case():
    index, files = release(2)
    assets = routes(GH_INDEX, index, files)
    manifest = index["interface_catalog"]["manifest_url"]
    archive = next(u for u in assets if u.endswith(ZIP))
    serve({GH_INDEX: assets[GH_INDEX]})
    call("update", code=1, HTTP_203_URL=GH_INDEX)
    assert requests() == [GH_INDEX] and not (USER / "index/current.json").exists()
    mcp_index()
    # Missing manifest, then a successful HTTP response containing an HTML error.
    for failure in ({}, {manifest: b"<html>not a manifest</html>"}):
        serve(failure)
        warning(call("update"))
        assert requests() == [GH_INDEX, manifest]
    serve({**assets, archive: assets[archive][:-1]})
    warning(call("update"))
    urls = requests()
    assert urls.count(archive) == 1 and not any(".part" in u for u in urls), urls
    assert not (USER / "interface-catalog/current.json").exists()
    serve(assets)
    warning(call("update", HTTP_203_URL=manifest))
    assert requests() == [GH_INDEX, manifest] and not (USER / "interface-catalog/current.json").exists()
    p = call("update")
    assert "interface catalog" in p.stdout.lower() and "2026-12-10.2" in p.stdout, p
    urls = requests()
    assert urls[:2] == [GH_INDEX, index["interface_catalog"]["manifest_url"]], urls
    assert sorted(urls[2:]) == sorted(GH_RAW + k for k in files if k.endswith((ZIP, ANCHORS))), urls
    first = active(USER, 2, files)
    call("update")
    assert requests() == [GH_INDEX]
    assert active(USER, 2, files) == first
    index, files = release(3)
    serve({GH_INDEX: encode(index)})
    assert mcp_index("failed")["active_generation"] == "2026-12-10.2"
    assert requests() == [GH_INDEX, index["interface_catalog"]["manifest_url"]]
    assert active(USER, 2, release(2)[1]) == first
    serve(routes(GH_INDEX, index, files))
    assert mcp_index("updated")["generation"] == "2026-12-10.3"
    urls = requests()
    assert urls[:2] == [GH_INDEX, index["interface_catalog"]["manifest_url"]], urls
    assert not any(".zip" in u for u in urls), urls
    assert active(USER, 3, files)[2] == first[2]
    assert mcp_index("unchanged")["generation"] == "2026-12-10.3"
    assert requests() == [GH_INDEX]
    # Untrusted Index URLs must never authorize contacting another server.
    custom = "https://example.invalid/index.json"
    serve({custom: encode(index)})
    warning(call("update", "--url", custom))
    assert requests() == [custom]
    index["interface_catalog"]["manifest_url"] = GH_RAW.replace(".com/", ".com.evil/") + "x"
    serve({GH_INDEX: encode(index)})
    warning(call("update"))
    assert requests() == [GH_INDEX]
    assert active(USER, 3, files)[2] == first[2]
    # Do not authorize a cache hit by filename or length alone.
    obj, = (USER / "interface-catalog/objects").glob("*.zip")
    obj.write_bytes(b"x" * obj.stat().st_size)
    serve(routes(GH_INDEX, *release(3)))
    unavailable(archive)
    failed = call("update")
    warning(failed)
    assert "No verified local catalog is available" in failed.stderr, failed
    assert "retained" not in failed.stderr and requests().count(archive) == 1
    serve({archive: assets[archive]})
    call("update")
    assert requests().count(archive) == 1
    active(USER, 3, files)


def gitee_case():
    # Generate a real China config in the test system home without requiring root.
    call("config", "init", "--china", "--user", TAFFISH_USER_HOME=str(SYSTEM))
    # A correctly hashed but out-of-order part table must fail before any part.
    serve(routes(GE_INDEX, *release(1, "order")))
    warning(call("update", "-s"))
    urls = requests()
    assert any(u.endswith(".parts") for u in urls) and not any(".part-" in u for u in urls), urls
    serve(routes(GE_INDEX, *release(1, "whole")))
    warning(call("update", "-s"))
    urls = requests()
    assert len([u for u in urls if ".part-" in u]) == 3 and not any(u.endswith(ZIP) for u in urls), urls
    assert not (SYSTEM / "interface-catalog/current.json").exists()
    index, files = release(2)
    assets = routes(GE_INDEX, index, files)
    manifest = index["interface_catalog"]["manifest_url"].replace(GH_RAW, GE_RAW)
    redirected = manifest.replace("gitee.com", "raw.giteeusercontent.com") + "?signature=test"
    assets[redirected] = assets[manifest]
    serve(assets)
    warning(call("update", "-s", REDIRECT_FROM=manifest,
                 REDIRECT_TO=redirected.replace("raw.giteeusercontent.com", "example.invalid")))
    assert requests() == [GE_INDEX, manifest]
    parts = sorted(k for k in assets if ".part-" in k)
    unavailable(parts[1])
    warning(call("update", "-s"))
    urls = requests()
    assert [u for u in urls if ".part-" in u] == parts[:2] and not any(u.endswith(ZIP) for u in urls), urls
    serve({parts[1]: b"x" * len(assets[parts[1]])})
    warning(call("update", "-s"))
    urls = requests()
    assert parts[1] in urls and parts[2] not in urls and all(u.startswith(GITEE) for u in urls), urls
    assert not (SYSTEM / "interface-catalog/current.json").exists()
    serve(assets)
    call("update", "-s", REDIRECT_FROM=manifest, REDIRECT_TO=redirected)
    urls = requests()
    assert urls[:3] == [GE_INDEX, manifest, redirected], urls
    assert [u for u in urls if ".part-" in u] == parts, urls
    assert sorted(urls) == sorted(u for u in assets if not u.endswith(ZIP)), urls
    active(SYSTEM, 2, files)
    assert not (USER / "interface-catalog").exists()
    # Explicit URL still wins over the China profile and environment variable.
    serve(routes(GH_INDEX, index, files))
    call("update", "-s", "--url", GH_INDEX, TAFFISH_INDEX_URL=GE_INDEX)
    urls = requests()
    assert urls[0] == GH_INDEX and all(u.startswith(GITHUB) for u in urls), urls
    # A fresh user scope and legacy manifest require an actual same-site whole ZIP.
    legacy, old_files = release(1, legacy=True)
    old_routes = routes(GE_INDEX, legacy, old_files)
    serve(old_routes)
    call("update", "--url", GE_INDEX)
    assert sorted(requests()) == sorted(old_routes)
    active(USER, 1, old_files)
    active(SYSTEM, 2, files)


def integrity_case():
    index, assets = release(2, "review-standard")
    source = offline(ROOT / "valid", index, assets)
    call("update", "--url", source)
    original = active(USER, 2, assets)
    # A new formal revision with valid outer digests still requires approval
    # for this exact revision, raw document and full packaging version.
    frozen = json.loads(CWL.read_bytes())
    frozen["taffish:revision"] = 2
    formal = {"pending": "review", "withdrawn": "review", "review-revision": "review",
              "review-digest": "review", "cwl-version": "cwl", "entry-profile": "entry",
              "review-profile": "review", "cwl-profile": "cwl",
              "mixed-profile": "entry", "mixed-review": "review",
              "wrong-standard": "review", "null-standard": "review", "mixed-standard": "review"}
    failures = {"source": "index-identity", "template": "cwl", "revision": "revision",
                "approval": "review", "duplicate": "json", "member": "member", "cwl": "cwl",
                "extra": "members", "missing": "members", "duplicate-name": "zip",
                "traversal": "zip", "symlink": "zip", "encrypted": "zip", "crc": "zip", **formal}
    for i, (kind, reason) in enumerate(failures.items(), 3):
        index, files = release(i, kind, document=frozen.copy() if kind in formal else None)
        bad = offline(ROOT / kind, index, files)
        p = call("update", "--url", bad)
        warning(p)
        assert f", {reason})" in p.stderr, (kind, p.stderr)
        assert json.loads((USER / "index/current.json").read_bytes()) == index
        assert active(USER, 2, assets) == original, kind
    # A link to a valid file outside the selected bundle must not be accepted.
    index, files = release(3 + len(failures))
    bad = offline(ROOT / "linked", index, files)
    path = next((ROOT / "linked/interface-catalog").rglob("snapshot.json"))
    saved = ROOT / "external.json"
    path.rename(saved)
    path.symlink_to(saved)
    warning(call("update", "--url", bad))
    assert active(USER, 2, assets) == original
    assert not requests()


def history_case():
    cache = USER / "interface-catalog"
    pointer = cache / "current.json"
    origin = USER / "index/catalog-source.json"

    def snapshot(number, revision, title):
        doc = json.loads(CWL.read_bytes())
        doc.update({"taffish:revision": revision, "label": title})
        return release(number, document=doc)

    def sync(bundle, site="local"):
        if site == "local":
            location = offline(ROOT / "mirror", *bundle)
        else:
            location = site
            serve(routes(site, *bundle))
        return call("update", "--url", location)

    def reject(bundle, reason, site="local"):
        previous = pointer.read_bytes()
        failed = sync(bundle, site)
        warning(failed)
        assert f", {reason})" in failed.stderr and pointer.read_bytes() == previous, failed

    a = snapshot(41, 1, "original")
    b = snapshot(42, 2, "second")
    sync(a)
    first = active(USER, 41, a[1])
    reject(snapshot(43, 1, "changed"), "revision")
    sync(b)
    active(USER, 42, b[1])
    reject(snapshot(44, 1, "changed"), "revision")
    # Returning to the original revision, including its historical URL, is valid.
    sync(a)
    restored = active(USER, 41, a[1])
    assert first[2] == restored[2]
    obj = cache / "objects" / (json.loads(restored[0])["archive_sha256"] + ".zip")
    obj.unlink()
    # A missing archive cannot erase the pin, even with a valid new revision.
    reject(snapshot(41, 3, "new revision under old URL"), "manifest-pin")
    assert not obj.exists()
    sync(a)
    active(USER, 41, a[1])

    # An unrelated domain may publish different bytes. Both histories survive
    # leaving and reentering their domain. GitHub and Gitee share one domain.
    official = snapshot(41, 1, "official")
    sync(official, GH_INDEX)
    active(USER, 41, official[1])
    sync(b)
    active(USER, 42, b[1])
    reject(snapshot(42, 1, "divergent official"), "revision", GE_INDEX)
    sync(official, GE_INDEX)
    active(USER, 41, official[1])
    reject(snapshot(44, 2, "divergent local"), "revision")
    sync(a)
    saved = active(USER, 41, a[1])

    # A lost metadata replica can be fetched again, still under its original pins.
    old = json.loads(saved[0])
    (cache / "snapshots" / old["snapshot_id"] / ANCHORS).unlink()
    reject(snapshot(41, 3, "rewritten URL after metadata loss"), "manifest-pin")
    sync(a)
    saved = active(USER, 41, a[1])

    # A pre-history development receipt admits a verified migration.
    current = json.loads(saved[0])
    directory = cache / "snapshots" / current["snapshot_id"]
    receipt = directory / "receipt.json"
    legacy = json.loads(receipt.read_bytes())
    history = directory / "history.json"
    assert legacy["validator"] == 7
    legacy["validator"] = 1
    assert legacy.pop("history_sha256") == digest(history.read_bytes())
    history.unlink()
    receipt.write_bytes(encode(legacy))
    current["receipt_sha256"] = digest(receipt.read_bytes())
    pointer.write_bytes(encode(current))
    obj.unlink()
    reject(snapshot(41, 1, "rewritten legacy URL"), "manifest-pin")
    reject(b, "history")
    sync(a)
    active(USER, 41, a[1])
    sync(b)
    active(USER, 42, b[1])
    reject(snapshot(44, 1, "rewritten legacy revision"), "revision")

    # The restored receipt certifies the current compiler's static checks.
    directory = cache / "snapshots" / json.loads(pointer.read_bytes())["snapshot_id"]
    assert json.loads((directory / "receipt.json").read_bytes())["validator"] == 7

    # Damaged history cannot silently start a new ledger.
    directory = cache / "snapshots" / json.loads(pointer.read_bytes())["snapshot_id"]
    history = directory / "history.json"
    valid = history.read_bytes()
    history.write_bytes(b"{}")
    reject(a, "digest")
    history.write_bytes(valid)
    # An unusable optional origin marker cannot prevent storing the App Index.
    origin.unlink()
    origin.mkdir()
    previous = pointer.read_bytes()
    warning(sync(a))
    assert pointer.read_bytes() == previous
    plain = dict(a[0])
    del plain["interface_catalog"]
    plain["title"] = "多字节"
    source = offline(ROOT / "plain", plain, {})
    p = call("update", "--url", source)
    assert origin.is_dir() and (USER / "index/current.json").read_bytes() == encode(plain), p
    assert str(len(encode(plain))) in p.stdout and "interface catalog" not in p.stderr.lower(), p
    legacy_validator_case()
    unsupported_history_case()


def legacy_validator_case():
    # Prior receipt versions must not skip current static checks. Model
    # their on-disk metadata without needing a historical binary in CI.
    # Suggestions are typed hints, not values supplied to examples.
    doc = json.loads(CWL.read_bytes())
    form = doc["taffish:form"]
    form["scenarios"][0]["suggestions"] = [
        {"ref": {"input": "sample_count"}, "value": "6", "doc": "Suggested count."}]
    check_obsolete_receipt(doc, 1, "suggestions/0/value")

    # Validator 2 treated every nonempty position-only boolean[] as emitted.
    doc = json.loads(CWL.read_bytes())
    ref = {"input": "features"}
    doc["inputs"].append(dict(id="features", type="boolean[]", inputBinding={"position": 5},
                              label="Flags", doc="Purpose: Set flags.\nValue: Switches.\n"
                              "If omitted: None.\nConditions: None.\nExample: [true]"))
    form = doc["taffish:form"]
    scenario = form["scenarios"][0]
    scenario["inputs"].append(ref)
    scenario["examples"][0]["values"].append(dict(ref=ref, value=[False, False]))
    form["rules"].append(dict(key="must-emit", severity="error", doc="Require an argument.",
                              evidence=["fixture"], **{"assert": dict(op="emitted", ref=ref)}))
    check_obsolete_receipt(doc, 2, "scenarios/count/examples/zero")

    # Version 3 accepted binding positions outside the CWL int range.
    doc = json.loads(CWL.read_bytes())
    doc["inputs"][0]["inputBinding"]["position"] = 2**31
    check_obsolete_receipt(doc, 3, "position")

    for validator in (4, 5):
        doc = json.loads(CWL.read_bytes())
        doc["taffish:form"]["scenarios"][0].pop("inputScope")
        check_obsolete_receipt(doc, validator, "inputScope")

    # A complete validator 6 receipt could still certify blank descriptions.
    doc = json.loads(CWL.read_bytes())
    doc["taffish:entryBasis"] = "\u3000"
    check_obsolete_receipt(doc, 6, "entryBasis")


def check_obsolete_receipt(doc, validator, expected):
    index, files = release(80 + validator, document=doc)
    source = offline(ROOT / "legacy", index, files)
    cache = SYSTEM / "interface-catalog"
    pointer = seed_receipt(cache, index, files, validator)
    p = call("update", "--system", "--url", source)
    warning(p)
    assert ", cwl)" in p.stderr and expected in p.stderr, p
    assert "No verified local catalog is available" in p.stderr, p
    assert (cache / "current.json").read_bytes() == pointer


def unsupported_history_case():
    # An older receipt is not authority to use an unsupported profile. It
    # still pins the exact identity and revision, even before history.json.
    cache = SYSTEM / "interface-catalog"
    doc = json.loads(CWL.read_bytes())
    doc["taffish:profile"] = "help-v2"
    old = release(86, document=doc)
    pointer = seed_receipt(cache, *old, validator=5)
    formal = release(87)
    p = call("update", "--system", "--url", offline(ROOT / "formal", *formal))
    warning(p)
    assert ", revision)" in p.stderr and "No verified local catalog is available" in p.stderr, p
    assert (cache / "current.json").read_bytes() == pointer
    # A genuinely newer revision can be activated, but neither revision
    # nor manifest conflicts become acceptable during the transition.
    doc = json.loads(CWL.read_bytes())
    doc["taffish:revision"] = 2
    newer = release(88, document=doc)
    call("update", "--system", "--url", offline(ROOT / "newer", *newer))
    selected = active(SYSTEM, 88, newer[1])
    for collision, reason in ((formal, "revision"), (release(86), "manifest-pin")):
        p = call("update", "--system", "--url", offline(ROOT / "changed", *collision))
        warning(p)
        assert f", {reason})" in p.stderr and active(SYSTEM, 88, newer[1]) == selected, p


def seed_receipt(cache, index, files, validator):
    url = index["interface_catalog"]["manifest_url"]
    manifest_raw = files[url[len(GH_RAW):]]
    manifest = json.loads(manifest_raw)
    archive = next(raw for path, raw in files.items() if path.endswith(ZIP))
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


def head_recovery_case():
    import importlib
    install = importlib.import_module("install-interface")
    f = install.Installation("catalog-head-recovery")
    f.sync(1)
    current, anchor = f.cache / "current.json", f.cache / "history-anchor.json"
    previous = current.read_bytes()
    assert anchor.read_bytes() == previous
    current.unlink()
    f.install(install.APP, install.VERSION)
    assert not f.copies.exists() and not current.exists()
    f.repair()
    assert not f.copies.exists()
    newer, assets = f.release(2)
    source = offline(f.root / "unrelated", newer, assets)
    p = f.cli("update", "--url", source)
    warning(p)
    assert ", catalog-pointer)" in p.stderr and not current.exists() and anchor.read_bytes() == previous, p
    # Same observable state as interruption between the first anchor and current.
    first = str(f.root / "offline-1.unavailable/index.json")
    f.cli("update", "--url", first)
    assert current.read_bytes() == anchor.read_bytes() and json.loads(current.read_bytes())["generation"].endswith(".1")
    f.repair()
    f.release(1)
    f.check()
    # Missing only the auxiliary anchor can be repaired from the healthy current
    # without replacing it or redownloading the catalog.
    stable = current.read_bytes(), current.stat().st_mtime_ns
    anchor.unlink()
    p = f.cli("update", "--url", first)
    assert "up to date" in p.stdout.lower() and anchor.read_bytes() == stable[0], p
    assert (current.read_bytes(), current.stat().st_mtime_ns) == stable
    # A truncated ordinary pointer cannot authorize installs. Only an explicit
    # update of the pinned manifest may restore it from the independent anchor.
    obj, = (f.cache / "objects").glob("*.zip")
    inode = obj.stat().st_ino
    current.write_bytes(b"{")
    anchored = anchor.read_bytes()
    failed = f.cli("update", "--url", source)
    warning(failed)
    assert str(current) in failed.stderr and "docs/interface.cwl" not in failed.stderr
    assert current.read_bytes() == b"{" and anchor.read_bytes() == anchored
    anchor.write_bytes(b"")
    failed = f.cli("update", "--url", first)
    warning(failed)
    assert str(anchor) in failed.stderr and "docs/interface.cwl" not in failed.stderr
    assert current.read_bytes() == b"{" and anchor.read_bytes() == b""
    anchor.write_bytes(anchored)
    restored = f.cli("update", "--url", first)
    assert "reused ZIP" in restored.stdout and obj.stat().st_ino == inode, restored
    assert current.read_bytes() == anchor.read_bytes()
    assert json.loads(current.read_bytes())["generation"].endswith(".1")
    f.cli("update", "--url", source)
    assert current.read_bytes() == anchor.read_bytes() and json.loads(current.read_bytes())["generation"].endswith(".2")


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
    # Stop between publishing the Index and receiving its ZIP. A later update
    # must be able to finish, and the late response may not roll the cache back.
    index, assets = release(2)
    serve(routes(GH_INDEX, index, assets))
    pause = next(GH_RAW + key for key in assets if key.endswith(ZIP))
    proc = subprocess.Popen([os.environ["TAF_BIN"], "update"], cwd=ROOT,
                            env=dict(ENV, PAUSE_URL=pause), stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE)
    try:
        limit = time.monotonic() + 40
        while not (ROOT / "waiting").exists():
            assert proc.poll() is None and time.monotonic() < limit, "first update did not reach ZIP"
            time.sleep(0.03)
        assert not (USER / "interface-catalog/current.json").exists()
        latest, files = release(3)
        serve(routes(GH_INDEX, latest, files))
        call("update")
        new = active(USER, 3, files)
    finally:
        (ROOT / "release").touch()
        out, err = proc.communicate(timeout=60)
    assert proc.returncode == 0, (out, err)
    assert active(USER, 3, files) == new
    assert json.loads((USER / "index/current.json").read_bytes()) == latest


if __name__ == "__main__":
    prepare(sys.argv[1])
    {"offline": offline_case, "github": github_case, "gitee": gitee_case, "custom-config": custom_config_case,
     "integrity": integrity_case, "race": race_case,
     "history": history_case, "origin-race": origin_race_case,
     "head-recovery": head_recovery_case}[sys.argv[1]]()
