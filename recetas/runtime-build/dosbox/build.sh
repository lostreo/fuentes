#!/bin/bash
# Construye DOSBox Staging para aarch64 contra la glibc del rootfs y deja un tar en /out.
#
# Por que: el DOSBox que trae GOG es un DOSBox.exe de Windows, y aqui corria dentro de Wine y
# traducido por Box64. DOOM iba, como mucho, a 1/8 de su velocidad (tarea #91). Uno nativo se
# salta Box64 y Wine (tarea #93).
set -euo pipefail

# La 0.82.2 y no la 0.83.0: desde la 0.83 Staging compila con CMake, que exige OpenGL, FluidSynth,
# MT-32 y SDL2_image sin opcion de quitarlos (el binario pediria libGL.so.1, que el movil no tiene),
# y su meson.build ya no lo prueba nadie: cita resources/shaders/misc, que no existe. La 0.82.2 aun
# se compila con meson en su CI, tambien para aarch64.
STAGING_VERSION="${STAGING_VERSION:-v0.82.2}"
SDL2_VERSION="${SDL2_VERSION:-2.32.10}"
JOBS="${JOBS:-$(nproc)}"
OUT=/out
PREFIX=/opt/dosbox

echo "=============================================="
echo " DOSBox Staging : $STAGING_VERSION"
echo " SDL2           : $SDL2_VERSION"
echo " Paralelismo    : $JOBS"
echo " Maquina        : $(uname -m), $(ldd --version | head -1)"
echo "=============================================="
cd /tmp

# #589: la fecha de lo compilado y de los ficheros del paquete no es la de compilar, sino la del commit de la etiqueta de
# Staging, que sale del propio clon: dos compilaciones, el mismo dosbox.tar.gz byte a byte. Hasta la #589, el paquete llevaba la
# hora de instalar de cada fichero y la de empaquetar en la cabecera gzip. Exportada antes de SDL2: los dos compiladores la ven.
if [ ! -d staging ]; then
  echo "--> descargando DOSBox Staging"
  git clone -q --depth 1 --branch "$STAGING_VERSION" https://github.com/dosbox-staging/dosbox-staging staging
fi
export SOURCE_DATE_EPOCH=$(git -C staging log -1 --format=%ct)
echo "--> SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH ($(date -u -d "@$SOURCE_DATE_EPOCH" '+%Y-%m-%d %H:%M:%S') UTC), la de $STAGING_VERSION"

# --- SDL2, estatica ----------------------------------------------------------------------------
# Solo lo que hay en el movil: X11 (contra nuestro servidor X) y ALSA (contra el plugin
# android_aserver, #66), las dos abiertas con dlopen. Sin OpenGL ni Vulkan: el rootfs no trae
# libGL ni libEGL (#89), asi que el renderer es el de software, que dibuja por MIT-SHM.
if [ ! -f "SDL2-$SDL2_VERSION.tar.gz" ]; then
  echo "--> descargando SDL2"
  curl -fSL -o "SDL2-$SDL2_VERSION.tar.gz" \
    "https://github.com/libsdl-org/SDL/releases/download/release-$SDL2_VERSION/SDL2-$SDL2_VERSION.tar.gz"
fi
rm -rf "SDL2-$SDL2_VERSION" sdl-build
# GNU tar no puede crear ficheros en este contenedor: arm64 emulado por Docker en Windows, da
# "Cannot open: Invalid argument" en cada uno. Se extrae y se empaqueta con Python.
python3 -c "import tarfile,sys; tarfile.open(sys.argv[1]).extractall(filter='tar')" "SDL2-$SDL2_VERSION.tar.gz"
# 0001-pgs: con el plugin android_aserver, ALSA queda con un periodo de 1024 frames y un bufer de 768,
# y con periodos que no caben en el bufer no suena nada (medido). SDL pasa a escribir de bufer en bufer.
for p in /patches/*.patch; do
  echo "--> parche $(basename "$p")"
  patch -d "SDL2-$SDL2_VERSION" -p1 --no-backup-if-mismatch < "$p"
done
echo "--> compilando SDL2"
cmake -S "SDL2-$SDL2_VERSION" -B sdl-build -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/opt/sdl2 \
  -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_STATIC_PIC=ON -DSDL_TEST=OFF -DSDL_TESTS=OFF \
  -DSDL_X11=ON -DSDL_X11_SHARED=ON \
  -DSDL_WAYLAND=OFF -DSDL_KMSDRM=OFF -DSDL_RPI=OFF -DSDL_DIRECTFB=OFF -DSDL_VIVANTE=OFF \
  -DSDL_OPENGL=OFF -DSDL_OPENGLES=OFF -DSDL_VULKAN=OFF \
  -DSDL_ALSA=ON -DSDL_ALSA_SHARED=ON \
  -DSDL_PULSEAUDIO=OFF -DSDL_PIPEWIRE=OFF -DSDL_JACK=OFF -DSDL_SNDIO=OFF -DSDL_ESD=OFF \
  -DSDL_ARTS=OFF -DSDL_NAS=OFF -DSDL_LIBSAMPLERATE=OFF \
  -DSDL_DBUS=OFF -DSDL_IBUS=OFF -DSDL_LIBUDEV=OFF -DSDL_HIDAPI=OFF \
  "-DCMAKE_C_FLAGS=-DSDL_ALSA_NON_BLOCKING=1 -DSDL_ALSA_HOTPLUG_THREAD=0"
# SDL_ALSA_NON_BLOCKING: el plugin android_aserver de Winlator no da ningun descriptor para poll
# (io.poll_fd se queda en 0), asi que un cliente que escribe bloqueando espera en snd_pcm_wait para
# siempre. Sin bloqueo, SDL mira cuanto cabe y duerme, como Wine, que por eso si suena. Hace falta
# ademas el parche 0001-pgs (arriba): medido el 2026-09-23, sin el el hilo de audio duerme y vuelve a
# mirar para siempre, porque el periodo no cabe en el bufer. SDL_ALSA_HOTPLUG_THREAD=0: ese
# hilo busca /dev/snd, que SELinux no deja ver, y llenaba logcat de denegaciones.
cmake --build sdl-build -j "$JOBS"
cmake --install sdl-build >/dev/null

# --- DOSBox Staging ----------------------------------------------------------------------------
if [ ! -d staging ]; then
  echo "--> descargando DOSBox Staging"
  git clone -q --depth 1 --branch "$STAGING_VERSION" https://github.com/dosbox-staging/dosbox-staging staging
fi
cd staging
rm -rf build
echo "--> configurando DOSBox Staging"
# Fuera lo que el movil no puede usar o no hace falta para los juegos de GOG: OpenGL (no hay
# driver, #89), FluidSynth y MT-32 (MIDI), slirp y SDL2_net (red). Lo que no esta en el rootfs
# va estatico: SDL2, opusfile, iir, speexdsp y SDL2_image.
PKG_CONFIG_PATH=/opt/sdl2/lib/pkgconfig meson setup build \
  --buildtype=release --prefix="$PREFIX" \
  -Duse_opengl=false -Duse_fluidsynth=false -Duse_mt32emu=false \
  -Duse_slirp=false -Duse_sdl2_net=false -Duse_alsa=false -Duse_xinput2=false \
  -Dunit_tests=disabled \
  -Dtry_static_libs=sdl2,opusfile,iir,speexdsp \
  -Duse_zlib_ng=neon
# -Duse_zlib_ng=neon no es un detalle: por defecto es "native", y entonces TODO Staging se compila
# con -march=native. Aqui "native" es la CPU que emula QEMU, con extensiones que el Snapdragon 732G
# no tiene, y el binario moria con SIGILL (codigo 132) ya en --version. Se comprueba:
if grep -q -- "-march=native" build/compile_commands.json; then
  echo "ERROR: se ha colado -march=native"; exit 1
fi
echo "--> compilando DOSBox Staging"
meson compile -C build -j "$JOBS"
rm -rf "$PREFIX"
meson install -C build >/dev/null
# Solo el binario y sus recursos: meson instala tambien las cabeceras y las .a de los subproyectos.
rm -rf "$PREFIX/include" "$PREFIX/lib"
strip "$PREFIX/bin/dosbox"

# --- Comprobaciones y paquete ------------------------------------------------------------------
BIN="$PREFIX/bin/dosbox"
echo "--> $(file -b "$BIN")"
echo "--> dependencias dinamicas (tienen que estar todas en el rootfs):"
readelf -d "$BIN" | awk '/NEEDED/ {print "    " $5}'
echo "--> version de simbolos de glibc mas alta que pide:"
objdump -T "$BIN" | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1
"$BIN" --version | head -3 || true

mkdir -p "$OUT"
# Con la forma que espera la app: una carpeta dosbox/ que se extrae sobre files/runtime, como el
# DXVK, con VERSION, bin/dosbox y share/. Va a apps/android-shell/app/src/main/assets/runtime/dosbox.tar.gz.
echo "DOSBox Staging ${STAGING_VERSION#v}, SDL2 $SDL2_VERSION" > "$PREFIX/VERSION"
TAR="$OUT/dosbox.tar.gz"
# #589: en orden (tarfile lo anade asi desde Python 3.7), de root, con la fecha de SOURCE_DATE_EPOCH para lo que sea posterior (todo:
# es de instalar) y sin nombre ni hora en la cabecera gzip; con el mismo nivel de antes, 9.
python3 - "$TAR" "$PREFIX" <<'PY'
import gzip, os, sys, tarfile
sde = int(os.environ['SOURCE_DATE_EPOCH'])
def fija(ti):
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = 'root'
    ti.mtime = min(int(ti.mtime), sde)
    return ti
with open(sys.argv[1], 'wb') as f:
    with gzip.GzipFile(filename='', mode='wb', fileobj=f, mtime=0, compresslevel=9) as gz:
        with tarfile.open(fileobj=gz, mode='w') as t:
            t.add(sys.argv[2], arcname='dosbox', filter=fija)
PY
sha256sum "$TAR"
ls -l "$TAR"
echo "LISTO"
