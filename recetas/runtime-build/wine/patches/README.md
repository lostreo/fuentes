# Parches de Wine

`build.sh` aplica aquí, en orden y antes de compilar, los `.patch` de este directorio. Si uno no
aplica, la compilación se para.

Dos clases, y el nombre dice cuál es cada uno:

- **De upstream**: arreglos que ya están en Wine, traídos tal cual de gitlab.winehq.org, con el
  commit en el nombre. Se borran al subir a una versión que ya los trae.
- **Nuestros**, con `pgs` en el nombre: cambios que Wine no tiene. Cada uno explica aquí qué
  arregla, cómo se midió y por qué no hay otra forma. **No se mandan a Wine como código**: Wine no acepta
  código escrito con un LLM (la pregunta de `Developer-FAQ.md` de su wiki, y `Clean-Room-Guidelines.md`; mirado
  el 2026-11-20). Un fallo se le puede contar en un informe sin código, si lo decide el usuario.

**Un parche nuevo se cuenta en `NOTICE`** (la entrada de Wine, con su número) **y en `license_wine_note`** de
`values/` y `values-es/`: `ThirdPartyLicensesTest` lo comprueba (el `0018` entró sin contarlo y salió al
juntar, `7ccecc66`).

## Los de hoy (Wine 11.0): `0001` a `0021`, los veintiuno nuestros

### `0001-pgs-mfreadwrite-shareable-copy.patch` — nuestro, tarea #73

**Qué arregla**: los vídeos de Media Foundation de Unity salían en negro. DOOM I: sus cuatro
vídeos de arranque, 27 s de negro.

**Por qué**: Unity decodifica en un dispositivo D3D11 y pinta en otro. Pide al procesador de vídeo
que sus texturas se puedan compartir —`MF_SA_D3D11_SHARED_WITHOUT_MUTEX` en sus atributos de
salida— y, con cada frame, llama a `IDXGIResource::GetSharedHandle` para abrirlo desde el otro
dispositivo. Pero el lector de Wine (`dlls/mfreadwrite/reader.c`) no le da la muestra del
procesador: con dispositivo D3D, **copia cada frame en una muestra de su propio asignador**
(`source_reader_copy_sample_buffer`), y ese asignador solo se hace compartible si los atributos
están en el **lector**. Unity los pone en el procesador, y además después de que el lector haya
creado su asignador. La copia no se puede compartir, `GetSharedHandle` devuelve NULL y Unity lo dice
en su `Player.log`: *«Got null handle from IDXGIResource::GetSharedHandle.»*

**El cambio**: si la aplicación no dice nada sobre compartir y el lector tiene un gestor de
dispositivos DXGI, las texturas de esa copia se crean compartibles
(`MF_SA_D3D11_SHARED_WITHOUT_MUTEX`). Es una rama `else if` en
`source_reader_create_sample_allocator_attributes`; lo que la aplicación pida explícitamente se
sigue respetando.

**Cómo se midió** (2026-09-21, POCO X3, DOOM I Enhanced por intent): con el parche, **0** mensajes
*«Got null handle»* —antes, 19 por arranque—, 20 llamadas a `GetSharedHandle` que devuelven un
*handle* global y 20 texturas importadas por DXVK en el dispositivo de render; y la primera imagen
de la intro a los 12,9–13,2 s en tres arranques, en vez de a los ~41, con los logos de Bethesda,
id y Nerve y el aviso legal ([captura](../../../docs/evidencia/73-doom-intro-videos.png)).
Necesita el DXVK con la serie D3DKMT de [../../dxvk/](../../dxvk/README.md): con la 2.4 o la 2.7.1
oficiales la textura compartida no se abre aunque se pueda crear.

**Upstream**: sin cambios en la rama principal de Wine a 2026-09-21 en estas dos funciones.

### `0002-pgs-coremessaging-dispatcherqueue-statics.patch` — nuestro, tarea #70

**Qué arregla**: DOOM I carga y descarga `coremessaging.dll` decenas de veces por segundo durante
toda la sesión. Cuesta CPU: ~10–12 puntos de un núcleo en la demo.

**Por qué**: dos hilos de Unity (`GameAssembly.dll`) piden
`Windows.System.DispatcherQueue.GetForCurrentThread` sin parar desde que empieza a cargar, 5 s
después de lanzar. Wine no tiene esa clase: solo `DispatcherQueueController`. La 10.10 registraba
para `coremessaging.dll` todas las clases de `windows.system.idl` —su `classes.idl` era un
`#include` con `#pragma makedep register`—, y la 11.0 ya no registra esta, pero un prefijo que viene
de la 10.10 conserva la clave. Así que `RoGetActivationFactory` carga la DLL, su
`DllGetActivationFactory` responde `CLASS_E_CLASSNOTAVAILABLE`, combase la descarga al fallar, y
la llamada siguiente la vuelve a cargar. En un prefijo creado con la 11.0 la clave no está y falla
antes, sin cargar nada; no se ha medido cuánto cuesta ese caso.

**El cambio**: la fábrica de `Windows.System.DispatcherQueue` con `IDispatcherQueueStatics`, y la
clase registrada en `classes.idl`. `GetForCurrentThread` devuelve `NULL` con `S_OK`, que es lo que
da Windows en un hilo sin cola, y en Wine ningún hilo tiene una: `get_DispatcherQueue` y
`CreateOnDedicatedThread` del controlador siguen siendo *stubs*.

**Cómo se midió** (2026-09-21, POCO X3, DOOM I por intent, cambiando solo `coremessaging.dll` de
64 bits):

- Con `+relay` limitado a cuatro funciones de combase (`RelayInclude` en el registro) y
  `+loaddll`: con la de la 11.0, 1345 llamadas en 14,9 s —993 `CLASS_E_CLASSNOTAVAILABLE`,
  348 `CO_E_NOTINITIALIZED`— y **530 cargas y 530 descargas** de `coremessaging.dll`. Con el
  parche, 12.965 llamadas en 60,9 s —12.607 `S_OK`, 357 `CO_E_NOTINITIALIZED`— y **una carga,
  ninguna descarga**. El ritmo de llamadas sube porque cada una cuesta menos: el juego no reintenta
  por el error, sondea.
- CPU del proceso con `top -H` en la demo, tres muestras de 5 s por sesión, alternando: **124,7 y
  122,7 %** con la de la 11.0; **110,0 y 113,3 %** con el parche.
- Sin cambio medible en lo demás: FPS medio de 100 s de sesión, del reporte de la app, 31 y 28
  frente a 31 y 29; primera imagen a los 12,5 y 12,9 s frente a 13,1 y 13,3.
- Con el runtime compilado por la receta: la app actualizó el prefijo sola (`wineboot -u = 0 en
  54 s`), que volvió a registrar la clase; `coremessaging.dll` se carga una vez y ninguna más, 0
  errores de combase, y la CPU en **117,7 y 114,1 %**. La intro de DOOM se sigue viendo,
  Civilization IV y Oxenfree dibujan igual y el audio sigue activo.

Las cifras en bruto están en [70-dispatcherqueue.txt](../../../docs/evidencia/70-dispatcherqueue.txt).

**Upstream**: a 2026-09-21, la rama principal de Wine sigue registrando solo
`DispatcherQueueController`.

### `0003-pgs-win32u-vulkan-present-scaling-caps.patch` — nuestro, tarea #76

**Qué arregla**: un juego que pide pantalla completa a una resolución que no es la de la pantalla.
Tomb Raider: Anniversary, a 640×480, no pasaba de *«Failed to initialize Direct3D with current
settings»*.

**Por qué**: nuestro servidor X no cambia de modo (x11drv usa `NoRes`), así que la app activa la
opción `EmulateModeset` de Wine: el juego ve su 640×480 y Wine escala su ventana a la pantalla. Para
Vulkan, win32u crea entonces el *swapchain* con `VkSwapchainPresentScalingCreateInfoEXT` y
`VK_PRESENT_SCALING_STRETCH_BIT_EXT` **sin comprobar que la superficie lo admita**. El WSI X11 de Mesa
declara `supportedPresentScaling = 0`, y con esa petición el proceso se estrella: SIGSEGV dentro de
`libvulkan.so.1` —el cargador 1.3.301 del rootfs, sin símbolos; por su código, la función que
reenvía `vkCreateSwapchainKHR` al driver— y Wine aborta con `Assertion failed: !status &&
"vkCreateSwapchainKHR"`. Si el fallo está en el cargador o en el WSI de este Turnip no se ha
aislado: sin la petición, no hay fallo.

**El cambio**: antes de pedir el escalado, se consulta `VkSurfacePresentScalingCapabilitiesEXT` con
`vkGetPhysicalDeviceSurfaceCapabilities2KHR` para el modo de presentación del *swapchain*, y solo se
pide si la superficie ofrece *stretch*. Si no, el *swapchain* se crea sin escalado, como cuando las
medidas coinciden.

**Cómo se midió** (2026-09-22, POCO X3, Tomb Raider: Anniversary por intent, con `EmulateModeset`):
la traza `+vulkan` dice `surface_supports_stretch ... supported present scaling 0`, no hay fallo, y
el juego llega a su menú a 640×480 escalado a 960×720 —4:3, centrado y sin deformar— a 26,4–26,9 FPS
([captura](../../../docs/evidencia/76-tomb-raider-640x480.png)). Wine crea la ventana de 960×720; qué
pieza estira la imagen de 640×480 hasta ella —el servidor X o el renderer— no se ha mirado en el
código. DOOM I, Civilization IV y Oxenfree, con la opción puesta, siguen igual.

**Desde la #107 la app no activa `EmulateModeset`**: el servidor X tiene RandR y cambia de modo de verdad, así que este
camino solo se usa si a un juego se le pone la emulación a mano (por juego, `AppDefaults`). El parche se queda: sin él,
ese juego se estrellaría al crear su *swapchain*.

**Upstream**: a 2026-09-22, la rama principal de Wine sigue pidiendo el escalado sin consultarlo.

### `0004-pgs-winex11-keysyms-without-xkb.patch` — nuestro, tarea #90

**Qué arregla**: los juegos que leen el teclado por **scan code** no recibían ninguna tecla. El caso
visto: DOSBox, con SDL 1.2. El lanzador de GOG de The Ultimate Doom y Bio Menace se quedaba en su
pregunta —«Which program do you want to run?»— aunque la tecla llegaba a su ventana. DOOM I,
Civilization IV y los demás, que leen la tecla virtual, funcionaban.

**Por qué**: Wine 11 averigua qué keysym tiene cada keycode **solo por XKB**: siete llamadas a
`XkbKeycodeToKeysym`, sin alternativa —cuatro en `X11DRV_InitKeyboard`, una en
`X11DRV_KEYBOARD_DetectLayout` y dos más—.
Nuestro servidor X —el de Winlator— no tiene la extensión XKEYBOARD, y sin ella libX11 devuelve
`NoSymbol` para todo. Wine no reconoce entonces ninguna distribución —`matches=0, mismatches=0` con
las 64— y, al final de `X11DRV_InitKeyboard`, da a cada tecla «sin identificar» un scan code
arbitrario a partir de `0x60`: `assigning scancode 60 to unidentified keycode 10 (NoSymbol)`. El «1»
llegaba como `vkey 0x31 scan 60`; el de un teclado de PC es `0x02`. La tecla virtual sí sale bien: a
las teclas que no encuentra en ninguna distribución, Wine les da una en otra pasada que usa
`XLookupKeysym`, y esa sí cae al mapa básico sin XKB. Por eso DOOM no lo notaba.

**El cambio**: un ayudante `keycode_to_keysym` en `dlls/winex11.drv/keyboard.c`, y las siete
llamadas pasan por él. Con XKB (`XkbUseExtension`) hace lo mismo que antes; sin XKB llama a
`XKeycodeToKeysym`, que libX11 resuelve con el mapa básico del servidor (`GetKeyboardMapping`). Es lo
que usaba Wine antes de pasarse a XKB. Compila con un aviso: `XKeycodeToKeysym` está marcada como
obsoleta.

**Cómo se midió** (2026-09-23, POCO X3, The Ultimate Doom por intent, con
`WINEDEBUG=+event,+key,+keyboard,+dinput`):

- Sin el parche: `DetectLayout matches=0, mismatches=0` en las 64 distribuciones; `keycode 10 => vkey
  0000` en la primera pasada de `X11DRV_InitKeyboard`, y el scan code `0x60`. Con `test_key "1"`, `vkey
  0x31 scan 60` y DOSBox sin moverse.
- Con el parche: `matches=47, mismatches=0` con la distribución US; ninguna tecla sin identificar; `vkey
  0x31 scan 02`. **DOSBox recibe la tecla**: The Ultimate Doom pasa de su lanzador a arrancar DOOM, y
  Bio Menace llega a su secuencia de títulos con «1» e Intro.
- DOOM I Enhanced, igual: Esc abre «¿Salir del juego?» e Intro sale con código 0; 37,66 FPS de media en
  su demo.

Hizo falta además un arreglo en el servidor X: su `GetKeyboardMapping` mandaba la mitad de los
keysyms que pide el protocolo, y Xlib leía fuera de lo recibido para los keycodes 132–255 (marcado en
`KeyboardRequests.java` y en `PROCEDENCIA.json` del módulo `xserver-winlator`, que salió de la app en `SX26` de la #356; Xanela da sus
keysyms desde `SX11`).

**Upstream**: no aplica tal cual. En un escritorio Linux siempre hay XKB, y para upstream el camino
sin XKB es código muerto. La otra salida era implementar XKEYBOARD en el servidor X, que es mucho
protocolo para una tabla de keysyms.

### `0005-pgs-nsiproxy-ipv4-routes-unreadable.patch` — nuestro, tarea #131

**Qué arregla**: `GetAdaptersAddresses` devolvía 50 (`ERROR_NOT_SUPPORTED`) siempre que se le pedían prefijos o puertas de
enlace. La JVM de Snake Core, al sembrar `SecureRandom`, enumera así los adaptadores de red, y moría con `java.lang.Error: IP
Helper Library GetAdaptersAddresses function failed with error == 50`.

**Por qué**: `ipv4_forward_enumerate_all`, en `dlls/nsiproxy.sys/ip.c`, lee la tabla de rutas de `/proc/net/route` y, si no
puede abrirlo, devuelve `STATUS_NOT_SUPPORTED`. **Android no deja a una app leer `/proc/net/route`** (SELinux: `Permission
denied`; `/proc/net/dev`, sí —la #155 midió en el dominio de la app que hoy tampoco, en ninguno de los dos móviles—). `ipv6_forward_enumerate_all`, en el mismo caso con `/proc/net/ipv6_route`, ya devolvía una
tabla vacía.

**El cambio**: si `/proc/net/route` no se abre, un `WARN` y se salta la lectura: se quedan las rutas de *loopback* que la
función ya ha rellenado con `getifaddrs` y se devuelve lo que hay. Un primer intento, escrito sobre el fuente de la 10.10,
aplicó con fuzz y devolvía cero rutas —en la 11.0 la función rellena antes las de *loopback*—: se rehízo contra el de la 11.0
y aplica sin fuzz.

**Cómo se midió** (2026-09-25, POCO X3, Snake Core por intent, con `WINEDEBUG=+iphlpapi`): antes, una llamada
`GetAdaptersAddresses (0, 0000001c, …)` y el error de Java; con el parche, cuatro llamadas, ningún error, y el juego sigue a
los 2 minutos. DOOM I, Civilization IV, Fallout HR, Another World, Worms Revolution y el lanzador de Quake II, igual.

**Upstream**: sin proponer. Para upstream, un Linux de escritorio siempre deja leer `/proc/net/route`; la otra salida sería
pedir las rutas por netlink (`RTM_GETROUTE`), que no se ha probado en Android.

### `0006-pgs-nsiproxy-interfaces-without-netlink.patch` — nuestro, tarea #155

**Qué arregla**: en el Pixel 9 (Android 16), toda consulta de interfaces de red se quedaba esperando para siempre. Worms
Revolution se paraba tras su primer frame, sin gastar CPU ni dar un error, y Meganoid, que es Java, al sembrar `SecureRandom`
(`NetworkInterface.getAll` → `GetAdaptersAddresses`).

**Por qué**: Android 16 no deja a una app hacer `bind` de un socket `NETLINK_ROUTE` (`avc: denied { bind } …
untrusted_app_27 … tclass=netlink_route_socket`), y en glibc `if_nameindex()` y `getifaddrs()` solo usan netlink.
`update_if_table`, en `dlls/nsiproxy.sys/ndis.c`, recorre lo que devuelve `if_nameindex()` sin mirar si es NULL, y lo hace con
`if_list_lock` cogido: el hilo de `winedevice.exe` caía (`c0000005` dentro de `nsiproxy.so`), el cerrojo se quedaba cogido y
cada petición siguiente a `\??\Nsi` quedaba `PENDING`. Y los cuatro `getifaddrs()` de `ip.c` fallaban: sin direcciones. En el
POCO X3 (Android 12) el `bind` se permite. Los `ioctl` sí se permiten en los dos (`SIOCGIFCONF`, `SIOCGIFNAME`,
`SIOCGIFINDEX`, `SIOCGIFFLAGS`, `SIOCGIFNETMASK`); `SIOCGIFHWADDR` y los ficheros de `/proc/net`, no. Medido con
`tools/runtime-diagnostics/net_probe.c` en el dominio de la app —`run-as` corre en otro y allí se niega todo en los dos—.

**El cambio**: solo cuando netlink no se deja. En `ndis.c`, si `if_nameindex()` devuelve NULL, las interfaces salen por
`SIOCGIFNAME` índice a índice —lo que hace `if_indextoname()` en glibc— hasta 64 índices seguidos sin interfaz, más las de
`SIOCGIFCONF` con su `SIOCGIFINDEX`. En `ip.c`, `nsi_getifaddrs()`: si `getifaddrs()` falla, arma la lista con `SIOCGIFCONF`,
`SIOCGIFFLAGS` y `SIOCGIFNETMASK` —nombre, dirección IPv4, flags y máscara, lo que ese fichero lee—, en un bloque marcado en
`ifa_data` para que `nsi_freeifaddrs()` lo libere con `free()`. Un `WARN` la primera vez de cada una. Las direcciones IPv6
se quedan fuera: no hay de dónde sacarlas.

**Cómo se midió** (2026-09-27): en el Pixel, con `WINEDEBUG=warn+nsi`, *«if_nameindex failed, errno 13; interfaces from
ioctls»* y *«getifaddrs failed, errno 13; only the IPv4 addresses from SIOCGIFCONF»*; Worms llega a su título y a su tutorial
(129,56 FPS de media en 17.999 frames; 146,06 con la marca sola) y Meganoid a su título (57,91 FPS), donde antes se paraba.
En el POCO no entra —ningún aviso—: Snake Core a 59,05 FPS, como en la #131, Worms, Meganoid, y DOOM I a 40,85 (39,53 con el
bundle anterior). Evidencia: [155-nsiproxy-sin-netlink.txt](../../../docs/evidencia/155-nsiproxy-sin-netlink.txt).

**Upstream**: sin proponer. El `NULL` sin comprobar de `update_if_table` sí es un fallo de Wine en cualquier sistema donde
`if_nameindex()` pueda fallar; la vía de los `ioctl` es para sistemas como Android.

### `0007-pgs-ddraw-execute-buffer-min-size.patch` — nuestro, tarea #114

**Qué arregla**: MDK (`MDKD3D.EXE`, Direct3D con *execute buffers*) se cerraba a los pocos segundos de cargar el primer
nivel: con código 1, 5 o 255 según la partida, y en las trazas, un `call` a través de la tabla de métodos de su ratón de
DirectInput, que valía `0x3E01FACC` —un `float`—.

**Por qué**: MDK decide el tamaño de su *execute buffer* con las capacidades del dispositivo (`0x47294E` de su ejecutable):
64 KB por defecto; `dwMaxBufferSize` si el driver lo da; y `dwMaxVertexCount` **como si fueran bytes** si lo da. Pero lo
llena siempre igual: sitio para 1.024 vértices (32 KB) y las instrucciones detrás. Wine anuncia `dwMaxVertexCount = 2048`
—lo de una AMD en Windows 9x— y reserva exactamente lo pedido (`calloc(1, dwBufferSize)`): un búfer de 2 KB en el que MDK
escribe hasta el byte 33.148 (en las 48 llamadas a `SetExecuteData` de una partida). Pisaba el montón que venía detrás, y ahí
estaba su dispositivo de ratón de DirectInput. El `SetRenderState Unhandled state 0x20801` que se tomó por la causa en `G13`
eran instrucciones leídas de memoria ajena; con `warn+heap`, que activa el relleno del montón, salían `0xfeeefe01`.

**El cambio**: el búfer que reserva Wine mide al menos 64 KB —el tamaño por defecto de MDK—, y `SetExecuteData` copia los
vértices hasta lo reservado, no hasta el tamaño pedido. Y en cada `Lock`, lo reservado de más se pone a cero: MDK escribe solo
el byte bajo del tipo de cada `D3DSTATE` —sus `enum` son de un byte, de Watcom— y cuenta con que su `memset` del búfer entero
haya limpiado el resto; su `memset` solo cubre el tamaño que pidió. Sin esa limpieza, con solo lo primero, el juego ya no se
cae, pero en el nivel Wine rechaza 86.700 estados en 130 s (`0x201`, `0x10801`, `0x20801`…: el byte bajo bueno y restos
encima). Esa zona no es de la aplicación, así que ninguna que se porte bien la ve. Lo que devuelven `Lock` y `GetDesc` sigue
siendo el tamaño pedido. Un búfer que da la aplicación (`D3DDEB_LPDATA`) no cambia. No se tocan las capacidades que anuncia Wine: el comentario de
`ddraw.c` explica que un `dwMaxVertexCount` mayor frena a otros juegos (Prince of Persia 3D).

**Cómo se midió** (2026-09-28, POCO X3, con la marca de prueba): antes, tres partidas seguidas se estrellaban en el mismo
sitio al empezar el nivel. Con la primera mitad del parche, MDK pasa al nivel —la caída desde la órbita y el interior, 116 y
130 s sin ninguna excepción— pero Wine rechaza 86.700 estados; con el parche entero, 0, y Kurt anda y gira con las flechas
(207 s, 3.836 imágenes, 30,06 FPS). En los 48 `SetExecuteData` de una partida, las instrucciones llegaban al byte 33.148; en
el nivel, hasta el 37.564: dentro de los 64 KB. DOOM I (39 FPS) y Fallout 2 en sus vídeos (20,38 FPS, frente a 20,31–20,69)
no cambian: no usan *execute buffers*. Evidencia: [114-mdk-execute-buffer.txt](../../../docs/evidencia/114-mdk-execute-buffer.txt).

**Upstream**: sin proponer.

### `0008-pgs-winebus-virtual-gamepad.patch` — nuestro, tarea #53

**Qué arregla**: Wine no veía ningún mando —se compila sin udev, el rootfs no lleva SDL y una app de Android no puede
abrir `/dev/input`—, así que un juego que lee el mando por DirectInput o por `winmm` (los de antes de XInput) no veía
nada; solo nuestro XInput tenía mando.

**El cambio**: un bus propio en `winebus.sys`, `bus_pgs.c` (lado Unix), con sus `pgs_init`/`pgs_wait`/`pgs_stop` en la
tabla de llamadas y su hilo en `main.c`, como los de SDL, udev e IOHID. Si hay `PGS_GAMEPAD_STATE` —la ruta del fichero
del mando que escribe la app, en forma de Windows—, crea un mando HID con el id de un mando de Xbox 360 (`045e:028e`,
`is_gamepad`) y la disposición del de SDL: sticks, gatillos, la cruceta como *hat* y como botones 10–13, y A B X Y LB RB
Back Start LS RS. Lee el fichero cada 4 ms y, si la secuencia ha cambiado y las dos copias coinciden, manda un informe.
Como `is_gamepad`, Wine le pone su capa de compatibilidad de XInput: la ruta lleva `IG_`, como un mando de Xbox en
Windows, y un juego que usa XInput y DirectInput a la vez no lo cuenta dos veces. Sin vibración.

**Cómo se midió** (2026-09-29, Pixel 9): *«Play GameSpace: virtual gamepad from …/files/tmp/gamepad.state»* en el log, y
en DirectInput, `\\?\hid#vid_045e&pid_028e&ig_00#…`. MDK, con «Enable Joystick» en sus opciones: el stick mueve el punto
de su pantalla de joystick a cada borde y a Kurt por el nivel; A enciende su casilla de «Botones». DOOM I, que lee XInput,
no lo lee por DirectInput. Evidencia: [53-directinput-mando.txt](../../../docs/evidencia/53-directinput-mando.txt).

**Upstream**: sin proponer: es para Android.

### `0009-pgs-dinput-gamepad-read-count.patch` — nuestro, tarea #53

**Qué arregla**: la app traduce el mando a teclas mientras no sepa que el juego lo lee, y con el `0008` un juego de
DirectInput recibiría cada acción dos veces. Con XInput lo sabe por la cuenta que escribe nuestra DLL; con DirectInput no
había cuenta.

**El cambio**: el joystick HID de `dinput` (`joystick_hid.c`) tiene ahora un `poll`, que antes era `NULL`: cuenta las
lecturas del juego —`GetDeviceState` y `GetDeviceData` pasan por él, y el de `winmm` también— y la apunta en el byte 32 del
fichero del mando, solo al llegar a 1, 2, 4, 8…, y devuelve lo mismo que antes (`DI_NOEFFECT`). **Lecturas, no
`Acquire`**: la primera versión contaba `Acquire`, y MDK adquiere el joystick al arrancar aunque lo tenga desactivado en
sus opciones; con la traducción apagada, el mando de pantalla no hacía nada en él. Con la traza de `dinput`: lo adquiere al
arrancar y lo lee por primera vez al entrar en su pantalla de joystick.

**Cómo se midió** (2026-09-29, Pixel 9): MDK tal como viene, 0 lecturas, y A, traducida a Enter, lleva del menú al nivel;
con el joystick activado, 256, 512, 1.024…, y la app: *«El juego lee el mando por DirectInput: sin teclas»*.

**Upstream**: sin proponer.

### `0010-pgs-ntdll-no-exec-file-pages.patch` — nuestro, tarea #72 (`T09`)

**Qué arregla**: con `targetSdk` 29 o más —el 36 que pide Google Play—, DOOM I moría a los 4 s con *«Unhandled page fault on
execute access to 0000007FFB8C87F0»*, y los juegos de 32 bits (Fallout 2, Unreal Gold) a los 3 s con *«free(): invalid
pointer»* dentro de Box64. Con `targetSdk` 28 no pasaba nada de eso.

**Por qué**: SELinux no deja a una app con `targetSdk` 29 o más volver ejecutable una página **privada de un fichero que ya
se ha modificado** (el permiso `execmod`); con 28 (dominio `untrusted_app_27`) sí. Medido con una sonda en el dominio de la app,
en los dos móviles: `mmap` de un fichero de `files/`, escribir un byte y `mprotect` a RX, *«Permission denied»* con 36 y bien
con 28; lo demás —memoria anónima RWX, `mmap(PROT_EXEC)` de un fichero, una página sin tocar a RX— bien con los dos. Wine
mapea las imágenes PE desde su fichero y **escribe en ellas**: las reubicaciones, las tablas de importación, y en un proceso
sin DEP (`force_exec_prot`, lo normal en uno de 32 bits) pide `PROT_EXEC` para toda página legible. Con DOOM I, su
`GameAssembly.dll` reubicada se quedó sin código ejecutable: *«failed to set 60000020 protection on … GameAssembly.dll section
il2cpp, noexec filesystem?»*. En los de 32 bits, lo que aborta es Box64, en su contabilidad de protecciones, justo tras el
`mprotect` RWX de la rama de `force_exec_prot` (desensamblado: `mprotect_range+0x309`); un x86_64 aparte que hace lo mismo
con una página suelta no lo reproduce, y con 36 y el runtime de antes del parche aborta igual.

**El cambio**, en `dlls/ntdll/unix/virtual.c`:

- `map_image_into_view` lee **toda imagen a memoria anónima**, como ya hace con las de un disco extraíble (`removable`). La
  mayoría de las DLL builtin ya se leían así —sus secciones no están alineadas a página en el fichero—, y una partida entera
  mide lo mismo: DOOM I en el Pixel 9, sus 10 procesos, Pss 1.183 MB y 1.135 MB anónimos con el cambio, frente a 1.230 y
  1.176 sin él.
- `mprotect_exec`: si pedir `PROT_EXEC` falla con `EACCES`, las páginas pasan a memoria anónima en la misma dirección
  —copiarlas, un `mmap` anónimo con `MAP_FIXED` encima y volver a copiarlas— y se reintenta (`mprotect_exec_anonymous`).
  Con el cambio de arriba, es para los mapeados de fichero que no son imágenes; si alguna partida de la batería lo
  necesitó, no se ha medido.

**Cómo se midió** (2026-09-29, Pixel 9 y POCO X3, con un APK de `targetSdk` 36 hecho solo para medir; evidencia en
[../../../docs/evidencia/72-t09-bateria-36.txt](../../../docs/evidencia/72-t09-bateria-36.txt)): DOOM I se juega en el Pixel
(101,73 FPS) y en el POCO (40,45), Fallout 2 (28,54 y 21,06), Civilization IV de 32 bits en el POCO (56,34), Snake Core
(58,29), Meganoid (56,42), The Ultimate Doom y el lanzador de Quake II. Con 28 y el mismo runtime, igual que
antes: DOOM I a 117,72 y 40,8 FPS, Fallout 2 a 31,7 y 21,22, Civilization IV a 55,58, Snake Core a 57,56 y Meganoid a 56,62.
Unreal Gold, a veces con su «General protection fault» tras 2 imágenes, con 28 y con 36: no es de este parche (era
Box64, con el código automodificable de su `Fire.dll`: #166). El segundo
cambio solo, la primera versión del parche, ya bastaba para DOOM I (126,8 FPS); para los de 32 bits hizo falta el primero.

**Upstream**: sin proponer. Es propio de Android: en un Linux normal `execmod` no se deniega.

### `0011-pgs-server-dir-from-tmpdir.patch` — nuestro, tarea #72 (`T12`)

**Qué arregla**: la variante de release no podía arrancar Wine. En `T10`, en el Pixel 9, la partida acababa a los 0 s con
*«wineserver: mkdir /data/data/com.google.android.gamespace.debug/files/tmp/.wine-10314: No such file or directory»*: el
directorio de sesión del `wineserver` llevaba compilado el paquete de debug. Y con cada nombre de paquete haría falta otro Wine.

**Por qué**: Wine pone ese directorio en `/tmp/.wine-<uid>`, escrito tal cual en dos sitios —`create_server_dir` de
`server/request.c`, en el servidor, y `init_server_dir` de `dlls/ntdll/unix/server.c`, en el cliente—, y Android no tiene
`/tmp`. Desde la #41 la receta lo cambiaba con un `sed` por la carpeta `files/tmp` del paquete de debug. Lo demás de Wine no
depende de dónde se instale: `init_paths` (`dlls/ntdll/unix/loader.c`) saca `bin_dir` y `data_dir` de la ruta de `ntdll.so`,
el servidor busca sus `nls` igual (`server/unicode.c`), y el prefijo compilado solo queda como último recurso para encontrar
el `wineserver`, detrás de esa ruta, de `WINESERVER` y del `PATH`.

**El cambio**: las dos partes usan `$TMPDIR/.wine-<uid>` si `TMPDIR` es una ruta absoluta, y `/tmp/.wine-<uid>` si no, como
upstream. La app pone `TMPDIR` en `files/tmp` a todo proceso de Wine —el lanzamiento, el aprovisionamiento y `wineserver
-k`—, así que en la variante de debug el directorio es el mismo de antes. Los procesos que crea Wine no lo necesitan: heredan
la conexión con el servidor por `WINESERVERSOCKET`. Con él, la receta compila con `--prefix=/opt/wine` y ningún binario de
Wine lleva ya una ruta de `/data/data/` (lo comprueba `build.sh`).

**Cómo se midió** (2026-09-29; evidencia en
[../../../docs/evidencia/72-t12-runtime-sin-paquete.txt](../../../docs/evidencia/72-t12-runtime-sin-paquete.txt)): con la app
de debug, el directorio sigue en `files/tmp/.wine-<uid>` y ninguna partida da un error de `mkdir` ni de sesión; las mismas
partidas que con el Wine de `T09` en los dos móviles. La release de `com.lostreo.app`, con el mismo bundle, crea su prefijo
en `/data/user/0/com.lostreo.app/files/wineprefix` y juega DOOM I en el Pixel.

**Upstream**: sin proponer. Upstream resuelve lo de Android con `#ifdef __ANDROID__` (el directorio, dentro del prefijo de
Wine), que aquí no sirve: este Wine se compila para Linux y corre bajo Box64.

### `0012-pgs-server-image-range-39-bit.patch` — nuestro, tarea #224

**Qué arregla**: un juego de 64 bits lanzado por el cliente de Windows de Steam (`steam.exe -applaunch`) caía a los 2–3 s, sin
llegar a escribir su `Player.log`: Guntouchables, cuatro veces de cuatro en el POCO F6. Lanzado directamente, se jugaba.

**Por qué**: Steam le inyecta su overlay creando en él un hilo que empieza en el `LoadLibraryW` de **su propio** `kernel32`,
que en Windows está en la misma dirección en todos los procesos. Aquí no: `0x7FFFEE0000` en el primer proceso de la sesión y
`0x2803F0000`, `0x27FD90000`… en los demás, y el hilo saltaba a memoria no ejecutable (`EXCEPTION_ACCESS_VIOLATION` en la base
del `kernel32` de `steam.exe` más `0xF658`, que es `LoadLibraryW`). Wine reparte esas direcciones desde el `wineserver`
(`init_memory` de `server/mapping.c`): cada DLL de 64 bits recibe un sitio de `0x600000000000`–`0x700000000000`, el mismo para
todos los procesos, y `virtual_map_image` de `ntdll` la pone ahí. En arm64 Android el espacio de direcciones es de 39 bits
(512 GB: el techo de cada proceso de Wine queda justo por debajo de `0x8000000000`, `0x7ffbe2b000` en el de DOOM I del F6, y
en el Pixel 9 igual), ese rango no existe, y
`map_image_view` caía a buscar sitio de arriba abajo en cada proceso por su cuenta. El de 32 bits (`0x60000000`–`0x7c000000`) sí
cabe, y por eso Spacewar, de 32 bits, se lanzaba bien así.

**El cambio**: al arrancar, el servidor prueba a reservar una página en lo alto del rango de upstream; si no puede, da las
direcciones de `0x2000000000`–`0x3000000000` (128–192 GB), que estaban libres en los diez procesos de Wine de una partida de
DOOM I en el Pixel: por encima de lo que reserva Wine (hasta 12,5 GB) y por debajo de las librerías de Unix que carga Box64 (desde
252 GB). Con un espacio de direcciones mayor, nada cambia.

**Cómo se midió** (2026-10-06, POCO F6; evidencia en
[../../../docs/evidencia/224-kernel32-misma-direccion.txt](../../../docs/evidencia/224-kernel32-misma-direccion.txt)): con
`WINEDEBUG=+loaddll` en la sesión de Steam, el `kernel32.dll` de 64 bits carga en `0x2FFFED0000` en los **30** procesos que lo
cargan, y el de 32 bits en `0x7BD80000` en los tres de 32 bits; Steam lanza Guntouchables con `-applaunch`, le carga su overlay y
el juego llega a su tutorial, sin ninguna excepción en `LoadLibraryW`. DOOM I, con el runtime nuevo, a 125 FPS. Lo que pasa después en
Guntouchables —se paró una vez al empezar el tutorial— es la [#230](../../../docs/tareas/230-guntouchables-lanzado-por-steam-se-paro-una-vez-de-ocho-al.md),
no esto.

**Upstream**: sin proponer. En un Linux de x86_64 el rango existe; haría falta en cualquier arquitectura con menos de 47 bits.

### `0013-pgs-ntdll-pad-small-valloc.patch` — nuestro, tarea #231

**Qué arregla**: Yakuza 4 Remastered, con Steam en segundo plano, se caía siempre en el mismo sitio a los ~110 s de lanzarse:
`Unhandled page fault on read access to 0000000081E71000 at address 0000000140EFAB10`, seis veces de seis lanzado por la app y
seis por Steam (`-applaunch`). Lanzado con un `.bat` de prueba, se jugaba: la colocación de la memoria era otra.

**Por qué**: el juego lee al menos 31 bytes desde el principio del texto de un logro que mide 20 con su cero, y el cliente de
Steam, que corre dentro del proceso del juego, deja esos textos en casillas de 32 bytes de una página de 4 KB que el juego pide
con `VirtualAlloc(NULL, 0x1000, MEM_COMMIT | MEM_RESERVE)`. Esa reserva ocupa un bloque de 64 KB con el resto inaccesible, como en
Windows; cuando el último texto cae en la última casilla, lo que lee de más está en la página siguiente, y se cae. Es un fallo del
juego, que en Windows no se ve por la colocación.

**El cambio**: con la variable `PGS_VALLOC_PAD`, una reserva-y-compromiso sin dirección y más pequeña que la granularidad (64 KB),
en `allocate_virtual_memory` de `dlls/ntdll/unix/virtual.c`, se lleva el bloque entero comprometido, a ceros: lo que se lee de más
son ceros. «1», en todos los procesos; si no, una lista de nombres de ejecutable separados por comas, sin distinguir mayúsculas, y
solo esos procesos —se decide una vez, con los parámetros del proceso ya puestos, y lo dice por la salida de errores: «wine: [pgs]
yakuza4.exe: small allocations get their whole 64k block (PGS_VALLOC_PAD)»—. Sin la variable, nada cambia. Las páginas que no se
tocan no ocupan memoria; la vista, y lo que dice `VirtualQuery`, es el bloque entero. Es más permisivo que Windows, y por eso va
por programa: la app exporta `PGS_VALLOC_PAD="yakuza4.exe"` en cada partida (`WineValloc.PROGRAMS`), y el perfil de lanzamiento
`wine-valloc-pad` lo pone a «1» para probarlo en otro juego.

**Cómo se midió** (2026-10-09, POCO F6; evidencia en
[../../../docs/evidencia/231-parche-valloc.txt](../../../docs/evidencia/231-parche-valloc.txt)): con el Steam de pruebas, Yakuza 4
con el parche, una partida de 8 min 21 s —con la entrada de Steam— en su introducción, a 39,8 FPS (sin él, 6 de 6 caídas a los ~110 s); con el Steam que instala la app y
su `appmanifest` sin el parche, la misma caída a los 115 s; con los dos, 5 min 22 s a 38,5 FPS; y con el perfil (todos los
procesos, también los de Steam), 4 min 33 s a 37,6 FPS, con Steam entrando como siempre.

**Upstream**: no. En Windows el resto del bloque también es inaccesible: es una ayuda a un juego con un fallo, no una diferencia
de Wine.

### `0014-pgs-windows-ui-text-scale-and-events.patch` — nuestro, tarea #237

**Qué arregla**: dos demos de Unity 6 de Steam, Coal Duty y Haunted Paws, salían con código 99 a los ~20 s de lanzarse, justo
después de crear su dispositivo de Direct3D 11, con y sin Steam. Lo último de Wine antes de caer: «fixme:ui:
uisettings2_get_TextScaleFactor … stub!».

**Por qué**: el plugin nativo de App UI de Unity (`AppUINativePlugin.dll`, en C++/WinRT) activa `UISettings` al arrancar, lee
`TextScaleFactor` y se suscribe a `TextScaleFactorChanged` y a `ColorValuesChanged`. C++/WinRT convierte un HRESULT de error en una
excepción, el plugin no la recoge y el juego acaba en `std::terminate` → `abort`. En Wine 11.0 `get_TextScaleFactor` y los dos de su
evento devuelven `E_NOTIMPL` (leído en el plugin con el `llvm-objdump` del NDK: la interfaz `IUISettings2`, su entrada 6, y el
`hresult_not_implemented` que lanza).

**El cambio**, en `dlls/windows.ui`: `get_TextScaleFactor` da lo que guarda Windows, en %, de 100 a 225, en
`HKCU\Software\Microsoft\Accessibility\TextScaleFactor`, y 1 sin ella; `add_`/`remove_TextScaleFactorChanged` y los de
`HighContrastChanged` de `AccessibilitySettings` aceptan la suscripción con un número ficticio y no lanzan nunca el evento, como hace
ya Wine con los de `IUISettings3`, 4 y 5.

**Cómo se midió** (2026-10-10, POCO F6; evidencia en
[../../../docs/evidencia/237-unity-app-ui.txt](../../../docs/evidencia/237-unity-app-ui.txt)): Coal Duty Demo pasa de salir con 99
a los 21 s a presentar sin parar (301 FPS en negro sin Steam, porque su Steamworks pide el cliente; con Steam en segundo plano, a
su pantalla de idioma), y Haunted Paws Demo, a su primera pantalla con Steam. DOOM I, igual que antes. Se compilaron solo las dos
`windows.ui.dll`, sobre la imagen de la #231.

**Upstream**: candidato. Que `get_TextScaleFactor` lea el registro es lo que hace Windows; los eventos que no se lanzan, el mismo
trato que ya tienen sus vecinos en Wine.

### `0015-pgs-ntdll-unix-pipe-stdio.patch` — nuestro, tarea #238

**Qué arregla**: GeoGuessr Steam Edition, una app de Electron, se paraba al arrancar, con y sin Steam, con «A JavaScript error
occurred in the main process — Error: open EBADF … at process.getStderr» (o `getStdout`), y no pasaba de ahí.

**Por qué**: la salida de un juego es una tubería de Unix: la de la app, por la que lee lo que escribe `launch.sh`. Wine se la da al
programa como su salida estándar, y el `wineserver` la guarda como un fichero cualquiera (`FD_TYPE_CHAR`), no como una de sus
tuberías con nombre. En Windows la salida de un proceso hijo es una tubería anónima, que es una tubería con nombre, y libuv —Node,
Electron— la trata así: `uv_pipe_open` llama a `SetNamedPipeHandleState(PIPE_READMODE_BYTE | PIPE_WAIT)`, que en Wine llega al
servidor como `set_named_pipe_info` y vuelve con `STATUS_OBJECT_TYPE_MISMATCH`; libuv lo traduce a `EBADF` y Node no crea el stream.
Y `FlushFileBuffers` sobre ella acababa en un `fsync()` de la tubería, que Linux rechaza con `EINVAL`: «Failed to sync
'<stdout>': Invalid parameter».

**El cambio**, en `dlls/ntdll/unix/file.c`: si `FilePipeInformation` falla y lo que hay detrás del handle es una tubería o un socket
de Unix, se acepta el modo de bytes con espera —que es lo que ya es— y se rechaza el de mensajes, como Windows con una tubería de
bytes; y el `fsync()` de una tubería o un socket, que no tiene nada que vaciar, sale bien. Las tuberías con nombre de Wine y todo
lo demás, igual: solo se mira el tipo cuando el servidor ya ha dicho que no, o cuando `fsync()` ya ha fallado.

**Cómo se midió** (2026-10-10, POCO F6; evidencia en
[../../../docs/evidencia/238-electron-tuberias.txt](../../../docs/evidencia/238-electron-tuberias.txt)): sin el parche, con la salida
por la tubería de la app, 4 `EBADF` y el «Failed to sync»; con la salida a un fichero, ninguno —y el juego sale porque pide Steam—.
Con el parche y la salida por una tubería, ninguno: sin Steam, sus propios mensajes llegan por ella hasta «Steam not initialized»;
con Steam en segundo plano y la tubería de la app tal cual, su pantalla de bienvenida a 59,5 FPS. DOOM I, igual que antes (131 FPS).
Se recompiló solo `ntdll.so`, sobre la imagen de la #237.

**Upstream**: candidato, con matices: upstream podría preferir que el servidor creara una tubería suya para un descriptor de Unix
que lo es. Esto es lo mínimo, en el cliente, y no cambia nada que hoy funcione.

### `0016-pgs-cfgmgr32-deviceinstance-notification.patch` — nuestro, tareas #242 y #222

**Qué arregla**: el cliente de Windows de Steam se caía cada vez que se cerraba (un volcado `crash_steam.exe` por cierre: 75 en el
POCO F6), y KARDS, cuyo `steam_api64` carga ese `steamclient64.dll`, se caía al arrancar. Los dos, escribiendo en
`0x746e65696c434b` —el texto «KClient»— desde `sechost.dll+0x6203`.

**Por qué**: `steamclient64` pide con `CM_Register_Notification` dos avisos de dispositivos: uno de interfaces y uno de instancias
de dispositivo, de todas. Ese tipo, `CM_NOTIFY_FILTER_TYPE_DEVICEINSTANCE`, en Wine 11.0 —y en el master de upstream de hoy— es un
`FIXME` que devuelve `CR_CALL_NOT_IMPLEMENTED` sin escribir el handle. Steam no mira el resultado y, al cerrar, da de baja los dos:
el segundo, con lo que hubiera en su variable. `CM_Unregister_Notification` lee de ahí un aviso de sechost, e
`I_ScUnregisterDeviceNotification` lo saca de su lista con `list_remove` sobre dos punteros que son texto. En Linux, Proton no carga
este `steamclient64` de Windows, sino su puente al Steam nativo, y por eso no se ve allí.

**El cambio**, en `dlls/cfgmgr32/main.c`: un filtro de instancias de dispositivo se acepta con un contexto propio y sin registro en
sechost, así que se puede dar de baja, y no se manda ningún aviso —sechost no tiene eventos de instancias que mandar; un `FIXME` lo
dice—. `CM_Unregister_Notification` no llama a sechost para él. Los demás filtros, igual.

**Cómo se midió** (2026-10-10, POCO F6; evidencia en
[../../../docs/evidencia/242-cfgmgr32-deviceinstance.txt](../../../docs/evidencia/242-cfgmgr32-deviceinstance.txt)): la traza de
`setupapi` y `service` da la secuencia de altas y bajas, y `addr2line` sobre el árbol compilado, las dos líneas. Con el parche,
KARDS llega a su selector de idioma con y sin Steam (56,9 y 57,3 FPS), y en tres cierres de Steam —KARDS dos veces y Guntouchables—
no hay ningún `crash_steam.exe`. DOOM I, igual que antes. Se recompiló solo `cfgmgr32.dll`, sobre la imagen de la #238.

**Upstream**: candidato. Aceptar el registro sin avisar es lo mismo que hace Wine con otros eventos que no tiene; avisar de las
instancias pediría eventos nuevos en `plugplay`.

### `0017-pgs-nsiproxy-ipv4-routes-from-app.patch` — nuestro, tarea #241

**Qué arregla**: Wine decía a los juegos que no había internet con la red funcionando. My Singing Monsters se quedaba en «This game
requires an active internet connection. Retry?».

**Por qué**: Android no deja a una app leer `/proc/net/route`, y desde el `0005-pgs` la tabla de rutas IPv4 de `nsiproxy` solo tiene
las de *loopback*. Sin ruta por defecto, ningún adaptador tiene puerta de enlace —en `GetAdaptersAddresses` sale de esa tabla—, y
`InternetGetConnectedState` devuelve `FALSE` con `INTERNET_CONNECTION_OFFLINE`, el Network List Manager da solo
`NLM_CONNECTIVITY_IPV4_LOCALNETWORK` y `GetBestRoute` falla con `ERROR_HOST_UNREACHABLE`. El DNS, TCP, HTTP y HTTPS, en cambio,
funcionan: un juego que pregunta antes de conectar se para sin haberlo intentado. My Singing Monsters importa de `iphlpapi` solo
`GetIpForwardTable`.

**El cambio**, en `dlls/nsiproxy.sys/ip.c` (`ipv4_forward_enumerate_all`): si no puede abrir `/proc/net/route`, abre el fichero de
la variable `PGS_NET_ROUTE` y lo lee con el mismo código. Lo escribe la app antes de cada partida con las rutas IPv4 que le da
Android de la red activa (`LinkProperties`), en el mismo formato que el kernel (`NetRoutes.kt`), y `launch.sh` exporta la variable.
Sin ella o sin el fichero, solo las de *loopback*, como antes.

**Cómo se midió** (2026-10-11; evidencia en
[../../../docs/evidencia/241-rutas-de-red.txt](../../../docs/evidencia/241-rutas-de-red.txt)): con una sonda propia en 64 y 32 bits
(`tools/runtime-diagnostics/tls/`), antes en el POCO X6 Pro: `wlan0` sin puerta de enlace, 2 rutas y ninguna por defecto,
`InternetGetConnectedState` no. Después, en el Pixel 9: 1 puerta de enlace, 4 rutas y 1 por defecto, `GetBestRoute` por `wlan0`, el
Network List Manager con internet e `InternetGetConnectedState` sí. My Singing Monsters llega a sus servidores con Steam, y con
`PGS_NET_ROUTE` a un fichero que no existe vuelve el aviso. Se recompiló solo `nsiproxy.so`, sobre la imagen de la #242.

**Upstream**: no tal cual: en Linux `/proc/net/route` se lee. Lo de Android sería sacar las rutas por otra vía que se permita, y
las apps no tienen ninguna; por eso las da la app.

### `0018-pgs-server-hung-queue-since-signaled.patch` — nuestro, tarea #360

**Qué arregla**: con el ratón de DirectInput en exclusivo, Wine perdía pulsaciones que llegaban bien por X: en Fallout 2, un clic que
no saltaba un vídeo. Un toque en otro sitio tras más de 5 s sin entrada podía perderse en cualquier juego que lea el ratón así.

**Por qué**: `send_hook_ll_message` (`server/queue.c`) no llama al gancho de bajo nivel si la cola de su hilo está «colgada»
(`is_queue_hung`): con algo pendiente y sin que su hilo la toque en 5 s. El hilo del gancho de DirectInput (`wine_dinput_worker`)
espera en `MsgWaitForMultipleObjectsEx` sin hacer nada y no la toca. Una pulsación que trae un movimiento (`MOUSEEVENTF_MOVE |
LEFTDOWN`) hace dos mensajes para el gancho: el primero, `WM_MOUSEMOVE`, marca la cola, y el segundo, `WM_LBUTTONDOWN`, en la misma
petición, la encuentra marcada y sin tocar desde hace más de 5 s, y va directo a la ventana. DirectInput, con el ratón en
exclusivo, solo ve lo del gancho: la pulsación no existe para el juego.

**El cambio**: la cola apunta cuándo pasó a tener algo pendiente (`signal_time`, en `set_queue_bits`, al pasar de nada pendiente a
algo), y está colgada si tiene algo pendiente y ni su hilo la ha tocado ni le ha llegado nada en los últimos 5 s: los 5 s cuentan
desde lo último de las dos cosas. Un hilo que esperaba entrada sin hacer nada ya no está colgado por el mensaje que lo acaba de
despertar; uno colgado de verdad, con algo pendiente que no atiende, lo está a los 5 s, como antes. Lo mismo vale para
`IsHungAppWindow` y `SendMessageTimeout` con `SMTO_ABORTIFHUNG`, que usan la misma función (sin medir aparte).

**Cómo se midió** (2026-11-19, POCO X6 Pro, Fallout 2 con la traza de Wine del cursor y de DirectInput a un fichero; evidencia en
[../../../docs/evidencia/437-360-informe-y-fallout2.md](../../../docs/evidencia/437-360-informe-y-fallout2.md), sección 5): sin el
parche, 15 de 28 pulsaciones llegaron al gancho en las cuatro partidas en que la pulsación trae un movimiento, y de las que
llegaban tras más de 5 s sin entrada, 3 de 14; con el `wineserver` parcheado copiado a mano, 28 de 28, y 16 de 16. Con el bundle,
en la decimocuarta ronda: [../../../docs/evidencia/360-bundle-y-tanda-r14.md](../../../docs/evidencia/360-bundle-y-tanda-r14.md).
Se recompiló solo `server/` sobre la imagen de la #241 (`pgs-wine-241-img`): sin el parche, el `wineserver` sale idéntico al del
bundle (`a2c2beb4…`), y con él, `56ad6a4b…`, del mismo tamaño; la imagen con el `0018` compilado, `pgs-wine-360-img`.

**Upstream**: igual en `master` (leído el 2026-11-19 en la réplica de GitHub). Está en el bundle `1d28472a…` desde la decimocuarta
ronda, y ha pasado las tandas de los cuatro móviles (la condición que puso el usuario para mandarlo), pero **no se manda como
código**: Wine no acepta código escrito con un LLM (`Developer-FAQ.md` de su wiki, y `Clean-Room-Guidelines.md`). Y el usuario decidió el 2026-11-20 no abrir tampoco un informe de fallo en bugs.winehq.org («si da lío quizá es mejor evitar»): no es obligatorio —la LGPL pide dar nuestro fuente con sus cambios, no mandarlos a Wine—.

### `0019-pgs-winegstreamer-video-processor-uncompressed.patch` — nuestro, tareas #510 y #581

**Qué arregla**: un vídeo de Media Foundation que la fuente da en I420 no se veía por el EVR: la topología no se resolvía
(`MF_E_TOPO_CODEC_NOT_FOUND`). Siege of Avalon: Anthology (GOG) no ponía su vídeo de entrada (WMV3, 1920×1080) y, antes de su menú,
sacaba un diálogo de su camino de error («Access violation at address 00BC3AB3»).

**Por qué**: la fuente de Wine abre el ASF con `decodebin` y da el vídeo decodificado, en I420, que el mezclador del EVR no toma (el
DXVA2 de Wine solo acepta ARGB, XRGB, YUY2 y NV12, `dlls/dxva2/main.c`). La topología pone entonces el procesador de vídeo de
`winegstreamer` entre los dos y prueba sus 13 tipos de salida contra el EVR, que **los rechaza todos antes de mirar el formato**: en
`mfplat`, un tipo sin `MF_MT_ALL_SAMPLES_INDEPENDENT` es comprimido (`IsCompressedFormat`), y `GetOutputAvailableType` del procesador
solo pone el tipo, el subtipo y el tamaño. El conversor de color (`color_convert.c`) y los decodificadores de `winegstreamer` sí lo
ponen. Sin nada más que probar, la topología busca un decodificador para I420, y no hay ninguno.

**El cambio**: los tipos de salida de `GetOutputAvailableType` del procesador de vídeo, con `MF_MT_ALL_SAMPLES_INDEPENDENT` a 1, como
los del conversor de color: vídeo sin comprimir.

**Cómo se midió**: en la tablet Huawei, en la cuadragésima primera ronda, cambiando a mano la `winegstreamer.dll` (compilada sobre
`pgs-wine-360-img`) en el runtime y en el prefijo: el vídeo de Siege of Avalon se ve entero, a 23–24 FPS, el EVR llega al final del
fichero y, con el juego como Windows 7 (#510), no sale el diálogo
([../../../docs/evidencia/r41-tablet.md](../../../docs/evidencia/r41-tablet.md), 2.2 y 2.4). Con el bundle, en la cuadragésima
segunda ronda: [../../../docs/evidencia/r42-bundle.md](../../../docs/evidencia/r42-bundle.md).

**Upstream**: en `master` (leído el 2026-12-02 en la réplica de GitHub) el procesador de vídeo ya no está en `winegstreamer`: pasó a
`dlls/msvproc/` en junio de 2026, reescrito sobre libswscale, y su `GetOutputAvailableType` solo pone el tipo y el subtipo, sin
`MF_MT_ALL_SAMPLES_INDEPENDENT`. Si el mezclador de `master` los sigue rechazando, sin comprobar. **No se manda como código** (arriba).

### `0020-pgs-server-thread-affinity-for-a-moment.patch` — nuestro, tarea #639

**Qué arregla**: en el POCO F6, Call of Juarez: Gunslinger iba a 6 FPS y tardaba casi seis minutos en cargar, y Tomb Raider: Anniversary iba
a 36 FPS. Con el parche, 27 FPS y un minuto, y 58 FPS.

**Por qué**: un juego que ata un hilo a un núcleo (`SetThreadAffinityMask`) elige como en un PC, donde son todos iguales, y el que elige
para su hilo principal es casi siempre el 0, que en un móvil es de los lentos. Y en el F6 (HyperOS 3, Linux 6.1) es peor: desde el uid de la
app, `sched_setaffinity` contesta que sí y no cambia al hilo, pero los hilos que ese hilo crea después nacen atados a ese núcleo, y pedir
otra vez todos no los suelta. Así se quedaban en el núcleo 0 los de DXVK, los del sonido y los de trabajo del juego.

**El cambio**, solo en `server/thread.c` y `thread.h`:

- Los núcleos que un juego pide para **un hilo** se recuerdan, y es lo que lee si pregunta después, pero se aplican **un cuarto de segundo**.
  Un cuarto y no nada: hay juegos que se atan un instante a cada núcleo para contarlos, con `CPUID` o `GetCurrentProcessorNumber`, y sin
  aplicarlos contarían mal (lo vio el test `ntdll:info` de Wine, con 15 fallos en una primera versión que no los aplicaba nunca).
- Un hilo que lo pide sin parar (Rebel Galaxy, unas 670 veces por segundo, alrededor de su reloj) se deja en paz tras las primeras 64.
- Los núcleos que un juego pide para **todo el proceso** se aplican como antes: es como un juego antiguo pide uno solo porque con varios se
  rompe.
- Si el sistema dice que sí y no los aplica, se piden otra vez los que el hilo tiene de verdad, para que los que cree nazcan sueltos.

**Cómo se midió**: [../../../docs/evidencia/r61-wine-fase0.md](../../../docs/evidencia/r61-wine-fase0.md), sección 11, con las partidas
alternadas y los 34 juegos en que se miró quién pide núcleos. Se recompiló solo `server/` sobre `pgs-wine-r42-img`: sin el parche sale el
`wineserver` del bundle (`56ad6a4b…`), y con él, `7b909ba3…`. Los tests de Wine `kernel32:thread`, `kernel32:process`, `ntdll:info` y
`ntdll:thread` fallan en lo mismo con los dos: nada, salvo 48 comprobaciones de `kernel32:process` que ya fallaban.

**Upstream**: es de móviles, donde los núcleos no son iguales; en un PC no hace falta. **No se manda como código** (arriba).

### `0021-pgs-combase-class-library-cache.patch` — nuestro, tarea #639

**Qué arregla**: DOOM I pregunta unas 300 veces por segundo, mientras dura la partida, por la misma clase de WinRT
(`Windows.System.DispatcherQueue`), y cada vez le costaba al `wineserver` cinco peticiones: el 18 % de todas las del juego. Y cada una
dejaba un manejador abierto para siempre: en un minuto, de 95.080 a 155.804.

**Por qué**: `get_library_for_classid` (`dlls/combase/roapi.c`) abre en el registro la clave de la clase, lee dos veces qué DLL la tiene y,
si todo va bien, sale sin cerrarla. Solo la cerraba en caso de error.

**El cambio**: la clave se cierra siempre, y la DLL de cada clase encontrada en el registro se recuerda mientras vive el proceso. Lo que no
se encuentra se vuelve a mirar, como antes, y lo que un juego trae en su manifiesto va por delante, como antes.

**Cómo se midió**: en el PC, con [clase_winrt.c](../../../docs/evidencia/r61-wine-fase0/clase_winrt.c), 5.000 peticiones seguidas: de 307 µs
y 5.000 manejadores abiertos a 1,2 µs y ninguno; los tests de Wine `combase:roapi` y `combase:string`, iguales con los dos. En el móvil,
[../../../docs/evidencia/r61-wine-fase0.md](../../../docs/evidencia/r61-wine-fase0.md), sección 12.

**Upstream**: no he encontrado que esté arreglado, y tampoco he podido descartarlo. **No se manda como código** (arriba).

## Los que hubo

| Parche | Qué arreglaba | Por qué se quitó |
| :--- | :--- | :--- |
| `0001-b64c94d9-wow64win-RegisterWindowMessage.patch` | En la 10.10, ningún programa de 32 bits podía crear una ventana (tarea #61) | Es de upstream desde la 10.11; se quitó al subir a la 11.0 (tarea #74). Está en el historial de git |
