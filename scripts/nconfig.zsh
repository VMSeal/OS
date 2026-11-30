#!/usr/bin/env zsh

REPO_PATH="/VMSealOS"

source /scripts/_util.zsh

function main {
    local apkbuild_root="$REPO_PATH"/aports/main/linux-vmseal

    cd "$apkbuild_root"
    abuild deps

    local kconfig
    kconfig="$(manifest.json id).$(manifest.json build:arch).config"

    local src="$apkbuild_root"/src/linux-7.3
    
    cp "$apkbuild_root"/"$kconfig" "$src"/.config
    cd "$src"

    local arch
    arch="$(manifest.json build:arch)"

    case "$arch" in
        aarch64) arch='arm64' ;;
    esac

    ARCH="$arch" make nconfig
}

main
