#!/usr/bin/env bash
# menu/build.sh : menu.c -> menu/build/menu.bin y src/core/arc_menu_rom.vhd (SDCC)
set -euo pipefail
cd "$(dirname "$0")"
SDCC=${SDCC:-"/c/Program Files/SDCC/bin"}; PY=${PY:-/c/msys64/ucrt64/bin/python}
mkdir -p build; cd build
"$SDCC/sdasz80" -plosgff -o crt0.rel ../crt0.s
"$SDCC/sdcc" -mz80 --std-sdcc11 --opt-code-size -c -o menu.rel ../menu.c
"$SDCC/sdcc" -mz80 --no-std-crt0 --code-loc 0x0100 --data-loc 0x8800 -o menu.ihx crt0.rel menu.rel
"$SDCC/makebin" -s 8192 menu.ihx menu.bin 2>/dev/null || "$SDCC/makebin" menu.ihx menu.bin
ls -l menu.bin
grep -E "^ *(_CODE|_DATA|_HEADER)" menu.map | head
$PY ../../tools/mkmenurom.py menu.bin
