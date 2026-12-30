# Imagen de la receta de Box64 (#276): Ubuntu 24.04 de x86_64 con el GCC 13.3 cruzado para aarch64 y la glibc 2.39 de arm64
# —la versión del rootfs del runtime— para compilar Box64 en minutos, sin emular arm64. El de Winlator se compiló con el GCC
# 13.3.0 nativo de Ubuntu 24.04 (su .comment); el nativo y el cruzado dan el mismo código (comprobado con un fichero, README).
#   docker build -t pgs-box64-build runtime-build/box64
FROM ubuntu:24.04
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
        gcc-aarch64-linux-gnu g++-aarch64-linux-gnu binutils-aarch64-linux-gnu libc6-dev-arm64-cross \
        cmake make python3 file patch ca-certificates \
    && rm -rf /var/lib/apt/lists/*
