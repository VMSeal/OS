FROM alpine:latest

WORKDIR /VMSealOS
COPY . .

RUN adduser developer -Ss /bin/sh      && \
    apk add --no-cache                    \
        alpine-sdk                        \
        doas                              \
        ncurses-dev                    && \
    addgroup developer abuild          && \
    addgroup developer wheel           && \
    mkdir /home/developer/.abuild         \
          /home/developer/packages     && \
    echo 'permit nopass :wheel'           \
        > /etc/doas.conf               && \
    echo 'PACKAGER_PRIVKEY=/VMSealOS/keys/release.rsa' \
        > /etc/abuild.conf                          && \
    echo 'USE_CCACHE=1' >> /etc/abuild.conf         && \
    chown -R developer:abuild /VMSealOS             && \
    chown -R developer:abuild /home/developer       && \
    cp /VMSealOS/keys/*.pub /etc/apk/keys

USER developer
