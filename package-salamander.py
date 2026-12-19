#!/usr/bin/env python3
"""Build the Salamander Pocket release package (syltendo.salamander).

Usage:
    package-salamander.py <stage-dir> <platform-image.bin> <mra-dir> [out.zip]

<stage-dir> holds a working salam3-identity package tree
(Cores/syltendo.salam3, Assets/salam3, Presets/syltendo.salam3)
with the five .rom files in Assets/salam3/common. The output zip
is the same content under the salamander identity, without ROMs
(release) unless --with-roms is passed.

IMPORTANT: the bitstream is written as "bitstream.rbf_r".
Analogue's APF documentation caps cores[].filename in core.json
at 15 characters; "salamander.rbf_r" is 16 and PocketOS refuses
to launch the core ("can't find bitstream", confirmed on
hardware 2026-12-17). "bitstream.rbf_r" is exactly 15.
"""
import hashlib, json, shutil, sys, zipfile
from pathlib import Path

VERSIONS = ["Salamander (version D)", "Life Force (US)",
            "Life Force (Japan)"]
ALTERNATIVES = ["Salamander (version J)", "Salamander (Tecfri license)"]
BITSTREAM = "bitstream.rbf_r"  # 15 chars: APF maximum, see docstring
assert len(BITSTREAM) <= 15


def add_controls(path, default):
    """Controls variable (id 20) drives dipsw[20], the button-layout
    bit: 1 = 2-button (Salamander), 0 = 3-button (Life Force Japan:
    Power-up/Shot/Missile on IN1 bits 4/5/6). It must be a real
    persisted variable: the preset Default word alone does not reach
    the core (hardware 2026-12-17: Life Force JP ran the 2-button
    layout -- B=Power-up, A=Shot, X=Shot+Power-up, Y=nothing,
    Missile missing)."""
    d = json.loads(path.read_text())
    vs = [v for v in d["interact"]["variables"] if v.get("id") != 20]
    var = {"name": "Controls", "id": 20, "type": "list", "enabled": True,
           "persist": True, "address": "0xfa000000", "defaultval": default,
           "mask": "0xFFEFFFFF",
           "options": [{"name": "2 Buttons", "value": "0x100000"},
                       {"name": "3 Buttons", "value": "0x0"}], "value": 0}
    idx = next((i for i, v in enumerate(vs) if v.get("id") == 1015), len(vs))
    vs.insert(idx, var)
    d["interact"]["variables"] = vs
    path.write_text(json.dumps(d, indent="\t") + "\n")


def _add_list_var(path, var_id, name, mask, options, after_id):
    """Insert/replace a persisted list variable driving dipsw bits
    at 0xFA000000, right after the variable with id `after_id`
    (before Default id 1015 when the anchor is missing).
    Formatting mirrors the anchor variable already in the file
    (core interact.json pads hex values and has no "value" field;
    presets use short hex and carry "value": 0). `options` is a
    list of (option name, dipsw word value) pairs."""
    d = json.loads(path.read_text())
    vs = [v for v in d["interact"]["variables"] if v.get("id") != var_id]
    anchor = next((v for v in vs if v.get("id") == after_id), None)
    padded = bool(anchor and len(anchor["options"][0]["value"]) > 8)
    var = {"name": name, "id": var_id, "type": "list", "enabled": True,
           "persist": True,
           "address": anchor["address"] if anchor else "0xFA000000",
           "defaultval": 0, "mask": mask,
           "options": [{"name": opt_name,
                        "value": f"0x{value:08X}" if padded else f"0x{value:X}"}
                       for opt_name, value in options]}
    if anchor is None or "value" in anchor:
        var["value"] = 0
    if anchor is not None:
        idx = vs.index(anchor) + 1
    else:
        idx = next((i for i, v in enumerate(vs) if v.get("id") == 1015),
                   len(vs))
    vs.insert(idx, var)
    d["interact"]["variables"] = vs
    path.write_text(json.dumps(d, indent="\t") + "\n")


def add_fast(path):
    """Fast variable (id 21) drives dipsw[21], ACTIVE-HIGH:
    1 = On (main CPU at 1.5x, 13.824 MHz -- see jtsala_gx400_cen),
    0 = Off (stock 9.216 MHz). Active-high so every existing
    default word (0x1742ff etc.) already means Off. Persistent,
    default Off, placed right after Controls (id 20) in the core
    interact.json and every preset. Like Controls it must be a
    real persisted variable, not just a preset Default word bit."""
    _add_list_var(path, 21, "Fast", "0xFFDFFFFF",
                  [("Off", 0), ("On", 0x200000)], after_id=20)


def add_start_stage(path):
    """Start Stage variable (id 22) drives dipsw[24:22],
    ACTIVE-HIGH: 0 = stage 1 .. 5 = stage 6 (see the
    substitution in jtsala_main). Active-high so every existing
    default word already means stage 1. Persistent, default
    stage 1, placed right after Fast (id 21) in the core
    interact.json and every preset, before Default (id 1015)."""
    _add_list_var(path, 22, "Start Stage", "0xFE3FFFFF",
                  [(str(stage), (stage - 1) << 22) for stage in range(1, 7)],
                  after_id=21)


def add_loop(path):
    """Start Loop variable (id 23) drives dipsw[26:25],
    ACTIVE-HIGH: 0 = loop 1 .. 3 = loop 4 (see the substitution
    in jtsala_main). Active-high so every existing default word
    already means loop 1. Persistent, default loop 1, placed
    right after Start Stage (id 22) in the core interact.json
    and every preset, before Default (id 1015)."""
    _add_list_var(path, 23, "Start Loop", "0xF9FFFFFF",
                  [(str(loop), (loop - 1) << 25) for loop in range(1, 5)],
                  after_id=22)


def dump(o):
    return json.dumps(o, indent="\t") + "\n"

def main(argv):
    with_roms = "--with-roms" in argv
    args = [a for a in argv[1:] if not a.startswith("--")]
    if len(args) < 3:
        print(__doc__)
        return 2
    src, img, mra_dir = Path(args[0]), Path(args[1]), Path(args[2])
    out = Path(args[3]) if len(args) > 3 else Path("salamander-pocket-v0.1.1-release.zip")
    stage = out.parent / (out.stem + "-stage")
    if stage.exists():
        shutil.rmtree(stage)

    # Core
    core = stage / "Cores/syltendo.salamander"
    core.mkdir(parents=True)
    for p in (src / "Cores/syltendo.salam3").iterdir():
        if p.suffix == ".rbf_r" or p.name.endswith(".rbf_r"):
            shutil.copyfile(p, core / BITSTREAM)
        elif p.name != "core.json":
            shutil.copyfile(p, core / p.name)
    # Author icon: syltendo signature (36x36, column-major,
    # inverted-luminance uint16), same icon.bin as Gradius/Quarth.
    # The salam3 stage tree carries the inherited Jotego icon --
    # never ship that one.
    shutil.copyfile(Path(__file__).parent / "icon.bin", core / "icon.bin")
    # Core Settings: Controls (id 20), Fast (id 21), Start Stage
    # (id 22), Start Loop (id 23). The stage tree's core
    # interact.json already carries Controls; add it only if
    # missing, then always (re)add the rest after it in order.
    core_interact = core / "interact.json"
    _ids = [v.get("id") for v in
            json.loads(core_interact.read_text())["interact"]["variables"]]
    if 20 not in _ids:
        add_controls(core_interact, 0)
    add_fast(core_interact)
    add_start_stage(core_interact)
    add_loop(core_interact)
    core_json = {"core": {
        "magic": "APF_VER_1",
        "metadata": {
            "platform_ids": ["salamander"],
            "shortname": "salamander",
            "description": "Salamander and Life Force for the Analogue Pocket — Konami GX587 arcade hardware (1986), a new jtframe core based on the GX400-Friends work. Beta.",
            "author": "syltendo",
            "url": "https://github.com/syltendo/openfpga-salamander",
            "version": "0.1.1",
            "date_release": "2026-12-19",
        },
        "framework": {
            "target_product": "Analogue Pocket",
            "version_required": "1.1",
            "sleep_supported": False,
            "dock": {"supported": True, "analog_output": False},
            "hardware": {"link_port": False, "cartridge_adapter": 0},
        },
        "cores": [{"name": "salamander", "id": 0, "filename": BITSTREAM}],
    }}
    (core / "core.json").write_text(dump(core_json))
    (core / "info.txt").write_text(
        "Salamander for Analogue Pocket\n\n"
        "Konami's Salamander (1986), known as Life Force in some regions,\n"
        "running on the original GX587 hardware. Two players at once.\n\n"
        "A new jtframe core based on the GX400-Friends team's work, built\n"
        "on Jotego's jtframe framework. Ported to the Pocket by syltendo.\n\n"
        "* Five versions: Salamander (version D), Life Force (US) and\n"
        "  Life Force (Japan) in the main menu; Salamander (version J) and\n"
        "  Salamander (Tecfri license) under Alternatives\n"
        "* Build the .rom files from your own MAME sets using the MRA files\n"
        "  in Assets/salamander/syltendo.salamander, then place the .rom files in Assets/salamander/common\n"
        "* Shot on B, Missile on A, Shot+Missile on X, Coin on Select,\n"
        "  Start on Start; Life Force (Japan) also has Power-up on Y\n"
        "* DIP switches in Core Settings (the game has no Free Play)\n"
        "* Fast in Core Settings (Off by default): On runs the main CPU\n"
        "  at 1.5x to reduce slowdown; game speed and music stay stock\n"
        "* Start Stage (1-6) and Start Loop (1-4) in Core Settings:\n"
        "  a new game starts at the selected stage and loop\n\n"
        "Version 0.1.1 (beta)\n")

    # Platform
    plat = stage / "Platforms"
    (plat / "_images").mkdir(parents=True)
    (plat / "salamander.json").write_text(dump({"platform": {
        "category": "Arcade", "name": "Salamander", "year": 1986,
        "manufacturer": "Konami"}}))
    shutil.copyfile(img, plat / "_images/salamander.bin")

    # Assets + presets
    common = stage / "Assets/salamander/common"
    common.mkdir(parents=True)
    inst = stage / "Assets/salamander/syltendo.salamander"
    inst.mkdir(parents=True)
    pin = stage / "Presets/syltendo.salamander/Input/salamander/syltendo.salamander"
    pia = stage / "Presets/syltendo.salamander/Interact/salamander/syltendo.salamander"
    pin.mkdir(parents=True)
    pia.mkdir(parents=True)
    (inst / "_alternatives").mkdir()
    (pin / "_alternatives").mkdir()
    (pia / "_alternatives").mkdir()
    if with_roms:
        for p in (src / "Assets/salam3/common").iterdir():
            if p.suffix == ".rom":
                shutil.copyfile(p, common / p.name)
    for name in VERSIONS + ALTERNATIVES:
        sub = "_alternatives/" if name in ALTERNATIVES else ""
        src_name = name.replace("Life Force", "Lifeforce")  # salam3 source names
        shutil.copyfile(src / f"Assets/salam3/syltendo.salam3/{src_name}.json",
                        inst / f"{sub}{name}.json")
        shutil.copyfile(src / f"Presets/syltendo.salam3/Input/salam3/syltendo.salam3/{src_name}.json",
                        pin / f"{sub}{name}.json")
        shutil.copyfile(src / f"Presets/syltendo.salam3/Interact/salam3/syltendo.salam3/{src_name}.json",
                        pia / f"{sub}{name}.json")
        add_controls(pia / f"{sub}{name}.json", 1 if "Japan" in name else 0)
        add_fast(pia / f"{sub}{name}.json")
        add_start_stage(pia / f"{sub}{name}.json")
        add_loop(pia / f"{sub}{name}.json")
        mra = mra_dir / f"{src_name}.mra"
        if not mra.exists():
            mra = mra_dir / "_alternatives/_Salamander" / f"{src_name}.mra"
        # MRAs go beside the instance JSONs (mirroring
        # _alternatives/), NEVER in Assets/salamander/common --
        # updaters use common/ for auto ROM building, and the
        # assembled .rom files belong there instead. Release zips
        # ship no ROMs (Syl's ruling; MRAs suffice).
        (inst / f"{sub}{name}.mra").write_text(
            mra.read_text().replace("Lifeforce", "Life Force"))

    # Package assertions (release rules, Syl 2026-12-18): five MRAs
    # beside their instance JSONs, none in common/, zero .rom in a
    # release zip, syltendo signature icon, Controls/Fast/Start
    # Stage/Start Loop (ids 20-23, in order, before Default 1015)
    # in core + all five presets, with stock defaults (Fast Off,
    # stage 1, loop 1) and preset Default words keeping bits
    # 22-26 clear so they still mean stage 1 / loop 1.
    for name in VERSIONS + ALTERNATIVES:
        sub = "_alternatives/" if name in ALTERNATIVES else ""
        assert (inst / f"{sub}{name}.mra").exists(), f"MRA missing: {name}"
        assert (inst / f"{sub}{name}.json").exists(), f"instance missing: {name}"
        assert not (common / f"{name}.mra").exists(), f"MRA in common: {name}"
    if not with_roms:
        roms = [p for p in stage.rglob("*.rom")]
        assert not roms, f"release zip must ship no ROMs: {roms}"
    icon_md5 = hashlib.md5((core / "icon.bin").read_bytes()).hexdigest()
    assert icon_md5 == "eefa2ff7b4da47e7f94daf68db2f2d26", icon_md5
    for pia_path in [core_interact] + [
            pia / f"{'_alternatives/' if n in ALTERNATIVES else ''}{n}.json"
            for n in VERSIONS + ALTERNATIVES]:
        vs = json.loads(pia_path.read_text())["interact"]["variables"]
        ids = [v.get("id") for v in vs]
        assert ids.index(21) == ids.index(20) + 1, pia_path
        assert ids.index(22) == ids.index(21) + 1, pia_path
        assert ids.index(23) == ids.index(22) + 1, pia_path
        if 1015 in ids:
            assert ids.index(23) < ids.index(1015), pia_path
            default = next(v for v in vs if v.get("id") == 1015)
            assert default["defaultval"] & 0x07C00000 == 0, pia_path
        for var_id, var_name, mask, opt_names, opt_values in [
                (21, "Fast", "0xFFDFFFFF", ["Off", "On"], [0, 0x200000]),
                (22, "Start Stage", "0xFE3FFFFF",
                 ["1", "2", "3", "4", "5", "6"],
                 [0, 0x400000, 0x800000, 0xC00000, 0x1000000, 0x1400000]),
                (23, "Start Loop", "0xF9FFFFFF",
                 ["1", "2", "3", "4"],
                 [0, 0x2000000, 0x4000000, 0x6000000])]:
            var = next(v for v in vs if v.get("id") == var_id)
            assert var["name"] == var_name and var["persist"] is True
            assert var["defaultval"] == 0  # stock: Off / stage 1 / loop 1
            assert var["mask"] == mask
            assert int(var["address"], 16) == 0xFA000000
            assert [o["name"] for o in var["options"]] == opt_names
            assert [int(o["value"], 16) for o in var["options"]] == opt_values

    rbf = core / BITSTREAM
    print(f"bitstream {rbf.stat().st_size} B md5 {hashlib.md5(rbf.read_bytes()).hexdigest()}")
    if out.exists():
        out.unlink()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for p in sorted(stage.rglob("*")):
            if p.is_file():
                z.write(p, p.relative_to(stage))
    print(f"zip {out} {out.stat().st_size} B")
    return 0

if __name__ == "__main__":
    sys.exit(main(sys.argv))
