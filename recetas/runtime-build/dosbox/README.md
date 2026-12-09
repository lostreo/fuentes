# DOSBox nativo de ARM64 (tarea #93)

Los juegos de DOS de GOG traen un `DOSBox.exe` de Windows (0.74-2, SDL 1.2). Aquí corría dentro
de Wine y traducido por Box64: un emulador de x86 emulado a su vez. En DOOM eso era, como mucho,
1/8 de su velocidad, y ningún ajuste lo arreglaba ([#91](../../docs/evidencia/91-dosbox-velocidad.txt)).
Esta receta compila un DOSBox para aarch64 que se salta Box64 y Wine. Con él, The Ultimate Doom
enseña su título a los 7 s de pulsar «1» y la demo corre
([medida](../../docs/evidencia/93-dosbox-nativo.txt)).

## Qué se compila

| Pieza | Versión | Cómo va |
| :--- | :--- | :--- |
| [DOSBox Staging](https://github.com/dosbox-staging/dosbox-staging) | `v0.82.2` (2025-06-17) | Binario aarch64 de glibc, sin cambios en el fuente. Licencia **GPL-2.0-or-later**. |
| [SDL2](https://github.com/libsdl-org/SDL) | `2.32.10` | Estática, dentro del binario, con un parche nuestro (abajo). Solo X11 y ALSA, las dos por `dlopen`. |
| opusfile, opus, ogg | las de Ubuntu 24.04: `libopusfile0 0.12-4build3`, `libopus0 1.4-1build1`, `libogg0 1.3.5-3build1` (los paquetes de la imagen `pgs-dosbox-build` con que se compiló el `dosbox.tar.gz` de los assets, leídos con `dpkg-query` el 2026-10-29, #322; la receta los instala con `apt` sin fijarlos: si se recompila, mirar cuáles entran) | Estáticas. BSD-3-Clause. |
| asio | la de Ubuntu 24.04: `libasio-dev 1:1.28.1-0.2` (ídem) | Solo cabeceras. BSL-1.0. |
| iir, speexdsp, libpng, zlib-ng | las que trae Staging como subproyectos | Estáticas. |
| Los ficheros de FreeDOS de Staging (`drives/y/dos/deltree.com` y `xcopy.exe`, `freedos-keyboard/`, `freedos-cpi/`) | las que trae Staging 0.82.2, buscadas por su binario en la #443: `deltree` 1.02g y los teclados (los de KEYB 3.1a), de la etiqueta `FreeDOS-v1.3` de sus repositorios de FreeDOS; `xcopy` 1.9a, la release de FDOS/xcopy; y `debug.com` 2.50 (sus cadenas) | Van en `share/dosbox-staging/`. **GPL-2.0**, salvo `debug.com` (MIT, de Paul Vojta). Su fuente va en el paquete de fuentes de la versión: [`fuentes_version.py`](../../tools/licencias/fuentes_version.py) compara cada binario con el del `dosbox.tar.gz` y, **si un DOSBox nuevo los cambia, se para**: hay que buscar los suyos ([evidencia](../../docs/evidencia/443-freedos.md)). En `NOTICE` desde la #322. |

**Por qué Staging y no DOSBox-X**: está mantenido, su núcleo dinámico genera código ARM64 (`dynrec`,
lo dice su configuración) y compila con meson, que deja quitar lo que aquí no puede funcionar.

**Por qué la 0.82.2 y no la 0.83.0**, que es la última: desde la 0.83 Staging compila con CMake, y su
`CMakeLists.txt` exige OpenGL, FluidSynth, MT-32 y SDL2_image sin opción de quitarlos; el binario
pediría `libGL.so.1`, que el móvil no tiene. Su `meson.build` sigue ahí, pero ya no lo prueba su CI y
falla al configurar: cita `resources/shaders/misc`, que no existe. La 0.82.2 aún se compila con meson
en su CI, también para aarch64.

**Qué se quita**: OpenGL, porque el rootfs no tiene `libGL` ni `libEGL` (#89) y SDL dibuja con su
renderer de software, por MIT-SHM. Tampoco van FluidSynth, MT-32, slirp ni SDL2_net: MIDI por software
y red, que los juegos de GOG no necesitan para arrancar.

**Contra qué se enlaza**: el contenedor es Ubuntu 24.04 **arm64**, emulado por Docker, porque su glibc
(2.39) y su `libstdc++` (6.0.32) son las del rootfs del móvil. En el móvil, el binario se carga con el
`ld.so` del rootfs y usa sus librerías, igual que Box64. Pide `libstdc++`, `libm`, `libgcc_s` y `libc`,
y como mucho `GLIBC_2.38`; SDL abre con `dlopen` las `libX11`, `libXext` y `libasound` del rootfs.

## Lo que costó que funcionara

- **`-Duse_zlib_ng=neon`**. Por defecto es `native`, y entonces el meson de Staging compila **todo** con
  `-march=native`. Dentro de QEMU, «native» es una CPU con extensiones que el Snapdragon 732G no tiene:
  el primer binario moría con SIGILL (código 132) ya en `--version`. La receta falla si vuelve a colarse.
- **El audio**, en dos partes, por el plugin `android_aserver` de Winlator (`runtime-build/alsa/`):
  - El plugin no da ningún descriptor para `poll` (`io.poll_fd` se queda en 0). SDL escribe bloqueando
    por defecto, y se quedaba parado en `snd_pcm_wait`. Se compila con `SDL_ALSA_NON_BLOCKING=1`: mira
    cuánto cabe y duerme, como Wine.
  - Y el plugin deja ALSA con **un periodo de 1024 frames y un búfer de 768** (lo imprime
    `SDL_AUDIO_ALSA_DEBUG=1`): impone el búfer mínimo del `AudioTrack` y deja el periodo que se pidió.
    Con periodos que no caben en el búfer no suena nada: el `AudioTrack` recibe un bloque, no llega a
    los 1772 frames que necesita para arrancar y Android lo retira. Medido a mano con `--set blocksize`:
    con 1024 no suena; con 768 y con 512, sí, en tiempo real. El parche
    [`0001-pgs-sdl-alsa-period-fits-buffer`](patches/0001-pgs-sdl-alsa-period-fits-buffer.patch) hace
    que SDL, si el búfer es más pequeño que el periodo, escriba de búfer en búfer; SDL ya convierte al
    tamaño que pidió DOSBox. Así vale para el `.conf` de cualquier juego y para el mínimo de cualquier
    móvil. Un primer parche que solo le hacía esperar menos no bastaba. Wine no lo nota porque se adapta
    al búfer que le dan.
  **Ojo (#146)**: «suena», en este apartado, es que el `AudioTrack` avanza a su ritmo, medido en AudioFlinger; nadie lo
  escuchó. Escuchado el 2026-09-26: Heroes of the Lance suena; The Ultimate Doom no sonaba porque le faltaba su
  `DEFAULT.CFG`, que desde la #146 pone el instalador. Para saber si lo que llega es silencio, `setprop
  log.tag.ALSATrace VERBOSE`.
  - `SDL_ALSA_HOTPLUG_THREAD=0`: ese hilo busca `/dev/snd`, que SELinux no deja ver, y llenaba logcat de
    denegaciones.
- **En el servidor X** (`xserver-winlator`, anotado en su `PROCEDENCIA.json`, hasta `SX26` de la #356; desde entonces, Xanela, que
  atiende las dos peticiones desde `SX10` y `SX11`): no respondía a
  `QueryKeymap`, que SDL pide al arrancar —se quedaba conectado y esperando, sin ventana—, y daba el
  foco de `SetInputFocus` según `revert-to` y no según la ventana pedida, así que las teclas se
  descartaban.

## Cómo se construye

```bash
cd runtime-build/dosbox && docker build --platform linux/arm64 -t pgs-dosbox-build .
```

```bash
docker run --rm --platform linux/arm64 -v "$PWD/out:/out" pgs-dosbox-build
```

Tarda unos 20 minutos, emulado. El paquete con el que se verificó la #93 mide 4 727 650 B, sha256
`00612e9c50841be71f8e01f13c99fccabd52260ed2252542e45267899f81f4a5`. Deja `out/dosbox.tar.gz`, con una carpeta `dosbox/` —`VERSION`,
`bin/dosbox` y `share/`— que la app extrae sobre `files/runtime`. En `share/dosbox-staging/` van sus recursos —las tablas de
Unicode a la página de códigos de DOS, las fuentes, las unidades—, y la app le dice dónde con `XDG_DATA_DIRS`: lanzado por el
`ld.so`, Staging no los encuentra junto a su ejecutable (#135). Va a
`apps/android-shell/app/src/main/assets/runtime/dosbox.tar.gz`, fuera de git como el resto del runtime;
Gradle calcula su `dosbox.id` y un DOSBox nuevo llega solo a un móvil que ya tenga otro. Al terminar, el
script lista las dependencias dinámicas: tienen que estar todas en el rootfs.

Una trampa del contenedor emulado: **GNU `tar` no puede crear ficheros**. Falla en cada uno con
`Cannot open: Invalid argument`, así que el script extrae y empaqueta con el `tarfile` de Python.

## Byte a byte (la #589)

**Desde la [#589](../../docs/tareas/589-las-recetas-de-wine-dxvk-vkd3d-proton-y-dosbox-reproducibles.md) (2026-12-04), dos
compilaciones dan el mismo `dosbox.tar.gz` byte a byte.** El binario ya salía igual (sin `__DATE__`, y la versión es la del commit de la
etiqueta); lo que cambiaba era **el paquete**: el `tarfile` de Python guardaba la hora de instalar de cada fichero (en coma flotante, con
cabeceras PAX) y la de empaquetar en la cabecera gzip, con su nombre. Ahora la receta exporta `SOURCE_DATE_EPOCH` con **la fecha del commit de
la etiqueta de Staging** (sale del propio clon: hoy, 2025-06-17 09:01:32 UTC), antes de compilar SDL2, y empaqueta en orden, de root, con esa
fecha para todo y sin nombre ni hora en la cabecera gzip (`gzip.GzipFile(filename='', mtime=0)`), con el mismo nivel de antes, 9.

Medido el 2026-12-04 con la imagen de este `Dockerfile` (de la caché de Docker: las capas del apt de la última vez): dos compilaciones seguidas, **el mismo `dosbox.tar.gz`, `964ff391…`** (4.719.752 B; unos 40 y 33 minutos, emuladas). Frente al
de los assets (`00612e9c…`, 4.727.650 B), **los 347 ficheros, iguales byte a byte**, `bin/dosbox` incluido; cambian las fechas del paquete
(las de instalar, del 2026-09-23, frente a la de la etiqueta) y su cabecera gzip ([evidencia](../../docs/evidencia/r44-pc.md), sección 1).
**Para el próximo**.

## Cómo se prueba a mano

Con una sesión de display (`--ez test_x11 true`), el tar extraído en `files/` y
[`tools/runtime-diagnostics/dosbox_native.sh`](../../tools/runtime-diagnostics/dosbox_native.sh), que
arranca como la tarea principal del `.info` de GOG: desde `DOSBOX/` y con los `-conf` del juego.
