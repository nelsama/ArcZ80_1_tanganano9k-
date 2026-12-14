// menu.c : menu de la placa de arcades (Z80, SDCC, ROM de 8 KB en 0x0000).
//
// Lista los paquetes .ARC de la raiz de la SD (FAT32), muestra su titulo y
// carga el elegido: programa a la PSRAM, graficos y PROMs a sus RAMs. Luego
// lanza la maquina del juego. Perifericos: arc_menu_io.vhd (ventana 0xC000).
// Dibuja con los mismos tiles que los juegos: el codigo de tile es el ASCII.
typedef unsigned char u8;
typedef unsigned int u16;
typedef unsigned long u32;

#define REG(a) (*(volatile u8 *)(a))
#define SPI_D   REG(0xC000)   // W: byte a enviar   R: ultimo byte recibido
#define SPI_ST  REG(0xC001)   // W: bit0 CS, bit1 rapido   R: b7 ocupado, b6 PSRAM lista, b5 escritura pendiente
#define ADR_L   REG(0xC002)
#define ADR_H   REG(0xC003)
#define TGT     REG(0xC004)   // 0 PSRAM (programa y graficos), 3 PROMs
#define PAGE    REG(0xC00E)   // pagina de la PSRAM (bits 21:16): 0 programa, 1-4 graficos, 5-6 fuente del menu
#define DMA     REG(0xC005)   // copia 512 bytes de la SD
#define LAUNCH  REG(0xC006)   // 1 = Pac-Man/Ms. Pac-Man, 2 = Pengo, 3 = Galaxian, 5 = Jr. Pac-Man, 6 = Space Invaders, 7 = Moon Cresta
#define WRB     REG(0xC007)   // escribe un byte en el destino
#define RD_BURST REG(0xC00A)  // R: ultimo byte y pide otro
#define PADS    REG(0xC00B)
#define CFG_DISP REG(0xC008) // modo de imagen
#define CFG_DIPA REG(0xC009) // DIP A (Pac-Man 5080, Pengo DSW2, Galaxian DSW0)
#define CFG_DIPB REG(0xC00C) // DIP B (Pengo DSW1, Galaxian coinage)
#define CFG_MISC REG(0xC00D) // bits 1:0 volumen
#define VRAM    ((volatile u8 *)0x8000)
#define CRAM    ((volatile u8 *)0x8400)

#define B_UP 0x01
#define B_DOWN 0x02
#define B_LEFT 0x04
#define B_RIGHT 0x08
#define B_FIRE 0x10
#define B_START 0x20
#define B_COIN 0x80

#define MAXG 18
#define G_CONFIG 0xC0
#define COL_NORMAL 0
#define COL_SEL 1
#define COL_TITLE 2
#define COL_ERR 3

static u8 buf[512];
static u8 gmach[MAXG];
static u32 gcl[MAXG];
static char gname[MAXG][25];
static u8 ngames;
static u8 sdhc;

// --- fuente 5x7 (columnas, bit 0 arriba), ASCII 0x20-0x5F ----------------------
static const u8 font5x7[64][5] = {
  {0,0,0,0,0},{0,0,0x5F,0,0},{0,7,0,7,0},{0x14,0x7F,0x14,0x7F,0x14},
  {0x24,0x2A,0x7F,0x2A,0x12},{0x23,0x13,8,0x64,0x62},{0x36,0x49,0x55,0x22,0x50},{0,5,3,0,0},
  {0,0x1C,0x22,0x41,0},{0,0x41,0x22,0x1C,0},{0x14,8,0x3E,8,0x14},{8,8,0x3E,8,8},
  {0,0x50,0x30,0,0},{8,8,8,8,8},{0,0x60,0x60,0,0},{0x20,0x10,8,4,2},
  {0x3E,0x51,0x49,0x45,0x3E},{0,0x42,0x7F,0x40,0},{0x42,0x61,0x51,0x49,0x46},{0x21,0x41,0x45,0x4B,0x31},
  {0x18,0x14,0x12,0x7F,0x10},{0x27,0x45,0x45,0x45,0x39},{0x3C,0x4A,0x49,0x49,0x30},{1,0x71,9,5,3},
  {0x36,0x49,0x49,0x49,0x36},{6,0x49,0x49,0x29,0x1E},{0,0x36,0x36,0,0},{0,0x56,0x36,0,0},
  {8,0x14,0x22,0x41,0},{0x14,0x14,0x14,0x14,0x14},{0,0x41,0x22,0x14,8},{2,1,0x51,9,6},
  {0x32,0x49,0x79,0x41,0x3E},{0x7E,0x11,0x11,0x11,0x7E},{0x7F,0x49,0x49,0x49,0x36},{0x3E,0x41,0x41,0x41,0x22},
  {0x7F,0x41,0x41,0x22,0x1C},{0x7F,0x49,0x49,0x49,0x41},{0x7F,9,9,9,1},{0x3E,0x41,0x49,0x49,0x7A},
  {0x7F,8,8,8,0x7F},{0,0x41,0x7F,0x41,0},{0x20,0x40,0x41,0x3F,1},{0x7F,8,0x14,0x22,0x41},
  {0x7F,0x40,0x40,0x40,0x40},{0x7F,2,0x0C,2,0x7F},{0x7F,4,8,0x10,0x7F},{0x3E,0x41,0x41,0x41,0x3E},
  {0x7F,9,9,9,6},{0x3E,0x41,0x51,0x21,0x5E},{0x7F,9,0x19,0x29,0x46},{0x46,0x49,0x49,0x49,0x31},
  {1,1,0x7F,1,1},{0x3F,0x40,0x40,0x40,0x3F},{0x1F,0x20,0x40,0x20,0x1F},{0x3F,0x40,0x38,0x40,0x3F},
  {0x63,0x14,8,0x14,0x63},{7,8,0x70,8,7},{0x61,0x51,0x49,0x45,0x43},{0,0x7F,0x41,0x41,0},
  {2,4,8,0x10,0x20},{0,0x41,0x41,0x7F,0},{4,2,1,2,4},{0x40,0x40,0x40,0x40,0x40}
};

// --- SD (modo SPI) -------------------------------------------------------------
static u8 xfer(u8 b) {
  SPI_D = b;
  while (SPI_ST & 0x80) ;
  return SPI_D;
}
static u8 speed;                       // 0 lento, 2 rapido
static void deselect(void) { SPI_ST = speed | 1; xfer(0xFF); }
static u8 command(u8 c, u32 arg, u8 crc) {
  u8 i, r;
  deselect();
  SPI_ST = speed;
  xfer(0xFF);
  xfer(c | 0x40);
  xfer((u8)(arg >> 24)); xfer((u8)(arg >> 16)); xfer((u8)(arg >> 8)); xfer((u8)arg);
  xfer(crc);
  for (i = 0; i < 10; ++i) {
    r = xfer(0xFF);
    if (!(r & 0x80)) break;
  }
  return r;
}
static u8 sd_init(void) {
  u8 i, r, v2;
  u16 n;
  speed = 0;
  SPI_ST = 1;
  for (i = 0; i < 12; ++i) xfer(0xFF);
  for (n = 0; n < 50; ++n) if (command(0, 0, 0x95) == 1) break;
  if (n == 50) return 0;
  v2 = 0;
  if (command(8, 0x1AA, 0x87) == 1) {
    xfer(0xFF); xfer(0xFF); xfer(0xFF);
    if (xfer(0xFF) != 0xAA) return 0;
    v2 = 1;
  }
  r = 1;
  for (n = 0; n < 2000; ++n) {
    command(55, 0, 0xFF);
    r = command(41, v2 ? 0x40000000UL : 0, 0xFF);
    if (r == 0) break;
  }
  if (r) return 0;
  sdhc = 0;
  if (v2) {
    if (command(58, 0, 0xFF)) return 0;
    if (xfer(0xFF) & 0x40) sdhc = 1;
    xfer(0xFF); xfer(0xFF); xfer(0xFF);
  }
  if (!sdhc && command(16, 512, 0xFF)) return 0;
  speed = 2;
  deselect();
  return 1;
}
static u8 start_read(u32 lba) {
  u16 n;
  u8 r;
  if (!sdhc) lba <<= 9;
  if (command(17, lba, 0xFF)) return 0;
  for (n = 0; n < 20000; ++n) {
    r = xfer(0xFF);
    if (r == 0xFE) return 1;
    if (r != 0xFF) return 0;
  }
  return 0;
}
static u32 buf_lba;
static u8 sd_read(u32 lba) {
  u16 i;
  if (buf_lba == lba) return 1;
  buf_lba = 0xFFFFFFFFUL;
  if (!start_read(lba)) { deselect(); return 0; }
  i = RD_BURST;                        // devuelve el token y pide el primer byte
  for (i = 0; i < 512; ++i) buf[i] = RD_BURST;
  while (SPI_ST & 0x80) ;
  xfer(0xFF);
  deselect();
  buf_lba = lba;
  return 1;
}
static u8 sd_dma(u32 lba, u8 tgt, u16 addr) {
  if (!start_read(lba)) { deselect(); return 0; }
  ADR_L = (u8)addr;
  ADR_H = (u8)(addr >> 8);
  TGT = tgt;
  DMA = 0;
  while (SPI_ST & 0x80) ;
  xfer(0xFF); xfer(0xFF);
  deselect();
  return 1;
}

// escribe buf en el sector lba (solo configuracion)
static u8 sd_write(u32 lba) {
  u16 i;
  u8 r, ok = 0;
  buf_lba = 0xFFFFFFFFUL;
  if (!sdhc) lba <<= 9;
  if (command(24, lba, 0xFF) == 0) {
    xfer(0xFF); xfer(0xFE);
    for (i = 0; i < 512; ++i) xfer(buf[i]);
    xfer(0xFF); xfer(0xFF);
    r = xfer(0xFF);
    if ((r & 0x1F) == 5) {
      for (i = 0; i < 60000U; ++i) if (xfer(0xFF) == 0xFF) { ok = 1; break; }
    }
  }
  deselect();
  return ok;
}

// --- FAT32 (solo lectura) ---------------------------------------------------------
#define RD16(o) (*(u16 *)(buf + (o)))
static u32 RD32(u16 o) { return RD16(o) | ((u32)RD16(o + 2) << 16); }
static u32 fat_lba, data_lba, root_cl;
static u8 spc;
static u32 cur_cl, cur_lba;
static u8 cur_sec;

static u8 is_fat32(void) {
  return buf[510] == 0x55 && buf[511] == 0xAA && RD16(11) == 512 &&
         RD16(17) == 0 && RD16(22) == 0 && RD32(36) != 0 && buf[13] != 0;
}
static u8 fat_mount(void) {
  u32 part = 0;
  buf_lba = 0xFFFFFFFFUL;
  if (!sd_read(0)) return 0;
  if (!is_fat32()) {
    part = RD32(454);                  // primera particion del MBR
    if (part == 0 || !sd_read(part) || !is_fat32()) return 0;
  }
  spc = buf[13];
  fat_lba = part + RD16(14);
  data_lba = fat_lba + RD32(36) * buf[16];
  root_cl = RD32(44);
  return 1;
}
static void seek_cl(u32 cl) {
  cur_cl = cl;
  cur_sec = 0;
  cur_lba = data_lba + (cur_cl - 2) * spc;
}
// siguiente sector del fichero o directorio; 0 = fin de la cadena o error
static u8 advance(void) {
  u32 n;
  if (++cur_sec != spc) { ++cur_lba; return 1; }
  if (!sd_read(fat_lba + (cur_cl >> 7))) return 0;
  n = RD32(((u16)cur_cl & 127) << 2) & 0x0FFFFFFFUL;
  if (n < 2 || n >= 0x0FFFFFF7UL) return 0;
  seek_cl(n);
  return 1;
}

// --- pantalla ---------------------------------------------------------------------
// Tilemap de Pac-Man / Pengo: 28 x 36 tiles en vertical (sx, sy).
static u16 cell(u8 sx, u8 sy) {
  u8 col = sy - 2, row = 29 - sx;
  if (sy < 2 || sy >= 34) return row + ((u16)(col & 31) << 5);
  return col + ((u16)row << 5);
}
static void putc_at(u8 sx, u8 sy, u8 ch, u8 color) {
  u16 o = cell(sx, sy);
  if (ch >= 'a' && ch <= 'z') ch -= 32;
  VRAM[o] = ch;
  CRAM[o] = color;
}
static void puts_at(u8 sx, u8 sy, const char *s, u8 color) {
  while (*s && sx < 28) putc_at(sx++, sy, *s++, color);
}
static void clear_line(u8 sy) {
  u8 x;
  for (x = 0; x < 28; ++x) putc_at(x, sy, ' ', COL_NORMAL);
}
static void clear_screen(void) {
  u16 i;
  for (i = 0; i < 1024; ++i) { VRAM[i] = ' '; CRAM[i] = 0; }
}
static void put_dec(u8 sx, u8 sy, u8 v, u8 color) {
  putc_at(sx, sy, v >= 100 ? '0' + v / 100 : ' ', color);
  putc_at(sx + 1, sy, v >= 10 ? '0' + (v / 10) % 10 : ' ', color);
  putc_at(sx + 2, sy, '0' + v % 10, color);
}

// dato a un destino (RAM de tiles / sprites / PROMs) con la direccion automatica
static void set_dst(u8 tgt, u16 addr) { ADR_L = (u8)addr; ADR_H = (u8)(addr >> 8); TGT = tgt; }

// Fuente, lookup y paleta del menu. Los juegos las sustituyen al cargarse (la fuente va aparte,
// en las paginas 5 y 6 de la PSRAM, y no se pisa).
// Los tiles se leen por la PSRAM en dos disposiciones (tools/gfxconv.py):
//   pagina 5: tiles por columna, una palabra por (codigo, x): pixel y en los bits 2y+1:2y
//   pagina 6: tiles por fila,    una palabra por (codigo, y): pixel x en los bits 2x+1:2x
// El glifo ocupa las columnas x = 0..4 (bit x de g[6 - y]) y las filas y = 2..6; el pixel vale 1.
static void init_gfx(void) {
  u8 c, k, v, yy;
  u16 w, m, j;
  const u8 *g;
  while (!(SPI_ST & 0x40)) ;                           // PSRAM lista
  // pagina 5: tiles por columna. Palabra (codigo, x=k): pixel y (2..6) = bit k de g[6-y]
  PAGE = 5;
  set_dst(0, 0);
  for (j = 0; j < 32 * 8; ++j) { WRB = 0; WRB = 0; }   // codigos 0x00-0x1F vacios
  for (c = 0; c < 64; ++c) {
    g = font5x7[c];
    for (k = 0; k < 8; ++k) {
      w = 0;
      for (yy = 6; yy >= 2; --yy) w = (w << 2) | ((g[6 - yy] >> k) & 1);
      w <<= 4;
      WRB = (u8)w;
      WRB = (u8)(w >> 8);
    }
  }
  // pagina 6: tiles por fila. Palabra (codigo, y=k): pixel x (0..6) = bit x de g[6-k] (k = 2..6)
  PAGE = 6;
  set_dst(0, 0);
  for (j = 0; j < 32 * 8; ++j) { WRB = 0; WRB = 0; }
  for (c = 0; c < 64; ++c) {
    g = font5x7[c];
    for (k = 0; k < 8; ++k) {
      w = 0;
      if (k >= 2 && k <= 6) {
        v = g[6 - k];
        for (m = 1; v; m <<= 2, v >>= 1) if (v & 1) w |= m;
      }
      WRB = (u8)w;
      WRB = (u8)(w >> 8);
    }
  }
  // lookup: color c -> pixel 1 en el color c+1 de la paleta
  set_dst(3, 0);
  for (c = 0; c < 64; ++c) { WRB = 0; WRB = (c & 3) + 1; WRB = (c & 3) + 1; WRB = (c & 3) + 1; }
  // paleta (BBGGGRRR): negro, blanco, amarillo, rojo, verde
  set_dst(3, 512);
  WRB = 0x00; WRB = 0xFF; WRB = 0x3F; WRB = 0x07; WRB = 0x38; WRB = 0xF8;
}

// --- lista de juegos ----------------------------------------------------------
// Directorio actual y pila de padres (carpetas anidadas hasta 4 niveles).
static u32 cur_dir, dstack[4];
static u8 depth;

// gmach: 1/2 = juego, 0 = carpeta (".." = subir)
static u8 scan_games(void) {
  u8 i, k, found;
  u16 o;
  u32 cl;
  ngames = 0;
  if (depth) {
    gcl[0] = 0; gmach[0] = 0; gname[0][0] = '.'; gname[0][1] = '.'; gname[0][2] = 0;
    ngames = 1;
  }
  seek_cl(cur_dir);
  for (;;) {
    if (!sd_read(cur_lba)) return 0;
    for (o = 0; o < 512; o += 32) {
      u8 *p = buf + o;
      if (p[0] == 0) goto done;
      if (p[0] == 0xE5 || p[0] == '.' || (p[11] & 0x0E)) continue;   // borrado, . .., LFN, oculto, etiqueta
      if (ngames == MAXG - 1) goto done;
      cl = ((u32)RD16(o + 20) << 16) | RD16(o + 26);
      if (cl < 2) continue;
      if (p[11] & 0x10) {                                 // carpeta: "[NAME]"
        gname[ngames][0] = '[';
        for (i = 0; i < 8 && p[i] != ' '; ++i) gname[ngames][i + 1] = p[i];
        gname[ngames][i + 1] = ']';
        gname[ngames][i + 2] = 0;
        gmach[ngames] = 0;
      } else {
        if (p[8] != 'A' || p[9] != 'R' || p[10] != 'C' || RD32(o + 28) < 195UL * 512) continue;
        for (i = 0; i < 8 && p[i] != ' '; ++i) gname[ngames][i] = p[i];
        gname[ngames][i] = 0;
        gmach[ngames] = 0xFE;                             // por verificar
      }
      gcl[ngames] = cl;
      ++ngames;
    }
    if (!advance()) break;
  }
done:
  // titulo y maquina de la cabecera de cada paquete; las carpetas pasan tal cual
  found = 0;
  for (i = 0; i < ngames; ++i) {
    if (gmach[i] == 0xFE) {
      seek_cl(gcl[i]);
      if (!sd_read(cur_lba)) return 0;
      if (!(buf[0] == 'A' && buf[1] == 'R' && buf[2] == 'C' && buf[3] == '3' &&
            ((buf[4] >= 1 && buf[4] <= 3) || buf[4] == 5 || buf[4] == 6 || buf[4] == 7))) continue;
      gmach[i] = buf[4];
      for (k = 0; k < 24; ++k) gname[i][k] = buf[8 + k];
      gname[i][24] = 0;
    }
    if (i != found) {                   // compacta la lista
      gcl[found] = gcl[i]; gmach[found] = gmach[i];
      for (k = 0; k < 25; ++k) gname[found][k] = gname[i][k];
    }
    ++found;
  }
  ngames = found;
  gcl[ngames] = 0; gmach[ngames] = G_CONFIG;                // ultima fila: configuracion
  { const char *c = "* CONFIGURATION *"; for (k = 0; c[k]; ++k) gname[ngames][k] = c[k]; gname[ngames][k] = 0; }
  ++ngames;
  return 1;
}

// --- carga de un paquete ----------------------------------------------------------
// sectores: 1-128 programa, 129-192 graficos (paginas 1-4 de la PSRAM, 16 sectores cada una),
// 193 lookup+ondas, 194 paleta
static u8 load_game(u8 g) {
  u8 n, tgt, pg;
  u16 addr, k;
  while (!(SPI_ST & 0x40)) ;                          // PSRAM lista
  seek_cl(gcl[g]);
  for (n = 1; n <= 194; ++n) {
    if (!advance()) return 0;
    tgt = 0; pg = 0;
    if (n <= 128)      { addr = (u16)(n - 1) << 9; }
    else if (n <= 192) { pg = 1 + ((n - 129) >> 4); addr = (u16)((n - 129) & 15) << 9; }
    else               { tgt = 3; addr = (n == 193) ? 0 : 512; }
    PAGE = pg;
    if (!sd_dma(cur_lba, tgt, addr)) return 0;
    k = n;
    if ((k & 7) == 0) { put_dec(12, 20, (u8)(k * 100 / 194), COL_TITLE); putc_at(15, 20, '%', COL_TITLE); }
  }
  PAGE = 0;
  while (SPI_ST & 0x20) ;                             // ultima palabra a la PSRAM
  return 1;
}

static u8 wait_press(void) {
  u8 p, q;
  u16 d;
  do { p = PADS; } while (p & (B_UP | B_DOWN | B_LEFT | B_RIGHT | B_FIRE | B_START | B_COIN));
  for (d = 0; d < 2500; ++d) ;
  for (;;) {
    p = PADS & (B_UP | B_DOWN | B_LEFT | B_RIGHT | B_FIRE | B_START | B_COIN);
    if (p) {
      for (d = 0; d < 1200; ++d) ;                    // antirrebote (~10 ms)
      q = PADS & (B_UP | B_DOWN | B_LEFT | B_RIGHT | B_FIRE | B_START | B_COIN);
      if (q) return q;
    }
  }
}

static void message(const char *m, u8 color) {
  clear_line(30);
  puts_at(2, 30, m, color);
}

// --- configuracion ------------------------------------------------------------------
// cfg: 0 imagen, 1 volumen, 2 DIP Pac-Man, 3 Pengo DSW2 (monedas), 4 Pengo DSW1,
//      5 Galaxian DSW0, 6 Galaxian monedas (bits 7:6), 7 Space Invaders (IN2: vidas b1-0, bonus b3)
#define NCFG 8
static u8 cfg[NCFG];
static const u8 cfg_def[NCFG] = { 0, 0, 0xC9, 0xCC, 0xB0, 0x04, 0x00, 0x00 };
static u32 cfg_lba;                 // sector del fichero ARCCFG.BIN (0 = no existe)

typedef struct { const char *name; u8 idx, mask, n; const u8 *vals; const char *const *txt; } item_t;

static const char *const t_disp[] = { "X1.5 VERTICAL", "X1 NATIVE", "MONITOR CW X2", "MONITOR CCW X2" };
static const char *const t_vol[]  = { "100 %", "50 %", "25 %", "MUTE" };
static const char *const t_pl[]   = { "1", "2", "3", "5" };
static const char *const t_pb[]   = { "10000", "15000", "20000", "NONE" };
static const char *const t_pc[]   = { "2 COINS/1 CREDIT", "1 COIN/1 CREDIT", "1 COIN/2 CREDITS", "FREE PLAY" };
static const char *const t_nh[]   = { "NORMAL", "HARD" };
static const char *const t_gn[]   = { "NORMAL", "ALTERNATE" };
static const char *const t_el[]   = { "2", "3", "4", "5" };
static const char *const t_eb[]   = { "30000", "50000" };
static const char *const t_ed[]   = { "EASY", "MEDIUM", "HARD", "HARDEST" };
static const char *const t_on[]   = { "ON", "OFF" };
static const char *const t_ec[]   = { "4 COINS/1 CREDIT", "3 COINS/1 CREDIT", "2 COINS/1 CREDIT", "1 COIN/1 CREDIT", "1 COIN/2 CREDITS", "1 COIN/3 CREDITS" };
static const char *const t_gl[]   = { "2", "3" };
static const char *const t_gb[]   = { "7000", "10000", "12000", "20000" };
static const char *const t_gc[]   = { "1 COIN/1 CREDIT", "2 COINS/1 CREDIT", "1 COIN/2 CREDITS", "FREE PLAY" };
static const char *const t_il[]   = { "3", "4", "5", "6" };
static const char *const t_ib[]   = { "1500", "1000" };
static const u8 v_01[] = { 0, 1, 2, 3 };
static const u8 v_pl[] = { 0x00, 0x04, 0x08, 0x0C };
static const u8 v_pb[] = { 0x00, 0x10, 0x20, 0x30 };
static const u8 v_pc[] = { 0x03, 0x01, 0x02, 0x00 };
static const u8 v_nh[] = { 0x40, 0x00 };
static const u8 v_gn[] = { 0x80, 0x00 };
static const u8 v_el[] = { 0x18, 0x10, 0x08, 0x00 };
static const u8 v_eb[] = { 0x00, 0x01 };
static const u8 v_ed[] = { 0xC0, 0x80, 0x40, 0x00 };
static const u8 v_on[] = { 0x00, 0x02 };
static const u8 v_ec[] = { 0x00, 0x88, 0x44, 0xCC, 0x22, 0xAA };
static const u8 v_gl[] = { 0x00, 0x04 };
static const u8 v_gb[] = { 0, 1, 2, 3 };
static const u8 v_gc[] = { 0x00, 0x40, 0x80, 0xC0 };
static const u8 v_ib[] = { 0x00, 0x08 };
#define NITEMS 17
static const item_t items[NITEMS] = {
  { "DISPLAY",   0, 0x03, 4, v_01, t_disp },
  { "VOLUME",    1, 0x03, 4, v_01, t_vol },
  { "PAC LIVES", 2, 0x0C, 4, v_pl, t_pl },
  { "PAC BONUS", 2, 0x30, 4, v_pb, t_pb },
  { "PAC COIN",  2, 0x03, 4, v_pc, t_pc },
  { "PAC LEVEL", 2, 0x40, 2, v_nh, t_nh },
  { "PAC NAMES", 2, 0x80, 2, v_gn, t_gn },
  { "PEN LIVES", 4, 0x18, 4, v_el, t_el },
  { "PEN BONUS", 4, 0x01, 2, v_eb, t_eb },
  { "PEN LEVEL", 4, 0xC0, 4, v_ed, t_ed },
  { "PEN DEMO",  4, 0x02, 2, v_on, t_on },
  { "PEN COIN",  3, 0xFF, 6, v_ec, t_ec },
  { "GAL LIVES", 5, 0x04, 2, v_gl, t_gl },
  { "GAL BONUS", 5, 0x03, 4, v_gb, t_gb },
  { "GAL COIN",  6, 0xC0, 4, v_gc, t_gc },
  { "INV LIVES", 7, 0x03, 4, v_01, t_il },
  { "INV BONUS", 7, 0x08, 2, v_ib, t_ib }
};
#define ROW_SAVE NITEMS
#define ROW_BACK (NITEMS + 1)
#define CFG_Y 5

static u8 opt_get(const item_t *it) {
  u8 i, v = cfg[it->idx] & it->mask;
  for (i = 0; i < it->n; ++i) if (it->vals[i] == v) return i;
  return 0;
}
static void apply_hw(void) { CFG_DISP = cfg[0]; CFG_MISC = cfg[1]; }
static void apply_dip(u8 m) {
  if (m == 1 || m == 5) CFG_DIPA = cfg[2];                 // 5 = Jr. Pac-Man: mismos DIP que Pac-Man
  else if (m == 2) { CFG_DIPA = cfg[3]; CFG_DIPB = cfg[4]; }
  else if (m == 3 || m == 7) { CFG_DIPA = cfg[5]; CFG_DIPB = cfg[6]; }
  else if (m == 6) CFG_DIPA = cfg[7];
}

// busca ARCCFG.BIN en la raiz; deja cfg_lba (0 si no esta)
static void find_cfg(void) {
  u16 o;
  u8 i;
  cfg_lba = 0;
  seek_cl(root_cl);
  for (;;) {
    if (!sd_read(cur_lba)) return;
    for (o = 0; o < 512; o += 32) {
      const u8 *p = buf + o;
      static const char nm[] = "ARCCFG  BIN";
      if (p[0] == 0) return;
      if (p[0] == 0xE5 || (p[11] & 0x1E)) continue;
      for (i = 0; i < 11 && p[i] == (u8)nm[i]; ++i) ;
      if (i == 11) {
        u32 cl = ((u32)RD16(o + 20) << 16) | RD16(o + 26);
        if (cl >= 2) { seek_cl(cl); cfg_lba = cur_lba; }
        return;
      }
    }
    if (!advance()) return;
  }
}
static void load_cfg(void) {
  u8 i;
  for (i = 0; i < NCFG; ++i) cfg[i] = cfg_def[i];
  find_cfg();
  if (cfg_lba && sd_read(cfg_lba) && buf[0] == 'A' && buf[1] == 'C' && buf[2] == 'F' && buf[3] == 'G' && buf[4] == 1)
    for (i = 0; i < NCFG; ++i) cfg[i] = buf[5 + i];
  apply_hw();
}
static u8 save_cfg(void) {
  u8 i;
  if (!cfg_lba || !sd_read(cfg_lba)) return 0;
  buf[0] = 'A'; buf[1] = 'C'; buf[2] = 'F'; buf[3] = 'G'; buf[4] = 1;
  for (i = 0; i < NCFG; ++i) buf[5 + i] = cfg[i];
  return sd_write(cfg_lba);
}

static void draw_item(u8 i, u8 sel) {
  u8 x, c = (i == sel) ? COL_SEL : COL_NORMAL, y = CFG_Y + i;
  const char *t;
  putc_at(1, y, i == sel ? '>' : ' ', COL_SEL);
  if (i < NITEMS) {
    t = items[i].name;
    for (x = 3; x < 13; ++x) putc_at(x, y, *t ? *t++ : ' ', c);
    t = items[i].txt[opt_get(&items[i])];
  } else {
    t = (i == ROW_SAVE) ? "SAVE TO SD CARD" : "BACK";
    x = 3;
  }
  if (i < NITEMS) x = 13;
  for (; x < 28; ++x) putc_at(x, y, *t ? *t++ : ' ', c);
}

static void config_menu(void) {
  u8 sel = 0, i, b;
  const item_t *it;
  clear_screen();
  puts_at(7, 2, "CONFIGURATION", COL_TITLE);
  puts_at(1, 33, "L/R CHANGE  FIRE SELECT", COL_NORMAL);
  for (i = 0; i < NITEMS + 2; ++i) draw_item(i, sel);
  for (;;) {
    b = wait_press();
    if ((b & B_UP) && sel) { --sel; draw_item(sel + 1, sel); draw_item(sel, sel); }
    else if ((b & B_DOWN) && sel < ROW_BACK) { ++sel; draw_item(sel - 1, sel); draw_item(sel, sel); }
    else if (sel < NITEMS && (b & (B_LEFT | B_RIGHT | B_FIRE | B_START | B_COIN))) {
      it = &items[sel];
      i = opt_get(it);
      if (b & B_LEFT) i = i ? i - 1 : it->n - 1;
      else i = (i + 1 == it->n) ? 0 : i + 1;
      cfg[it->idx] = (cfg[it->idx] & ~it->mask) | it->vals[i];
      apply_hw();
      draw_item(sel, sel);
    } else if (sel == ROW_SAVE && (b & (B_FIRE | B_START | B_COIN))) {
      clear_line(31);
      puts_at(3, 31, "SAVING...", COL_NORMAL); clear_line(31); if (save_cfg()) puts_at(3, 31, "SAVED", COL_TITLE); else puts_at(3, 31, "SAVE ERROR (ARCCFG.BIN?)", COL_ERR);
    } else if (sel == ROW_BACK && (b & (B_FIRE | B_START | B_COIN))) return;
  }
}


// Cada celda se escribe una sola vez con su valor final (sin borrar antes), y al mover
// el cursor solo se redibujan las dos filas que cambian: asi no hay parpadeo.
static void draw_row(u8 i, u8 sel) {
  u8 x = 3, c = (i == sel) ? COL_SEL : COL_NORMAL;
  const char *n = gname[i];
  putc_at(0, 8 + i, ' ', COL_NORMAL);
  putc_at(1, 8 + i, i == sel ? '>' : ' ', COL_SEL);
  putc_at(2, 8 + i, ' ', COL_NORMAL);
  if (i < ngames) for (; *n && x < 28; ++x) putc_at(x, 8 + i, *n++, c);
  for (; x < 28; ++x) putc_at(x, 8 + i, ' ', COL_NORMAL);
}

static void draw_list(u8 sel) {
  u8 i;
  for (i = 0; i < MAXG; ++i) draw_row(i, sel);
}

static void header(void) {
  clear_screen();
  puts_at(7, 4, "ARCADE BOARD", COL_TITLE);
  puts_at(2, 6, "SELECT A GAME", COL_NORMAL);
  puts_at(1, 33, "UP/DOWN + FIRE TO START", COL_NORMAL);
}

void main(void) {
  u8 sel, b, ok, first = 1;
  buf_lba = 0xFFFFFFFFUL;
  init_gfx();
  for (;;) {
    header();
    message("READING SD CARD...", COL_NORMAL);
    ok = sd_init() && fat_mount();
    if (!ok) { message("SD CARD ERROR - PRESS FIRE", COL_ERR); wait_press(); continue; }
    if (first) { first = 0; load_cfg(); }
    depth = 0; cur_dir = root_cl;
    for (;;) {                                            // navega por carpetas hasta elegir un juego
      message("READING SD CARD...", COL_NORMAL);
      if (!scan_games()) { message("SD CARD ERROR - PRESS FIRE", COL_ERR); wait_press(); ok = 0; break; }
      if (!ngames) { message("NO GAMES (.ARC) HERE - FIRE", COL_ERR); wait_press(); ok = 0; break; }
      message("", COL_NORMAL);
      sel = 0;
      draw_list(sel);
      for (;;) {
        b = wait_press();
        if ((b & B_UP) && sel) { --sel; draw_row(sel + 1, sel); draw_row(sel, sel); }
        else if ((b & B_DOWN) && sel + 1 < ngames) { ++sel; draw_row(sel - 1, sel); draw_row(sel, sel); }
        else if (b & (B_FIRE | B_START | B_COIN)) break;
      }
      if (gmach[sel] == G_CONFIG) { config_menu(); header(); continue; }
      if (gmach[sel]) break;                              // es un juego
      if (gname[sel][0] == '.') cur_dir = dstack[--depth];   // ".."
      else if (depth < 4) { dstack[depth++] = cur_dir; cur_dir = gcl[sel]; }
    }
    if (!ok) continue;
    message("LOADING...", COL_TITLE);
    if (load_game(sel)) {
      apply_dip(gmach[sel]);
      LAUNCH = gmach[sel];
      for (;;) ;
    }
    message("LOAD ERROR - PRESS FIRE", COL_ERR);
    wait_press();
  }
}
