# TAFFISH Home And System Layout Specification

This page defines the user-level and system-level home layout for TAFFISH.

## Scope

TAFFISH supports two scopes:

| Scope | Meaning |
| --- | --- |
| `user` | Current-user installation and configuration. |
| `system` | System-wide installation and configuration. |

In command arguments or internal APIs, `nil` defaults to `user`.

## Home Paths

Default paths:

| Item | Default | Environment Override |
| --- | --- | --- |
| user home | `$HOME/.local/share/taffish/` | `TAFFISH_USER_HOME` |
| system home | `/opt/taffish/` | `TAFFISH_SYSTEM_HOME` |
| system command bin | `/usr/local/bin/` | `TAFFISH_SYSTEM_BIN_DIR` |

Paths should be normalized as directory paths and preserve trailing-slash directory semantics.

For update, install and repair, the CLI resolves the configured home to a physical directory. Links inside managed paths, including index files and interface pointers, remain subject to safety checks. Use a UTF-8 locale for non-ASCII paths. On Linux with LispWorks, the plain C locale can cause a non-ASCII home override to be missed and the default directory to be used.

## Config File Location

The config file name under each home is fixed:

```text
config.toml
```

Therefore:

```text
<user-home>/config.toml
<system-home>/config.toml
```

`TAFFISH_CONFIG` can point to an additional explicit config file. See [TAFFISH Configuration Specification](system-config-spec.md) for merge order.

## Required Directories

`taf doctor --init` should ensure the following directories exist under the active home:

```text
apps/
index/
index/snapshots/
images/
images/sif/
images/metadata/
images/locks/
images/tmp/
bin/
cache/
cache/repos/
cache/downloads/
cache/build/
share/
share/completions/
share/completions/bash/
share/completions/zsh/
share/completions/fish/
share/vim/
share/vim/syntax/
share/vim/ftdetect/
logs/
```

These directories are the long-term layout for TAFFISH local state and must not be renamed casually.

## Shared Apptainer SIF Cache

`images/sif/` stores Apptainer SIF files when generated shell needs to pull an
image. For user homes, this directory is normally private to the current user.

For system homes, TAFFISH does not require the installer to make
`<system-home>/images/sif/` writable by every user. Site administrators should
choose an explicit policy:

| Policy | Meaning |
| --- | --- |
| per-user cache | Users run `taf doctor --init --user`; SIF files go under their own user home. |
| administrator pre-cache | Root runs common apps once so SIF files exist in system home before users run them. |
| shared writable cache | Administrator explicitly installs with `--system --shared-sif-cache` (or applies equivalent sticky `1777` policy to the exact SIF directory). |

The shared writable cache is a site policy decision. It is convenient for
shared servers, but is never selected silently. Ordinary system installation
creates a missing SIF directory with administrator-managed `0755` and preserves
the mode of an existing directory. The explicit shared policy changes and
verifies only `<system-home>/images/sif/` as `1777`.

## Hub Index Files

Current index file:

```text
<home>/index/current.json
```

Snapshot files:

```text
<home>/index/snapshots/index-<timestamp>.json
```

The timestamp uses UTC with `:` and `-` removed. A numeric suffix such as
`.1` before `.json` distinguishes snapshots written in the same second.
Writers use `<home>/index/.update.lock` when switching the Index and origin. The `taffish.catalog-source/v2` record at `<home>/index/catalog-source.json` binds the raw Index SHA-256, installation scope, site and trust class. Only a local mirror stores an absolute Index path. Network credentials and signed redirect URLs stay out of the record.

## Optional Interface Catalog Cache

```text
<home>/interface-catalog/manifests/<manifest-sha256>.json
<home>/interface-catalog/objects/<archive-sha256>.zip
<home>/interface-history/<identity-and-revision-key>.json
```

The CLI refresh fetches only `catalog.json` alongside the Index. Each on-demand ZIP is at most 8 MiB and holds only `interface.cwl` followed by `review.json`, up to 32 MiB each. The client verifies each object before use. A `.rejected` marker records mismatched manifest bytes until the correct document is obtained. History survives cache removal. A verified revision is immutable for its trust class and release identity. GitHub and Gitee share official history. Local mirrors have separate history. Legacy bulk caches supply historical evidence only. System data is administrator-written and user-readable. See the [Index specification](hub-index-spec.md).

## App Installation Layout

Apps are installed at:

```text
<home>/apps/<package-name>/<version-id>/
```

Inside that directory:

```text
source/
install.json
interfaces/current.json
interfaces/generations/<id>/interface.cwl
interfaces/generations/<id>/provenance.json
interfaces/generations/<id>/review.json  # v2 catalog only
```

`source/` stores the cloned or copied taf-app source. `install.json` stores install metadata; see [TAFFISH Install Metadata Specification](install-metadata-spec.md).

The optional `interfaces/` directory belongs to this installation. The pointer
selects the original, its provenance and any required review. Removing the shared catalog does not remove
an adopted copy. Adoption leaves intact the source tree or its build snapshot.

## Command Bin

User-scope command bin:

```text
<user-home>/bin/
```

System-scope command bin:

```text
<system-bin-dir>/
```

Installation writes:

1. A versioned artifact launcher, for example `taf-demo-v0.1.0-r1`.
2. A command alias launcher, for example `taf-demo`.

If multiple versions exist for the same command alias, the alias should point to the latest version id.

## Permission Requirements

Initializing `system` scope requires root permissions. `taf doctor` should check whether directories exist, whether they are writable, and whether the command bin is in `PATH`.

If directories are missing and `--init` was not passed, doctor status should be `needs-init`. If a directory is not writable, status should be `permission-warning`.
