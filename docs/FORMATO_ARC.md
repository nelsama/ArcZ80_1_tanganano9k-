# Formato de los paquetes `.ARC` (versión ARC3)

Lo genera `tools/mkarc.py` y lo lee `menu/menu.c`. Tamaño fijo: **195 sectores de 512 bytes =
99 840 bytes**.

| Sectores | Contenido | Destino |
|---|---|---|
| 0 | cabecera | – |
| 1-128 | **programa**, 64 KB tal como lo lee el core | PSRAM, página 0 (`0x00000-0x0FFFF`) |
| 129-144 | tiles "por columna" (8 KB) | PSRAM, página 1 |
| 145-160 | tiles "por fila" | página 2 |
| 161-176 | sprites "por columna" | página 3 |
| 177-192 | sprites "por fila" | página 4 |
| 193 | lookup de color (256 B) + ondas del WSG (256 B) | `ARC_ROM_LUT`, `WAVE` (RAM del renderizador) |
| 194 | paleta (32 B) + relleno | `ARC_ROM_PAL` |

## Cabecera (sector 0)

| Offset | Tamaño | Contenido |
|---|---|---|
| 0 | 4 | magia `ARC3` |
| 4 | 1 | **byte de máquina** (ver abajo) |
| 5 | 1 | versión del formato (3) |
| 8 | 32 | título ASCII, relleno con espacios |

El menú sólo lista paquetes con magia `ARC3`, ≥ 195 sectores y byte de máquina conocido. Los paquetes
`ARC2` (ROMs en bruto de familias aún no implementadas, `tools/mkarc2.py`) se ignoran.

### Byte de máquina

Bits 1:0 = `machine` (1 = Pac-Man, 2 = Pengo, 3 = Galaxian), bit 2 = variante (`gal_mc`).

| Valor | Máquina |
|---|---|
| 1 | Pac-Man y derivados (Ms. Pac-Man, Crush Roller…) |
| 2 | Pengo |
| 3 | Galaxian |
| 5 | Jr. Pac-Man (máquina 1 + variante) |
| 6 | Space Invaders (máquina 2 + variante) |
| 7 | Moon Cresta (máquina 3 + variante) |

Para un valor nuevo hay que tocar `scan_games` en `menu.c` (qué bytes acepta) y el decodificador
de `launch_m` en `arc.vhd`.

## El programa (64 KB)

Es la imagen que la PSRAM sirve al Z80. La dirección que usa el core la calcula `arc.vhd`:

| Máquina | `rom_a` (dirección de byte en la página 0) |
|---|---|
| Pengo | `{M1_n, A14..A0}`: 0x0000 = vista de opcodes, 0x8000 = vista de datos (ROM descifrada dos veces) |
| Pac-Man / Ms. Pac-Man | `{1, A15, A13..A0}`: la ROM va en 0x8000-0xFFFF (A15 elige la mitad alta de Ms. Pac-Man) |
| Jr. Pac-Man | `cpu_addr` directo (0x0000-0x3FFF y 0x8000-0xDFFF) |
| Galaxian / Moon Cresta | `{A15..A0}` con ROM en 0x0000-0x3FFF |
| Space Invaders | `{000, A12..A0}`: ROM en 0x0000-0x1FFF; **0x2000-0xFFFF queda libre y guarda las muestras de sonido** |

El programa no se descifra en la FPGA: `mkarc.py` entrega la ROM en claro (o las dos vistas en Pengo).

## Los gráficos (páginas 1-4)

El renderizador sólo puede leer **palabras de 16 bits** de la PSRAM, así que `tools/gfxconv.py`
reordena los gráficos ya decodificados a 2 bpp para que cada lectura traiga una línea completa:

- **Por columna** (`(banco, código, x)`): una palabra = los 8 píxeles verticales de una columna de un
  tile; los sprites necesitan 2 palabras (16 píxeles).
- **Por fila** (`(banco, código, y)`): una palabra = los 8 píxeles horizontales de una fila.

Las tablas "por columna" sirven para los modos de pantalla 0/1, las "por fila" para los 2/3.
Dirección de byte = `{página(18:16), 12 bits de palabra, 0}`. Cada página son 2 bancos de 4 KB
(8 KB en total); Jr. Pac-Man y Moon Cresta usan los dos bancos, los demás sólo el primero.

`tools/gfxconv.py` también trae la inversa (`arc_gfx`/`old_roms`) que usan las herramientas de
comparación.

Space Invaders no usa gráficos de ROM: el relleno es de ceros.

## PROMs

- **Lookup de color** (256 B): tabla de la PROM de colores (índice de color → entrada de paleta).
- **Ondas** (256 B): las 8 formas de onda de 32 muestras del WSG de Namco.
- **Paleta** (32 B): PROM de paleta en el formato de Pac-Man (RRRGGGBB, 8 bits por color). Galaxian y
  Moon Cresta la derivan de su PROM de 32 B.

## Páginas de la PSRAM no incluidas en el paquete

Las páginas 5 y 6 (fuente del menú por columna/fila) las escribe el menú al arrancar desde su
propia ROM; el renderizador las usa cuando `spr_en = 0` (menú activo), así que no se pisan al cargar
un juego.
