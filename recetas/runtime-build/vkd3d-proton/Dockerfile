# Compilacion de vkd3d-proton para Lostreo (tarea #203): el d3d12 que trabaja con el dxgi de DXVK.
#
# Como DXVK, con mingw-w64 en su variante posix; widl, el compilador de IDL de Wine, viene en mingw-w64-tools.
FROM ubuntu:24.04

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
      git ca-certificates meson ninja-build glslang-tools python3 mingw-w64-tools \
      gcc-mingw-w64-x86-64-posix g++-mingw-w64-x86-64-posix \
      gcc-mingw-w64-i686-posix g++-mingw-w64-i686-posix \
    && update-alternatives --set x86_64-w64-mingw32-gcc /usr/bin/x86_64-w64-mingw32-gcc-posix \
    && update-alternatives --set x86_64-w64-mingw32-g++ /usr/bin/x86_64-w64-mingw32-g++-posix \
    && update-alternatives --set i686-w64-mingw32-gcc /usr/bin/i686-w64-mingw32-gcc-posix \
    && update-alternatives --set i686-w64-mingw32-g++ /usr/bin/i686-w64-mingw32-g++-posix \
    && rm -rf /var/lib/apt/lists/*

COPY build.sh /build.sh
# Los parches nuestros (pgs). Ver README.md.
COPY patches /patches
RUN chmod +x /build.sh
ENTRYPOINT ["/build.sh"]
