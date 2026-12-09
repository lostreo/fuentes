# El asset de vkd3d-proton

`vkd3d.tar.gz` lleva las DLL de **vkd3d-proton 3.0.1, compiladas por nosotros desde su etiqueta con nueve parches nuestros, y
uno más en su submódulo dxil-spirv** (versión `3.0.1-pgs`, #227, #228, #282, #300 y #303): el
`d3d12.dll` y el `d3d12core.dll` de 64 y de 32 bits, que la app despliega en `files/runtime/vkd3d/` y copia al prefijo de Wine
en cada lanzamiento —las de 64 a `system32` y las de 32 a `syswow64`, como DXVK—. No se versiona (va en
`apps/android-shell/app/src/main/assets/runtime/`, que está en `.gitignore`); esta es la receta para rehacerlo (tarea #203).

## Cómo se usa

```bash
docker build -t pgs-vkd3d-build runtime-build/vkd3d-proton
```

```bash
docker run --rm -v "<salida>:/out" pgs-vkd3d-build
```

En este PC, Avast intercepta el HTTPS y el `git` del contenedor no se fía de su raíz («server certificate verification failed»):
se le da en PEM, sacada del almacén de Windows (`Cert:\LocalMachine\Root`, «Avast Web/Mail Shield Root»), con
`-e GIT_SSL_CAINFO=/certs/avast.pem -v "<carpeta con avast.pem>:/certs:ro"` en el `docker run` (#303); sin tocar el sistema.

Deja `<salida>/vkd3d.tar.gz`, que va a `apps/android-shell/app/src/main/assets/runtime/`. La receta clona la etiqueta `v3.0.1`
de [HansKristian-Work/vkd3d-proton](https://github.com/HansKristian-Work/vkd3d-proton), **se para si no apunta al commit
`3b10bd7a`** —lo medido en los móviles es de ese árbol—, aplica [patches/](patches/) con `git am` y los de
[patches/dxil-spirv/](patches/dxil-spirv/) con `git am` dentro de ese submódulo (en la raíz no se ven sus ficheros), compila con
`package-release.sh` y empaqueta de forma determinista (orden, dueño, permisos y fechas fijos); desde la #589, también las DLL (abajo,
«Byte a byte»). El 2026-10-06, dos compilaciones sin parches dieron las mismas DLL (los mismos tamaños; byte a byte, sin comparar); con los cuatro parches, el
paquete medía 5.041.533 B; con los seis (2026-10-12, #228), 5.041.937 B (sha256 `856ab3e4…`), y con los siete (2026-10-16,
#282), 5.041.918 B (sha256 `578e1456…`); con el de dxil-spirv (2026-10-22, #300), 5.041.931 B (sha256 `68817743…`); y con
el `0008` (2026-10-24, #303), 5.042.245 B (sha256 `3a84dcef…`). Con el `0009` (2026-11-29, `VB36` de la #531), 5.047.487 B
(sha256 `3fdd2909…`), en los assets desde la junta de la trigésima cuarta ronda (2026-11-30; [evidencia](../../docs/evidencia/r34-531-d3d12.md),
y en el APK, [r34-junta.md](../../docs/evidencia/r34-junta.md)).

**No hay que tocar nada más en la app.** Gradle empaqueta el sha256 del asset como `runtime/vkd3d.id` (tarea `vkd3dId`), y la
app, si no coincide con el del instalado, lo vuelve a extraer (`provisionVkd3dFromAssets`). El lanzador copia las DLL al
prefijo si su contenido cambia (`cmp`), y `WINEDLLOVERRIDES` las pone como nativas (`d3d12,d3d12core=n,b`): sin ellas en el
prefijo, caen a las de Wine, como antes.

## Byte a byte (la #589)

**Desde la [#589](../../docs/tareas/589-las-recetas-de-wine-dxvk-vkd3d-proton-y-dosbox-reproducibles.md) (2026-12-04), dos
compilaciones dan el mismo `vkd3d.tar.gz` byte a byte.** Hasta entonces cambiaban, como en DXVK, la fecha de cada PE (el `ld` y el
`strip` de mingw) y el hash del commit de los parches, que vkd3d-proton lleva en su código como una constante de 64 bits
(`vkd3d_build = 0x<15 cifras>`, de `git describe --abbrev=15`, en `vkd3d_build.h`; y la usa su caché de *pipelines*): `git am` creaba los
commits con la hora de aplicarlos. Ahora la receta exporta `SOURCE_DATE_EPOCH` con **la fecha del parche más nuevo** (de los de
vkd3d-proton y del de dxil-spirv; todos llevan su `Date:`), hoy la del `0009`, 2026-11-29 20:35:31 UTC, y aplica los parches con
`git am --committer-date-is-author-date`: el commit sale siempre el mismo (`4a740def5da56d2…` con los nueve de hoy).

Medido el 2026-12-04 con la imagen `pgs-vkd3d-build` (la del paquete de los assets): dos compilaciones seguidas, **el mismo
`vkd3d.tar.gz`, `a1a5f083…`** (5.047.514 B). Frente al de los assets (`3fdd2909…`): los textos de licencia, iguales; las dos `d3d12.dll`,
solo con otras fechas; y las dos `d3d12core.dll`, con 57 y 64 bytes de su `.text` distintos, todos de esa constante (`c0e4110d5d7c865`,
la del commit de entonces, frente a `4a740def5da56d2`), tal cual y corrida 4 bits ([evidencia](../../docs/evidencia/r44-pc.md),
sección 1). **Para el próximo**; y como con cada vkd3d-proton nuevo hasta ahora, la constante es otra: la caché de *pipelines* de cada
juego (`files/cache/vkd3d/`) se rehace una vez.

## Por qué vkd3d-proton

El `d3d12` de Wine 11.0 no se entiende con el `dxgi` de DXVK, que va para todos los juegos: pide al adaptador una interfaz de
Wine que el de DXVK no tiene, y `D3D12CreateDevice` falla («d3d12_get_adapter Invalid adapter …, hr 0x80004002»). Con el `dxgi`
de Wine el dispositivo se crea, pero su swapchain exige alfa opaca, que Mesa no ofrece en el único visual de 32 bits de nuestro
servidor X. Y mirando el ejecutable no se sabe qué juego es de DirectX 12, así que un `dxgi` por juego iría a mano. vkd3d-proton
trabaja con el `dxgi` de DXVK, como en Proton. Lo medido, en
[docs/evidencia/203-directx-12.txt](../../docs/evidencia/203-directx-12.txt).

**Dónde sirve**: con Turnip (POCO F6, Adreno 735), Delores se juega a ~98 FPS. **Y desde la #227, por Vortek en el Pixel 9**
(Mali-G715 r54), con los parches de abajo, también a ~98 FPS. **En el POCO X6 Pro (Mali-G615 r44p1), todavía no**: su driver no
trae ninguna extensión del divisor ni los *push descriptors*; el plan, en
[docs/roadmap/directx12-mediatek.md](../../docs/roadmap/directx12-mediatek.md) (#228), y los parches `0005` y `0006` son de él.

## Los parches

Para la Mali por Vortek (#227 y #228), que no tiene todo lo que exige vkd3d-proton 3.0.1. Cada uno solo actúa donde falta lo
que exigía: con Turnip, nada cambia. Lo medido, en [docs/evidencia/227-vkd3d-proton-mali.txt](../../docs/evidencia/227-vkd3d-proton-mali.txt)
y [docs/evidencia/228-mt22-bindless-r44p1.txt](../../docs/evidencia/228-mt22-bindless-r44p1.txt).

| Parche | Qué hace | Por qué |
| :--- | :--- | :--- |
| `0001-pgs-khr-vertex-attribute-divisor` | Acepta `VK_KHR_vertex_attribute_divisor` si no hay la EXT | El driver de la Mali solo trae la KHR, y vkd3d-proton solo conoce la EXT. Las capacidades comparten estructura; las propiedades, no |
| `0002-pgs-zero-vertex-attribute-divisor` | Un `InstanceDataStepRate` de 0 usa el divisor máximo del driver | La Mali no tiene `vertexAttributeInstanceRateZeroDivisor`. Con 4.294.967.295, todas las instancias leen el mismo elemento, como con el cero |
| `0003-pgs-single-texel-alignment` | Sin la alineación de un texel, aviso en vez de fallar | La Mali pide 64 B en los búferes de texels de escritura; una vista en otro desplazamiento queda fuera de lo que admite |
| `0004-pgs-robustness2` | Sin `robustBufferAccess2` ni `robustImageAccess2`, aviso en vez de fallar | La Mali trae `robustness2` sin ellas, como con el `0016` de DXVK (`D25`): un acceso fuera de rango puede no dar cero |
| `0005-pgs-descriptor-count` | Con menos de un millón de descriptores anunciados por etapa, aviso en vez de fallar, y el millón de siempre | El r44p1 anuncia 500.000, pero crea, reserva y lee bien los conjuntos de un millón (`MT22` de la #228) |
| `0006-pgs-no-vertex-attribute-divisor` | Sin ninguna extensión del divisor, divisor máximo 1 y aviso; cada pipeline con un paso distinto de 1 lo dice | El r44p1 no trae ni la EXT ni la KHR. Esos dibujos salen con divisor 1, mal; el resto funciona. Es la red hasta que Vortek emule el divisor (fase 3 del plan) |
| `0007-pgs-host-heap-size` | Los montones de solo CPU, con disposiciones del tamaño de los de los shaders (el de D3D12) si el driver anuncia menos | vkd3d-proton saca el tamaño de sus disposiciones de los `maxDescriptorSetUpdateAfterBind*` —500.000 en el r44p1— y reserva el conjunto con la cuenta variable del montón —1.000.000—, mayor que el *binding*. El driver no lo comprueba: al llenarlo de nulos escribía fuera del conjunto, y el proceso caía con SIGBUS o SIGSEGV en `vkUpdateDescriptorSets` (#282). Los de los shaders ya van con el millón desde el `0005`. Con un driver que anuncia más (el de Qualcomm, 16.777.216; el r54p3 del Pixel 9, 8.388.608), nada cambia |
| `0008-pgs-new-sequence-heap-dirty` | Al partir una lista de comandos en otro *command buffer* (`d3d12_command_list_begin_new_sequence`), marca el montón de *descriptor buffers* como sucio solo si se usan *descriptor buffers* | El estado de los montones de la lista es una **unión**: con conjuntos de descriptores, el byte de `buffers.heap_dirty` es el bajo de `sets.vk_sets[3]`. Al partir la lista —lo hace el camino de *suspend/resume* de los *tilers*, que toman los Mali—, ese `true` cambiaba el byte bajo del conjunto 3 (el de las SRV de un montón CBV_SRV_UAV, sin descriptores mutables) por un 1, y el siguiente dibujo ligaba basura: con Unity forzado a DirectX 12 en el r44p1, la app entera caía en `vkCmdBindDescriptorSets` a los pocos segundos (#303). Con *descriptor buffers*, que es lo único que lee ese campo, igual que antes; con conjuntos, `invalidate_all_state` ya marca todos para volver a ligarlos. Sigue igual en el `master` de vkd3d-proton (el campo se llama ahora `global_heap_dirty`) |
| `0009-pgs-folded-descriptor-sets` | Sin descriptores mutables ni *descriptor buffers*, si los conjuntos de los montones y el de los *samplers* estáticos no caben en los que ata el driver (`maxBoundDescriptorSets`), funde los de CBV, SRV y UAV en uno, con un *binding* por tipo de descriptor: los *pipeline layouts* toman 2 conjuntos para los montones, y 4 como mucho con los *samplers* estáticos y los descriptores raíz. Cada info guarda su conjunto en el montón, así que las escrituras y las copias no cambian: en un montón visible, todas apuntan al fundido, cada una en su *binding*; los de solo CPU siguen con un conjunto por info, con el *binding* en ese mismo número. Los *shaders* reciben el conjunto y el *binding* por la firma raíz, como siempre: dxil-spirv no cambia. Solo el último *binding* de un conjunto puede tener la cuenta variable, así que los del fundido tienen un tamaño fijo, el mayor dentro de lo que anuncia el driver por conjunto y por etapa (en el r32p1, 99.986), y ese es el montón visible de CBV_SRV_UAV más grande: uno mayor no se crea (`E_INVALIDARG`, como por encima del límite de D3D12). El log lo dice (`INFO`, «Lostreo: the device binds N descriptor sets; …»). **Para probarlo** en un driver que ata más: `VKD3D_PGS_MAX_DESCRIPTOR_SETS` y `VKD3D_PGS_MAX_SET_DESCRIPTORS` bajan `maxBoundDescriptorSets` y los límites de descriptores (diagnóstico; sin ellas, nada cambia) | El r32p1 de los Galaxy A25, A26, A33 y A53 ata 4 conjuntos, y con 5 o más se cae dentro de `vkCreatePipelineLayout` (`VB05`, medido en un A25); vkd3d-proton usa 6 para sus montones, más el de los *samplers* estáticos. Con mutables o *descriptor buffers* (Turnip, el r54p3 del Pixel 9), o con conjuntos de sobra (el r44p1 del X6 Pro, 7: 6 + 1), nada cambia. Lo medido, por Turnip en el X3 (la Adreno 618 ata 4) con los mutables y los *descriptor buffers* apagados: 88 tests de 88 con el parche, 51 sin él; con los 500.000 descriptores del r32p1, 85 (los 3 que crean un montón visible de un millón), en la [evidencia](../../docs/evidencia/r34-531-d3d12.md) |

Se escriben sobre el árbol de la etiqueta y se exportan con `git format-patch`, como los de DXVK.

### El de dxil-spirv

dxil-spirv (MIT) es un submódulo de vkd3d-proton (`subprojects/dxil-spirv`, en `62dbb07f` en la 3.0.1): traduce el DXIL y, desde
la 3.0, también el DXBC, con dxbc-spirv delante. Sus parches van en [patches/dxil-spirv/](patches/dxil-spirv/), escritos sobre ese
*commit*, y la receta los aplica dentro del submódulo.

| Parche | Qué hace | Por qué |
| :--- | :--- | :--- |
| `0001-pgs-dxbc-no-nv-itof-workaround` | No enciende el arreglo para Nvidia de dxbc-spirv (`hasNvUnsignedItoFBug`) al traducir DXBC: un entero sin signo de 32 bits se convierte a float directamente | Con él, cada `utof` —y `resinfo` y `sampleinfo` en float— pasaba antes por un entero de 64 bits, y el SPIR-V declaraba `Int64`. Sin `shaderInt64`, como en el driver r38p1 de Mali, vkd3d-proton no creaba esas *pipelines*: Delores se paraba en su generador de *mipmaps* (#300). El valor es el mismo; el paso por 64 bits solo esquiva un fallo del driver de Nvidia anterior a la 580, y DXVK solo lo enciende ahí. Con `shaderInt64`, cambia la instrucción, no el resultado ([evidencia](../../docs/evidencia/300-vkd3d-sin-int64.md)) |

## Su caché

vkd3d-proton guarda su caché de pipelines en el directorio de trabajo si no se le dice otra cosa, es decir, en la carpeta del
juego. La app le da una por juego, `files/cache/vkd3d/<id del juego>/`, con `VKD3D_SHADER_CACHE_PATH` (por `Z:`, porque la lee
código de Windows); ahí deja `vkd3d-proton.<ejecutable>.cache`.

## Licencias

vkd3d-proton es **LGPL-2.1-or-later**: `COPYING` (el aviso) y `LICENSE` (el texto) van en el paquete, y en `licenses/` las de
cada submódulo del árbol —dxil-spirv y dxbc-spirv (MIT), SPIRV-Cross y SPIRV-Tools (Apache-2.0), y las cabeceras de Khronos—,
copiadas por la receta. Cuál de ellos entra en cada DLL no se ha mirado fichero a fichero (la receta de Mesa sí lo hace,
`G12`). Al ser LGPL, al distribuir el APK hay que ofrecer su fuente: ver [docs/antes-de-publicar.md](../../docs/antes-de-publicar.md).
