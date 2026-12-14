# Arquitectura

Documento técnico del diseño. Para el diario de decisiones y los números de cada síntesis ver
[CLAUDE.md](../CLAUDE.md).

## 1. Visión general

```
                 ┌──────────────────────── Tang Nano 9K (GW1NR-9) ────────────────────────┐
 SD (SPI) ◄────► │ arc_menu_io ◄──► T80 (Z80)  ◄──►  mapa de memoria según `machine`      │
                 │                    │   │                                               │
                 │   ROM menú (BSRAM) ┘   ├─► RAM de juego / vídeo (BSRAM)                │
                 │                        ├─► E/S: entradas, DIP, latches, sonido         │
                 │                        └─► ROM del juego ◄── PSRAM (64 KB, caché)      │
                 │                                                     ▲                  │
                 │  espía de escrituras ──► arc_render ── prelectura ──┘ (gráficos)       │
                 │                              │                                         │
                 │   sonido (WSG / Galaxian / muestras) ──► DAC PWM + HDMI audio          │
                 └─────────────────────────────── HDMI 720x480 ◄──────────────────────────┘
```

Ideas que lo sostienen:

- **Una CPU, varias "máquinas".** El registro `machine` (2 bits) y un bit de variante `gal_mc`
  (`arc.vhd`) eligen el mapa de memoria, las E/S, los vectores de interrupción y el reloj de la CPU.
  Cambiar de máquina deja la CPU en reset 128 ciclos (`soft_rst`).
- **Datos en el PC, no en la FPGA.** Todo el descifrado y reordenado de ROMs (Ms. Pac-Man, Sega
  315-5010, Moon Cresta, Jr. Pac-Man, formato de gráficos) lo hace `tools/mkarc.py`. La FPGA recibe
  datos listos para usar y no descifra nada.
- **Sin framebuffer.** El renderizador espía cada escritura de la CPU a la memoria de vídeo,
  mantiene su copia y compone cada línea HDMI al vuelo, ya girada.
- **El programa y los gráficos viven en la PSRAM.** La BSRAM (26 bloques) no alcanzaría.

## 2. Relojes

Dos rPLL (los dos del chip):

| Reloj | Frecuencia | Uso |
|---|---|---|
| `clk` (core) | 24,75 MHz | CPU, sonido, E/S. `ena_6` = clk/4 (6,19 MHz); la CPU avanza con `cpu_ena` = 1 de cada 8 ciclos |
| `clk_mem` | 49,5 MHz | PSRAM, síncrono 2:1 con el core |
| `clk_pix` | 27 MHz | renderizador y HDMI (TMDS a 135 MHz, 5x) |

Tabla de reloj de CPU por máquina: Pac-Man, Pengo, Galaxian ≈ 3,072 MHz (clk/8); Space Invaders
1,9968 MHz con un NCO (`p_inv_time`, que además genera los contadores de vídeo de 320x262).
Todo lo que lee o escribe el Z80 va con `ena_6`; el SDC tiene restricciones multiciclo para
`u_core/u_cpu/*`.

## 3. Máquinas y mapas de memoria

| `machine` | Variante | Juego | ROM | RAM | E/S | Interrupción |
|---|---|---|---|---|---|---|
| 00 | – | menú | BSRAM 8 KB en 0x0000 | 0x8000-0x90FF (como Pengo) | 0xC000-0xC00F (`arc_menu_io`) | – |
| 01 | 0 | Pac-Man, Ms. Pac-Man, Crush… | PSRAM, A14 = 0 (A15 = mitad de Ms. Pac-Man) | 0x4000 | 0x5000 | IM 2, vector de `OUT (0),A` |
| 01 | 1 | Jr. Pac-Man (byte 5) | PSRAM 0x0000-0x3FFF y 0x8000-0xDFFF | 0x4000-0x4FFF (vídeo 2 KB + trabajo) | 0x5000, scroll 0x5080 | IM 2 |
| 10 | 0 | Pengo | PSRAM, A15 = 0, vista M1/datos | 0x8000 | 0x9000, latch 0x9040 (bancos) | IM 1, INTA = 0xFF |
| 10 | 1 | Space Invaders (byte 6) | PSRAM 0x0000-0x1FFF | 0x2000-0x3FFF (BSRAM propia) | puertos `IN`/`OUT` 0-6 | RST 1/RST 2 en las líneas 96/224 |
| 11 | 0 | Galaxian | PSRAM 0x0000-0x3FFF | 0x4000-0x47FF | 0x6000-0x7FFF | NMI de vblank |
| 11 | 1 | Moon Cresta (byte 7) | igual, con A15/A14 cruzados | 0x8000 | 0xA000-0xBFFF | NMI |

El **byte de máquina** del paquete `.ARC` codifica ambos campos: bits 1:0 = `machine`, bit 2 =
variante. El menú lo copia a `launch_m` (3 bits); `BOOT_MACHINE` de `arc.vhd` permite arrancar
directamente una máquina en simulación.

Peculiaridades:

- **Pengo** trae la ROM cifrada (Sega 315-5010): el PC genera dos vistas, de opcodes y de datos,
  y el core elige con `M1_n` (`rom_view`). `rom_a` = `{M1_n, A14..A0}`.
- **Pac-Man** direcciona la ROM como `{1, A15, A13..A0}`; en Jr. Pac-Man `rom_a = cpu_addr` y el bus
  síncrono excluye A15 = 1.
- **Galaxian** reutiliza `ARC_RAMS` (4 x 1 KB) remapeando la dirección: vídeo → 0x000, objetos →
  0x400, trabajo → 0x800-0xFFF.
- **Space Invaders** es un 8080; el T80 en Mode 0 ejecuta su código tal cual (el juego no usa
  instrucciones exclusivas del Z80). Se exporta `IntE` para respetar el habilitado de
  interrupciones. El desplazador por hardware (`sh_data`, `sh_cnt`, IN 3) está en `arc.vhd`.

## 4. PSRAM (`src/boot/arc_prog_mem.vhd`)

Memoria HyperRAM integrada, controlador `zf3` a 49,5 MHz. Sólo lee palabras de 16 bits (~13 ciclos
de `clk_mem` = 0,26 µs). Tres clientes, con prioridad de la CPU:

1. **CPU (programa).** Caché de una palabra por vista (M1 y datos). `rom_a` lo calcula `arc.vhd`
   por máquina. Si la CPU tiene que esperar se detiene con `rom_wait_l`. Cero estados de espera
   en régimen normal: la ROM se pide al cambiar la dirección.
2. **Puerto de gráficos `gfx_*`** (toggles asíncronos `gfx_req`/`gfx_ack`, dirección de byte par
   de 22 bits, dato de 16 bits). Lo usa el renderizador para tiles y sprites y, en Space Invaders,
   el motor de sonido (con el renderizador bloqueado). La petición se detecta por flanco tras 3
   flip-flops; `gfx_a` debe permanecer estable hasta el ack.
3. **Escritura desde el menú** (`pw_t` toggle). Invalida la caché.

Dirección de byte = `{página(18:16), …}`. Páginas: 0 programa (64 KB), 1-4 gráficos, 5/6 fuente
del menú. Ver [FORMATO_ARC.md](FORMATO_ARC.md).

## 5. Vídeo (`src/core/arc_render.vhd`)

Salida 720x480 a 27 MHz, imagen girada (los juegos son verticales). Cuatro modos de pantalla
(configurables): 0 = x1,5 vecino más cercano para monitor horizontal; 1 = 1:1; 2/3 = x2 girado
para monitor vertical (576x448, dos sentidos).

- Línea HDMI = **columna nativa** (modos 0/1) o **fila nativa** (2/3).
- El core exporta cada escritura (`O_SNP_*`); `arc_render` guarda su copia de la RAM de vídeo, de
  color y de sprites. Al empezar cada cuadro copia los registros que la CPU cambia en cualquier
  momento (`xy_f`, `attr_f`, scroll) para que el cuadro no se parta.
- **Tilemap + sprites.** Para cada línea, la **prelectura** (`p_tf`) pide a la PSRAM un palabra por
  tile de la columna/fila de la siguiente línea y la guarda en un buffer doble (`tbuf`). El
  **constructor de sprites** lee sólo el sprite que toca esa columna (2 palabras) y escribe un
  buffer de línea (`sbuf`). Ambos comparten el motor `p_gfx` (una lectura a la vez).
- **Presupuesto**: 858 ciclos de `clk_pix` por línea; peor caso estimado ~800. Si se desborda
  (`OVERRUN`) esa línea no se actualiza; la simulación lo avisa.
- Pac-Man, Pengo, Galaxian y Jr. comparten el mismo pipeline (etapas a→t1→t2→t3→t4→out). Cada
  familia aporta su fórmula de mapeo de tiles y sprites:
  - Pac-Man/Pengo: tilemap 36x28 con la disposición de Pac-Man; paleta de RAM (lookup + paleta).
  - Galaxian (`gal_mode`): tiles 32x32 con scroll Y y color por columna, 8 sprites, 8 balas,
    estrellas (LFSR de 17 bits como MAME 0.289).
  - Jr. Pac-Man (`jr`): scroll vertical sólo en las columnas 2..33, color por columna, bit de
    prioridad del fondo, 512 tiles y 128 sprites.
  - Space Invaders (`inv`, proceso `p_inv1`): mapa de bits 1 bpp de 224 filas x 32 bytes leído de
    una BSRAM de doble reloj (`arc_inv_ram`); ROT270 y color por franjas (rojo/verde) como la
    lámina original. No usa PSRAM para vídeo.
- El menú dibuja con el mismo hardware: **tile = ASCII**; la fuente 5x7 va en la ROM del menú y se
  expande a tiles al arrancar (`init_gfx`).

## 6. Sonido

Mezcla `audio_pre` según la máquina → ajuste de volumen del menú → DAC sigma-delta de 1 bit
(pines 76/77) y muestra de 8 bits a 48 kHz para el audio HDMI (`arc_hdmi_pcm`, quita la continua).

- **WSG Namco** (`arc_audio.vhd`): Pac-Man, Ms. Pac-Man, Pengo, Jr. La salida se centra en 128
  como MAME (evita un "tic" al apagar un canal tras el filtro de continua del HDMI).
- **Galaxian** (`arc_gal_snd.vhd`): modelo de los circuitos de la placa según el esquema y
  `galaxian_a.cpp` de MAME 0.289: tono con onda de 16 pasos, 3 voces de fondo con LFO, ruido y
  disparo (555 modulado). Ruta rápida a 1,536 MHz y ruta lenta a 48 kHz con **un solo multiplicador
  compartido**. Tablas generadas por `tools/galsnd_tables.py`.
- **Space Invaders** (`arc_inv_snd.vhd`): el original es analógico (SN76477 + discretos). Aquí se
  **reproducen muestras de 8 bits** grabadas de MAME 0.289, guardadas en la zona libre del programa
  (0x2000-0xFFFF) y leídas por el puerto `gfx_*`. 7 canales (3 por nivel con lazo, 4 por flanco)
  con un motor secuencial y el estado de cada canal en un anillo. Generador: `tools/mkinvsnd.py`.

## 7. Menú y cargador (`menu/menu.c`, `src/core/arc_menu_io.vhd`)

- Programa en C compilado con SDCC para Z80; 8 KB de ROM en BSRAM (`arc_menu_rom.vhd`, generada
  por `menu/build.sh` + `tools/mkmenurom.py`). **Hay que regenerarla antes de sintetizar si cambia
  `menu.c`.**
- `arc_menu_io` aporta: motor SPI, DMA SD → destino (512 B), escritura directa, lanzamiento, botones.
  Registros en 0xC000-0xC00F: el 0xC008 es la pantalla, 0xC009 y 0xC00C los DIP, 0xC00D el volumen,
  0xC00E la página de PSRAM de destino.
- Recorre FAT32 (nombres 8.3, hasta 4 niveles, `..` para subir), lee la cabecera de cada `.ARC`
  (magia `ARC3`, ≥ 195 sectores, byte de máquina conocido) y lista el título.
- `load_game`: copia 128 sectores de programa a la PSRAM (página 0), 64 de gráficos a las páginas
  1-4, la PROM de lookup + ondas, y la paleta. Después escribe la máquina en el puerto de lanzamiento.
- Configuración: `ARCCFG.BIN` en la raíz (512 B: `ACFG`, versión 1, bytes de config). DIP por
  placa (vidas, bonus, moneda, dificultad…), pantalla y volumen.

## 8. Entradas

`p_input_registers` en `arc.vhd` traduce joystick y botones a los puertos de cada máquina.
Botones con antirrebote de ~5 ms. S2 mantenido ≈ 0,7 s (`I_TO_MENU`) o el pin 86 vuelven al menú.

## 9. Recursos de la FPGA (última síntesis, con Space Invaders)

| Recurso | Uso |
|---|---|
| Lógica (LUT+ALU) | **8545 / 8640 (99 %)** |
| BSRAM | 24 / 26 |
| DSP | 4,25 / 10 |
| rPLL | 2 / 2 |
| Timing | 0 violaciones: core 32,3 MHz sobre 24,75; mem 72,9 sobre 49,5; pix 36,8 sobre 27 |

La lógica está casi agotada. Un juego que añada hardware nuevo probablemente requiera recortar algo
(ver [NUEVOS_JUEGOS.md](NUEVOS_JUEGOS.md), apartado "Presupuesto"). Se descartó Rally-X por esa razón.

## 10. Reglas de diseño heredadas

- Los datos del menú se reciben **sólo por bytes completos** (`rx`): el registro de desplazamiento
  cambia mientras la CPU lo lee y se corrompían los datos.
- En C, un bucle con `u8 j < 256` no termina: usar `u16`.
- Una petición al motor de gráficos durante el reset de la PSRAM se pierde: `arc_prog_mem` replica el
  ack en reset.
- Gowin: la BSRAM de doble puerto no admite read-before-write (PA2122); usar write-through.
- Un "tag" por banco en vez de borrar los buffers de sprites no sirve (restos viejos coinciden).
- GHDL 6 no resuelve nombres externos de VHDL-2008: los testbenches sacan lo que necesiten por
  puertos `O_DBG_*`.
