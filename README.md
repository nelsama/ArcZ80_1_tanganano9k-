# Placa de arcades en Tang Nano 9K

Un solo bitstream con **Pac-Man, Ms. Pac-Man y Pengo**, y un **menú** que carga
el juego elegido desde la **SD** de la placa. Pensado para añadir más juegos de
la misma familia de hardware (Namco Pac-Man / Sega Pengo) sin tocar el bitstream
de los que ya hay.

Une tres proyectos que funcionaban por separado (`pacman_arcade`,
`ms-pacman_arcade`, `pengo_arcade`) y usa como referencia el menú y la carga
desde SD de `NEC-PCENGINE_tangnano9k`.

## Cómo funciona

```
SD (FAT32) ──SPI──► menú (Z80 + 8 KB de ROM en BSRAM, C con SDCC)
                       │ carga el paquete .ARC elegido:
                       ├─► programa 64 KB ──► PSRAM integrada
                       ├─► tiles / sprites ─► RAM de BSRAM (renderizador)
                       └─► PROMs (color, paleta, ondas del sonido)
                       │ lanza la "máquina" del juego (reinicia el Z80)
                       ▼
        mismo Z80 (T80) con otro mapa de memoria:
          0 menú · 1 Pac-Man / Ms. Pac-Man · 2 Pengo
```

- Una sola CPU, una sola salida HDMI (720x480, imagen girada), un solo renderizador.
  Pac-Man y Pengo comparten tilemap, sprites y sonido; solo cambia el mapa de memoria
  y las E/S (`src/core/arc.vhd`).
- El programa de los juegos va en la PSRAM (como en `pengo_arcade`, cero estados
  de espera). Los gráficos y PROMs están en RAM y los rellena el menú, por eso un
  juego nuevo de la misma familia no necesita cambiar el bitstream.
- El menú dibuja con los mismos tiles que los juegos (código de tile = ASCII).

## Uso

1. Genera los paquetes con **tus** ROMs (no se incluyen, tienen copyright).
   Copia los sets de MAME en `roms/pacman/`, `roms/ms-pacman/` y `roms/pengo/`
   (nombres como en los proyectos hermanos) y ejecuta:

   ```
   python tools/mkarc.py all        # crea sd/PACMAN.ARC, MSPACMAN.ARC, PENGO.ARC
   ```

2. Formatea una SD en **FAT32** y copia los `.ARC` a la raíz o a cualquier carpeta (el menú navega por carpetas).
3. Compila el menú y el bitstream (ver abajo) y cárgalo en la placa.
4. En el menú: **arriba / abajo** elige, **fuego** (pin 29), **start** (pin 35) o
   **coin** (pin 85) carga el juego. En el juego, el botón del pin 86 (o **S2** mantenido
   ~0,7 s) vuelve al menú. **S1** reinicia todo.

## Compilar

```
bash menu/build.sh                 # menu.c -> src/core/arc_menu_rom.vhd (SDCC 4.5)
gw_sh tools/check_gprj.tcl         # Gowin EDA V1.9.12.03 -> impl/pnr/ARC.fs
```

## Conexiones

| Función | Pin |
|---|---|
| Reloj 27 MHz | 52 |
| HDMI | 68-75 |
| Joystick arriba / abajo / izquierda / derecha | 30 / 33 / 34 / 40 (activos en bajo) |
| Botón (fuego; empujar el bloque en Pengo) | 29 |
| Start 1 jugador (botón 2 del joystick) | 35 |
| Insert coin / volver al menú | 85 / 86 |
| S1 = reset, S2 = volver al menú | 4 / 3 |
| Audio L / R (sigma-delta 1 bit, requiere filtro RC); además va por HDMI | 77 / 76 |
| SD (SPI): sck / cmd(mosi) / cs / dat0(miso) | 36 / 37 / 38 / 39 |
| LEDs: 0 HDMI, 1 menú, 2 Pac-Man, 3 Pengo, 4 SD activa | 10 / 11 / 13 / 14 / 15 |

## Simulación (GHDL)

`bash sim/run_arc.sh [tiempo] [DOWNS] [DUMP_MS] [DUMP_N] [PC_TRACE] [PRESS_AT_ms]`
simula el core con un modelo de SD (imagen FAT32 creada con `sim/mkfatimg.py`) y de
PSRAM. Pulsa abajo `DOWNS` veces y fuego, y vuelca el estado de vídeo en
`build/arc/`. `python tools/dumpimg.py build/arc/f005.txt` lo muestra como texto;
con `--arc sd/PENGO.ARC --png salida.png`, como imagen.

## Añadir un juego nuevo

Ver [CLAUDE.md](CLAUDE.md), sección "Juegos futuros".

## Licencia

MIT (ver `LICENSE`): (c) 2026 Nelson Figueroa, sobre pacman-KR260 de MakarenaLabs.
El core original es de MikeJ (FPGAArcade) y el T80 de Daniel Wallner, cada uno con su
licencia en la cabecera de sus ficheros. El controlador de PSRAM es de Feng Zhou (zf3),
Apache 2.0 (`LICENSE-APACHE-2.0.txt`). El motor SPI del menú y la idea del cargador
vienen de NEC-PCENGINE_tangnano9k. MAME (BSD-3) se usa solo como referencia de datos
(descifrado de Ms. Pac-Man y del Sega 315-5010).
