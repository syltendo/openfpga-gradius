# Gradius Pocket — build notes for this fork

**Gradius Pocket** is the name we use for this project: the `cores/nemsis`
core from [jotego/jtcores](https://github.com/jotego/jtcores) — Nemesis, the
overseas version of Konami's first **Gradius** (GX400 hardware, 1985) —
compiled for the **Analogue Pocket**, a target the core supports in source
but had never been released or tested on. (The core's internal id stays
`jtnemsis`; "Gradius Pocket" is the display name used on the Pocket itself,
set in `Platforms/jtnemsis.json`.)

## What this fork is

This is a personal fork of jtcores. Its only purpose is the Pocket build
described above.

## Disclosure — built with an AI assistant

This project was carried out with an **AI assistant (an LLM: Muse, by Meta)**
doing the technical work.

The owner of this fork, Syl, is **not a developer**. He does not know jtframe
and did not write or modify any core code. He simply wanted to be able to play
the first Gradius on his Analogue Pocket, asked the AI to take charge of the
project, supplied his own MAME ROM set for the game ROM build, and performed
the hardware testing on his own Pocket. Every other step — the fork changes
below, the build setup, the packaging and the card installation — was done by
the AI under his direction.

## Credit

All credit for the core itself goes to its authors: the GX400-Friends team
(LMN-san, OScherler, Raki) for the original GX400 core, and Andrea Bogazzi for
integrating it into jtcores as `nemsis`. This fork adds no core code.

## Changes vs upstream jtcores

- Removed the `modules/jt539` submodule: the upstream repository it pointed to
  has been deleted, which made every checkout of the repo fail. No core
  references it.
- Removed `pocket` from the `nemsis` line in `.beta.yaml`, so the Pocket build
  is compiled without jtframe's beta lock and needs no `beta.bin`.
- Nothing else in the source tree is modified.

## Build

- GitHub Actions workflow "Compile selected cores"
  (`compile-custom.yaml`), inputs: `core=nemsis`, `target=pocket`.
- No `beta.bin` is required: the core is compiled without jtframe's beta
  lock (the lock only exists for cores listed in `.beta.yaml`).

## Result — hardware verified

- Build of 2026-11-28 succeeded: Quartus full compilation, 0 errors, timing
  met (positive setup/hold slack on the Pocket's Cyclone V 5CEBA4).
- The package was installed on a real Analogue Pocket the same day and
  **the game runs** (tested by Syl, 2026-11-28). Both the regular set
  (`nemesis`) and the World/UK variant (`nemesisuk`) were built and installed.
- The core is labelled **Beta** upstream — expect possible imperfections.
  Sleep mode is not supported by this core.

## ROMs

No game ROMs are included in this fork or its build artifacts, and none will
be added. The game ROM (`nemesis.rom`) is assembled from your own MAME
`nemesis.zip` set following the MRA file included in the build output, and
belongs in `Assets/jtnemsis/common/` on the Pocket's SD card.
