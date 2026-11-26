# Lostreo — source code of its GPL and LGPL components

[Lostreo](https://lostreo.com) is an Android app that runs PC games. To do it, it ships free software under the GNU GPL and
LGPL: Wine, vkd3d-proton, DOSBox Staging (with the FreeDOS programs it includes), JavaSteam and a Linux user space (glibc,
GStreamer with gst-libav and FFmpeg, GnuTLS and other Ubuntu packages). Those licenses ask that whoever distributes them also
offers their complete corresponding source code. This repository is where we do it.

The app's own code is not here: only what those licenses ask for, and how we built it. En español: [LEEME.md](LEEME.md).

## What is where

- **[Releases](https://github.com/lostreo/fuentes/releases)**: one per version of the app, named after it (for example
  `v0.1.0-beta.1`). Each one carries a single archive, `lostreo-fuentes-<version>-<versionCode>.tar`, with:
  - the upstream source of every component, exactly as built, with its SHA-256 (we keep a copy because upstream can delete
    old files);
  - our patches and build recipes for that version;
  - the source package of the Linux user space (the "rootfs"), with how each file maps to its source;
  - how to replace an LGPL component in the app;
  - a `README.md` (and `LEEME.md`) that lists every file, its version, its checksum and where it comes from, and `SHA256SUMS`.
- **`recetas/`**: our build recipes and patches for Wine, vkd3d-proton and DOSBox Staging, as in the latest release. Each recipe
  is a Docker build; its README says how to run it.
- **`licencias/`**: how to replace an LGPL component in the app, in English (`replacing-lgpl.md`) and Spanish
  (`sustituir-lgpl.md`). The app shows the same text under Licenses.

## Reporting a problem with the app

During the beta, this is also where testers report what fails. [Open an issue](https://github.com/lostreo/fuentes/issues/new/choose)
with one of its two forms: they ask for your phone, the game and the code of the report you sent from the app, if you sent one,
so you don't need to paste any log. Issues are public: don't post account names, emails or logs.

## Licenses

- **Our patches** to a program are under that program's license: Wine and vkd3d-proton, LGPL-2.1-or-later; DOSBox Staging,
  GPL-2.0-or-later.
- **Our build scripts and documentation** in this repository are under the [MIT license](LICENSE).
- **Each upstream component** keeps its own license, which comes with its source in the release.

## Asking for the source

Everything is in the releases. If something is missing or a link stops working, open an
[issue](https://github.com/lostreo/fuentes/issues/new/choose) (the form "Something else") and we will provide it. This offer is
valid for three years after we last distribute each version of the app.
