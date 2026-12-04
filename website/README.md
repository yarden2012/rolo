# Rolo Reminders website

A one-page landing site for the reminder app: features, how phone-to-PC timers work,
install steps for Linux (Flatpak, with Arch commands) and Android, and a short FAQ.

It's a single static file, `index.html`, with no build step. Open it in a browser to preview.

## Putting it online

**Netlify**: add a new site from this repo and set **Base directory** to `website`.
Leave the build command empty; `website/netlify.toml` sets the publish folder.

**GitHub Pages** also works: publish the `website` folder.

## Details to keep in sync with the app

These are written into `index.html`. Update them if the app changes:

| Detail | Current value |
| --- | --- |
| App name | Rolo Reminders |
| Flatpak app ID | `io.github.yarden2012.RoloReminders` |
| Flatpak bundle file | `rolo-reminders.flatpak` (GitHub Release tagged `reminders-v*`) |
| Android download | `rolo-reminders.apk` (same release) |
| Quick-timer shortcut | Super+Alt+T |
| Quick-timer command | `flatpak run io.github.yarden2012.RoloReminders --quick-timer` |
| Pairing | QR code or one-time code from Devices > Pair a phone, same Wi-Fi |
| Network port | 47823, TCP and UDP (firewall note) |

These match the app in `rolo-reminders/`. Both download buttons open the repo's releases filtered to
`reminders-v` tags, since the repo also publishes pkgfind releases.
