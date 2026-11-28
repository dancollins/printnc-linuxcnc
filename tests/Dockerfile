# LinuxCNC's standalone G-code interpreter (rs274) for testing the config's
# subroutines and remaps. Same distribution, package source and version as
# the machine's Pi.
#
#   docker build -t printnc-sim tests
#   docker run --rm -v "$PWD":/work printnc-sim          # from the repo root
FROM debian:trixie

# linuxcnc.org's archive key ("LinuxCNC Archive Signing Key",
# 0CE3 E444 25B1 1F87 1BBC C6F5 E43B 5A8E 78CC 2927), copied from the Pi.
COPY linuxcnc-keyring.pgp /usr/share/keyrings/linuxcnc-keyring.pgp

# Keep in step with the Pi: apt-cache policy linuxcnc-uspace
ARG LINUXCNC_VERSION=1:2.9.10

ARG DEBIAN_FRONTEND=noninteractive
RUN printf 'Types: deb\nURIs: http://www.linuxcnc.org\nSuites: trixie\nComponents: base 2.9-uspace\nSigned-By: /usr/share/keyrings/linuxcnc-keyring.pgp\n' \
        > /etc/apt/sources.list.d/linuxcnc.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends linuxcnc-uspace=${LINUXCNC_VERSION} \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work
ENTRYPOINT ["/work/tests/run.sh"]
