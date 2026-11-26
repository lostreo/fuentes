# Lostreo — el código fuente de sus componentes GPL y LGPL

[Lostreo](https://lostreo.com) es una app de Android que ejecuta juegos de PC. Para hacerlo lleva software libre con las
licencias GPL y LGPL de GNU: Wine, vkd3d-proton, DOSBox Staging (con los programas de FreeDOS que trae), JavaSteam y un espacio
de usuario de Linux (la glibc, GStreamer con gst-libav y FFmpeg, GnuTLS y otros paquetes de Ubuntu). Esas licencias piden que
quien los distribuye ofrezca también su código fuente completo. Este repositorio es donde lo hacemos.

El código de la app no está aquí: solo lo que piden esas licencias y cómo lo compilamos. In English: [README.md](README.md).

## Qué hay y dónde

- **[Releases](https://github.com/lostreo/fuentes/releases)**: una por versión de la app, con su nombre (por ejemplo
  `v0.1.0-beta.1`). Cada una lleva un solo archivo, `lostreo-fuentes-<versión>-<versionCode>.tar`, con:
  - el fuente de upstream de cada componente, tal como se compiló, con su SHA-256 (guardamos una copia porque upstream puede
    borrar los ficheros viejos);
  - nuestros parches y recetas de compilación de esa versión;
  - el paquete de fuentes del espacio de usuario de Linux (el «rootfs»), con qué fichero sale de qué fuente;
  - cómo sustituir un componente LGPL en la app;
  - un `LEEME.md` (y `README.md`) con cada fichero, su versión, su suma y de dónde sale, y `SHA256SUMS`.
- **`recetas/`**: nuestras recetas de compilación y parches de Wine, vkd3d-proton y DOSBox Staging, como en la última release.
  Cada receta es una compilación en Docker; su README dice cómo lanzarla.
- **`licencias/`**: cómo sustituir un componente LGPL en la app, en inglés (`replacing-lgpl.md`) y en español
  (`sustituir-lgpl.md`). La app enseña el mismo texto en Licencias.

## Avisar de un fallo de la app

Durante la beta, aquí es también donde quien la prueba avisa de lo que falla. [Abre una
incidencia](https://github.com/lostreo/fuentes/issues/new/choose) con uno de sus dos formularios: piden tu móvil, el juego y el
código del informe que enviaste desde la app, si enviaste uno, así que no hace falta pegar ningún log. Las incidencias son
públicas: no pongas cuentas, correos ni logs.

## Licencias

- **Nuestros parches** a un programa van con la licencia de ese programa: Wine y vkd3d-proton, LGPL-2.1 o posterior; DOSBox
  Staging, GPL-2.0 o posterior.
- **Nuestros guiones de compilación y la documentación** de este repositorio, con la [licencia MIT](LICENSE).
- **Cada componente de upstream** conserva la suya, que va con su fuente en la release.

## Pedir el fuente

Está todo en las releases. Si falta algo o un enlace deja de funcionar, abre una
[incidencia](https://github.com/lostreo/fuentes/issues/new/choose) (el formulario «Otra cosa») y te lo damos. Esta oferta vale
durante tres años desde la última vez que distribuyamos cada versión de la app.
