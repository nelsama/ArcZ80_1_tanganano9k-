#!/usr/bin/env bash
# Simula el core con Space Invaders (BOOT_MACHINE = 6) y vuelca la RAM de video.
# Uso: sim/run_inv.sh [tiempo=500ms] [DUMP_MS=100] [DUMP_N=5] [DUMP_T0=0] [COIN_AT] 
set -e
export PATH="/c/msys64/ucrt64/bin:$PATH"
cd "$(dirname "$0")/.."
GHDL="C:/msys64/ucrt64/bin/ghdl.exe"
B="build/sim_inv"; mkdir -p "$B" build/inv_run
rm -f build/psram_init.bin
dd if="sd/INVADERS.ARC" of=build/psram_init.bin bs=512 skip=1 count=128 2>/dev/null
F="-a --std=08 -fsynopsys --workdir=$B"
REDO=""
for s in src/core/pkg_arc.vhd src/core/T80_Pack.vhd src/core/T80_ALU.vhd src/core/T80_MCode.vhd \
         src/core/T80_Reg.vhd src/core/T80.vhd src/core/T80sed.vhd src/core/arc_mul4.vhd \
         src/core/arc_vram_addr.vhd src/core/arc_rams.vhd src/core/arc_gfxram.vhd \
         src/core/arc_audio.vhd src/core/arc_gal_snd_tab.vhd src/core/arc_gal_snd.vhd src/core/arc_stars_rom.vhd src/core/arc_debounce.vhd src/core/dac.vhd \
         src/core/arc_menu_rom.vhd src/core/arc_menu_io.vhd \
         sim/clk_arc_sim.vhd sim/psram_model.vhd src/boot/arc_prog_mem.vhd \
         src/core/arc_clocks_gowin.vhd src/core/arc_inv_ram.vhd src/core/arc_inv_snd_tab.vhd src/core/arc_inv_snd.vhd src/core/arc.vhd sim/tb_inv.vhd; do
  if [ -n "$REDO" ] || [ ! -f "$B/.done_$(basename $s)" ] || [ "$s" -nt "$B/.done_$(basename $s)" ]; then
    $GHDL $F $s && touch "$B/.done_$(basename $s)"
    REDO=1
  fi
done
$GHDL -e -O2 --std=08 -fsynopsys --workdir=$B -o $B/tb_inv.exe tb_inv
$B/tb_inv.exe --ieee-asserts=disable --max-stack-alloc=0 --stop-time=${1:-500ms} -gDUMP_MS=${2:-100} -gDUMP_N=${3:-5} -gDUMP_T0=${4:-0} ${5:+-gCOIN_AT=$5} ${6:+-gSTART_AT=$6} -gDUMP_DIR=build/inv_run
