FROM alpine:latest

WORKDIR /ISO

COPY ./mkimage /ISO
COPY ./keys /keys
COPY ./patches /patches


RUN adduser developer -Ss /bin/sh      && \
    apk add --no-cache                    \
        abuild                            \
        doas                              \
        xorriso                           \
        grub                              \
        squashfs-tools                    \
        mtools                            \
        alpine-conf                    && \
    addgroup developer abuild          && \
    addgroup developer wheel           && \
    mkdir /home/developer/.abuild      && \
    patch -p1 $(which update-kernel)      \
        /patches/update-kernel.patch   && \
    echo 'permit nopass :wheel'           \
        > /etc/doas.conf               && \
    echo 'PACKAGER_PRIVKEY=/keys/release.rsa'     \
        > /etc/abuild.conf                     && \
    chown -R developer:abuild /ISO             && \
    chown -R developer:abuild /keys            && \
    chown -R developer:abuild /home/developer  && \
    mkdir -p /etc/apk/keys                     && \
    cp /keys/*.pub /etc/apk/keys               && \
    echo 'https://packages.vmseal.org/main'       \
        >> /etc/apk/repositories               && \
    apk update

USER developer

