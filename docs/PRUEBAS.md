# Pruebas, verificación y flujo de trabajo

## 1. Herramientas

| Herramienta | Uso |
|---|---|
| GHDL 6.0 (`--std=08 -fsynopsys`) | simulación (en Windows: MSYS2 ucrt64, `export PATH="/c/msys64/ucrt64/bin:$PATH"`) |
| Python 3 + numpy | generación de paquetes y tablas, comparadores |
| SDCC 4.5 | compilación del menú |
| Gowin EDA 1.9.12.03 | síntesis y P&R (`gw_sh tools/check_gprj.tcl`) |
| MAME 0.289 (`tools/mame_ref/mame.exe`, no se versiona) | **referencia** de vídeo y sonido. MAME 2003 Plus aproxima paleta y estrellas: no usarlo para comparar |

## 2. Simulación del core completo

`bash sim/run_arc.sh [tiempo] [DOWNS] [DUMP_MS] [DUMP_N] [PC_TRACE] [PRESS_AT_ms]`

- Core + modelo de SD (imagen FAT32 de `sim/mkfatimg.py`) + modelo de PSRAM.
- ~2 minutos de reloj por 100 ms simulados (más con el menú pintando; Pengo tarda ~1,5 s simulados
  en llegar a su pantalla de texto).
- Arranque directo de un juego saltando el menú: `BOOT=<byte de máquina> PROG=sd/X.ARC TAG=nombre
  bash sim/run_arc.sh ...`.
- Vuelca `build/arc_<TAG>/fNNN.txt`; `python tools/dumpimg.py <volcado>` lo muestra como texto y con
  `--arc sd/X.ARC --png out.png` como imagen.
- Space Invaders: `bash sim/run_inv.sh [tiempo] [DUMP_MS] [DUMP_N] [DUMP_T0]`.

## 3. Verificación del renderizador contra MAME

Método (el mismo para cada juego nuevo):

1. Un script Lua de MAME (`tools/mame_ref/dump_*.lua`, `rand_*.lua`) vuelca la RAM del juego (real o
   aleatoria) y los píxeles que MAME dibuja.
2. Un modelo Python (`tools/jr/jrmodel.py`, `sim/cmp_gal.py`, `sim/cmp_inv.py`) reproduce el
   estado → imagen y se contrasta con MAME (0 diferencias).
3. El testbench de GHDL (`tb_pac`, `tb_gal`, `tb_jr`, `tb_inv_r`) alimenta el renderizador VHDL con el
   mismo estado y los comparadores comprueban píxel a píxel los cuatro modos de pantalla
   (`DISP=0..3`).

Comandos habituales (desde la raíz):

```
DISP=n python sim/cmp_pac.py sd/PACMAN.ARC 1500                       # Pac-Man, cuadro 1500
PM=pmem PD=tools/mame_ref/out/ms DISP=n python sim/cmp_pac.py sd/MSPACMAN.ARC 3400
DISP=n python sim/cmp_gal.py                                          # tras tb_gal -gDISP=n
bash build/jr/run_jr.sh                                               # Jr. Pac-Man (CASES, DISP)
python sim/cmp_inv.py N                                               # Space Invaders, cuadro N
bash sim/run_render.sh                                                # regresión del renderizador
```

Una regresión de renderizador se da por buena con **0 diferencias** en todos los modos tocados y 0
`OVERRUN`. Tras cambiar `arc_render.vhd` hay que repetir Pac-Man, Ms. Pac-Man, Galaxian y el juego
que se esté añadiendo (hay que volver a compilar los testbenches).

## 4. Verificación del sonido

- Galaxian: `sim/tb_snd.vhd`, `tools/cmp_snd*.py` (contra grabaciones de MAME).
- Space Invaders: `sim/tb_invsnd.vhd` + `tools/chk_invsnd.py` (la salida del motor frente a las
  muestras); grabaciones de MAME con `tools/mame_ref/snd_inv.lua`.
- Los sonidos de MAME se graban reproduciendo eventos por cuadro sobre los puertos de sonido
  (se arman los *taps* después de unos cuadros; instalados al cargar el script se descartan).

## 5. Síntesis

```
gw_sh tools/check_gprj.tcl > build/synth.log     # ~5 min
```

Salidas: `impl/pnr/ARC.fs` (bitstream), `ARC.rpt.txt` (recursos), `ARC_tr_content.html` (timing).
Anota siempre lógica, BSRAM, DSP y las frecuencias máximas. **Copia el `.fs`** antes de la siguiente
síntesis (`impl/pnr/ARC_testNN_juego.fs`); `ARC.fs` se sobrescribe.

Errores conocidos:
- `RP0006`: la lógica pasa de 8640 celdas.
- `PA2122`: BSRAM de doble puerto con read-before-write; hay que usar write-through.

## 6. Reglas de trabajo

- **Fidelidad al hardware original.** MAME 0.289 es la regla de medir, no el objetivo: se corrige a
  favor del esquema.
- **Juegos completos o descartados.** Un juego sin sonido, sin colores o con la jugabilidad rota no se
  deja a medias: se descarta y los restos van a `build/<juego>_descartado/` (así se hizo con Rally-X).
- Las ROMs y los `.ARC` no se versionan (`roms/`, `sd/`, `build/`, `impl/` están en `.gitignore`).
- Los proyectos hermanos (`pacman_arcade`, `ms-pacman_arcade`, `pengo_arcade`,
  `NEC-PCENGINE_tangnano9k`) son referencia: no se modifican.
- Haz copia (`build/<juego>/*.bak0`) de los ficheros que vas a tocar para un juego nuevo: si hay que
  descartarlo, se revierte sin tocar el resto.
- `src/core/arc_render.vhd` está en cp1252 con CRLF: editarlo con `tools/jr/patchlib.py`, no con
  editores que cambien la codificación.
