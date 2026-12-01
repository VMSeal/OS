#!/usr/bin/env zsh

REPO_PATH='/VMSealOS'

function main {
    local base_path="$REPO_PATH/aports/main/linux-vmseal"
    local config_checksum="$(sha512sum "$base_path/vmseal.aarch64.config" | cut -d ' ' -f1)"
    local checksum_only=
    
    if [[ $CHECKSUM_ONLY == 'true' ]]; then
        checksum_only=true
    fi

    cd "$REPO_PATH"/aports/main/linux-vmseal

    if [[ $checksum_only == true ]] || ! grep '^\s*'"$config_checksum" <"$base_path"/APKBUILD &> /dev/null; then
        abuild checksum
    fi

    if [[ $checksum_only != true && $(find "$REPO_PATH"/aports/main/linux-vmseal -type d | wc -l) -lt 2 ]]; then
        abuild fetch && abuild unpack && abuild prepare
    fi
}

main "$@"
