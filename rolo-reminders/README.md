# Rolo Reminders

Reminders, timers and alarms for Linux and Android. Your phone can set them on your PC too.

<p align="center">
  <img src="flatpak/screenshots/reminders.png" width="640" alt="Rolo Reminders on Linux, showing a list of upcoming reminders">
</p>

- **Reminders in your own words.** Type "call mom tomorrow at 5pm", "stretch in 20 min" or
  "every weekday at 7 standup". The app works out the time and the repeat. On Android you can
  tap the microphone and say it.
- **Timers.** As many as you like, with pause, +1 minute and one-tap presets.
- **Alarms.** Once or on chosen weekdays, with snooze.
- **A quick timer on Linux.** Press <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>T</kbd> anywhere. A small
  box asks how many minutes. Type `15`, press <kbd>Enter</kbd>, and it's running.
- **Your phone sets things on your PC.** Pair them once, then start timers, alarms and reminders
  on the PC from the phone over your Wi-Fi, and see or cancel what's running there.
- Rings with a full-window alert and a notification. On Android it uses exact alarms, so it
  rings on time with the app closed and after a restart. On Linux, the app keeps running in the
  background when you close its window, and it can start at login.
- No account and no cloud. Everything stays on your devices.

| Quick timer (Linux) | Timers | Pairing a phone |
| --- | --- | --- |
| <img src="flatpak/screenshots/quick-timer.png" width="240" alt="The small quick-timer box"> | <img src="flatpak/screenshots/timers.png" width="300" alt="Running timers, one set from a phone"> | <img src="flatpak/screenshots/phones.png" width="300" alt="The pairing code and QR code"> |

## Install

Download the files from the newest
[Rolo Reminders release](https://github.com/yarden2012/rolo/releases?q=reminders-v&expanded=true).

### Linux with Flatpak (Arch and other distros)

1. Install Flatpak if you don't have it, then log out and back in once:

   ```sh
   sudo pacman -S flatpak
   ```

   On other distros, see [flatpak.org/setup](https://flatpak.org/setup/).

2. Download `rolo-reminders.flatpak` and install it:

   ```sh
   flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
   flatpak install --user ./rolo-reminders.flatpak
   ```

   The first install also downloads the GNOME runtime from Flathub, which takes a minute.

3. Open **Rolo Reminders** from your app menu, or run
   `flatpak run io.github.yarden2012.RoloReminders`.

To update, install the newer `.flatpak` file the same way. To remove it:
`flatpak uninstall --user io.github.yarden2012.RoloReminders`.

### Android

1. On your phone, download `rolo-reminders.apk` and open it. The first time, Android asks you
   to allow installs from your browser or file manager.
2. Open the app and allow notifications. **Settings > Permissions** shows anything still missing.

### Linux without Flatpak

`rolo-reminders-linux-x64.tar.gz` is the plain app folder. It needs GTK 3 and GStreamer:

```sh
sudo pacman -S --needed gtk3 gst-plugins-base gst-plugins-good
tar xzf rolo-reminders-linux-x64.tar.gz
./rolo-reminders/rolo-reminders
```

## The quick-timer shortcut

Press <kbd>Super</kbd>+<kbd>Alt</kbd>+<kbd>T</kbd> anywhere to open the "How many minutes?" box.
Type a length and press <kbd>Enter</kbd>: `15`, `2.5`, `1:30` (minutes:seconds), `90s` or `1h30m`.
<kbd>Tab</kbd> moves to the label, <kbd>Esc</kbd> closes the box.

The first time the app starts, it asks your desktop for the shortcut. KDE Plasma and GNOME 48 or
newer show a prompt where you can keep the keys or pick others. You can change them later under
**Settings > Quick-timer shortcut**. The shortcut works while the app is running, which it keeps
doing in the background after you close its window.

If your desktop doesn't offer that prompt (Hyprland, Sway, i3, Xfce and others), bind any keys
yourself to this command. It starts the app if it isn't running yet.

```sh
flatpak run io.github.yarden2012.RoloReminders --quick-timer
```

For example, in Hyprland:

```ini
bind = SUPER ALT, T, exec, flatpak run io.github.yarden2012.RoloReminders --quick-timer
```

and in Sway or i3:

```
bindsym Mod4+Mod1+t exec flatpak run io.github.yarden2012.RoloReminders --quick-timer
```

Without Flatpak, use the path to `rolo-reminders` instead. The app shows the exact command, with
a copy button, under **Settings > Quick-timer shortcut**.

## Pair your phone with your PC

The phone and the PC need to be on the same network.

1. On the PC, open the app, go to **Phones** and choose **Pair a phone**. It shows a QR code and a
   short code.
2. On the phone, open the app, go to **Computers** and tap **Add a computer**. Scan the QR code, or
   pick your PC from the list and type the code.
3. That's it. When you add a timer, alarm or reminder on the phone, the **Set on** row lets you
   send it to the PC. Tap the PC under **Computers** to see what's running there and stop it.

If the phone can't find the PC, allow port 47823 (TCP and UDP) through the PC's firewall:

```sh
sudo ufw allow 47823
# or, with firewalld:
sudo firewall-cmd --permanent --add-port=47823/tcp --add-port=47823/udp && sudo firewall-cmd --reload
```

Each paired phone gets its own key, and the PC ignores any request that isn't signed with one, so
other devices on the network can't add, change or list anything. The traffic is signed but not
encrypted, so on a network you don't trust, keep private details out of titles. To unpair, remove
the phone under **Phones** on the PC.

## Command line (Linux)

If the app is already running, these go to the running copy.

```
rolo-reminders                      open the window
rolo-reminders --background         start hidden (used at login)
rolo-reminders --quick-timer        open the "How many minutes?" box
rolo-reminders --timer 25           start a 25-minute timer (also 1h30m, 90s, 1:30)
rolo-reminders --timer 10 --label Tea
rolo-reminders --remind "stretch in 20 min"
rolo-reminders --quit               stop the running copy
rolo-reminders --help
rolo-reminders --version
```

With Flatpak, write `flatpak run io.github.yarden2012.RoloReminders` in place of `rolo-reminders`.

Keys in the window:

| Keys | Does |
| --- | --- |
| <kbd>Ctrl</kbd>+<kbd>1</kbd> to <kbd>Ctrl</kbd>+<kbd>4</kbd> | Reminders, Timers, Alarms, Phones |
| <kbd>Ctrl</kbd>+<kbd>N</kbd> | New reminder |
| <kbd>Ctrl</kbd>+<kbd>T</kbd> | Quick timer |
| <kbd>Ctrl</kbd>+<kbd>,</kbd> | Settings |
| <kbd>Ctrl</kbd>+<kbd>W</kbd> | Close the window (the app keeps running) |
| <kbd>Ctrl</kbd>+<kbd>Q</kbd> | Quit |

## Build it yourself

You need Flutter 3.50 or newer. From this folder:

```sh
flutter pub get
flutter test
```

**Linux.** On Arch, install the build tools first:
`sudo pacman -S --needed clang cmake ninja pkgconf gtk3 gstreamer gst-plugins-base`.

```sh
flutter build linux --release
build/linux/x64/release/bundle/rolo-reminders
```

**Flatpak.** This packs the Linux build above, so build that first. It needs `flatpak-builder`.

```sh
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak-builder --user --install --install-deps-from=flathub --force-clean \
  build/flatpak flatpak/io.github.yarden2012.RoloReminders.yml
```

To get a `.flatpak` file instead, without `flatpak-builder` or the GNOME SDK, run
`flatpak/build-bundle.sh`. It writes `build/rolo-reminders.flatpak`. This is how CI makes the
release file.

**Android.** This needs the Android SDK with platform 37 (`sdkmanager "platforms;android-37.0"`).

```sh
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

## Releases

On every push to `main` that changes this folder, GitHub Actions
([`.github/workflows/rolo-reminders.yml`](../.github/workflows/rolo-reminders.yml)) runs the tests
and builds the APK, the Flatpak and the Linux tarball. They're attached to the run as artifacts.

To publish a release with those three files, bump `version:` in `pubspec.yaml`, add a `<release>`
line to `flatpak/io.github.yarden2012.RoloReminders.metainfo.xml`, then push a tag:

```sh
git tag reminders-v1.0.0
git push origin reminders-v1.0.0
```

Or, on GitHub, open **Releases > Draft a new release**, type the new tag (for example
`reminders-v1.0.1`) and publish it. Untick **Set as the latest release**, because the pkgfind page
downloads from the repo's latest release. GitHub then builds the three files and adds them to the
release.

### Signing the APK

Android only installs an update over an app signed with the same key. Without a key, CI signs
each APK with a new throwaway key, so you have to uninstall the app before installing a newer build.
To sign properly, make a key once:

```sh
keytool -genkeypair -v -keystore rolo-release.jks -alias rolo \
  -keyalg RSA -keysize 4096 -validity 10000
base64 -w0 rolo-release.jks > rolo-release.jks.b64
```

Then add these repository secrets under **Settings > Secrets and variables > Actions**:

| Secret | Value |
| --- | --- |
| `ROLO_KEYSTORE_BASE64` | the contents of `rolo-release.jks.b64` |
| `ROLO_KEYSTORE_PASSWORD` | the keystore password |
| `ROLO_KEY_ALIAS` | `rolo` |
| `ROLO_KEY_PASSWORD` | the key password (the keystore password, unless you set another) |

Keep `rolo-release.jks` somewhere safe and never commit it. For local release builds, put the same
details in `android/key.properties` (it's ignored by git):

```properties
storeFile=/home/you/keys/rolo-release.jks
storePassword=...
keyAlias=rolo
keyPassword=...
```

## Privacy

The app has no account, ads or analytics, and it doesn't send your data anywhere. Your reminders,
timers and alarms are saved on each device: on Linux in
`~/.var/app/io.github.yarden2012.RoloReminders/data/` with Flatpak, or
`~/.local/share/io.github.yarden2012.RoloReminders/` without it. A paired phone talks to the PC
directly over your local network.

The camera is only used to scan the pairing QR code, and the microphone only for voice input.
Voice input uses your phone's speech recognition service, which may process audio online depending
on your phone's settings.

## Website

The landing page is in [`website/`](website/).
