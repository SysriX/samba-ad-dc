# Samba Active Directory Domain Controller, built from the official Samba
# release tarball (signature verified) on Debian 12.

ARG DEBIAN_RELEASE=bookworm

########################################################################
# Build stage
########################################################################
FROM debian:${DEBIAN_RELEASE}-slim AS build

ARG SAMBA_VERSION=4.25.3
# "Samba Distribution Verification Key <samba-bugs@samba.org>"
ARG SAMBA_GPG_FPR=81F5E2832BD2545A1897B713AA99442FB680B620

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg xz-utils \
      build-essential pkg-config perl python3 python3-dev \
      flex bison libparse-yapp-perl libtasn1-bin \
      libacl1-dev libattr1-dev libarchive-dev libblkid-dev libbsd-dev \
      libcap-dev libgnutls28-dev libgpgme11-dev libicu-dev libjansson-dev \
      libkeyutils-dev libldap2-dev liblmdb-dev libpam0g-dev libpopt-dev \
      libreadline-dev libtasn1-dev libtirpc-dev libunwind-dev uuid-dev \
      zlib1g-dev \
      python3-cryptography python3-dnspython python3-iso8601 \
      python3-markdown python3-pyasn1 python3-setproctitle \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /src
RUN set -eux; \
    curl -fsSLO "https://download.samba.org/pub/samba/stable/samba-${SAMBA_VERSION}.tar.gz"; \
    curl -fsSLO "https://download.samba.org/pub/samba/stable/samba-${SAMBA_VERSION}.tar.asc"; \
    curl -fsSL -o samba-pubkey.asc "https://download.samba.org/pub/samba/samba-pubkey.asc"; \
    export GNUPGHOME="$(mktemp -d)"; \
    gpg --batch --import samba-pubkey.asc; \
    gpg --batch --fingerprint "${SAMBA_GPG_FPR}"; \
    gunzip "samba-${SAMBA_VERSION}.tar.gz"; \
    gpg --batch --status-fd 1 --verify "samba-${SAMBA_VERSION}.tar.asc" "samba-${SAMBA_VERSION}.tar" \
      | grep -q "VALIDSIG ${SAMBA_GPG_FPR}"; \
    tar xf "samba-${SAMBA_VERSION}.tar"; \
    rm -rf "$GNUPGHOME" "samba-${SAMBA_VERSION}.tar"

WORKDIR /src/samba-${SAMBA_VERSION}
RUN ./configure \
      --prefix=/usr/local \
      --enable-fhs \
      --sysconfdir=/etc \
      --localstatedir=/var \
      --with-piddir=/run/samba \
      --with-sockets-dir=/run/samba \
      --without-systemd \
      --disable-cups \
      --disable-iprint \
      --disable-glusterfs \
      --disable-cephfs \
      --disable-spotlight \
      --with-shared-modules='!vfs_snapper' \
 && make -j"$(nproc)" \
 && make install DESTDIR=/out \
 && rm -rf /out/var /out/run \
 && find /out -maxdepth 3 -type d

# Work out which Debian packages provide the shared libraries the built
# binaries need, so the runtime stage installs exactly those.
RUN set -eu; \
    export LD_LIBRARY_PATH=/out/usr/local/lib:/out/usr/local/lib/samba:/out/usr/local/lib/samba/private; \
    find /out -type f \( -perm -u+x -o -name '*.so*' \) -print0 \
      | xargs -0 -r -n1 sh -c 'ldd "$1" 2>/dev/null || true' _ \
      | awk '/=> \// {print $3}' | grep -v '^/out/' | sort -u > /tmp/libs.txt; \
    while read -r lib; do \
      dpkg -S "$lib" 2>/dev/null || dpkg -S "${lib#/usr}" 2>/dev/null || dpkg -S "/usr${lib}" 2>/dev/null \
        || { echo "no package owns $lib" >&2; exit 1; }; \
    done < /tmp/libs.txt > /tmp/owners.txt; \
    cut -d: -f1 /tmp/owners.txt | tr ',' '\n' | tr -d ' ' | sort -u > /out/runtime-packages.txt; \
    echo "runtime packages:"; cat /out/runtime-packages.txt

########################################################################
# Runtime stage
########################################################################
FROM debian:${DEBIAN_RELEASE}-slim

ARG SAMBA_VERSION=4.25.3
LABEL org.opencontainers.image.title="samba-ad-dc" \
      org.opencontainers.image.description="Samba ${SAMBA_VERSION} Active Directory Domain Controller (built from source)" \
      org.opencontainers.image.version="${SAMBA_VERSION}" \
      org.opencontainers.image.source="https://github.com/SysriX/samba-ad-dc" \
      org.opencontainers.image.licenses="GPL-3.0-or-later"

ENV DEBIAN_FRONTEND=noninteractive \
    PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

COPY --from=build /out/runtime-packages.txt /tmp/runtime-packages.txt
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      $(cat /tmp/runtime-packages.txt) \
      python3 python3-cryptography python3-dnspython python3-iso8601 \
      python3-markdown python3-pyasn1 python3-setproctitle \
      acl attr ca-certificates dnsutils iproute2 krb5-user ldb-tools procps tini \
 && rm -rf /var/lib/apt/lists/* /tmp/runtime-packages.txt

COPY --from=build /out/ /
RUN rm -f /runtime-packages.txt \
 && ldconfig \
 && samba --version \
 && samba-tool --version \
 && mkdir -p /etc/samba /var/lib/samba /var/log/samba /var/cache/samba /run/samba /run/lock/samba

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

VOLUME ["/etc/samba", "/var/lib/samba", "/var/log/samba"]
EXPOSE 53/tcp 53/udp 88/tcp 88/udp 135/tcp 137/udp 138/udp 139/tcp 389/tcp 389/udp 445/tcp 464/tcp 464/udp 636/tcp 3268/tcp 3269/tcp 49152-49300/tcp

HEALTHCHECK --interval=60s --timeout=10s --start-period=120s --retries=3 \
  CMD bash -c '</dev/tcp/127.0.0.1/389' || exit 1

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
