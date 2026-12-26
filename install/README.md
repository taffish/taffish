# TAFFISH installer

[中文](README-CN.md)

This directory contains the POSIX `sh` installers for TAFFISH binary releases.

For the commands, see [Quick Install](../README.md#quick-install). For an [upgrade](#upgrade-and-removal), check your scope and paths first. This guide covers the scripts in this checkout. For a pinned release, check the installer’s own `--help`.

## Files

- `install-taffish.template.sh`: canonical POSIX `sh` implementation.
- `generate-installers.sh`: renders and checks the provider-specific scripts.
- [`skill-files.txt`](skill-files.txt) lists the Skill paths and file modes shared by the packager and both generated installers.
- `install-taffish.sh`: GitHub installer.
- `install-taffish.gitee.sh`: Gitee/China raw installer.

After changing the template or Skill list, regenerate both installers together.

```sh
install/generate-installers.sh
install/generate-installers.sh --check
```

## Versioned downloads

For **0.12.0 and later**, the installers select one package for the host OS and architecture.
By default, the GitHub installer from `main` first tries the Release assets for the requested tag.
If the package or a verification file required by the selected mode is unavailable there, it retries from
`target/packages-<version>/` on the same GitHub tag. The log identifies the selected source.
A checksum mismatch, invalid signature or incorrect key fingerprint stops installation.
With the default `--verify auto` and no usable GPG tools, the official GitHub installer fetches the archive and its SHA-256 manifest. Use `--verify gpg` to require signatures.
Gitee serves packages from `target/packages-<version>/` on the requested tag.
Selecting `--version 0.11.0` uses the individual programs and share files from that tag. [0.12.0 release notes](../docs/releases/v0.12.0.md)

| Platform | File in the tag | Extraction |
| --- | --- | --- |
| Apple Silicon macOS 15 or later | `taffish-<version>-darwin-arm64.tar.xz` | System `/usr/bin/tar` with built-in XZ support |
| [glibc-based x86-64 Linux](#linux-runtime-requirements) | `taffish-<version>-linux-amd64.tar.gz` | `tar` and `gzip` |

Default Gitee/macOS downloads use the adjacent `.tar.xz.parts` manifest and `.part-aa`, `.part-ab`, etc., each at most 8 MiB. The installer joins them in order, then verifies and extracts the original complete archive. The installation command stays the same; missing or invalid parts stop installation without falling back to GitHub. GitHub, Linux and explicit `--url` downloads continue to use complete archives. This accommodates [Gitee authentication for raw files larger than 10 MB](https://help.gitee.com/repository/file-operate/raw#认证).

### Local installation with 0.12.0 and later

**Before installing on Linux**, read the [LispWorks runtime terms](#runtime-licenses). For packages with revision 2, installing or using TAFFISH means you accept those terms. If you disagree, do not install or use TAFFISH.

If you download the archive in a browser, **macOS** may block a command from starting during installation or upgrade. The installer may report `candidate smoke test failed: taf --version` even after the checksum and GPG signature checks pass. This message alone does not identify the cause. Check for a macOS alert and follow your organization’s software policy.

If the Mac is online, use the [terminal installation instructions](#install-from-raw-installer). For an offline Mac, use `curl` on a trusted computer with internet access to download the complete archive from the official release. Transfer it with the matching installer and all three verification files. Keep verification enabled.

Local installation consumes a complete archive, not a parts manifest. If you downloaded the Gitee parts manually, concatenate them in the order listed in `.parts` into the standard archive filename, keep the original archive checksum manifest, signature and public key beside it, then install locally.

<details>
<summary>Reassemble the macOS archive from parts</summary>

Copy all parts for one release into an empty directory with the parts manifest, matching installer and verification files.

```sh
export LC_ALL=C
archive=taffish-0.13.2-darwin-arm64.tar.xz
shasum -a 256 -c "$archive.parts" &&
cat "$archive".part-?? > "$archive" &&
sh install-taffish.sh --local --verify gpg
```

The installer checks the reassembled archive against the signed release manifest before extraction. Gitee online installation reassembles the parts automatically.

</details>

From a checkout containing the platform package and its verification files, run:

```sh
sh install/install-taffish.sh --local
```

User scope is the default. For a system install, use `sudo sh install/install-taffish.sh --local --system`.
`--local` looks for the standard filename beside the installer first, then in
`../target/packages-<version>/` relative to the installer. It skips the post-install
`taf update` and rejects remote download options.

To run a containerized app offline, also prepare the app, its dependencies and its image in advance.

For a portable offline copy, put the installer from the same version beside the
platform package. Keep `ARCHIVE-SHA256SUMS`, `ARCHIVE-SHA256SUMS.asc` and
`TAFFISH-RELEASE-KEY.asc` in the package directory. Run `sh install-taffish.sh --local --verify gpg`.
If you moved or renamed the archive, select it explicitly:

```sh
sh install-taffish.sh --local --archive /path/to/my-package --verify gpg
```

This path takes priority over discovery. Verification uses the official manifest entry
for the requested version and platform even when the local filename differs. Use
`--version` to select a version other than the installer's default. For traditional or
custom bundles, the existing `--archive FILE` mode remains available.

`--archive FILE` alone selects a file but still allows an Index update. For an
offline installation of an official package, use `--local` as shown above.
`--no-update` skips only the post-install `taf update` step.

For online use, `--url` accepts the full URL of a standard platform package and
fetches its verification files from the same directory. The installer verifies the archive against
`ARCHIVE-SHA256SUMS` before extracting it and checks all three programs
against the package's `target/SHA256SUMS` before installation. `--verify gpg`
requires both manifests to have a valid signature from the pinned release key.
`--checksum-*` and `--signature-*` override the inner program verification
materials. For the outer manifest, its signature and the public key, see
`target/packages-0.13.2/` in the 0.13.2 release checkout. Maintainers can follow the
[source build guide](../docs/dev/en/build-from-source.md).

The 0.13.2 platform archives have the following layout. Each contains the runtime notice for its own platform.

```text
target/
  taf-<os>-<arch>-<version>
  taffish-<os>-<arch>-<version>
  taffish-mcp-<os>-<arch>-<version>
  SHA256SUMS
  SHA256SUMS.asc
  TAFFISH-RELEASE-KEY.asc
LICENSE
vendor/han/LICENSE
licenses/
  SBCL-NOTICES.txt       (macOS)
  LISPWORKS-RUNTIME.txt  (Linux)
skills/reproducible-bioinformatics/
  SKILL.md
  agents/
  assets/
  references/
  scripts/
completion/
  README.md
  bash/
  zsh/
  fish/
vim-highlight/
  README.md
  syntax/
  ftdetect/
```

The installer auto-selects the host-matching binaries from `target/` and
installs them as `$BIN_DIR/taf`, `$BIN_DIR/taffish`, and
`$BIN_DIR/taffish-mcp`.

Verification defaults to `--verify auto`:

- official GitHub and Gitee installs require a matching `SHA256SUMS` entry for
  every selected binary before any command is replaced;
- when the signed manifest, release key, `gpg`, and `gpgv` are available, the
  installer also verifies the signature against the built-in TAFFISH release
  key fingerprint;
- a package selected with `--local` or identified by its standard platform name requires both checksum manifests
  in `auto` mode, including on a mirror or with `--archive`. Other custom
  bundles and explicit binary URLs can report an unverified installation when
  their program manifest is unavailable;
- `--verify sha256` and `--verify gpg` make those levels strict, while
  `--verify none` is an explicit opt-out.

The archive checks do not authenticate the installer itself. Obtain the script for a fixed tag through an independently trusted channel, inspect it and run it locally when that assurance is required.

The package includes `taffish-mcp`. See [MCP modes and client setup](../docs/dev/en/taffish-mcp/usage.md) before connecting an AI client.

### Release verification

To install one official archive offline, obtain the installer through a trusted channel, keep the verification files beside the archive and run `sh install-taffish.sh --local --verify gpg`. The installer pins the release key and verifies both the archive and program manifests.

On macOS, `--verify gpg` checks the TAFFISH release signatures. If your organization requires Apple code signing or notarization, check those requirements separately before deployment.

To independently check both downloaded archives, start in their directory and display the public key fingerprint.

```sh
gpg --show-keys --fingerprint TAFFISH-RELEASE-KEY.asc
```

Confirm that the file contains one primary key and that its fingerprint matches a trusted copy of the TAFFISH release fingerprint, `F863 33E6 0BD6 74F1 59A5  651A B919 3F30 C424 7BB2`. Then run the following block. It checks both archive hashes only after the manifest signature passes. On Linux you can use `sha256sum -c ARCHIVE-SHA256SUMS` for the last step.

```sh
keydir=$(mktemp -d) &&
  gpg --batch --dearmor --output "$keydir/release.gpg" TAFFISH-RELEASE-KEY.asc &&
  gpgv --keyring "$keydir/release.gpg" ARCHIVE-SHA256SUMS.asc ARCHIVE-SHA256SUMS &&
  shasum -a 256 -c ARCHIVE-SHA256SUMS
```

## Language after installation

English (`en`) and Chinese (`zh`) are built into the installed commands; neither
requires a separate language pack. With no saved preference, `auto` follows a
recognized host locale and falls back to English. The standalone shell
installer's own messages remain in English. GitHub/Gitee selection and the
`github`/`china` source profiles do not select a language.

After adding the installed commands to `PATH`:

```sh
taf config language          # Show current and available languages
taf config language zh       # Save Chinese for this user
taf config language en       # Save English for this user
taf config language auto     # Restore locale-based selection
TAFFISH_LANGUAGE=en taf -h   # Override one command without changing config
```

Run `taf config language` to check the current setting. To switch to Chinese,
run `taf config language zh`. To switch to English, run `taf config language en`.
Neither change requires reinstalling TAFFISH or using `--force-config`.

The preference also applies to `taffish --help` and `taffish-mcp --help`.
Generated shell code and the MCP protocol stay the same. An administrator can
set the system default with `sudo taf config language zh --system`. User
preferences and environment overrides still take precedence.
External language packs are optional. See the
[language configuration guide](../docs/standards/en/localization.md#external-locale-packs).

## Requirements

The installer expects a standard macOS/Linux POSIX userland, including `sh`,
`tar`, `mktemp`, file utilities, `awk`, `sed`, `grep`, `tr`, `stat`, and `id`.
Official payload verification requires either `sha256sum` or `shasum`. The installer
can download packages with `curl` or `wget`. After installation, `taf` needs `curl`
for online Index updates and on-demand Catalog downloads. In default `auto` mode, `gpg` and
`gpgv` are optional and enable signed-manifest verification. Both are required
for strict `--verify gpg`.

The 0.13.2 build includes Han Lisp 0.5.1 in all three commands. The Apple Silicon build uses
SBCL 2.4.9 with core compression disabled and links only to macOS system libraries;
it does not require Homebrew or `zstd`. The Linux build
uses LispWorks. Neither platform requires users to install a Lisp implementation.

### Linux runtime requirements

The x86-64 Linux programs embed the process launcher. You only need a C compiler
for a [source build](../docs/dev/en/build-from-source.md).

Han Lisp 0.5.1 targets glibc 2.17 or later. On older clusters or restricted
hosts, also check the kernel and local policy. Secure random bytes require
`getrandom`. Supervised and background processes require `memfd_create` with
file sealing, access to `/proc/self/fd` and permission to load the embedded
module. Distributions can backport these features, so version numbers alone
cannot establish compatibility. See the [Han Linux notes](../vendor/han/docs/upgrade-0.5.md).

On a shared or restricted host, test the operation you need under the account
that will use TAFFISH. For example, try [looking up an installed App](../docs/dev/en/taffish-mcp/usage.md#three-workflows)
or previewing a call. A successful `--version` check alone does not confirm
that the host can start the processes these checks use.

On minimal Linux images, use standalone GNU Coreutils commands for `taf run`. If `mktemp` is a symbolic link to BusyBox, resolving the link can lose the command name and prevent temporary directory creation.

## Default paths and scopes

| Scope | Core command bin | Installed app command bin | TAFFISH home |
| --- | --- | --- | --- |
| user | `~/.local/bin` | `~/.local/share/taffish/bin` | `~/.local/share/taffish` |
| system | `/usr/local/bin` | `/usr/local/bin` | `/opt/taffish` |

The installer scope is not a persistent CLI mode. Scope-aware `taf` commands
still default to user scope on each later invocation. Administrators must use
`--system` when reading or maintaining system state, for example:

```sh
sudo taf update --system
taf search --system fastqc
sudo taf install --system fastqc
taf list --system
```

### PATH

For a standard personal install in an interactive terminal, the installer checks whether `PATH` includes the core and personal app directories. If either is missing, it uses `$SHELL` to choose startup files and appends a PATH block once. Open a new terminal to pick up the change or use the commands below for the current session.

- Zsh uses `~/.zshrc`. If `ZDOTDIR` points elsewhere, set up PATH manually.
- Bash uses `~/.bashrc` and the first existing login file in this order — `~/.bash_profile`, `~/.bash_login`, `~/.profile`. If none exists, it uses `~/.bash_profile` on macOS or `~/.profile` on Linux.
- For a system installation, custom directories, an unrecognized shell or a symlinked startup file, set PATH manually as the account that runs the commands. The installer skips edits by default when standard output is not a terminal or `CI` is nonempty.

`--no-modify-path` leaves existing settings in place and skips automatic edits now and on future installs using the same TAFFISH home. The preference lives in `<TAFFISH_HOME>/.path-disabled`. Use `--modify-path` to re-enable setup, including for non-interactive installs. To undo a change, review the startup files and remove only the complete installer block from `# >>> TAFFISH PATH >>>` through `# <<< TAFFISH PATH <<<`. Preserve your own changes and use `--no-modify-path` when reinstalling.

**Manual setup in the current Bash or Zsh session.** Use this line for personal core commands and apps in the default directories.

```sh
export PATH="$HOME/.local/bin:$HOME/.local/share/taffish/bin:$PATH"
```

For system-wide core commands and personal apps installed with `taf install --user`, put the personal app directory first, followed by the system command directory.

```sh
export PATH="$HOME/.local/share/taffish/bin:/usr/local/bin:$PATH"
```

Run `command -v taf` to check the selected path. For a system-wide installation, expect `/usr/local/bin/taf`. If an older copy in `$HOME/.local/bin` still takes precedence, check the order of `PATH` entries in your shell profile and try again in a new terminal.

**Shared access.** For `--system`, the installer creates new command, home and shared data directories with a `022` creation mask (normally `0755`), including missing parents, even when the Skill is disabled. It warns about restrictive paths and preserves existing directory permissions by default. Review the reported path with the administrator. Check access as an ordinary user, including traversal through parent directories, the three commands, shared Apps and any requested Skill links. A successful administrator install alone cannot establish access for other accounts.

On shared servers that use Apptainer, first-run SIF image caching needs a writable
directory. A newly created system SIF directory uses administrator-managed
`0755`; an existing directory keeps its current mode. Ordinary installation
does not make the cache writable by every user. Administrators can pre-cache
common images with `sudo`, keep per-user caches, or explicitly request a sticky
shared cache during installation:

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sudo sh "$f" --system --shared-sif-cache)
```

`--shared-sif-cache` changes only `<TAFFISH_HOME>/images/sif` to exact mode
`1777` and verifies the resulting mode. Use it only when a shared writable
cache is acceptable on a trusted host. It does not recursively change the rest
of `/opt/taffish`. The equivalent long form is
`--sif-cache-policy shared`.

The installer and `taf` share these path settings.

```text
TAFFISH_USER_HOME
TAFFISH_SYSTEM_HOME
TAFFISH_SYSTEM_BIN_DIR
```

The installer accepts `--prefix DIR` for `DIR/bin` (core commands) and `DIR/share/taffish` (TAFFISH home). Use `--bin-dir` or `--taffish-home` to override either path. The corresponding installer-only variables are `TAFFISH_INSTALL_PREFIX`, `TAFFISH_INSTALL_BIN_DIR` and `TAFFISH_INSTALL_HOME`. These overrides default to [installing the Skill without links](#agent-skill). Add the core command directory to `PATH` and configure subsequent `taf` commands for the same paths.

- For personal apps, set `TAFFISH_USER_HOME` to the selected user home and add `$TAFFISH_USER_HOME/bin` to `PATH`. Changing the core command directory alone leaves the personal app directory unchanged.
- For system apps, set `TAFFISH_SYSTEM_HOME` and `TAFFISH_SYSTEM_BIN_DIR` to the selected system paths for both administrators and users.

For example, after a personal install with `--prefix "$HOME/tools/taffish"`, set and check the paths in Bash or Zsh. To keep these settings for new sessions, add both `export` lines to your startup file.

```sh
export TAFFISH_USER_HOME="$HOME/tools/taffish/share/taffish"
export PATH="$HOME/tools/taffish/bin:$TAFFISH_USER_HOME/bin:$PATH"
taf config path --user
```

Use a UTF-8 locale if a path contains non-ASCII characters. On Linux, the LispWorks build can miss a non-ASCII home override under the plain `C` locale and use the default directory. Before writing to a custom home, run `taf config path --user` or `taf config path --system` in the same environment and check that the selected `config.toml` path is under the intended directory. [Home paths](../docs/standards/en/system-home-spec.md#home-paths)

## Agent Skill

Starting with the 0.13 release line, the installer copies [Reproducible Bioinformatics](../skills/reproducible-bioinformatics/SKILL.md) from the verified platform package into `<TAFFISH_HOME>/share/skills/reproducible-bioinformatics/` by default, online or offline. For standard paths it creates a symlink named `reproducible-bioinformatics` in each directory for the selected scope, even before a client is installed. Use `--dry-run` to preview the paths.

| Scope | General directory | Client directories |
| --- | --- | --- |
| Personal | `~/.agents/skills` | `~/.claude/skills` |
| System, Linux | `/etc/agents/skills` | `/etc/codex/skills`, `/etc/claude-code/.claude/skills`, `/etc/opencode/skills` |
| System, macOS | `/etc/agents/skills` | `/etc/codex/skills`, `/Library/Application Support/ClaudeCode/.claude/skills`, `/Library/Application Support/opencode/skills` |

Clients choose which locations to scan. A system installation leaves personal directories alone. The installer preserves any older Skill entry named `taffish`.

**After installation.** If your AI client is already open and scans that location, refresh its Skill list or restart the client. Check which path it loads, especially if both names or both scopes appear. The link count alone cannot confirm discovery, loading or a successful MCP query.

The installer leaves native MCP settings unchanged. After upgrading, reconnect each server and call `taffish_get_version` with `includeIdentity=true`. For a system installation, also set `scope=system`. Compare `identity.disk_sha256` with `identity.receipt_mcp_sha256`. The separate `receipt_sha256` hashes the receipt file. The [two-connection setup](../docs/dev/en/taffish-mcp/usage.md#prepare-and-run-in-one-conversation) is optional. Check `taffish_check_execution` before planning a run. A missing runner or image does not require reinstalling TAFFISH. With shell permission, the Skill can start `taffish-mcp` as the calling user, even on a system installation. It inherits `TAFFISH_MCP_MODE` from the launch environment. The 0.13.2 default, `classic`, permits management writes and disables execution. Check [the actual server mode](../docs/dev/en/taffish-mcp/usage.md) separately for the Skill and any registered client. Get permission before making changes.

| Option | Effect on this installation |
| --- | --- |
| `--skill-links all` | Create all listed links for the scope. Default for standard paths. |
| `--skill-links detected` | Create the general link. Add a client link only if its parent, such as `~/.claude` or `/etc/codex`, already exists. |
| `--skill-links none` | Install or update the managed copy without creating links. Default for `--prefix`, custom bin or home paths and their environment overrides. |
| `--no-skill` | Skip installing or updating the Skill and remember this choice in `<TAFFISH_HOME>/.skill-disabled`. |
| `--with-skill` | Re-enable deployment and restore missing links, using `all` unless a different mode is given. |

Any explicit `--skill-links` mode, including `none`, re-enables deployment after `--no-skill`. The mode applies to this installation only. Do not combine `--no-skill` with `--with-skill` or `--skill-links`.

**The installer preserves existing links.** With `--skill-links none`, links to the managed copy pick up its updates. With `--no-skill`, clients can still find the previous copy.

**Compatibility.** Packages before 0.13, individual executable downloads, nonstandard bundles, `--verify none` and personal installations as root skip Skill deployment. Explicitly requesting deployment in these cases fails. The installer checks the full Skill file list in verified platform packages from 0.13 onward, even with `--no-skill`. Use the installer for the target release when upgrading. The original v0.13.0 script recognizes the Skill only in 0.13.0.

If you download the three executables individually, a successful installation still records an explicit `--no-skill` choice. A later standard package installation in the same TAFFISH home honors it. Use `--with-skill` with that package to opt back in. A dry run or a failed verification leaves the preference unchanged.

**After a rollback.** An existing link can still start an older server. For example, 0.12.0 does not report its mode. If you require a `readonly` connection, use it only after [confirming the mode and available tools](../docs/dev/en/taffish-mcp/usage.md#use-the-bundled-skill-without-client-setup).

**Updates and recovery.** Use `--dry-run` with your original scope and paths to check the planned copy, skipped links and conflicts. If your account cannot read the system installation record, ask the administrator to check the preview. After installation, check the link count and warnings. By default, a Skill conflict can leave the core installed with a warning. With explicit enablement, a failed deployment or requested link returns a nonzero status even if the core is already installed.

- The installer checks the managed copy against `<TAFFISH_HOME>/.skill-install-record`. Keep the local executable path and scope in `<TAFFISH_HOME>/share/skills/.taffish-local` on this machine.
- A normal upgrade respects links you removed. Repeat the installation with `--with-skill` to restore missing links. If only the entire `reproducible-bioinformatics/` directory is missing, the same option restores it when the record, binding and parent directory still match.
- Changes inside the copy, missing individual files, other content in `share/skills/` or a conflicting discovery link are preserved even with `--force`. Back up your changes and review the reported path. Restore the managed files to their recorded state or choose a separate home. Leave other Skills and client directories intact.

**Removal.** Use `readlink` to verify each target. Unlink only entries pointing at this installation. For a full removal, delete only the confirmed Skill copy, its binding and its installation record. Keep the disabled preference to skip future deployment. Never delete the entire `share/skills/` directory as a recovery step.

## Install From Raw Installer

Run one command in Bash or Zsh. Each command downloads the installer to a temporary file, runs it only after `curl` succeeds and removes the file on exit. In automation, stop on a nonzero exit status. A pipeline such as `curl | sh` can hide a failed download or execute a partial script.

**On Linux**, read the [runtime terms](#runtime-licenses) in the selected package first. Under revision 2, installing or using TAFFISH means you accept the terms. Proceed only if you agree and have authority to accept them. Older packages may require explicit acceptance.

Default GitHub install:

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sh "$f" --user)
```

China/Gitee install:

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh && sh "$f" --user)
```

To pin both the installer and the package, use the script from the same release tag as the package. These examples work once the selected provider has the `v0.13.2` tag and its platform packages.

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/v0.13.2/install/install-taffish.sh && sh "$f" --version 0.13.2 --user)
```

The corresponding pinned Gitee command uses the same tag.

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/v0.13.2/install/install-taffish.gitee.sh && sh "$f" --version 0.13.2 --user)
```

For an offline 0.11.0 install, use the original source tarball and installer from the same tag. On macOS, if Gitee requests a login for the large individual 0.11.0 binaries, use its tag archive. [0.11.0 offline instructions](https://github.com/taffish/taffish/blob/v0.11.0/README.md#local-or-offline-install)

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://gitee.com/taffish-org/taffish/raw/v0.11.0/install/install-taffish.gitee.sh &&
    sh "$installer" --user --version 0.11.0 --verify gpg \
      --url https://gitee.com/taffish-org/taffish/repository/archive/v0.11.0.tar.gz
)
```

Install from an explicit URL:

```sh
sh install/install-taffish.sh --user --url https://example.org/taffish.tar.gz
```

The GitHub and Gitee installers default to `taffish/taffish` and
`taffish-org/taffish`, respectively. When switching providers manually, set
both `--provider` and `--repo`. A mirror can supply its fixed-tag root through
`--raw-base-url`. `--os` and `--arch` override platform detection. In default download
mode, `--share-url` supplies a separate completion/Vim archive. Explicit
`--archive` and `--url` install the share files from the selected bundle.
Without a bundle, any of `--taf-url`, `--taffish-url`, or `--taffish-mcp-url`
selects individual-file mode. Supply the other binary URLs too, or point
`--raw-base-url` to a mirror that provides the remaining individual files.
In this mode the installer rejects `--show-runtime-license`, skips the runtime
acceptance prompt and omits the runtime license fields from the receipt.

## Runtime licenses

The official archives include TAFFISH's Apache 2.0 license, Han's MIT license and
the runtime text for their platform. Installation places them in
`<TAFFISH_HOME>/share/licenses/` as `TAFFISH-LICENSE.txt`, `HAN-LICENSE.txt`,
and either `SBCL-NOTICES.txt` or `LISPWORKS-RUNTIME.txt`.

The macOS SBCL file contains the applicable copyright and permission notices.
The Linux file contains the terms for the proprietary LispWorks runtime within
the three programs. LispWorks Professional permits this application delivery;
end users can run TAFFISH without purchasing or installing LispWorks.
TAFFISH source and separately licensed open-source components use their own licenses.
[SBCL notices](../licenses/SBCL-NOTICES.txt) · [Linux runtime terms](../licenses/LISPWORKS-RUNTIME.txt)

For a local package that includes a runtime notice, you can read it before installation.

```sh
sh install/install-taffish.sh --local --show-runtime-license
```

This verifies the selected package and its program checksums, displays its
runtime text and exits before executing the programs or writing an installation.
Add `--verify gpg` for strict signature verification. For an online download,
omit `--local`; source, version and verification options apply as usual.

For Linux installs, reinstalls and upgrades, the installer checks the text in the selected package’s `licenses/LISPWORKS-RUNTIME.txt`. The TAFFISH version alone does not identify the agreement.

- **`TAFFISH-LW-RUNTIME-2`. Installing or using TAFFISH means you accept the terms.** If you disagree, do not install or use TAFFISH. The installer displays a notice before installation and continues without reading from a terminal. Existing scripts can keep `--accept-runtime-license`.
- **`TAFFISH-LW-RUNTIME-1` (including 0.12.0) or unrecognized terms.** Unless you pass `--accept-runtime-license`, the installer displays the terms on the controlling terminal and requires `yes`. Any other answer or EOF stops installation. Without a controlling terminal, you must pass `--accept-runtime-license`. Use it only after reading the package’s terms and confirming you are authorized to accept them.

To automate a local 0.12.0 install, first review the terms with `--local --version 0.12.0 --show-runtime-license`. If you agree, use the following command.

```sh
sh install/install-taffish.sh --local --version 0.12.0 --accept-runtime-license
```

For these packages, the Linux receipt records `runtime_license_file`, `runtime_license_sha256` and `runtime_license_acceptance`. The last field is `installation` for revision 2 by default, `flag` when you pass the option or `terminal` when you type `yes`.

For a shared installation, arrange for users to read and accept the terms or accept on their behalf if authorized. macOS ignores `--accept-runtime-license`. You can still use `--show-runtime-license` to read the SBCL notices.

## Useful Options

```text
--user
--system
--no-modify-path
--modify-path
--verbose
--no-skill
--with-skill
--skill-links all|detected|none
--prefix DIR
--version VERSION
--local
--archive FILE
--url URL
--bin-dir DIR
--taffish-home DIR
--provider github|gitee
--raw-base-url URL
--verify auto|sha256|gpg|none
--show-runtime-license
--accept-runtime-license
--checksum-file FILE / --checksum-url URL
--signature-file FILE / --signature-url URL
--release-key-file FILE / --release-key-url URL
--retry COUNT
--connect-timeout SEC
--config-profile github|china|none
--force-config
--force
--sif-cache-policy auto|private|admin|shared
--shared-sif-cache
--dry-run
--os OS
--arch ARCH
--no-update
--no-doctor
```

Use `--dry-run` to preview scope, paths, the version in the receipt, download source, verification, SIF policy, Skill, PATH, configuration, directory initialization and the index update. The preview needs no network access and writes no files. The actual installation still checks the files. Use `--verbose` to see verification details, paths and post-install command output. The preview’s `action` uses the matching scope’s receipt in the selected home to distinguish installation, reinstallation and a version change. It never switches scope automatically.

**Configuration and download source.** The GitHub installer uses built-in defaults or existing settings. The Gitee installer creates a missing `config.toml` with the `china` profile. Switching download sites preserves existing configuration. Run `taf config` to inspect the merged settings. Also check whether `TAFFISH_INDEX_URL` overrides the index URL for `taf update`.

- `--config-profile github` or `--config-profile china` selects a profile for initialization. The installer preserves a usable regular file and skips initialization (`config=skipped`). If the configuration check fails or the path is a symlink or another non-regular file, it leaves the path untouched and reports `config=warning`. Check the file path and run `taf config` in the same scope.
- `--config-profile none` skips initialization. In that case `--force-config` has no effect.
- To reset your configuration, back it up first and specify both the profile and `--force-config`. For example, `--config-profile china --force-config` replaces the whole file, including any custom settings.
- `--force` allows replacement of an unrecognized command file. It cannot reset your configuration.

The installer checks archive paths and entry types before extraction, locks the selected home and tests the candidate programs with `--version`. It recognizes an existing command by matching its contents with the new program or its digest with the installation receipt for this scope. For legacy installations without a receipt it can run `--version` to check the command name and version format. Unrecognized commands are preserved unless you explicitly pass `--force`. Check the conflicting path and back up the file before deciding to replace it.

If a staged command fails its `--version` check, the installer removes the files staged for this attempt and leaves the existing commands and receipt untouched. If a later replacement fails, the installer tries to restore the previous commands and receipt. After a successful rollback, correct the reported error and retry with the same scope and paths. If rollback is incomplete, preserve the recovery directory and check the commands and receipt before retrying.

Reinstalling checks the installed program type, permissions, version and contents. Reinstall with the same scope and paths to restore missing execute permissions on recognized binaries. An unchanged, usable set can still receive a new receipt and post-install checks. Verify `taf --version`, `taffish --version` and `taffish-mcp --version` from the account that will use them.

After a successful core commit, the installer writes
`<TAFFISH_HOME>/install-receipt.toml` with the installed version, scope, source
kind, actual verification level, SIF policy, selected asset names, and SHA256
values. The optional `bin_dir` records the physical directory of the core commands. Older receipts remain valid without it. The installer omits download URLs, credentials, tokens and passwords.

A versioned platform package also records `archive_asset`, `archive_sha256`,
and `archive_verification`. The overall `verification` field reports the
lower of the archive and program verification levels.

An existing receipt must be a regular file. The installer refuses a symlink at
the receipt path, including a dangling symlink, during both installation and reinstallation.

The installer attempts `taf update` by default and skips it with `--local` or `--no-update`.
In automation, check both the exit code and the `post-install: doctor=… config=… update=…`
summary. Each step reports `ok`, `skipped` or `warning`. Initialization or an Index update
can fail with a warning even when the core installation succeeds and exits with code 0.
If only the Index update failed, check connectivity and retry `taf update --user` or `taf update --system` with the original TAFFISH home.

For system installs, post-install initialization uses system scope explicitly:
`taf doctor --init --system`, optional `taf config init --system`, and
`taf update --system`.

The installer leaves shell completion activation and Vim settings to you. See [shell completion](../completion/README.md) and [Vim setup](../vim-highlight/README.md).

## Check command paths and the installation receipt

Different builds can report the same version. If an upgrade stops with `refusing to replace non-TAFFISH command`, first check which files your shell selects. These checks do not run the installed programs.

```sh
command -v taf
command -v taffish
command -v taffish-mcp
```

All three paths should point into the core command directory you intend to upgrade. If a path is unexpected, check for aliases and the order of directories in `PATH` before replacing any files.

This installer warns when `PATH` selects another executable. For a later check, run the intended `taf` by its full path with `doctor --user --json` or `doctor --system --json`. When supported, `core_command_path` reports confirmed conflicts against `bin_dir` in the matching receipt. The original 0.13.0 client lacks this diagnostic. Check the active shell even if you see no warning.

If you have set `TAFFISH`, check `printenv TAFFISH` as well. App launchers look up
`taffish` on `PATH` only when this variable is unset or empty. If it points to an old
compiler, update the setting or run `unset TAFFISH` and remove the stale export
from your shell startup file.

The example below uses the [default personal paths](#default-paths-and-scopes). For a system installation, set `bin_dir` to `/usr/local/bin` and `receipt` to `/opt/taffish/install-receipt.toml`. For custom paths, use the original command directory and the receipt in the corresponding TAFFISH home.

```sh
bin_dir="$HOME/.local/bin"
receipt="$HOME/.local/share/taffish/install-receipt.toml"
ls -ld "$bin_dir/taf" "$bin_dir/taffish" "$bin_dir/taffish-mcp" "$receipt"
```

Check the first character on each line. The three commands and the receipt should be regular files (`-`). If any is a symbolic link (`l`), stop and confirm the path with the administrator if needed. A checksum tool reads the link target, while the installer also checks the link itself. If the receipt is missing, confirm the original installation paths. Older installations may have no receipt.

If all four files are present and regular, continue in the same shell.

```sh
grep -E '^(scope|version|bin_dir|taf_sha256|taffish_sha256|taffish_mcp_sha256) = ' "$receipt"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum "$bin_dir/taf" "$bin_dir/taffish" "$bin_dir/taffish-mcp"
else
  shasum -a 256 "$bin_dir/taf" "$bin_dir/taffish" "$bin_dir/taffish-mcp"
fi
```

Confirm the receipt's `scope` (`user` or `system`) before comparing the three file hashes, in order, with `taf_sha256`, `taffish_sha256` and `taffish_mcp_sha256`. Verify the incoming package separately using the [signed manifests](#release-verification).

- **All three match the receipt.** Follow the [upgrade steps](#upgrade-and-removal) with the original scope and paths.
- **The files match a known build but the receipt differs.** Confirm that all three hashes match `target/SHA256SUMS` inside one verified platform package. Follow the [upgrade precautions](#upgrade-and-removal), then [reinstall that exact package](#local-installation-with-0120-and-later) with `--local --verify gpg` to refresh the receipt. Keep the same scope, paths and [Skill options](#agent-skill). Check the receipt again before upgrading to the desired build.
- **You cannot identify the files.** Preserve the commands and receipt. Use a separate, unused `--prefix` or ask the administrator to check the installation. Do not edit the receipt or use `--force` to bypass a mismatch.

## Testing The Installer

After editing the installer, follow the **Check installer scripts** step in the [CI workflow](../.github/workflows/ci.yml). Run `install/generate-installers.sh --check`, then `sh -n` and `shellcheck -s sh` on the generator, template and both generated installers. Run `bash -n` on both generated installers as well.

With signed platform packages in the checkout, run the following as a **non-root user**. The [preparation script](../test/ci-release-payloads.sh) verifies the archives and macOS parts, then checks both a custom prefix and the default personal Skill links in temporary directories. A personal installation as root skips the Skill. On Linux, read the [runtime terms](#runtime-licenses) first. Run the script only if you agree and are authorized to accept them. For 0.13.2 it tests the default acceptance method in a custom prefix and passes `--accept-runtime-license` for the Gitee personal install.

```sh
scratch=$(mktemp -d) &&
  bash test/ci-release-payloads.sh "$scratch/release" &&
  ./test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/
```

The installer tests cover fixture contracts, template drift and dry-run behavior,
checksum and GPG verification, checksum failure modes, unsafe archive rejection,
raw/custom URL sources, collision and lock handling, transactional rollback,
configuration preservation, command path conflicts, post-install warnings,
idempotent binary replacement and SIF cache policy. Run
`python3 -IB test/installer/platform-packages.py` to check platform packages, the
Skill and interactive PATH setup. These tests use isolated directories and local fixtures. They do not
install into the real user/system TAFFISH home or contact GitHub/Gitee.

The separate GPG case uses the complete official manifest and signature
unchanged, together with the selected platform's binaries. It checks successful
strict/automatic GPG verification and rejection of tampered materials, an
untrusted key, and missing signature/key materials in strict mode. Failure must
not change a fresh destination or an existing installation.

It requires `gpg`, `gpgv`, and matching signed release materials. Missing tools
or materials, or an explicitly selected unsigned local build, report `[SKIP]`
and a separate count; invalid release data fails rather than skips. Require the
GPG case to pass before release (an all-skipped run fails):

```sh
./test/run-tests.sh --target-dir "$scratch/release/target" --filter installer/gpg-verification
```

Independently verify the final manifest and signature as well. See the
[External Test Guide](../test/README.md) for prerequisites and coverage limits.

For unsuffixed local builds, select the binaries explicitly:

```sh
./test/run-tests.sh \
  --taf ./target/taf \
  --taffish ./target/taffish \
  --taffish-mcp ./target/taffish-mcp \
  --filter installer/
```

A normal user run checks user installation and rejection of unauthorized
`--system` mutation. The administrator-only `0755`/sticky-`1777` branches need
one additional root run, which still targets only the suite's temporary tree:

```sh
sudo ./test/run-tests.sh \
  --target-dir "$scratch/release/target" \
  --filter installer/system-permissions
```

Run the non-root installer suite on both macOS and Linux release platforms.
Before release, also run the full delivered-binary suite without a filter.

## Upgrade and removal

**Upgrading from 0.13.1 to 0.13.2.** On Linux, back up Flow manifests
containing non-ASCII text before using the older `taf build`. If it already
truncated a `taffish.toml`, restore a known good copy.

Upgrade all three core commands together.
Standard App launchers compile at invocation time. Check that `TAFFISH`, if set,
or `taffish` on `PATH` selects the new compiler. You can keep those launchers.
Regenerate previously exported shell scripts from their TAF sources to pick up
the [image pull changes](../docs/standards/en/runtime-container-spec.md#image-pulls).
Review [Flow backend selection](../docs/standards/en/runtime-container-spec.md#backend-selection)
if you pass `-b` or `--backend` to `taf run`.

**Upgrading from 0.13.0 to 0.13.1.** If you specifically need 0.13.1, [pin the installer and package](#install-from-raw-installer) to that version so the bundled Skill updates with the commands. It preserves existing settings by default and sets up [PATH](#path) as needed for standard personal installs. Add `--no-modify-path` if you manage your own shell startup files.

**Pause history writes before upgrading or rolling back.** Stop all processes and background jobs that write to the same history file, even across different TAFFISH homes.

- `taf history --path` shows the default file, `logs/history.jsonl` under the user TAFFISH home. Check each app wrapper’s environment separately. If `TAF_HISTORY_FILE` is nonempty, the wrapper writes to that path while `taf history` continues to use the default file.
- For each file, check the full path and the adjacent lock file formed by appending `.lock` (for example, `history.jsonl.lock`). Han Lisp 0.5.0 fixes how SBCL handles literal filenames when appending and locking. If any directory or filename contains brackets or backslashes, look for extra copies with escaped names. Keep and back up both copies and confirm which paths to use before restarting writers. Do not delete locks or merge directories to clear a timeout. [History files](../docs/standards/en/history-spec.md#file-location) · [Migration notes](../vendor/han/docs/upgrade-0.5.md)

**Check personal app launchers when upgrading from 0.12.0.** If `bin` under the user TAFFISH home is a symlink to a directory outside that home, migrate the launchers before managing apps with 0.13.2. Create a dedicated directory inside the same home, outside managed data directories. Use the existing `install.json` records to identify this installation’s versioned and alias launchers. Copy only those regular files, preserving executable permissions. Repoint the link and check both a versioned command and its alias through it. Keep the original files until verification is complete. [Launcher paths and existing receipts](../docs/standards/en/install-metadata-spec.md#command-alias-refresh)

**Upgrade the core commands.** Run the new installer with the original scope and paths. Add `--dry-run` first to check the plan, then omit it to install. For an offline upgrade, use `--local` with the matching platform package. If the installer refuses to replace a command, [check the paths and receipt](#check-command-paths-and-the-installation-receipt).

When upgrading the macOS 0.11.0 SBCL build, keep Homebrew's `zstd` in place
until the installer has identified the old commands and completed the upgrade.
Check that `taf --version`, `taffish --version`, and `taffish-mcp --version`
all report the version you installed.

**Update the [bundled Skill](#agent-skill)** with the same installer. Repeat your preferred `--skill-links` mode on each upgrade. To keep a previous `--no-skill` choice, omit all Skill options. Neither `taf update` nor `taf upgrade` updates the Skill.

**Maintain Hub apps separately.** Run `taf update` to refresh the index and verify the optional catalog manifest. TAFFISH fetches individual descriptions on demand. The default is user scope. For system apps, add `--system` to the update, preview and apply commands, and use an account with write access for changes.

| Action | Preview | Apply |
| --- | --- | --- |
| Update only the parameter description for one installed version | `taf upgrade --interfaces APP VERSION` | `taf upgrade --interfaces APP VERSION --yes` |
| Update only the parameter descriptions for all installed versions | `taf upgrade --interfaces --all-installed` | `taf upgrade --interfaces --all-installed --yes` |
| Repair one installed version, including its parameter description | `taf install APP VERSION --repair --dry-run` | `taf install APP VERSION --repair` |
| Repair all installed versions, including older ones | `taf install --all-installed --repair` | `taf install --all-installed --repair --yes` |
| Upgrade eligible Hub apps | `taf upgrade` | `taf upgrade --yes` |

For `VERSION`, use the [full version selector](../docs/standards/en/hub-index-spec.md#version-id), for example `0.12.1-r1`. With a full ID, one leading lowercase `v` is read as a tag prefix. To select the installed ID `v0.1.0-r1`, pass `vv0.1.0-r1`. Passing `v0.1.0-r1` selects `0.1.0-r1`. For an installed ID starting with a hyphen, such as `-2.4-r1`, pass `v-2.4-r1`. Check the selected ID in the preview before applying changes.

A repair can refresh missing or outdated descriptions without rebuilding a healthy app. Review blocked targets before applying a batch. [App maintenance](../docs/dev/en/taf-core/hub-maintenance.md)

When uninstalling, you can [undo the PATH change](#path).

Remove the [Skill links](#agent-skill) before deleting their target.
There is currently no dedicated core uninstaller. Uninstall unwanted apps
with the matching scope first, preserve any customized `config.toml`, then
remove the three core command files and the corresponding TAFFISH home only
after confirming that no app, index, log, or cached image data is needed.
