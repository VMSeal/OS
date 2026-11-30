#!/usr/bin/env zsh

set -e

## -- Definitions --

SCRIPT_DIR="$(dirname "${0:A}")"
source "$SCRIPT_DIR"/_util.zsh

REPO_PATH='/VMSealOS'

WORKDIR="$HOME"/.mkiso
APKROOT="$WORKDIR"/apkroot

BUILD_ID="$(gen_id)"

export TMPDIR="$HOME/.tmpdir"
rm -rf "$TMPDIR" && mkdir -p "$TMPDIR"

## -- Tasks --

### Order matters inside $TASKS!
###
### IMPORTANT: DO NOT add `task::iso`; it is manually handled!
TASKS=('overlay' 'apkroot' 'kernel' 'apkindex' 'grub')

function task::kernel {
    update-kernel                                           \
        --media                                             \
        --modloopsign                                       \
        --apk-pubkey /etc/apk/keys/release.rsa.pub          \
        --cache-dir  "$APKROOT"/etc/apk/cache               \
        --keys-dir   "$APKROOT"/etc/apk/keys                \
        --flavor     "$_id"                                 \
        --arch       "$_build_arch"                         \
        --package    "linux-$_id"                           \
        --feature    "$_build_kernel_features"              \
        --repositories-file "$APKROOT"/etc/apk/repositories \
        "$_task_dir" 1>/dev/null
}

function task::apkroot {
    # setup $APKROOT; should be executed first.

    rm -rf "$APKROOT"

    mkdir -p "$APKROOT"/etc/apk/cache
    mkdir -p "$APKROOT"/etc/apk/keys

    cp /etc/apk/keys/*.pub "$APKROOT"/etc/apk/keys
    apk --arch "$ARCH" --root "$APKROOT" add --initdb --no-chown

    echo "$_build_repos" | tr ' ' $'\n' \
        > "$APKROOT"/etc/apk/repositories

    apk update --root "$APKROOT"
}

function task::apkindex {
    # build APKINDEX to be used in the live ISO
    
    apk_dir="$_task_dir"/apks
    apk_arch_dir="$apk_dir/$_build_arch"

    rm -rf "$apk_dir"
    mkdir -p "$apk_arch_dir"

    apk fetch                    \
        --link                   \
        --recursive              \
        --root "$APKROOT"        \
        --output "$apk_arch_dir" \
        $_build_live_pkgs 1>/dev/null

    apk index                                                    \
        --root "$APKROOT"                                        \
        --description "$_name ($_build_version/$_build_arch)"    \
        --rewrite-arch "$_build_arch"                            \
        --index  "$apk_arch_dir"/APKINDEX.tar.gz                 \
        --output "$apk_arch_dir"/APKINDEX.tar.gz                 \
        "$apk_arch_dir"/*.apk 1>/dev/null

    abuild-sign "$apk_arch_dir"/APKINDEX.tar.gz
    touch "$apk_dir"/.boot_repository
}

function task::overlay {
    cp -R "$_root_dir"/"$_build_overlay_dir" "$WORKDIR"

    sed -i 's$%APK_REPOS%$'"$_build_repos"'$' \
        "$WORKDIR"/"$_build_overlay_dir"/etc/local.d/livesetup.start

    local hostname
    hostname="$(cat "$_root_dir"/"$_build_overlay_dir"/etc/hostname | tr -d $'\n')"

    printf '==> Writing "%s.apkovl.tar.gz"...' "$hostname"

    tar -c --owner 0 --group 0 -C "$WORKDIR"/"$_build_overlay_dir" . | gzip -9n > "$_task_dir"/"$hostname".apkovl.tar.gz
    rm -rf "$WORKDIR"/"$_build_overlay_dir"
}

function task::grub {
    mkdir -p "$_task_dir"/boot/grub

    cat > "$_task_dir"/boot/grub/grub.cfg <<EOF
set timeout=$_build_grub_timeout
menuentry "$_name" {
    linux /boot/vmlinuz-$_id $_build_kernel_cmdline
    initrd /boot/initramfs-$_id
}
EOF

    apk fetch             \
        --quiet           \
        --stdout          \
        --root "$APKROOT" \
        grub-efi | tar -C "$WORKDIR" -zx usr/lib/grub

    mkdir -p "$_task_dir"/efi/boot
    
    cat > "$WORKDIR"/grub_early.cfg <<EOF
search --no-floppy --set=root --label $BUILD_ID
set prefix=(\$root)/boot/grub
EOF
    grub-mkimage                                                  \
        --config="$WORKDIR"/grub_early.cfg                        \
        --directory="$WORKDIR"/usr/lib/grub/"$_build_grub_format" \
        --prefix='/boot/grub'                                     \
        --output="$_task_dir"/efi/boot/"$_build_grub_img"         \
        --format="$_build_grub_format"                            \
        --compression='xz'                                        \
        $_build_grub_mods
}

function task::iso {
    local out="$_build_out_dir"/"$_build_out_filename"
    
    mformat -i "$_task_dir"/boot/grub/efi.img -C -f 1440 -N 0     ::
    mcopy   -i "$_task_dir"/boot/grub/efi.img -s "$_task_dir"/efi ::

    xorrisofs                   \
        -quiet                  \
        -output "$out"          \
        -full-iso9660-filenames \
        -joliet                 \
        -rational-rock          \
        -sysid LINUX            \
        -volid "$BUILD_ID"      \
        -eltorito-alt-boot      \
        -e 'boot/grub/efi.img'  \
        -no-emul-boot           \
        -isohybrid-gpt-basdat   \
        -follow-links           \
        "$_task_dir"
}

## -- Entrypoint --

# $1 = path to manifest.json

function main {
    _root_dir="$(dirname "$1")"

    _name="$(manifest.json name)"
    _version="$(manifest.json version)"
    _id="$(manifest.json id)"
    _build_arch="$(manifest.json build:arch)"
    _build_out_dir="$(manifest.json build:out-dir)"
    _build_overlay_dir="$(manifest.json build:overlay-dir)"
    _build_live_pkgs=($(manifest.json build:live-pkgs))
    _build_repos=($(manifest.json build:repos))
    _build_kernel_cmdline="$(manifest.json build:kernel:cmdline)"
    _build_kernel_features=($(manifest.json build:kernel:features))
    _build_grub_timeout="$(manifest.json build:grub:timeout)"
    _build_grub_mods=($(manifest.json build:grub:mods))
    _build_grub_format="$(manifest.json build:grub:format)"
    _build_grub_img="$(manifest.json build:grub:image)"

    _build_out_filename="$_id-$_build_arch.iso"

    if [ -d "$WORKDIR" ]; then
        rm -rf "$WORKDIR"
    fi

    if [ -d "$_build_out_dir" ]; then
        rm -rf "$_build_out_dir"
    fi

    mkdir -p "$WORKDIR"
    mkdir -p "$_build_out_dir"

    task_dirs=()

    ## -- Start building --
    for task in $TASKS; do
        _task_dir="$WORKDIR"/"$(gen_id).task"
        mkdir -p "$_task_dir"

        printf "=> Task: '%s'\n" "$task"
        printf '==> ...\n'
        task::"$task" && printf "OK!\n"

        task_dirs+=("$_task_dir")
    done

    ## -- Finish up; handle the final task: creating the bootable ISO --

    final_task_dir="$WORKDIR"/"$(gen_id).task"
    mkdir -p "$final_task_dir"

    ### merge the collective outputs of all tasks

    for task_dir in $task_dirs; do
       
        # skip empty task outputs 
        if [ $(find "$task_dir" -iname '*' -maxdepth 1 | wc -l) -lt 2 ]; then
            continue
        fi

        for entry in "$task_dir"/*; do
            cp -LRs "$entry" "$final_task_dir"
        done
    done
    
    echo "$_id-$_version $(date -u +%y%m%d)" > "$final_task_dir"/.alpine-release
    _task_dir="$final_task_dir"

    printf "=> Building final ISO...\n"
    task::iso
}

main "$REPO_PATH"/manifest.json
