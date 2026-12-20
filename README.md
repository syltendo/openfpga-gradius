# Gradius Pocket

The original Gradius (Nemesis, Konami GX400, 1985) for the Analogue Pocket.

Ports of Gradius II and III already exist on the Pocket, but the original was missing. This repo fills that gap: a Pocket build of the jtframe Nemesis core by Andrea Bogazzi and the GX400-Friends, which upstream had only ever released for MiSTer.

**Status: beta.** It runs on my Pocket. It has not been tested over a full playthrough, so I can't guarantee everything works perfectly. Feedback is welcome.

## Download

Grab the latest zip from the [Releases](https://github.com/syltendo/openfpga-gradius/releases) page — or find the core in the openFPGA Library and your updater (pupdate, Pocket Sync) under the name "Gradius".

## Install

1. Unzip at the root of your Pocket SD card.
2. Build your ROMs from your own MAME set with the mra tool (the .mra files are in `Assets/gradius/syltendo.gradius`, next to the instance JSONs): `nemesis.rom` — and `nemesisuk.rom` if you want the UK version.
3. Place the .rom files in `Assets/gradius/common`.

No ROMs are included in this repo.

## Controls

| Pocket button | Game |
|---|---|
| B | Shot |
| A | Missile |
| Y | Power-Up |
| X | Shot+Missile combo |

## Core settings

- **Turbo Shot+Missile** — optional autofire (~12 Hz) for Shot, Missile and the X combo. Off by default.
- Coin A / Coin B, Lives, Cabinet, Bonus Life, Difficulty, Demo Sounds, Flip Screen, Upright Controls, Service Mode — the arcade DIP switches.

Changing a setting restarts the game, like flipping a DIP switch on the real board.

## Credits

The core itself is NOT mine:
- Jotego — the jtframe framework and jtcores, which this is a fork of.
- Andrea Bogazzi — the nemsis core integration.
- GX400-Friends (LMN-san, OScherler, Raki) — the original GX400 core.

## About

I'm not a developer. The technical work (fork changes, builds, packaging) was done by an AI assistant (Muse) under my direction. More detail in [POCKET_BUILD_NOTES.md](POCKET_BUILD_NOTES.md).
