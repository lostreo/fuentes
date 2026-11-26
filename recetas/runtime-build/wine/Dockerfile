# Construccion de Wine para Play GameSpace.
#
# Base Ubuntu 24.04 a proposito: su glibc es la 2.39, exactamente la del rootfs
# aarch64 del dispositivo. Box64 envuelve la libc nativa en lugar de emularla, asi
# que los simbolos que Wine exija tienen que existir alli; construir contra una
# glibc mas nueva produciria fallos de version de simbolo en tiempo de ejecucion.
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential flex bison gcc-mingw-w64-x86-64 gcc-mingw-w64-i686 \
      ca-certificates curl xz-utils pkg-config \
      libx11-dev libxext-dev libxrandr-dev libxi-dev libxcursor-dev \
      libxinerama-dev libxcomposite-dev libxfixes-dev libxrender-dev \
      libxkbcommon-dev libwayland-dev \
      libfreetype-dev libfontconfig-dev libgnutls28-dev \
      libgl-dev libglu1-mesa-dev libvulkan-dev libegl-dev \
      libasound2-dev libpulse-dev libsdl2-dev \
      libcups2-dev libgstreamer1.0-dev \
      libgstreamer-plugins-base1.0-dev libosmesa6-dev libkrb5-dev \
    && rm -rf /var/lib/apt/lists/*

COPY build.sh /build.sh
# #322: el sha256 del tarball de Wine, que build.sh comprueba si esta.
COPY fuentes.sha256 /fuentes.sha256
# Parches sobre el fuente oficial, de upstream o nuestros (pgs); build.sh los aplica
# en orden. Cada uno se explica en patches/README.md.
COPY patches /patches
RUN chmod +x /build.sh
ENTRYPOINT ["/build.sh"]
