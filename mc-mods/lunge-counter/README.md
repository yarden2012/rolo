# Lunge Counter

A client-side Fabric mod for Minecraft Java Edition **26.3** and **26.1.2** that tells you
how many spear **lunges** you can still do with the hunger you have left. The same jar works
on both versions.

![Lunge counter above the hunger bar: 7 lunges, 2 lunges, 0 lunges](preview.png)

## What it shows

While you hold a spear enchanted with **Lunge** in your main hand (survival or adventure),
a line appears just above your hunger bar:

| Text | Meaning |
| ---- | ------- |
| `Lunges: 7` (white) | You can lunge 7 more times before you're too hungry. |
| `Lunges: 2` (yellow) | Running low: 3 or fewer left. |
| `Lunges: 0` (red) | Too hungry: your jabs won't lunge until you eat. |
| `Lunges: 5 (water)` / `(gliding)` (grey) | Lunge doesn't work right now (in water or flying with an elytra). |
| `Lunges: ∞` | Peaceful difficulty: lunging never costs food. |

The air bubbles move up a row when the counter is showing, so nothing overlaps.

## How the count works

These rules come straight from vanilla's `lunge.json` and hunger code:

- Each lunge adds **4 × the Lunge level** exhaustion (Lunge I = 4, II = 8, III = 12).
- Every 4 exhaustion costs one point of **saturation**, or one point of **food** once
  saturation is empty.
- A lunge only happens while your food level is **7 or higher** (3½ drumsticks).

The mod runs that simulation on your current food and saturation and counts how many lunges fit.

- **Singleplayer / LAN host:** the count is exact. The mod reads your hidden exhaustion
  value from the built-in server.
- **Multiplayer servers:** servers never send exhaustion to clients, so the mod assumes the
  worst case. The number shown is guaranteed. You might get one bonus lunge, never one fewer.

The count assumes you're only lunging. Sprinting, jumping, hitting mobs and natural health
regeneration also use up hunger, so the number drops faster while you do those.

## Installing

1. Install the [Fabric Loader](https://fabricmc.net/use/) (0.20.1 or newer) for Minecraft 26.3
   or 26.1.2.
2. Drop these into your `mods` folder:
   - [Fabric API](https://modrinth.com/mod/fabric-api) for your Minecraft version
     (`0.167.x+26.3` or `0.155.x+26.1.2`)
   - `lunge-counter-1.1.0.jar` (from `dist/` or the build output)

It's client-only, so you can use it on any server.

## Building

Requires **Java 25**. From this directory:

```
./gradlew build
```

The mod jar ends up in `build/libs/lunge-counter-1.1.0.jar`. `build` also runs the unit
tests for the lunge math.

The build targets 26.3. The class files come out identical when compiled against 26.1.2, which is
why one jar covers both. CI checks this on every build (see the `compat_*` versions in
`gradle.properties`). To check it yourself:

```
./gradlew compileJava -Pminecraft_version=26.1.2 -Pfabric_api_version=0.155.3+26.1.2
```

To check it inside the real game, run `./gradlew runClientGameTest`. It launches Minecraft 26.3,
creates a world, gives you a Lunge III iron spear, and fires real lunges until the game
refuses. It checks that the HUD counts down to exactly zero and saves screenshots to
`build/run/clientGameTest/screenshots/`.

## Versions used

| Component     | Version                                   |
| ------------- | ----------------------------------------- |
| Minecraft     | 26.3 (built against), 26.1.2 (also works) |
| Fabric Loader | 0.20.1                                    |
| Fabric API    | 0.167.0+26.3 / 0.155.3+26.1.2             |
| Fabric Loom   | 1.19 (1.19.6)                             |
| Gradle        | 9.8.2 (wrapper)                           |
| Java          | 25                                        |

Minecraft 26.x ships unobfuscated, so the code uses Mojang's own names and there are no
mappings.
