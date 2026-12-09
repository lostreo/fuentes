#!/bin/bash
# Compila vkd3d-proton 3.0.1 con nuestros parches y empaqueta el asset vkd3d.tar.gz (tarea #203).
#
#   /patches/*.patch      los nuestros (#227 y #228), para la Mali por Vortek: 0001 acepta VK_KHR_vertex_attribute_divisor,
#                         0002 emula el divisor cero, 0003 y 0004 avisan en vez de fallar sin la alineacion de un texel
#                         y sin robustBufferAccess2/robustImageAccess2, 0005 avisa con menos de un millon de descriptores
#                         y 0006 crea el dispositivo sin ninguna extension del divisor; 0007 (#282) da a los montones de
#                         solo CPU el tamano de los de los shaders; 0008 (#303) no marca el monton de descriptor buffers al
#                         partir una lista de comandos que usa conjuntos (en la union, ese byte es el de vk_sets[3]); 0009
#                         (#531, VB36) funde los conjuntos de los montones de CBV, SRV y UAV en uno cuando el driver ata
#                         menos de los que necesitan (el r32p1, 4). Ver README.md.
#   /patches/dxil-spirv/*.patch  los nuestros de dxil-spirv, que es un submodulo: se aplican dentro de el (#300). 0001 no
#                         enciende el arreglo para Nvidia de dxbc-spirv, que pasaba por 64 bits cada entero sin signo
#                         convertido a float y dejaba sin pipeline a los shaders de DXBC sin shaderInt64. Ver README.md.
#   /out/vkd3d.tar.gz     el asset: vkd3d/VERSION, vkd3d/x64/*.dll, vkd3d/x32/*.dll y vkd3d/COPYING
#
# Por que vkd3d-proton y no el d3d12 de Wine: el de Wine no se entiende con el dxgi de DXVK, que va para todos los juegos,
# y su swapchain exige una alfa opaca que no tenemos (#203). vkd3d-proton trabaja con el dxgi de DXVK. Ver README.md.
set -euo pipefail

TAG=v3.0.1
# El commit de la etiqueta. Si GitHub la moviera, se para: lo medido en los moviles es de este arbol.
TAG_COMMIT=3b10bd7a7ec6a7347e616cf8bea59333afec2255
VERSION=3.0.1-pgs

rm -rf /work && mkdir -p /work/new/vkd3d
cd /work
git clone -q --depth 1 --branch "$TAG" https://github.com/HansKristian-Work/vkd3d-proton.git vkd3d-proton
cd vkd3d-proton
[ "$(git rev-parse HEAD)" = "$TAG_COMMIT" ] || { echo "ERROR: $TAG no es $TAG_COMMIT"; exit 1; }
git submodule update -q --init --recursive --depth 1

# #589: la fecha de lo compilado (la cabecera TimeDateStamp de cada PE, que el ld y el strip de mingw ponen con la hora de
# enlazar, o con SOURCE_DATE_EPOCH si esta) no es la de compilar, sino la del parche mas nuevo (su cabecera «Date:» de git
# format-patch; todos la llevan) o, sin ninguno, la del commit de la etiqueta. Exportada: meson y su strip la ven. Y git am con
# --committer-date-is-author-date: sin el, cada commit de los parches salia con la hora de aplicarlo, otro hash cada vez, y ese
# hash va dentro de las DLL (el git describe de vkd3d-proton y de dxil-spirv). Asi, dos compilaciones dan las mismas DLL byte a byte.
EPOCA=$(git log -1 --format=%ct)
for p in /patches/*.patch /patches/dxil-spirv/*.patch; do
  f=$(sed -n '1,20s/^Date: //p' "$p" | head -1)
  [ -n "$f" ] || continue
  e=$(date -u -d "$f" +%s) || { echo "ERROR: la fecha de $(basename "$p"): $f"; exit 1; }
  [ "$e" -gt "$EPOCA" ] && EPOCA=$e
done
export SOURCE_DATE_EPOCH=$EPOCA
echo "--> SOURCE_DATE_EPOCH=$SOURCE_DATE_EPOCH ($(date -u -d "@$SOURCE_DATE_EPOCH" '+%Y-%m-%d %H:%M:%S') UTC)"

echo "--> parches"
for p in /patches/*.patch; do echo "    $(basename "$p")"; done
git -c user.name=pgs -c user.email=pgs@local am -q --committer-date-is-author-date /patches/*.patch
echo "    $(git log --oneline "$TAG"..HEAD | wc -l) commits sobre $TAG"
# Los de dxil-spirv, dentro del submodulo: git am en la raiz no ve sus ficheros.
DXIL_BASE=$(git -C subprojects/dxil-spirv rev-parse HEAD)
for p in /patches/dxil-spirv/*.patch; do echo "    dxil-spirv/$(basename "$p")"; done
git -C subprojects/dxil-spirv -c user.name=pgs -c user.email=pgs@local am -q --committer-date-is-author-date /patches/dxil-spirv/*.patch
echo "    $(git -C subprojects/dxil-spirv log --oneline "$DXIL_BASE"..HEAD | wc -l) commits sobre dxil-spirv ${DXIL_BASE:0:8}"

echo "--> compilando"
./package-release.sh "$VERSION" /work/out --no-package > /work/build.log 2>&1 \
    || { tail -60 /work/build.log; exit 1; }

cd /work
printf '%s\n' "$VERSION" > new/vkd3d/VERSION
# Su licencia, con las DLL: COPYING es el aviso (LGPL-2.1 o posterior) y LICENSE, el texto. Y las de cada submodulo del arbol,
# en licenses/, con su ruta: no se ha mirado fichero a fichero cual entra en cada DLL (la receta de Mesa si lo hace, G12).
cp vkd3d-proton/COPYING new/vkd3d/COPYING
cp vkd3d-proton/LICENSE new/vkd3d/LICENSE
mkdir -p new/vkd3d/licenses
echo "--> licencias de los submodulos"
(cd vkd3d-proton && git submodule foreach --quiet --recursive 'echo "$displaypath"') | while read -r sub; do
    for f in "vkd3d-proton/$sub"/*; do
        case "$(basename "$f")" in
            LICENSE*|COPYING*|NOTICE*|license*)
                [ -f "$f" ] || continue
                name="$(echo "$sub" | tr '/' '_')__$(basename "$f")"
                cp "$f" "new/vkd3d/licenses/$name"
                echo "    $sub/$(basename "$f")";;
        esac
    done
done
# d3d12 y d3d12core de cada arquitectura: las que la app copia al prefijo (x64 a system32, x32 a syswow64). vkd3d-proton
# llama x86 a la de 32 bits; aqui va como x32, como DXVK.
for arch in x64 x32; do
    src=$arch; [ "$arch" = x32 ] && src=x86
    mkdir -p "new/vkd3d/$arch"
    for dll in d3d12 d3d12core; do
        cp "out/vkd3d-proton-$VERSION/$src/$dll.dll" "new/vkd3d/$arch/$dll.dll"
    done
done

# Determinista en el empaquetado: orden, dueno, permisos, fechas y cabecera gzip fijos. Y las DLL, desde la #589, con
# SOURCE_DATE_EPOCH (arriba): dos compilaciones, el mismo paquete byte a byte.
cd new
find vkd3d -type d -exec chmod 755 {} +
find vkd3d -type f -exec chmod 644 {} +
tar --sort=name --owner=0 --group=0 --numeric-owner --mtime=@0 -cf - vkd3d \
    | gzip -n -9 > /out/vkd3d.tar.gz

echo "--> contenido"
tar tzvf /out/vkd3d.tar.gz
sha256sum /out/vkd3d.tar.gz
