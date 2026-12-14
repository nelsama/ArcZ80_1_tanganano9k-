# Placa de arcades en Tang Nano 9K

Un solo bitstream para la **Sipeed Tang Nano 9K** (GW1NR-LV9QN88PC6/I5) que arranca en un
**menú** y carga desde la **tarjeta SD** el juego arcade que elijas. Salida **HDMI** (720x480,
imagen girada, con audio) y audio analógico por PWM.

| Familia | Juegos |
|---|---|
| Namco Pac-Man (máquina 1) | Pac-Man, Puck-Man, Hangly-Man, Pac-Man (mod), Pac-Man JP, Ms. Pac-Man, Ms. Pac-Man Attack, Crush Roller, **Jr. Pac-Man** |
| Sega Pengo (máquina 2) | Pengo (set japonés y set Sega) |
| Galaxian (máquina 3) | Galaxian (con estrellas y sonido), **Moon Cresta** |
| Midway 8080 (máquina 2 + variante) | **Space Invaders** (con desplazador por hardware y sonido por muestras) |

El código se apoya en un único Z80 (T80) cuyo mapa de memoria se elige en marcha, un
renderizador de vídeo sin framebuffer y un cargador desde SD. **Añadir un juego de una familia
ya soportada no exige cambiar el bitstream**: basta un paquete `.ARC` nuevo. Para juegos de
familias nuevas ver [docs/NUEVOS_JUEGOS.md](docs/NUEVOS_JUEGOS.md).

> Estado: el hardware completo está **simulado y verificado contra MAME 0.289** (píxel a píxel
> en el vídeo). La prueba en la placa real avanza juego a juego; el estado de cada uno está en
> [CLAUDE.md](CLAUDE.md) (diario de trabajo). Space Invaders aún **no se ha probado en la placa**.

## Documentación

| Documento | Contenido |
|---|---|
| [docs/ARQUITECTURA.md](docs/ARQUITECTURA.md) | Cómo está hecho: relojes, CPU, mapas de memoria, PSRAM, renderizador, sonido, menú, recursos de la FPGA |
| [docs/FORMATO_ARC.md](docs/FORMATO_ARC.md) | Formato de los paquetes `.ARC` y de la PSRAM |
| [docs/NUEVOS_JUEGOS.md](docs/NUEVOS_JUEGOS.md) | Guía paso a paso para añadir un juego (de una familia ya soportada o nueva) |
| [docs/PRUEBAS.md](docs/PRUEBAS.md) | Simulación, verificación contra MAME, síntesis y reglas de trabajo |
| [CLAUDE.md](CLAUDE.md) | Especificación viva y diario de decisiones, con las lecciones aprendidas |

## Uso

1. **ROMs.** No se incluyen (tienen copyright). Copia los sets de MAME a `roms/<juego>/`
   (nombres de MAME 2003 Plus / 0.289; `tools/mkarc.py` comprueba los CRC) y genera los paquetes:

   ```
   python tools/mkarc.py all          # todos los que tengan ROMs
   python tools/mkarc.py galaxian     # uno solo -> sd/GALAXIAN.ARC
   ```

2. **SD.** Formatea en **FAT32** y copia los `.ARC` a la raíz o a carpetas (hasta 4 niveles; el
   menú navega por ellas, `..` sube). Copia también `sd/ARCCFG.BIN` si quieres la configuración
   por defecto (el menú la guarda ahí).
3. **Bitstream.** Carga `impl/pnr/ARC.fs` (ver "Compilar").
4. **Menú.** Arriba/abajo elige; **fuego**, **start** o **coin** carga. La última entrada,
   `* CONFIGURATION *`, ajusta pantalla (4 modos, incluido monitor vertical), volumen y los
   DIP de cada placa, y los guarda en la SD.
5. **En el juego.** `coin` = insertar moneda, `start` = 1 jugador, botón de pin 86 o **S2**
   mantenido ~0,7 s = volver al menú, **S1** = reset.

## Compilar

Requisitos: Gowin EDA 1.9.12.03, SDCC 4.5 (menú), Python 3 con numpy (herramientas), GHDL 6 (simulación).

```
bash menu/build.sh                 # menu.c -> src/core/arc_menu_rom.vhd (hacerlo si cambia menu.c)
gw_sh tools/check_gprj.tcl         # síntesis + P&R -> impl/pnr/ARC.fs (~5 min)
```

## Conexiones

| Función | Pin |
|---|---|
| Reloj 27 MHz | 52 |
| HDMI (TMDS) | 68-75 |
| Joystick arriba / abajo / izquierda / derecha | 30 / 33 / 34 / 40 (activos en bajo) |
| Botón de fuego (empujar en Pengo) | 29 |
| Start 1 jugador | 35 |
| Insert coin / volver al menú | 85 / 86 |
| S1 = reset, S2 = volver al menú (mantenido) | 4 / 3 |
| Audio L / R (PWM de 1 bit, requiere filtro RC); además va por HDMI | 77 / 76 |
| SD (SPI): sck / cmd (mosi) / cs / dat0 (miso) | 36 / 37 / 38 / 39 |
| LEDs 0-5 | 10 / 11 / 13 / 14 / 15 / 16 |

## Estructura del repositorio

```
src/core/    núcleo: arc.vhd (CPU, mapas, E/S), arc_render.vhd (vídeo), sonido, menú-E/S, T80
src/boot/    arc_prog_mem.vhd: PSRAM (programa de la CPU + lecturas de gráficos y de sonido)
src/gowin/   PLL, controlador de PSRAM (zf3) y HDMI con audio
src/top/     ARC_top.vhd, pines (.cst) y restricciones de reloj (.sdc)
menu/        menu.c (Z80, SDCC): SD, FAT32, lista de juegos, configuración
tools/       mkarc.py (paquetes), gfxconv.py, generadores de tablas, modelos y comparadores
sim/         testbenches de GHDL, modelos de SD y PSRAM, scripts de ejecución
docs/        documentación técnica
```

## Licencia y créditos

MIT (ver `LICENSE`): (c) 2026 Nelson Figueroa, sobre pacman-KR260 de MakarenaLabs. El core Pac-Man
original es de MikeJ (FPGAArcade) y el T80 de Daniel Wallner, cada uno con su licencia en la
cabecera de sus ficheros. El controlador de PSRAM es de Feng Zhou (zf3), Apache 2.0
(`LICENSE-APACHE-2.0.txt`). El motor SPI del menú y la idea del cargador vienen de
NEC-PCENGINE_tangnano9k. MAME (BSD-3) se usa como referencia de datos (descifrado de Ms. Pac-Man,
Sega 315-5010, Moon Cresta y Jr. Pac-Man) y para verificar el vídeo y el sonido.
