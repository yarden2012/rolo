# Rolo Mods site

A one-page download site for everything in `mc-mods/` and `texture-packs/`:
Lunge Counter, Mode Switcher and the Rolo PvP Pack. It has a hotbar index (press 1, 2 or 3),
a "which Minecraft version do you play?" filter, and install steps.

It's plain static files with no build step: `index.html` plus the screenshots in `images/`.
Open `index.html` in a browser to preview it.

## Putting it online

**Netlify** (like the pkgfind page): add a new site from this repo and set
**Base directory** to `mods-site`. Leave the build command empty. `mods-site/netlify.toml`
sets the publish folder.

**GitHub Pages** also works: publish the `mods-site` folder.

## Downloads

The download buttons link to the files on the `main` branch of this repo:

| Item          | File |
| ------------- | ---- |
| Lunge Counter | `mc-mods/lunge-counter/dist/lunge-counter-1.1.0.jar` |
| Mode Switcher | `mc-mods/mode-switcher/dist/mode-switcher-1.0.0.jar` |
| Rolo PvP Pack | `texture-packs/rolo-pvp-pack-1.21.11.zip` |

## When you release a new version

Each item is one `<article>` in `index.html`. Update its version number in the small caps
line, the Minecraft versions (`data-versions` and the version tags), and the file name, size
and link in its tooltip box.

To add a new item, copy an `<article>`, then add a hotbar slot for it. Slots 4–9 are empty
placeholders. Also add a pixel icon to `ICONS` in the script at the bottom of the page.
If it supports a Minecraft version that isn't in the filter yet, add a button for it to the
filter.
