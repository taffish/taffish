# Security Policy

TAFFISH is a shell-native reproducible execution and delivery layer for
bioinformatics command-line tools and lightweight workflows. Security reports
are welcome, especially issues related to command generation, shell escaping,
container execution, installer behavior, Hub index metadata, source
verification, and release artifact integrity.

## Supported Versions

The current public development line is `0.x`. Security fixes are expected to target the latest released version first.

## Reporting A Vulnerability

Please report suspected vulnerabilities privately before opening a public issue.

Preferred contact:

```text
security@taffish.com
```

If that address is unavailable, use a private GitHub security advisory if enabled for the repository, or contact the maintainer through the official TAFFISH organization channels.

Please include:

- affected TAFFISH version;
- operating system and architecture;
- exact command or taf-app metadata involved;
- minimal reproduction steps;
- expected impact;
- whether the issue affects `taffish`, `taf`, `taffish-mcp`, the bundled Skill, installers, or Hub/index metadata.

## Scope

In scope:

- command injection or unsafe shell generation;
- unsafe path handling or file overwrite behavior;
- installer download or permission problems;
- source commit verification bypass;
- package index trust metadata issues;
- MCP tools that unexpectedly execute workflows or modify state;
- container backend invocation mistakes that change the intended command boundary.

Out of scope unless they expose a TAFFISH-specific bug:

- vulnerabilities in upstream bioinformatics tools;
- vulnerabilities in Docker, Podman, Apptainer, Git, GitHub, Gitee, or operating systems;
- network blocking or mirror availability problems;
- intentionally running untrusted taf-apps or containers.

## Current Release Integrity Model

TAFFISH releases use manually built binaries. Since 0.12.0, each supported
platform has its own archive under `target/packages-<version>/` in the release
tag. The 0.13.0 GitHub installer tries Release assets first and retries the
same tag on GitHub raw if a required download is unavailable. The default
Gitee download on macOS reassembles the parts before checking the complete
archive. A failed checksum, signature or key fingerprint check stops the
installation.

The default `--verify auto` requires two checks for platform packages, including
`--local` installs and standard platform filenames on mirrors.

1. Before extraction, the complete archive must match `ARCHIVE-SHA256SUMS`.
2. Before installation, `taf`, `taffish` and `taffish-mcp` must each match
   the package's `target/SHA256SUMS`.

The archive check covers the [bundled Skill](install/README.md#agent-skill),
including its scripts. The inner manifest covers the executables. The
installer creates the local service binding and discovery links on the
destination machine. Check which copy your client loads, especially if
you also have a standalone Skill.

For each manifest, `auto` also checks the detached `.asc` signature against
the pinned release key fingerprint when `TAFFISH-RELEASE-KEY.asc`, the
signature, `gpg` and `gpgv` are available. Without those materials or tools,
verification may stop at `sha256`. The install receipt records the archive
level in `archive_verification` and the lower of the two levels in
`verification`.

Use `--verify gpg` to require both signatures and both sets of hashes.
`--verify sha256` requires both sets of hashes alone. `--verify none`
explicitly disables payload verification. The legacy 0.11.0 individual
downloads use only the program manifest. For custom bundles outside the
platform package format or explicit binary URLs, `auto` can proceed without
a program manifest, with a warning and a verification level of `none`.
[Check release signatures and the key fingerprint](install/README.md#release-verification).

These checks do not establish build reproducibility or GitHub Actions provenance.

Payload verification does not independently authenticate an installer script
obtained through `curl | sh`. High-security deployments should obtain and
inspect a fixed-tag installer through an independently trusted channel before
running it. Installation itself uses a per-home lock, candidate binary smoke
tests, transactional replacement, rollback, and a non-secret install receipt.
Shared writable Apptainer cache permissions are never enabled silently.

A Skill launcher and a registered MCP client can connect to different
services or inherit different modes. For read-only access,
[verify each connection](docs/dev/en/taffish-mcp/usage.md#connect-in-read-only-mode-first).
The default `classic` mode permits management changes even though execution is off.

TAFFISH Hub package trust uses index metadata such as source commit, container
digest/platforms, and smoke-test results where those fields are available.
