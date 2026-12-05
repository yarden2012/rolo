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

These match the app in `rolo-reminders/`. Both download buttons open the repo's releases searched
for `reminders` (`releases?q=reminders`), since the repo also publishes pkgfind releases. GitHub's
search matches whole words, so `q=reminders-v` finds nothing. Don't switch them to
`releases/latest`: the pkgfind page uses that, and reminder releases are not marked latest.

`img/` holds copies of the app screenshots from `rolo-reminders/flatpak/screenshots/`. Netlify only publishes this folder, so copy new screenshots here when they change.
