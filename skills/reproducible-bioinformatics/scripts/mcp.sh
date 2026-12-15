#!/bin/sh
# Preserve the caller's mode environment, working directory and all three streams.
if [ "$#" -ne 0 ]; then
    printf '%s\n' 'Usage: mcp.sh < requests.jsonl (no arguments, MCP messages on stdin)' >&2
    exit 64
fi

binding_error() {
    printf '%s\n' 'Invalid TAFFISH Skill binding. Check the installation or set TAFFISH_MCP_BIN to a trusted absolute executable path.' >&2
    exit 126
}

# Read data in the installer's fixed format, keeping protocol stdin untouched.
read_binding() {
    IFS= read -r format && [ "$format" = taffish-skill-v1 ] &&
        IFS= read -r scope &&
        IFS= read -r server &&
        IFS= read -r home && [ "$home" = "$install_home" ] || return 1
    if IFS= read -r extra || [ -n "$extra" ]; then return 1; fi
    case $server in
        *[[:cntrl:]]*|*//*|*/../*|*/./*) return 1 ;;
        /*/taffish-mcp) [ ! -L "$server" ] || return 1 ;;
        *) return 1 ;;
    esac
    case $scope in
        user) export TAFFISH_USER_HOME="${TAFFISH_USER_HOME:-$home}" ;;
        system)
            export TAFFISH_SYSTEM_HOME="${TAFFISH_SYSTEM_HOME:-$home}"
            export TAFFISH_SYSTEM_BIN_DIR="${TAFFISH_SYSTEM_BIN_DIR:-${server%/*}}"
            ;;
        *) return 1 ;;
    esac
}

installed_binding() {
    # Resolve directory links in a subshell, independent of CDPATH and PATH.
    case $0 in
        /*) directory=${0%/*} ;;
        */*) directory=./${0%/*} ;;
        *) directory=. ;;
    esac
    scripts=$(CDPATH='' cd -P "$directory" && pwd -P) || binding_error
    install_home=${scripts%/share/skills/reproducible-bioinformatics/scripts}
    [ "$scripts" != "$install_home" ] || return 1
    receipt=$install_home/install-receipt.toml
    binding=$install_home/share/skills/.taffish-local
    # A partial installation must not silently fall through to a different server.
    if [ ! -e "$receipt" ] && [ ! -L "$receipt" ] && [ ! -e "$binding" ] && [ ! -L "$binding" ]; then
        return 1
    fi
    [ -f "$receipt" ] && [ ! -L "$receipt" ] &&
        [ -f "$binding" ] && [ ! -L "$binding" ] || binding_error
    read_binding <"$binding" || binding_error
}

if [ "${TAFFISH_MCP_BIN+x}" = x ]; then
    server=$TAFFISH_MCP_BIN
elif ! installed_binding; then
    # Some shells expand relative PATH entries to absolute names in command -v.
    # Skip these entries before lookup so changing projects cannot select a server.
    server=
    remaining=${PATH-}:
    while [ -n "$remaining" ]; do
        directory=${remaining%%:*}
        remaining=${remaining#*:}
        case $directory in
            /*) candidate=$directory/taffish-mcp ;;
            *) continue ;;
        esac
        if [ -f "$candidate" ] && [ -x "$candidate" ]; then
            server=$candidate
            break
        fi
    done
    if [ -z "$server" ]; then
        printf '%s\n' 'taffish-mcp was not found on PATH. Check the client environment or set TAFFISH_MCP_BIN to its absolute path.' \
            'If needed, install TAFFISH from https://github.com/taffish/taffish#quick-install' \
            'For public information without installation, visit https://taffish.github.io/' >&2
        exit 127
    fi
fi

case $server in
    /*) ;;
    *) printf '%s\n' 'Set TAFFISH_MCP_BIN to the absolute path of a trusted taffish-mcp executable.' >&2
       exit 126 ;;
esac
if [ ! -f "$server" ] || [ ! -x "$server" ] || [ "$server" -ef "$0" ]; then
    printf 'Check TAFFISH_MCP_BIN. Expected an executable taffish-mcp at %s\n' "$server" >&2
    exit 126
fi

exec "$server"
