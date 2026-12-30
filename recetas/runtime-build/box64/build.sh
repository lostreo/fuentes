#!/bin/bash
# Box64 para el runtime (#276): la 0.4.4 de ptitSeb, compilada como la del bundle de Winlator —las mismas opciones, deducidas
# comparando las 53.374 funciones de su binario (README)—, con los parches de patches/ si los hay. Se ejecuta DENTRO de la
# imagen de esta carpeta (Dockerfile), compilando cruzado para aarch64:
#   /work/box64-0.4.4.tar.gz   el tarball de la etiqueta v0.4.4 (se comprueba su sha256)
#   /recipe                    esta carpeta (patches/)
#   /ref/box64                 (opcional) el bin/box64 del bundle anterior, para comparar función a función
#   /out                       box64 y su sha256
set -euo pipefail

VERSION=0.4.4
# sha256 del tarball de GitHub de la etiqueta v0.4.4 (commit 2f130fab, «Bumped version to v0.4.4», 2026-08-02), bajado el
# 2026-10-14: https://github.com/ptitSeb/box64/archive/refs/tags/v0.4.4.tar.gz
SHA256=99c6de4f509e46ab1de15df740d0e0ea338a7790efa3f67510dfbb975cc24029
TARBALL=/work/box64-$VERSION.tar.gz
X=aarch64-linux-gnu

echo "$SHA256  $TARBALL" | sha256sum -c -

# El intérprete: Gradle (RuntimeExecutablesTask) lo cambia por /data/data/<paquete>/ld.so de cada variante, y solo cabe si
# el PT_INTERP del binario es como mínimo así de largo y acaba en /ld.so. Uno de 62 caracteres, como el del bundle anterior.
INTERP=/data/data/pgs.box64.interprete.que.gradle.sustituye.xxx/ld.so
[ ${#INTERP} -eq 62 ] || { echo "ERROR: el interprete mide ${#INTERP}, no 62"; exit 1; }

rm -rf /tmp/src /tmp/build && mkdir -p /tmp/src
tar xzf "$TARBALL" -C /tmp/src 2>/dev/null || true   # los enlaces de x64lib/ fallan y no se usan
SRC=/tmp/src/box64-$VERSION
[ -f "$SRC/CMakeLists.txt" ] || { echo "ERROR: el tarball no se extrajo"; exit 1; }

shopt -s nullglob
for p in /recipe/patches/*.patch; do
  echo "--> parche $(basename "$p")"
  # #598: los ficheros que toca, a LF antes de aplicarlo. En la v0.4.4 algunos mezclan CRLF y LF (x64rundb.c y x64rundf.c:
  # 142 de 199 lineas y 123 de 169 con CRLF), y un parche de upstream, que ya los tiene en LF, no casa ni con -F0 ("different
  # line endings"). Quitar el \r de una linea no cambia lo que compila el GCC: sin el 0009, el mismo bin/box64 byte a byte.
  for f in $(awk '/^\+\+\+ b\//{ print substr($2, 3) }' "$p"); do
    if [ -f "$SRC/$f" ]; then sed -i 's/\r$//' "$SRC/$f"; fi
  done
  patch -d "$SRC" -p1 --no-backup-if-mismatch < "$p"
done

# #586: la fecha que lleva el binario (Box64 escribe __DATE__ y __TIME__ al arrancar, y el build-id depende de ellas) no es la de
# compilar, sino una que sale de la receta, para que dos compilaciones con las mismas fuentes den el mismo bin/box64 byte a byte: la
# del parche mas nuevo con fecha (la cabecera «Date:» de git format-patch; los nuestros no la llevan) o, sin ninguno, la de la etiqueta.
# El GCC la toma de SOURCE_DATE_EPOCH (en UTC). Hasta la #586, la de compilar: dos compilaciones, de 24 a 31 bytes distintos.
EPOCA=$(date -u -d '2026-08-02 00:00:00' +%s)   # la etiqueta v0.4.4 (2f130fab): el dia, sin la hora
for p in /recipe/patches/*.patch; do
  f=$(sed -n '1,20s/^Date: //p' "$p" | head -1)
  [ -n "$f" ] || continue
  e=$(date -u -d "$f" +%s) || { echo "ERROR: la fecha de $(basename "$p"): $f"; exit 1; }
  [ "$e" -gt "$EPOCA" ] && EPOCA=$e
done
export SOURCE_DATE_EPOCH=$EPOCA
echo "--> SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH ($(date -u -d "@$SOURCE_DATE_EPOCH" '+%Y-%m-%d %H:%M:%S') UTC)"

# Las opciones del de Winlator: RelWithDebInfo, ARM64 genérico con dynarec, SAVE_MEM (la tabla de saltos de 5 niveles),
# BAD_SIGNAL y WINLATOR_GLIBC. Sin una de ellas, entre 3 y 31 funciones salen de otro tamaño (README).
cmake -S "$SRC" -B /tmp/build \
  -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DCMAKE_C_COMPILER=$X-gcc -DCMAKE_CXX_COMPILER=$X-g++ -DCMAKE_ASM_COMPILER=$X-gcc \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo -DNOGIT=ON -DARM64=ON -DARM_DYNAREC=ON \
  -DSAVE_MEM=ON -DBAD_SIGNAL=ON -DWINLATOR_GLIBC=ON \
  -DCMAKE_EXE_LINKER_FLAGS="-Wl,--dynamic-linker=$INTERP -Wl,-rpath,\$ORIGIN/../rootfs/usr/lib -Wl,--enable-new-dtags" \
  > /tmp/cmake.log
make -C /tmp/build -j"$(nproc)" box64 > /tmp/make.log 2>&1 || { tail -30 /tmp/make.log; exit 1; }

# Como el del bundle: sin la información de depuración y con la tabla de símbolos.
$X-strip --strip-debug -o /out/box64 /tmp/build/box64

echo "--> comprobaciones"
$X-readelf -l -W /out/box64 | grep -q "Requesting program interpreter: $INTERP" || { echo "ERROR: interprete"; exit 1; }
$X-readelf -d /out/box64 | grep -q 'RUNPATH.*\$ORIGIN/../rootfs/usr/lib' || { echo "ERROR: RUNPATH"; exit 1; }
$X-readelf -h /out/box64 | grep -q "EXEC (Executable file)" || { echo "ERROR: no es EXEC"; exit 1; }
maxglibc=$($X-readelf -V -W /out/box64 | grep -o "GLIBC_[0-9.]*" | sed 's/GLIBC_//' | sort -t. -k1,1n -k2,2n -u | tail -1)
echo "    glibc mas nueva que pide: $maxglibc (la del rootfs: 2.39)"
[ "$(printf '%s\n2.39\n' "$maxglibc" | sort -t. -k1,1n -k2,2n | tail -1)" = 2.39 ] || { echo "ERROR: pide glibc $maxglibc"; exit 1; }
grep -a -q "Box64 " /out/box64 && echo "    version: $(grep -a -o 'v'$VERSION' ' /out/box64 | head -1)"

if [ -f /ref/box64 ]; then
  echo "--> frente al Box64 del bundle anterior, funcion a funcion (nombre y tamano; los estaticos repetidos, por lista)"
  $X-nm -S --defined-only /ref/box64 > /tmp/nm.ref
  $X-nm -S --defined-only /out/box64 > /tmp/nm.new
  python3 - /tmp/nm.ref /tmp/nm.new <<'PY'
import collections, sys
def load(p):
    d = collections.defaultdict(list)
    for line in open(p, errors='replace'):
        f = line.split()
        if len(f) == 4 and f[2] in ('T', 't') and not f[3].startswith('e843419@'):
            d[f[3]].append(int(f[1], 16))
    return {k: sorted(v) for k, v in d.items()}
a, b = load(sys.argv[1]), load(sys.argv[2])
diff = sorted(k for k in a if k in b and a[k] != b[k])
print('    %d funciones en el anterior, %d en este; distintas %d, solo en el anterior %d, solo en este %d' % (
    len(a), len(b), len(diff), len([k for k in a if k not in b]), len([k for k in b if k not in a])))
for k in diff[:30]:
    print('      %s: %s -> %s' % (k, a[k][:4], b[k][:4]))
PY
fi

(cd /out && sha256sum box64 | tee box64.sha256)
