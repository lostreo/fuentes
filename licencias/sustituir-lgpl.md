# Cómo sustituir las partes LGPL de Lostreo

> English: [replacing-lgpl.md](replacing-lgpl.md).

Lostreo lleva bibliotecas bajo la GNU Lesser General Public License (LGPL). La licencia te da derecho a cambiarlas por una
versión tuya y a seguir usando la app con ella (sección 6 de la LGPL-2.1). Este documento explica cómo hacerlo con la app que
has recibido. No hace falta el código fuente de la app: solo el de la biblioteca que quieras cambiar, que publicamos con cada
versión (el enlace está en la pantalla de licencias de la app y en el archivo `NOTICE`).

Tu versión no se puede instalar encima de la nuestra, porque irá firmada con tu clave. Hay que desinstalar la app antes, y
con ella se pierden sus datos: los juegos instalados, las cuentas conectadas y las partidas guardadas que no estén en la nube
de cada tienda.

## 1. Qué es LGPL y dónde está

Un APK es un archivo ZIP. Las partes LGPL van en estos sitios:

| Dónde, dentro del APK | Qué hay | Cómo se sustituye |
| :--- | :--- | :--- |
| `assets/runtime/runtime_bundle.tar` | Wine, la glibc, GStreamer con gst-libav y FFmpeg, GLib, GnuTLS y Nettle, el plugin `android_aserver` de ALSA, mpg123 y el resto de librerías de Linux del runtime (la lista entera, en `NOTICE`, secciones 1 y 1c) | Sección 4 |
| `assets/runtime/vkd3d.tar` | vkd3d-proton | Sección 4 |
| `assets/runtime/winemono.tar` | Wine Mono (su runtime va con la MIT X11, a elegir; algunas de sus partes son LGPL) | Sección 4 |
| `lib/arm64-v8a/libldlinux.so` | El cargador dinámico de la glibc (`ld-linux-aarch64.so.1`), el mismo que va dentro de `runtime_bundle.tar` | Sección 4, paso 4 |
| `classes*.dex` | JavaSteam, en el paquete Java `in.dragonbra.javasteam` (no está en la versión sin Steam) | Sección 5 |

`assets/runtime/dosbox.tar` es DOSBox Staging, que es GPL y no LGPL. Si quieres cambiarlo, se hace igual que en la sección 4.

## 2. Qué necesitas

- Las herramientas de compilación del SDK de Android (`build-tools`, la 35 o una posterior): `zipalign`, `apksigner` y `d8`.
  Y `adb`, de `platform-tools`.
- `zip` y `unzip`.
- Una clave de firma tuya: `keytool -genkeypair -keystore mia.jks -keyalg RSA -keysize 4096 -validity 10000 -alias mia`.
- Para JavaSteam, además: Java 17 y [smali y baksmali](https://github.com/google/smali).
- La biblioteca cambiada, compilada con las recetas de nuestro paquete de fuentes de esa versión (cada pieza lleva la suya).

Los ejemplos son para una consola de Linux o de macOS.

## 3. Conseguir los APK

Si instalaste Lostreo desde Google Play, la app no es un solo APK sino varios: uno base y otros con lo de tu móvil. Sácalos
todos con el móvil conectado por USB y la depuración USB encendida:

```sh
adb shell pm path com.lostreo.app
# package:/data/app/…/base.apk
# package:/data/app/…/split_config.arm64_v8a.apk
# …
adb pull /data/app/…/base.apk
adb pull /data/app/…/split_config.arm64_v8a.apk
```

`assets/` y `classes*.dex` van en `base.apk`, y `lib/` en el APK de la arquitectura, el que acaba en `arm64_v8a.apk`. Si
recibiste un solo APK, todo va en él. Hay que firmar con tu clave **todos** los APK, también los que no cambies (sección 6).

Los pasos de abajo cambian ficheros dentro de una copia del APK con `zip`, que deja los demás como estaban: algunos tienen que
ir sin comprimir, y volver a crear el ZIP desde cero rompería la instalación.

```sh
cp base.apk base-cambiado.apk
zip -d base-cambiado.apk 'META-INF/*.SF' 'META-INF/*.RSA' 'META-INF/MANIFEST.MF'
mkdir trabajo
```

(`zip -d` puede decir que no encuentra alguno de esos ficheros: no pasa nada.)

## 4. Cambiar un paquete del runtime

Cada paquete de `assets/runtime/` es un archivo `tar` que la app descomprime en su carpeta privada la primera vez que se abre.
Al lado de cada uno va un archivo `.id`. La app guarda el que tenía el paquete que descomprimió, y si el del APK es distinto,
lo vuelve a descomprimir.

1. Compila el paquete con su receta. Por ejemplo, el del runtime sale de `runtime-build/bundle/` como `runtime_bundle.tar.gz`.
2. Prepara el paquete con la ruta que tiene dentro del APK. Va sin comprimir y con la extensión `.tar`:

   ```sh
   mkdir -p trabajo/assets/runtime
   gunzip -c runtime_bundle.tar.gz > trabajo/assets/runtime/runtime_bundle.tar
   sha256sum runtime_bundle.tar.gz | cut -d' ' -f1 > trabajo/assets/runtime/runtime_bundle.id
   ```

   El `.id` puede ser cualquier texto distinto del que había; nosotros usamos el sha256 del `.tar.gz`. Los demás paquetes se
   llaman igual que su `.id`: `vkd3d.tar` y `vkd3d.id`, `winemono.tar` y `winemono.id`, `dosbox.tar` y `dosbox.id`.
3. Mételo en tu copia del APK:

   ```sh
   (cd trabajo && zip -0 ../base-cambiado.apk assets/runtime/runtime_bundle.tar assets/runtime/runtime_bundle.id)
   ```

4. Si has cambiado la glibc, cambia también su cargador, que va fuera del paquete porque Android solo deja ejecutar lo que
   está en `lib/`. Tienen que ser de la misma glibc. En la versión de Google Play va en el APK de la
   arquitectura; si recibiste un solo APK, en él:

   ```sh
   mkdir -p trabajo/lib/arm64-v8a
   tar -xf trabajo/assets/runtime/runtime_bundle.tar -O rootfs/usr/lib/ld-linux-aarch64.so.1 > trabajo/lib/arm64-v8a/libldlinux.so
   cp split_config.arm64_v8a.apk split-cambiado.apk
   zip -d split-cambiado.apk 'META-INF/*.SF' 'META-INF/*.RSA' 'META-INF/MANIFEST.MF'
   (cd trabajo && zip ../split-cambiado.apk lib/arm64-v8a/libldlinux.so)
   ```

   `lib/arm64-v8a/libbox64.so` también sale del paquete, pero es Box64, con la licencia MIT, y lleva dentro la ruta de la
   carpeta de la app: no lo cambies si no cambias Box64.
5. Alinea, firma e instala (sección 6).

## 5. Cambiar JavaSteam

JavaSteam va compilado dentro de los `classes*.dex` de la app, con sus nombres de clase y sin optimizar: la compilación de
Lostreo lo deja como está (`-keep class in.dragonbra.javasteam.** { *; }`), y el código de la app lo llama por esos nombres.
Tu versión tiene que conservar las clases y los métodos públicos que usa la app; lo más sencillo es partir del fuente de la
versión que publicamos (1.8.0).

1. Compila tu JavaSteam (`./gradlew jar` en su fuente) y pásalo a `.dex`:

   ```sh
   d8 --release --min-api 28 --output js-dex javasteam.jar
   ```

2. JavaSteam va repartido entre varios `classes*.dex` de `base.apk`, junto a otras clases. Quítalo de cada uno de ellos:

   ```sh
   for d in $(unzip -Z1 base.apk 'classes*.dex'); do
     unzip -o -q base.apk "$d" -d dex
     if baksmali list classes "dex/$d" | grep -q '^Lin/dragonbra/javasteam/'; then
       rm -rf smali && baksmali d "dex/$d" -o smali && rm -r smali/in/dragonbra/javasteam
       smali a smali -o "trabajo/$d" && (cd trabajo && zip ../base-cambiado.apk "$d")
     fi
   done
   ```

3. Y pon el tuyo en un `classesN.dex` nuevo, con el número siguiente al del último `classes*.dex` del APK (si el último es
   `classes21.dex`, `classes22.dex`):

   ```sh
   cp js-dex/classes.dex trabajo/classes22.dex && (cd trabajo && zip ../base-cambiado.apk classes22.dex)
   ```

   Un `.dex` no puede pasar de 65.536 métodos. Si `d8` te da más de un `.dex`, ponlos todos, con números seguidos.
4. Alinea, firma e instala (sección 6).

## 6. Alinear, firmar e instalar

Cada APK, con tu clave, también los que no hayas cambiado:

```sh
for f in base-cambiado.apk split-cambiado.apk; do
  zipalign -P 16 -f 4 "$f" "alineado-$f"
  apksigner sign --ks mia.jks --out "firmado-$f" "alineado-$f"
  apksigner verify "firmado-$f"
done
```

(`split_config.*.apk` que no hayas cambiado: cópialos, quita `META-INF/*.SF`, `*.RSA` y `MANIFEST.MF` como en la sección 3
y fírmalos igual.) `-P 16` alinea las librerías de `lib/` a 16 KB, como las nuestras.

Desinstala Lostreo e instala los tuyos juntos:

```sh
adb uninstall com.lostreo.app
adb install-multiple firmado-base-cambiado.apk firmado-split-cambiado.apk …
```

Con un solo APK, basta con `adb install`. La primera vez que se abra, la app descomprimirá los paquetes del
runtime.

Lo que no funcionará con tu versión, y la LGPL no lo pide:

- **Android Verified**: el servidor solo acepta la app firmada por nosotros.
- **Actualizar desde Google Play**: Play solo actualiza la app con su firma.

Si algo de esto no te funciona, o prefieres el código compilado de la app en un formato más cómodo para volver a montarla
(un `.jar` con sus clases), pídenoslo en el repositorio de fuentes.
