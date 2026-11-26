#!/bin/sh -e

HOSTNAME="$1"
if [ -z "$HOSTNAME" ]; then
	echo "usage: $0 hostname"
	exit 1
fi

cleanup() {
	rm -rf "$tmp"
}

makefile() {
	OWNER="$1"
	PERMS="$2"
	FILENAME="$3"
	cat > "$FILENAME"
	chown "$OWNER" "$FILENAME"
	chmod "$PERMS" "$FILENAME"
}

rc_add() {
	mkdir -p "$tmp"/etc/runlevels/"$2"
	ln -sf /etc/init.d/"$1" "$tmp"/etc/runlevels/"$2"/"$1"
}

tmp="$(mktemp -d)"
trap cleanup EXIT

mkdir -p "$tmp"/etc
makefile root:root 0644 "$tmp"/etc/hostname <<EOF
$HOSTNAME
EOF

mkdir -p "$tmp"/etc/network
makefile root:root 0644 "$tmp"/etc/network/interfaces <<EOF
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

mkdir -p "$tmp"/etc/apk
makefile root:root 0644 "$tmp"/etc/apk/world <<EOF
alpine-base
doas
EOF

rc_add devfs sysinit
rc_add dmesg sysinit
rc_add mdev sysinit
rc_add hwdrivers sysinit
rc_add modloop sysinit

rc_add hwclock boot
rc_add modules boot
rc_add sysctl boot
rc_add hostname boot
rc_add bootmisc boot
rc_add syslog boot

rc_add mount-ro shutdown
rc_add killprocs shutdown
rc_add savecache shutdown

rc_add local default

touch           "$tmp"/etc/.default_boot_services
chown root:root "$tmp"/etc/.default_boot_services
chmod      0644 "$tmp"/etc/.default_boot_services

mkdir "$tmp"/etc/autosetup

makefile root:root 0644 "$tmp"/etc/autosetup/answers <<EOF
KEYMAPOPTS=none
HOSTNAMEOPTS=vmseal.internal
DEVDOPTS=mdev
INTERFACESOPTS="auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp"
DNSOPTS="-d example.com 9.9.9.9"
TIMEZONEOPTS="UTC"
PROXYOPTS=none
NTPOPTS=busybox
APKREPOSOPTS="-1 https://packages.vmseal.org/main"
USEROPTS="-a -g audio,video,netdev vmseal"
SSHDOPTS=none
XENDOM0OPTS=none
DISKOPTS="-m sys -k vmseal /dev/vdb"
LBUOPTS=none
EOF

[ ! -d "$tmp"/etc/local.d ] && mkdir "$tmp"/etc/local.d

makefile root:root 0755 "$tmp"/etc/local.d/autosetup.start <<EOF
#!/bin/sh

set -o errexit
set -o nounset

# run once
rm -f /etc/local.d/autosetup.start
rm -f /etc/runlevels/default/local

ERASE_DISKS=/dev/vdb setup-alpine -ef /etc/autosetup/answers
rm -rf /etc/autosetup

apk update && apk upgrade

mount /dev/vdb3 /mnt

mkdir -p /mnt/etc
mkdir -p /mnt/etc/runlevels/default
mkdir -p /mnt/usr/lib
mkdir -p /mnt/etc/lightdm/
mkdir -p /mnt/etc/local.d

cat > /mnt/etc/os-release <<__EOF__
NAME="VMSeal/OS"
ID=alpine-vmseal
VERSION_ID=edge
PRETTY_NAME="VMSeal/OS"
HOME_URL="https://vmseal.org"
BUG_REPORT_URL="https://github.com/VMSeal/os/issues"
__EOF__

cat > /mnt/etc/doas.conf <<__EOF__
permit nopass :wheel cmd /sbin/reboot
permit nopass :wheel cmd /sbin/poweroff
permit nopass :wheel cmd /sbin/apk args update
permit nopass :wheel cmd /sbin/apk args upgrade
__EOF__

cat > /mnt/etc/sysctl.conf <<__EOF__
kernel.kptr_restrict = 2
kernel.yama.ptrace_scope = 3
__EOF__

cat > /mnt/etc/motd <<__EOF__
Welcome to VMSeal/OS!

VMSeal/OS is derived from Alpine Linux, and hence supports all of Alpine's
tools and utilities like APK, etc.
__EOF__

cat > /mnt/etc/lightdm/lightdm.conf <<__EOF__
[LightDM]
# ...

[Seat:*]
autologin-user=vmseal
autologin-user-timeout=0
autologin-in-background=false
autologin-session=xfce
__EOF__

rc-update add local
cp /etc/runlevels/default/local /mnt/etc/runlevels/default/local

cat > /mnt/etc/local.d/postinstall.start <<__EOF__

## -- This script runs AFTER VMSeal/OS has been installed to disk! --

# run once
rm -f /etc/local.d/postinstall.start
rm -f /etc/runlevels/default/local

passwd -l root   || true
passwd -l vmseal || true

BROWSER=chromium setup-desktop xfce

/sbin/reboot
__EOF__

chmod +x /mnt/etc/local.d/postinstall.start

umount /mnt

/sbin/poweroff
EOF

tar -c -C "$tmp" etc | gzip -9n > $HOSTNAME.apkovl.tar.gz
