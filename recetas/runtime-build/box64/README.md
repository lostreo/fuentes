# Box64, compilado por nosotros

Tarea [#276](../../docs/tareas/276-un-box64-nuestro-compilarlo-con-receta-propia-y-que.md). Hasta ella, el Box64 del runtime era
el binario de Winlator que traía el bundle (`bin/box64` de `runtime_bundle.tar.gz`), sin receta: no se le podía arreglar nada.
Lo que lo pidió es la [#205](../../docs/tareas/205-buried-stars-cae-a-los-7-s-cuando-entra-en-epic-de-verdad.md): `protectDB`
deja sin escritura de una vez unos 190 GB de la memoria de Wine y Buried Stars se cuelga una de cada nueve veces en el POCO F6
([evidencia](../../docs/evidencia/205-box64-protege-las-pilas.txt)). Esta receta compila **el mismo** Box64, para que lo único
que cambie sea lo que lleve `patches/`.

**La causa, encontrada con el `0001`** (2026-10-14): en el pase 0 de un bloque, si leer el código x86 provoca un fallo de
segmento —Box64 mira la protección de una página solo cuando empieza en ella una instrucción, y una que empieza al final de una
página y sigue en otra que no se puede leer se lee sin mirar—, `FillBlock64` corta el bloque y toma su final de `helper.insts[helper.size]` **antes** de restar uno: la entrada siguiente a
la última rellena. Esa tabla es estática y se reutiliza entre bloques, así que el final es la dirección de una instrucción de otro
bloque anterior —en Buried Stars, una de una DLL de 64 bits, 190 GB más allá—, y `protectDB(addr, end-addr)` quita la escritura de
todo lo que hay en medio. Upstream lo cambió el 13 de septiembre de 2026, después de la v0.4.4, en
[`eb49d3d9`](https://github.com/ptitSeb/box64/commit/eb49d3d97f3a21844f903d99dca80dec7add36bd) («Small change on dynablock
retry»): resta primero. Es el `0003`. Lo reproducen sin el móvil, en minutos, los dos programas de
[tools/runtime-diagnostics/box64/](../../tools/runtime-diagnostics/box64/): con el Box64 de Winlator, el `read()` del núcleo en la
memoria de en medio da `EFAULT`, como los hilos de Wine de la #205; con el `0003`, no.

## Qué es «el mismo»

El de Winlator dice «Box64 v0.4.4» sin hash de git, se compiló el 3 de agosto de 2026 (`__DATE__` en su `.rodata`) con el GCC
13.3.0 de Ubuntu 24.04 (su `.comment`), y la etiqueta v0.4.4 (`2f130fab`, del 2 de agosto) es el último commit con esa versión:
el siguiente abre otro ciclo. Sus opciones no se publican; se dedujeron compilando variantes y comparando, función a función,
nombre y tamaño de las 53.374 de su tabla de símbolos (los estáticos que se repiten en varios ficheros, por la lista ordenada de
sus tamaños; compararlos por nombre sin más da cientos de falsas diferencias):

| Variante (todas RelWithDebInfo, ARM64 y dynarec) | Funciones de otro tamaño |
| :--- | ---: |
| Sin más | 31 (la tabla de saltos, `custommem.c`, `my_mmap`, las señales y las llamadas al sistema) |
| `SAVE_MEM` | 6 |
| `SAVE_MEM` y `BAD_SIGNAL` | 3 (`my_mmap`, `my_mmap64` y `LoadEnvVariables`: lo que toca `WINLATOR_GLIBC`) |
| **`SAVE_MEM`, `BAD_SIGNAL` y `WINLATOR_GLIBC`** | **0** |
| Las tres y `BAD_PKILL` | 8 (los hilos) |
| `Release` o `MinSizeRel`, sin más | miles |

Con las tres, **ninguna función distinta y ninguna que esté en un binario y no en el otro**. El código máquina no es idéntico
byte a byte: la `.text` del de Winlator mide 20 KB más con las mismas funciones, y lo que cambia son los *veneers* que el
enlazador mete para la errata 843419 del Cortex-A53, que dependen de dónde cae cada instrucción; en `.rodata`, las rutas de
compilación y la fecha. Compilar cruzado o nativo no cambia nada: `wrappedgobject2.c`, con las mismas opciones, sale igual con el
GCC 13.3 cruzado y con el nativo de arm64.

Lo que hacen esas tres: `SAVE_MEM`, la tabla de saltos del dynarec en 5 niveles en vez de 4 (menos memoria); `BAD_SIGNAL`, el
arreglo para un `si_info` incoherente en SIGSEGV; `WINLATOR_GLIBC`, `BOX64_DYNACACHE` a 0 por defecto y el truco con que Box64
sigue los `mmap` de Wine sin los `MAP_NORESERVE`.

## Cómo se usa

1. El tarball, en `work/` (ignorada): `curl -L -o runtime-build/box64/work/box64-0.4.4.tar.gz
   https://github.com/ptitSeb/box64/archive/refs/tags/v0.4.4.tar.gz` (desde Git Bash, que pasa por el certificado de Avast). La
   receta comprueba su sha256.
2. La imagen y la compilación (unos 2 minutos: compila cruzado, sin emular arm64):

```bash
docker build -t pgs-box64-build runtime-build/box64
```

```bash
MSYS_NO_PATHCONV=1 docker run --rm --entrypoint bash -v "<repo>/runtime-build/box64/work:/work:ro" -v "<repo>/runtime-build/box64:/recipe:ro" -v "<carpeta con el box64 anterior>:/ref:ro" -v "<salida>:/out" pgs-box64-build /recipe/build.sh
```

`/ref/box64` es opcional: con él, la receta lo compara función a función con el nuevo (sin parches, 0 distintas). La salida,
`box64` y su sha256, va al bundle con [../bundle/](../bundle/README.md) (`/in/box64`).

## Qué comprueba

- El sha256 del tarball.
- Que el intérprete sea uno de 62 caracteres acabado en `/ld.so`: Gradle (`RuntimeExecutablesTask`) lo cambia por el
  `/data/data/<paquete>/ld.so` de cada variante, y solo cabe si hay sitio.
- El `RUNPATH` (`$ORIGIN/../rootfs/usr/lib`, como el de Winlator), que sea un ejecutable no PIE y que no pida una glibc más
  nueva que la 2.39 del rootfs.

## Byte a byte (la #586)

**Desde la [#586](../../docs/tareas/586-la-receta-de-box64-reproducible-byte-a-byte.md) (2026-12-03), dos compilaciones con las mismas
fuentes dan el mismo `bin/box64`**, y quien tenga el paquete de fuentes puede comprobar el del bundle por su sha256. Hasta entonces, de 24 a
31 bytes cambiaban en cada una: Box64 lleva en su `.rodata` la fecha y la hora de compilar (`__DATE__` y `__TIME__`, que dice al arrancar),
y el build-id depende de ellas. La receta exporta `SOURCE_DATE_EPOCH`, que el GCC usa para las dos, con **la fecha del parche más nuevo
que la lleve** (la cabecera `Date:` de `git format-patch`: los de upstream; los `NNNN-pgs-…` no la llevan) o, sin ninguno, la de la
etiqueta; con los doce de hoy, la del `0007`, 2026-11-06 19:36:04 UTC (el `0009` es anterior, y los nuestros no la llevan). El binario dice esa fecha, no
la del día en que se compiló.
Medido con dos pasadas seguidas (`a66bb99e…`, las dos iguales) y frente al del bundle `38a64ed3…` (`652ca84c…`, compilado sin ella): 0
funciones distintas y 30 bytes, el build-id y la fecha
([evidencia](../../docs/evidencia/r43-pc.md)). **Con el `0008`** (la #563), la receta da **`631e773d…`** (30.637.176 B), el mismo en dos
pasadas seguidas y, frente al `652ca84c…` del bundle `38a64ed3…`, con una sola función distinta, `LD2D` (300 → 412 B): el Box64 del
bundle de la #596 ([evidencia](../../docs/evidencia/r46-bundle.md)), que sustituye al del `38a64ed3…` desde que se junte.
**Con los doce** (la #598 y la #647), da **`cc8d836b…`** (30.637.248 B), el mismo en tres pasadas: el del bundle de la ronda 1 de
seguridad ([evidencia](../../docs/evidencia/r61-runtime.md)).

## Parches

Los de `patches/`, en orden, antes de compilar (con `patch -p1` en la carpeta de Box64). Sin ninguno, sale el mismo Box64 que
el de Winlator (el paso 1 de la #276); con los tres primeros, frente a él cambian solo `protectDB`, `protectDBJumpTable` y
`FillBlock64`; y con los siete (la [#562](../../docs/tareas/562-box64-el-top-del-x87-al-cortar-un-bloque-traducido-upstream.md)),
frente a los tres, solo `adjust_arch` y `get_size_arch` (donde el compilador mete `arch_build`); con el `0008` (la
[#563](../../docs/tareas/563-call-of-juarez-se-cae-al-empezar-el-episodio-1.md)), frente a los siete, solo `LD2D`; y con los doce, frente
a los ocho, lo que dicen las filas del `0009` al `0012`. Los `NNNN-pgs-…` son nuestros; los que llevan el título de su commit, de upstream.

**Un parche nuestro nuevo va en el mismo commit que `NOTICE`, `NOTICE.en` y la pantalla de licencias** (`license_box64_note` de los dos
idiomas): `ThirdPartyLicensesTest` cuenta los `NNNN-pgs-…` de `patches/` y los compara con lo que dice la pantalla («seis parches
propios»). Por eso el `0008` esperó en una carpeta `pendientes/` desde la junta de la cuadragésima cuarta ronda (2026-12-04) hasta el
bundle que lo lleva, el de la [#596](../../docs/tareas/596-el-proximo-bundle-el-0008-de-box64-y-las-recetas.md) (2026-12-07): así la
pantalla decía siempre lo que llevaba el APK.

| Parche | Qué hace |
| :--- | :--- |
| `0001-pgs-protectdb-avisa-de-tamanos-absurdos` | Diagnóstico, paso 3 de la #276: `protectDB` y `protectDBJumpTable` dicen por la salida de errores, con `[pgs #276]`, cuándo les piden quitar la escritura de más de 16 MB de una vez, con la dirección, el tamaño y quién llama (`__builtin_return_address`). No cambia lo que hacen. |
| `0002-pgs-protectdb-no-protege-tamanos-absurdos` | La red: con más de 16 MB, además de decirlo, vuelven sin proteger nada. Un bloque tiene como mucho 32.760 instrucciones (`MAX_INSTS`) de hasta 15 bytes, unos 480 KB, y todas las llamadas protegen el rango de un bloque: un rango mayor no puede ser bueno, y protegerlo dejaba sin escritura la memoria de Wine. Sin proteger, ese bloque solo pierde la detección de código que se reescribe a sí mismo. **No es el arreglo**: un final rancio a menos de 16 MB pasa y sigue quitando la escritura de lo que hay en medio (`efault.c`, con ~128 KB). Con el `0003` no debería saltar nunca; si salta, es otra causa, y el aviso dice quién llama. |
| `0003-DYNAREC-Small-change-on-dynablock-retry` | **El arreglo de la causa**: el commit [`eb49d3d9`](https://github.com/ptitSeb/box64/commit/eb49d3d97f3a21844f903d99dca80dec7add36bd) de upstream, portado sin cambios (solo la línea del trozo). Al cortar un bloque por un fallo en el pase 0, el final es el de la última instrucción que se queda, no la entrada siguiente de la tabla. Desde una v0.4.5 o posterior, sobra. |
| `0004-ARM64_DYNAREC-Addressed-more-issues-reported-in-4214` | Del commit [`09124eb6`](https://github.com/ptitSeb/box64/commit/09124eb6effcab7b7a3de46ced8aecd0c642df37) de upstream, **solo sus trozos de `dynarec_arm64_arch.c`** (lo demás del commit, en otros ficheros del dynarec, no se toma): el estado que `adjust_arch` rehace cuando una señal interrumpe un bloque traducido. `arch_build` solo apuntaba el último registro x87 (`x87_pos` y `x87_type` con `=` y no `\|=`), `adjust_arch` leía los `ymm` por su número y no por la posición apuntada, y `EMM0 + (x87_pos>>(i*4))&0x0f` aplicaba la máscara a la suma. Va antes del `0005`, cuyo contexto es la línea con los paréntesis. |
| `0005-ARM64_DYNAREC-Fixed-x87-top-restore-on-interrupted-block` | **El de la #562**: el commit [`430a408f`](https://github.com/ptitSeb/box64/commit/430a408f0ae964da7be1d136f4f55ddcd195bdb4) de upstream, sin cambios (solo la línea del trozo). Al cortar un bloque con la pila x87 desplazada, `adjust_arch` dejaba `emu->top` fuera de 0..7 (`emu->top -= delta`, sin `&7`), y lo siguiente que leía ST0 iba unos 32 GB más allá: Blood Omen caía así ([#505](../../docs/tareas/505-blood-omen-se-cae-al-saltar-su-intro.md)). |
| `0006-ARM64_DYNAREC-Fixed-ymm_pos-encoding-in-arch-restore` | El commit [`b00d767d`](https://github.com/ptitSeb/box64/commit/b00d767d1a22f1c8b6fce5fba4351953596879c9) de upstream, sin cambios (solo la línea del trozo): la posición de cada `ymm` que lee el `0004`, con el rango bien y en 64 bits. |
| `0007-ARM64_DYNAREC-Fix-native-flags-record-in-signal-arch-info` | El commit [`50855a1e`](https://github.com/ptitSeb/box64/commit/50855a1e2bdb0bd09135bb84d6904223775f16a5) de upstream, sin cambios (solo las líneas de los trozos): los flags nativos que se apuntan para rehacer el estado (solo el de `EQ` llegaba: los demás se asignaban sin `!!` a un campo de un bit) y, si no están diferidos, `emu->df` a `d_none`, para que nadie los vuelva a calcular encima. |
| `0008-pgs-x87-bias-strictfp-de-hotspot` | **El de la #563**, en el bundle desde la #596: HotSpot, la JVM de x86 de 32 bits (Java 1.4 a 8, la de los juegos que traen su `jre`), hace el `dmul` y el `ddiv` de un método `strictfp` con el x87 escalando por 2^−15360 y por 2^+15360, dos constantes de 80 bits que carga con `fld tbyte` (`StubRoutines::_fpu_subnormal_bias1` y `_bias2`): con el exponente de 15 bits de un x87, así redondea los subnormales como un `double`. Box64 hace el x87 en `double`: `LD2D` las dejaba en 0 y en infinito, y el producto daba 0 × ∞ = `NaN`, con el dynarec y con el intérprete. En la JDK 1.4.2, `Math.toDegrees` y `Math.toRadians` son `strictfp`, así que daban `NaN` siempre; y en Call of Juarez, la dirección del jugador y después su posición. Con el `0008`, `LD2D` carga esas dos (y solo esas: mantisa `0x8000000000000000` y exponente `0x03ff` o `0x7bff`) como 1,0, y el producto se hace en `double`, que es lo que pide `strictfp`. El valor de 80 bits original se queda en `STld(i).ld`, así que un `fstp tbyte` sin tocarlas lo vuelve a escribir igual. Lo prueban `x87strict.c`, `x87563.c` y `x87trans.c` de [docs/evidencia/r44-x3/](../../docs/evidencia/r44-x3/), contra un x87 de verdad: con el `0008`, el `dmul` y el `ddiv` estrictos dan bit a bit lo mismo (también los subnormales) y lo demás no cambia. Nuestro: upstream no lo tiene en la v0.4.4 [sin mirar en su `main`]. |
| `0009-INTERP-Fixed-FIST-FISTP-FISTTP-range-check` | **La #598**: el commit [`2f47bdff`](https://github.com/ptitSeb/box64/commit/2f47bdff3ae9b3b7fb462fea0579cd3e87551e75) de upstream (2026-10-07), sin cambios salvo la línea de cada trozo (una menos en la v0.4.4). El intérprete miraba el rango de `FIST`, `FISTP` y `FISTTP` antes de redondear: `FISTP` de 32 bits de 2147483647,5 truncando daba `0x80000000`, y un x87, `0x7fffffff` (lo vio `r44-x3` con `x87563.c`). Ahora redondea primero (`trunc` en `FISTTP`) y mira el resultado; y en 64 bits, 2^63 queda fuera. El dynarec, igual. Con él, la receta da **`71ecec0f…`** (30.637.920 B; el mismo en dos pasadas), y frente al `631e773d…` cambian 4 funciones: `RunDB`, `RunDF`, `TestDB` y `TestDF`. Lo prueba [fist598.c](../../tools/runtime-diagnostics/box64/fist598.c) contra un x87 de verdad ([evidencia](../../docs/evidencia/r55-arreglos.md), sección 1.4). De upstream: no cuenta para `NOTICE`. Lo lleva la etiqueta `v0.4.5-2` de upstream (2026-12-03; la `v0.4.5-1`, del 2026-08-07, no: `gh api …/compare`): con un Box64 desde ella, sobra |
| `0010-pgs-fisttp-m64-rango-tras-truncar` | **Nuestro, también de la #598**: lo que el `2f47bdff` no tocó. `FISTTP` de 64 bits (`DD /1`, en `src/emu/x64rundd.c`) seguía mirando el rango antes de truncar, con `isgreater(ST0.d, 2^63)`: 2^63 pasaba y la conversión se desbordaba (`0x7fffffffffffffff`; un x87 guarda `0x8000000000000000` y pone IE). Ahora, como el `FISTP` de 64 bits del `2f47bdff`: `trunc`, y fuera de rango desde 2^63. En el `main` de upstream sigue igual (2026-12-17), y está contado en [ptitSeb/box64#4901](https://github.com/ptitSeb/box64/issues/4901). Sin `Date:`, para no mover `SOURCE_DATE_EPOCH`. Es el único sitio del x87 que quedaba: `native_fistp64` y `native_fistt64` (`dynarec_native_functions.c`) tienen lo mismo, pero en la v0.4.4 nadie las llama. Con el `0009` y él, la receta da **`37246e27…`** (30.637.272 B; el mismo en dos pasadas), y frente al `71ecec0f…` cambian `RunDD` y `TestDD`; por el intérprete, `fist598.c` da byte a byte lo del x87 ([evidencia](../../docs/evidencia/r55-arreglos.md), sección 4). |
| `0011-pgs-sse-a-entero-rango-tras-redondear` | **Nuestro, la [#647](../../docs/tareas/647-las-conversiones-de-sse-del-interprete-de-box64-miran-el.md)**: lo mismo que el `0009`, en las conversiones de SSE del intérprete. `CVTTSD2SI` y `CVTSD2SI` a 32 bits, `CVTTPD2DQ` y sus formas VEX miraban el rango antes de truncar o de redondear: 2147483647,5 daba `0x80000000`, y un x86, `0x7fffffff`. Las demás (precisión simple, 64 bits, `CVTPD2DQ`, MMX) ya daban lo del x86. En el `main` de upstream sigue igual (`526c3176`, 2026-12-22). Sin `Date:`. Con el `0009` y el `0010` delante, la receta da **`a9661fd3…`** (30.637.248 B), y frente al `37246e27…` cambian 8 funciones, todas del intérprete: `RunF20F`, `Run660F`, `RunAVX_F20F`, `RunAVX_660F` y sus gemelas `Test…`. Lo prueba [sseconv647.c](../../tools/runtime-diagnostics/box64/sseconv647.c) contra un x86 de verdad: por el intérprete, de 134 resultados distintos de 16.848 a **0** ([evidencia](../../docs/evidencia/r60-cierres.md), sección 1) |
| `0012-pgs-cvtpd2pi-sin-pasar-por-float` | **Nuestro, también de la #647, en el dynarec**: `CVTPD2PI` con `BOX64_DYNAREC_FASTROUND=1` —lo que lleva la app— pasaba los dos `double` por precisión simple, y un entero de más de 24 bits salía mal: 16777217,0 daba 16777218. Ahora va por `int64`, como `CVTTPD2PI` y `CVTPD2DQ`, con las mismas instrucciones (dos). En el `main` de upstream sigue igual (`526c3176`). Sin `Date:`. Con él, la receta da **`cc8d836b…`** (30.637.248 B; el mismo en dos pasadas), y frente al `a9661fd3…` cambian las pasadas de `dynarec64_660F` (la 0, la 2 y la 3) y las dos funciones que llevan el resumen de las fuentes del dynarec (`ReadDynaCache` y `SerializeMmaplist`), ninguna de tamaño. Con `sseconv647.c` y `FASTROUND=1`, de 74 enteros mal que sí caben a **0**; quedan los 3.260 que no caben, que ese atajo no mira a propósito ([evidencia](../../docs/evidencia/r60-cierres.md), sección 1). |

**Del `0004` al `0007`, de dónde salen** (la #562, 2026-12-02): son los commits de upstream que tocan `dynarec_arm64_arch.c` desde la
v0.4.4 hasta `main` del 2026-12-02 y arreglan lo que se rehace tras una señal; los otros tres que lo tocan (`12636eb3`, la cabecera de
licencia; `11effee6`, `lrcpc`, y `528c7d19`, Box64EC) no son de esto. Con los cuatro, `adjust_arch` y `arch_build` quedan como los de
upstream, salvo esos tres. Aplican seguidos sobre la v0.4.4 sin desplazar el contexto (`patch -F0`).

**Los finales de línea** (la [#598](../../docs/tareas/598-el-interprete-de-box64-trunca-mal-un-fistp-justo-por-debajo.md), 2026-12-17): en
la v0.4.4, algunos ficheros mezclan CRLF y LF (`src/emu/x64rundb.c`, 142 de 199 líneas con CRLF; `x64rundf.c`, 123 de 169; `x64rundd.c`,
125 de 164: 29 ficheros de `src/` llevan alguna), y un parche de upstream, que ya los tiene en LF, no casa («Hunk #1 FAILED at 31
(different line endings)»). Antes de cada parche, `build.sh` pasa a LF los ficheros que toca (los `+++ b/` del parche). No cambia el
binario: con los ocho de `patches/`, la receta da el mismo **`631e773d…`** (0 funciones distintas), medido el 2026-12-17
([evidencia](../../docs/evidencia/r55-arreglos.md), sección 1.3).

## Pendientes del bundle siguiente

**Ninguno desde `r61-runtime`** (2026-12-22, la ronda 1 de seguridad del runtime, la
[#623](../../docs/tareas/623-un-plan-para-actualizar-los-componentes-cada-cierto-tiempo.md)): del `0009` al `0012`, que esperaban aquí,
van en `patches/`. Los parches listos que el bundle de hoy no lleve se dejan en una carpeta `pendientes/`, y la receta solo aplica los de
`patches/`, así que sigue dando el `box64` del bundle. **Para que uno entre**: moverlo a `patches/` (con su fila en la tabla de arriba) en
el commit del bundle que lo lleve, compilar con la receta y rehacer el bundle con [../bundle/](../bundle/README.md); uno nuestro
(`NNNN-pgs-…`), además, con `NOTICE`, `NOTICE.en` y la pantalla de licencias en el mismo commit (arriba).

## Licencia

MIT (`LICENSE` de Box64), en `NOTICE` y en la pantalla de licencias, como antes.
