"""textos.py (#315): el paquete de Wine de un bundle, con los textos de licencia de Wine que copia build.sh desde la #322.

    python -I runtime-build/wine/textos.py <runtime_bundle.tar.gz> <wine-11.0.tar.xz> <salida.tar.gz>

Hasta el bundle 8a6b1b28 no viajaba ningun texto de licencia de Wine, y la LGPL-2.1 pide una copia de la licencia con la
biblioteca. build.sh copia desde la #322 LICENSE, COPYING.LIB y AUTHORS del fuente a <prefijo>/share/doc/wine/, pero volver a
compilar Wine para eso cambiaria la fecha y la suma de los 1.571 PE (y, con el apt del dia de su Dockerfile, quiza el
compilador), sin ningun otro cambio que se quiera. Esto hace lo mismo que build.sh desde ese paso sobre el Wine ya compilado:
toma rootfs/opt/wine del bundle tal cual (los binarios de siempre; el bundle lleva los enlaces de Wine como copias, y la receta
del bundle los deja asi igual) y le anade los tres textos del tarball de Wine, que se comprueba antes con fuentes.sha256, con
su fecha del tarball (la que les deja el `cp -p` de build.sh). Sale un wine.tar.gz para /in/wine.tar.gz de la receta del
bundle (runtime-build/bundle/build.sh), con la carpeta wine/ como el de build.sh. Determinista: ordenado, dueno 0, gzip sin
fecha. Lo lee todo en memoria por tar, sin extraer nada al disco (en NTFS se perderian los modos).
"""
import gzip
import hashlib
import io
import os
import sys
import tarfile

HERE = os.path.dirname(os.path.abspath(__file__))
TEXTOS = ("LICENSE", "COPYING.LIB", "AUTHORS")
DESTINO = "wine/share/doc/wine/"


def die(msg):
    sys.exit("ERROR: " + msg)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def main():
    if len(sys.argv) != 4:
        die(__doc__.strip().splitlines()[2].strip())
    bundle, fuente, salida = sys.argv[1:4]
    sumas = {}
    with open(os.path.join(HERE, "fuentes.sha256"), encoding="utf-8") as f:
        for l in f:
            if l.strip() and not l.startswith("#"):
                h, n = l.split()
                sumas[n] = h
    nombre = os.path.basename(fuente)
    if nombre not in sumas:
        die("%s no esta en fuentes.sha256" % nombre)
    if sha256(fuente) != sumas[nombre]:
        die("%s no es el de fuentes.sha256" % nombre)
    version = nombre[len("wine-"):-len(".tar.xz")]
    print("fuente: %s, %s (fuentes.sha256)" % (nombre, sumas[nombre]))

    textos = {}
    with tarfile.open(fuente, "r:xz") as t:
        for m in t:
            rel = m.name.split("/", 1)[1] if "/" in m.name else ""
            if m.isfile() and m.name.split("/", 1)[0] == "wine-" + version and rel in TEXTOS:
                textos[rel] = (m, t.extractfile(m).read())
    if sorted(textos) != sorted(TEXTOS):
        die("el tarball no trae %s" % sorted(set(TEXTOS) - set(textos)))

    miembros = []
    pref = "rootfs/opt/wine"
    with tarfile.open(bundle, "r|gz") as t:
        for m in t:
            if m.name != pref and not m.name.startswith(pref + "/"):
                continue
            if not (m.isfile() or m.isdir()):
                die("el bundle trae en opt/wine algo que no es un fichero ni una carpeta: %s" % m.name)
            rel = "wine" + m.name[len(pref):]
            if rel.startswith(DESTINO.rstrip("/")):
                die("el bundle ya trae %s" % rel)
            data = t.extractfile(m).read() if m.isfile() else None
            miembros.append((rel, m, data))
    if not miembros:
        die("el bundle no trae rootfs/opt/wine")
    ficheros = sum(1 for _, m, _ in miembros if m.isfile())
    print("bundle: %s, %d ficheros en opt/wine" % (os.path.basename(bundle), ficheros))

    nuevos = []
    fecha = max(m.mtime for m, _ in textos.values())
    for d in ("wine/share/doc", "wine/share/doc/wine"):
        ti = tarfile.TarInfo(d)
        ti.type, ti.mode, ti.mtime = tarfile.DIRTYPE, 0o755, fecha
        nuevos.append((d, ti, None))
    for n in TEXTOS:
        m, data = textos[n]
        ti = tarfile.TarInfo(DESTINO + n)
        ti.size, ti.mode, ti.mtime = len(data), 0o644, m.mtime
        nuevos.append((ti.name, ti, data))
        print("  %s%s: %d B, %s" % (DESTINO, n, len(data), hashlib.sha256(data).hexdigest()))

    todos = sorted(miembros + nuevos, key=lambda x: x[0])
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.GNU_FORMAT) as out:
        for rel, m, data in todos:
            ti = tarfile.TarInfo(rel)
            ti.type, ti.mode, ti.mtime = m.type, m.mode, m.mtime
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = ""
            if data is not None:
                ti.size = len(data)
                out.addfile(ti, io.BytesIO(data))
            else:
                out.addfile(ti)
    with open(salida, "wb") as f:
        with gzip.GzipFile(filename="", mode="wb", fileobj=f, mtime=0, compresslevel=9) as g:
            g.write(raw.getvalue())
    print("%s: %d B, sha256 %s (%d ficheros, %d de ellos los textos)" % (
        salida, os.path.getsize(salida), sha256(salida), ficheros + len(TEXTOS), len(TEXTOS)))


if __name__ == "__main__":
    main()
