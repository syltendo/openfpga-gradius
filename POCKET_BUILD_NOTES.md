# Gradius Pocket

The Gradius games are among my all-time favourites. Ports of Gradius II and III already exist, but the original is missing on the Analogue Pocket. This repo's only ambition is to fill that gap.

Upstream, Jotego's jtcores already contained a Nemesis core (cores/nemsis), written by Andrea Bogazzi from the GX400-Friends team's work. It targeted MiSTer and had simply never been compiled or released for the Pocket. What happened here:
- The core is compiled for the Pocket in this fork.
- A Fire+Bomb combo button and an optional turbo fire were added.

Status: the game runs on my Pocket. I haven't tested it over the long run, and I can't guarantee it works properly through the whole game, or how faithful it is. Comments and feedback are welcome.

## Credits

The core itself is NOT mine:
- Jotego — the jtframe framework and jtcores, which this is a fork of.
- Andrea Bogazzi — the nemsis core integration.
- GX400-Friends (LMN-san, OScherler, Raki) — the original GX400 core.

## Me and the AI

I'm not a developer. I asked an AI assistant (Muse) to take charge of the technical side: the fork changes, the builds, the packaging and the card installation are its work, done under my direction. I'm not looking for any praise for my work, but I'm happy if this project lets others enjoy Gradius (until a real developer takes on a cleaner conversion). No ROMs are included in this repo.

Packaging rule: MRA files go in Assets/<platform>/syltendo.<core>/ next to the instance JSONs (mirroring _alternatives/), never in Assets/<platform>/common/ — updaters use that location for auto ROM building (mattpannella, 2026-12-18). The assembled .rom files still go in common/.
