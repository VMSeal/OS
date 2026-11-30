#!/usr/bin/env zsh

SCRIPT_DIR="$(dirname "${0:A}")"
REPO_PATH="/VMSealOS"

function util::jq {
    if [[ $1 =~ '^.*\[\]$' ]]; then
        jq -rM "$1"<"$2" | tr $'\n' ' '
    else
        jq -rM "$1"<"$2"
    fi
}

function manifest.json {
    local manifest="$REPO_PATH"/manifest.json

    case "$1" in
        name|version|id) util::jq ".$1" "$manifest" ;;

        build:arch)        util::jq '.build.arch'        "$manifest" ;;
        build:out-dir)     util::jq '.build.out_dir'     "$manifest" ;;
        build:overlay-dir) util::jq '.build.overlay_dir' "$manifest" ;;

        build:live-pkgs)   util::jq '.build.live_packages[]' "$manifest" ;;
        build:repos)       util::jq '.build.repositories[]'  "$manifest" ;;

        build:kernel:cmdline)    util::jq '.build.kernel.cmdline'    "$manifest" ;;
        build:kernel:features)   util::jq '.build.kernel.features[]' "$manifest" ;;
        
        build:grub:timeout) util::jq '.build.grub.timeout' "$manifest" ;;
        build:grub:format)  util::jq '.build.grub.format'  "$manifest" ;;
        build:grub:image)   util::jq '.build.grub.image'   "$manifest" ;;
        build:grub:mods)    util::jq '.build.grub.mods[]'  "$manifest" ;;
    esac
}

function gen_id {
    python3 -c 'import secrets; print(secrets.token_hex(8), end="")'
}
