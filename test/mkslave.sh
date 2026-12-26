#!/bin/sh
# test/mkslave.sh "DEFS" : build test/hd/MegaDemo2/MegaDemo2.slave with extra
# definitions, e.g. "SELECT = 1" (menu row) or "SELECT = 0\nDEBUG = 1"
cd "$(dirname "$0")/.."
T=${TMPDIR:-/tmp}/md2slave.asm
{ printf "$1\n"; cat src/MegaDemo2.asm; } > "$T"
python3 -I tools/asm68k.py "$T" dl/whd/WHDLoad_dev/WHDLoad/Include/whdload.i test/hd/MegaDemo2/MegaDemo2.slave
