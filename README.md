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
3. **Run it from your shell.** Containerized apps use Docker, Podman or Apptainer. The backend can fetch a missing image and reuse it on later runs. Before combining commands, check [argument quoting](docs/standards/en/argument-passing.md#wrapper-calls) and [how a Flow selects its backend](docs/standards/en/runtime-container-spec.md#backend-selection).

**Working with an AI assistant?** With the [Reproducible Bioinformatics Skill](skills/reproducible-bioinformatics/SKILL.md), an assistant can use your notes or the public Hub without a local TAFFISH installation or MCP registration. Ask “Which FastQC version and package revision does this command specify? What else would we need to reproduce the report?” To [preview a Flow with MCP or the CLI](docs/dev/en/taffish-mcp/usage.md#inspect-a-flow-without-running-it), try “Turn this command into a TAF draft. Check it with an input path containing spaces. Show me the source without running it.”

Use `taffish-mcp` to check installed App parameters, inspect TAF scripts and Flows, and preview calls offline. [Connect in read-only mode](docs/dev/en/taffish-mcp/usage.md#connect-in-read-only-mode-first) for inspection. For daily work, [pair management and execution connections](docs/dev/en/taffish-mcp/usage.md#prepare-and-run-in-one-conversation) in a compatible client. The default `classic` mode allows management changes and disables execution. On a configured `execute` connection, check prerequisites and review the exact inputs, outputs, image and limits. Each eligible plan requires your independent approval before it can start. [System architecture](docs/architecture/README.en.md)

## Container Images for Developers

All versioned tool images in the TAFFISH Hub are published on [GitHub Container Registry](https://github.com/orgs/taffish/packages) and mirrored to [Docker Hub](https://hub.docker.com/u/taffish).

Developers are welcome to use these images directly in their own applications, workflows and container builds. No TAFFISH installation is required.

```sh
# GitHub Container Registry
docker pull ghcr.io/taffish/fastqc:0.12.1-r1

# Docker Hub
docker pull taffish/fastqc:0.12.1-r1
```

We recommend using explicit version tags for reproducibility. Third-party software retains its original license.

## Quick Install

TAFFISH 0.13.2 includes `taf`, `taffish` and `taffish-mcp` with Han Lisp 0.5.1 built in. You can install and check the commands without a separate Lisp installation, compiler or container backend. [Release notes](docs/releases/v0.13.2.md)

| <a name="supported-platforms"></a><a name="system-requirements"></a>Platform | Additional requirements | Build implementation |
| --- | --- | --- |
| <a name="macos-dependencies"></a>Apple Silicon macOS 15 or later | None | [SBCL](https://www.sbcl.org/) 2.4.9 |
| <a name="linux-dependencies"></a>Linux x86-64, glibc 2.17 or later | `tar`, `gzip` and [kernel support for process startup](install/README.md#linux-runtime-requirements) | [LispWorks](https://www.lispworks.com/) |

**On Linux, read the [LispWorks runtime terms](licenses/LISPWORKS-RUNTIME.txt) first.** For packages with revision 2 of the terms, installing or using TAFFISH means you accept them. No `yes` prompt is required. If you disagree, do not install or use TAFFISH. [Check the terms for your package](install/README.md#runtime-licenses)

<a name="standard-install"></a><a name="choose-user-or-system-scope"></a><a name="install-paths"></a><a name="installer-options"></a>

**Run one line** in Bash or Zsh. Each command downloads the full installer from `main` before running it with its default version. For an [upgrade](install/README.md#upgrade-and-removal), keep the original scope and paths. System-wide installs require administrator access.

A standard personal install [sets up PATH](install/README.md#path) as needed in an interactive terminal and [links the bundled Skill](install/README.md#agent-skill) by default. To skip either step now and on upgrades, add `--no-modify-path` or `--no-skill` before the final `)`. Use `--dry-run` to preview.

### GitHub

**Personal install (recommended)**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sh "$f" --user)
```

**System-wide install**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://raw.githubusercontent.com/taffish/taffish/main/install/install-taffish.sh && sudo sh "$f" --system)
```

<a name="for-users-in-china"></a>

### Gitee

Use this mirror in China. New configurations use the China index by default. Upgrades preserve existing settings.

**Personal install (recommended)**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh && sh "$f" --user)
```

**System-wide install**

```sh
(f=$(mktemp) && trap 'rm -f "$f"' EXIT && curl -fsSL -o "$f" https://gitee.com/taffish-org/taffish/raw/main/install/install-taffish.gitee.sh && sudo sh "$f" --system)
```

### Verify Installation

Open a new terminal or follow the installer's instructions to set `PATH` in the current shell. The command below should report `0.13.2`. If the command is missing or the version differs, [check command paths and the installation receipt](install/README.md#check-command-paths-and-the-installation-receipt).

```sh
taf --version
```

<a name="release-verification"></a><a name="macos-says-libzstd1dylib-is-missing"></a><a name="project-status"></a>

[Pin a version](install/README.md#install-from-raw-installer) · [PATH for shared and personal apps](install/README.md#default-paths-and-scopes) · [Require signatures with `--verify gpg`](install/README.md#release-verification) · [Upgrade an older Mac installation](install/README.md#upgrade-and-removal)

### Local or Offline Install

<a name="release-interface"></a>

[Place the installer, complete platform archive and three verification files](install/README.md#local-installation-with-0120-and-later) from the same version in one directory. There, run `sh install-taffish.sh --local --user` or `sudo sh install-taffish.sh --local --system`. Offline installation skips the index update.

<a name="basic-usage"></a>

## First Run

This example installs a personal app. If you installed the core commands system-wide, [add your personal app directory to PATH](install/README.md#path) first.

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
| TAFFISH itself (`taf`, `taffish`, `taffish-mcp`) | Pause history writes as described in the [upgrade guide](install/README.md#upgrade-and-removal). Run the new installer with the original scope (`--user` or `--system`) and paths. It preserves existing settings by default. For offline upgrades, use `--local` with the new signed platform package. |
| Bundled Skill | Run the core installer with the original scope and paths. To update the Skill without creating new links, repeat `--skill-links none` on each upgrade with standard paths. Custom paths default to `none`. [Skill options](install/README.md#agent-skill) |
| Local Hub index | Run `taf update` to refresh available apps and versions. If the index advertises a catalog, TAFFISH also checks its manifest. This leaves installed apps unchanged. |
| App parameter descriptions | New installs follow the exact version’s index recommendation and may download one verified `help-v1` description per version. Apps can run without one. After `taf update`, preview [description updates](docs/dev/en/taf-core/hub-maintenance.md#updating-only-installed-descriptions) with `taf upgrade --interfaces APP SELECTOR` or `taf upgrade --interfaces --all-installed`. Add `--yes` to apply without rebuilding apps. |
| Installed Hub apps | After refreshing the index, run `taf upgrade` to preview available upgrades. Run `taf upgrade --yes` to apply the plan. |

If the software itself needs repair, run `taf install --all-installed --repair` to preview repairs for every installed version. Add `--yes` to apply the plan, which may rebuild apps.

Use the [full version selector](docs/standards/en/hub-index-spec.md#version-id) for `SELECTOR`. These Hub commands default to user scope. For system-installed apps, add `--system` to `taf update` and to both previews and actual runs of `taf install … --repair` and `taf upgrade`.

## Guides

Check the version covered by the [Quick Start](https://github.com/taffish/taffish-docs/blob/main/en/quick-start.en.md) and other external tutorials. For 0.13.2, follow this repository’s [installation guide](install/README.md) and [Skill and MCP guide](docs/dev/en/taffish-mcp/usage.md).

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
