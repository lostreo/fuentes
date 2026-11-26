# How to replace the LGPL parts of Lostreo

> En español: [sustituir-lgpl.md](sustituir-lgpl.md).

Lostreo includes libraries under the GNU Lesser General Public License (LGPL). The license gives you the right to replace them
with your own version and keep using the app with it (section 6 of the LGPL-2.1). This document explains how to do that with
the app you received. You don't need the app's source code: only the source of the library you want to change, which we
publish with each version (the link is on the app's licenses screen and in the `NOTICE` file).

Your version can't be installed over ours, because it will be signed with your key. You have to uninstall the app first, and
its data goes with it: installed games, connected accounts and saved games that aren't in each store's cloud.

## 1. What is LGPL and where it is

An APK is a ZIP file. The LGPL parts are in these places:

| Where, inside the APK | What it is | How to replace it |
| :--- | :--- | :--- |
| `assets/runtime/runtime_bundle.tar` | Wine, glibc, GStreamer with gst-libav and FFmpeg, GLib, GnuTLS and Nettle, the ALSA `android_aserver` plugin, mpg123 and the rest of the runtime's Linux libraries (the full list is in `NOTICE`, sections 1 and 1c) | Section 4 |
| `assets/runtime/vkd3d.tar` | vkd3d-proton | Section 4 |
| `assets/runtime/winemono.tar` | Wine Mono (its runtime is used under the MIT X11 license, by choice; some of its parts are LGPL) | Section 4 |
| `lib/arm64-v8a/libldlinux.so` | The glibc dynamic loader (`ld-linux-aarch64.so.1`), the same one that is inside `runtime_bundle.tar` | Section 4, step 4 |
| `classes*.dex` | JavaSteam, in the Java package `in.dragonbra.javasteam` (not in the version without Steam) | Section 5 |

`assets/runtime/dosbox.tar` is DOSBox Staging, which is GPL, not LGPL. If you want to change it, it works the same as in
section 4.

## 2. What you need

- The Android SDK build tools (`build-tools`, 35 or later): `zipalign`, `apksigner` and `d8`. And `adb`, from
  `platform-tools`.
- `zip` and `unzip`.
- A signing key of your own: `keytool -genkeypair -keystore mine.jks -keyalg RSA -keysize 4096 -validity 10000 -alias mine`.
- For JavaSteam, also: Java 17 and [smali and baksmali](https://github.com/google/smali).
- The changed library, built with the recipes in our source package for that version (each part comes with its own).

The examples are for a Linux or macOS shell.

## 3. Getting the APKs

If you installed Lostreo from Google Play, the app isn't a single APK but several: a base one and others with what your phone
needs. Pull them all, with the phone connected over USB and USB debugging on:

```sh
adb shell pm path com.lostreo.app
# package:/data/app/…/base.apk
# package:/data/app/…/split_config.arm64_v8a.apk
# …
adb pull /data/app/…/base.apk
adb pull /data/app/…/split_config.arm64_v8a.apk
```

`assets/` and `classes*.dex` are in `base.apk`, and `lib/` is in the architecture APK, the one ending in `arm64_v8a.apk`. If
you received a single APK, everything is in it. You have to sign **every** APK with your key, also the ones you don't change (section 6).

The steps below change files inside a copy of the APK with `zip`, which leaves the others as they were: some must stay
uncompressed, and building the ZIP again from scratch would break the install.

```sh
cp base.apk base-changed.apk
zip -d base-changed.apk 'META-INF/*.SF' 'META-INF/*.RSA' 'META-INF/MANIFEST.MF'
mkdir work
```

(`zip -d` may say it can't find some of those files: that's fine.)

## 4. Replacing a runtime package

Each package in `assets/runtime/` is a `tar` file that the app unpacks into its private folder the first time it opens. Next to
each one there's an `.id` file. The app keeps the one that came with the package it unpacked, and if the APK's is different, it
unpacks it again.

1. Build the package with its recipe. For example, the runtime one comes out of `runtime-build/bundle/` as
   `runtime_bundle.tar.gz`.
2. Prepare the package with the path it has inside the APK. It goes uncompressed, with the `.tar` extension:

   ```sh
   mkdir -p work/assets/runtime
   gunzip -c runtime_bundle.tar.gz > work/assets/runtime/runtime_bundle.tar
   sha256sum runtime_bundle.tar.gz | cut -d' ' -f1 > work/assets/runtime/runtime_bundle.id
   ```

   The `.id` can be any text different from the old one; we use the sha256 of the `.tar.gz`. The other packages are named like
   their `.id`: `vkd3d.tar` and `vkd3d.id`, `winemono.tar` and `winemono.id`, `dosbox.tar` and `dosbox.id`.
3. Put it into your copy of the APK:

   ```sh
   (cd work && zip -0 ../base-changed.apk assets/runtime/runtime_bundle.tar assets/runtime/runtime_bundle.id)
   ```

4. If you changed glibc, also replace its loader, which lives outside the package because Android only lets an app run what is
   in `lib/`. Both must come from the same glibc. In the Google Play version it is in the architecture APK; if you
   received a single APK, it's in it:

   ```sh
   mkdir -p work/lib/arm64-v8a
   tar -xf work/assets/runtime/runtime_bundle.tar -O rootfs/usr/lib/ld-linux-aarch64.so.1 > work/lib/arm64-v8a/libldlinux.so
   cp split_config.arm64_v8a.apk split-changed.apk
   zip -d split-changed.apk 'META-INF/*.SF' 'META-INF/*.RSA' 'META-INF/MANIFEST.MF'
   (cd work && zip ../split-changed.apk lib/arm64-v8a/libldlinux.so)
   ```

   `lib/arm64-v8a/libbox64.so` also comes from the package, but it's Box64, under the MIT license, and it has the path of the
   app's folder inside: don't change it unless you change Box64.
5. Align, sign and install (section 6).

## 5. Replacing JavaSteam

JavaSteam is compiled into the app's `classes*.dex`, with its class names and unoptimized: Lostreo's build leaves it as it is
(`-keep class in.dragonbra.javasteam.** { *; }`), and the app's code calls it by those names. Your version has to keep the
public classes and methods the app uses; the easiest is to start from the source of the version we publish (1.8.0).

1. Build your JavaSteam (`./gradlew jar` in its source) and convert it to `.dex`:

   ```sh
   d8 --release --min-api 28 --output js-dex javasteam.jar
   ```

2. JavaSteam is spread over several `classes*.dex` of `base.apk`, alongside other classes. Remove it from each of them:

   ```sh
   for d in $(unzip -Z1 base.apk 'classes*.dex'); do
     unzip -o -q base.apk "$d" -d dex
     if baksmali list classes "dex/$d" | grep -q '^Lin/dragonbra/javasteam/'; then
       rm -rf smali && baksmali d "dex/$d" -o smali && rm -r smali/in/dragonbra/javasteam
       smali a smali -o "work/$d" && (cd work && zip ../base-changed.apk "$d")
     fi
   done
   ```

3. And put yours in a new `classesN.dex`, numbered after the last `classes*.dex` in the APK (if the last one is
   `classes21.dex`, `classes22.dex`):

   ```sh
   cp js-dex/classes.dex work/classes22.dex && (cd work && zip ../base-changed.apk classes22.dex)
   ```

   A `.dex` can't go over 65,536 methods. If `d8` gives you more than one `.dex`, add them all, numbered in sequence.
4. Align, sign and install (section 6).

## 6. Align, sign and install

Every APK, with your key, also the ones you didn't change:

```sh
for f in base-changed.apk split-changed.apk; do
  zipalign -P 16 -f 4 "$f" "aligned-$f"
  apksigner sign --ks mine.jks --out "signed-$f" "aligned-$f"
  apksigner verify "signed-$f"
done
```

(`split_config.*.apk` files you didn't change: copy them, remove `META-INF/*.SF`, `*.RSA` and `MANIFEST.MF` as in section 3
and sign them the same way.) `-P 16` aligns the libraries in `lib/` to 16 KB, like ours.

Uninstall Lostreo and install yours together:

```sh
adb uninstall com.lostreo.app
adb install-multiple signed-base-changed.apk signed-split-changed.apk …
```

With a single APK, `adb install` is enough. The first time it opens, the app will unpack the runtime packages.

What won't work with your version, which the LGPL doesn't require:

- **Android Verified**: the server only accepts the app signed by us.
- **Updating from Google Play**: Play only updates the app with its own signature.

If something here doesn't work for you, or you'd rather have the app's compiled code in a form that's easier to put back
together (a `.jar` with its classes), ask us in the source repository.
