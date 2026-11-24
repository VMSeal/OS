profile_vmseal() {
    kernel_flavors="vmseal"
    kernel_cmdline="console=tty0"
    initfs_cmdline="modules=loop,squashfs,sd-mod,usb-storage quiet"
    initfs_features="ata base bootchart cdrom dhcp ext4 mmc scsi squashfs usb virtio"
    modloop_sign=yes
    grub_mod="all_video disk part_gpt part_msdos linux normal configfile search search_label efi_gop fat iso9660 cat echo ls test true help gzio"
    apks="alpine-base apk-cron busybox dhcpcd doas e2fsprogs kbd-bkeymaps network-extras openssl tzdata wget"
    apkovl="genapkovl-vmseal.sh"
    hostname="vmseal.internal"
    output_format="iso"
    image_ext="iso"
}

