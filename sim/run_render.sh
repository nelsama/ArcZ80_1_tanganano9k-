#!/bin/bash
# Pruebas del renderizador (GHDL):
#  1) regresion Pac-Man/Pengo: compara arc_render con la version anterior (sim/arc_render_old.vhd.txt)
#     con el mismo flujo de escrituras: el nuevo debe ser el viejo retrasado 1 ciclo.
#  2) Galaxian: dibuja un cuadro con datos aleatorios y lo compara con el modelo de sim/cmp_gal.py.
# Uso: bash sim/run_render.sh   (desde la raiz del proyecto; necesita sd/GALAXIAN.ARC)
set -e
export PATH="/c/msys64/ucrt64/bin:$PATH"
W=build/rt3; mkdir -p $W build/rt
PY=/c/msys64/ucrt64/bin/python
F="--std=08 -fsynopsys --workdir=$W"
cp sim/arc_render_old.vhd.txt $W/arc_render_old.vhd
ghdl -a $F src/core/arc_gfxram.vhd src/core/arc_stars_rom.vhd $W/arc_render_old.vhd src/core/arc_render.vhd sim/gfx_model.vhd sim/tb_render.vhd sim/tb_gal.vhd 2>&1 | grep -v "warning\|\^\|library ieee" || true
$PY sim/mkrand.py
ghdl -e $F -o $W/tb_render.exe tb_render && $W/tb_render.exe --ieee-asserts=disable --stop-time=60ms 2>&1 | tail -1
$PY sim/mkstim.py
$PY -c "d=open('build/rt/stim.bin','rb').read(); open('build/rt/stim.txt','w').write('\n'.join('%02x'%b for b in d)+'\n')"
$PY sim/mkgfx.py
ghdl -e $F -o $W/tb_gal.exe tb_gal && $W/tb_gal.exe --ieee-asserts=disable --stop-time=100ms 2>&1 | tail -1
$PY sim/cmp_gal.py
