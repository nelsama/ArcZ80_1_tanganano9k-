# Guía para añadir juegos

Dos casos: **A)** el juego es de una familia ya soportada (sólo cambia la ROM) y **B)** necesita
hardware nuevo (otro mapa de memoria, otro vídeo u otro sonido).

## 0. Qué se puede esperar

Lo que se ha añadido hasta ahora y lo que costó:

| Juego | Caso | Lo que hubo que hacer |
|---|---|---|
| Puck-Man, Hangly-Man, Pac-Man (mod), Pac-Man JP, Crush Roller, Ms. Pac-Man Attack | A | sólo una función `build_*` en `mkarc.py` |
| Ms. Pac-Man | A+ | descifrado/parches en el PC (overlay fijo) |
| Pengo (2 sets) | A | descifrado Sega 315-5010 en el PC |
| Galaxian | B | máquina nueva, vídeo, estrellas, sonido propio |
| Moon Cresta | A+ sobre Galaxian | variante (bit), descifrado en el PC, gráficos extendidos |
| Jr. Pac-Man | B ligero | variante de Pac-Man, scroll, color por columna, descifrado |
| Space Invaders | B | CPU 8080, vídeo de mapa de bits, desplazador, sonido por muestras |
| Rally-X | descartado | no cabía (8701 > 8640 celdas): restos en `build/rallyx_descartado/` |

## 1. Caso A: variante de una familia ya soportada

1. Pon las ROMs en `roms/<juego>/` con los nombres de MAME.
2. En `tools/mkarc.py` añade `build_<juego>(romdir, args)` que devuelva la tupla

   ```
   (maquina, titulo, prog64k, tiles8k, sprites8k, lut256, wave256, pal32)
   ```

   `need(romdir, nombre, tamaño, crc)` lee y comprueba cada ROM. Modela la función sobre la de la
   variante más parecida (`pac_variant`, `build_pengoa`…).
3. Regístrala en `GAMES = {'clave': (build_x, 'carpeta', 'NOMBRE.ARC')}`.
4. `python tools/mkarc.py clave` → `sd/NOMBRE.ARC`.
5. Prueba en simulación con `BOOT=<máquina> PROG=sd/NOMBRE.ARC bash sim/run_arc.sh ...` y compara el
   vídeo con MAME (ver [PRUEBAS.md](PRUEBAS.md)).

Si sólo cambian ROMs y PROMs, **no hay que sintetizar**.

## 2. Caso B: hardware nuevo

### 2.1 Antes de empezar: ¿cabe?

La lógica está al **99 %** (8545/8640). Antes de escribir VHDL, estima el coste y decide:

1. Copia de seguridad de lo que vas a tocar (`arc.vhd`, `arc_render.vhd`, `menu.c`, `mkarc.py`, `ARC.gprj`).
2. Implementa lo mínimo (CPU + vídeo + E/S sin sonido) y **sintetiza** para medir el coste real.
3. Si no queda margen para el sonido, no lo dejes a medias: **descártalo** (ver "Reglas de trabajo" en
   [PRUEBAS.md](PRUEBAS.md)).

Formas de ganar margen que ya se usaron o quedan abiertas:
- Un solo multiplicador (DSP) compartido por los filtros de sonido (Galaxian: 2129 → 1692 celdas).
- Reproducir **muestras desde la PSRAM** en vez de modelar circuitos analógicos (Space Invaders:
  ~500 celdas para 7 canales). Es la vía más barata para sonido discreto o SN76477.
- El menú de 8 KB podría pasar a 6 KB; los gráficos de Pac-Man usan 4 KB de 8.
- La ROM del programa y los gráficos en PSRAM ya liberaron 8 BSRAM; quedan 2 libres.
- Compartir lógica entre máquinas (los mapas de Pac-Man, Pengo y Galaxian ya reutilizan la RAM de
  vídeo, el sonido y el renderizador).

### 2.2 Qué se toca, por orden

1. **`mkarc.py`**: `build_<juego>` (descifrado en el PC si hace falta), byte de máquina nuevo y
   entrada en `GAMES`. Si el juego tiene un cifrado/bitswap, verifica contra la memoria que ve MAME:
   16 384 bytes idénticos, 0 diferencias.
2. **Mapa de memoria** (`arc.vhd`): decodificación (`p_mem_decode_comb`, `p_io_decode_comb`), qué
   dirección de la PSRAM se pide (`rom_sel`, `rom_a`, `rom_view`), RAM, entradas
   (`p_input_registers`), interrupciones (NMI, IM 1/2, vectores) y reloj de CPU (`p_cpu_ena`).
   Como la máquina se elige con 2 bits más una variante, hoy caben 7 mapas; para más habría que
   ampliar `machine`.
3. **Menú** (`menu.c`): en `scan_games` acepta el byte de máquina nuevo, añade los DIP (`NCFG`,
   `apply_dip`, items de configuración) y regenera la ROM con `bash menu/build.sh`.
4. **Vídeo** (`arc_render.vhd`): si es tilemap + sprites, intenta reutilizar el pipeline y aportar sólo
   la fórmula de mapeo (ver `gal_mode` y `jr`); si es otra cosa (mapa de bits, vector…) añade un
   proceso paralelo y un override de `p_out` (ver `inv`). Mantén el presupuesto de 858 ciclos por
   línea (ver [ARQUITECTURA.md](ARQUITECTURA.md), apartado 5).
5. **Sonido**: reutiliza el WSG si el juego lo usa; si no, o bien un módulo propio o muestras.
6. **Pines y reloj**: normalmente nada; todo está en `ARC_top.cst`.
7. **`ARC.gprj`**: añade los ficheros VHDL nuevos. **Scripts de simulación**: añádelos a la lista
   de `sim/run_arc.sh` (y a los otros `run_*.sh` que compilen el core).

### 2.3 CPU distinta del Z80

El T80 corre código 8080 sin cambios si el juego no usa instrucciones exclusivas del Z80 (Space
Invaders lo hace). Para 6502, 6809, 68000 o CPUs de sonido propias (8035…) **no hay hueco en la FPGA**
con el diseño actual; sería otro proyecto. El 8035 de Donkey Kong, por ejemplo, no cabe.

### 2.4 Lecciones al tocar el renderizador

- Tras un cambio, repite todas las comparaciones (Pac-Man, Ms. Pac-Man, Galaxian, Jr.) y vuelve a
  compilar los testbenches.
- Los eventos que la CPU cambia en cualquier momento (scroll, atributos) deben **copiarse al empezar el
  cuadro**, o el cuadro se parte.
- Si añades un cliente del puerto `gfx_*` bloquea al renderizador (como hace `inv`) o arbitra con
  cuidado: es un motor de una lectura a la vez.
- Escalar x1,5 con vecino más cercano hace que un píxel ocupe 1 o 2 de pantalla: no es un error.

## 3. Juegos candidatos

Los paquetes `ARC2` (`tools/mkarc2.py`) ya guardan en la SD las ROMs en bruto de estas familias; el
menú los ignora hasta que haya máquina.

| Familia | Juegos | Observaciones |
|---|---|---|
| Galaxian (variantes) | Moon Cresta (hecho), Galaxian partial, Galaxian Part X… | casi sólo `mkarc.py` |
| Namco Pac-Man (variantes) | Jr. Pac-Man (hecho), Pac-Man Plus (ROM sospechosa), Baby Pac-Man… | caso A |
| Konami Frogger / Amidar / Time Pilot / Pooyan | Z80 + sonido con AY-3-8910 y Z80 de sonido | habría que traer un segundo Z80 y un AY; probablemente no cabe |
| Nintendo Donkey Kong / Jr. | Z80 + 8035 de sonido | el 8035 no cabe |
| Taito/Midway 8080 | Space Invaders (hecho), Space Invaders Part II, Lunar Rescue… | 8080 + el mismo vídeo; cambia ROM, desplazador y sonido |
| Crazy Climber, Mr. Do!, Mario Bros. | Z80 | otros mapas y gráficos; ver su coste |

## 4. Checklist final de un juego nuevo

- [ ] `mkarc.py` comprueba CRC de cada ROM y genera el `.ARC` (195 sectores).
- [ ] El programa descifrado/reordenado coincide con la memoria que ve MAME (si había descifrado).
- [ ] Vídeo = MAME en los 4 modos de pantalla, 0 `OVERRUN`.
- [ ] Sonido verificado contra MAME (frecuencias, envolventes) o registrado el nivel de aproximación.
- [ ] Entradas y DIP mapeados; DIP por defecto probados en MAME.
- [ ] Síntesis: lógica < 100 %, 0 violaciones de timing; anotado en CLAUDE.md.
- [ ] Regresión de los juegos anteriores (renderizador y, si cambió `arc.vhd`, la simulación de Pengo
      hasta ~1,8 s, que debe pintar "1P 0 HI 20000 2P 0").
- [ ] CLAUDE.md actualizado con una sección del juego (mapa, particularidades, comandos de prueba,
      recursos).
- [ ] Probado en la placa (nada está "hecho" hasta entonces: indicar "sin probar" si falta).
