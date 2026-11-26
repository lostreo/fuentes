# Construccion de un DOSBox nativo de ARM64 para Play GameSpace (tarea #93).
#
# Imagen arm64 a proposito, emulada por Docker: se compila "en nativo" para aarch64 y las
# comprobaciones de meson que ejecutan programas funcionan. Ubuntu 24.04 porque su glibc es
# la 2.39 y su libstdc++ la 6.0.32, exactamente las del rootfs del dispositivo: el binario se
# carga con el ld.so de ese rootfs y enlaza sus librerias.
FROM --platform=linux/arm64 ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive

# Solo cabeceras y lo que no trae el rootfs en estatico:
# - X11, Xext y ALSA: SDL2 las abre con dlopen en el movil (estan en el rootfs).
# - asio y opusfile: dependencias que Staging solo acepta del sistema; se enlazan estaticas.
# - zlib y libpng: estan en el rootfs; se enlazan dinamicas.
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential ca-certificates curl git pkg-config cmake ninja-build meson python3 \
      libx11-dev libxext-dev libxrandr-dev libxi-dev libxfixes-dev libxcursor-dev \
      libasound2-dev \
      libasio-dev libopusfile-dev libopus-dev libogg-dev \
      zlib1g-dev libpng-dev \
      file binutils patch \
    && rm -rf /var/lib/apt/lists/*

COPY build.sh /build.sh
# Parches nuestros (pgs) sobre SDL2; build.sh los aplica. Cada uno se explica en el README.
COPY patches /patches
RUN chmod +x /build.sh
ENTRYPOINT ["/build.sh"]
