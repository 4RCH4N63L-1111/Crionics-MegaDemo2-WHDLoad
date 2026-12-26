# MegaDemo 2 (Crionics, 1990) – WHDLoad install

A [WHDLoad](https://www.whdload.de) install of **MegaDemo 2** by Crionics, the
Amiga megademo that, as its menu says, was made at the Silents / Red Sector copy
party on 29 June 1990. It has a menu ("loader intro") and three parts: the
**Noia Demo**, **Pigs in Space** and the **Madonna end demo**. This install runs
the floppy-only demo from hard disk and fixes the bugs that stopped it working
on anything faster than a 68000.

[![The Madonna end demo running under WHDLoad: Madonna walking through the city](media/madonna.gif)](https://www.youtube.com/watch?v=NBt0Z0ubEDE)

*The Madonna end demo running from this install in FS-UAE (A1200, 68020).
Click the clip to watch the whole demo with sound on YouTube (RetroDemoScene,
"Crionics - Megademo 2 - Amiga Demo (50 FPS)").*

## Installing

You need the original MegaDemo 2 disk, or an ADF image of it; it is not
included here.

1. **Download** [MegaDemo2-Install.lha](https://github.com/4RCH4N63L-1111/Crionics-MegaDemo2-WHDLoad/raw/main/dist/MegaDemo2-Install.lha)
   (7 KB) and copy it to your Amiga.
2. **Unpack** it, for example in a Shell:

   ```
   lha x MegaDemo2-Install.lha RAM:
   ```

   This creates the drawer `MegaDemo2-Install`, with its own icon, holding the
   installer, the slave, the demo icon and the ReadMe.
3. **Start the installer**: open the `MegaDemo2-Install` drawer and double-click
   **Install**. Choose where the demo should go; a drawer called `MegaDemo2` is
   created there.
4. **Insert the original disk** when the installer asks which source to use: pick
   *Original floppy disk in DF0:*, put the disk into DF0: and continue. DIC (from
   the WHDLoad package) copies the whole disk to the file `disk.1`. Workbench
   shows the disk as `DF0:????` or *NDOS*, which is normal: the demo uses its own
   track loader and the disk has no AmigaDOS filesystem.
5. **Run the demo** by opening the new `MegaDemo2` drawer and double-clicking the
   `MegaDemo2` icon. Press **F10** to quit back to Workbench (see
   [Quitting the demo](#quitting-the-demo)).

Already have the disk as an ADF image (901120 bytes, not DMS)? Pick *ADF disk image
file* in step 4 instead and select the file. A file of any other size is refused.

Requirements:

- WHDLoad 10 or newer, with DIC, in `C:` or the path
- Installer 43.3 or newer
- Kickstart 2.0 or newer (needed by WHDLoad)
- 512K chip memory plus at least 512K of other memory (a trapdoor slow-RAM
  expansion, as in a standard 1 MB A500, or fast RAM), or 1 MB chip memory;
  a bare 512K Amiga is not enough
- any CPU from 68000 to 68060, OCS, ECS or AGA

## Using the demo

In the menu, pick a part with the mouse and start it with the left mouse button.
Each part returns to the menu with the left mouse button, as on the original. The
last scene of the Noia Demo (the rotating squares) loops until you press the
button; the original ends the same way.

## Quitting the demo

Press **F10** to quit the demo and return to Workbench. The slave keeps the
keyboard interrupt on in the menu and in every part, so the key is always read
(tested from the menu on the 68000, 68020 and 68060).

## What the slave changes

Loading:

- the menu and the three parts load from `disk.1` instead of the demo's own MFM
  track loader
- the keyboard interrupt stays on, so the quit key works on every CPU
- each load waits a few frames, because the menu expects a slow floppy: with
  instant loading it drew its last frames into the freshly loaded Noia Demo,
  which then crashed on a 68000

Fast CPU fixes (the original only works properly on a 68000; on an A1200 with
Kickstart 3.1 the original disk does not even start):

- the menu's line clipper rewrote the address of a jump just before executing
  it: 68020 and later CPUs jumped to the old address and crashed
- main loops synchronised to a raster line compared only its low 8 bits, so on
  fast CPUs they ran twice per frame and the effects sped up. Every main loop
  now runs exactly once per frame on every CPU (measured in all three parts)
- Noia Demo: the CPU started blits while the copper was still using the blitter:
  on fast CPUs this corrupted memory and the cube scene went black
- Noia Demo: a copper wait right after the copper's own blits could go through
  too early, which doubled the rainbow bar in the balls scene and showed the
  cube scene mirrored (brown "slabs"). A second copper wait in front of it keeps
  the timing fixed
- Pigs in Space: the line drawer built the address of a line's first pixel with
  garbage in the top byte, which a 68000 ignores: on 68040/68060 WHDLoad's memory
  protection stopped the demo, on 68020/68030 the pixel went astray
- the music players set a channel's volume with a byte write that only works on
  68000–68030 (silent channels on 68040/68060), and paused between stopping and
  restarting a channel with delay loops that are far too short on fast CPUs:
  they are now timed by the beam
- two starfields took each star's position from the beam position: on fast CPUs
  the stars started in diagonal lines. Fast CPUs now get a value like the 68000
  would read
- interrupts are held off while WHDLoad loads a part (on a 68030 the menu's
  interrupt code could lock up during the load)
- the caches are switched off, as the parts modify their own code

AGA: the Noia Demo bobs scene started its display fetch one step later than it
needs to, which is harmless on OCS/ECS but made AGA fetch the first bitplane
wrongly (blue lines). The OCS picture is pixel-identical.

Every patch is documented in the header of
[`src/MegaDemo2.asm`](src/MegaDemo2.asm).

## Tested

FS-UAE with WHDLoad 20.1 and real blitter timing:

| Machine | CPU | Kickstart | Memory | Result |
|---|---|---|---|---|
| A500 | 68000 | 2.04 | 1 MB chip + 2 MB fast | all three parts, back to the menu; F10 quits |
| A500, AGA chipset | 68000 | 2.04 | 2 MB chip + 2 MB fast | menu and Noia Demo |
| A500 | 68000 | 2.04 | 512K chip + 512K slow | menu and Noia Demo, with and without `PRELOAD` |
| A500 | 68000 | 2.04 | 1 MB chip only | menu and Noia Demo, without `PRELOAD` |
| A1200 | 68020 | 3.1 | 2 MB chip + 8 MB fast | all three parts; F10 quits |
| A1200 | 68020 | 3.1 | 2 MB chip only | menu and Noia Demo, without `PRELOAD` |
| A1200 (cycle exact, two clock speeds) | 68030 | 3.1 | 2 MB chip + 8 MB fast | all three parts |
| A1200 | 68040, 68060 | 3.1 | 2 MB chip + 8 MB fast | all three parts; menu and Noia Demo also without `PRELOAD`; F10 quits (68060) |

Speed was logged on every CPU: every main loop of every part runs once per frame.
The Madonna end demo runs exactly the same number of frames on all of them. On
the 68000 alone, a few busy scenes now and then take two frames for one picture
(up to about 3% of the frames in one Noia Demo scene, 5 times in all of Pigs in
Space), because the A500 runs out of time there. The original disk on an A500
(68000, Kickstart 1.3) was used as the reference, including the end of the Noia
Demo.

The whole installation was also run under emulation on Workbench 3.1 (A1200,
Kickstart 3.1, Installer 43.3, LhA 2.15, WHDLoad 19.1), following the steps
above: the archive unpacks with its icons, the floppy route (DIC) and the ADF
route both produce a `disk.1` identical to the original disk, a file of the wrong
size is refused, installing over an earlier install asks before replacing it, and
the demo starts from its icon and returns to Workbench with **F10**.

## Building

The slave is assembled with [`tools/asm68k.py`](tools/asm68k.py), a small
assembler for the instructions it uses, against `whdload.i` from the WHDLoad
developer package:

```sh
WHDINC=/path/to/WHDLoad/Include/whdload.i ./build.sh
```

`build.sh` also writes the three icons with `tools/mkicon.py` and the archive
with `tools/mklha.py` (an LHA writer: `-lh5-` compression, level 1 headers, as
Amiga LhA reads them). The assembler stops with `file: line N: message` on
anything it does not support, and `build.sh` stops with it.

## Tools

| File | Purpose |
|---|---|
| `tools/undms.py` | DMS to ADF converter |
| `tools/unbk.py` | ByteKiller decruncher, as used by the demo's parts |
| `tools/dis68k.py` | 68000 disassembler using the system Capstone library |
| `tools/asm68k.py` | assembler for the slave |
| `tools/mkicon.py` | Workbench 1.3-style icon writer |
| `tools/mklha.py` | LHA archive writer (`-lh5-`), used for the release archive |
| `test/run.sh` | runs FS-UAE and takes screenshots on a private headless sway output |
| `test/sway.sh` | starts that headless sway compositor |
| `test/mkslave.sh` | builds a test slave with extra definitions (pick a menu row, speed logs, memory dumps) |
| `test/rwlog.py` | summarises a speed log: passes per frame for every raster wait |
| `test/click.asm` | small Amiga tool that sends mouse clicks and keys through input.device, used to drive Workbench and the installer in emulation |

## Credits

MegaDemo 2 is by Crionics. WHDLoad is by Bert Jahn (Wepl). This install is by
4RCH4N63L-1111.
