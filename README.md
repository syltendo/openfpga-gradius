# Gradius Pocket

The original Gradius (Nemesis, Konami GX400, 1985) for the Analogue Pocket.

This Pocket version focuses on quality-of-life options inspired by the modern re-releases — pause, autofire, a smaller hitbox, stage and loop practice, and the Konami Code the arcade original never had — with the original game intact underneath. It is based on the Nemesis core by Andrea Bogazzi and the GX400-Friends.

**Status: beta.** It runs on my Pocket. It has not been tested over a full playthrough, so I can't guarantee everything works perfectly. Feedback is welcome.

## What I added

Beyond the original board, I added a few comfort options I personally missed:

- **Shot+Missile combo** on X, so one button fires both. B is Shot, A is Missile, Y is Power-Up.
- **Weapon Assist** — optional autofire (about 12 shots a second): Off (default), Turbo Shot, Turbo Missile or Both. It only pulses during gameplay, and it can be changed live, without restarting the game.
- **Start Stage** (1 to 7) and **Start Loop** (1 to 3) for practice. They are not saved: both reset to 1 every time you launch the core. Changing either one restarts the game to the original title and attract mode; insert a credit and press Start yourself, and the new game begins at the chosen stage and loop.
- **Fast Mode** — Off by default. On reduces the slowdowns; it does not remove them completely, and the original timing stays the default.
- **Pause** on R — freezes the game on a slightly dimmed image (75% brightness) with the sound muted; press R again to resume.
- **Hitbox** — Normal by default. Small shrinks the ship hitbox (8x8 px instead of the original 16x16 px against enemies and their bullets; large objects such as Moai heads and boss barrier segments shrink from 24x24 to 20x20), like the modern re-releases; terrain, capsule pickup and the Force Field keep their original size.
- **Konami Code** — the arcade original never had it, so I taught the core to recognise it: Up Up Down Down Left Right Left Right Shot Missile gives Missile and Force Field and adds 2 additional Options, up to 4 total, once per life, keeping your Double/Laser and Speed. It also works entered calmly while paused with R, follows your button remap, and it can be turned off in Core Settings.

## Download

Grab the latest zip from the [Releases](https://github.com/syltendo/openfpga-gradius/releases) page — or find the core in the openFPGA Library and your updater (pupdate, Pocket Sync) under the name "Gradius".

## Install

1. Unzip at the root of your Pocket SD card.
2. Build your ROMs from your own MAME sets with the mra tool. The .mra files are in `Assets/gradius/syltendo.gradius`, next to the game entries (the Alternatives have theirs in its `_alternatives` folder): `nemesis.rom` for Nemesis (US), `nemesisuk.rom` for Nemesis (World), and `gradius.rom` for Gradius (JP).
3. Place the .rom files in `Assets/gradius/common`.

No ROMs are included in this repo or in the release zip.

## Versions

- **Nemesis (US)** in the main menu.
- **Nemesis (World)** and **Gradius (JP)** under Alternatives.

All three are the ROM versions.

The Japanese version runs on different hardware (a GX400 board with an addon board and a BIOS that loads the game into RAM), so expect a loading countdown of about 20 seconds when it starts, like on the original board. The core detects which board to emulate from the ROM you load — nothing to configure.

## Controls

| Pocket button | Game |
|---|---|
| B | Shot |
| A | Missile |
| Y | Power-Up |
| X | Shot+Missile combo |
| R | Pause |
| Select | Coin |
| Start | Start |

## Core settings

- **Coinage** — one setting for both coin slots, Free Play first, then grouped by number of coins.
- **Difficulty** — Easy, Normal (default), Hard, Very Hard.
- **Start Stage** (1 to 7) and **Start Loop** (1 to 3) — a new game starts at the selected stage and loop. Start Stage and Start Loop are not saved: both reset to 1 every time you launch the core. Changing either one restarts the game to the original title and attract mode, and the chosen stage and loop apply when you insert a credit and press Start; the Japanese version keeps its original loading countdown.
- **Weapon Assist** — Off (default), Turbo Shot, Turbo Missile or Both. Optional autofire (~12 Hz) for the chosen weapon, only during gameplay. Applies live.
- **Hitbox** — Normal (default), Small or Invincible. Small shrinks the ship hitbox against enemies and their bullets. Applies live, in the middle of a life.
- **Fast Mode** — just above Konami Code. Off by default, so the game runs as before unless you turn it on. On reduces the slowdowns; it does not remove them completely. Applies live.
- **Konami Code** — On by default; Off removes the cheat entirely. Applies live.
- Lives, Bonus Life (choices in ascending order), Demo Sounds, **2P Controls** (Shared by default, or Dual) and Service Mode — the arcade DIP switches. The cabinet is fixed to Upright and the screen orientation is fixed to normal, so there is no Cabinet or Flip Screen setting.

Settings are per version, not global. The reload entry is called **Load Game**, and the Home screen is plain black. Weapon Assist, Hitbox, Fast Mode and Konami Code apply live; changing Start Stage, Start Loop or 2P Controls restarts the game to the title and attract mode, and the other settings restart the game, like flipping a DIP switch on the real board.

## Credits

The core itself is NOT mine:
- Jotego — the jtframe framework and jtcores, which this is a fork of.
- Andrea Bogazzi — the nemsis core integration.
- GX400-Friends (LMN-san, OScherler, Raki) — the original GX400 core.

## About

I'm not a developer. The technical work (fork changes, builds, packaging) was done by AI assistants under my direction. More detail in [POCKET_BUILD_NOTES.md](POCKET_BUILD_NOTES.md).
