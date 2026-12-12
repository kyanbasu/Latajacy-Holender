#!/usr/bin/env bash
# Export Latajacy Holender with a role-specific profile.
#
# Usage:
#   tools/export.sh <client|server> [cores] [--zip]
#
# The pack name and version are read from pack.toml, so the output is named
#   <name>-<version>-<role>.mrpack
# With --zip a plain archive is written instead:
#   <name>-<version>-<role>.zip
# containing mods/ and config/ at the root, for servers that do not use
# packwiz.
#
# A client export also refreshes <name>-<version>.mrpack (unless --zip) and
# restores the previous profile so packwiz-based servers keep pulling
# server-tuned configs.

set -euo pipefail

usage() {
    echo "Usage: $0 <client|server> [cores] [--zip]" >&2
    exit 1
}

[[ $# -ge 1 ]] || usage
role="${1,,}"
cores="${2:-}"
mode="${3:-}"
if [[ "$cores" == "--zip" || "$cores" == "zip" ]]; then
    mode="$cores"
    cores=""
fi
case "$role" in
    client|server) ;;
    *) usage ;;
esac
case "$mode" in
    ""|--zip|zip) ;;
    *) usage ;;
esac

cd "$(dirname "$0")/.."

python_bin="${PYTHON:-python3}"
command -v "$python_bin" >/dev/null 2>&1 || {
    echo "Python not found (set PYTHON to the interpreter to use)" >&2
    exit 1
}

name="$(sed -n 's/^[[:space:]]*name[[:space:]]*=[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' pack.toml | head -n1)"
version="$(sed -n 's/^[[:space:]]*version[[:space:]]*=[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' pack.toml | head -n1)"
if [[ -z "$name" || -z "$version" ]]; then
    echo "Could not read name/version from pack.toml" >&2
    exit 1
fi

if [[ "$mode" == "--zip" || "$mode" == "zip" ]]; then
    output="${name}-${version}-${role}.zip"
else
    output="${name}-${version}-${role}.mrpack"
fi
default_output="${name}-${version}.mrpack"

args=(--role "$role")
[[ -n "$cores" ]] && args+=(--cores "$cores")

# Files config_scale.py rewrites. Back them up for a client export so the
# repository is left in the profile the packwiz server expects.
role_files=(
    config/c2me.toml
    config/DistantHorizons.toml
    config/sodium-options.json
    config/world_preview/config.json
    config/sable-server.toml
    config/servercore/config.yml
)

backup_dir=""
tmp_dir=""
restore_profile() {
    if [[ -n "$backup_dir" && -d "$backup_dir" ]]; then
        for file in "${role_files[@]}"; do
            if [[ -f "$backup_dir/$file" ]]; then
                cp -p "$backup_dir/$file" "$file"
            fi
        done
        rm -rf "$backup_dir"
        backup_dir=""
    fi
}
cleanup() {
    restore_profile
    if [[ -n "$tmp_dir" && -d "$tmp_dir" ]]; then
        rm -rf "$tmp_dir"
        tmp_dir=""
    fi
}
trap cleanup EXIT

if [[ "$role" == "client" ]]; then
    backup_dir="$(mktemp -d)"
    for file in "${role_files[@]}"; do
        mkdir -p "$backup_dir/$(dirname "$file")"
        cp -p "$file" "$backup_dir/$file"
    done
fi

"$python_bin" tools/config_scale.py "${args[@]}"
packwiz refresh

if [[ "$mode" == "--zip" || "$mode" == "zip" ]]; then
    tmp_dir="$(mktemp -d)"
    packwiz modrinth export -o "$tmp_dir/pack.mrpack"
    "$python_bin" tools/export_zip.py "$tmp_dir/pack.mrpack" -o "$output" --role "$role"
    rm -rf "$tmp_dir"
    tmp_dir=""

    if [[ "$role" == "client" ]]; then
        restore_profile
        packwiz refresh
        echo "Exported $output (repository restored to the previous profile)"
    else
        echo "Exported $output (repository left in the server profile)"
    fi
else
    packwiz modrinth export -o "$output"

    if [[ "$role" == "client" ]]; then
        restore_profile
        packwiz refresh
        cp "$output" "$default_output"
        echo "Exported $output and $default_output (repository restored to the previous profile)"
    else
        echo "Exported $output (repository left in the server profile)"
    fi
fi
