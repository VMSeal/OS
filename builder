#!/usr/bin/env zsh -e

REQUIRED_PROGRAMS=('docker')
SCRIPT_PATH="${0:A}"
SCRIPT_DIR="$(dirname "${0:A}")"
PROG="$0"

source "$SCRIPT_DIR"/.env

if [ -f "$SCRIPT_DIR"/.secrets.env ]; then
    source "$SCRIPT_DIR"/.secrets.env
else
    touch "$SCRIPT_DIR"/.secrets.env
    printf 'warning: no secrets were found; please add them to .secrets.env for %s to use them\n' "$PROG"
fi

CURL_SB_PROFILE=$(cat <<EOF
(version 1)
(deny default)

(import "system.sb")

(allow file-read*
    (subpath "/System")
    (subpath "/Library")
    (subpath "/opt/homebrew")
    (subpath "/usr")
    (subpath "/bin")
    
    (subpath "/etc")
    (subpath "/private/etc")
    
    (literal "/dev/null")

    (subpath "$SCRIPT_DIR/packages")
    (subpath "$SCRIPT_DIR/iso")
)

(allow file-write* (literal "/dev/null"))
(allow file-ioctl  (literal "/dev/null"))

(allow sysctl-read)

(allow process-exec
    (literal "/opt/homebrew/opt/curl/bin/curl")
    (subpath "/opt/homebrew/Cellar")
)

(allow signal (target same-sandbox))
(allow process-info*)

(allow network-outbound
    (literal "/private/var/run/mDNSResponder")
    (remote tcp)
    (remote udp)
)
EOF
)

function util::cloudflare::r2 {

    bucket_name="$1"
    url=""

    HOMEBREW_CURL='/opt/homebrew/opt/curl/bin/curl'
    BASE_URL="https://api.cloudflare.com/client/v4/accounts/$CLOUDFLARE_ACCOUNT_ID/r2/buckets"

    if [ ! -e "$HOMEBREW_CURL" ]; then
        printf "You need to use Homebrew's build of cURL for sandboxing to work properly.\n"
        exit 1
    fi

    args=("-H" "Authorization: Bearer $CLOUDFLARE_R2_PAT")
    args+=("-H" "cf-r2-jurisdiction: eu")
    content_type=""

    if [[ $2 =~ ^(un)?lock$ ]]; then

        payload='{"rules": [{"id": "lock", "condition": {"type": "Indefinite"}, "enabled": true, "prefix": ""}]}'

        if [[ $2 == "unlock" ]]; then
            payload='{"rules": [{"id": "lock", "condition": {"type": "Indefinite"}, "enabled": false, "prefix": ""}]}'
        fi

        url="$BASE_URL/$bucket_name/lock"
        args+=("-X" "PUT")
        args+=("-d" "$payload")

        content_type="application/json"
    elif [[ $2 == "object" ]]; then
        if [[ -z "$3" ]]; then
            printf "arguments are incomplete\n"
            return 1
        fi

        case "$3" in
            list)
                url="$BASE_URL/$bucket_name/objects"
                ;;
            upload)
                if [[ -z "$4" || -z "$5" ]]; then
                    printf "an object key and path needs to be provided, respectively\n"
                    return 1
                fi

                url="$BASE_URL/$bucket_name/objects/$4"
                args+=("-X" "PUT")
                args+=("--data-binary" "@$5")
                content_type="application/octet-stream"
                ;;
            remove)
                if [[ -z "$4" ]]; then
                    printf "an object key needs to be provided\n"
                    return 1
                fi
            
                url="$BASE_URL/$bucket_name/objects/$4"
                args+=("-X" "DELETE")
                ;;
            *)
                printf "bad action: $3\n"
                return 1
                ;;
        esac
    else
        printf "invalid action: $2\n" && return 1
    fi

    args+=("-H" "Content-Type: $content_type")
    args+=("-s")
    sandbox-exec -p "$CURL_SB_PROFILE" "$HOMEBREW_CURL" "$url" ${args[@]}
}

function util::enforce_required_programs {
    for requirement in $REQUIRED_PROGRAMS; do
        if ! command -v "$requirement" &> /dev/null; then
            printf 'Missing required program: %s\n' "$requirement"
            exit 1
        fi
    done
}

function util::get_commands {
    # yes, this is an ugly metaprogramming hack so we don't need to hardcode the arguments.
    grep '^function command::' "$SCRIPT_PATH" \
        | cut -d ' ' -f 2   \
        | cut -d ':' -f 3-  \
        | cut -d ':' -f 1,3 \
        | tr $'\n' ' '
}

function util::get_filename_extension {
    tmp=($(echo "$1" | tr '.' ' '))
    echo "${tmp[-1]}"
}

function TRAPZERR TRAPEXIT {
    for key_file in "$SCRIPT_DIR"/keys/*; do
        if [[ "$(util::get_filename_extension "$key_file")" != "pub" ]]; then
            rm -f "$key_file"
        fi
    done
}

function help {
    cmds=($(util::get_commands))

    printf 'Usage: '

    for cmd in $cmds; do
        printf '%s %s' "$PROG" "${cmd//:/ }"
        printf "\n       "
    done

    printf '\n'
    printf 'About: This is a wrapper for the Alpine build-tool `abuild` - which only works on Alpine.\n'
    printf '       To work around this, we talk to an Alpine Linux Docker container to use the real `abuild`.\n'
    printf '\n'
    printf '       In other words, this is a compatibility layer around `abuild`, and only a subset of features are supported.\n'
}

function command::checksum {
    docker compose up abuild-checksum
    docker compose cp abuild-checksum:/VMSealOS/aports/main/linux-vmseal/APKBUILD ./aports/main/linux-vmseal/
}

function command::init {
    docker compose up abuild-setup-only
}

function command::clean {
    docker compose down --remove-orphans || true
    docker compose rm   --stop   --force || true
    docker network rm os_default --force || true

    images=($(docker image ls --format 'json' | jq '.Repository' --raw-output | tr $'\n' ' '))
    images_to_delete=()

    if [[ ${#images[@]} -gt 0 ]]; then
        for image in $images; do
            if [[ $image =~ ^os-* ]]; then
                images_to_delete+=("$image")
            fi
        done

        docker image rm --force ${images_to_delete[@]} || true
    fi
    
    for volume in os_repo os_packages os_iso; do 
        docker volume rm --force "$volume" || true
    done

    rm -rf "$SCRIPT_DIR"/iso
    rm -rf "$SCRIPT_DIR"/packages
}

function command::kernel::config {
    service="kernel-config"
    kconfig="vmseal.aarch64.config"

    KCONFIG_FILENAME="$kconfig" docker compose     up "$service" --detach
    KCONFIG_FILENAME="$kconfig" docker compose attach "$service"
    
    if [ -f "$SCRIPT_DIR"/.config ]; then
        rm "$SCRIPT_DIR"/.config
    fi

    mv "$SCRIPT_DIR"/aports/main/linux-vmseal/"$kconfig" "$SCRIPT_DIR"/aports/main/linux-vmseal/"$kconfig.old"

    docker compose cp "$service":/VMSealOS/aports/main/linux-vmseal/src/"$KERNEL_EXTRACT_DIRNAME"/.config .
    mv "$SCRIPT_DIR"/.config "$SCRIPT_DIR"/aports/main/linux-vmseal/"$kconfig"
}

function command::kernel::build {
    ARCH="$arch" docker compose up abuild-build
    
    if [ -d "$SCRIPT_DIR"/packages ]; then
        rm -rf "$SCRIPT_DIR"/packages
    else
        mkdir "$SCRIPT_DIR"/packages
    fi

    docker compose cp abuild-build:/home/developer/packages/main "$SCRIPT_DIR"/packages
    printf 'built repo is available in ./packages/\n'
}

function command::iso::build {
    
    rm -rf "$SCRIPT_DIR"/iso

    docker compose up mkimage
    docker compose cp mkimage:/ISO/iso .
   
 
    if [ $(find "$SCRIPT_DIR"/iso -maxdepth 1 -type f | wc -l) -ne 1 ]; then
        printf 'currently only one ISO build at-a-time is supported\n'
        exit 1
    fi

    checksum="$(sha256sum "$SCRIPT_DIR"/iso/*.iso | cut -d ' ' -f 1)"
    mv "$SCRIPT_DIR"/iso/*.iso "$SCRIPT_DIR"/iso/vmseal.iso

    if [[ "$checksum" != "$(sha256sum "$SCRIPT_DIR"/iso/vmseal.iso | cut -d ' ' -f 1)" ]]; then
        printf 'ISO file corrupted after rename\n'
        exit 1
    fi

    printf 'ISO still matches: "%s"\n' "$checksum"
    ssh-keygen -Y sign -f "$VMSEAL_OS_SIGNING_KEY_FILE" -n file "$SCRIPT_DIR"/iso/vmseal.iso
}

function command::iso::upload {

    bucket_name="images"

    if [ ! -d "$SCRIPT_DIR"/iso ]; then
        printf 'you need to build ISOs before uploading any\n'
        exit 1
    fi

    printf 'cleaning old ISOs...\n'
    util::cloudflare::r2 "$bucket_name" unlock &> /dev/null
    
    util::cloudflare::r2 "$bucket_name" object remove "vmseal.iso"     &> /dev/null
    util::cloudflare::r2 "$bucket_name" object remove "vmseal.iso.sig" &> /dev/null

    printf 'uploading...\n'
    util::cloudflare::r2 "$bucket_name" object upload "vmseal.iso"     "$SCRIPT_DIR"/iso/vmseal.iso     
    util::cloudflare::r2 "$bucket_name" object upload "vmseal.iso.sig" "$SCRIPT_DIR"/iso/vmseal.iso.sig 
    
    util::cloudflare::r2 "$bucket_name" lock &> /dev/null
}

function command::pkg::upload {

    bucket_name="packages"
    
    if [[ -z "$CLOUDFLARE_R2_PAT" || -z "$CLOUDFLARE_ACCOUNT_ID" ]]; then
        printf 'you need to define $CLOUDFLARE_R2_PAT and $CLOUDFLARE_ACCOUNT_ID to deploy...\n'
        exit 1
    fi

    if [ ! -d "$SCRIPT_DIR"/packages ]; then
        printf 'you need to build the kernel/packages before deploying\n'
        exit 1
    fi

    util::cloudflare::r2 "$bucket_name" unlock &> /dev/null

    objects="$(util::cloudflare::r2 "$bucket_name" object list)"

    if [[ "$(echo "$objects" | jq -r '.success')" == "true" ]]; then
        keys=($(echo "$objects" | jq -r '.result[].key' | tr $'\n' ' '))

        for key in "${keys[@]}"; do
            util::cloudflare::r2 "$bucket_name" object remove "$key" &> /dev/null
        done
    fi
   
    prefix="$SCRIPT_DIR/packages/"
    for asset in "$SCRIPT_DIR"/packages/**/*; do
        # directories aren't supported
        if [ -d "$asset" ]; then
            continue
        fi

        key="${asset##$prefix}"
        echo "Deploying: $key"
        util::cloudflare::r2 "$bucket_name" object upload "$key" "$asset" &> /dev/null
    done
    
    util::cloudflare::r2 "$bucket_name" lock &> /dev/null
}

function main {

    # Start OrbStack if used for containers.
    if command -v orb &> /dev/null && [[ "$(orb status)" == "Stopped" ]]; then
        orb start
    fi

    [ ! -d "$SCRIPT_DIR"/keys ] && mkdir "$SCRIPT_DIR"/keys
    cp "$ABUILD_SIGNING_KEY_FILE" "$SCRIPT_DIR"/keys/

    if [[ $# -lt 1 ]]; then
        help && exit 1
    fi

    rest_args="${@:2}"
    cmd="command::$1"

    if [[ $2 =~ ^[a-z]+$ ]]; then
        cmd="$cmd::$2"
        rest_args="${@:3}"
    fi

    if ! which "$cmd" &> /dev/null; then
        help && exit 1
    fi

    "$cmd" $rest_args
}

util::enforce_required_programs && main "$@"
