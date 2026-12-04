# Rolo Mods site

A one-page download site for everything in `mc-mods/` and `texture-packs/`:
Lunge Counter, Mode Switcher and the Rolo Pack. It has a numbered index (press 1, 2 or 3),
a "which Minecraft version do you play?" filter, and install steps.

It's a single static file, `index.html`, with no build step and no images.

The Rolo Reminders app page lives in `reminders/` and is served at `/reminders/` on the same site
(see `reminders/README.md`).
Open it in a browser to preview it.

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
| Rolo Pack     | `texture-packs/rolo_pack.zip` |

## When you release a new version

Each item is one `<article>` in `index.html`. Update its version number in the small caps
line, the Minecraft versions (`data-versions` and the version tags), and the file name, size
and link in its tooltip box.

To add a new item, copy an `<article>` and add a matching row to the numbered index at the
top (the number keys follow the index order). If it supports a Minecraft version that isn't in
the filter yet, add a button for it to the filter.
