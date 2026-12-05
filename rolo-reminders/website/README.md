# Rolo Reminders website

A one-page landing site for the reminder app: features, how phone-to-PC timers work,
install steps for Linux (Flatpak, with Arch commands) and Android, and a short FAQ.

It's a single static file, `index.html`, with no build step. Open it in a browser to preview.

## Putting it online

Live at **https://rolo-reminders.netlify.app**. It's its own Netlify site, separate from pkgfind and Rolo Mods. In Netlify: **Add new site >
Import an existing project > GitHub > yarden2012/rolo**, then set **Branch** to `main`,
**Base directory** to `rolo-reminders/website`, and leave the build command empty.
`netlify.toml` here sets the publish folder. After that, every push to `main` that changes this
folder redeploys it.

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
| Pairing | QR code or one-time code from Phones > Pair a phone (PC), Computers > Add a computer (phone), same Wi-Fi |
| Network port | 47823, TCP and UDP (firewall note) |

These match the app in `rolo-reminders/`. Every download button (`data-asset`) links straight to a
file on the `reminders-v1.0.0` release, so a tap starts the download. On load, a small script asks the
GitHub API for the newest `reminders-v*` release and swaps in its file links and version number, so a
new release needs no edit here; the 1.0.0 links stay as the fallback. Don't use `releases/latest`:
that's pkgfind's, and reminder releases are not marked latest.

`img/` holds copies of the app screenshots from `rolo-reminders/flatpak/screenshots/`. Netlify only publishes this folder, so copy new screenshots here when they change.
