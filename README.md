# TAFFISH

[English](README.md) · [简体中文](README-CN.md) · [Website](https://taffish.com/) · [Browse the Hub](https://taffish.github.io/)

**Don’t just run it. Reproduce it.**

TAFFISH brings reproducibility back to the shell by packaging bioinformatics
tools and lightweight workflows as versioned commands. Install a specific
version and use it in your existing shell scripts, HPC jobs, or workflow systems.

For example, with the FastQC app installed, this line runs quality control on a FASTQ file in the current directory.

```sh
taf-fastqc-v0.12.1-r1 fastqc reads.fq.gz
```

TAFFISH works at the level of a single command. Here, `0.12.1` identifies the FastQC version and `r1` the TAFFISH package revision. Add `--compile` immediately after the command name to inspect the generated shell, including the container image and the arguments passed to FastQC. Your analysis script still determines how this step fits into the rest of the workflow. [Why TAFFISH works at the command level](https://taffish.com/stories/positioning/)

**Read the paper:** [*Bioinformatics*, 2026](https://doi.org/10.1093/bioinformatics/btag825)

---

<a name="table-of-contents"></a>

**On this page:** [How it works](#how-taffish-works) · [Install](#quick-install) · [Install offline](#local-or-offline-install) · [Try FastQC](#first-run) · [Updates](#updates-and-upgrades) · [Guides](#guides) · [Paper and license](#paper-and-open-source)

<a name="taffish-ecosystem"></a>

## How TAFFISH works

1. **Define a tool or flow.** An app author describes the command, its arguments and any container image in a `.taf` file. The `taffish` compiler translates it into POSIX shell. The app's `taffish.toml` records its version, package revision and dependencies. A flow can call several versioned apps from the same script.
2. **Find and install a release.** Browse the Hub or search its index with `taf`. The `taf install` command installs the selected app's source and shell wrapper. The versioned command selects that exact release. The shorter alias, such as `taf-fastqc`, selects the newest version installed in the same scope. [View FastQC 0.12.1-r1 in the Hub](https://taffish.github.io/?pkg=fastqc&ver=0.12.1-r1)
3. **Run it from your shell.** For a containerized app, the wrapper invokes Docker, Podman or Apptainer. The backend fetches the image on first use if it is missing and reuses its cache on subsequent runs. The same command works inside a larger script or workflow.

**Working with an AI assistant?** The [Reproducible Bioinformatics Skill](skills/reproducible-bioinformatics/SKILL.md) helps you choose tools, compare results and document what someone else needs to repeat your analysis. Try asking “Which FastQC version and package revision does this command specify? What else would we need to reproduce the report?” A compatible assistant with the Skill can use the material you provide or consult the public Hub without a local TAFFISH installation or MCP registration.

Use `taffish-mcp` to check installed App parameters, inspect TAF scripts and Flows, and preview calls offline. [Connect in read-only mode](docs/dev/en/taffish-mcp/usage.md#connect-in-read-only-mode-first) for inspection. For daily work, [pair management and execution connections](docs/dev/en/taffish-mcp/usage.md#prepare-and-run-in-one-conversation) in a compatible client. The default `classic` mode allows management changes and disables execution. On a configured `execute` connection, check prerequisites and review the exact inputs, outputs, image and limits. Each eligible plan requires your independent approval before it can start. [System architecture](docs/architecture/README.en.md)

## Quick Install

Choose [GitHub](#github), [Gitee](#gitee) or [local/offline installation](#local-or-offline-install). Both 0.13.0 platform packages include `taf`, `taffish` and `taffish-mcp` with Han Lisp 0.5.1 built in. You can install and check the commands without a compiler, a separate Lisp installation or a container backend. [0.13.0 release notes](docs/releases/v0.13.0.md)

| <a name="supported-platforms"></a><a name="system-requirements"></a>Platform | Package | Additional requirements | Build implementation |
| --- | --- | --- | --- |
| <a name="macos-dependencies"></a>Apple Silicon macOS 15 or later | `taffish-0.13.0-darwin-arm64.tar.xz` | None | [SBCL](https://www.sbcl.org/) 2.4.9 |
| <a name="linux-dependencies"></a>Linux x86-64, glibc 2.17 or later | `taffish-0.13.0-linux-amd64.tar.gz` | `tar`, `gzip` and [kernel support for process startup](install/README.md#linux-runtime-requirements) | [LispWorks](https://www.lispworks.com/) |

The installation commands below include `--accept-runtime-license`. On Linux, this explicitly accepts the [LispWorks runtime terms](licenses/LISPWORKS-RUNTIME.txt) without an interactive `yes` prompt; read and accept the terms before running a command. Omit the option if you prefer to confirm during installation. macOS does not require this confirmation and ignores the option.

<a name="macos-says-libzstd1dylib-is-missing"></a><a name="project-status"></a>

**Upgrading from 0.11.0 on macOS?** Keep Homebrew's `zstd` until the upgrade finishes. For older installs without a receipt, the installer may need to run the old commands with `--version` to identify them.

<a name="standard-install"></a>

Choose either a personal or a system-wide installation. System-wide installation requires administrator access; `sudo` may prompt for your password.

**Bundled Skill.** Standard personal installations link the Skill into `~/.agents/skills/` and `~/.claude/skills/`. System installations use shared directories. If your client is open, [refresh its Skill list or restart it](docs/dev/en/taffish-mcp/usage.md#use-the-bundled-skill-without-client-setup) and check which copy it loads. With shell access, your assistant can start `taffish-mcp` through the Skill without registration. The launcher inherits `TAFFISH_MCP_MODE` from its environment. Check the mode separately for each connection.

Preview paths with `--dry-run`. Use `--no-skill` to skip the Skill now and on future upgrades in the same TAFFISH home. Use `--skill-links none` to install or update the Skill without creating new links on this run. This also overrides a previous `--no-skill` choice. Neither option removes existing links. [Installation, recovery and removal](install/README.md#agent-skill)

Run one complete block below. It starts the installer only after the download succeeds and returns a failure status if either step fails.

### GitHub

**Personal installation:**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh &&
    sh "$installer" --user --accept-runtime-license
)
```

**System-wide installation:**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh &&
    sudo sh "$installer" --system --accept-runtime-license
)
```

<a name="for-users-in-china"></a>

### Gitee

Use the China mirror to download the package and initialize a new installation with the China index.

On macOS, this installer downloads and reassembles archive parts automatically; GitHub and Linux downloads use complete archives.

**Personal installation:**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh &&
    sh "$installer" --user --accept-runtime-license
)
```

**System-wide installation:**

```sh
(
  installer=$(mktemp "${TMPDIR:-/tmp}/taffish-install.XXXXXXXX") || exit 1
  trap 'rm -f "$installer"' EXIT
  curl -fsSL -o "$installer" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh &&
    sudo sh "$installer" --system --accept-runtime-license
)
```

<a name="choose-user-or-system-scope"></a><a name="install-paths"></a><a name="installer-options"></a>

The commands above use the default version in the installer on `main`. To pin both the installer and package, fetch the installer from the matching release tag. [Pinned installations](install/README.md#install-from-raw-installer) · [Shared servers and install paths](install/README.md#default-paths-and-scopes)

### Local or Offline Install

On **macOS**, the system may block a command from starting during installation or upgrade if you downloaded the archive in a browser, even after verification succeeds. If the Mac is online, use the terminal instructions for [GitHub](#github) or [Gitee](#gitee). For an offline Mac, see [how to prepare the files](install/README.md#local-installation-with-0120-and-later).

If you have a 0.13.0 checkout containing the signed platform packages, choose one of these commands and run it from the checkout root.

**Personal installation:**

```sh
sh install/install-taffish.sh --local --user --accept-runtime-license
```

**System-wide installation:**

```sh
sudo sh install/install-taffish.sh --local --system --accept-runtime-license
```

<a name="release-interface"></a>

For an offline machine, place these **five files from the same version** in one directory. Take the [installer](install/install-taffish.sh), your complete platform archive, `ARCHIVE-SHA256SUMS`, `ARCHIVE-SHA256SUMS.asc` and `TAFFISH-RELEASE-KEY.asc`. The archive and its three verification files are under `target/packages-0.13.0/` in the release checkout. If you have only macOS download parts, [reassemble the complete archive first](install/README.md#local-installation-with-0120-and-later). Choose one of these commands and run it from the copied directory.

**Personal installation:**

```sh
sh install-taffish.sh --local --user --accept-runtime-license
```

**System-wide installation:**

```sh
sudo sh install-taffish.sh --local --system --accept-runtime-license
```

Local mode checks beside the installer first, then in `../target/packages-0.13.0/` relative to the installer. It skips the network index update. For a moved or renamed archive, add `--archive /path/to/package` and keep its verification files beside it. An offline run of a containerized app also needs the app, its dependencies and its image available locally. [Offline installation options](install/README.md#local-installation-with-0120-and-later)

### Verify Installation

The FastQC example below installs the app in your personal directory. Choose one `PATH` setting for the default paths and add it to your shell profile for future sessions.

**Personal installation.** Include both the core commands and your app launchers.

```sh
export PATH="$HOME/.local/bin:$HOME/.local/share/taffish/bin:$PATH"
```

**System-wide installation.** Put your personal app launchers and the system core commands ahead of any older personal installation.

```sh
export PATH="$HOME/.local/share/taffish/bin:/usr/local/bin:$PATH"
```

Check which copies your shell selects. With the default paths, all three commands should come from `$HOME/.local/bin` for a personal installation or `/usr/local/bin` for a system-wide one.

```sh
command -v taf
command -v taffish
command -v taffish-mcp
```

If you see an unexpected path or have used more than one build of the same version, [check the files against the installation receipt](install/README.md#check-command-paths-and-the-installation-receipt). Once you have confirmed the paths, check that all three commands report `0.13.0`. This works offline.

```sh
taf --version
taffish --version
taffish-mcp --version
```

<a name="release-verification"></a>

The official installer checks the archive against `ARCHIVE-SHA256SUMS` and each executable against `SHA256SUMS` inside the archive. To require valid TAFFISH signatures on both manifests, install `gpg` and `gpgv` and add `--verify gpg` to the install command. [Verify the package and signing key](install/README.md#release-verification)

<a name="basic-usage"></a>

## First Run

With the core installed and a container backend ready, try FastQC without supplying any data. You need network access to the index and app repository, and Git to install the app. The last command runs FastQC and can download its image the first time.

```sh
taf update --user
taf install --user fastqc 0.12.1-r1
taf-fastqc-v0.12.1-r1 -- --version
```

FastQC prints `FastQC v0.12.1`. The first `--` passes the following option through to FastQC. To see the TAFFISH package version and revision instead, run `taf-fastqc-v0.12.1-r1 --version`. You can now use the command at the top of this page on your own data.

Run `taf info fastqc 0.12.1` to see the highest packaging revision in the local index for that exact upstream version. The same rule applies to prereleases. Before installing, you can preview the selection with `taf install --dry-run fastqc 0.12.1`. Omit the version for the package default, or use the [full version selector](docs/standards/en/hub-index-spec.md#version-id) shown above to pin a specific revision.

<a name="upgrade-or-remove-taffish"></a>

## Updates and upgrades

| What do you want to update? | How |
| --- | --- |
| TAFFISH itself (`taf`, `taffish`, `taffish-mcp`) | Follow the [upgrade guide](install/README.md#upgrade-and-removal) to pause history writes and check personal app launchers. Then run the new installer with the original scope (`--user` or `--system`) and paths. For an offline upgrade, use `--local` with the new release's signed platform package. |
| Bundled Skill | Run the core installer with the original scope and paths. To update the Skill without creating new links, repeat `--skill-links none` on each upgrade with standard paths. Custom paths default to `none`. [Skill options](install/README.md#agent-skill) |
| Local Hub index | Run `taf update` to refresh available apps and versions. If the index advertises a catalog, TAFFISH also checks its manifest. This leaves installed apps unchanged. |
| App parameter descriptions | New installs follow the exact version’s index recommendation and may download one verified `help-v1` description per version. Apps can run without one. After `taf update`, preview [description updates](docs/dev/en/taf-core/hub-maintenance.md#updating-only-installed-descriptions) with `taf upgrade --interfaces APP VERSION-ID` or `taf upgrade --interfaces --all-installed`. Add `--yes` to apply without rebuilding apps. |
| Installed Hub apps | After refreshing the index, run `taf upgrade` to preview available upgrades. Run `taf upgrade --yes` to apply the plan. |

If the software itself needs repair, run `taf install --all-installed --repair` to preview repairs for every installed version. Add `--yes` to apply the plan, which may rebuild apps.

These Hub commands default to user scope. For system-installed apps, add `--system` to `taf update` and to both previews and actual runs of `taf install … --repair` and `taf upgrade`.

## Guides

Check the version covered by the [Quick Start](https://github.com/taffish/taffish-docs/blob/main/en/quick-start.en.md) and other external tutorials. For 0.13.0, follow this repository’s [installation guide](install/README.md) and [Skill and MCP guide](docs/dev/en/taffish-mcp/usage.md).

| I want to… | Start here |
| --- | --- |
| Find a tool or workflow | [Browse apps and flows](https://taffish.github.io/) · [Use the Hub from the CLI](https://github.com/taffish/taffish-docs/blob/main/en/taffish-hub.en.md) |
| <a name="taf-app-smoke-metadata"></a><a name="github-and-publishing-dependencies"></a>Package a tool or assemble a flow | [Tool and Flow examples for `help-v1`](docs/standards/en/help-v1-examples.md) · [App author guide](https://github.com/taffish/taffish-docs/blob/main/en/app-developer-guide.en.md) · [Flow author guide](https://github.com/taffish/taffish-docs/blob/main/en/taf-flow-developer-guide.en.md) · [CWL description and publish requirements](docs/standards/en/taffish-project-spec.md#app-parameter-description) · [TAF scripting tutorial](https://github.com/taffish/taffish-docs/blob/main/en/taf-script-tutorial.en.md) · [App metadata and smoke checks](docs/standards/en/taffish-project-spec.md#smoke) |
| <a name="runtime-config-and-mirrors"></a><a name="container-backends"></a><a name="docker"></a><a name="podman"></a><a name="apptainer"></a><a name="apptainer-shared-sif-cache-for-system-installs"></a>Choose a container backend or deploy on a cluster | [Docker, Podman and Apptainer](https://github.com/taffish/taffish-docs/blob/main/en/quick-start.en.md#container-backends) · [System scope, mirrors and shared SIF caches](https://github.com/taffish/taffish-docs/blob/main/en/system-administration.en.md) |
| <a name="environment-diagnostics"></a><a name="troubleshooting"></a><a name="taf-or-an-installed-app-command-is-not-found"></a><a name="taf-update-fails-with-github-connection-reset"></a><a name="apptainer-says-mksquashfs-is-missing"></a><a name="apptainer-says-no-writable-apptainer-image-directory-found"></a><a name="apptainer-prints-converting-sif-file-to-temporary-sandbox-every-run"></a><a name="docker-permission-denied"></a>Troubleshoot a command or an installation | Run `taf doctor --user` for a local diagnostic. [Troubleshooting](https://github.com/taffish/taffish-docs/blob/main/en/troubleshooting.en.md) · [Upgrade or remove TAFFISH](install/README.md#upgrade-and-removal) |
| <a name="human-cli-language"></a><a name="shell-completion"></a><a name="vim-syntax-highlighting"></a>Configure my shell or CLI language | `taf config language en` or `taf config language zh`. [Language settings and packs](docs/standards/en/localization.md) · [Shell completion](completion/README.md) · [Vim syntax](vim-highlight/README.md) |
| <a name="mcp--ai-integration"></a>Use AI with TAFFISH | [Use the bundled Skill](docs/dev/en/taffish-mcp/usage.md#use-the-bundled-skill-without-client-setup) · [Connect an MCP client in read-only mode](docs/dev/en/taffish-mcp/usage.md#connect-in-read-only-mode-first) · [MCP tools and permissions](docs/standards/en/mcp-interface-spec.md) · [Client-specific examples](https://github.com/taffish/taffish-docs/blob/main/en/mcp-clients.en.md) |
| <a name="build-from-source"></a>Build or contribute to TAFFISH | [Build from source](docs/dev/en/build-from-source.md) · [Developer documentation](docs/README.en.md) · [Contributing](CONTRIBUTING.md) |

## Paper and Open Source

Kaiyuan Han et al. [TAFFISH: shell-native command-level reproducibility for bioinformatics](https://doi.org/10.1093/bioinformatics/btag825). *Bioinformatics*. 2026;42(12):btag825.

<a name="license"></a>

TAFFISH source is licensed under [Apache License 2.0](LICENSE). The official binaries include platform runtimes with [their own notices and terms](install/README.md#runtime-licenses). [Report a security issue](SECURITY.md)
