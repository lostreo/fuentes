#!/bin/sh
# La fecha con que se compila Wine (#589): la que va en la cabecera de cada PE y en los ficheros del paquete, y con ella la
# del wine.inf, por la que la app decide si actualiza el prefijo de cada movil (isWinePrefixStale). Se ejecuta FUERA del
# contenedor, con git, y se le pasa a la receta:
#   docker run ... -e SOURCE_DATE_EPOCH="$(sh runtime-build/wine/fecha.sh)" pgs-wine-build
#
# Es la del commit mas antiguo de la historia de HEAD en que lo que entra en la compilacion (Dockerfile, build.sh,
# fuentes.sha256 y los patches/*.patch) es igual que en HEAD: la del ultimo cambio de la receta o de un parche. Asi:
#   - el mismo commit, la misma fecha: dos compilaciones, el mismo Wine byte a byte;
#   - otro Wine, otra fecha, y el prefijo se actualiza. Tambien al juntar dos ramas que tocaron la receta (la fecha es la de la
#     union, no la de la mas nueva de las dos) y al volver a una receta anterior (la de cuando se escribio esa);
#   - un cambio en un README no la mueve.
# Con cambios sin commit en esos ficheros, la hora de ahora (y un aviso): una compilacion de prueba sale con una fecha nueva y
# actualiza el prefijo, como hasta la #589. Dos commits en el mismo segundo con recetas distintas darian la misma: no pasa
# al compilar desde un commit, salvo en las uniones de una junta, que se hacen seguidas (la intermedia no se compila).
set -eu
cd "$(dirname "$0")"

entra() { grep -E '	(Dockerfile|build\.sh|fuentes\.sha256|patches/[^/]*\.patch)$' || true; }

# (git status da las rutas desde la raiz del repositorio, no desde aqui)
if git status --porcelain --untracked-files=all -- Dockerfile build.sh fuentes.sha256 patches \
    | grep -q -E '(Dockerfile|build\.sh|fuentes\.sha256|\.patch)$'; then
  echo "fecha.sh: la receta de Wine tiene cambios sin commit: la hora de ahora (no saldra igual dos veces)" >&2
  date +%s
  exit 0
fi

huella() { git ls-tree -r "$1" -- . | entra | git hash-object --stdin; }
quiero=$(huella HEAD)
fecha=""
# La menor de las fechas de los que casan (el orden de rev-list, con varias ramas, no es del todo por fecha).
for c in $(git rev-list --full-history HEAD -- Dockerfile build.sh fuentes.sha256 patches); do
  [ "$(huella "$c")" = "$quiero" ] || continue
  f=$(git log -1 --format=%ct "$c")
  if [ -z "$fecha" ] || [ "$f" -lt "$fecha" ]; then fecha=$f; fi
done
[ -n "$fecha" ] || { echo "fecha.sh: ningun commit con la receta de HEAD" >&2; exit 1; }
echo "$fecha"
