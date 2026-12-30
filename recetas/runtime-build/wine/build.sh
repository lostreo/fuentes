#!/bin/bash
# Construye Wine y deja un tar listo para el rootfs.
#
# El porque esta en docs/bloqueo-createwindow.md, seccion 4f: los binarios de
# Winlator llevan compilado /data/data/com.winlator/... y no se pueden reapuntar
# con un parche binario, porque nuestra ruta es mas larga que el hueco. La unica
# salida limpia es compilar nosotros, sin parchear rutas en los binarios.
#
# Desde T12 de la #72 el Wine no lleva el paquete de la app en ninguna parte: el
# mismo runtime vale para la variante de debug y la de release, y para cualquier
# nombre de paquete. Wine calcula sus rutas a partir de donde esta ntdll.so
# (init_paths de dlls/ntdll/unix/loader.c), asi que el prefijo solo sirve de ancla
# relativa, y el directorio de sesion del wineserver sale de $TMPDIR (parche
# 0011-pgs), que la app pone en files/tmp.
set -euo pipefail

WINE_VERSION="${WINE_VERSION:-11.0}"
# No es la ruta del dispositivo: Wine es reubicable, y la app lo extrae en
# files/runtime/rootfs/opt/wine de su paquete. Solo cuenta la forma
# <prefijo>/{bin,lib/wine,share/wine}. Hasta T12 era la ruta del paquete de debug.
PREFIX="${PREFIX:-/opt/wine}"
JOBS="${JOBS:-$(nproc)}"
OUT="/out"

echo "=============================================="
echo " Wine        : $WINE_VERSION"
echo " Prefijo     : $PREFIX"
echo " Paralelismo : $JOBS"
echo "=============================================="

# Las estables (11.0 y sus rc) viven en source/11.0/; las de desarrollo, en source/11.x/.
MAJOR="${WINE_VERSION%%.*}"
case "$WINE_VERSION" in
  "$MAJOR".0|"$MAJOR".0-rc*) SERIES="$MAJOR.0" ;;
  *) SERIES="$MAJOR.x" ;;
esac
cd /tmp
if [ ! -f "wine-$WINE_VERSION.tar.xz" ]; then
  echo "--> descargando fuentes"
  curl -fSL -o "wine-$WINE_VERSION.tar.xz" \
    "https://dl.winehq.org/wine/source/$SERIES/wine-$WINE_VERSION.tar.xz"
fi
# #322: el sha256 del tarball esta apuntado en fuentes.sha256 de la receta (la imagen lo copia a /fuentes.sha256). Si esta,
# se comprueba: el de la 11.0 se leyo del fichero con que se compilo, en la imagen pgs-wine-241-img. Probado en una
# compilacion desde cero en la #315 y en la #581 («wine-11.0.tar.xz: OK»).
if [ -f /fuentes.sha256 ]; then
  (cd /tmp && sha256sum -c /fuentes.sha256) || { echo "ERROR: wine-$WINE_VERSION.tar.xz no es el de fuentes.sha256"; exit 1; }
fi
rm -rf "wine-$WINE_VERSION" build
tar xf "wine-$WINE_VERSION.tar.xz"

# --- Directorio de sesion del wineserver -------------------------------------
# Wine lleva "/tmp/.wine-%u" HARDCODEADO en dos sitios (server/request.c y
# dlls/ntdll/unix/server.c), y en Android no existe /tmp: wineserver muere con
#   "mkdir /tmp/.wine-<uid>: No such file or directory"
# Hasta T12 de la #72 se cambiaba aqui con un sed por la ruta de files/tmp del
# paquete de debug, y la variante de release no podia arrancar Wine. Desde
# entonces lo hace el parche 0011-pgs: las dos partes lo sacan de $TMPDIR.

# --- Parches -----------------------------------------------------------------
# Los de upstream llevan el commit en el nombre; los nuestros, "pgs". Cada uno
# esta explicado en patches/README.md. Con la 11.0:
#
#   0001-pgs-mfreadwrite-shareable-copy  el lector de Media Foundation copia cada
#                  frame en un asignador propio que no se podia compartir; Unity
#                  lo abre desde otro dispositivo y el video salia en negro (#73).
#   0002-pgs-coremessaging-dispatcherqueue-statics  Windows.System.DispatcherQueue
#                  no existia; Unity la pide sin parar y cada fallo cargaba y
#                  descargaba coremessaging.dll (#70).
#   0003-pgs-win32u-vulkan-present-scaling-caps  no pedir a Vulkan un escalado
#                  que la superficie no ofrece; con un modo emulado, el
#                  swapchain se estrellaba (#76).
#   0004-pgs-winex11-keysyms-without-xkb  sin XKEYBOARD en el servidor X, Wine no
#                  veia ningun keysym y daba scancodes inventados; DOSBox no
#                  recibia el teclado (#90).
#   0005-pgs-nsiproxy-ipv4-routes-unreadable  Android no deja leer /proc/net/route
#                  y GetAdaptersAddresses fallaba con los prefijos; la JVM no
#                  sembraba SecureRandom (#131).
#   0006-pgs-nsiproxy-interfaces-without-netlink  Android 16 no deja a una app
#                  hacer bind de un socket netlink: if_nameindex() daba NULL,
#                  nsiproxy se caia con su cerrojo cogido y toda consulta de red
#                  esperaba para siempre. Interfaces y direcciones IPv4 por
#                  ioctl (#155).
#   0007-pgs-ddraw-execute-buffer-min-size  MDK dimensiona su execute buffer
#                  con dwMaxVertexCount como si fueran bytes (2 KB) y escribe
#                  hasta ~33 KB: pisaba el monton y se cerraba al cargar el
#                  nivel. Al menos 64 KB, su tamano por defecto (#114).
#   0008-pgs-winebus-virtual-gamepad  un bus propio en winebus que lee el
#                  fichero del mando de la app (PGS_GAMEPAD_STATE) y lo da a
#                  Wine como un mando HID de Xbox 360: lo ven DirectInput y
#                  winmm, no solo nuestro XInput (#53).
#   0009-pgs-dinput-gamepad-read-count  dinput apunta en ese fichero cuantas
#                  veces lee el juego el mando, para que la app deje de
#                  traducirlo a teclas (#53). Lecturas, no Acquire: MDK lo
#                  adquiere siempre y solo lo lee con el joystick activado.
#   0010-pgs-ntdll-no-exec-file-pages  con targetSdk 29 o mas, SELinux no deja
#                  volver ejecutable una pagina de fichero modificada (execmod):
#                  las imagenes se leen a memoria anonima, y otra pagina de
#                  fichero que no pueda ser ejecutable pasa a memoria anonima.
#                  Sin el, DOOM I y los juegos de 32 bits morian (#72, T09).
#   0011-pgs-server-dir-from-tmpdir  el directorio de sesion del wineserver,
#                  bajo $TMPDIR y no en /tmp, en el cliente y en el servidor: sin
#                  el paquete de la app dentro del binario (#72, T12).
#   0012-pgs-server-image-range-39-bit  el wineserver reparte las direcciones
#                  de las DLL de 64 bits de un rango que exista con 39 bits de
#                  espacio de direcciones (el de upstream, a partir de 96 TB, no):
#                  asi estan en la misma en todos los procesos, y Steam puede
#                  inyectar su overlay en un juego de 64 bits (#224).
#   0013-pgs-ntdll-pad-small-valloc  con PGS_VALLOC_PAD, una reserva pequena
#                  sin direccion se lleva comprometido, a ceros, su bloque de
#                  64 KB entero: Yakuza 4 lee de mas el texto de un logro que
#                  acaba al final de una pagina, y se caia (#231). Solo en los
#                  programas que nombra la variable, o en todos con "1".
#   0014-pgs-windows-ui-text-scale-and-events  UISettings.TextScaleFactor, del
#                  registro (1 sin el), y sus eventos y los de HighContrast,
#                  aceptados: el plugin de App UI de Unity 6 abortaba con su
#                  E_NOTIMPL, codigo 99 (#237).
#   0015-pgs-ntdll-unix-pipe-stdio  una tuberia o un socket de Unix heredado
#                  como salida acepta SetNamedPipeHandleState en modo de bytes,
#                  y su fsync sale bien: Node (Electron) no podia abrir su
#                  stdout ni su stderr, open EBADF (#238).
#   0016-pgs-cfgmgr32-deviceinstance-notification  CM_Register_Notification
#                  acepta un filtro de instancias de dispositivo, sin avisos:
#                  Steam lo pedia, no miraba el error y al salir daba de baja
#                  un handle basura; sechost escribia sobre texto (#242, #222).
#   0017-pgs-nsiproxy-ipv4-routes-from-app  sin /proc/net/route, las rutas IPv4
#                  del fichero de PGS_NET_ROUTE, que escribe la app con las de
#                  Android: sin ruta por defecto, Wine decia a los juegos que no
#                  habia internet (#241).
#   0018-pgs-server-hung-queue-since-signaled  una cola esta colgada si lleva
#                  5 s con algo pendiente sin que su hilo la toque, contados
#                  desde que paso a tenerlo: el hilo del gancho de DirectInput,
#                  que espera sin hacer nada, perdia el WM_LBUTTONDOWN de una
#                  pulsacion con movimiento tras 5 s sin entrada, y con el raton
#                  en exclusivo el juego no veia el clic (Fallout 2, #360).
#   0019-pgs-winegstreamer-video-processor-uncompressed  los tipos de salida
#                  del procesador de video, sin comprimir
#                  (MF_MT_ALL_SAMPLES_INDEPENDENT), como los del conversor de
#                  color: sin el, el mezclador del EVR los rechazaba todos y un
#                  video en I420 no resolvia su topologia,
#                  MF_E_TOPO_CODEC_NOT_FOUND (Siege of Avalon, #510 y #581).
#   0020-pgs-server-thread-affinity-for-a-moment  los nucleos que un juego pide
#                  para un hilo se recuerdan, y es lo que lee si pregunta, pero
#                  se aplican solo un cuarto de segundo, lo que necesita quien
#                  los visita para contarlos: elige como en un PC, donde son
#                  todos iguales, y el 0 de un movil es de los lentos. En el
#                  POCO F6, ademas, los hilos que nacen despues se quedaban en
#                  el para siempre (Call of Juarez: Gunslinger, 6 FPS en vez de
#                  27, #639).
#   0021-pgs-combase-class-library-cache  combase cierra la clave del registro
#                  de cada clase de WinRT, que dejaba abierta si todo iba bien, y
#                  recuerda su DLL: DOOM I pide la misma unas 300 veces por
#                  segundo, cinco peticiones al wineserver cada una (#639).
for p in /patches/*.patch; do
  [ -f "$p" ] || continue
  echo "--> parche $(basename "$p")"
  # El sed quita un posible CRLF de un checkout de Windows: patch no casaria.
  sed 's/\r$//' "$p" | patch -d "wine-$WINE_VERSION" -p1 --forward --no-backup-if-mismatch \
    || { echo "ERROR: no aplica $p"; exit 1; }
done

# --- La fecha (#589) ---------------------------------------------------------
# El ld y el strip de mingw ponen en la cabecera de cada PE (TimeDateStamp, y con
# ella la suma CheckSum) la hora de enlazar, o la de SOURCE_DATE_EPOCH si esta; y
# make install da a cada fichero la hora de instalar. Con la variable en los dos
# (exportada: make y el strip de abajo la ven) y el paquete con esa fecha, dos
# compilaciones del mismo commit dan el mismo Wine byte a byte. La da fecha.sh,
# fuera del contenedor: la del ultimo cambio de la receta o de un parche. Esa
# fecha es tambien la del wine.inf, por la que la app actualiza el prefijo de cada
# movil (isWinePrefixStale): tiene que cambiar con cada Wine distinto, y por eso
# no es una constante. Sin ella, la hora de ahora, como hasta la #589.
if [ -z "${SOURCE_DATE_EPOCH:-}" ]; then
  SOURCE_DATE_EPOCH=$(date +%s)
  echo "AVISO: sin SOURCE_DATE_EPOCH (fecha.sh): la hora de ahora; dos compilaciones no saldran iguales"
fi
case "$SOURCE_DATE_EPOCH" in ''|*[!0-9]*) echo "ERROR: SOURCE_DATE_EPOCH no es un numero: $SOURCE_DATE_EPOCH"; exit 1 ;; esac
export SOURCE_DATE_EPOCH
echo "--> SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH ($(date -u -d "@$SOURCE_DATE_EPOCH" '+%Y-%m-%d %H:%M:%S') UTC)"

mkdir -p build && cd build
echo "--> configure"
# --enable-archs=i386,x86_64 es el WoW64 nuevo: un solo arbol, sin necesidad de
# un toolchain de 32 bits completo. Es la misma forma que tiene el Wine que hoy
# funciona en el dispositivo, asi que el prefijo queda como unica variable.
"../wine-$WINE_VERSION/configure" \
  --prefix="$PREFIX" \
  --enable-archs=i386,x86_64 \
  --with-x \
  --without-oss \
  --without-pcap \
  --without-udev \
  --without-unwind \
  --without-usb \
  --disable-tests

echo "--> make -j$JOBS"
make -j"$JOBS"

echo "--> make install"
rm -rf "$OUT/stage"
make install DESTDIR="$OUT/stage"

# #322: los textos de licencia de Wine viajan con el, en share/doc/wine (la LGPL-2.1, secciones 1 y 4: una copia de la licencia
# con la biblioteca). Hasta el bundle 8a6b1b28 no iba ninguno. Con -p, la fecha del tarball: la misma que les da textos.py, que
# hace este paso sobre el Wine de un bundle ya hecho sin volver a compilarlo (asi entraron en el bundle de la #315).
mkdir -p "$OUT/stage$PREFIX/share/doc/wine"
cp -p "/tmp/wine-$WINE_VERSION/LICENSE" "/tmp/wine-$WINE_VERSION/COPYING.LIB" "/tmp/wine-$WINE_VERSION/AUTHORS" "$OUT/stage$PREFIX/share/doc/wine/"

echo "--> dependencias"
# El rootfs del dispositivo es el de Winlator y NO trae todas las librerias de
# una Ubuntu. Si Wine enlaza contra alguna que alli no existe, Box64 falla al
# cargar ntdll.so con "Error loading needed lib" y no arranca nada. Por eso
# arriba se desactivan pcap, udev, unwind y usb. Revisar esta lista en cada
# cambio de version o de dependencias.
for f in "$OUT/stage$PREFIX"/lib/wine/x86_64-unix/*.so "$OUT/stage$PREFIX"/bin/wine "$OUT/stage$PREFIX"/bin/wineserver; do
  objdump -p "$f" 2>/dev/null | awk '/NEEDED/{print $2}'
done | sort -u | sed "s/^/    /"

echo "--> strip"
# Sin esto el arbol sale en ~1,5 GB: los PE de mingw arrastran DWARF. Stripeado
# queda en el orden de los 300 MB, que es lo que ocupa el de Winlator.
STAGE="$OUT/stage$PREFIX"
find "$STAGE/lib/wine/x86_64-windows" -type f \( -name '*.dll' -o -name '*.exe' -o -name '*.drv' -o -name '*.acm' -o -name '*.ds' -o -name '*.tlb' -o -name '*.sys' \)   -exec x86_64-w64-mingw32-strip --strip-debug {} + 2>/dev/null || true
find "$STAGE/lib/wine/i386-windows" -type f \( -name '*.dll' -o -name '*.exe' -o -name '*.drv' -o -name '*.acm' -o -name '*.ds' -o -name '*.tlb' -o -name '*.sys' \)   -exec i686-w64-mingw32-strip --strip-debug {} + 2>/dev/null || true
find "$STAGE/lib/wine/x86_64-unix" -name '*.so' -exec strip --strip-debug {} + 2>/dev/null || true
find "$STAGE/bin" -type f -exec strip --strip-unneeded {} + 2>/dev/null || true
echo "    tamano tras strip: $(du -sh "$STAGE" | cut -f1)"

echo "--> comprobaciones"
NT="$OUT/stage$PREFIX/lib/wine/x86_64-unix/ntdll.so"
test -f "$NT" || { echo "ERROR: no se genero $NT"; exit 1; }
# Ojo con pipefail: `strings | grep -m1` hace que grep salga pronto, strings recibe
# SIGPIPE y la tuberia devuelve error, con lo que `set -e` abortaria el script justo
# aqui -paso una vez y parecia que la compilacion habia fallado cuando estaba bien-.
VER="$(strings "$NT" | grep -o "wine-[0-9.]*" | head -1 || true)"
echo "    version en ntdll.so : ${VER:-desconocida}"
# Sin tuberia: `strings | grep -q` hace que grep salga al primer acierto, strings
# recibe SIGPIPE y con pipefail la tuberia devuelve error. El `if` lo lee como "no
# esta" y da un falso negativo. Se comprueba sobre el fichero directamente.
# Desde T12 de la #72: ninguna ruta de una app de Android dentro de Wine, y el
# directorio de sesion sale de $TMPDIR (0011-pgs) en el cliente y en el servidor.
echo -n "    rutas de /data/data : "
if grep -rlF "/data/data/" "$OUT/stage" >/dev/null 2>&1; then echo "SI"; grep -rlF "/data/data/" "$OUT/stage" | head; exit 1; else echo "ninguna"; fi
echo -n "    sesion en \$TMPDIR   : "
for f in "$NT" "$OUT/stage$PREFIX/bin/wineserver"; do
  grep -qF '%s/.wine-%u' "$f" || { echo "NO en $f"; exit 1; }
  if grep -qF '/tmp/.wine-%u' "$f"; then echo "queda /tmp/.wine-%u en $f"; exit 1; fi
done
echo "SI (ntdll.so y wineserver)"
echo -n "    rastros de winlator : "
if grep -rl "com.winlator" "$OUT/stage" >/dev/null 2>&1; then echo "SI (revisar)"; else echo "ninguno"; fi

echo "--> empaquetando"
cd "$OUT/stage$PREFIX/.."
# #589: ordenado, sin dueno ni hora en gzip, y con la fecha de SOURCE_DATE_EPOCH para lo instalado (lo que es posterior); los
# textos de licencia, copiados con -p, conservan la del tarball. Hasta la #589, tar czf: la hora de instalar de cada fichero.
tar --sort=name --format=gnu --mtime="@$SOURCE_DATE_EPOCH" --clamp-mtime \
    --owner=0 --group=0 --numeric-owner -cf - wine | gzip -n > "$OUT/wine-$WINE_VERSION-playgamespace.tar.gz"
echo "    fecha del wine.inf: $(tar tvzf "$OUT/wine-$WINE_VERSION-playgamespace.tar.gz" wine/share/wine/wine.inf | awk '{print $4, $5}')"
sha256sum "$OUT/wine-$WINE_VERSION-playgamespace.tar.gz"
ls -la "$OUT/wine-$WINE_VERSION-playgamespace.tar.gz"
echo "LISTO"
