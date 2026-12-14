#!/usr/bin/env bash
# Simula el core unificado con una SD (imagen FAT32 con los .ARC de sd/).
# Uso: sim/run_arc.sh [tiempo=2000ms] [DOWNS=0] [DUMP_MS=250] [DUMP_N=40]
#   DOWNS = numero de pulsaciones de "abajo" antes de elegir (0 = primer juego)
# Arranque directo de un juego (sin menu): BOOT=1|2 PROG=sd/PENGO.ARC bash sim/run_arc.sh ...
#   copia el programa del .ARC a build/psram_init.bin y arranca esa maquina
# TAG=nombre separa los volcados (build/arc_<TAG>/) para poder lanzar varias a la vez
# Antes: python tools/mkarc.py all ; menu/build.sh ; python sim/mkfatimg.py
set -e
export PATH="/c/msys64/ucrt64/bin:$PATH"
cd "$(dirname "$0")/.."
GHDL="C:/msys64/ucrt64/bin/ghdl.exe"
REDO=""; B="build/sim"; mkdir -p "$B" build/arc
rm -f build/psram_init.bin
if [ -n "$PROG" ]; then
  dd if="$PROG" of=build/psram_init.bin bs=512 skip=1 count=128 2>/dev/null
fi
F="-a --std=08 -fsynopsys --workdir=$B"
for s in src/core/pkg_arc.vhd src/core/T80_Pack.vhd src/core/T80_ALU.vhd src/core/T80_MCode.vhd \
         src/core/T80_Reg.vhd src/core/T80.vhd src/core/T80sed.vhd src/core/arc_mul4.vhd \
         src/core/arc_vram_addr.vhd src/core/arc_rams.vhd src/core/arc_gfxram.vhd \
         src/core/arc_audio.vhd src/core/arc_gal_snd_tab.vhd src/core/arc_gal_snd.vhd src/core/arc_stars_rom.vhd src/core/arc_debounce.vhd src/core/dac.vhd \
         src/core/arc_menu_rom.vhd src/core/arc_menu_io.vhd \
         sim/clk_arc_sim.vhd sim/psram_model.vhd src/boot/arc_prog_mem.vhd \
         src/core/arc_clocks_gowin.vhd src/core/arc_inv_ram.vhd src/core/arc_inv_snd_tab.vhd src/core/arc_inv_snd.vhd src/core/arc.vhd sim/sd_model.vhd sim/tb_arc.vhd; do
  # si algo se recompila, se recompila todo lo que viene despues (orden de dependencias)
  if [ -n "$REDO" ] || [ ! -f "$B/.done_$(basename $s)" ] || [ "$s" -nt "$B/.done_$(basename $s)" ]; then
    $GHDL $F $s && touch "$B/.done_$(basename $s)"
    REDO=1
  fi
done
$GHDL -e -O2 --std=08 -fsynopsys --workdir=$B -o $B/tb_arc.exe tb_arc
TAG=${TAG:-run}; mkdir -p build/arc_$TAG; cp $B/tb_arc.exe $B/tb_arc_$TAG.exe
$B/tb_arc_$TAG.exe --ieee-asserts=disable --max-stack-alloc=0 --stop-time=${1:-2000ms} -gDOWNS=${2:-0} -gDUMP_MS=${3:-250} -gDUMP_N=${4:-40} ${5:+-gPC_TRACE=$5} ${6:+-gPRESS_AT=$6} ${BOOT:+-gBOOT_MACHINE=$BOOT} -gDUMP_DIR=build/arc_$TAG
