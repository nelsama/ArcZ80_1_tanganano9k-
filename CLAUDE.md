# Placa de arcades en Tang Nano 9K (Pac-Man, Ms. Pac-Man, Pengo + menú SD)

El usuario escribe en español: responder en español. Este archivo es la
especificación y el estado del trabajo; si algo resulta falso al verificarlo,
corregirlo aquí.

## 1. Qué es

Un solo bitstream para la Sipeed Tang Nano 9K (GW1NR-LV9QN88PC6/I5) con un menú
que carga juegos desde la SD (FAT32, modo SPI) y los ejecuta. Reúne tres
proyectos hermanos, que siguen intactos como referencia funcional (cada uno
**funciona y está probado en la placa**):

| Proyecto | Qué aporta |
|---|---|
| `D:\Proyectos\pacman_arcade` | core Pac-Man de MikeJ (T80, renderizador ROT90, HDMI, WSG) |
| `D:\Proyectos\ms-pacman_arcade` | Ms. Pac-Man = Pac-Man + placa auxiliar (descifrado y parches en `rom2vhd.py`) |
| `D:\Proyectos\pengo_arcade` | Pengo: ROM de 32 KB en PSRAM (dos vistas M1/datos), bancos de gráficos |
| `D:\Proyectos\NEC-PCENGINE_tangnano9k` | referencia del menú: SD por SPI, FAT32, carga a PSRAM |

Base de código: `pengo_arcade` (es el superconjunto), con los prefijos `pengo`→`arc`.

## 2. Arquitectura

- **Una CPU** (T80, `src/core/arc.vhd`) y cuatro "máquinas" que se eligen en marcha
  (`machine`, 2 bits, registro dentro de `arc.vhd`):

  | machine | Mapa |
  |---|---|
  | 0 menú | ROM de BSRAM (8 KB, `arc_menu_rom`) en 0x0000; RAM de vídeo/trabajo y E/S como Pengo (0x8000-0x90FF); periféricos del menú en 0xC000-0xC00F |
  | 1 pacman (Pac-Man y Ms. Pac-Man) | ROM en PSRAM con A14=0 (A15 elige la mitad alta de Ms. Pac-Man); RAM 0x4000, E/S 0x5000; IM 2 con el vector de `OUT (0),A` |
  | 2 pengo | ROM en PSRAM con A15=0, vista de opcodes/datos por M1; RAM 0x8000, E/S 0x9000; IM 1, INTA=0xFF; latch 0x9040 con bancos |

  La máquina vuelve a 0 con S1 (reset), con S2 mantenido ~0,7 s (`I_TO_MENU`) o
  cuando el menú escribe en el puerto de lanzamiento. Al cambiar de máquina la CPU
  queda en reset 128 ciclos de `clk` (`soft_rst`).
- **Vídeo**: sin framebuffer. El core exporta cada escritura de la CPU (espía `O_SNP_*`);
  `arc_render.vhd` mantiene su copia y dibuja ya girado a 720x480 a 27 MHz. Es el de
  Pengo: con los bancos a 0 (forzados en `arc.vhd` si no es Pengo) dibuja Pac-Man y
  el menú igual. Sin los 16/32 colores de Pac-Man distintos: la paleta es de RAM.
- **PROMs en RAM** (`arc_gfxram.vhd`: `ARC_ROM_LUT` 256 B, `ARC_ROM_PAL` 32 B, ondas `WAVE` 256 B), escritas por el bus
  `ld_*` (`ld_tgt` = 3). **Los gráficos de tiles y sprites ya NO están en BSRAM** (ver 3e): se leen de la PSRAM.
- **Programa en la PSRAM** (`src/boot/arc_prog_mem.vhd`, derivada de `pengo_prog_mem`):
  64 KB, caché de una palabra por vista, controlador zf3 a 47,25 MHz. `rom_a` lo
  calcula el core: Pengo `{M1_n, A14..A0}`, Pac-Man `{1, A15, A13..A0}`. Escritura
  por `pw_t` (toggle) desde el menú; invalida la caché.
- **Menú**: `menu/menu.c` (SDCC, Z80), ROM de 8 KB generada en `src/core/arc_menu_rom.vhd`
  por `menu/build.sh` + `tools/mkmenurom.py`. Usa `arc_menu_io.vhd` (SPI, DMA SD→destino
  de 512 B, escritura directa, lanzamiento, botones). **Usa el tile = ASCII** y el
  tilemap de Pac-Man (`cell(sx,sy)` en menu.c y `tools/dumpimg.py`). La fuente 5x7 va
  en la ROM del menú y se expande a tiles al arrancar (`init_gfx`).
- **Paquete .ARC** (`tools/mkarc.py`, formato ARC3, 195 sectores; ver 3e) = cabecera (magia `ARC3`, máquina,
  título) + 128 de programa (64 KB listos para la PSRAM) + 64 de gráficos (4 tablas de 8 KB) +
  1 (lookup 256 B + ondas 256 B) + 1 (paleta). Todo el descifrado (Ms. Pac-Man, Sega
  315-5010) se hace en el PC; el FPGA no descifra. El menú lista los `.ARC` y las carpetas de la
  SD (nombre 8.3, hasta 4 niveles, entrada `..` para subir; el título sale de la cabecera).
  Simulado con `SUBDIR=1 python sim/mkfatimg.py` (juegos dentro de `JUEGOS`).

## 3. Estado (2026-12-11)

Hecho y verificado:
- Síntesis + P&R con Gowin: lógica 43 %, **BSRAM 24/26**, rPLL 2/2, 0 violaciones de timing
  (clk_core Fmax 46,7 MHz sobre 23,6; clk_mem 75; clk_pix 35,6).
- `mkarc.py` genera los tres paquetes; el programa de Pengo coincide con
  `pengo_prog.bin` (CRC F7D49E06).
- Menú compilado (≈4,3 KB de código + 1 KB de RAM) y simulado en GHDL con modelo de SD
  (ver sección 5; resultados concretos abajo).

- Simulación completa (menú → PENGO + fire → carga de 163 sectores → `machine` = 2) llega a
  ejecutar Pengo; Pengo en arranque directo (BOOT=2) pinta "1P 0 HI 20000 2P 0"; Pac-Man y
  Ms. Pac-Man arrancan (machine 1, VRAM llena en el test inicial) pero no se simuló hasta el
  attract (muy lento). La pantalla del menú sigue en VRAM tras el lanzamiento hasta que el
  juego la borra.

**NO probado en la placa.** Pendientes y riesgos, por orden:
1. Probar en la placa SD, menú, carga y cada juego. Las rutas SD→PSRAM y PSRAM→Z80
   son nuevas (la PSRAM y el Z80 sí estaban validados en `pengo_arcade`).
2. Pac-Man/Ms. Pac-Man ejecutados desde la PSRAM (antes iban en BSRAM): comprobar 0 estados
   de espera como en Pengo (misma temporización: la ROM se pide al cambiar la dirección).
3. Ms. Pac-Man usa el overlay fijo (parche del checksum 0x301A); no se implementa el
   conmutador real.
4. Los colores: la paleta de Pac-Man usa 16 entradas (`pal` = 7F duplicada).
5. Sin sonido en el menú; el sonido de los juegos usa los mismos pines 76/77.

## 3b. Entradas y audio HDMI (2026-12-11)

- Botones: joystick pin 29 = fire (empujar en Pengo; fuego en el menú), **pin 35 = start 1**,
  pin 85 (`btn_start1`) = **insert coin**, pin 86 (`btn_credit`) = **volver al menú** (antirrebote ~5 ms),
  S2 mantenido ~0,7 s también vuelve al menú, S1 = reset.
- HDMI con audio de 48 kHz copiado de NEC-PCENGINE (`hdmi_tx`, `hdmi_phy`, `hdmi_audio` en
  `src/gowin/hdmi/`; reemplazan a `hdmi_module`/`hdmi_impl`, que ya no están en el .gprj). La muestra
  de 8 bits del WSG (`O_AUDIO8` de `arc.vhd`) pasa por `arc_hdmi_pcm.vhd` (quita la continua, satura).
  `arc_render` exporta `out_h/out_v` (3 ciclos tras h/v) para `hdmi_tx`, y el VSYNC cambia en el
  flanco de HSYNC (CEA-861). El audio analógico de los pines 76/77 sigue. Lógica 51 %, 0 violaciones.
  **Sin probar en la placa** (ni el audio ni los botones).

- Paquetes **ARC2** (`tools/mkarc2.py`): ROMs en bruto (zips de MAME 2003 Plus) de juegos de familias aún
  no implementadas (galaxian, frogger, amidar, dkong, dkongjr, mario, invaders, mrdo, cclimber, pooyan,
  timeplt) para tenerlas ya en la SD. El menú las ignora (magia `ARC2` y tamaño < 163 sectores). IDs de
  familia provisionales. Variantes ya adaptadas a máquinas 1/2 (ARC1): puckman, hangly, pacmod, pengoa,
  pacmanjp, crush, mspacatk, pacplus (este último con programa idéntico al de Pac-Man: ROM sospechosa).

## 3c. Máquina 3: Galaxian (2026-12-11, sin probar en la placa)

- `machine = "11"` (`is_gal` en `arc.vhd`). Z80 a 3,072 MHz como las otras. Mapa: ROM 0x0000-0x3FFF (PSRAM,
  misma vista que Pac-Man), RAM 0x4000-0x47FF, video 0x5000-0x53FF, objetos 0x5800-0x58FF, E/S 0x6000-0x7FFF
  (lecturas 6000 IN0, 6800 IN1, 7000 DSW0; 0x7001 habilita la NMI de vblank, que `p_nmi` genera).
  Para reutilizar `ARC_RAMS` (4 x 1 KB) la dirección se remapea en `p_ab_mux_comb`: video -> 0x000, objetos
  -> 0x400 (RAM de color), trabajo 2 KB -> 0x800-0xFFF. La RAM sólo se selecciona con A13 = 0.
- `arc_render` con `gal_mode`: tiles 32x32 con scroll Y y color por columna (RAM de objetos 0x00-0x3F),
  8 sprites (0x40-0x5F: Y, código/flip, color, X; X+1, Y = 240 - Y, los 3 primeros +1; clip x >= 17),
  8 balas (0x60-0x7F: 4 pixeles a la izquierda de 255-X, la 7 amarilla). La fórmulas vienen del
  vidhrdw/galaxian de MAME 2003 Plus. Sin estrellas (pendiente) ni sonido. La tubería de tiles ganó una etapa
  (`p_a`) y el buffer de columna es de 6 bits (bit 5 = bala); LUT de 5 bits (bit 4 = mitad de la paleta).
  `tools/galimg.py volcado.txt sd/GALAXIAN.ARC out.png` dibuja un volcado de la simulación como lo haría el HW.
- `python tools/mkarc.py galaxian` convierte 1h/1k al formato 2bpp del renderizador (tiles 256, sprites 64).
- Pruebas del renderizador: `bash sim/run_render.sh` (1: Pac-Man/Pengo idénticos al renderizador anterior, 546 219 px,
  0 diferencias; 2: Galaxian en VHDL = modelo Python `sim/cmp_gal.py`, 345 600 px, 0 diferencias).
- **Verificación contra MAME 0.289** (`tools/mame_ref/`, ejecutable descargado del release oficial, no se versiona;
  `dump_gal.lua`, `rand_gal.lua`, `snd_gal.lua`, `cmp_mame.py`). Se escribe RAM de vídeo aleatoria en MAME, se
  vuelcan sus píxeles y se compara con el modelo del renderizador: tiles, sprites y balas **17 893 px, 0 diferencias**
  (paleta de Galaxian = pesos 29/62/133 y 69/148, red con 470 Ω a masa; `gal_rgb` en `arc_render.vhd`). Estrellas:
  algoritmo de `stars_init` de MAME 0.289 (LFSR 17 bits, periodo 2^17-1, índice y*512+x, color de bits 3..8, enable
  `(sr & 0x1fe01) == 0x1fe00`; `tools/genstars.py` -> `arc_stars_rom.vhd`, 252 estrellas visibles); posición y color
  coinciden con MAME (75 de 75). Colores de estrella {0,194,214,255}, R=bits 5,4; G=3,2; B=1,0.
  **No usar MAME 2003 Plus como referencia**: aproxima paleta y estrellas.
- **Estrellas** (hechas): `scrollpos` (17 bits, módulo 2^17-1) sube 1 por cuadro (h=700, v=0), a 0 si están apagadas;
  `B_STAR` recorre la tabla antes de balas y sprites; `sbuf` es de 12 bits (11:6 = color de estrella). Se encienden con
  una escritura a 0x7004 (espía en `arc.vhd`, evento 0xFF0). La fase respecto al barrido (origen al encender) no se
  reproduce: en la placa depende del instante exacto del barrido.
- **Sonido** (hecho, `src/core/arc_gal_snd.vhd` + `arc_gal_snd_tab.vhd` generado por `tools/galsnd_tables.py`
  desde `sndhrdw/galaxian_sndhrdw.c` de MAME 2003 Plus): tono (0x7800 pitch, 0x6806/7 volumen, onda de 16 pasos),
  3 voces de fondo (0x6800-2; LFO de 0x6004-7 en diente de sierra 185 a 93), ruido (0x6803, LFSR a 6,144 MHz,
  decae al soltar) y disparo (0x6805; NE555 modulado por el ruido con envolvente de tablas del modelo de MAME).
  Sale por `audio` en `arc.vhd` (mux con el WSG según `is_gal`) hacia el DAC de los pines 76/77 y HDMI.
  Probado sólo en simulación (`sim/tb_snd.vhd`). **Basado en el modelo de MAME 2003 Plus, que NO coincide con el
  modelo discreto de MAME 0.289 (galaxian_a.cpp, hecho desde esquemáticos)**: misma fundamental del tono (750 Hz) pero
  distinta forma de onda; el disparo (C28 con R47 2,2k, tau 0,1 s), el ruido (pasabanda) y el fondo (VCO 555 con DAC)
  son otros circuitos. Pendiente rehacerlo según galaxian_a.cpp o el esquemático. El nivel relativo entre canales sigue los volúmenes de MAME; ganancia global 1/190 (ajustable en
  `m_mul`).
- Resultado de síntesis (antes del menú de config): lógica 72 %, **BSRAM 26/26 (lleno)**, 0 violaciones (clk_core Fmax 35,3 MHz, clk_pix 34,3).
- Pendiente: flip de pantalla (cocktail; el DIP fijo lo deja en vertical), probar todo en la placa.

## 3d. Reloj, sprites, sonido y menú de configuración (2026-12-11)

- **Reloj**: rPLL `clk_arc.vhd` IDIV 5, FBDIV 10, ODIV 16 -> 49,5 MHz (PSRAM, `FREQ` de `arc_prog_mem`) y 24,75 MHz de core
  (placa real 24,576; antes 23,625 = -4 %). SDC y constantes NCO del sonido de Galaxian recalculadas.
- **Sprites**: `SXC = 272` (MAME 0.289: `sx = 272 - X`). Con 273 coincidía con el core original de MikeJ pero se veía 1 px bajo
  en Ms. Pac-Man; los dos orígenes difieren 1 px y se eligió 272. Copia de seguridad: `build/arc_render.vhd.bak3`.
- **Escalado**: x1,5 vecino más cercano => un pixel fuente ocupa 1 o 2 de pantalla (explica "medio pixel" distinto entre juegos).
- **Sonido Galaxian** (`arc_gal_snd.vhd`) rehecho según esquema/`galaxian_a.cpp` de MAME 0.289; vs MAME: tono igual, hit/fire/fondo
  a +-8 %; el fondo tiene más energía en 20-100 Hz que MAME (sin resolver); fire sin verificar contra placa real.
- **Menú de configuración** (entrada "* CONFIGURATION *" al final de la lista): pantalla (0 = x1,5 vertical, 1 = 1:1, 2/3 = x2 girado
  para monitor vertical, 576x448, sentidos opuestos), volumen (100/50/25/mute), DIP por placa (Pac-Man: vidas/bonus/moneda/dificultad/nombres;
  Pengo: vidas/bonus/dificultad/demo/moneda; Galaxian: vidas/bonus/moneda), SAVE a `ARCCFG.BIN` en la raíz de la SD
  (512 B: 'ACFG', versión 1, 7 bytes de cfg; `sd/ARCCFG.BIN` trae los valores por defecto). Registros en `arc_menu_io`
  (0xC008 disp, 0xC009 DIP A, 0xC00C DIP B, 0xC00D volumen). DIP Galaxian DSW0 por defecto 0x04.
- `arc_render`: modos 2/3 usan un constructor de sprites/balas/estrellas **por filas** (buffer `sbuf` de 1024 entradas, `rowm`),
  modos 0/1 por columnas. Verificado: `DISP=n python sim/cmp_pac.py sd/PACMAN.ARC 1500` (y MSPACMAN con `PD=tools/mame_ref/out/ms`, 3400)
  y `DISP=n python sim/cmp_gal.py` (tras `tb_gal -gDISP=n`): 0 diferencias en los 4 modos.
- **Sonido de Galaxian refactorizado (2026-12-12)**: `arc_gal_snd.vhd` ahora tiene ruta rápida (1,536 MHz: contadores, 555 del fondo y del disparo,
  filtros de salida) y ruta lenta a 48 kHz con **un solo multiplicador (DSP) compartido** (10 operaciones de 3 ciclos: C21, C25, C28 y el filtro de
  estado variable del golpe). Ganancias de VOL y de la mezcla se aplican a la entrada de los filtros (lineal), no se multiplica a 1,5 MHz.
  Coste: 2129 -> 1692 celdas (LUT+ALU) y DSP 10 -> ~4; lógica total 96 % -> 88 %. Referencia dorada: `sim/arc_gal_snd_ref.vhd` (módulo anterior).
  Verificación: `sim/tb_snd_cmp.vhd -gSC=0..5` + `python tools/cmp_snd_new.py` (tono/fondo/golpe/reposo: dif rms < 0,4 %; disparo y mezcla son caóticos
  muestra a muestra, pero envolvente, centroide y planitud coinciden <2 %) y `tools/cmp_snd2.py` contra MAME (igual que antes). Síntesis aislada del
  módulo en 6 s: `build/synsnd/` (create_project + run syn; `count.py` cuenta celdas del .vg).
  Perfil (por qué aún pesa): fondo+LFO ~450, 4 bloques lentos ~250 c/u con sus consumidores; el 8035 de Donkey Kong seguiría sin caber del todo.
- Corrección del disparo (2026-12-12): `pr28c(41-8 downto 10-8)` saturaba el control del 555 (tono fijo 4 kHz); ahora coincide con MAME en nivel y espectro.
  Filtro paso bajo de 2 polos (~15 kHz) antes de decimar (el tono ultrasónico con pitch 0xFF se oía como pitido).
- Pendiente: Galaxian start 2 sin mapear, cocktail/flip, estrellas con fase del barrido no reproducible, todo sin probar en placa.

## 3e. Gráficos de tiles y sprites en la PSRAM (2026-12-12)

Los 16 KB de ROM de gráficos (8 BSRAM) pasaron a la PSRAM. La PSRAM sólo lee palabras de 16 bits (~13 ciclos de clk_mem
= 0,26 us), así que `arc_render` **prelee por línea** y los gráficos se guardan ya reordenados por el PC
(`tools/gfxconv.py`, pixeles de 2 bits ya decodificados; la inversa `arc_gfx`/`old_roms` sirve para las herramientas):
- Páginas de la PSRAM (dirección de byte `{página(18:16), 12 bits de palabra, 0}`; el menú escribe la página en el puerto
  0xC00E, `PAGE`): 0 programa (64 KB), 1 tiles por columna `(banco, código, x)` -> 1 palabra con los 8 pixeles y, 2 tiles por
  fila `(banco, código, y)` -> 8 pixeles x, 3 sprites por columna `(banco, código, x)` -> 2 palabras (16 pixeles y),
  4 sprites por fila, 5/6 fuente del menú (columna/fila; el renderizador las usa cuando `spr_en = 0`, así no se pisan al cargar un juego).
- Modos 0/1 (la línea HDMI es una columna nativa): una palabra por tile de la columna (28, Galaxian 29 con scroll); modos
  2/3 (línea = fila nativa): una palabra por tile de la fila (36, Galaxian 32). Se leen durante la línea anterior en un
  buffer doble `tbuf` (128x16, `tbk` = banco que se escribe); `p_tf` (prelectura) comparte con el constructor de sprites el
  motor `p_gfx` (una lectura a la vez, petición/ack por toggle entre `clk_pix` y `clk_mem`; el constructor espera a que
  `p_tf` termine). Si el tile es igual al del hueco anterior no se vuelve a pedir. Sprites: sólo se lee (2 palabras)
  el sprite que toca la columna/fila (`B_SCHK`, `B_SF0/1`), y el bucle de pixeles saca los pixeles del registro `sw`.
- `arc_prog_mem`: puerto `gfx_*` (toggles asíncronos); la CPU tiene prioridad (un acceso no se interrumpe); la CPU se
  detiene con `rom_wait_l` si le toca esperar. Modelo de la PSRAM con 512 KB (`ABITS=19`) y volcado `psram_dump`.
- Presupuesto por línea: 858 ciclos de clk_pix. Peor caso estimado ~800 (36 tiles distintos + 6 sprites sobre la misma
  línea + lecturas de la CPU): puede desbordar `B_IDLE` en `h = 0` y esa línea no se actualiza (aserciones `OVERRUN` en sim).
- Pruebas: `tb_pac`/`tb_gal`/`tb_render` con `sim/gfx_model.vhd` (latencia `LAT`, `JIT`; `sim/mkgfx.py`, `sim/mkrand.py` crean
  `build/rt/gfx.txt`); `sim/tb_rp.vhd` = renderizador + `arc_prog_mem` real + modelo de PSRAM + CPU de mentira
  (`TBX=tb_rp TBDIR=build/rt5`, `sim/mkpsram.py`); `tools/chk_psram.py` comprueba el volcado de la PSRAM tras cargar un juego
  (páginas 0-6). Formato ARC3: sectores 1-128 programa, 129-192 gráficos (páginas 1-4), 193 lookup+ondas, 194 paleta;
  el menú sólo acepta `ARC3` de >= 195 sectores (los ARC1 viejos no se listan; regenerar con `mkarc.py`).

## 4. Juegos futuros (misma plataforma)

Cualquier juego Namco Pac-Man/Pengo-like con Z80 y tilemap 36x28 cabe sin tocar el
bitstream si su mapa de memoria es uno de los dos ya soportados. Para otros:
1. En `tools/mkarc.py`: función `build_<juego>` que devuelva
   `(maquina, titulo, prog64k, tiles8k, sprites8k, lut256, wave256, pal32)` y entrada en `GAMES`.
2. Si el mapa de memoria o las E/S son distintos: nueva máquina (valor 3 de `machine`;
   hoy "11" no es válido) en `arc.vhd`: decodificación (`p_mem_decode_comb`, `p_io_decode_comb`),
   `rom_sel/rom_a/rom_view`, entradas (`p_input_registers`) y, si hace falta, gráficos nuevos en
   `arc_render.vhd`. El menú ya ordena por máquina el valor de lanzamiento (`LAUNCH = gmach[sel]`,
   solo acepta 1 y 2 en `scan_games`: ampliar).
3. Presupuesto: BSRAM 24/26, lógica 43 %. Queda poco BSRAM; ahorros posibles: menú de 8 KB
   a 6 KB, sprites/tiles de Pac-Man usan solo 4 KB de 8.

## 5. Herramientas y comandos

- `python tools/mkarc.py all` (ROMs de `roms/`, no se versionan) → `sd/*.ARC`.
- `bash menu/build.sh` → compila el menú (SDCC en `C:\Program Files\SDCC\bin`) y regenera
  `src/core/arc_menu_rom.vhd`. **Hay que ejecutarlo antes de sintetizar si cambia `menu.c`.**
- `gw_sh tools/check_gprj.tcl` (Gowin 1.9.12.03, `C:\Gowin\...\IDE\bin\gw_sh.exe`) → `impl/pnr/ARC.fs`.
  Si hay que añadir ficheros VHDL: lista en `ARC.gprj`.
- `python sim/mkfatimg.py` → `build/sd.img` (FAT32 de prueba con los `.ARC`).
- `bash sim/run_arc.sh [tiempo] [DOWNS] [DUMP_MS] [DUMP_N] [PC_TRACE] [PRESS_AT_ms]`: core +
  SD + PSRAM modelados. ~2 min de reloj por 100 ms simulados (más con el menú pintando).
  Vuelca `build/arc/fNNN.txt`; `python tools/dumpimg.py <volcado> [--arc sd/X.ARC --png out.png]`.
- Python: el de msys (`/c/msys64/ucrt64/bin/python`); `python` a secas no está en el PATH de bash.
- GHDL 6.0 de esta máquina no resuelve nombres externos de VHDL-2008 (`<< >>`): los testbenches
  sacan lo que necesiten por puertos (`O_DBG_*` en `arc.vhd`, sin conectar en el top).

## 6. Lecciones heredadas (no romper)

- `T80sed` con `cpu_ena` = 1 de cada 8 ciclos de `clk`; todo lo que lee o escribe la CPU va
  con `ena_6`. El SDC tiene restricciones multiciclo para `u_core/u_cpu/*`.
- El renderizador depende de `clk_core` y `clk_pix`; la PSRAM de `clk_mem` (47,25 MHz,
  sincrónico 2:1 con `clk_core`).
- Los dos rPLL del chip están usados (core+PSRAM y HDMI).
- Los datos reciben **solo bytes completos** (`rx` en `arc_menu_io`): el registro de
  desplazamiento cambia mientras la CPU lo lee y daba datos corruptos.
- Coordenadas de sprites del renderizador: x = 273 - X, y = Y - 31 (1 y 2: Y - 30); solo 1..6.

## 7. Git

Sin repositorio todavía. Si se crea: no subir `roms/`, `sd/`, `impl/`, `build/` (ver `.gitignore`).

## 3f. Lecciones de la migración de gráficos a PSRAM (2026-12-12)

- `init_gfx` del menú: un bucle con `u8 j < 256` no termina (pantalla negra en placa); usar `u16`.
- Una petición al motor de gráficos hecha durante el reset de la PSRAM se perdía: `arc_prog_mem` replica el ack en reset.
- Galaxian: scroll/color de columna se latchean al empezar la prelectura de cada banco de tiles (`scr_l*`, `gc_l*`).
- **Rayas grises abajo a la derecha en Galaxian (test13/14)**: el constructor de sprites se pasaba de h=0 con datos reales
  (varios sprites en la misma columna). Arreglo (test15): prelectura de las líneas de sprite (`pfst`, `phit`, `pword`) en paralelo con el
  borrado del banco (desde b_cnt=40), motor `p_gfx` con peticiones por nivel (`tf_req`/`sf_req`) que alterna tile/sprite, borrado
  de 224 entradas y barrido de 252 estrellas (omitido si están apagadas). Un "tag" por banco en vez de borrar NO sirve (restos viejos vuelven a coincidir).
- Pruebas con RAM real de MAME: `bash build/run_galreal.sh "900 1100 1300 1500 1700 2000 2400 3000"` (0 OVERRUN, 0 dif; 1700 limpio hasta LAT=18).
  Mensajes `LATE by n` en simulación indican cuánto se pasa el constructor.
- `sd/*.ARC` son ARC3; copias ARC1 viejas en `build/sd_arc1/`. Bitstream: `impl/pnr/ARC_test15_gal_sprites.fs` (lógica 87 %, BSRAM 20/26, TNS 0).
- test15 **probado en la placa (2026-12-12)**: las rayas de Galaxian desaparecieron.

## 3g. Moon Cresta (2026-12-12, sin probar en la placa)

- Es la placa de Galaxian con el mapa de memoria desplazado: ROM 0x0000-0x3FFF, RAM 0x8000, video 0x9000, objetos 0x9800, E/S 0xA000-0xBFFF
  (IN0 A000, IN1 A800, DSW B000; sonido en A800-A807 y B800; NMI en B000; estrellas en B004). `arc.vhd` intercambia A15 y A14
  (`cpu_addr` = T80 con A15/A14 cruzados cuando `gal_mc`), así que el resto del diseño ve el mapa de Galaxian; la NMI se habilita en 0x7000 (no 0x7001).
- **Programa cifrado** (deducido contra la memoria que ve MAME 0.289, 16 384 bytes idénticos): `mooncrst_decode` en `tools/mkarc.py`
  (byte par: bit2 = b6^b1, bit6 = b5^b2; impar: bit2 = b5^b2, bit6 = b6^b1; el resto igual).
- **Gráficos extendidos**: A000-A002 son 3 bits de banco (`gal_gbk`). Si A002 = 1: tiles con código 0x80-0xBF -> banco 1, código = `b1 b0 c(5:0)`;
  sprites con código 0x20-0x2F -> banco 1, código6 = `b1 b0 c(3:0)` (b0 = A000, b1 = A001). Verificado contra MAME (`build/mc/rand_mc.lua`, `an_mc*.py`)
  y VHDL vs modelo en 10 combinaciones (`build/run_mc.sh`, 0 diferencias). La ROM tiene 512 tiles y 128 sprites = los dos bancos de `gfx_b`.
- Byte de máquina del `.ARC` = 7 (máquina 3 + bit 2 = variante Moon Cresta); `launch_m` pasó a 3 bits. `BOOT_MACHINE` de `arc.vhd` admite 0..7 (7 = Moon Cresta) para simulación.
  DSW fijo a 0 (1 moneda/1 crédito) e IN1 b7 = inglés; sin menú de DIP propio. Sonido igual que Galaxian (mismos registros).
- ROMs: `roms/mooncrst/` con `mc1..mc8`, `mcs_a..d`, `mmi6331.6l`. **mcs_a/mcs_b no son las originales** (CRC 4E79FF6B/528DA705 en vez de 631EBB5A/FB0F1F81:
  son las de las copias tipo Fantazia/Ataque Androide; mcs_c/mcs_d sí son originales). Los gráficos del banco 0 pueden diferir un poco del Moon Cresta original.
  La PROM sale de la carpeta JAPIREM (mismo CRC 6A0C7D87).
- Simulación del core completo con `TAG=mc BOOT=7 PROG=sd/MOONCRST.ARC bash sim/run_arc.sh 700ms 0 600 3`: la VRAM muestra "HI-SCORE" (columna 0 en vertical).

## 3h. Jr. Pac-Man (2026-12-13, sin probar en la placa)

- **Máquina 1 + bit de variante** (`launch_m` = 5, `is_jr` en `arc.vhd`; byte de máquina del `.ARC` = 5; `O_MC` = variante, `O_GBK` = {prioridad del fondo,
  banco de sprites, banco de caracteres}). Z80 a 3,072 MHz, IM 2 con el vector de `OUT (0),A` como Pac-Man, mismos E/S (5000/5040/5080) y DIP por defecto 0xC9.
  Mapa: ROM 0x0000-0x3FFF y **0x8000-0xDFFF** (en la PSRAM con la dirección directa `rom_a = cpu_addr`; el bus síncrono excluye A15 = 1), RAM de vídeo 0x4000-0x47FF
  (2 KB, códigos y color), RAM de trabajo 0x4800-0x4FFF, sprites 0x4FF0 / 0x5060 como Pac-Man, latch 1H en 0x5070-0x5077 (0 banco de paleta, 1 banco de tabla de color,
  3 prioridad del fondo sobre sprites, 4 banco de caracteres, 5 banco de sprites) y **scroll en 0x5080** (el juego lo reescribe cada cuadro desde la variable 0x4926).
- **Programa cifrado**: `JR_XOR` en `tools/mkarc.py` (tabla de `init_jrpacman` de MAME; descifra en el PC). Verificado: 0 diferencias con la memoria que ve MAME.
  `python tools/mkarc.py jrpacman` (ROMs en `roms/jrpacman/`: jrp8d/8e/8h/8j/8k, jrp2c/2e y las 5 PROMs a290-27axv-*; paleta = 9e nibble bajo + 9f nibble alto).
- **Vídeo** (`arc_render`, `jr = mc_s2 and not gal`): igual que Pac-Man (sprites, paleta, lookup) más: tiles con **scroll vertical solo en las columnas 2..33** (mapa de 54 filas,
  `py = (y + scroll) mod 432`, verificado contra MAME 0.289), **color por columna** (RAM de vídeo 0x000-0x01F; `jcol`), columnas laterales 34,35,0,1 con código en 0x700-0x77F y atributo en
  0x780-0x7FF (`jside`), 512 tiles / 128 sprites (bancos separados), bit de prioridad del fondo (los pixeles de tile distintos de 0 tapan los sprites). La RAM de vídeo del renderizador pasó
  a 2 KB. El scroll llega como evento XY con dirección 0x010 (`jr_scr`); se latchea por banco al empezar la prelectura (`jsl0/jsl1`, `tf_jr0`, `tf_yq`).
- **Modelo y pruebas**: `tools/jr/jrmodel.py` (modelo del estado -> imagen 288x224, igual a MAME), `tools/mame_ref/rand_jr.lua` (fuerza RAM aleatoria y regs en MAME y vuelca pixeles; el scroll se fuerza
  vía la variable 0x4926), `tools/jr/mkcase.py` + `build/jr/runcases.sh "caso seed scroll pb ctb bgp cb sb"` (MAME vs modelo: 0 diferencias en 20 casos),
  `build/jr/run_jr.sh` (`CASES="c2 c7" DISP=0..3`, sim/tb_jr.vhd + sim/cmp_jr.py: VHDL = modelo, 345 600 px, 0 diferencias en los 4 modos, 0 OVERRUN).
- Nota: los sprites 0 y 7 (dirección 4FF0/4FFE) no existen en la placa (solo 4FF2-4FFD).
- **Síntesis (2026-12-13, test17)**: lógica **89 %** (7679/8640), BSRAM **20/26**, DSP 4,25/10, registros 47 %, CLS 94 %; 0 violaciones de timing
  (clk_core Fmax 30,3 MHz sobre 24,75; clk_pix 42,6 sobre 27; clk_mem 64,3 sobre 49,5). Bitstream: `impl/pnr/ARC_test17_jrpacman.fs`; paquete `sd/JRPACMAN.ARC`
  (ARC3, 195 sectores). El menú acepta ahora el byte de máquina 5 (DIP de Pac-Man). **Sin probar en la placa.**
- Regresión con el renderizador nuevo (misma sesión): Pac-Man (MAME, cuadro 1500) modos 0-3, Ms. Pac-Man (cuadro 3400) modos 0 y 3, Galaxian modos 0 y 2: 0 diferencias.
  (`sim/tb_render.vhd` es de antes del paso de los gráficos a la PSRAM y ya no compila: usar `cmp_pac.py`/`cmp_gal.py`; `sim/tb_pac.vhd` ya conecta `mc_mode`/`mc_gbk`.)
- Simulación del core completo (`TAG=jr BOOT=5 PROG=sd/JRPACMAN.ARC bash sim/run_arc.sh 900ms 0 100 8`): el Z80 ejecuta la ROM desde la PSRAM y hace el test de RAM inicial
  (en MAME el juego tarda ~400 cuadros en llegar al attract: no se simula).
- Rally-X se intentó antes (máquina 1 + variante 5) y se **descartó**: no cabía (8701 > 8640 celdas). Lo hecho está en `build/rallyx_descartado/`.

- **test18 (2026-12-13)**: `arc_render` copia `xy`, `attr` y el scroll (`xy_f`, `attr_f`, `jr_scr_f`) al empezar cada cuadro HDMI: la CPU los escribe en cualquier momento y usados en vivo partian el cuadro
  (una "ola" durante el scroll de Jr. Pac-Man). Lógica 91 %, 0 violaciones.
- **test19 (2026-12-13)**: la salida del WSG (`arc_audio.vhd`) se centra en 128 (`onda x vol + 128 - 8 x vol`, como MAME: (onda - 8) x vol). Sin centrar, al acabar cada nota la salida caía de
  golpe y el filtro de continua del audio HDMI lo oía como un "tic" (se notaba al final del sonido de comer pastillas). Afecta a Pac-Man, Ms. Pac-Man, Pengo, Jr. y Crush. Sin probar en la placa.

## 3i. Space Invaders (2026-12-13, sin probar en la placa)

- **Máquina 2 + bit de variante** (`is_inv` en `arc.vhd`; byte de máquina del `.ARC` = 6; `python tools/mkarc.py invaders`, ROMs `roms/invaders/invaders.h/g/f/e`).
  8080 emulado con el T80 (Mode 0, `IntE` exportado por `T80sed`). CPU a 1,9968 MHz y contadores de vídeo 320x262 a 4,992 MHz por NCO (`p_inv_time`); interrupciones en
  las líneas 96 (RST 1 = CF) y 224 (RST 2 = D7) sólo si IntE. ROM 0000-1FFF (PSRAM), RAM 2000-3FFF (8 KB en BSRAM propia `arc_inv_ram`, doble reloj: la CPU y el renderizador la leen).
  E/S: IN0-IN3 (IN3 = resultado del desplazador), OUT 2 cuenta, 3 sonido 1, 4 dato del desplazador, 5 sonido 2, 6 watchdog (ignorado).
- **Vídeo**: mapa de bits 1 bpp (224 filas x 32 bytes, LSB a la izquierda), ROT270, `p_inv1` en `arc_render` (sin tiles ni sprites); color por franjas (rojo/verde) como la lámina
  del original. Verificado contra MAME 0.289 (`tools/mame_ref/dump_inv.lua`, `sim/mkinv.py`, `sim/cmp_inv.py`): 0 diferencias en modos 0-3.
- **Sonido** (`src/core/arc_inv_snd.vhd`): el original es analógico (SN76477 + discretos); se **reproducen muestras de 8 bits grabadas de MAME 0.289** (`tools/mkinvsnd.py` las
  genera desde `tools/mame_ref/out/inv_s.wav`; van en el programa de 64 KB desde 0x2000 -> el menú no cambia; tabla de segmentos en `arc_inv_snd_tab.vhd`). 7 canales
  (UFO, disparo, bonus por nivel con lazo; explosión, golpe, platillo, 4 notas de flota por flanco), 48 kHz, motor secuencial con anillo de estado, lee la PSRAM por el puerto
  `gfx_*` (el renderizador queda bloqueado con `inv`). Puerto 3 b5 = silencio. No es una síntesis del circuito: es reproducción (fiel a lo que MAME oye).
  Verificación: `sim/tb_invsnd.vhd` + `tools/chk_invsnd.py` (UFO idéntico a la muestra; los demás canales suenan).
- Menú: DIP "INV LIVES" (3-6) y "INV BONUS" (1500/1000) en CONFIGURATION (`cfg[7]`).
- **Síntesis (test21)**: lógica **99 %** (8545/8640), BSRAM 24/26, DSP 4,25/10, 0 violaciones (clk_core Fmax 32,3 sobre 24,75; clk_mem 72,9; clk_pix 36,8). Bitstream `impl/pnr/ARC_test21_invaders.fs`.
  **Queda sin margen de lógica**: cualquier juego nuevo requiere recortar algo.
- Regresión tras los cambios: Pac-Man modos 0/3, Ms. Pac-Man modo 3, Galaxian modos 0/2 (renderizador): 0 diferencias.
