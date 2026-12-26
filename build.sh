#!/bin/sh
# Assemble the slave, write the icons and pack dist/MegaDemo2-Install.lha.
# Uses tools/asm68k.py (own assembler for the slave's instruction subset) and
# whdload.i from the WHDLoad developer package (dl/whd/WHDLoad_dev).
set -e
cd "$(dirname "$0")"
INC=${WHDINC:-dl/whd/WHDLoad_dev/WHDLoad/Include/whdload.i}
mkdir -p dist/MegaDemo2-Install test/hd/MegaDemo2
python3 -I tools/asm68k.py src/MegaDemo2.asm "$INC" dist/MegaDemo2-Install/MegaDemo2.slave
python3 -I tools/mkicon.py dist/MegaDemo2-Install/MegaDemo2.info WHDLoad SLAVE=MegaDemo2.slave PRELOAD
python3 -I tools/mkicon.py dist/MegaDemo2-Install/Install.info C:Installer APPNAME=MegaDemo2 MINUSER=AVERAGE
python3 -I tools/mkicon.py --drawer dist/MegaDemo2-Install.info
cp dist/MegaDemo2-Install/MegaDemo2.slave test/hd/MegaDemo2/
D=dist/MegaDemo2-Install
python3 -I tools/mklha.py dist/MegaDemo2-Install.lha dist dist/MegaDemo2-Install.info $D/Install $D/Install.info $D/MegaDemo2.info $D/MegaDemo2.slave $D/ReadMe
ls -l dist dist/MegaDemo2-Install
