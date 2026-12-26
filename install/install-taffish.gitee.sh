#!/bin/sh

set -eu

TAFFISH_INSTALL_SCOPE=${TAFFISH_INSTALL_SCOPE:-user}
TAFFISH_INSTALL_PREFIX=${TAFFISH_INSTALL_PREFIX:-}
TAFFISH_INSTALL_BIN_DIR=${TAFFISH_INSTALL_BIN_DIR:-}
TAFFISH_INSTALL_HOME=${TAFFISH_INSTALL_HOME:-}
TAFFISH_INSTALL_NO_UPDATE=${TAFFISH_INSTALL_NO_UPDATE:-0}
TAFFISH_INSTALL_NO_DOCTOR=${TAFFISH_INSTALL_NO_DOCTOR:-0}
TAFFISH_INSTALL_PROVIDER=${TAFFISH_INSTALL_PROVIDER:-gitee}
TAFFISH_INSTALL_RAW_BASE_URL=${TAFFISH_INSTALL_RAW_BASE_URL:-}
TAFFISH_INSTALL_CONFIG_PROFILE=${TAFFISH_INSTALL_CONFIG_PROFILE:-china}
TAFFISH_INSTALL_CONFIG_FORCE=${TAFFISH_INSTALL_CONFIG_FORCE:-0}
TAFFISH_INSTALL_FORCE=${TAFFISH_INSTALL_FORCE:-0}
TAFFISH_INSTALL_SIF_CACHE_POLICY=${TAFFISH_INSTALL_SIF_CACHE_POLICY:-auto}
TAFFISH_INSTALL_DRY_RUN=${TAFFISH_INSTALL_DRY_RUN:-0}
TAFFISH_INSTALL_VERIFY=${TAFFISH_INSTALL_VERIFY:-auto}
TAFFISH_INSTALL_RETRY=${TAFFISH_INSTALL_RETRY:-3}
TAFFISH_INSTALL_CONNECT_TIMEOUT=${TAFFISH_INSTALL_CONNECT_TIMEOUT:-15}
TAFFISH_RELEASE_KEY_FINGERPRINT=F86333E60BD674F159A5651AB9193F30C4247BB2

REPO=taffish-org/taffish
VERSION=0.13.1
DEFAULT_VERSION=$VERSION
LOCAL_INSTALL=0
ARCHIVE=
URL=
SHARE_URL=
TAF_URL=
TAFFISH_URL=
TAFFISH_MCP_URL=
TARGET_OS_OVERRIDE=
TARGET_ARCH_OVERRIDE=
CHECKSUM_FILE=
CHECKSUM_URL=
SIGNATURE_FILE=
SIGNATURE_URL=
RELEASE_KEY_FILE=
RELEASE_KEY_URL=
TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY=
TAFFISH_INSTALL_SIF_DIR_EXISTED=0
TAFFISH_INSTALL_VERIFICATION_LEVEL=none
TAFFISH_DOWNLOADED_ASSET=
TAFFISH_VERIFY_MANIFEST=
TAFFISH_VERIFY_SIGNATURE=
TAFFISH_VERIFY_KEY=
TAFFISH_INSTALL_LOCK_DIR=
TAFFISH_INSTALL_LOCK_HELD=0
TAFFISH_INSTALL_TRANSACTION_ACTIVE=0
TAFFISH_INSTALL_TRANSACTION_DIR=
TAFFISH_INSTALL_BINARY_ACTION=installed
TAFFISH_INSTALL_SOURCE_KIND=raw
TAFFISH_ACCEPT_RUNTIME_LICENSE=0
TAFFISH_SHOW_RUNTIME_LICENSE=0
TAFFISH_LICENSE_SOURCE=
TAFFISH_RUNTIME_NOTICE=
TAFFISH_RUNTIME_LICENSE_SHA256=
TAFFISH_RUNTIME_LICENSE_ACCEPTANCE=
TAFFISH_LICENSE_TRANSACTION=
TAFFISH_LICENSE_DEST=
TAFFISH_LICENSE_PLACED=0
TAFFISH_PLATFORM_ARCHIVE=
TAFFISH_RAW_FALLBACK_URL=
TAFFISH_RELEASE_MISSING=
TAFFISH_ARCHIVE_PARTS=0
TAFFISH_ARCHIVE_EXPECTED_SHA256=
TAFFISH_ARCHIVE_SHA256=
TAFFISH_ARCHIVE_VERIFICATION=
TAFFISH_SHARE_OVERRIDE_ROOT=
TAFFISH_ARCHIVE_TAR=tar
TAFFISH_INSTALL_RECEIPT_PATH=
TAFFISH_INSTALL_RECEIPT_TMP=
TAFFISH_INSTALL_SELECTED_ASSET_TAF=
TAFFISH_INSTALL_SELECTED_ASSET_TAFFISH=
TAFFISH_INSTALL_SELECTED_ASSET_MCP=
TAFFISH_POST_DOCTOR_STATUS=skipped
TAFFISH_POST_CONFIG_STATUS=skipped
TAFFISH_POST_UPDATE_STATUS=skipped
TAFFISH_TX_TAF_PLACED=0
TAFFISH_TX_TAFFISH_PLACED=0
TAFFISH_TX_MCP_PLACED=0
TAFFISH_TX_TAF_BACKED_UP=0
TAFFISH_TX_TAFFISH_BACKED_UP=0
TAFFISH_TX_MCP_BACKED_UP=0
TAFFISH_TX_RECEIPT_PLACED=0
TAFFISH_TX_RECEIPT_BACKED_UP=0
TAFFISH_SKILL_NAME=reproducible-bioinformatics
TAFFISH_SKILL_ETC=/etc
TAFFISH_SKILL_LIBRARY='/Library/Application Support'
TAFFISH_SKILL_LINKS=
TAFFISH_SKILL_CHOICE=auto
TAFFISH_SKILL_CUSTOM=0
TAFFISH_SKILL_SKIP=
TAFFISH_SKILL_STATUS=skipped
TAFFISH_SKILL_PROBLEM=0
TAFFISH_SKILL_SELECTED=0
TAFFISH_SKILL_LINKED=0

TAFFISH_VERBOSE=0
TAFFISH_MODIFY_PATH=auto

taffish_detail() {
    if [ "$TAFFISH_VERBOSE" = 1 ]; then taffish_info "$@"; fi
}

taffish_info() {
    printf '%s\n' "[TAFFISH-INSTALL] $*"
}

taffish_warn() {
    printf '%s\n' "[TAFFISH-INSTALL-WARN] $*" >&2
}

taffish_die() {
    printf '%s\n' "[TAFFISH-INSTALL-ERROR] $*" >&2
    exit 1
}

taffish_command_exists() {
    command -v "$1" >/dev/null 2>&1
}

taffish_need_command() {
    taffish_command_exists "$1" || taffish_die "required command not found: $1"
}

taffish_to_lower() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

taffish_strip_trailing_slash() {
    _taf_value=$1
    while [ "${_taf_value%/}" != "$_taf_value" ]; do
        _taf_value=${_taf_value%/}
    done
    printf '%s\n' "$_taf_value"
}

taffish_version_tag() {
    case "$VERSION" in
        v*) printf '%s\n' "$VERSION" ;;
        *)  printf 'v%s\n' "$VERSION" ;;
    esac
}

taffish_version_plain() {
    case "$VERSION" in
        v*) printf '%s\n' "${VERSION#v}" ;;
        *)  printf '%s\n' "$VERSION" ;;
    esac
}

taffish_should_install_mcp() {
    case "$(taffish_version_plain)" in
        0.1|0.1.*|0.2|0.2.*|0.3|0.3.*) return 1 ;;
        *) return 0 ;;
    esac
}

# Compare the release line numerically. A suffix does not change its layout.
taffish_release_line_p() {
    case "$1" in ''|*[!0-9A-Za-z.+-]*) return 1 ;; esac
    printf '%s\n' "$1" | awk -F. -v minor="$2" '
        /^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$/ {
            packaged = ($1 + 0 > 0 || $2 + 0 >= minor)
        }
        END { exit !packaged }
    '
}

taffish_platform_package_version_p() {
    taffish_release_line_p "$1" 12
}

taffish_skill_version_p() {
    taffish_release_line_p "$(taffish_version_plain)" 13
}

taffish_platform_archive_name() {
    _taf_platform="$(taffish_detect_target_os)-$(taffish_detect_target_arch)"
    case "$_taf_platform" in
        darwin-arm64) _taf_extension=tar.xz ;;
        linux-amd64)  _taf_extension=tar.gz ;;
        *) taffish_die "no official platform package for $_taf_platform" ;;
    esac
    printf 'taffish-%s-%s.%s\n' "$(taffish_version_plain)" "$_taf_platform" "$_taf_extension"
}

taffish_package_directory() {
    printf 'target/packages-%s\n' "$(taffish_version_plain)"
}

taffish_resolve_local_archive() {
    taffish_platform_package_version_p "$(taffish_version_plain)" || \
        taffish_die "--local requires a platform package (0.12.0 or later); use --archive FILE --no-update for an older release"
    # Use the signed asset name even when the user renamed the file on disk.
    TAFFISH_PLATFORM_ARCHIVE=$(taffish_platform_archive_name)
    if [ -n "$ARCHIVE" ]; then
        case "$ARCHIVE" in /*) ;; *) ARCHIVE="$PWD/$ARCHIVE" ;; esac
        [ -f "$ARCHIVE" ] || taffish_die "archive does not exist: $ARCHIVE"
        return
    fi

    [ -f "$0" ] || taffish_die "run a saved installer for --local discovery, or specify --local --archive FILE"
    _taf_script_dir=$(CDPATH='' cd -P "$(dirname "$0")" && pwd -P)
    _taf_adjacent="$_taf_script_dir/$TAFFISH_PLATFORM_ARCHIVE"
    _taf_checkout="$_taf_script_dir/../$(taffish_package_directory)/$TAFFISH_PLATFORM_ARCHIVE"
    for _taf_candidate in "$_taf_adjacent" "$_taf_checkout"; do
        if [ -f "$_taf_candidate" ]; then
            ARCHIVE=$_taf_candidate
            return
        fi
    done
    taffish_die "local package not found: tried $_taf_adjacent and $_taf_checkout; specify --local --archive FILE"
}

taffish_resolve_platform_archive() {
    if [ -n "$ARCHIVE" ] || [ -n "$URL" ]; then
        if [ -n "$ARCHIVE" ]; then
            _taf_basename=${ARCHIVE##*/}
        else
            _taf_basename=$(taffish_url_basename "$URL")
        fi
        case "$_taf_basename" in
            taffish-*-darwin-arm64.tar.xz) _taf_v=${_taf_basename%-darwin-arm64.tar.xz} ;;
            taffish-*-linux-amd64.tar.gz)  _taf_v=${_taf_basename%-linux-amd64.tar.gz} ;;
            *) return 0 ;; # Traditional or custom bundle.
        esac
        taffish_platform_package_version_p "${_taf_v#taffish-}" || return 0
        TAFFISH_PLATFORM_ARCHIVE=$(taffish_platform_archive_name)
        [ "$_taf_basename" = "$TAFFISH_PLATFORM_ARCHIVE" ] || \
            taffish_die "expected $TAFFISH_PLATFORM_ARCHIVE for the requested --version, OS and architecture"
    elif [ -z "$TAF_URL$TAFFISH_URL$TAFFISH_MCP_URL" ] && \
         taffish_platform_package_version_p "$(taffish_version_plain)"; then
        TAFFISH_PLATFORM_ARCHIVE=$(taffish_platform_archive_name)
    fi
}

taffish_normalize_provider() {
    _taf_provider=$(taffish_to_lower "$1")
    case "$_taf_provider" in
        github|gitee) printf '%s\n' "$_taf_provider" ;;
        *) taffish_die "unsupported provider: $1 (expected: github|gitee)" ;;
    esac
}

taffish_normalize_config_profile() {
    _taf_profile=$(taffish_to_lower "$1")
    case "$_taf_profile" in
        ""|none|off) printf '%s\n' "" ;;
        github|china) printf '%s\n' "$_taf_profile" ;;
        *) taffish_die "unsupported config profile: $1 (expected: github|china|none)" ;;
    esac
}

taffish_normalize_sif_cache_policy() {
    _taf_policy=$(taffish_to_lower "$1")
    case "$_taf_policy" in
        auto|private|admin|shared) printf '%s\n' "$_taf_policy" ;;
        *)
            taffish_die "unsupported SIF cache policy: $1 (expected: auto|private|admin|shared)"
            ;;
    esac
}

taffish_normalize_verify_mode() {
    _taf_mode=$(taffish_to_lower "$1")
    case "$_taf_mode" in
        auto|sha256|gpg|none) printf '%s\n' "$_taf_mode" ;;
        *)
            taffish_die "unsupported verification mode: $1 (expected: auto|sha256|gpg|none)"
            ;;
    esac
}

taffish_normalize_nonnegative_integer() {
    _taf_name=$1
    _taf_value=$2
    case "$_taf_value" in
        ''|*[!0-9]*) taffish_die "$_taf_name must be a non-negative integer: $_taf_value" ;;
        *) printf '%s\n' "$_taf_value" ;;
    esac
}

taffish_normalize_positive_integer() {
    _taf_name=$1
    _taf_value=$(taffish_normalize_nonnegative_integer "$1" "$2")
    [ "$_taf_value" -gt 0 ] || taffish_die "$_taf_name must be greater than zero"
    printf '%s\n' "$_taf_value"
}

taffish_normalize_target_os() {
    _taf_os_raw=$1
    _taf_os=$(taffish_to_lower "$_taf_os_raw")
    case "$_taf_os" in
        darwin|macos) printf '%s\n' "darwin" ;;
        linux) printf '%s\n' "linux" ;;
        *)
            taffish_die "unsupported --os value: $_taf_os_raw (expected: darwin|macos|linux)"
            ;;
    esac
}

taffish_normalize_target_arch() {
    _taf_arch_raw=$1
    _taf_arch=$(taffish_to_lower "$_taf_arch_raw")
    case "$_taf_arch" in
        amd64|x86_64) printf '%s\n' "amd64" ;;
        arm64|aarch64) printf '%s\n' "arm64" ;;
        *)
            taffish_die "unsupported --arch value: $_taf_arch_raw (expected: amd64|x86_64|arm64|aarch64)"
            ;;
    esac
}

taffish_try_download_file() {
    _taf_url=$1
    _taf_out=$2
    rm -f "$_taf_out" || taffish_die "failed to clear download destination: $_taf_out"
    if taffish_command_exists curl; then
        set -- -fsSL --retry "$TAFFISH_INSTALL_RETRY" \
            --connect-timeout "$TAFFISH_INSTALL_CONNECT_TIMEOUT" "$_taf_url" -o "$_taf_out"
        if [ -n "$TAFFISH_RAW_FALLBACK_URL" ] && [ "$URL" != "$TAFFISH_RAW_FALLBACK_URL" ]; then
            _taf_curl_status=0
            # Capture only stderr, retaining normal stdout and the original diagnostic.
            { _taf_curl_message=$(LC_ALL=C curl "$@" 2>&1 >&3) || _taf_curl_status=$?; } 3>&1
            [ -z "$_taf_curl_message" ] || printf '%s\n' "$_taf_curl_message" >&2
            [ "$_taf_curl_status" -ne 0 ] || return 0
            _taf_download_error=curl:$_taf_curl_status
            # 35 covers many TLS failures. Only a complete, unambiguous reset
            # diagnostic is evidence that the Release connection was interrupted.
            case "$_taf_curl_status:$_taf_curl_message" in
                47:*|'35:curl: (35) Recv failure: Connection reset by peer')
                    _taf_download_error='release-unavailable' ;;
            esac
        elif curl "$@"; then
            return 0
        else
            _taf_download_error=curl:$?
        fi
    elif taffish_command_exists wget; then
        if wget -q \
            --tries "$((TAFFISH_INSTALL_RETRY + 1))" \
            --timeout "$TAFFISH_INSTALL_CONNECT_TIMEOUT" \
            -O "$_taf_out" "$_taf_url"; then
            return 0
        else
            _taf_download_error=wget:$?
        fi
    else
        taffish_die "curl or wget is required for download"
    fi
    rm -f "$_taf_out" || taffish_die "failed to clean up partial download: $_taf_out"
    if [ -n "$TAFFISH_RAW_FALLBACK_URL" ]; then
        # Only network/HTTP failures qualify. Local I/O, TLS trust and
        # unrecognized downloader errors must not be treated as a missing asset.
        case "$_taf_download_error" in
            release-unavailable|curl:5|curl:6|curl:7|curl:16|curl:18|curl:22|curl:28|curl:52|curl:55|curl:56|curl:92|wget:4|wget:8) ;;
            *) taffish_die "download failed ($_taf_download_error): $_taf_url" ;;
        esac
    fi
    return 1
}

taffish_url_basename() {
    _taf_url_path=${1%%\?*}
    _taf_url_path=${_taf_url_path%%\#*}
    _taf_name=${_taf_url_path##*/}
    [ -n "$_taf_name" ] || taffish_die "can't infer asset name from URL: $1"
    printf '%s\n' "$_taf_name"
}

taffish_sha256_file() {
    # Filename-bearing output can escape backslashes with a leading '\'.
    if taffish_command_exists sha256sum; then
        _taf_digest=$(sha256sum < "$1") || return 1
    elif taffish_command_exists shasum; then
        _taf_digest=$(shasum -a 256 < "$1") || return 1
    else
        taffish_die "sha256sum or shasum is required for payload verification"
    fi
    _taf_digest=${_taf_digest%%[[:space:]]*}
    [ "${#_taf_digest}" -eq 64 ] || return 1
    case "$_taf_digest" in *[!0-9a-f]*) return 1 ;; esac
    printf '%s\n' "$_taf_digest"
}

taffish_manifest_hash() {
    _taf_manifest=$1
    _taf_asset=$2
    awk -v target="$_taf_asset" '
        NF >= 2 {
            hash = $1
            $1 = ""
            sub(/^[ \t]+/, "", $0)
            sub(/^\*/, "", $0)
            if ($0 == target) {
                count += 1
                value = hash
            }
        }
        END {
            if (count == 1) {
                print value
                exit 0
            }
            if (count > 1) exit 2
            exit 1
        }
    ' "$_taf_manifest"
}

taffish_expected_sha256() {
    _taf_manifest=$1
    _taf_asset=$2

    if _taf_expected=$(taffish_manifest_hash "$_taf_manifest" "$_taf_asset"); then
        :
    else
        _taf_status=$?
        if [ "$_taf_status" -eq 2 ]; then
            taffish_die "checksum manifest contains duplicate entries for $_taf_asset"
        fi
        taffish_die "checksum manifest has no entry for $_taf_asset"
    fi

    case "$_taf_expected" in
        *[!0-9A-Fa-f]*|'') taffish_die "invalid SHA256 value for $_taf_asset: $_taf_expected" ;;
    esac
    [ "${#_taf_expected}" -eq 64 ] || \
        taffish_die "invalid SHA256 length for $_taf_asset"

    taffish_to_lower "$_taf_expected"
}

taffish_check_sha256() {
    [ "$2" = "$3" ] || taffish_die "SHA256 mismatch for $1 (expected $2, got $3)"
    taffish_detail "verified SHA256: $1"
}

taffish_verify_sha256_entry() {
    _taf_expected=$(taffish_expected_sha256 "$1" "$2") || exit 1
    _taf_actual=$(taffish_sha256_file "$3") || exit 1
    taffish_check_sha256 "$2" "$_taf_expected" "$_taf_actual"
}

# Transport metadata is untrusted. Only canonical, sequential names are accepted;
# the reconstructed archive still goes through the existing signed full checksum.
taffish_download_archive_parts() (
    _taf_parts_url=$1
    _taf_parts_output=$2
    _taf_parts_manifest=$TMPDIR_INSTALL/archive.parts
    _taf_parts_rows=$TMPDIR_INSTALL/archive-parts-rows
    taffish_download_file "$_taf_parts_url.parts" "$_taf_parts_manifest"
    [ "$(wc -c < "$_taf_parts_manifest")" -le 16384 ] || \
        taffish_die 'archive part manifest is too large'
    LC_ALL=C awk -v archive="$TAFFISH_PLATFORM_ARCHIVE" '
        {
            hash=substr($0, 1, 64)
            name=substr($0, 67)
            suffix=sprintf("%c%c", 97+int((NR-1)/26), 97+(NR-1)%26)
            if (NR>64 || length(hash)!=64 || hash~/[^0-9a-f]/ ||
                substr($0, 65, 2)!="  " || name!=archive ".part-" suffix) exit 1
            print hash "  " name
        }
        END {if (NR==0) exit 1}
    ' "$_taf_parts_manifest" > "$_taf_parts_rows" || \
        taffish_die 'invalid archive part manifest (expected sequential parts aa onward, at most 64)'
    _taf_parts_count=$(awk 'END {print NR}' "$_taf_parts_rows")
    _taf_parts_index=0
    : > "$_taf_parts_output"
    while read -r _taf_parts_hash _taf_parts_name; do
        _taf_parts_index=$((_taf_parts_index + 1))
        _taf_parts_file=$TMPDIR_INSTALL/archive-part
        taffish_detail "downloading archive part $_taf_parts_index/$_taf_parts_count"
        taffish_download_file "${_taf_parts_url%/*}/$_taf_parts_name" "$_taf_parts_file"
        _taf_parts_size=$(wc -c < "$_taf_parts_file")
        if [ "$_taf_parts_size" -le 0 ] || [ "$_taf_parts_size" -gt 8388608 ]; then
            taffish_die "invalid archive part size: $_taf_parts_name"
        fi
        if [ "$_taf_parts_index" -lt "$_taf_parts_count" ] && [ "$_taf_parts_size" -ne 8388608 ]; then
            taffish_die "incomplete non-final archive part: $_taf_parts_name"
        fi
        _taf_parts_actual=$(taffish_sha256_file "$_taf_parts_file")
        [ "$_taf_parts_actual" = "$_taf_parts_hash" ] || \
            taffish_die "SHA256 mismatch for $_taf_parts_name (expected $_taf_parts_hash, got $_taf_parts_actual)"
        taffish_detail "verified SHA256: $_taf_parts_name"
        cat "$_taf_parts_file" >> "$_taf_parts_output" || taffish_die 'could not assemble platform archive'
        rm -f "$_taf_parts_file"
    done < "$_taf_parts_rows"
)

taffish_normalize_fingerprint() {
    printf '%s' "$1" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]'
}

taffish_prepare_gpg_key() {
    _taf_key=$1
    taffish_command_exists gpg || taffish_die "gpg is required for --verify gpg"
    taffish_command_exists gpgv || taffish_die "gpgv is required for --verify gpg"

    _taf_gnupg=$TMPDIR_INSTALL/gnupg
    rm -rf "$_taf_gnupg"
    mkdir -p "$_taf_gnupg" || taffish_die "failed to create isolated GPG directory"
    chmod 0700 "$_taf_gnupg" || taffish_die "failed to protect isolated GPG directory"

    _taf_key_info=$_taf_gnupg/key-info
    GNUPGHOME=$_taf_gnupg gpg --batch --no-autostart \
        --with-colons --import-options show-only --dry-run --import \
        "$_taf_key" >"$_taf_key_info" 2>/dev/null || \
        taffish_die "failed to inspect release verification key"
    _taf_primary_count=$(awk -F: '$1 == "pub" {count += 1} END {print count + 0}' \
        "$_taf_key_info")
    [ "$_taf_primary_count" -eq 1 ] || \
        taffish_die "release key material must contain exactly one primary key"
    _taf_actual_fingerprint=$(awk -F: '$1 == "fpr" {print $10; exit}' \
        "$_taf_key_info")
    _taf_actual_fingerprint=$(taffish_normalize_fingerprint "$_taf_actual_fingerprint")
    _taf_expected_fingerprint=$(taffish_normalize_fingerprint "$TAFFISH_RELEASE_KEY_FINGERPRINT")
    [ -n "$_taf_actual_fingerprint" ] || taffish_die "release key has no fingerprint"
    [ "$_taf_actual_fingerprint" = "$_taf_expected_fingerprint" ] || \
        taffish_die "release key fingerprint mismatch (expected $_taf_expected_fingerprint, got $_taf_actual_fingerprint)"

    _taf_keyring=$_taf_gnupg/release-key.gpg
    GNUPGHOME=$_taf_gnupg gpg --batch --no-autostart --yes --dearmor \
        --output "$_taf_keyring" "$_taf_key" >/dev/null 2>&1 || \
        taffish_die "failed to prepare isolated release verification keyring"
}

taffish_verify_manifest_signature() {
    _taf_gpgv_status=$(gpgv --status-fd 1 --keyring "$TMPDIR_INSTALL/gnupg/release-key.gpg" \
        "$2" "$1" 2>/dev/null) || \
        taffish_die "checksum manifest signature verification failed"
    _taf_validsig_count=$(printf '%s\n' "$_taf_gpgv_status" | \
        awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" {count += 1} END {print count + 0}')
    [ "$_taf_validsig_count" -eq 1 ] || \
        taffish_die "checksum manifest must have exactly one valid signature"
    _taf_signer_fingerprint=$(printf '%s\n' "$_taf_gpgv_status" | \
        awk '$1 == "[GNUPG:]" && $2 == "VALIDSIG" {print $NF; exit}')
    _taf_signer_fingerprint=$(taffish_normalize_fingerprint "$_taf_signer_fingerprint")
    [ "$_taf_signer_fingerprint" = "$TAFFISH_RELEASE_KEY_FINGERPRINT" ] || \
        taffish_die "checksum manifest signer fingerprint mismatch (expected $TAFFISH_RELEASE_KEY_FINGERPRINT, got $_taf_signer_fingerprint)"
    taffish_info "verified GPG signature: $TAFFISH_RELEASE_KEY_FINGERPRINT"
}

taffish_verify_gpg_manifest() {
    taffish_prepare_gpg_key "$3"
    taffish_verify_manifest_signature "$1" "$2"
}

taffish_official_raw_source_p() {
    [ -z "$TAFFISH_INSTALL_RAW_BASE_URL" ] || return 1
    [ -z "$TAF_URL" ] || return 1
    [ -z "$TAFFISH_URL" ] || return 1
    [ -z "$TAFFISH_MCP_URL" ] || return 1
    case "$TAFFISH_INSTALL_PROVIDER:$REPO" in
        github:taffish/taffish|gitee:taffish-org/taffish) return 0 ;;
        *) return 1 ;;
    esac
}

taffish_set_verification_material() {
    _taf_kind=$1
    _taf_explicit_file=$2
    _taf_explicit_url=$3
    _taf_default_path=$4
    _taf_out=$5
    TAFFISH_PREPARED_VERIFICATION_FILE=

    if [ -n "$_taf_explicit_file" ]; then
        [ -f "$_taf_explicit_file" ] || \
            taffish_die "$_taf_kind file does not exist: $_taf_explicit_file"
        cp "$_taf_explicit_file" "$_taf_out" || \
            taffish_die "failed to snapshot $_taf_kind: $_taf_explicit_file"
        TAFFISH_PREPARED_VERIFICATION_FILE=$_taf_out
        return 0
    fi
    if [ -n "$_taf_explicit_url" ]; then
        taffish_download_file "$_taf_explicit_url" "$_taf_out"
        TAFFISH_PREPARED_VERIFICATION_FILE=$_taf_out
        return 0
    fi

    _taf_url=$(taffish_raw_file_url "$_taf_default_path")
    if taffish_try_download_file "$_taf_url" "$_taf_out"; then
        TAFFISH_PREPARED_VERIFICATION_FILE=$_taf_out
        return 0
    fi
    return 1
}

taffish_prepare_remote_verification() {
    TAFFISH_VERIFY_MANIFEST=
    TAFFISH_VERIFY_SIGNATURE=
    TAFFISH_VERIFY_KEY=

    [ "$TAFFISH_INSTALL_VERIFY" != "none" ] || return 0

    _taf_try_defaults=0
    if taffish_official_raw_source_p || \
       { [ -z "$TAF_URL" ] && [ -z "$TAFFISH_URL" ] && [ -z "$TAFFISH_MCP_URL" ]; }; then
        _taf_try_defaults=1
    fi

    if [ -n "$CHECKSUM_FILE" ] || [ -n "$CHECKSUM_URL" ] || [ "$_taf_try_defaults" = "1" ]; then
        if taffish_set_verification_material \
            "checksum manifest" "$CHECKSUM_FILE" "$CHECKSUM_URL" \
            "target/SHA256SUMS" "$TMPDIR_INSTALL/SHA256SUMS"; then
            TAFFISH_VERIFY_MANIFEST=$TAFFISH_PREPARED_VERIFICATION_FILE
        elif taffish_official_raw_source_p || [ "$TAFFISH_INSTALL_VERIFY" != "auto" ]; then
            taffish_die "checksum manifest is unavailable for this source"
        fi
    elif [ "$TAFFISH_INSTALL_VERIFY" != "auto" ]; then
        taffish_die "verification mode $TAFFISH_INSTALL_VERIFY requires --checksum-file or --checksum-url for custom binary URLs"
    fi

    if [ -n "$TAFFISH_VERIFY_MANIFEST" ]; then
        if [ -n "$SIGNATURE_FILE" ] || [ -n "$SIGNATURE_URL" ] || \
           [ "$_taf_try_defaults" = "1" ]; then
            if taffish_set_verification_material \
                "checksum signature" "$SIGNATURE_FILE" "$SIGNATURE_URL" \
                "target/SHA256SUMS.asc" "$TMPDIR_INSTALL/SHA256SUMS.asc"; then
                TAFFISH_VERIFY_SIGNATURE=$TAFFISH_PREPARED_VERIFICATION_FILE
            fi
        fi
        if [ -n "$RELEASE_KEY_FILE" ] || [ -n "$RELEASE_KEY_URL" ] || \
           [ "$_taf_try_defaults" = "1" ]; then
            if taffish_set_verification_material \
                "release key" "$RELEASE_KEY_FILE" "$RELEASE_KEY_URL" \
                "target/TAFFISH-RELEASE-KEY.asc" "$TMPDIR_INSTALL/TAFFISH-RELEASE-KEY.asc"; then
                TAFFISH_VERIFY_KEY=$TAFFISH_PREPARED_VERIFICATION_FILE
            fi
        fi
    fi
}

taffish_prepare_stage_verification() {
    _taf_root=$1
    TAFFISH_VERIFY_MANIFEST=
    TAFFISH_VERIFY_SIGNATURE=
    TAFFISH_VERIFY_KEY=

    [ "$TAFFISH_INSTALL_VERIFY" != "none" ] || return 0

    if [ -n "$CHECKSUM_FILE" ]; then
        [ -f "$CHECKSUM_FILE" ] || \
            taffish_die "checksum manifest file does not exist: $CHECKSUM_FILE"
        cp "$CHECKSUM_FILE" "$TMPDIR_INSTALL/SHA256SUMS" || \
            taffish_die "failed to snapshot checksum manifest: $CHECKSUM_FILE"
        TAFFISH_VERIFY_MANIFEST=$TMPDIR_INSTALL/SHA256SUMS
    elif [ -n "$CHECKSUM_URL" ]; then
        taffish_download_file "$CHECKSUM_URL" "$TMPDIR_INSTALL/SHA256SUMS"
        TAFFISH_VERIFY_MANIFEST=$TMPDIR_INSTALL/SHA256SUMS
    elif [ -f "$_taf_root/target/SHA256SUMS" ]; then
        TAFFISH_VERIFY_MANIFEST=$_taf_root/target/SHA256SUMS
    elif [ -n "$TAFFISH_PLATFORM_ARCHIVE" ] || [ "$TAFFISH_INSTALL_VERIFY" != "auto" ]; then
        taffish_die "verification mode $TAFFISH_INSTALL_VERIFY requires a checksum manifest"
    fi

    if [ -n "$SIGNATURE_FILE" ]; then
        [ -f "$SIGNATURE_FILE" ] || \
            taffish_die "checksum signature file does not exist: $SIGNATURE_FILE"
        cp "$SIGNATURE_FILE" "$TMPDIR_INSTALL/SHA256SUMS.asc" || \
            taffish_die "failed to snapshot checksum signature: $SIGNATURE_FILE"
        TAFFISH_VERIFY_SIGNATURE=$TMPDIR_INSTALL/SHA256SUMS.asc
    elif [ -n "$SIGNATURE_URL" ]; then
        taffish_download_file "$SIGNATURE_URL" "$TMPDIR_INSTALL/SHA256SUMS.asc"
        TAFFISH_VERIFY_SIGNATURE=$TMPDIR_INSTALL/SHA256SUMS.asc
    elif [ -f "$_taf_root/target/SHA256SUMS.asc" ]; then
        TAFFISH_VERIFY_SIGNATURE=$_taf_root/target/SHA256SUMS.asc
    fi

    if [ -n "$RELEASE_KEY_FILE" ]; then
        [ -f "$RELEASE_KEY_FILE" ] || \
            taffish_die "release key file does not exist: $RELEASE_KEY_FILE"
        cp "$RELEASE_KEY_FILE" "$TMPDIR_INSTALL/TAFFISH-RELEASE-KEY.asc" || \
            taffish_die "failed to snapshot release key: $RELEASE_KEY_FILE"
        TAFFISH_VERIFY_KEY=$TMPDIR_INSTALL/TAFFISH-RELEASE-KEY.asc
    elif [ -n "$RELEASE_KEY_URL" ]; then
        taffish_download_file "$RELEASE_KEY_URL" "$TMPDIR_INSTALL/TAFFISH-RELEASE-KEY.asc"
        TAFFISH_VERIFY_KEY=$TMPDIR_INSTALL/TAFFISH-RELEASE-KEY.asc
    elif [ -f "$_taf_root/target/TAFFISH-RELEASE-KEY.asc" ]; then
        TAFFISH_VERIFY_KEY=$_taf_root/target/TAFFISH-RELEASE-KEY.asc
    fi
}

taffish_verify_payload() {
    _taf_manifest=$1
    _taf_signature=$2
    _taf_key=$3
    shift 3

    if [ "$TAFFISH_INSTALL_VERIFY" = "none" ]; then
        TAFFISH_INSTALL_VERIFICATION_LEVEL=none
        taffish_warn "payload verification disabled explicitly"
        return 0
    fi

    if [ -z "$_taf_manifest" ]; then
        if [ "$TAFFISH_INSTALL_VERIFY" = "auto" ]; then
            TAFFISH_INSTALL_VERIFICATION_LEVEL=none
            taffish_warn "no checksum manifest is available for this custom source; payload remains unverified"
            return 0
        fi
        taffish_die "verification mode $TAFFISH_INSTALL_VERIFY requires a checksum manifest"
    fi

    while [ "$#" -gt 0 ]; do
        [ "$#" -ge 2 ] || taffish_die "internal error: incomplete verification asset pair"
        taffish_verify_sha256_entry "$_taf_manifest" "$1" "$2"
        shift 2
    done
    TAFFISH_INSTALL_VERIFICATION_LEVEL=sha256

    if [ "$TAFFISH_INSTALL_VERIFY" = "gpg" ]; then
        [ -n "$_taf_signature" ] || taffish_die "--verify gpg requires a checksum signature"
        [ -n "$_taf_key" ] || taffish_die "--verify gpg requires a release key"
        taffish_verify_gpg_manifest "$_taf_manifest" "$_taf_signature" "$_taf_key"
        TAFFISH_INSTALL_VERIFICATION_LEVEL=gpg
    elif [ "$TAFFISH_INSTALL_VERIFY" = "auto" ] && \
         [ -n "$_taf_signature" ] && [ -n "$_taf_key" ] && \
         taffish_command_exists gpg && taffish_command_exists gpgv; then
        taffish_verify_gpg_manifest "$_taf_manifest" "$_taf_signature" "$_taf_key"
        TAFFISH_INSTALL_VERIFICATION_LEVEL=gpg
    fi
}

taffish_validate_archive() {
    _taf_archive=$1
    _taf_names=$TMPDIR_INSTALL/archive-names
    _taf_listing=$TMPDIR_INSTALL/archive-listing

    "$TAFFISH_ARCHIVE_TAR" "-t${2}f" "$_taf_archive" >"$_taf_names" || \
        taffish_die "failed to list archive: $_taf_archive"
    while IFS= read -r _taf_entry; do
        case "$_taf_entry" in
            /*|../*|*/../*|*/..|..)
                taffish_die "unsafe archive path: $_taf_entry"
                ;;
        esac
    done <"$_taf_names"

    "$TAFFISH_ARCHIVE_TAR" "-tv${2}f" "$_taf_archive" >"$_taf_listing" || \
        taffish_die "failed to inspect archive entry types: $_taf_archive"
    while IFS= read -r _taf_line; do
        _taf_type=$(printf '%s' "$_taf_line" | cut -c 1)
        case "$_taf_type" in
            -|d) ;;
            *) taffish_die "unsafe archive entry type: $_taf_line" ;;
        esac
    done <"$_taf_listing"
}

taffish_unpack_archive() {
    taffish_validate_archive "$1" "$3"
    mkdir -p "$2" || taffish_die "failed to create archive staging directory"
    "$TAFFISH_ARCHIVE_TAR" "-x${3}f" "$1" -C "$2" || taffish_die "failed to unpack archive: $1"
}

# Snapshot sidecars from the archive's own directory or URL before unpacking it.
taffish_archive_sidecar() {
    if [ -n "$ARCHIVE" ]; then
        _taf_sidecar="$(dirname "$ARCHIVE")/$1"
        [ -f "$_taf_sidecar" ] || return 1
        cp "$_taf_sidecar" "$TMPDIR_INSTALL/$1" || taffish_die "failed to snapshot $_taf_sidecar"
    else
        _taf_archive_url=${URL%%\?*}
        _taf_archive_url=${_taf_archive_url%%\#*}
        taffish_try_download_file "${_taf_archive_url%/*}/$1" "$TMPDIR_INSTALL/$1" || return 1
    fi
}

taffish_prepare_archive_verification() {
    TAFFISH_ARCHIVE_VERIFICATION=none
    TAFFISH_ARCHIVE_EXPECTED_SHA256=
    [ "$TAFFISH_INSTALL_VERIFY" != none ] || return 0
    if ! taffish_archive_sidecar ARCHIVE-SHA256SUMS; then
        if [ "$1" = release ]; then
            TAFFISH_RELEASE_MISSING='ARCHIVE-SHA256SUMS'
            return 0
        fi
        taffish_die "archive checksum manifest is unavailable"
    fi
    _taf_outer_manifest=$TMPDIR_INSTALL/ARCHIVE-SHA256SUMS
    TAFFISH_ARCHIVE_EXPECTED_SHA256=$(taffish_expected_sha256 "$_taf_outer_manifest" "$TAFFISH_PLATFORM_ARCHIVE") || exit 1
    TAFFISH_ARCHIVE_VERIFICATION=sha256
    [ "$TAFFISH_INSTALL_VERIFY" != sha256 ] || return 0

    _taf_outer_key=
    if [ -n "$RELEASE_KEY_FILE" ]; then
        cp "$RELEASE_KEY_FILE" "$TMPDIR_INSTALL/archive-key.asc" || taffish_die "failed to snapshot release key"
        _taf_outer_key=$TMPDIR_INSTALL/archive-key.asc
    elif [ -n "$RELEASE_KEY_URL" ]; then
        taffish_download_file "$RELEASE_KEY_URL" "$TMPDIR_INSTALL/archive-key.asc"
        _taf_outer_key=$TMPDIR_INSTALL/archive-key.asc
    fi
    _taf_auto_without_gpg=0
    if [ "$TAFFISH_INSTALL_VERIFY" = auto ] &&
       { ! taffish_command_exists gpg || ! taffish_command_exists gpgv; }; then
        # The official online route needs only the checksum and the package here.
        [ -z "$TAFFISH_RAW_FALLBACK_URL" ] || return 0
        _taf_auto_without_gpg=1
    fi
    if [ -z "$_taf_outer_key" ] && taffish_archive_sidecar TAFFISH-RELEASE-KEY.asc; then
        _taf_outer_key=$TMPDIR_INSTALL/TAFFISH-RELEASE-KEY.asc
    fi

    _taf_outer_sig=
    if taffish_archive_sidecar ARCHIVE-SHA256SUMS.asc; then
        _taf_outer_sig=$TMPDIR_INSTALL/ARCHIVE-SHA256SUMS.asc
    fi
    [ "$_taf_auto_without_gpg" = 0 ] || return 0
    if [ -n "$_taf_outer_key" ] && { [ -n "$_taf_outer_sig" ] || [ -n "$TAFFISH_RAW_FALLBACK_URL" ]; }; then
        taffish_prepare_gpg_key "$_taf_outer_key"
    fi
    if [ -n "$_taf_outer_key" ] && [ -n "$_taf_outer_sig" ]; then
        taffish_verify_manifest_signature "$_taf_outer_manifest" "$_taf_outer_sig"
        TAFFISH_ARCHIVE_VERIFICATION=gpg
    elif [ "$1" = release ]; then
        if [ -z "$_taf_outer_key" ]; then
            TAFFISH_RELEASE_MISSING='TAFFISH-RELEASE-KEY.asc'
        else
            TAFFISH_RELEASE_MISSING='ARCHIVE-SHA256SUMS.asc'
        fi
    elif [ "$TAFFISH_INSTALL_VERIFY" = gpg ]; then
        [ -n "$_taf_outer_sig" ] || taffish_die "--verify gpg requires a checksum signature"
        taffish_die "--verify gpg requires a release key"
    fi
}

taffish_check_archive_digest() {
    TAFFISH_ARCHIVE_SHA256=$(taffish_sha256_file "$1") || exit 1
    if [ -n "$TAFFISH_ARCHIVE_EXPECTED_SHA256" ]; then
        taffish_check_sha256 "$TAFFISH_PLATFORM_ARCHIVE" "$TAFFISH_ARCHIVE_EXPECTED_SHA256" "$TAFFISH_ARCHIVE_SHA256"
    fi
}

taffish_download_github_archive() {
    if [ "$TAFFISH_INSTALL_VERIFY" = gpg ]; then
        taffish_need_command gpg
        taffish_need_command gpgv
    fi
    for _taf_channel in release raw; do
        if [ "$_taf_channel" = raw ]; then
            taffish_warn "Release asset unavailable ($TAFFISH_RELEASE_MISSING); trying same-tag GitHub raw"
            URL=$TAFFISH_RAW_FALLBACK_URL
        fi
        TAFFISH_RELEASE_MISSING=
        taffish_prepare_archive_verification "$_taf_channel"
        # With a valid checksum entry, check the archive even if another
        # asset was unavailable. A confirmed mismatch always stops the install.
        if [ "$TAFFISH_RELEASE_MISSING" != ARCHIVE-SHA256SUMS ]; then
            taffish_detail "downloading $URL"
            if taffish_try_download_file "$URL" "$1"; then
                taffish_check_archive_digest "$1"
            elif [ "$_taf_channel" = release ]; then
                TAFFISH_RELEASE_MISSING=$TAFFISH_PLATFORM_ARCHIVE
            else
                taffish_die "download failed: $URL"
            fi
        fi
        if [ -z "$TAFFISH_RELEASE_MISSING" ]; then
            case "$_taf_channel" in
                release) taffish_info "platform package source: GitHub Release ($URL)" ;;
                raw) taffish_info "platform package source: GitHub raw ($URL)" ;;
            esac
            return 0
        fi
    done
}

taffish_download_file() {
    _taf_url=$1
    _taf_out=$2
    taffish_detail "downloading $_taf_url"
    taffish_try_download_file "$_taf_url" "$_taf_out" || \
        taffish_die "download failed: $_taf_url"
}

taffish_dirname() {
    dirname "$1"
}

taffish_detect_os() {
    case "$(uname -s 2>/dev/null || printf unknown)" in
        Linux)  printf '%s\n' "linux" ;;
        Darwin) printf '%s\n' "macos" ;;
        *)      taffish_die "unsupported OS: $(uname -s 2>/dev/null || printf unknown)" ;;
    esac
}

taffish_detect_arch() {
    _taf_os=$1
    _taf_machine=$(uname -m 2>/dev/null || printf unknown)
    case "$_taf_machine" in
        x86_64|amd64)
            printf '%s\n' "x86_64"
            ;;
        arm64|aarch64)
            if [ "$_taf_os" = "macos" ]; then
                printf '%s\n' "arm64"
            else
                printf '%s\n' "aarch64"
            fi
            ;;
        *)
            taffish_die "unsupported architecture: $_taf_machine"
            ;;
    esac
}

taffish_detect_target_os() {
    if [ -n "$TARGET_OS_OVERRIDE" ]; then
        taffish_normalize_target_os "$TARGET_OS_OVERRIDE"
        return 0
    fi
    case "$(uname -s 2>/dev/null || printf unknown)" in
        Linux)  printf '%s\n' "linux" ;;
        Darwin) printf '%s\n' "darwin" ;;
        *)      taffish_die "unsupported OS for target binaries: $(uname -s 2>/dev/null || printf unknown)" ;;
    esac
}

taffish_detect_target_arch() {
    if [ -n "$TARGET_ARCH_OVERRIDE" ]; then
        taffish_normalize_target_arch "$TARGET_ARCH_OVERRIDE"
        return 0
    fi
    _taf_machine=$(uname -m 2>/dev/null || printf unknown)
    case "$_taf_machine" in
        x86_64|amd64) printf '%s\n' "amd64" ;;
        arm64|aarch64) printf '%s\n' "arm64" ;;
        *) taffish_die "unsupported architecture for target binaries: $_taf_machine" ;;
    esac
}

taffish_target_os_aliases() {
    case "$1" in
        darwin) printf '%s\n' "darwin macos" ;;
        linux)  printf '%s\n' "linux" ;;
        *)      printf '%s\n' "$1" ;;
    esac
}

taffish_target_arch_aliases() {
    case "$1" in
        amd64) printf '%s\n' "amd64 x86_64" ;;
        arm64) printf '%s\n' "arm64 aarch64" ;;
        *)     printf '%s\n' "$1" ;;
    esac
}

taffish_last_glob_match() {
    _taf_pattern=$1
    _taf_last=
    # shellcheck disable=SC2086
    for _taf_path in $_taf_pattern; do
        [ -e "$_taf_path" ] || continue
        _taf_last=$_taf_path
    done
    [ -n "$_taf_last" ] || return 1
    printf '%s\n' "$_taf_last"
}

taffish_select_target_binary() {
    _taf_target_dir=$1
    _taf_name=$2

    [ -d "$_taf_target_dir" ] || return 1

    _taf_os=$(taffish_detect_target_os)
    _taf_arch=$(taffish_detect_target_arch)

    if [ -n "$TAFFISH_PLATFORM_ARCHIVE" ]; then
        _taf_path="$_taf_target_dir/$_taf_name-$_taf_os-$_taf_arch-$(taffish_version_plain)"
        [ -f "$_taf_path" ] || return 1
        printf '%s\n' "$_taf_path"
        return 0
    fi

    for _taf_os_alias in $(taffish_target_os_aliases "$_taf_os"); do
        for _taf_arch_alias in $(taffish_target_arch_aliases "$_taf_arch"); do
            if [ -f "$_taf_target_dir/$_taf_name-$_taf_os_alias-$_taf_arch_alias" ]; then
                printf '%s\n' "$_taf_target_dir/$_taf_name-$_taf_os_alias-$_taf_arch_alias"
                return 0
            fi
            _taf_match=$(taffish_last_glob_match "$_taf_target_dir/$_taf_name-$_taf_os_alias-$_taf_arch_alias-*") || _taf_match=
            if [ -n "$_taf_match" ]; then
                printf '%s\n' "$_taf_match"
                return 0
            fi
        done
    done

    if [ -f "$_taf_target_dir/$_taf_name" ]; then
        printf '%s\n' "$_taf_target_dir/$_taf_name"
        return 0
    fi

    return 1
}

taffish_home_dir() {
    if [ -n "${HOME:-}" ]; then
        printf '%s\n' "$HOME"
    else
        taffish_die "HOME is not set; use --taffish-home and --bin-dir explicitly"
    fi
}

taffish_default_user_home() {
    if [ -n "${TAFFISH_USER_HOME:-}" ]; then
        printf '%s\n' "$TAFFISH_USER_HOME"
    else
        printf '%s\n' "$(taffish_home_dir)/.local/share/taffish"
    fi
}

taffish_default_system_home() {
    if [ -n "${TAFFISH_SYSTEM_HOME:-}" ]; then
        printf '%s\n' "$TAFFISH_SYSTEM_HOME"
    else
        printf '%s\n' "/opt/taffish"
    fi
}

taffish_default_system_bin_dir() {
    if [ -n "${TAFFISH_SYSTEM_BIN_DIR:-}" ]; then
        printf '%s\n' "$TAFFISH_SYSTEM_BIN_DIR"
    else
        printf '%s\n' "/usr/local/bin"
    fi
}

taffish_current_uid() {
    if [ -x /usr/bin/id ]; then
        /usr/bin/id -u
    elif [ -x /bin/id ]; then
        /bin/id -u
    else
        id -u
    fi
}

taffish_root_user_p() {
    [ "$(taffish_current_uid 2>/dev/null || printf unknown)" = "0" ]
}

taffish_effective_sif_cache_policy() {
    _taf_policy=$TAFFISH_INSTALL_SIF_CACHE_POLICY
    if [ "$_taf_policy" = "auto" ]; then
        if [ "$TAFFISH_INSTALL_SCOPE" = "user" ]; then
            _taf_policy='private'
        else
            _taf_policy='admin'
        fi
    fi

    case "$_taf_policy:$TAFFISH_INSTALL_SCOPE" in
        private:user|admin:system|shared:system)
            printf '%s\n' "$_taf_policy"
            ;;
        private:system)
            taffish_die "SIF cache policy private is only valid with --user"
            ;;
        admin:user|shared:user)
            taffish_die "SIF cache policy $_taf_policy is only valid with --system"
            ;;
        *)
            taffish_die "invalid SIF cache policy/scope combination: $_taf_policy/$TAFFISH_INSTALL_SCOPE"
            ;;
    esac
}

taffish_preflight_scope() {
    if [ "$TAFFISH_INSTALL_SCOPE" = "system" ]; then
        if [ "$TAFFISH_INSTALL_DRY_RUN" != "1" ] && ! taffish_root_user_p; then
            taffish_die "--system requires root privileges; run the installer through sudo"
        fi
    elif taffish_root_user_p; then
        taffish_warn "installing user scope as root; this installs into root's user home. Use --system for all users."
    fi

    TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY=$(taffish_effective_sif_cache_policy)
    export TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY
    if [ "$TAFFISH_INSTALL_SCOPE" = system ]; then
        taffish_preflight_system_dirs
    fi
}

taffish_resolve_install_paths() {
    case "$TAFFISH_INSTALL_SCOPE" in
        user|system) ;;
        *) taffish_die "invalid install scope: $TAFFISH_INSTALL_SCOPE" ;;
    esac

    if [ -n "$TAFFISH_INSTALL_PREFIX" ]; then
        if [ -z "$TAFFISH_INSTALL_BIN_DIR" ]; then
            TAFFISH_INSTALL_BIN_DIR=$TAFFISH_INSTALL_PREFIX/bin
        fi
        if [ -z "$TAFFISH_INSTALL_HOME" ]; then
            TAFFISH_INSTALL_HOME=$TAFFISH_INSTALL_PREFIX/share/taffish
        fi
    fi

    if [ "$TAFFISH_INSTALL_SCOPE" = "user" ]; then
        if [ -z "$TAFFISH_INSTALL_BIN_DIR" ]; then
            TAFFISH_INSTALL_BIN_DIR=$(taffish_home_dir)/.local/bin
        fi
        if [ -z "$TAFFISH_INSTALL_HOME" ]; then
            TAFFISH_INSTALL_HOME=$(taffish_default_user_home)
        fi
    else
        if [ -z "$TAFFISH_INSTALL_BIN_DIR" ]; then
            TAFFISH_INSTALL_BIN_DIR=$(taffish_default_system_bin_dir)
        fi
        if [ -z "$TAFFISH_INSTALL_HOME" ]; then
            TAFFISH_INSTALL_HOME=$(taffish_default_system_home)
        fi
    fi

    export TAFFISH_INSTALL_BIN_DIR
    export TAFFISH_INSTALL_HOME
}

taffish_required_home_dirs() {
    cat <<'EOF'
apps
index
index/snapshots
images
images/sif
images/metadata
images/locks
images/tmp
bin
cache
cache/repos
cache/downloads
cache/build
logs
share
share/completions
share/completions/bash
share/completions/zsh
share/completions/fish
share/vim
share/vim/syntax
share/vim/ftdetect
EOF
}

taffish_directory_mode() {
    _taf_dir=$1
    if stat -c '%a' "$_taf_dir" >/dev/null 2>&1; then
        stat -c '%a' "$_taf_dir"
    elif stat -f '%Mp%Lp' "$_taf_dir" >/dev/null 2>&1; then
        stat -f '%Mp%Lp' "$_taf_dir"
    else
        return 1
    fi
}

# Group-restricted deployments and private staging prefixes are valid. Flag
# limited access before any writes, without changing administrator policy.
taffish_preflight_system_dir() {
    [ -d "$1" ] || return 0
    # Inspect the directory reached through a path alias, e.g. /tmp on macOS.
    _taf_access_mode=$(taffish_directory_mode "$1/.") || {
        taffish_warn "cannot verify system directory permissions: $1"
        return 0
    }
    case "$2:$_taf_access_mode" in
        parent:*[1357][1357]|shared:*[57][57]|root:*[57][57]) ;;
        parent:*) taffish_warn "system parent may block traversal by other users (mode $_taf_access_mode): $1" ;;
        *) taffish_warn "system directory may limit read or traversal by other users (mode $_taf_access_mode): $1" ;;
    esac
    case "$2:$_taf_access_mode" in
        root:*[2367]?|root:*[2367])
            taffish_warn "system directory allows group or other writes (mode $_taf_access_mode): $1" ;;
    esac
}

taffish_preflight_system_dirs() (
    _taf_seen=
    for _taf_path in "$TAFFISH_INSTALL_BIN_DIR" "$TAFFISH_INSTALL_HOME"; do
        case "$_taf_path" in /*) ;; *) _taf_path=$PWD/$_taf_path ;; esac
        taffish_preflight_system_dir "$_taf_path" root
        _taf_parent=${_taf_path%/*}
        while [ -n "$_taf_parent" ]; do
            # A prefix often shares most ancestors between bin and home.
            case "$_taf_seen" in "$_taf_parent"/*) break ;; esac
            taffish_preflight_system_dir "$_taf_parent" parent
            _taf_parent=${_taf_parent%/*}
        done
        _taf_seen=$_taf_path
    done
    taffish_required_home_dirs | while IFS= read -r _taf_dir; do
        case "$_taf_dir" in
            share) _taf_kind=root ;;
            images/sif)
                [ "$TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY" != shared ] || continue
                _taf_kind=shared ;;
            *) _taf_kind=shared ;;
        esac
        taffish_preflight_system_dir "$TAFFISH_INSTALL_HOME/$_taf_dir" "$_taf_kind"
    done
    taffish_preflight_system_dir "$TAFFISH_INSTALL_HOME/share/licenses" shared
)

taffish_apply_sif_cache_policy() {
    _taf_sif_dir=$TAFFISH_INSTALL_HOME/images/sif
    _taf_policy=$TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY

    case "$_taf_policy" in
        private)
            if [ "$TAFFISH_INSTALL_SIF_DIR_EXISTED" = "0" ]; then
                chmod 0700 "$_taf_sif_dir" || \
                    taffish_die "failed to set private SIF cache permissions: $_taf_sif_dir"
            fi
            ;;
        admin)
            if [ "$TAFFISH_INSTALL_SIF_DIR_EXISTED" = "0" ]; then
                chmod 0755 "$_taf_sif_dir" || \
                    taffish_die "failed to set administrator-managed SIF cache permissions: $_taf_sif_dir"
            fi
            ;;
        shared)
            chmod 1777 "$_taf_sif_dir" || \
                taffish_die "failed to set shared SIF cache permissions: $_taf_sif_dir"
            _taf_mode=$(taffish_directory_mode "$_taf_sif_dir" || true)
            [ "$_taf_mode" = "1777" ] || \
                taffish_die "shared SIF cache mode verification failed for $_taf_sif_dir (got: ${_taf_mode:-unknown})"
            taffish_warn "shared SIF cache enabled at $_taf_sif_dir (mode 1777); use only on a trusted multi-user host"
            ;;
        *)
            taffish_die "internal error: unresolved SIF cache policy: $_taf_policy"
            ;;
    esac
}

# All new system directories, including intermediate parents, must be
# accessible regardless of the caller's umask or the optional Skill.
# Keep the caller's umask for user installs and leave existing modes intact.
taffish_make_install_root() (
    if [ "$TAFFISH_INSTALL_SCOPE" = system ]; then
        umask 022 || exit 1
    fi
    mkdir -p "$1"
)

taffish_make_required_dirs() {
    if [ -d "$TAFFISH_INSTALL_HOME/images/sif" ]; then
        TAFFISH_INSTALL_SIF_DIR_EXISTED=1
    else
        TAFFISH_INSTALL_SIF_DIR_EXISTED=0
    fi
    taffish_make_install_root "$TAFFISH_INSTALL_BIN_DIR" || taffish_die "failed to create bin dir: $TAFFISH_INSTALL_BIN_DIR"
    taffish_make_install_root "$TAFFISH_INSTALL_HOME" || taffish_die "failed to create TAFFISH home: $TAFFISH_INSTALL_HOME"
    taffish_required_home_dirs | while IFS= read -r _taf_dir; do
        [ -n "$_taf_dir" ] || continue
        taffish_make_install_root "$TAFFISH_INSTALL_HOME/$_taf_dir" || exit 1
    done
    taffish_apply_sif_cache_policy
}

taffish_prepare_install_home() {
    taffish_make_install_root "$TAFFISH_INSTALL_HOME" || \
        taffish_die "failed to create TAFFISH home: $TAFFISH_INSTALL_HOME"
}

taffish_print_dry_run() {
    taffish_install_plan
    taffish_path_plan
    taffish_info "dry-run install plan"
    printf '  action            : %s\n' "$TAFFISH_ACTION"
    printf '  config            : %s %s (profile: %s)\n' "$TAFFISH_CONFIG_PLAN" "$TAFFISH_CONFIG_PATH" "${TAFFISH_INSTALL_CONFIG_PROFILE:-none}"
    printf '  doctor            : %s\n' "$(if [ "$TAFFISH_INSTALL_NO_DOCTOR" = 1 ]; then echo skip; else echo initialize; fi)"
    printf '  update            : %s\n' "$(if [ "$TAFFISH_INSTALL_NO_UPDATE" = 1 ]; then echo skip; else echo refresh; fi)"
    printf '  PATH              : %s\n' "$TAFFISH_PATH_PLAN"
    if [ "$TAFFISH_PATH_PLAN" = ensure ]; then printf '  shell profiles    : %s\n' "$TAFFISH_RC${TAFFISH_LOGIN_FILE:+ and $TAFFISH_LOGIN_FILE}"; fi
    printf '  scope             : %s\n' "$TAFFISH_INSTALL_SCOPE"
    printf '  bin dir           : %s\n' "$TAFFISH_INSTALL_BIN_DIR"
    printf '  TAFFISH home      : %s\n' "$TAFFISH_INSTALL_HOME"
    printf '  provider          : %s\n' "$TAFFISH_INSTALL_PROVIDER"
    printf '  source tag        : %s\n' "$(taffish_version_tag)"
    if [ -n "$TAFFISH_PLATFORM_ARCHIVE" ]; then
        printf '  platform package  : %s\n' "${ARCHIVE:-$URL}"
        if [ -n "$TAFFISH_RAW_FALLBACK_URL" ]; then
            printf '  raw fallback      : %s\n' "$TAFFISH_RAW_FALLBACK_URL"
        fi
    fi
    printf '  SIF cache policy  : %s\n' "$TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY"
    if [ -n "$TAFFISH_SKILL_SKIP" ]; then
        printf '  Skill             : skipped (%s)\n' "$TAFFISH_SKILL_SKIP"
    else
        taffish_preview_skill
    fi
    printf '  verification      : %s\n' "$TAFFISH_INSTALL_VERIFY"
    printf '  download retries  : %s\n' "$TAFFISH_INSTALL_RETRY"
    printf '  connect timeout   : %ss\n' "$TAFFISH_INSTALL_CONNECT_TIMEOUT"
    printf '  network           : disabled\n'
    printf '  filesystem writes : disabled\n'
}

taffish_install_file() {
    _taf_src=$1
    _taf_dst=$2
    _taf_mode=$3

    [ -f "$_taf_src" ] || taffish_die "source file does not exist: $_taf_src"
    taffish_make_install_root "$(taffish_dirname "$_taf_dst")" || taffish_die "failed to create parent directory for $_taf_dst"
    cp "$_taf_src" "$_taf_dst" || taffish_die "failed to copy $_taf_src to $_taf_dst"
    chmod "$_taf_mode" "$_taf_dst" || taffish_die "failed to chmod $_taf_mode $_taf_dst"
}

taffish_acquire_install_lock() {
    TAFFISH_INSTALL_LOCK_DIR=$TAFFISH_INSTALL_HOME/.installer.lock
    if mkdir "$TAFFISH_INSTALL_LOCK_DIR" 2>/dev/null; then
        TAFFISH_INSTALL_LOCK_HELD=1
        printf '%s\n' "$(taffish_current_uid):$$" > \
            "$TAFFISH_INSTALL_LOCK_DIR/owner" 2>/dev/null || true
        return 0
    fi
    taffish_die "another installer may be active for $TAFFISH_INSTALL_HOME; remove $TAFFISH_INSTALL_LOCK_DIR only after confirming that no installer is running"
}

taffish_release_install_lock() {
    [ "$TAFFISH_INSTALL_LOCK_HELD" = "1" ] || return 0
    rm -f "$TAFFISH_INSTALL_LOCK_DIR/owner"
    rmdir "$TAFFISH_INSTALL_LOCK_DIR" 2>/dev/null || true
    TAFFISH_INSTALL_LOCK_HELD=0
}

taffish_existing_command_p() {
    _taf_existing_path=$1
    _taf_existing_name=$2
    [ -f "$_taf_existing_path" ] || return 1
    [ ! -L "$_taf_existing_path" ] || return 1
    # An exact match also permits transactional repair of lost execute bits.
    cmp -s "$3" "$_taf_existing_path" && return 0
    _taf_previous=$TAFFISH_INSTALL_HOME/install-receipt.toml
    if [ -e "$_taf_previous" ] || [ -L "$_taf_previous" ]; then
        # Never run a substituted command to override a recorded digest.
        [ -f "$_taf_previous" ] && [ ! -L "$_taf_previous" ] ||
            taffish_die "refusing to replace non-regular install receipt: $_taf_previous"
        case "$_taf_existing_name" in
            taffish-mcp) _taf_key=taffish_mcp ;;
            *) _taf_key=$_taf_existing_name ;;
        esac
        _taf_existing_hash=$(taffish_sha256_file "$_taf_existing_path") || return 1
        awk -v key="${_taf_key}_sha256" -v digest="$_taf_existing_hash" -v scope="$TAFFISH_INSTALL_SCOPE" '
            $1 == "format_version" { formats++; valid = ($0 == "format_version = 1") }
            $1 == "scope" { scopes++; scoped = ($0 == "scope = \"" scope "\"") }
            $1 == key { hashes++; same = ($0 == key " = \"" digest "\"") }
            END { exit !(formats == 1 && valid && scopes == 1 && scoped && hashes == 1 && same) }
        ' "$_taf_previous"
        return $?
    fi
    # Legacy installations without receipts used a two-field version line.
    [ -x "$_taf_existing_path" ] || return 1
    _taf_existing_output=$("$_taf_existing_path" --version </dev/null 2>/dev/null) || return 1
    printf '%s\n' "$_taf_existing_output" | awk -v name="$_taf_existing_name" '
        NR == 1 && NF == 2 && $1 == name && $2 ~ /^[0-9]+[.][0-9]+[.][0-9]+(-[A-Za-z0-9.-]+)?([+][A-Za-z0-9.-]+)?$/ { ok = 1 }
        END { exit !ok }'
}

taffish_check_destination() {
    _taf_destination=$1
    _taf_name=$2
    if [ ! -e "$_taf_destination" ] && [ ! -L "$_taf_destination" ]; then
        return 0
    fi
    [ ! -d "$_taf_destination" ] || \
        taffish_die "refusing to replace directory at command path: $_taf_destination"
    if taffish_existing_command_p "$_taf_destination" "$_taf_name" "$3"; then
        return 0
    fi
    [ "$TAFFISH_INSTALL_FORCE" = "1" ] || \
        taffish_die "refusing to replace non-TAFFISH command: $_taf_destination (use --force only after checking the path)"
    [ -f "$_taf_destination" ] || [ -L "$_taf_destination" ] || \
        taffish_die "refusing to replace special file at command path: $_taf_destination"
    taffish_warn "forcing replacement of unrecognized command path: $_taf_destination"
}

taffish_smoke_candidate() {
    _taf_candidate=$1
    _taf_name=$2
    _taf_expected_version=$(taffish_version_plain)
    _taf_smoke_output=$("$_taf_candidate" --version </dev/null 2>&1) || \
        taffish_die "candidate smoke test failed: $_taf_name --version"
    _taf_smoke_first=$(printf '%s\n' "$_taf_smoke_output" | sed -n '1p')
    if [ -n "$TAFFISH_PLATFORM_ARCHIVE" ]; then
        printf '%s\n' "$_taf_smoke_first" | awk -v name="$_taf_name" -v ver="$_taf_expected_version" \
            'NF == 2 && $1 == name && $2 == ver { ok = 1 } END { exit !ok }' || \
            taffish_die "candidate version mismatch for $_taf_name (expected $_taf_expected_version, got: $_taf_smoke_first)"
        return 0
    fi
    case "$_taf_smoke_first" in
        "$_taf_name"*"$_taf_expected_version"*) ;;
        *)
            taffish_die "candidate version mismatch for $_taf_name (expected $_taf_expected_version, got: $_taf_smoke_first)"
            ;;
    esac
    taffish_detail "candidate smoke passed: $_taf_name $_taf_expected_version"
}

taffish_matching_command_p() {
    [ -f "$2" ] && [ ! -L "$2" ] && [ -x "$2" ] || return 1
    _taf_command_mode=$(taffish_directory_mode "$2") || return 1
    [ "${_taf_command_mode#0}" = 755 ] && cmp -s "$1" "$2"
}

taffish_rollback_binary_transaction() {
    [ "$TAFFISH_INSTALL_TRANSACTION_ACTIVE" = "1" ] || return 0
    taffish_warn "rolling back incomplete core binary installation"
    _taf_rollback_failed=0

    if [ "$TAFFISH_TX_RECEIPT_PLACED" = "1" ]; then
        if ! rm -f "$TAFFISH_INSTALL_RECEIPT_PATH"; then
            taffish_warn "rollback could not remove the incomplete install receipt: $TAFFISH_INSTALL_RECEIPT_PATH"
            _taf_rollback_failed=1
        fi
    fi
    if [ "$TAFFISH_TX_RECEIPT_BACKED_UP" = "1" ]; then
        if ! mv "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-install-receipt.toml" \
            "$TAFFISH_INSTALL_RECEIPT_PATH"; then
            taffish_warn "rollback could not restore the previous install receipt"
            _taf_rollback_failed=1
        fi
    fi

    if [ "$TAFFISH_TX_MCP_PLACED" = "1" ]; then
        if ! rm -f "$TAFFISH_INSTALL_BIN_DIR/taffish-mcp"; then
            taffish_warn "rollback could not remove the incomplete taffish-mcp binary"
            _taf_rollback_failed=1
        fi
    fi
    if [ "$TAFFISH_TX_MCP_BACKED_UP" = "1" ]; then
        if ! mv "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-taffish-mcp" \
            "$TAFFISH_INSTALL_BIN_DIR/taffish-mcp"; then
            taffish_warn "rollback could not restore the previous taffish-mcp binary"
            _taf_rollback_failed=1
        fi
    fi
    if [ "$TAFFISH_TX_TAFFISH_PLACED" = "1" ]; then
        if ! rm -f "$TAFFISH_INSTALL_BIN_DIR/taffish"; then
            taffish_warn "rollback could not remove the incomplete taffish binary"
            _taf_rollback_failed=1
        fi
    fi
    if [ "$TAFFISH_TX_TAFFISH_BACKED_UP" = "1" ]; then
        if ! mv "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-taffish" \
            "$TAFFISH_INSTALL_BIN_DIR/taffish"; then
            taffish_warn "rollback could not restore the previous taffish binary"
            _taf_rollback_failed=1
        fi
    fi
    if [ "$TAFFISH_TX_TAF_PLACED" = "1" ]; then
        if ! rm -f "$TAFFISH_INSTALL_BIN_DIR/taf"; then
            taffish_warn "rollback could not remove the incomplete taf binary"
            _taf_rollback_failed=1
        fi
    fi
    if [ "$TAFFISH_TX_TAF_BACKED_UP" = "1" ]; then
        if ! mv "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-taf" \
            "$TAFFISH_INSTALL_BIN_DIR/taf"; then
            taffish_warn "rollback could not restore the previous taf binary"
            _taf_rollback_failed=1
        fi
    fi

    TAFFISH_INSTALL_TRANSACTION_ACTIVE=0
    if [ "$_taf_rollback_failed" != "0" ]; then
        taffish_warn "rollback was incomplete; recovery files were retained at: $TAFFISH_INSTALL_TRANSACTION_DIR"
        taffish_warn "back up that directory and check the commands and receipt before retrying"
    elif ! rm -rf "$TAFFISH_INSTALL_TRANSACTION_DIR"; then
        taffish_warn "could not clean up transaction directory: $TAFFISH_INSTALL_TRANSACTION_DIR"
    else
        TAFFISH_INSTALL_TRANSACTION_DIR=
        taffish_info "core binary rollback completed; retry with the same scope and paths after fixing the reported error"
    fi
}

taffish_finalize_binary_transaction() {
    [ "$TAFFISH_INSTALL_TRANSACTION_ACTIVE" = "1" ] || return 0
    TAFFISH_INSTALL_TRANSACTION_ACTIVE=0
    if ! rm -rf "$TAFFISH_INSTALL_TRANSACTION_DIR"; then
        taffish_warn "installed binaries are committed, but transaction cleanup failed: $TAFFISH_INSTALL_TRANSACTION_DIR"
        return 0
    fi
    TAFFISH_INSTALL_TRANSACTION_DIR=
}

taffish_install_binaries_transactionally() {
    TAFFISH_TX_SRC_TAF=$1
    TAFFISH_TX_SRC_TAFFISH=$2
    TAFFISH_TX_SRC_MCP=${3:-}
    TAFFISH_TX_DST_TAF=$TAFFISH_INSTALL_BIN_DIR/taf
    TAFFISH_TX_DST_TAFFISH=$TAFFISH_INSTALL_BIN_DIR/taffish
    TAFFISH_TX_DST_MCP=$TAFFISH_INSTALL_BIN_DIR/taffish-mcp

    if taffish_matching_command_p "$TAFFISH_TX_SRC_TAF" "$TAFFISH_TX_DST_TAF" && \
       taffish_matching_command_p "$TAFFISH_TX_SRC_TAFFISH" "$TAFFISH_TX_DST_TAFFISH" && \
       { [ -z "$TAFFISH_TX_SRC_MCP" ] || \
         taffish_matching_command_p "$TAFFISH_TX_SRC_MCP" "$TAFFISH_TX_DST_MCP"; }; then
        taffish_smoke_candidate "$TAFFISH_TX_DST_TAF" taf
        taffish_smoke_candidate "$TAFFISH_TX_DST_TAFFISH" taffish
        if [ -n "$TAFFISH_TX_SRC_MCP" ]; then
            taffish_smoke_candidate "$TAFFISH_TX_DST_MCP" taffish-mcp
        fi
        TAFFISH_INSTALL_BINARY_ACTION=unchanged
        taffish_info "core binaries already match the requested release"
        return 0
    fi

    taffish_check_destination "$TAFFISH_TX_DST_TAF" taf "$TAFFISH_TX_SRC_TAF"
    taffish_check_destination "$TAFFISH_TX_DST_TAFFISH" taffish "$TAFFISH_TX_SRC_TAFFISH"
    if [ -n "$TAFFISH_TX_SRC_MCP" ]; then
        taffish_check_destination "$TAFFISH_TX_DST_MCP" taffish-mcp "$TAFFISH_TX_SRC_MCP"
    fi

    # Track staging failures too. Nothing is backed up or replaced until all probes pass.
    TAFFISH_TX_TAF_PLACED=0
    TAFFISH_TX_TAFFISH_PLACED=0
    TAFFISH_TX_MCP_PLACED=0
    TAFFISH_TX_TAF_BACKED_UP=0
    TAFFISH_TX_TAFFISH_BACKED_UP=0
    TAFFISH_TX_MCP_BACKED_UP=0
    TAFFISH_TX_RECEIPT_PLACED=0
    TAFFISH_TX_RECEIPT_BACKED_UP=0
    TAFFISH_INSTALL_TRANSACTION_DIR=$(mktemp -d \
        "$TAFFISH_INSTALL_BIN_DIR/.taffish-install.XXXXXX") || \
        taffish_die "failed to create transaction directory in $TAFFISH_INSTALL_BIN_DIR"
    TAFFISH_INSTALL_TRANSACTION_ACTIVE=1

    cp "$TAFFISH_TX_SRC_TAF" "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taf" || \
        taffish_die "failed to stage taf binary"
    cp "$TAFFISH_TX_SRC_TAFFISH" "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish" || \
        taffish_die "failed to stage taffish binary"
    chmod 0755 "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taf" \
        "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish" || \
        taffish_die "failed to mark staged core binaries executable"
    if [ -n "$TAFFISH_TX_SRC_MCP" ]; then
        cp "$TAFFISH_TX_SRC_MCP" "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish-mcp" || \
            taffish_die "failed to stage taffish-mcp binary"
        chmod 0755 "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish-mcp" || \
            taffish_die "failed to mark staged taffish-mcp executable"
    fi

    taffish_smoke_candidate "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taf" taf
    taffish_smoke_candidate "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish" taffish
    if [ -n "$TAFFISH_TX_SRC_MCP" ]; then
        taffish_smoke_candidate "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish-mcp" taffish-mcp
    fi

    TAFFISH_INSTALL_RECEIPT_PATH=$TAFFISH_INSTALL_HOME/install-receipt.toml
    if [ -e "$TAFFISH_INSTALL_RECEIPT_PATH" ] || [ -L "$TAFFISH_INSTALL_RECEIPT_PATH" ]; then
        if [ ! -f "$TAFFISH_INSTALL_RECEIPT_PATH" ] || [ -L "$TAFFISH_INSTALL_RECEIPT_PATH" ]; then
            taffish_die "refusing to replace non-regular install receipt: $TAFFISH_INSTALL_RECEIPT_PATH"
        fi
        cp "$TAFFISH_INSTALL_RECEIPT_PATH" \
            "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-install-receipt.toml" || \
            taffish_die "failed to back up existing install receipt"
        TAFFISH_TX_RECEIPT_BACKED_UP=1
    fi

    if [ -e "$TAFFISH_TX_DST_TAF" ] || [ -L "$TAFFISH_TX_DST_TAF" ]; then
        mv "$TAFFISH_TX_DST_TAF" "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-taf" || \
            taffish_die "failed to back up existing taf binary"
        TAFFISH_TX_TAF_BACKED_UP=1
    fi
    if [ -e "$TAFFISH_TX_DST_TAFFISH" ] || [ -L "$TAFFISH_TX_DST_TAFFISH" ]; then
        mv "$TAFFISH_TX_DST_TAFFISH" "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-taffish" || \
            taffish_die "failed to back up existing taffish binary"
        TAFFISH_TX_TAFFISH_BACKED_UP=1
    fi
    if [ -n "$TAFFISH_TX_SRC_MCP" ] && \
       { [ -e "$TAFFISH_TX_DST_MCP" ] || [ -L "$TAFFISH_TX_DST_MCP" ]; }; then
        mv "$TAFFISH_TX_DST_MCP" "$TAFFISH_INSTALL_TRANSACTION_DIR/backup-taffish-mcp" || \
            taffish_die "failed to back up existing taffish-mcp binary"
        TAFFISH_TX_MCP_BACKED_UP=1
    fi

    mv "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taf" "$TAFFISH_TX_DST_TAF" || \
        taffish_die "failed to install taf binary"
    TAFFISH_TX_TAF_PLACED=1
    mv "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish" "$TAFFISH_TX_DST_TAFFISH" || \
        taffish_die "failed to install taffish binary"
    TAFFISH_TX_TAFFISH_PLACED=1
    if [ -n "$TAFFISH_TX_SRC_MCP" ]; then
        mv "$TAFFISH_INSTALL_TRANSACTION_DIR/new-taffish-mcp" "$TAFFISH_TX_DST_MCP" || \
            taffish_die "failed to install taffish-mcp binary"
        TAFFISH_TX_MCP_PLACED=1
    fi

    TAFFISH_INSTALL_BINARY_ACTION=installed
}

# Installed resources are taken only from the verified platform archive.
# The standalone installer carries the same allowlist as the packager.
taffish_skill_files() {
    cat <<'SKILL_FILES'
0644 SKILL.md
0644 agents/openai.yaml
0644 assets/handoff.md
0644 references/analysis.md
0644 references/apps.md
0644 references/environments.md
0644 references/hub.md
0644 references/local.md
0644 references/mcp.md
0644 references/reproducibility.md
0644 references/workflows.md
0755 scripts/compare-rows.sh
0755 scripts/hub-path.sh
0755 scripts/mcp.sh
SKILL_FILES
}

taffish_skill_plan() {
    if [ -z "$TAFFISH_PLATFORM_ARCHIVE" ] || ! taffish_skill_version_p; then
        TAFFISH_SKILL_SKIP="no bundled Skill for this source or version"
    elif [ "$TAFFISH_INSTALL_VERIFY" = none ]; then
        TAFFISH_SKILL_SKIP="verification disabled"
    elif [ "$TAFFISH_INSTALL_SCOPE" = user ] && taffish_root_user_p; then
        TAFFISH_SKILL_SKIP="root user scope"
    fi
    if [ -n "$TAFFISH_SKILL_SKIP" ] && [ "$TAFFISH_SKILL_CHOICE" = yes ]; then
        taffish_die "cannot install Skill: $TAFFISH_SKILL_SKIP"
    fi
    if [ -z "$TAFFISH_SKILL_LINKS" ]; then
        TAFFISH_SKILL_LINKS=all
        if [ "$TAFFISH_SKILL_CUSTOM" = 1 ] && [ "$TAFFISH_SKILL_CHOICE" != yes ]; then
            TAFFISH_SKILL_LINKS=none
        fi
    fi
    if [ "$TAFFISH_SKILL_CHOICE" = no ]; then
        TAFFISH_SKILL_SKIP="disabled by --no-skill"
    elif [ "$TAFFISH_SKILL_CHOICE" = auto ] && [ -f "$TAFFISH_INSTALL_HOME/.skill-disabled" ]; then
        TAFFISH_SKILL_SKIP="disabled previously; use --with-skill to enable"
    fi
}

# Pass a fixed base, client directory and suffix. Never scan accounts or run clients.
taffish_skill_targets() {
    [ "$TAFFISH_SKILL_LINKS" != none ] || return 0
    if [ "$TAFFISH_INSTALL_SCOPE" = user ]; then
        "$1" "${HOME:-}" .agents skills
        "$1" "${HOME:-}" .claude skills
    else
        "$1" "$TAFFISH_SKILL_ETC" agents skills
        "$1" "$TAFFISH_SKILL_ETC" codex skills
        if [ "$(taffish_detect_target_os)" = darwin ]; then
            "$1" "$TAFFISH_SKILL_LIBRARY" ClaudeCode .claude/skills
            "$1" "$TAFFISH_SKILL_LIBRARY" opencode skills
        else
            "$1" "$TAFFISH_SKILL_ETC" claude-code .claude/skills
            "$1" "$TAFFISH_SKILL_ETC" opencode skills
        fi
    fi
}

taffish_skill_target_selected() {
    [ "$TAFFISH_SKILL_LINKS" = all ] || [ "$2" = .agents ] || [ "$2" = agents ] || [ -d "$1/$2" ]
}

taffish_preview_skill() {
    TAFFISH_SKILL_HOME=$TAFFISH_INSTALL_HOME
    if [ -d "$TAFFISH_SKILL_HOME" ]; then
        TAFFISH_SKILL_HOME=$(CDPATH='' cd -P "$TAFFISH_SKILL_HOME" && pwd -P) || exit 1
    fi
    TAFFISH_SKILL_UID=$(taffish_current_uid) || exit 1
    TAFFISH_SKILL_ROOT=$TAFFISH_SKILL_HOME/share/skills
    TAFFISH_SKILL_RECORD=$TAFFISH_SKILL_HOME/.skill-install-record
    if [ "$TAFFISH_INSTALL_SCOPE" = system ] && ! taffish_root_user_p; then
        # A system install runs as root even when an ordinary user previews it.
        TAFFISH_SKILL_UID=0
        if [ -f "$TAFFISH_SKILL_RECORD" ] && [ ! -r "$TAFFISH_SKILL_RECORD" ]; then
            taffish_warn "cannot preview managed Skill links without administrator access to $TAFFISH_SKILL_RECORD"
            return 0
        fi
    fi
    if ! taffish_skill_previous >/dev/null; then
        printf '  Skill (conflict)  : preserving %s, skipping links\n' "$TAFFISH_SKILL_ROOT"
        return 0
    fi
    printf '  Skill (planned)   : %s/%s\n' "$TAFFISH_SKILL_ROOT" "$TAFFISH_SKILL_NAME"
    printf '  Skill links       : %s\n' "$TAFFISH_SKILL_LINKS"
    taffish_skill_targets taffish_try_skill_link
}

taffish_check_skill_payload() {
    [ -n "$TAFFISH_PLATFORM_ARCHIVE" ] && taffish_skill_version_p || return 0
    [ "$TAFFISH_INSTALL_VERIFY" != none ] || return 0
    case "$TAFFISH_ARCHIVE_VERIFICATION:$TAFFISH_INSTALL_VERIFICATION_LEVEL" in
        sha256:sha256|sha256:gpg|gpg:sha256|gpg:gpg) ;;
        *) taffish_die "Skill requires archive and program verification" ;;
    esac
    TAFFISH_SKILL_SOURCE=$1/skills/$TAFFISH_SKILL_NAME
    taffish_skill_files > "$TMPDIR_INSTALL/skill-files"
    # Check the archive before an optional share override can replace its listing.
    awk -v prefix="skills/$TAFFISH_SKILL_NAME/" '
        NR==FNR {expected[prefix $2]=1; next}
        /^skills\// && !/\/$/ { if (!($0 in expected) || seen[$0]++) exit 1 }
        END {for (file in expected) if (!seen[file]) exit 1}
    ' "$TMPDIR_INSTALL/skill-files" "$TMPDIR_INSTALL/archive-names" ||
        taffish_die "missing, duplicate or unexpected Skill file in platform package"
    while read -r _skill_mode _skill_path; do
        _skill_src=$TAFFISH_SKILL_SOURCE/$_skill_path
        [ -f "$_skill_src" ] && [ ! -L "$_skill_src" ] && [ -s "$_skill_src" ] ||
            taffish_die "invalid Skill file: $_skill_path"
    done < "$TMPDIR_INSTALL/skill-files"
}

# Each shared path must stay under the control of the installer account.
# Resolve the trusted base (/etc on macOS is itself a symlink) before descent.
taffish_skill_safe_dir() {
    [ -d "$1" ] && [ ! -L "$1" ] || return 1
    _s_stat=$(stat -c '%u %a' "$1" 2>/dev/null || stat -f '%u %Mp%Lp' "$1") || return 1
    [ "${_s_stat%% *}" = "$TAFFISH_SKILL_UID" ] || return 1
    case "${_s_stat#* }" in
        *[2367]) return 1 ;;
        *[2367]?) [ "$TAFFISH_INSTALL_SCOPE" = user ] || return 1 ;;
    esac
    if [ "$TAFFISH_INSTALL_SCOPE" = system ]; then
        case "${_s_stat#* }" in
            *[15]) ;;
            *) taffish_warn "system Skill directory is not traversable by ordinary users: $1"; return 1 ;;
        esac
    fi
}

# Check the complete set, not just SKILL.md. Never follow a substituted link.
taffish_skill_snapshot() (
    cd -P "$1" || exit 1
    printf '%s\n' "taffish-skill-v1 $TAFFISH_INSTALL_SCOPE" "$TAFFISH_SKILL_HOME"
    set -- .taffish-local
    [ -f "$1" ] && [ ! -L "$1" ] || exit 1
    _s_binding_mode=$(taffish_directory_mode "$1") || exit 1
    printf '%s %s\n' "$_s_binding_mode" "$1"
    taffish_skill_safe_dir . || exit 1
    printf '%s .\n' "${_s_stat#* }"
    if [ ! -e "$TAFFISH_SKILL_NAME" ] && [ ! -L "$TAFFISH_SKILL_NAME" ]; then
        # An explicit restore may replace a lone, unchanged managed binding.
        [ "$TAFFISH_SKILL_CHOICE" = yes ] || exit 1
        _s_entries=$(find . -print) || exit 1
        [ "$_s_entries" = "$(printf '.\n./.taffish-local')" ] || exit 1
        _s_digest=$(taffish_sha256_file "$1") || exit 1
        printf '%s  .taffish-local\n' "$_s_digest"
        exit 0
    fi
    for _s_d in "$TAFFISH_SKILL_NAME" "$TAFFISH_SKILL_NAME"/agents "$TAFFISH_SKILL_NAME"/assets \
        "$TAFFISH_SKILL_NAME"/references "$TAFFISH_SKILL_NAME"/scripts; do
        taffish_skill_safe_dir "$_s_d" || exit 1
        printf '%s %s\n' "${_s_stat#* }" "$_s_d"
    done
    while read -r _s_mode _s_path; do
        _s_file=$TAFFISH_SKILL_NAME/$_s_path
        [ -f "$_s_file" ] && [ ! -L "$_s_file" ] || exit 1
        _s_actual=$(taffish_directory_mode "$_s_file") || exit 1
        [ "${_s_actual#0}" = "${_s_mode#0}" ] || exit 1
        set -- "$@" "$_s_file"
    done <<EOF
$(taffish_skill_files)
EOF
    _s_entries=$(find . -print) || exit 1
    # Six directories above plus all regular files. Extra entries are user data.
    [ "$(printf '%s\n' "$_s_entries" | wc -l)" -eq "$(( $# + 6 ))" ] || exit 1
    if taffish_command_exists sha256sum; then sha256sum "$@"; else shasum -a 256 "$@"; fi
)

# Use the same read-only inventory for preview and for the transaction.
taffish_skill_previous() (
    if [ ! -e "$TAFFISH_SKILL_RECORD" ] && [ ! -L "$TAFFISH_SKILL_RECORD" ]; then
        [ ! -e "$TAFFISH_SKILL_ROOT" ] && [ ! -L "$TAFFISH_SKILL_ROOT" ]
        exit $?
    fi
    [ -f "$TAFFISH_SKILL_RECORD" ] && [ ! -L "$TAFFISH_SKILL_RECORD" ] || exit 2
    [ ! -L "$TAFFISH_SKILL_ROOT" ] || exit 2
    if [ ! -e "$TAFFISH_SKILL_ROOT" ]; then
        [ "$TAFFISH_SKILL_CHOICE" = yes ] || exit 2
        [ "$(sed -n '1,2p' "$TAFFISH_SKILL_RECORD")" = "$(printf '%s\n%s' "taffish-skill-v1 $TAFFISH_INSTALL_SCOPE" "$TAFFISH_SKILL_HOME")" ] || exit 2
        exit 0
    fi
    [ -d "$TAFFISH_SKILL_ROOT" ] || exit 2
    _s_actual=$(taffish_skill_snapshot "$TAFFISH_SKILL_ROOT") || exit 2
    if [ ! -d "$TAFFISH_SKILL_ROOT/$TAFFISH_SKILL_NAME" ]; then
        _s_previous=$(awk 'NR <= 4 || (NF == 2 && length($1) == 64 && $2 == ".taffish-local")' "$TAFFISH_SKILL_RECORD") || exit 2
    else
        _s_previous=$(sed '/^link /d' "$TAFFISH_SKILL_RECORD") || exit 2
    fi
    [ "$_s_actual" = "$_s_previous" ] || exit 2
    printf '%s\n' "$_s_actual"
)

# Keep the directory and its local binding together. The record is the commit point.
taffish_skill_entity() (
    umask 022
    _s_work=$(mktemp -d "$TAFFISH_SKILL_HOME/share/.skill-tx.XXXXXXXX") || exit 1
    _s_new=$_s_work/new
    _s_old=$_s_work/old
    _s_swap=no
    _s_status=installed
    # Invoked indirectly by the EXIT trap below.
    # shellcheck disable=SC2329
    _s_finish() {
        trap - EXIT INT TERM HUP
        if [ "$_s_swap" = yes ] && [ -f "$_s_work/record" ]; then
            if [ ! -d "$_s_new" ]; then
                mv "$TAFFISH_SKILL_ROOT" "$_s_new" || return 1
            fi
            if [ -d "$_s_old" ]; then
                mv "$_s_old" "$TAFFISH_SKILL_ROOT" || return 1
            fi
        fi
        rm -rf "$_s_work"
    }
    trap '_s_finish || taffish_warn "check Skill backup at $_s_work"' EXIT
    trap 'exit 1' INT TERM HUP

    taffish_skill_previous > "$_s_work/before" || exit 2
    if [ -s "$_s_work/before" ]; then _s_status=updated; fi

    mkdir "$_s_new" || exit 1
    while read -r _s_mode _s_path; do
        taffish_install_file "$TAFFISH_SKILL_SOURCE/$_s_path" "$_s_new/$TAFFISH_SKILL_NAME/$_s_path" "$_s_mode"
    done < "$TMPDIR_INSTALL/skill-files"
    printf '%s\n' taffish-skill-v1 "$TAFFISH_INSTALL_SCOPE" "$TAFFISH_SKILL_BIN/taffish-mcp" \
        "$TAFFISH_SKILL_HOME" > "$_s_new/.taffish-local" || exit 1
    if [ "$TAFFISH_INSTALL_SCOPE" = user ]; then
        chmod 0600 "$_s_new/.taffish-local" || exit 1
    fi
    taffish_skill_snapshot "$_s_new" > "$_s_work/record" || exit 1
    if [ "$_s_status" = updated ] && cmp -s "$_s_work/record" "$_s_work/before"; then
        printf 'unchanged\n'
        exit 0
    fi
    if [ -f "$TAFFISH_SKILL_RECORD" ]; then
        sed -n '/^link /p' "$TAFFISH_SKILL_RECORD" >> "$_s_work/record" || exit 1
    fi
    chmod 0600 "$_s_work/record" || exit 1
    _s_swap=yes
    if [ "$_s_status" = updated ]; then mv "$TAFFISH_SKILL_ROOT" "$_s_old" || exit 1; fi
    mv "$_s_new" "$TAFFISH_SKILL_ROOT" || exit 1
    mv -f "$_s_work/record" "$TAFFISH_SKILL_RECORD" || exit 1
    printf '%s\n' "$_s_status"
)

taffish_skill_link() (
    umask 022
    case "$1" in *[[:cntrl:]]*) exit 2 ;; esac
    case "$1" in /*) ;; *) exit 2 ;; esac
    _s_base=$(CDPATH='' cd -P "$1" && pwd -P) || exit 2
    [ "$1" -ef "$_s_base" ] || exit 2
    if [ "$TAFFISH_INSTALL_SCOPE" = system ]; then
        taffish_skill_safe_dir "$_s_base" || exit 2
    fi
    _s_origin=$_s_base
    _s_link=$_s_base/$2/$3/$TAFFISH_SKILL_NAME
    # Only descend through ordinary directories, one component at a time.
    _s_client=$2
    if [ "$3" = skills ]; then set -- "$2" skills; else set -- "$2" .claude skills; fi
    for _s_part do
        _s_base=$_s_base/$_s_part
        if [ -e "$_s_base" ] || [ -L "$_s_base" ]; then
            taffish_skill_safe_dir "$_s_base" || exit 2
        fi
    done
    if [ -e "$_s_base/taffish" ] || [ -L "$_s_base/taffish" ]; then
        taffish_warn "existing legacy Skill left unchanged: $_s_base/taffish (check for duplicate entries)"
    fi
    if [ "$TAFFISH_SKILL_CHOICE" != yes ] && [ -f "$TAFFISH_SKILL_RECORD" ] &&
       grep -Fqx "link $_s_client" "$TAFFISH_SKILL_RECORD" &&
       [ ! -e "$_s_link" ] && [ ! -L "$_s_link" ]; then
        taffish_warn "Skill link previously removed: $_s_link (use --with-skill to restore)"
        exit 3
    fi
    _s_target=$TAFFISH_SKILL_ROOT/$TAFFISH_SKILL_NAME
    if [ "$TAFFISH_INSTALL_DRY_RUN" = 1 ]; then
        if [ -L "$_s_link" ]; then
            [ "$(readlink "$_s_link")" = "$_s_target" ] || exit 2
        elif [ -e "$_s_link" ]; then
            exit 2
        fi
        printf '  Skill link (plan) : %s\n' "$_s_link"
        exit 0
    fi
    _s_base=$_s_origin
    for _s_part do
        _s_base=$_s_base/$_s_part
        if [ ! -e "$_s_base" ]; then mkdir "$_s_base" || exit 2; fi
        taffish_skill_safe_dir "$_s_base" || exit 2
    done
    _s_lock=$_s_base/.$TAFFISH_SKILL_NAME.lock
    mkdir "$_s_lock" || exit 2
    trap 'rmdir "$_s_lock" 2>/dev/null || :' EXIT
    trap 'exit 1' INT TERM HUP
    if [ -L "$_s_link" ]; then
        [ "$(readlink "$_s_link")" = "$_s_target" ] || exit 2
    elif [ -e "$_s_link" ]; then
        exit 2
    else
        ln -s "$_s_target" "$_s_link" || exit 2
        if ! grep -Fqx "link $_s_client" "$TAFFISH_SKILL_RECORD"; then
            printf 'link %s\n' "$_s_client" >> "$TAFFISH_SKILL_RECORD" || exit 1
        fi
    fi
    taffish_detail "Skill link: $_s_link"
)

taffish_try_skill_link() {
    taffish_skill_target_selected "$@" || return 0
    TAFFISH_SKILL_SELECTED=$((TAFFISH_SKILL_SELECTED + 1))
    if taffish_skill_link "$@"; then
        TAFFISH_SKILL_LINKED=$((TAFFISH_SKILL_LINKED + 1))
    elif [ "$?" != 3 ]; then
        TAFFISH_SKILL_PROBLEM=1
        taffish_warn "Skill link conflict or inaccessible directory: $1/$2/$3/$TAFFISH_SKILL_NAME"
    fi
}

taffish_install_skill() {
    _s_disabled=$TAFFISH_INSTALL_HOME/.skill-disabled
    if [ "$TAFFISH_SKILL_CHOICE" = no ]; then
        if [ ! -e "$_s_disabled" ] && [ ! -L "$_s_disabled" ]; then
            (umask 077; set -C; printf '%s\n' taffish-skill-v1 > "$_s_disabled") ||
                taffish_warn "could not save --no-skill preference"
        fi
        return 0
    fi
    [ -z "$TAFFISH_SKILL_SKIP" ] || return 0
    case "$TAFFISH_INSTALL_HOME$TAFFISH_INSTALL_BIN_DIR" in *[[:cntrl:]]*) return 1 ;; esac
    TAFFISH_SKILL_HOME=$(CDPATH='' cd -P "$TAFFISH_INSTALL_HOME" && pwd -P) || return 1
    TAFFISH_SKILL_BIN=$(CDPATH='' cd -P "$TAFFISH_INSTALL_BIN_DIR" && pwd -P) || return 1
    [ "$TAFFISH_SKILL_HOME" -ef "$TAFFISH_INSTALL_HOME" ] && [ "$TAFFISH_SKILL_BIN" -ef "$TAFFISH_INSTALL_BIN_DIR" ] || return 1
    TAFFISH_SKILL_UID=$(taffish_current_uid) || return 1
    TAFFISH_SKILL_ROOT=$TAFFISH_SKILL_HOME/share/skills
    TAFFISH_SKILL_RECORD=$TAFFISH_SKILL_HOME/.skill-install-record
    case "$TAFFISH_SKILL_HOME$TAFFISH_SKILL_BIN" in *[[:cntrl:]]*) return 1 ;; esac
    taffish_skill_safe_dir "$TAFFISH_SKILL_HOME" && taffish_skill_safe_dir "$TAFFISH_SKILL_HOME/share" || return 1
    if [ "$TAFFISH_INSTALL_SCOPE" = system ]; then
        taffish_skill_safe_dir "$TAFFISH_SKILL_BIN" || return 1
    fi
    _s_server=$TAFFISH_SKILL_BIN/taffish-mcp
    [ -f "$_s_server" ] && [ -x "$_s_server" ] && [ ! -L "$_s_server" ] || return 1
    if TAFFISH_SKILL_STATUS=$(taffish_skill_entity); then
        taffish_detail "Skill: $TAFFISH_SKILL_STATUS $TAFFISH_SKILL_ROOT/$TAFFISH_SKILL_NAME"
        if [ "$TAFFISH_SKILL_CHOICE" = yes ] && [ -f "$_s_disabled" ]; then
            [ ! -L "$_s_disabled" ] && [ "$(cat "$_s_disabled")" = taffish-skill-v1 ] || return 1
            rm -f "$_s_disabled" || return 1
        fi
        taffish_skill_targets taffish_try_skill_link
    else
        _s_result=$?
        if [ "$_s_result" = 2 ]; then
            TAFFISH_SKILL_STATUS=conflict
            taffish_warn "Skill conflict: preserving existing or modified files at $TAFFISH_SKILL_ROOT"
        else
            TAFFISH_SKILL_STATUS=failed
            taffish_warn "could not update Skill in $TAFFISH_SKILL_ROOT"
        fi
        TAFFISH_SKILL_PROBLEM=1
    fi
}


taffish_copy_tree_files() {
    _taf_src_dir=$1
    _taf_dst_dir=$2

    [ -d "$_taf_src_dir" ] || return 0
    find "$_taf_src_dir" -type f | while IFS= read -r _taf_file; do
        _taf_rel=${_taf_file#"$_taf_src_dir"/}
        taffish_install_file "$_taf_file" "$_taf_dst_dir/$_taf_rel" 0644
    done
}

taffish_receipt_value() {
    printf '%s' "$1" | tr '\r\n' '  ' | sed 's/\\/\\\\/g; s/"/\\"/g'
}

taffish_write_install_receipt() {
    TAFFISH_INSTALL_RECEIPT_PATH=$TAFFISH_INSTALL_HOME/install-receipt.toml
    if [ -e "$TAFFISH_INSTALL_RECEIPT_PATH" ] || [ -L "$TAFFISH_INSTALL_RECEIPT_PATH" ]; then
        if [ ! -f "$TAFFISH_INSTALL_RECEIPT_PATH" ] || [ -L "$TAFFISH_INSTALL_RECEIPT_PATH" ]; then
            taffish_die "refusing to replace non-regular install receipt: $TAFFISH_INSTALL_RECEIPT_PATH"
        fi
    fi
    _taf_receipt_tmp=$(mktemp "$TAFFISH_INSTALL_HOME/.install-receipt.XXXXXX") || \
        taffish_die "failed to create install receipt staging file"
    TAFFISH_INSTALL_RECEIPT_TMP=$_taf_receipt_tmp
    _taf_receipt_version=$(taffish_receipt_value "$(taffish_version_plain)")
    _taf_receipt_scope=$(taffish_receipt_value "$TAFFISH_INSTALL_SCOPE")
    _taf_receipt_provider=$(taffish_receipt_value "$TAFFISH_INSTALL_PROVIDER")
    _taf_receipt_repo=$(taffish_receipt_value "$REPO")
    _taf_receipt_source=$(taffish_receipt_value "$TAFFISH_INSTALL_SOURCE_KIND")
    _taf_receipt_verification=$(taffish_receipt_value "$TAFFISH_INSTALL_VERIFICATION_LEVEL")
    _taf_receipt_sif=$(taffish_receipt_value "$TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY")
    _taf_receipt_action=$(taffish_receipt_value "$TAFFISH_INSTALL_BINARY_ACTION")
    _taf_receipt_taf_asset=$(taffish_receipt_value "$TAFFISH_INSTALL_SELECTED_ASSET_TAF")
    _taf_receipt_taffish_asset=$(taffish_receipt_value "$TAFFISH_INSTALL_SELECTED_ASSET_TAFFISH")
    _taf_receipt_mcp_asset=$(taffish_receipt_value "$TAFFISH_INSTALL_SELECTED_ASSET_MCP")
    _taf_receipt_taf_hash=$(taffish_sha256_file "$TAFFISH_INSTALL_BIN_DIR/taf")
    _taf_receipt_taffish_hash=$(taffish_sha256_file "$TAFFISH_INSTALL_BIN_DIR/taffish")
    _taf_receipt_mcp_hash=
    if taffish_should_install_mcp; then
        _taf_receipt_mcp_hash=$(taffish_sha256_file "$TAFFISH_INSTALL_BIN_DIR/taffish-mcp")
    fi
    _taf_receipt_manifest_hash=
    if [ -n "$TAFFISH_VERIFY_MANIFEST" ]; then
        _taf_receipt_manifest_hash=$(taffish_sha256_file "$TAFFISH_VERIFY_MANIFEST")
    fi
    _taf_receipt_time=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || printf unknown)

    if ! cat >"$_taf_receipt_tmp" <<EOF
format_version = 1
installed_at_utc = "$_taf_receipt_time"
version = "$_taf_receipt_version"
scope = "$_taf_receipt_scope"
provider = "$_taf_receipt_provider"
repository = "$_taf_receipt_repo"
source_kind = "$_taf_receipt_source"
verification = "$_taf_receipt_verification"
sif_cache_policy = "$_taf_receipt_sif"
binary_action = "$_taf_receipt_action"
checksum_manifest_sha256 = "$_taf_receipt_manifest_hash"
taf_asset = "$_taf_receipt_taf_asset"
taf_sha256 = "$_taf_receipt_taf_hash"
taffish_asset = "$_taf_receipt_taffish_asset"
taffish_sha256 = "$_taf_receipt_taffish_hash"
taffish_mcp_asset = "$_taf_receipt_mcp_asset"
taffish_mcp_sha256 = "$_taf_receipt_mcp_hash"
EOF
    then
        taffish_die "failed to write install receipt"
    fi
    # An older receipt has no command directory. Do not invent one in doctor.
    _taf_bin_dir=$(CDPATH='' cd -P "$TAFFISH_INSTALL_BIN_DIR" && pwd -P) || \
        taffish_die "cannot resolve install command directory: $TAFFISH_INSTALL_BIN_DIR"
    case "$_taf_bin_dir" in
        *[[:cntrl:]]*) ;; # A line-based path would be ambiguous.
        *) printf 'bin_dir = "%s"\n' "$(taffish_receipt_value "$_taf_bin_dir")" \
            >>"$_taf_receipt_tmp" || taffish_die "failed to record install command directory" ;;
    esac
    if [ -n "$TAFFISH_PLATFORM_ARCHIVE" ]; then
        printf 'archive_asset = "%s"\narchive_sha256 = "%s"\narchive_verification = "%s"\n' \
            "$TAFFISH_PLATFORM_ARCHIVE" "$TAFFISH_ARCHIVE_SHA256" "$TAFFISH_ARCHIVE_VERIFICATION" \
            >>"$_taf_receipt_tmp" || taffish_die "failed to write archive receipt fields"
    fi
    if [ -n "$TAFFISH_RUNTIME_LICENSE_ACCEPTANCE" ]; then
        printf 'runtime_license_file = "share/licenses/LISPWORKS-RUNTIME.txt"\nruntime_license_sha256 = "%s"\nruntime_license_acceptance = "%s"\n' \
            "$TAFFISH_RUNTIME_LICENSE_SHA256" "$TAFFISH_RUNTIME_LICENSE_ACCEPTANCE" \
            >>"$_taf_receipt_tmp" || taffish_die "failed to record runtime terms acceptance"
    fi
    if ! chmod 0644 "$_taf_receipt_tmp"; then
        taffish_die "failed to protect install receipt"
    fi
    if ! mv "$_taf_receipt_tmp" "$TAFFISH_INSTALL_RECEIPT_PATH"; then
        taffish_die "failed to commit install receipt"
    fi
    TAFFISH_INSTALL_RECEIPT_TMP=
    if [ "$TAFFISH_INSTALL_TRANSACTION_ACTIVE" = "1" ]; then
        TAFFISH_TX_RECEIPT_PLACED=1
    fi
}

taffish_stage_has_target_layout() {
    _taf_root=$1
    [ -d "$_taf_root/target" ] || return 1
    taffish_select_target_binary "$_taf_root/target" taf >/dev/null 2>&1 || return 1
    taffish_select_target_binary "$_taf_root/target" taffish >/dev/null 2>&1 || return 1
    if taffish_should_install_mcp; then
        taffish_select_target_binary "$_taf_root/target" taffish-mcp >/dev/null 2>&1 || return 1
    fi
    return 0
}

taffish_stage_has_bin_layout() {
    [ -z "$TAFFISH_PLATFORM_ARCHIVE" ] || return 1
    _taf_root=$1
    [ -f "$_taf_root/bin/taf" ] || return 1
    [ -f "$_taf_root/bin/taffish" ] || return 1
    if taffish_should_install_mcp; then
        [ -f "$_taf_root/bin/taffish-mcp" ] || return 1
    fi
    return 0
}

taffish_stage_root() {
    _taf_stage=$1
    [ -d "$_taf_stage" ] || taffish_die "stage directory does not exist: $_taf_stage"

    if taffish_stage_has_bin_layout "$_taf_stage"; then
        printf '%s\n' "$_taf_stage"
        return 0
    fi
    if taffish_stage_has_target_layout "$_taf_stage"; then
        printf '%s\n' "$_taf_stage"
        return 0
    fi

    _taf_found=
    _taf_count=0
    for _taf_candidate in "$_taf_stage"/*; do
        [ -d "$_taf_candidate" ] || continue
        if taffish_stage_has_bin_layout "$_taf_candidate"; then
            _taf_found=$_taf_candidate
            _taf_count=$(( _taf_count + 1 ))
            continue
        fi
        if taffish_stage_has_target_layout "$_taf_candidate"; then
            _taf_found=$_taf_candidate
            _taf_count=$(( _taf_count + 1 ))
        fi
    done

    if [ "$_taf_count" -eq 1 ]; then
        printf '%s\n' "$_taf_found"
        return 0
    fi

    taffish_die "can't locate staged TAFFISH layout under $_taf_stage"
}

taffish_validate_stage() {
    _taf_root=$1
    if taffish_stage_has_bin_layout "$_taf_root"; then
        :
    elif taffish_stage_has_target_layout "$_taf_root"; then
        :
    else
        if taffish_should_install_mcp; then
            taffish_die "stage is missing binaries. Expected either bin/{taf,taffish,taffish-mcp} or target/<name>-<os>-<arch>-<version>."
        else
            taffish_die "stage is missing binaries. Expected either bin/{taf,taffish} or target/<name>-<os>-<arch>-<version>."
        fi
    fi

    [ -d "$_taf_root/completion" ] || taffish_warn "stage has no completion/ directory"
    [ -d "$_taf_root/vim-highlight" ] || taffish_warn "stage has no vim-highlight/ directory"
}

# Compare the selected scope's receipt for display only. File replacement
# still requires the independent checks in taffish_existing_command_p.
taffish_install_plan() {
    _taf_prior=$TAFFISH_INSTALL_HOME/install-receipt.toml
    _taf_previous_version=
    if [ -f "$_taf_prior" ] && [ ! -L "$_taf_prior" ] && [ -r "$_taf_prior" ]; then
        _taf_previous_version=$(awk -F '"' -v scope="$TAFFISH_INSTALL_SCOPE" '
            /^format_version = 1$/ {fmt++}
            /^scope = "/ && $2 == scope {match_scope++}
            /^version = "[0-9][0-9A-Za-z.+-]*"$/ {v=$2; versions++}
            END {if (fmt==1 && match_scope==1 && versions==1) print v}' "$_taf_prior") || _taf_previous_version=
    fi
    _taf_new=$(taffish_version_plain)
    if [ -z "$_taf_previous_version" ]; then
        TAFFISH_ACTION="Install TAFFISH $_taf_new"
    elif [ "$_taf_previous_version" = "$_taf_new" ]; then
        TAFFISH_ACTION="Reinstall TAFFISH $_taf_new"
    else
        TAFFISH_ACTION="Update TAFFISH $_taf_previous_version -> $_taf_new"
    fi

    TAFFISH_CONFIG_PATH=$TAFFISH_INSTALL_HOME/config.toml
    if [ -L "$TAFFISH_CONFIG_PATH" ] || { [ -e "$TAFFISH_CONFIG_PATH" ] && [ ! -f "$TAFFISH_CONFIG_PATH" ]; }; then
        TAFFISH_CONFIG_PLAN=inspect
    elif [ -f "$TAFFISH_CONFIG_PATH" ]; then
        TAFFISH_CONFIG_PLAN=preserve
        if [ -n "$TAFFISH_INSTALL_CONFIG_PROFILE" ] && [ "$TAFFISH_INSTALL_CONFIG_FORCE" = 1 ]; then
            TAFFISH_CONFIG_PLAN=replace
        fi
    elif [ -n "$TAFFISH_INSTALL_CONFIG_PROFILE" ]; then
        TAFFISH_CONFIG_PLAN=create
    else
        TAFFISH_CONFIG_PLAN=skip
    fi
}

# Run the installed command in the chosen scope. Keep ordinary doctor output
# out of the success summary (its first scan precedes the index download).
taffish_scoped_taf() {
    if [ "$TAFFISH_INSTALL_SCOPE" = system ]; then
        TAFFISH_SYSTEM_HOME=$TAFFISH_INSTALL_HOME TAFFISH_SYSTEM_BIN_DIR=$TAFFISH_INSTALL_BIN_DIR \
            "$TAFFISH_INSTALL_BIN_DIR/taf" "$@"
    else
        TAFFISH_USER_HOME=$TAFFISH_INSTALL_HOME "$TAFFISH_INSTALL_BIN_DIR/taf" "$@"
    fi
}

taffish_post_step() {
    if [ "$TAFFISH_VERBOSE" = 1 ]; then
        taffish_scoped_taf "$@"
    # Keep stderr visible even on success (e.g. a partial catalog refresh).
    elif taffish_scoped_taf "$@" >"$TMPDIR_INSTALL/post.log"; then
        return 0
    else
        cat "$TMPDIR_INSTALL/post.log" >&2
        return 1
    fi
}

taffish_post_install() {
    _taf_scope=--$TAFFISH_INSTALL_SCOPE
    if [ "$TAFFISH_INSTALL_NO_DOCTOR" != 1 ]; then
        if taffish_post_step doctor --init "$_taf_scope"; then
            TAFFISH_POST_DOCTOR_STATUS=ok
        else
            TAFFISH_POST_DOCTOR_STATUS=warning
            taffish_warn "taf doctor --init $_taf_scope failed"
        fi
    fi
    case "$TAFFISH_CONFIG_PLAN" in
        preserve)
            if taffish_scoped_taf config "$_taf_scope" >/dev/null 2>&1; then
                taffish_info "Existing configuration preserved: $TAFFISH_CONFIG_PATH"
            else
                TAFFISH_POST_CONFIG_STATUS=warning
                taffish_warn "Configuration preserved. Run taf config $_taf_scope to check the active settings."
            fi ;;
        inspect)
            TAFFISH_POST_CONFIG_STATUS=warning
            taffish_warn "Expected a regular config file. Inspect $TAFFISH_CONFIG_PATH before initializing." ;;
        create|replace)
            set -- config init "$_taf_scope" "--$TAFFISH_INSTALL_CONFIG_PROFILE"
            if [ "$TAFFISH_INSTALL_CONFIG_FORCE" = 1 ]; then set -- "$@" --force; fi
            if taffish_post_step "$@"; then
                TAFFISH_POST_CONFIG_STATUS=ok
                taffish_info "Configuration initialized ($TAFFISH_INSTALL_CONFIG_PROFILE): $TAFFISH_CONFIG_PATH"
            else
                TAFFISH_POST_CONFIG_STATUS=warning
                taffish_warn "taf config init $_taf_scope --$TAFFISH_INSTALL_CONFIG_PROFILE failed"
            fi ;;
    esac
    if [ "$TAFFISH_INSTALL_NO_UPDATE" != 1 ]; then
        if taffish_post_step update "$_taf_scope"; then
            TAFFISH_POST_UPDATE_STATUS=ok
        else
            TAFFISH_POST_UPDATE_STATUS=warning
            taffish_warn "taf update $_taf_scope failed; installation itself is complete. Retry taf update $_taf_scope with the same home when online."
        fi
    fi
}

# Never source shell files. Only standard personal paths have a portable,
# static startup block. All other layouts receive explicit activation steps.
taffish_path_plan() {
    TAFFISH_PATH_PLAN=manual
    TAFFISH_PATH_DISABLED=$TAFFISH_INSTALL_HOME/.path-disabled
    TAFFISH_LOGIN_FILE=
    [ "$TAFFISH_INSTALL_SCOPE" = user ] && [ "$TAFFISH_SKILL_CUSTOM" = 0 ] || return 0
    case "$TAFFISH_MODIFY_PATH" in
        no) TAFFISH_PATH_PLAN=disabled; return 0 ;;
        auto)
            if [ -e "$TAFFISH_PATH_DISABLED" ] || [ -L "$TAFFISH_PATH_DISABLED" ]; then
                TAFFISH_PATH_PLAN=disabled
                return 0
            fi
            [ -t 1 ] && [ -z "${CI:-}" ] || return 0
            case ":$PATH:" in
                *":$TAFFISH_INSTALL_BIN_DIR:"*)
                    case ":$PATH:" in *":$TAFFISH_INSTALL_HOME/bin:"*) TAFFISH_PATH_PLAN=present; return 0 ;; esac ;;
            esac ;;
    esac
    case "$HOME" in *:*|*[[:cntrl:]]*) return 0 ;; /*) ;; *) return 0 ;; esac
    _taf_shell=${SHELL:-}
    case "${_taf_shell##*/}" in
        zsh)
            [ "${ZDOTDIR:-$HOME}" = "$HOME" ] || return 0
            TAFFISH_RC=$HOME/.zshrc ;;
        bash)
            TAFFISH_RC=$HOME/.bashrc
            # Bash login shells read only the first existing login profile.
            for _taf_file in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
                if [ -e "$_taf_file" ] || [ -L "$_taf_file" ]; then
                    TAFFISH_LOGIN_FILE=$_taf_file
                    break
                fi
            done
            if [ -z "$TAFFISH_LOGIN_FILE" ]; then
                case "$(uname -s)" in
                    Darwin) TAFFISH_LOGIN_FILE=$HOME/.bash_profile ;;
                    *) TAFFISH_LOGIN_FILE=$HOME/.profile ;;
                esac
            fi ;;
        *) return 0 ;;
    esac
    TAFFISH_PATH_PLAN=ensure
    for _taf_file in "$TAFFISH_RC" "$TAFFISH_LOGIN_FILE"; do
        [ -n "$_taf_file" ] || continue
        if [ -L "$_taf_file" ] || { [ -e "$_taf_file" ] &&
            { [ ! -f "$_taf_file" ] || [ ! -w "$_taf_file" ] || [ ! -r "$_taf_file" ]; }; }; then
            TAFFISH_PATH_PLAN=manual
        fi
    done
}

taffish_append_path() {
    if [ -f "$1" ] && grep -Fq 'TAFFISH PATH' "$1"; then
        # Do not duplicate or repair a block the user may have edited.
        grep -Fxq '# >>> TAFFISH PATH >>>' "$1" && grep -Fxq '# <<< TAFFISH PATH <<<' "$1" || return 1
        return 0
    fi
    # The leading newline also handles a file without a final newline.
    cat >>"$1" <<'PATH_BLOCK'

# >>> TAFFISH PATH >>>
case ":$PATH:" in *":$HOME/.local/share/taffish/bin:"*) ;; *) PATH="$HOME/.local/share/taffish/bin:$PATH" ;; esac
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) PATH="$HOME/.local/bin:$PATH" ;; esac
export PATH
# <<< TAFFISH PATH <<<
PATH_BLOCK
}

taffish_prepare_path() {
    taffish_path_plan
    [ "$TAFFISH_INSTALL_SCOPE" = user ] || return 0
    case "$TAFFISH_MODIFY_PATH" in
        no)
            if [ ! -e "$TAFFISH_PATH_DISABLED" ] && [ ! -L "$TAFFISH_PATH_DISABLED" ]; then
                (set -C; : >"$TAFFISH_PATH_DISABLED") || taffish_warn "Could not remember --no-modify-path"
            fi ;;
        yes)
            if [ -L "$TAFFISH_PATH_DISABLED" ] || [ -s "$TAFFISH_PATH_DISABLED" ]; then
                taffish_warn "Leaving $TAFFISH_PATH_DISABLED unchanged. Check it before enabling automatic PATH updates."
                TAFFISH_PATH_PLAN=manual
            elif [ -f "$TAFFISH_PATH_DISABLED" ]; then
                rm -f "$TAFFISH_PATH_DISABLED" || taffish_warn "Could not clear --no-modify-path"
            fi ;;
    esac
    [ "$TAFFISH_PATH_PLAN" = ensure ] || return 0
    for _taf_file in "$TAFFISH_RC" "$TAFFISH_LOGIN_FILE"; do
        [ -n "$_taf_file" ] || continue
        if ! taffish_append_path "$_taf_file"; then
            TAFFISH_PATH_PLAN=manual
            taffish_warn "Check $_taf_file before adding TAFFISH to PATH"
            return 0
        fi
    done
    taffish_info "PATH setup: $TAFFISH_RC${TAFFISH_LOGIN_FILE:+ and $TAFFISH_LOGIN_FILE}. Open a new terminal."
}

taffish_path_literal() {
    printf '%s' "$1" | sed 's/[\\"$`]/\\&/g'
}

taffish_check_command_path() {
    # Compare file identities. Never invoke a different program found on PATH.
    set -- taf taffish
    if taffish_should_install_mcp; then set -- "$@" taffish-mcp; fi
    _taf_path_hint=no
    for _taf_program do
        _taf_expected=$TAFFISH_INSTALL_BIN_DIR/$_taf_program
        _taf_found=$(command -v "$_taf_program" 2>/dev/null) || _taf_found=
        if [ -f "$_taf_found" ] && [ -x "$_taf_found" ]; then
            [ "$_taf_found" -ef "$_taf_expected" ] && continue
            taffish_warn "PATH selects $_taf_found instead of $_taf_expected (installed $(taffish_version_plain))"
            _taf_path_hint=conflict
        elif [ "$_taf_path_hint" != conflict ]; then
            _taf_path_hint=yes
        fi
    done
    if [ "$TAFFISH_INSTALL_SCOPE" = user ]; then
        case ":$PATH:" in *":$TAFFISH_INSTALL_HOME/bin:"*) ;; *) [ "$_taf_path_hint" != no ] || _taf_path_hint=yes ;; esac
    fi
    if [ "$TAFFISH_SKILL_CUSTOM" = 0 ]; then
        [ "$_taf_path_hint" != no ] || return 0
        if [ "$TAFFISH_PATH_PLAN" = ensure ] && [ "$_taf_path_hint" != conflict ]; then return 0; fi
    fi
    case "$TAFFISH_INSTALL_BIN_DIR$TAFFISH_INSTALL_HOME" in
        *:*|*[[:cntrl:]]*) taffish_warn "Cannot represent this installation as a single PATH entry"; return 0 ;;
    esac
    _taf_bin=$TAFFISH_INSTALL_BIN_DIR
    _taf_home=$TAFFISH_INSTALL_HOME
    case "$_taf_bin" in /*) ;; *) _taf_bin=$PWD/$_taf_bin ;; esac
    case "$_taf_home" in /*) ;; *) _taf_home=$PWD/$_taf_home ;; esac
    _taf_bin=$(taffish_path_literal "$_taf_bin")
    _taf_home=$(taffish_path_literal "$_taf_home")
    taffish_info "To activate this installation in a POSIX shell, run and save in your shell profile:"
    if [ "$TAFFISH_INSTALL_SCOPE" = user ]; then
        if [ "$TAFFISH_SKILL_CUSTOM" = 1 ]; then printf '  export TAFFISH_USER_HOME="%s"\n' "$_taf_home"; fi
        printf "  export PATH=\"%s:%s/bin:\$PATH\"\n" "$_taf_bin" "$_taf_home"
    else
        if [ "$TAFFISH_SKILL_CUSTOM" = 1 ]; then
            printf '  export TAFFISH_SYSTEM_HOME="%s"\n  export TAFFISH_SYSTEM_BIN_DIR="%s"\n' "$_taf_home" "$_taf_bin"
        fi
        printf "  export PATH=\"%s:\$PATH\"\n" "$_taf_bin"
    fi
}

taffish_print_post_install_notes() {
    taffish_info "TAFFISH $(taffish_version_plain) installed ($TAFFISH_INSTALL_SCOPE). Core verification: $TAFFISH_INSTALL_VERIFICATION_LEVEL"
    taffish_info "installed binaries: $TAFFISH_INSTALL_BIN_DIR (core binaries: $TAFFISH_INSTALL_BINARY_ACTION)"
    if [ "$TAFFISH_VERBOSE" = 1 ]; then
        for _taf_installed in taf taffish taffish-mcp; do
            if [ "$_taf_installed" = taffish-mcp ] && ! taffish_should_install_mcp; then continue; fi
            printf '  %s\n' "$TAFFISH_INSTALL_BIN_DIR/$_taf_installed"
        done
        taffish_info "SIF cache policy: $TAFFISH_INSTALL_EFFECTIVE_SIF_POLICY"
        taffish_info "install receipt: $TAFFISH_INSTALL_RECEIPT_PATH"
        if [ -n "$TAFFISH_LICENSE_SOURCE" ]; then
            taffish_info "licenses and runtime terms: $TAFFISH_INSTALL_HOME/share/licenses"
        fi
        taffish_info "completion files installed under: $TAFFISH_INSTALL_HOME/share/completions"
        taffish_info "vim files installed under: $TAFFISH_INSTALL_HOME/share/vim"
    fi
    if [ -n "$TAFFISH_SKILL_SKIP" ]; then
        taffish_info "Skill: skipped ($TAFFISH_SKILL_SKIP); existing Skills unchanged"
        if [ -e "$TAFFISH_INSTALL_HOME/share/skills/$TAFFISH_SKILL_NAME" ]; then
            taffish_warn "existing Skill links may still be active; check the bound MCP version, mode and tools before use"
            if ! taffish_skill_version_p; then
                taffish_warn "older MCP versions may expose management tools without reporting or supporting readonly mode"
            fi
        fi
    else
        taffish_info "Agent skill: $TAFFISH_SKILL_STATUS; Skill links: $TAFFISH_SKILL_LINKED/$TAFFISH_SKILL_SELECTED; client settings unchanged"
        if [ "$TAFFISH_SKILL_PROBLEM" = 1 ]; then
            taffish_warn "core installed. Back up changes and review the reported Skill paths. Retry with the same scope and --with-skill to restore missing managed entries; --force does not replace edited Skills."
        fi
        if [ "$TAFFISH_SKILL_LINKED" -gt 0 ]; then
            taffish_info "For an open AI client, refresh its Skill list or restart it."
        fi
    fi
    taffish_info "post-install: doctor=$TAFFISH_POST_DOCTOR_STATUS config=$TAFFISH_POST_CONFIG_STATUS update=$TAFFISH_POST_UPDATE_STATUS"
    taffish_check_command_path
}

taffish_prepare_runtime_license() {
    _taf_license_root=$1
    case "$(taffish_detect_target_os)" in
        darwin) TAFFISH_RUNTIME_NOTICE=SBCL-NOTICES.txt ;;
        linux) TAFFISH_RUNTIME_NOTICE=LISPWORKS-RUNTIME.txt ;;
        *) TAFFISH_RUNTIME_NOTICE= ;;
    esac
    if [ -z "$TAFFISH_PLATFORM_ARCHIVE" ] &&
       { [ -z "$TAFFISH_RUNTIME_NOTICE" ] ||
         [ ! -e "$_taf_license_root/licenses/$TAFFISH_RUNTIME_NOTICE" ]; }; then
        [ "$TAFFISH_SHOW_RUNTIME_LICENSE" = 0 ] ||
            taffish_die "this custom bundle has no runtime notice; consult its distributor"
        TAFFISH_RUNTIME_NOTICE=
        return
    fi
    [ -n "$TAFFISH_RUNTIME_NOTICE" ] || taffish_die "no runtime notice defined for this platform"
    for _taf_license in LICENSE vendor/han/LICENSE "licenses/$TAFFISH_RUNTIME_NOTICE"; do
        if [ ! -f "$_taf_license_root/$_taf_license" ] ||
           [ -L "$_taf_license_root/$_taf_license" ] ||
           [ ! -s "$_taf_license_root/$_taf_license" ]; then
            taffish_die "missing or invalid license file: $_taf_license"
        fi
    done
    TAFFISH_LICENSE_SOURCE=$_taf_license_root
    _taf_terms=$_taf_license_root/licenses/$TAFFISH_RUNTIME_NOTICE
    if [ "$TAFFISH_SHOW_RUNTIME_LICENSE" = 1 ]; then
        cat "$_taf_terms"
        exit 0
    fi
    [ "$TAFFISH_RUNTIME_NOTICE" = LISPWORKS-RUNTIME.txt ] || return 0
    TAFFISH_RUNTIME_LICENSE_SHA256=$(taffish_sha256_file "$_taf_terms")
    # Use the agreement shipped with this package, even on a same-version reinstall.
    if [ "$(sed -n '2p' "$_taf_terms")" = "Agreement ID TAFFISH-LW-RUNTIME-2" ]; then
        taffish_info "Installing or using TAFFISH means you accept the LispWorks runtime terms in licenses/LISPWORKS-RUNTIME.txt. Use --show-runtime-license to read them without installing." >&2
        if [ "$TAFFISH_ACCEPT_RUNTIME_LICENSE" = 0 ]; then
            TAFFISH_RUNTIME_LICENSE_ACCEPTANCE=installation
            return
        fi
    fi
    if [ "$TAFFISH_ACCEPT_RUNTIME_LICENSE" = 1 ]; then
        TAFFISH_RUNTIME_LICENSE_ACCEPTANCE=flag
        taffish_info "LispWorks runtime terms accepted with --accept-runtime-license"
        return
    fi
    if ! ( : </dev/tty ) 2>/dev/null; then
        taffish_die "read the package terms with --show-runtime-license; after reading, add --accept-runtime-license to install the Linux LispWorks runtime"
    fi
    cat "$_taf_terms" >/dev/tty
    printf '\nAccept these LispWorks runtime terms? Type yes to install: ' >/dev/tty
    _taf_acceptance=
    IFS= read -r _taf_acceptance </dev/tty || _taf_acceptance=
    [ "$_taf_acceptance" = yes ] ||
        taffish_die "LispWorks runtime terms were not accepted; installation stopped"
    TAFFISH_RUNTIME_LICENSE_ACCEPTANCE=terminal
}

taffish_install_license_files() {
    [ -n "$TAFFISH_LICENSE_SOURCE" ] || return 0
    _taf_share=$TAFFISH_INSTALL_HOME/share
    TAFFISH_LICENSE_DEST=$_taf_share/licenses
    for _taf_path in "$_taf_share" "$TAFFISH_LICENSE_DEST"; do
        [ ! -L "$_taf_path" ] || taffish_die "refusing symlink at license directory: $_taf_path"
        if [ -e "$_taf_path" ] && [ ! -d "$_taf_path" ]; then
            taffish_die "expected license directory: $_taf_path"
        fi
    done
    # The license transaction replaces the directory. Preserve an existing
    # system directory's access mode, but never copy special permission bits.
    _taf_license_mode=0755
    if [ "$TAFFISH_INSTALL_SCOPE" = system ] && [ -d "$TAFFISH_LICENSE_DEST" ]; then
        _taf_license_mode=$(taffish_directory_mode "$TAFFISH_LICENSE_DEST") ||
            taffish_die "cannot verify license directory permissions: $TAFFISH_LICENSE_DEST"
        case "$_taf_license_mode" in
            [0-7]|[0-7][0-7]|[0-7][0-7][0-7]|0[0-7][0-7][0-7]) ;;
            *) taffish_die "unsupported license directory mode $_taf_license_mode: $TAFFISH_LICENSE_DEST" ;;
        esac
    fi
    taffish_make_install_root "$_taf_share" || taffish_die "failed to create share directory: $_taf_share"
    TAFFISH_LICENSE_TRANSACTION=$(mktemp -d "$_taf_share/.licenses-install.XXXXXX") ||
        taffish_die "failed to stage license files"
    mkdir -m 755 "$TAFFISH_LICENSE_TRANSACTION/new"
    # Preserve files added by users, without following their symlinks.
    if [ -d "$TAFFISH_LICENSE_DEST" ]; then
        cp -RP "$TAFFISH_LICENSE_DEST/." "$TAFFISH_LICENSE_TRANSACTION/new"
    fi
    for _taf_name in TAFFISH-LICENSE.txt HAN-LICENSE.txt CCL-NOTICES.txt SBCL-NOTICES.txt LISPWORKS-RUNTIME.txt; do
        _taf_path=$TAFFISH_LICENSE_TRANSACTION/new/$_taf_name
        if [ -e "$_taf_path" ] || [ -L "$_taf_path" ]; then
            if [ ! -f "$_taf_path" ] || [ -L "$_taf_path" ]; then
                taffish_die "refusing non-regular installed license: $_taf_name"
            fi
            rm -f "$_taf_path"
        fi
    done
    cp "$TAFFISH_LICENSE_SOURCE/LICENSE" "$TAFFISH_LICENSE_TRANSACTION/new/TAFFISH-LICENSE.txt"
    cp "$TAFFISH_LICENSE_SOURCE/vendor/han/LICENSE" "$TAFFISH_LICENSE_TRANSACTION/new/HAN-LICENSE.txt"
    cp "$TAFFISH_LICENSE_SOURCE/licenses/$TAFFISH_RUNTIME_NOTICE" "$TAFFISH_LICENSE_TRANSACTION/new/$TAFFISH_RUNTIME_NOTICE"
    chmod 0644 "$TAFFISH_LICENSE_TRANSACTION/new/TAFFISH-LICENSE.txt" \
        "$TAFFISH_LICENSE_TRANSACTION/new/HAN-LICENSE.txt" \
        "$TAFFISH_LICENSE_TRANSACTION/new/$TAFFISH_RUNTIME_NOTICE"
    chmod "$_taf_license_mode" "$TAFFISH_LICENSE_TRANSACTION/new"
    if [ -d "$TAFFISH_LICENSE_DEST" ]; then
        mv "$TAFFISH_LICENSE_DEST" "$TAFFISH_LICENSE_TRANSACTION/previous"
    fi
    mv "$TAFFISH_LICENSE_TRANSACTION/new" "$TAFFISH_LICENSE_DEST" ||
        taffish_die "failed to install license files"
    TAFFISH_LICENSE_PLACED=1
}

taffish_rollback_license_files() {
    [ -n "$TAFFISH_LICENSE_TRANSACTION" ] || return 0
    if [ "$TAFFISH_LICENSE_PLACED" = 1 ]; then
        rm -rf "$TAFFISH_LICENSE_DEST" || {
            taffish_warn "license rollback failed; recovery files: $TAFFISH_LICENSE_TRANSACTION"
            return
        }
    fi
    if [ -d "$TAFFISH_LICENSE_TRANSACTION/previous" ]; then
        mv "$TAFFISH_LICENSE_TRANSACTION/previous" "$TAFFISH_LICENSE_DEST" || {
            taffish_warn "license rollback failed; recovery files: $TAFFISH_LICENSE_TRANSACTION"
            return
        }
    fi
    rm -rf "$TAFFISH_LICENSE_TRANSACTION"
    TAFFISH_LICENSE_TRANSACTION=
}

taffish_finalize_license_files() {
    [ -n "$TAFFISH_LICENSE_TRANSACTION" ] || return 0
    if ! rm -rf "$TAFFISH_LICENSE_TRANSACTION"; then
        taffish_warn "licenses installed; cleanup files retained at $TAFFISH_LICENSE_TRANSACTION"
    fi
    TAFFISH_LICENSE_TRANSACTION=
}

taffish_install_from_stage() {
    _taf_stage_input=$1
    TAFFISH_INSTALL_SOURCE_KIND=bundle
    taffish_resolve_install_paths
    if [ -n "$TAFFISH_PLATFORM_ARCHIVE" ]; then
        _taf_root=$_taf_stage_input
    else
        _taf_root=$(taffish_stage_root "$_taf_stage_input")
    fi
    taffish_validate_stage "$_taf_root"

    taffish_detail "install scope: $TAFFISH_INSTALL_SCOPE"
    taffish_detail "bin dir      : $TAFFISH_INSTALL_BIN_DIR"
    taffish_detail "TAFFISH home : $TAFFISH_INSTALL_HOME"

    if taffish_stage_has_bin_layout "$_taf_root"; then
        _taf_install_src_taf=$_taf_root/bin/taf
        _taf_install_src_taffish=$_taf_root/bin/taffish
        _taf_install_asset_taf=taf
        _taf_install_asset_taffish=taffish
        if taffish_should_install_mcp; then
            _taf_install_src_taffish_mcp=$_taf_root/bin/taffish-mcp
            _taf_install_asset_taffish_mcp=taffish-mcp
        fi
    else
        _taf_install_src_taf=$(taffish_select_target_binary "$_taf_root/target" taf) || \
            taffish_die "can't select host taf binary from $_taf_root/target"
        _taf_install_src_taffish=$(taffish_select_target_binary "$_taf_root/target" taffish) || \
            taffish_die "can't select host taffish binary from $_taf_root/target"
        _taf_install_asset_taf=${_taf_install_src_taf##*/}
        _taf_install_asset_taffish=${_taf_install_src_taffish##*/}
        if taffish_should_install_mcp; then
            _taf_install_src_taffish_mcp=$(taffish_select_target_binary "$_taf_root/target" taffish-mcp) || \
                taffish_die "can't select host taffish-mcp binary from $_taf_root/target"
            _taf_install_asset_taffish_mcp=${_taf_install_src_taffish_mcp##*/}
        fi
    fi

    TAFFISH_INSTALL_SELECTED_ASSET_TAF=$_taf_install_asset_taf
    TAFFISH_INSTALL_SELECTED_ASSET_TAFFISH=$_taf_install_asset_taffish
    if taffish_should_install_mcp; then
        TAFFISH_INSTALL_SELECTED_ASSET_MCP=$_taf_install_asset_taffish_mcp
    else
        TAFFISH_INSTALL_SELECTED_ASSET_MCP=
    fi

    taffish_prepare_stage_verification "$_taf_root"
    if taffish_should_install_mcp; then
        taffish_verify_payload \
            "$TAFFISH_VERIFY_MANIFEST" "$TAFFISH_VERIFY_SIGNATURE" "$TAFFISH_VERIFY_KEY" \
            "$_taf_install_asset_taf" "$_taf_install_src_taf" \
            "$_taf_install_asset_taffish" "$_taf_install_src_taffish" \
            "$_taf_install_asset_taffish_mcp" "$_taf_install_src_taffish_mcp"
    else
        taffish_verify_payload \
            "$TAFFISH_VERIFY_MANIFEST" "$TAFFISH_VERIFY_SIGNATURE" "$TAFFISH_VERIFY_KEY" \
            "$_taf_install_asset_taf" "$_taf_install_src_taf" \
            "$_taf_install_asset_taffish" "$_taf_install_src_taffish"
    fi

    taffish_prepare_runtime_license "$_taf_root"
    taffish_check_skill_payload "$_taf_root"

    # Record only the level reached by both layers of a platform package.
    if [ "$TAFFISH_ARCHIVE_VERIFICATION" = sha256 ] && [ "$TAFFISH_INSTALL_VERIFICATION_LEVEL" = gpg ]; then
        TAFFISH_INSTALL_VERIFICATION_LEVEL=sha256
    fi
    if [ -n "$SHARE_URL" ]; then
        taffish_prepare_share_override
    fi
    taffish_prepare_install_home
    taffish_acquire_install_lock
    taffish_install_plan
    taffish_info "$TAFFISH_ACTION ($TAFFISH_INSTALL_SCOPE)"
    taffish_install_license_files
    taffish_make_required_dirs
    if taffish_should_install_mcp; then
        taffish_install_binaries_transactionally \
            "$_taf_install_src_taf" "$_taf_install_src_taffish" \
            "$_taf_install_src_taffish_mcp"
    else
        taffish_install_binaries_transactionally \
            "$_taf_install_src_taf" "$_taf_install_src_taffish"
    fi

    taffish_write_install_receipt
    taffish_finalize_binary_transaction
    taffish_finalize_license_files

    taffish_install_share_tree "${TAFFISH_SHARE_OVERRIDE_ROOT:-$_taf_root}"
    if ! taffish_install_skill; then
        TAFFISH_SKILL_PROBLEM=1
        TAFFISH_SKILL_STATUS=failed
        taffish_warn "cannot safely install Skill under $TAFFISH_INSTALL_HOME"
    fi

    taffish_prepare_path
    taffish_release_install_lock
    taffish_post_install
    taffish_print_post_install_notes
}

taffish_raw_base_url() {
    if [ -n "$TAFFISH_INSTALL_RAW_BASE_URL" ]; then
        taffish_strip_trailing_slash "$TAFFISH_INSTALL_RAW_BASE_URL"
        return 0
    fi

    _taf_tag=$(taffish_version_tag)
    case "$TAFFISH_INSTALL_PROVIDER" in
        github)
            printf '%s\n' "https://raw.githubusercontent.com/$REPO/$_taf_tag"
            ;;
        gitee)
            printf '%s\n' "https://gitee.com/$REPO/raw/$_taf_tag"
            ;;
        *)
            taffish_die "unsupported provider: $TAFFISH_INSTALL_PROVIDER"
            ;;
    esac
}

taffish_raw_file_url() {
    _taf_path=$1
    printf '%s/%s\n' "$(taffish_raw_base_url)" "$_taf_path"
}

taffish_tag_archive_url() {
    _taf_tag=$(taffish_version_tag)
    case "$TAFFISH_INSTALL_PROVIDER" in
        github)
            printf '%s\n' "https://github.com/$REPO/archive/refs/tags/$_taf_tag.tar.gz"
            ;;
        gitee)
            printf '%s\n' "https://gitee.com/$REPO/repository/archive/$_taf_tag.tar.gz"
            ;;
        *)
            taffish_die "unsupported provider: $TAFFISH_INSTALL_PROVIDER"
            ;;
    esac
}

taffish_try_download_raw_binary() {
    _taf_name=$1
    _taf_out=$2
    _taf_os=$(taffish_detect_target_os)
    _taf_arch=$(taffish_detect_target_arch)
    _taf_version_plain=$(taffish_version_plain)

    for _taf_os_alias in $(taffish_target_os_aliases "$_taf_os"); do
        for _taf_arch_alias in $(taffish_target_arch_aliases "$_taf_arch"); do
            _taf_asset="$_taf_name-$_taf_os_alias-$_taf_arch_alias-$_taf_version_plain"
            _taf_url=$(taffish_raw_file_url "target/$_taf_asset")
            taffish_detail "trying $_taf_url"
            if taffish_try_download_file "$_taf_url" "$_taf_out"; then
                TAFFISH_DOWNLOADED_ASSET=$_taf_asset
                return 0
            fi

            _taf_asset="$_taf_name-$_taf_os_alias-$_taf_arch_alias"
            _taf_url=$(taffish_raw_file_url "target/$_taf_asset")
            taffish_detail "trying $_taf_url"
            if taffish_try_download_file "$_taf_url" "$_taf_out"; then
                TAFFISH_DOWNLOADED_ASSET=$_taf_asset
                return 0
            fi
        done
    done

    return 1
}

taffish_install_raw_optional_file() {
    _taf_path=$1
    _taf_dst=$2
    _taf_tmp="$TMPDIR_INSTALL/raw-file"
    _taf_url=$(taffish_raw_file_url "$_taf_path")
    if taffish_try_download_file "$_taf_url" "$_taf_tmp"; then
        taffish_install_file "$_taf_tmp" "$_taf_dst" 0644
        return 0
    fi
    taffish_warn "optional file not available: $_taf_url"
    return 0
}

taffish_install_raw_share_files() {
    taffish_install_raw_optional_file \
        "completion/bash/taf" \
        "$TAFFISH_INSTALL_HOME/share/completions/bash/taf"
    taffish_install_raw_optional_file \
        "completion/bash/taffish" \
        "$TAFFISH_INSTALL_HOME/share/completions/bash/taffish"
    taffish_install_raw_optional_file \
        "completion/zsh/_taf" \
        "$TAFFISH_INSTALL_HOME/share/completions/zsh/_taf"
    taffish_install_raw_optional_file \
        "completion/zsh/_taffish" \
        "$TAFFISH_INSTALL_HOME/share/completions/zsh/_taffish"
    taffish_install_raw_optional_file \
        "completion/fish/taf.fish" \
        "$TAFFISH_INSTALL_HOME/share/completions/fish/taf.fish"
    taffish_install_raw_optional_file \
        "completion/fish/taffish.fish" \
        "$TAFFISH_INSTALL_HOME/share/completions/fish/taffish.fish"
    taffish_install_raw_optional_file \
        "vim-highlight/syntax/taf.vim" \
        "$TAFFISH_INSTALL_HOME/share/vim/syntax/taf.vim"
    taffish_install_raw_optional_file \
        "vim-highlight/syntax/old-taf.vim" \
        "$TAFFISH_INSTALL_HOME/share/vim/syntax/old-taf.vim"
    taffish_install_raw_optional_file \
        "vim-highlight/ftdetect/taf.vim" \
        "$TAFFISH_INSTALL_HOME/share/vim/ftdetect/taf.vim"
}

taffish_first_subdir() {
    _taf_parent=$1
    for _taf_candidate in "$_taf_parent"/*; do
        [ -d "$_taf_candidate" ] || continue
        printf '%s\n' "$_taf_candidate"
        return 0
    done
    return 1
}

taffish_prepare_share_override() {
    _taf_share_archive="$TMPDIR_INSTALL/share.tar.gz"
    _taf_share_extract="$TMPDIR_INSTALL/share-extract"
    taffish_download_file "$SHARE_URL" "$_taf_share_archive"
    taffish_unpack_archive "$_taf_share_archive" "$_taf_share_extract" z
    if [ -d "$_taf_share_extract/completion" ] || [ -d "$_taf_share_extract/vim-highlight" ]; then
        TAFFISH_SHARE_OVERRIDE_ROOT=$_taf_share_extract
    else
        TAFFISH_SHARE_OVERRIDE_ROOT=$(taffish_first_subdir "$_taf_share_extract" || printf '%s\n' "$_taf_share_extract")
    fi
}

taffish_install_share_tree() {
    taffish_copy_tree_files "$1/completion/bash" "$TAFFISH_INSTALL_HOME/share/completions/bash"
    taffish_copy_tree_files "$1/completion/zsh" "$TAFFISH_INSTALL_HOME/share/completions/zsh"
    taffish_copy_tree_files "$1/completion/fish" "$TAFFISH_INSTALL_HOME/share/completions/fish"
    taffish_copy_tree_files "$1/vim-highlight/syntax" "$TAFFISH_INSTALL_HOME/share/vim/syntax"
    taffish_copy_tree_files "$1/vim-highlight/ftdetect" "$TAFFISH_INSTALL_HOME/share/vim/ftdetect"
}

taffish_install_from_remote_raw() {
    TAFFISH_INSTALL_SOURCE_KIND=raw
    taffish_resolve_install_paths
    taffish_detail "install scope: $TAFFISH_INSTALL_SCOPE"
    taffish_detail "bin dir      : $TAFFISH_INSTALL_BIN_DIR"
    taffish_detail "TAFFISH home : $TAFFISH_INSTALL_HOME"
    taffish_detail "provider     : $TAFFISH_INSTALL_PROVIDER"
    taffish_detail "source tag   : $(taffish_version_tag)"

    _taf_bin_dir="$TMPDIR_INSTALL/bin"
    mkdir -p "$_taf_bin_dir" || taffish_die "failed to create temp bin dir"

    _taf_taf_tmp="$_taf_bin_dir/taf"
    _taf_taffish_tmp="$_taf_bin_dir/taffish"
    _taf_taffish_mcp_tmp="$_taf_bin_dir/taffish-mcp"

    if [ -n "$TAF_URL" ]; then
        taffish_download_file "$TAF_URL" "$_taf_taf_tmp"
        _taf_taf_asset=$(taffish_url_basename "$TAF_URL")
    else
        taffish_try_download_raw_binary "taf" "$_taf_taf_tmp" || \
            taffish_die "can't find matching taf binary under $(taffish_raw_file_url target)"
        _taf_taf_asset=$TAFFISH_DOWNLOADED_ASSET
    fi

    if [ -n "$TAFFISH_URL" ]; then
        taffish_download_file "$TAFFISH_URL" "$_taf_taffish_tmp"
        _taf_taffish_asset=$(taffish_url_basename "$TAFFISH_URL")
    else
        taffish_try_download_raw_binary "taffish" "$_taf_taffish_tmp" || \
            taffish_die "can't find matching taffish binary under $(taffish_raw_file_url target)"
        _taf_taffish_asset=$TAFFISH_DOWNLOADED_ASSET
    fi

    if taffish_should_install_mcp; then
        if [ -n "$TAFFISH_MCP_URL" ]; then
            taffish_download_file "$TAFFISH_MCP_URL" "$_taf_taffish_mcp_tmp"
            _taf_taffish_mcp_asset=$(taffish_url_basename "$TAFFISH_MCP_URL")
        else
            taffish_try_download_raw_binary "taffish-mcp" "$_taf_taffish_mcp_tmp" || \
                taffish_die "can't find matching taffish-mcp binary under $(taffish_raw_file_url target)"
            _taf_taffish_mcp_asset=$TAFFISH_DOWNLOADED_ASSET
        fi
    fi

    TAFFISH_INSTALL_SELECTED_ASSET_TAF=$_taf_taf_asset
    TAFFISH_INSTALL_SELECTED_ASSET_TAFFISH=$_taf_taffish_asset
    if taffish_should_install_mcp; then
        TAFFISH_INSTALL_SELECTED_ASSET_MCP=$_taf_taffish_mcp_asset
    else
        TAFFISH_INSTALL_SELECTED_ASSET_MCP=
    fi

    taffish_prepare_remote_verification
    if taffish_should_install_mcp; then
        taffish_verify_payload \
            "$TAFFISH_VERIFY_MANIFEST" "$TAFFISH_VERIFY_SIGNATURE" "$TAFFISH_VERIFY_KEY" \
            "$_taf_taf_asset" "$_taf_taf_tmp" \
            "$_taf_taffish_asset" "$_taf_taffish_tmp" \
            "$_taf_taffish_mcp_asset" "$_taf_taffish_mcp_tmp"
    else
        taffish_verify_payload \
            "$TAFFISH_VERIFY_MANIFEST" "$TAFFISH_VERIFY_SIGNATURE" "$TAFFISH_VERIFY_KEY" \
            "$_taf_taf_asset" "$_taf_taf_tmp" \
            "$_taf_taffish_asset" "$_taf_taffish_tmp"
    fi

    taffish_prepare_install_home
    taffish_acquire_install_lock
    taffish_install_plan
    taffish_info "$TAFFISH_ACTION ($TAFFISH_INSTALL_SCOPE)"
    taffish_make_required_dirs
    if taffish_should_install_mcp; then
        taffish_install_binaries_transactionally \
            "$_taf_taf_tmp" "$_taf_taffish_tmp" "$_taf_taffish_mcp_tmp"
    else
        taffish_install_binaries_transactionally "$_taf_taf_tmp" "$_taf_taffish_tmp"
    fi

    taffish_write_install_receipt
    taffish_finalize_binary_transaction

    if [ -n "$SHARE_URL" ]; then
        taffish_prepare_share_override
        taffish_install_share_tree "$TAFFISH_SHARE_OVERRIDE_ROOT"
    else
        taffish_install_raw_share_files
    fi
    # Individual downloads have no bundled Skill, but still remember --no-skill.
    taffish_install_skill

    taffish_prepare_path
    taffish_release_install_lock
    taffish_post_install
    taffish_print_post_install_notes
}

usage() {
    cat <<'EOF'
Usage:
  install-taffish.gitee.sh [OPTIONS]

Install TAFFISH from a fixed git tag.

Linux: Read the bundled LispWorks runtime terms with --show-runtime-license.
Under revision 2, installing or using TAFFISH means you accept those terms.
Older terms still require explicit acceptance.

Default online mode (no --local, --archive or --url):
  - 0.12.0 and later: download one platform package with programs and share files
  - earlier releases: download individual binaries and share files from the tag
  - explicit binary URLs select the individual-file layout

Options:
  --user                    Install for current user [default]
  --system                  Install system-wide
  --verbose                 Show detailed verification, paths and setup output
  --no-modify-path          Remember not to add shell setup (existing entries stay)
  --modify-path             Enable Bash/Zsh setup even without a terminal
                            (default user paths only; automatic in interactive installs)
  --no-skill                Skip the bundled Skill and remember this choice
  --with-skill              Enable or restore the bundled Skill and missing links
  --skill-links MODE         all (default), detected (existing client directories),
                            or none (files only, default for custom paths)
                            Existing Skills and links are never removed by these flags
  --prefix DIR              Set software prefix; implies bin=DIR/bin,
                            home=DIR/share/taffish unless overridden
  --bin-dir DIR             Override executable install directory
  --taffish-home DIR        Override TAFFISH runtime home
  --repo OWNER/REPO         Gitee repository [taffish-org/taffish]
EOF
    printf '  --version VERSION         Release version [%s]\n' "$DEFAULT_VERSION"
    cat <<'EOF'
  --provider PROVIDER       Download provider: github or gitee [gitee]
  --raw-base-url URL        Override raw base URL. It should point at a tag,
                            for example .../raw/v<version>
  --os OS                   Override target OS (darwin|macos|linux)
  --arch ARCH               Override target arch (amd64|x86_64|arm64|aarch64)
  --taf-url URL             Override taf binary URL
  --taffish-url URL         Override taffish binary URL
  --taffish-mcp-url URL     Override taffish-mcp binary URL
  --share-url URL           Override completion/vim source with tar.gz archive
  --url URL                 Download full bundle tarball from explicit URL
  --local                   Find the official package beside this script or in
                            ../target/packages-VERSION/ and skip taf update
  --archive FILE            Install from a local tar.gz or tar.xz archive
                            With --local, select an official package at any path or name
  --verify MODE             Payload verification: auto, sha256, gpg, or none
                            [auto; official packages require SHA256 at both layers]
  --show-runtime-license    Verify the bundle, print its runtime text, and exit
  --accept-runtime-license  Explicitly accept Linux runtime terms (optional for revision 2)
  --checksum-file FILE      Use a local SHA256SUMS manifest
  --checksum-url URL        Download SHA256SUMS from an explicit URL
  --signature-file FILE     Use a local detached checksum signature
  --signature-url URL       Download checksum signature from an explicit URL
  --release-key-file FILE   Use a local release public key
  --release-key-url URL     Download release public key from an explicit URL
  --retry COUNT             Retry failed downloads COUNT times [3]
  --connect-timeout SEC     Download connection timeout in seconds [15]
  --config-profile PROFILE  Initialize taf config profile after install:
                            github, china, or none [china]
  --force-config            Replace existing config during config init
  --force                   Replace an unrecognized file at a core command path
  --sif-cache-policy POLICY Apptainer SIF cache policy:
                            auto, private, admin, or shared [auto]
  --shared-sif-cache        Alias for --sif-cache-policy shared
  --dry-run                 Print the resolved install plan without network or writes
  --no-update               Do not run taf update after install
  --no-doctor               Do not run taf doctor --init after install
  -h, --help                Show this help

Language after installation:
  English (en) and Chinese (zh) are built in; no language download is needed.
  With no saved preference, auto follows the host locale with English fallback.
  Run taf config language to inspect languages, or taf config language zh to switch.
  GitHub/Gitee source selection does not select the CLI language.
  The standalone installer's own messages remain in English.

Release tarball layout:
  target/taf-<os>-<arch>-<version> (or bin/taf for legacy)
  target/taffish-<os>-<arch>-<version> (or bin/taffish for legacy)
  target/taffish-mcp-<os>-<arch>-<version> (or bin/taffish-mcp for legacy)
  LICENSE, vendor/han/LICENSE, licenses/<platform runtime text>
  completion/
  vim-highlight/
  skills/reproducible-bioinformatics/ (0.13.0 and later platform packages)

Platform package URLs (0.12.0 and later):
  Official GitHub online installs try https://github.com/taffish/taffish/releases/download/v<version>/<package>
  first, then the same tag on raw if a required download is unavailable.
  Checksum and signature failures stop the install.
  <fixed-tag raw base>/target/packages-<version>/taffish-<version>-darwin-arm64.tar.xz
  <fixed-tag raw base>/target/packages-<version>/taffish-<version>-linux-amd64.tar.gz
  For --archive or --url with these names, request the matching --version.
  Place ARCHIVE-SHA256SUMS, ARCHIVE-SHA256SUMS.asc and TAFFISH-RELEASE-KEY.asc
  beside the package. Binary checksum/signature overrides refer to the inner files.

Legacy GitHub raw URLs:
  https://raw.githubusercontent.com/<repo>/v<version>/target/taf-<os>-<arch>-<version>
  https://raw.githubusercontent.com/<repo>/v<version>/target/taffish-<os>-<arch>-<version>
  https://raw.githubusercontent.com/<repo>/v<version>/target/taffish-mcp-<os>-<arch>-<version>

Legacy Gitee raw URLs:
  https://gitee.com/<repo>/raw/v<version>/target/taf-<os>-<arch>-<version>
  https://gitee.com/<repo>/raw/v<version>/target/taffish-<os>-<arch>-<version>
  https://gitee.com/<repo>/raw/v<version>/target/taffish-mcp-<os>-<arch>-<version>

Bundle mode (--archive or --url):
  Stage must include target/ with binaries and optional completion/vim files.
EOF
}

remote_option=
while [ "$#" -gt 0 ]; do
    case "$1" in --url|--*-url) remote_option=$1 ;; esac
    case "$1" in
        --local)
            LOCAL_INSTALL=1
            TAFFISH_INSTALL_NO_UPDATE=1
            shift
            ;;
        --user)
            TAFFISH_INSTALL_SCOPE=user
            shift
            ;;
        --system)
            TAFFISH_INSTALL_SCOPE=system
            shift
            ;;
        --verbose)
            TAFFISH_VERBOSE=1
            shift
            ;;
        --modify-path|--no-modify-path)
            [ "$TAFFISH_MODIFY_PATH" = auto ] || taffish_die "select only one PATH option"
            if [ "$1" = --modify-path ]; then TAFFISH_MODIFY_PATH=yes; else TAFFISH_MODIFY_PATH=no; fi
            shift
            ;;
        --no-skill)
            [ "$TAFFISH_SKILL_CHOICE" != yes ] || taffish_die "--no-skill conflicts with --with-skill or --skill-links"
            TAFFISH_SKILL_CHOICE=no
            shift
            ;;
        --with-skill|--skill-links)
            [ "$TAFFISH_SKILL_CHOICE" != no ] || taffish_die "$1 conflicts with --no-skill"
            TAFFISH_SKILL_CHOICE=yes
            if [ "$1" = --skill-links ]; then
                case "${2:-}" in
                    all|detected|none) TAFFISH_SKILL_LINKS=$2 ;;
                    *) taffish_die "--skill-links requires all, detected or none" ;;
                esac
                shift
            fi
            shift
            ;;
        --prefix)
            [ "$#" -ge 2 ] || taffish_die "--prefix requires a value"
            TAFFISH_INSTALL_PREFIX=$2
            shift 2
            ;;
        --bin-dir)
            [ "$#" -ge 2 ] || taffish_die "--bin-dir requires a value"
            TAFFISH_INSTALL_BIN_DIR=$2
            shift 2
            ;;
        --taffish-home)
            [ "$#" -ge 2 ] || taffish_die "--taffish-home requires a value"
            TAFFISH_INSTALL_HOME=$2
            shift 2
            ;;
        --repo)
            [ "$#" -ge 2 ] || taffish_die "--repo requires a value"
            REPO=$2
            shift 2
            ;;
        --version)
            [ "$#" -ge 2 ] || taffish_die "--version requires a value"
            VERSION=$2
            shift 2
            ;;
        --provider)
            [ "$#" -ge 2 ] || taffish_die "--provider requires a value"
            TAFFISH_INSTALL_PROVIDER=$2
            shift 2
            ;;
        --raw-base-url)
            [ "$#" -ge 2 ] || taffish_die "--raw-base-url requires a value"
            TAFFISH_INSTALL_RAW_BASE_URL=$2
            shift 2
            ;;
        --os)
            [ "$#" -ge 2 ] || taffish_die "--os requires a value"
            TARGET_OS_OVERRIDE=$2
            shift 2
            ;;
        --arch)
            [ "$#" -ge 2 ] || taffish_die "--arch requires a value"
            TARGET_ARCH_OVERRIDE=$2
            shift 2
            ;;
        --taf-url)
            [ "$#" -ge 2 ] || taffish_die "--taf-url requires a value"
            TAF_URL=$2
            shift 2
            ;;
        --taffish-url)
            [ "$#" -ge 2 ] || taffish_die "--taffish-url requires a value"
            TAFFISH_URL=$2
            shift 2
            ;;
        --taffish-mcp-url)
            [ "$#" -ge 2 ] || taffish_die "--taffish-mcp-url requires a value"
            TAFFISH_MCP_URL=$2
            shift 2
            ;;
        --share-url)
            [ "$#" -ge 2 ] || taffish_die "--share-url requires a value"
            SHARE_URL=$2
            shift 2
            ;;
        --url)
            [ "$#" -ge 2 ] || taffish_die "--url requires a value"
            URL=$2
            shift 2
            ;;
        --archive)
            [ -n "${2:-}" ] || taffish_die "--archive requires a value"
            ARCHIVE=$2
            shift 2
            ;;
        --verify)
            [ "$#" -ge 2 ] || taffish_die "--verify requires a value"
            TAFFISH_INSTALL_VERIFY=$2
            shift 2
            ;;
        --checksum-file)
            [ "$#" -ge 2 ] || taffish_die "--checksum-file requires a value"
            CHECKSUM_FILE=$2
            shift 2
            ;;
        --checksum-url)
            [ "$#" -ge 2 ] || taffish_die "--checksum-url requires a value"
            CHECKSUM_URL=$2
            shift 2
            ;;
        --signature-file)
            [ "$#" -ge 2 ] || taffish_die "--signature-file requires a value"
            SIGNATURE_FILE=$2
            shift 2
            ;;
        --signature-url)
            [ "$#" -ge 2 ] || taffish_die "--signature-url requires a value"
            SIGNATURE_URL=$2
            shift 2
            ;;
        --release-key-file)
            [ "$#" -ge 2 ] || taffish_die "--release-key-file requires a value"
            RELEASE_KEY_FILE=$2
            shift 2
            ;;
        --release-key-url)
            [ "$#" -ge 2 ] || taffish_die "--release-key-url requires a value"
            RELEASE_KEY_URL=$2
            shift 2
            ;;
        --retry)
            [ "$#" -ge 2 ] || taffish_die "--retry requires a value"
            TAFFISH_INSTALL_RETRY=$2
            shift 2
            ;;
        --connect-timeout)
            [ "$#" -ge 2 ] || taffish_die "--connect-timeout requires a value"
            TAFFISH_INSTALL_CONNECT_TIMEOUT=$2
            shift 2
            ;;
        --config-profile)
            [ "$#" -ge 2 ] || taffish_die "--config-profile requires a value"
            TAFFISH_INSTALL_CONFIG_PROFILE=$2
            shift 2
            ;;
        --force-config)
            TAFFISH_INSTALL_CONFIG_FORCE=1
            shift
            ;;
        --force)
            TAFFISH_INSTALL_FORCE=1
            shift
            ;;
        --sif-cache-policy)
            [ "$#" -ge 2 ] || taffish_die "--sif-cache-policy requires a value"
            TAFFISH_INSTALL_SIF_CACHE_POLICY=$2
            shift 2
            ;;
        --shared-sif-cache)
            TAFFISH_INSTALL_SIF_CACHE_POLICY=shared
            shift
            ;;
        --show-runtime-license)
            TAFFISH_SHOW_RUNTIME_LICENSE=1
            shift
            ;;
        --accept-runtime-license)
            TAFFISH_ACCEPT_RUNTIME_LICENSE=1
            shift
            ;;
        --dry-run)
            TAFFISH_INSTALL_DRY_RUN=1
            shift
            ;;
        --no-update)
            TAFFISH_INSTALL_NO_UPDATE=1
            shift
            ;;
        --no-doctor)
            TAFFISH_INSTALL_NO_DOCTOR=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            taffish_die "unknown option: $1"
            ;;
    esac
done

TAFFISH_INSTALL_PROVIDER=$(taffish_normalize_provider "$TAFFISH_INSTALL_PROVIDER")
TAFFISH_INSTALL_CONFIG_PROFILE=$(taffish_normalize_config_profile "$TAFFISH_INSTALL_CONFIG_PROFILE")
TAFFISH_INSTALL_SIF_CACHE_POLICY=$(taffish_normalize_sif_cache_policy "$TAFFISH_INSTALL_SIF_CACHE_POLICY")
TAFFISH_INSTALL_VERIFY=$(taffish_normalize_verify_mode "$TAFFISH_INSTALL_VERIFY")
TAFFISH_INSTALL_RETRY=$(taffish_normalize_nonnegative_integer "--retry" "$TAFFISH_INSTALL_RETRY")
TAFFISH_INSTALL_CONNECT_TIMEOUT=$(taffish_normalize_positive_integer "--connect-timeout" "$TAFFISH_INSTALL_CONNECT_TIMEOUT")
[ -n "$TAFFISH_INSTALL_RAW_BASE_URL" ] && TAFFISH_INSTALL_RAW_BASE_URL=$(taffish_strip_trailing_slash "$TAFFISH_INSTALL_RAW_BASE_URL")
[ -n "$TARGET_OS_OVERRIDE" ] && TARGET_OS_OVERRIDE=$(taffish_normalize_target_os "$TARGET_OS_OVERRIDE")
[ -n "$TARGET_ARCH_OVERRIDE" ] && TARGET_ARCH_OVERRIDE=$(taffish_normalize_target_arch "$TARGET_ARCH_OVERRIDE")

[ -n "$ARCHIVE" ] && [ -n "$URL" ] && taffish_die "--archive and --url can't be used together"
[ -n "$CHECKSUM_FILE" ] && [ -n "$CHECKSUM_URL" ] && \
    taffish_die "--checksum-file and --checksum-url can't be used together"
[ -n "$SIGNATURE_FILE" ] && [ -n "$SIGNATURE_URL" ] && \
    taffish_die "--signature-file and --signature-url can't be used together"
[ -n "$RELEASE_KEY_FILE" ] && [ -n "$RELEASE_KEY_URL" ] && \
    taffish_die "--release-key-file and --release-key-url can't be used together"

if [ "$LOCAL_INSTALL" = 1 ]; then
    [ -z "$remote_option" ] || taffish_die "--local cannot be combined with $remote_option"
    taffish_resolve_local_archive
else
    taffish_resolve_platform_archive
fi
if [ -n "$ARCHIVE$URL" ] && [ -n "$SHARE_URL" ]; then
    taffish_warn "--share-url is ignored in bundle mode (--archive/--url)."
    SHARE_URL=
fi
if [ -n "$TAFFISH_PLATFORM_ARCHIVE" ] && [ -z "$ARCHIVE$URL" ]; then
    URL=$(taffish_raw_file_url "$(taffish_package_directory)/$TAFFISH_PLATFORM_ARCHIVE")
    if [ "$TAFFISH_INSTALL_PROVIDER" = github ] && taffish_official_raw_source_p && [ -z "$SHARE_URL" ]; then
        TAFFISH_RAW_FALLBACK_URL=$URL
        URL="https://github.com/$REPO/releases/download/$(taffish_version_tag)/$TAFFISH_PLATFORM_ARCHIVE"
    fi
    case "$TAFFISH_INSTALL_PROVIDER:$TAFFISH_PLATFORM_ARCHIVE" in
        gitee:*-darwin-arm64.tar.xz) TAFFISH_ARCHIVE_PARTS=1 ;;
    esac
fi
if [ "$TAFFISH_SHOW_RUNTIME_LICENSE" = 1 ] && [ -z "$ARCHIVE$URL" ]; then
    taffish_die "--show-runtime-license requires a bundle or platform package"
fi
if [ -n "$TAFFISH_INSTALL_PREFIX$TAFFISH_INSTALL_BIN_DIR$TAFFISH_INSTALL_HOME" ] ||
   { [ "$TAFFISH_INSTALL_SCOPE" = user ] && [ -n "${TAFFISH_USER_HOME:-}" ]; } ||
   { [ "$TAFFISH_INSTALL_SCOPE" = system ] && [ -n "${TAFFISH_SYSTEM_HOME:-}${TAFFISH_SYSTEM_BIN_DIR:-}" ]; }; then
    TAFFISH_SKILL_CUSTOM=1
fi
taffish_resolve_install_paths
if [ "$TAFFISH_SHOW_RUNTIME_LICENSE" = 0 ] || [ "$TAFFISH_INSTALL_DRY_RUN" = 1 ]; then
    taffish_preflight_scope
    taffish_skill_plan
fi

if [ "$TAFFISH_INSTALL_DRY_RUN" = "1" ]; then
    taffish_print_dry_run
    exit 0
fi

case "$TAFFISH_PLATFORM_ARCHIVE" in
    *.tar.xz) if [ "$(uname -s)" = Darwin ]; then TAFFISH_ARCHIVE_TAR=/usr/bin/tar; fi ;;
esac
taffish_need_command "$TAFFISH_ARCHIVE_TAR"
taffish_need_command mktemp

TMPDIR_INSTALL=$(mktemp -d "${TMPDIR:-/tmp}/taffish-install.XXXXXX") || taffish_die "failed to create temp directory"
cleanup() {
    taffish_rollback_binary_transaction
    taffish_rollback_license_files
    taffish_release_install_lock
    [ -z "$TAFFISH_INSTALL_RECEIPT_TMP" ] || \
        rm -f "$TAFFISH_INSTALL_RECEIPT_TMP"
    rm -rf "$TMPDIR_INSTALL"
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

if [ -n "$ARCHIVE" ] || [ -n "$URL" ]; then
    TARBALL=$TMPDIR_INSTALL/taffish.tar
    if [ -n "$ARCHIVE" ]; then
        [ -f "$ARCHIVE" ] || taffish_die "archive does not exist: $ARCHIVE"
        cp "$ARCHIVE" "$TARBALL" || \
            taffish_die "failed to snapshot local archive: $ARCHIVE"
    elif [ "$TAFFISH_ARCHIVE_PARTS" = 1 ]; then
        taffish_download_archive_parts "$URL" "$TARBALL"
    elif [ -n "$TAFFISH_RAW_FALLBACK_URL" ]; then
        taffish_download_github_archive "$TARBALL"
    else
        taffish_download_file "$URL" "$TARBALL"
    fi
    if [ -n "$TAFFISH_PLATFORM_ARCHIVE" ] && [ -z "$TAFFISH_RAW_FALLBACK_URL" ]; then
        taffish_prepare_archive_verification default
        taffish_check_archive_digest "$TARBALL"
    fi
    STAGE_PARENT=$TMPDIR_INSTALL/stage
    case "$TAFFISH_PLATFORM_ARCHIVE" in
        *.tar.xz) tar_filter=J ;;
        *.tar.gz) tar_filter=z ;;
        *) tar_filter='' ;; # Custom archives are read from a local, seekable file.
    esac
    taffish_unpack_archive "$TARBALL" "$STAGE_PARENT" "$tar_filter"
    taffish_install_from_stage "$STAGE_PARENT"
else
    taffish_install_from_remote_raw
fi
if [ "$TAFFISH_SKILL_PROBLEM" = 1 ] && [ "$TAFFISH_SKILL_CHOICE" = yes ]; then
    taffish_die "core installed, but the requested Skill setup did not complete"
fi
