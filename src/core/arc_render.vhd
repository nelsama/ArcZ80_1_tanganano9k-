--
-- Pengo en Tang Nano 9K: renderizador de video en el dominio HDMI.
-- (Escrito para el port de Pac-Man; adaptado a Pengo: ROMs de 8 KB con
-- banco de graficos, lookup con banco de tabla de color y paleta de 32
-- colores con banco de paleta. Direcciones de Pengo: 0x8000 VRAM, 0x8400
-- color, 0x8FF0 atributos de sprite, 0x9020 posiciones.)
--
-- Sustituye al framebuffer. En vez de guardar la imagen que genera el
-- core (que no cabe a 4 bpp en la BSRAM), se dibuja directamente ya
-- girada, a 27 MHz, a partir de una copia propia de la memoria de video:
--
--   * El core exporta cada escritura de la CPU (espia O_SNP_*). Aqui se
--     pasan al dominio de pixel (toggle + dato retenido; las escrituras
--     de la CPU distan >= 1 us) y se aplican a:
--        vram  1024 x 8   codigos de tile        (0x8000-0x83FF)
--        cram  1024 x 8   color de tile          (0x8400-0x87FF)
--        attr    16 x 8   codigo/flip/color spr  (0x8FF0-0x8FFF)
--        xy      16 x 8   posicion de sprites    (0x9020-0x902F)
--   * Tiles: se calculan pixel a pixel (VRAM -> ROM de tiles -> lookup).
--   * Sprites: durante cada linea HDMI se prepara un buffer de COLUMNA
--     (la linea HDMI siguiente = una columna nativa del core) con los
--     sprites 1..6 (ROM de sprites -> lookup); el de numero menor encima.
--   * Color final: paleta de 32 colores con las resistencias del original
--     -> RGB 24 bit.
--   * Bancos (latch 0x9040, dominio core, cambian pocas veces): se pasan al
--     dominio de pixel con dos registros.
--       gfxbank -> bit 12 de las ROMs de tiles y sprites
--       ctbank  -> bit 7 del indice del lookup {ctbank, color(4:0), pixel}
--       palbank -> bit 4 del indice de la paleta {palbank, lookup(3:0)}
--
-- Coordenadas
--   nativas (las del core): x = pixel en la linea 0..287, y = linea 0..223
--   pantalla 720x480, ROT90 y escala S = SC_NUM/SC_DEN:
--     x = floor((sy - Y_OFF) / S),  y = 223 - floor((sx - X_OFF) / S)
--
-- La referencia de todas las formulas es tools/render_model.py, que se
-- valida contra la imagen real del core (sim/tb_golden.vhd).
--
-- El bit FLIP (pantalla invertida del modo cocktail) no se aplica: el
-- mueble vertical nunca lo activa.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity arc_render is
  generic (
    -- Posicion de sprites, medida sobre el core original (tools/spr_fit.py):
    --   x nativa = SXC - X
    --   y nativa = Y - SYC       (sprites 3..6)
    --   y nativa = Y - SYC + 1   (sprites 1 y 2, leidos antes de que avance
    --                             el contador de lineas)
    --   visibles solo en x = SXC-256 .. SXC-1 (buffer de linea de 256)
    --   los sprites 0 y 7 no se dibujan (el hardware solo tiene 6 ranuras)
    SXC    : integer := 272;
    SYC    : integer := 31;
    -- Escala de la imagen en pantalla = SC_NUM / SC_DEN (vecino mas
    -- cercano). 1/1 = tamano nativo 224x288; 6/5 = +20 % (269x346);
    -- 3/2 = +50 % (336x432). El alto no puede pasar de 480.
    SC_NUM : integer := 3;
    SC_DEN : integer := 2
  );    
  port (
    -- dominio del core
    clk_core : in  std_logic;
    snp_we   : in  std_logic;
    snp_xy   : in  std_logic;
    snp_a    : in  std_logic_vector(11 downto 0);
    snp_d    : in  std_logic_vector(7 downto 0);
    gfxbank  : in  std_logic;
    mc_mode  : in  std_logic;   -- '1' = Moon Cresta (extension de graficos de Galaxian)
    mc_gbk   : in  std_logic_vector(2 downto 0);   -- bancos de graficos de Moon Cresta (A000-A002)
    spr_en   : in  std_logic;   -- '0' = sin sprites (menu)
    gal_mode : in  std_logic;   -- '1' = hardware Galaxian (maquina 3)
    inv_mode : in  std_logic := '0';   -- '1' = Space Invaders (mapa de bits de 1 bit por pixel en la RAM del top)
    iv_ra    : out std_logic_vector(12 downto 0);   -- lectura de la RAM de Space Invaders (dominio de pixel, 1 ciclo de latencia)
    iv_rq    : in  std_logic_vector(7 downto 0) := (others => '0');
    disp     : in  std_logic_vector(1 downto 0);   -- modo de imagen: 0 = x1,5 vertical, 1 = x1, 2/3 = x2 para monitor girado
    ctbank   : in  std_logic;
    palbank  : in  std_logic;
    -- carga de las RAMs de graficos y PROMs (dominio del core)
    ld_we    : in  std_logic;
    ld_tgt   : in  std_logic_vector(1 downto 0);   -- 3 PROMs (1 y 2 ya no se usan: tiles y sprites van por la PSRAM)
    ld_a     : in  std_logic_vector(15 downto 0);
    ld_d     : in  std_logic_vector(7 downto 0);
    -- lectura de graficos de la PSRAM (dominio de pixel; peticion y ack por toggle)
    gfx_req  : out std_logic;
    gfx_a    : out std_logic_vector(21 downto 0);   -- direccion de byte (par)
    gfx_ack  : in  std_logic;
    gfx_d    : in  std_logic_vector(15 downto 0);
    -- dominio de pixel (27 MHz)
    clk_pix  : in  std_logic;
    out_r    : out std_logic_vector(7 downto 0);
    out_g    : out std_logic_vector(7 downto 0);
    out_b    : out std_logic_vector(7 downto 0);
    out_hs   : out std_logic;
    out_h    : out unsigned(9 downto 0);   -- contadores 4 ciclos despues de h / v: hdmi_tx
    out_v    : out unsigned(9 downto 0);   -- los quiere 2 ciclos antes que hs/vs/de/rgb
    out_vs   : out std_logic;
    out_de   : out std_logic
  );
end;

architecture RTL of arc_render is

  -- 720x480 @ 60 Hz (CEA-861 formato 2/3)
  constant H_VIS   : integer := 720;
  constant H_FP    : integer := 16;
  constant H_SYNC  : integer := 62;
  constant H_TOTAL : integer := 858;
  constant V_VIS   : integer := 480;
  constant V_FP    : integer := 9;
  constant V_SYNC  : integer := 6;
  constant V_TOTAL : integer := 525;

  -- tamano en pantalla: ceil(nativo * S), para que se vea todo el nativo
  constant DST_W   : integer := (224 * SC_NUM + SC_DEN - 1) / SC_DEN;
  constant DST_H   : integer := (288 * SC_NUM + SC_DEN - 1) / SC_DEN;
  constant X_OFF   : integer := (H_VIS - DST_W) / 2;
  constant Y_OFF   : integer := (V_VIS - DST_H) / 2;

  -- floor(n / S) = floor(n * SC_DEN / SC_NUM) sin divisor: se multiplica
  -- por el reciproco 2^18/SC_NUM redondeado hacia arriba (exacto para
  -- n * SC_DEN < 2^18 / SC_NUM, de sobra para n < 480).
  constant RCP     : integer := (2**18 + SC_NUM - 1) / SC_NUM;

  function unscale (n : integer) return integer is
  begin
    return (n * SC_DEN * RCP) / 2**18;
  end function;

  -- ------------------------------------------------------------------
  -- CDC de escrituras
  -- ------------------------------------------------------------------
  signal c_hold   : std_logic_vector(20 downto 0) := (others => '0');  -- xy & a & d
  signal c_tog    : std_logic := '0';
  signal p_tog    : std_logic_vector(2 downto 0) := (others => '0');
  signal ev_we    : std_logic := '0';
  signal ev_xy    : std_logic := '0';
  signal ev_a     : std_logic_vector(11 downto 0) := (others => '0');
  signal ev_d     : std_logic_vector(7 downto 0) := (others => '0');

  attribute syn_preserve : boolean;
  attribute syn_preserve of p_tog : signal is true;

  -- bancos sincronizados al dominio de pixel
  signal bank_s1, bank_s2 : std_logic_vector(2 downto 0) := (others => '0');
  signal gfx_b, ct_b, pal_b : std_logic;
  signal mc_s1, mc_s2 : std_logic := '0';
  signal mg_s1, mg_s2 : std_logic_vector(2 downto 0) := (others => '0');
  signal tx_code : std_logic_vector(7 downto 0);
  signal tx_bank : std_logic;
  signal sx_code : std_logic_vector(5 downto 0);
  signal sx_bank : std_logic;

  -- ------------------------------------------------------------------
  -- Memoria de video propia
  -- ------------------------------------------------------------------
  type ram1k_t is array (0 to 1023) of std_logic_vector(7 downto 0);
  type ram2k_t is array (0 to 2047) of std_logic_vector(7 downto 0);
  type reg16_t is array (0 to 15)   of std_logic_vector(7 downto 0);
  signal vram  : ram2k_t;
  signal cram  : ram1k_t;
  signal attr  : reg16_t := (others => (others => '0'));
  signal xy    : reg16_t := (others => (others => '0'));
  -- Galaxian: RAM de objetos 0x5800-0x58FF (llega como 0x400-0x4FF en cram)
  --   0x00-0x3F  por columna: par = scroll Y, impar = color
  --   0x40-0x5F  8 sprites x (Y, codigo/flip, color, X)
  --   0x60-0x7F  8 balas x (-, Y, -, X)
  type reg32_t is array (0 to 31) of std_logic_vector(7 downto 0);
  signal gscr  : reg32_t := (others => (others => '0'));
  signal gcol  : reg32_t := (others => (others => '0'));
  signal gspr  : reg32_t := (others => (others => '0'));
  signal gblt  : reg32_t := (others => (others => '0'));
  -- Jr. Pac-Man (jr = maquina 1 + variante): las columnas 2..33 son un mapa de 54 filas con scroll vertical
  -- (py = (y + scroll) mod 432), el color de tile va por columna (RAM de video 0x000-0x01F) y las columnas
  -- laterales 34,35,0,1 tienen su atributo en 0x780-0x7FF
  type reg5x32_t  is array (0 to 31)  of std_logic_vector(4 downto 0);
  type reg5x128_t is array (0 to 127) of std_logic_vector(4 downto 0);
  signal jr      : std_logic := '0';
  signal jcol    : reg5x32_t  := (others => (others => '0'));
  signal jside   : reg5x128_t := (others => (others => '0'));
  signal jr_scr  : unsigned(7 downto 0) := (others => '0');
  -- copia de los registros de sprites y del scroll tomada al empezar cada cuadro HDMI: la CPU los escribe en cualquier
  -- momento (su cuadro no esta sincronizado con el de HDMI) y, usados en vivo, partian el cuadro en dos mitades con
  -- valores distintos (una "ola" que recorre la imagen durante el scroll de Jr. Pac-Man)
  signal xy_f, attr_f : reg16_t := (others => (others => '0'));
  signal jr_scr_f : unsigned(7 downto 0) := (others => '0');
  signal jsl0, jsl1 : unsigned(7 downto 0) := (others => '0');   -- scroll con el que se prelee cada banco
  signal tf_jr0  : unsigned(4 downto 0) := (others => '0');       -- fila de tile de la primera casilla (modo columna)
  signal tf_yq   : unsigned(8 downto 0) := (others => '0');       -- (y + scroll) mod 432 de la fila nativa (modo fila)
  signal t1_jc, t2_jc : std_logic_vector(4 downto 0) := (others => '0');

  -- ------------------------------------------------------------------
  -- Raster
  -- ------------------------------------------------------------------
  signal h    : integer range 0 to H_TOTAL - 1 := 0;
  signal v    : integer range 0 to V_TOTAL - 1 := 0;

  -- ------------------------------------------------------------------
  -- Tuberia de tiles
  -- ------------------------------------------------------------------
  -- etapa A: geometria (x, y nativas) registrada
  signal sx0, sy0 : integer range -2048 to 2047 := 0;
  signal win0    : std_logic := '0';
  signal md0, md1 : std_logic_vector(1 downto 0) := "00";
  signal disp_s  : std_logic_vector(3 downto 0) := (others => '0');
  signal sx1, sy1 : integer range -2048 to 2047 := 0;
  signal ux1, uy1 : integer range 0 to 1023 := 0;
  signal win1, win2 : std_logic := '0';
  signal md2 : std_logic_vector(1 downto 0) := "00";
  signal sx2, sy2 : integer range -2048 to 2047 := 0;
  signal uxp, uyp : integer range 0 to 2**29 := 0;
  signal a_x     : unsigned(8 downto 0) := (others => '0');
  signal a_y     : unsigned(7 downto 0) := (others => '0');
  signal a_win, a_de, a_hs, a_vs : std_logic := '0';
  signal t1_gc   : std_logic_vector(2 downto 0) := (others => '0');
  signal t2_gc   : std_logic_vector(2 downto 0) := (others => '0');
  signal t1_addr : unsigned(9 downto 0) := (others => '0');
  signal t1_y    : unsigned(7 downto 0) := (others => '0');
  signal t1_win, t1_de, t1_hs, t1_vs : std_logic := '0';

  signal vram_q, cram_q : std_logic_vector(7 downto 0) := (others => '0');

  signal t2_y    : unsigned(7 downto 0) := (others => '0');
  signal t2_win, t2_de, t2_hs, t2_vs : std_logic := '0';

  -- buffer de linea de tiles (PSRAM): 2 bancos x 64 palabras de 16 bits (8 pixeles x 2 bits)
  type tbuf_t is array (0 to 127) of std_logic_vector(15 downto 0);
  signal tbuf    : tbuf_t;
  signal tb_we   : std_logic := '0';
  signal tb_wa   : unsigned(6 downto 0) := (others => '0');
  signal tb_wd   : std_logic_vector(15 downto 0) := (others => '0');
  signal tb_ra   : unsigned(6 downto 0) := (others => '0');
  signal tw_q    : std_logic_vector(15 downto 0) := (others => '0');
  signal t1_j    : unsigned(5 downto 0) := (others => '0');
  signal t1_sel  : unsigned(2 downto 0) := (others => '0');
  signal t2_sel  : unsigned(2 downto 0) := (others => '0');
  signal tbk     : std_logic := '0';          -- banco de tiles en escritura (el otro se muestra)

  -- motor de lectura de graficos (PSRAM): un solo acceso en curso
  signal gf_req_t : std_logic := '0';
  signal gf_a_r   : std_logic_vector(21 downto 0) := (others => '0');
  signal gf_ack_s : std_logic_vector(2 downto 0) := (others => '0');
  signal gf_busy  : std_logic := '0';
  signal gf_done_t, gf_done_s : std_logic := '0';   -- fin de la lectura pedida por la prelectura de tiles / por los sprites
  signal gf_who   : std_logic := '0';
  signal t_srv, s_srv : std_logic := '0';
  signal gf_q     : std_logic_vector(15 downto 0) := (others => '0');
  signal tf_req, sf_req : std_logic := '0';          -- peticiones (nivel): se mantienen hasta su gf_done
  signal tf_adr, sf_adr : std_logic_vector(21 downto 0) := (others => '0');
  attribute syn_preserve of gf_ack_s : signal is true;

  -- prelectura de tiles de la linea siguiente
  type tf_t is (TF_IDLE, TF_AD0, TF_W1, TF_Q, TF_WT);
  signal tf_st   : tf_t := TF_IDLE;
  signal tf_busy : std_logic := '0';
  signal tf_row  : std_logic := '0';
  signal tf_x    : unsigned(8 downto 0) := (others => '0');
  signal tf_j    : integer range 0 to 63 := 0;
  signal tf_n    : integer range 0 to 63 := 0;
  signal tf_va   : unsigned(10 downto 0) := (others => '0');
  signal tf_idx  : unsigned(5 downto 0) := (others => '0');
  signal tf_sel  : unsigned(2 downto 0) := (others => '0');
  signal cur_idx : unsigned(5 downto 0) := (others => '0');
  -- ultima palabra leida: si el hueco siguiente es el mismo tile (codigo, columna/fila) no se vuelve a pedir
  signal tf_pk   : std_logic_vector(11 downto 0) := (others => '0');
  signal tf_pw   : std_logic_vector(15 downto 0) := (others => '0');
  signal tf_pv   : std_logic := '0';
  -- Galaxian por columnas: scroll y color de la columna, fijados al empezar la prelectura (un banco cada uno);
  -- la etapa de pixel usa los del banco que muestra, no los vivos (la CPU los cambia a mitad de cuadro)
  signal tf_scr  : unsigned(7 downto 0) := (others => '0');
  signal scr_l0, scr_l1 : unsigned(7 downto 0) := (others => '0');
  signal gc_l0, gc_l1   : std_logic_vector(2 downto 0) := (others => '0');

  signal t3_pixr : std_logic_vector(1 downto 0) := "00";
  signal t3_col  : std_logic_vector(4 downto 0) := (others => '0');
  signal t3_win, t3_de, t3_hs, t3_vs : std_logic := '0';

  signal t3_pix  : std_logic_vector(1 downto 0);
  signal lut_t_a : std_logic_vector(7 downto 0);
  signal lut_t_q : std_logic_vector(7 downto 0);

  signal t4_idx  : std_logic_vector(5 downto 0) := (others => '0');
  signal pal_a   : std_logic_vector(4 downto 0);
  signal t4_win, t4_de, t4_hs, t4_vs : std_logic := '0';
  signal pal_q   : std_logic_vector(7 downto 0);

  -- Space Invaders: mapa de bits. Pixel nativo (columna k = 0..255, fila yb = 0..223) de la imagen de 260x224 de MAME,
  -- girada 270 grados; el byte (yb*32 + k/8) esta en la RAM del top y el bit k mod 8 (LSB = izquierda).
  signal inv     : std_logic;
  signal inv_s   : std_logic_vector(1 downto 0) := "00";
  signal i1_val  : std_logic := '0';
  signal i1_bit  : unsigned(2 downto 0) := (others => '0');
  signal i1_cls  : std_logic_vector(1 downto 0) := "00";   -- 1 = rojo, 0 = verde
  signal i2_val  : std_logic := '0';
  signal i2_bit  : unsigned(2 downto 0) := (others => '0');
  signal i2_cls  : std_logic_vector(1 downto 0) := "00";
  signal i3_on   : std_logic := '0';
  signal i3_cls  : std_logic_vector(1 downto 0) := "00";
  signal i4_on   : std_logic := '0';
  signal i4_cls  : std_logic_vector(1 downto 0) := "00";
  signal iv_ra_r : std_logic_vector(12 downto 0) := (others => '0');

  -- ------------------------------------------------------------------
  -- Buffer de columna de sprites: 2 bancos x 256 x 4
  -- ------------------------------------------------------------------
  type sbuf_t is array (0 to 1023) of std_logic_vector(11 downto 0);  -- 5:0 sprite (bit 5 = bala), 11:6 estrella
  signal sbuf     : sbuf_t;
  signal spr_s    : std_logic_vector(1 downto 0) := "00";
  signal gal_s    : std_logic_vector(1 downto 0) := "00";
  signal gal      : std_logic := '0';
  signal sb_we    : std_logic := '0';
  signal sb_wa    : unsigned(9 downto 0) := (others => '0');
  signal sb_wd    : std_logic_vector(11 downto 0) := (others => '0');
  signal sb_ra    : unsigned(9 downto 0) := (others => '0');
  signal sb_q     : std_logic_vector(11 downto 0) := (others => '0');
  -- estrellas de Galaxian
  signal stars_on : std_logic := '0';
  signal scrollpos : unsigned(16 downto 0) := (others => '0');
  signal st_q     : std_logic_vector(22 downto 0);
  signal s1_val, s1b_v, s2_val : std_logic := '0';
  signal s1_sum   : unsigned(17 downto 0) := (others => '0');
  signal s1_c     : std_logic_vector(5 downto 0) := (others => '0');
  signal s2_x, s2_y : unsigned(7 downto 0) := (others => '0');
  signal s2_c     : std_logic_vector(5 downto 0) := (others => '0');
  signal t4_star  : std_logic := '0';
  signal t4_scol  : std_logic_vector(5 downto 0) := (others => '0');

  -- constructor de columna
  type bstate_t is (B_IDLE, B_CLEAR, B_STAR, B_BUL, B_SCHK, B_SF0, B_SF1A, B_SF1, B_SPR);
  signal bst      : bstate_t := B_IDLE;
  signal b_bank   : std_logic := '0';
  signal b_x      : integer range -1024 to 1023 := 0;   -- x nativa a construir
  signal b_cnt    : unsigned(7 downto 0) := (others => '0');
  signal ovc : integer := 0;
  type pf_t is (PF_OFF, PF_CHK, PF_W0, PF_A1, PF_W1, PF_DONE);
  signal pfst    : pf_t := PF_OFF;
  signal pf_act  : std_logic := '0';
  signal pf_s    : integer range 0 to 7 := 0;
  signal pf_w    : std_logic := '1';
  signal sidx    : integer range 0 to 7 := 0;
  signal phit    : std_logic_vector(7 downto 0) := (others => '0');
  type pword_t is array (0 to 7) of std_logic_vector(31 downto 0);
  signal pword   : pword_t := (others => (others => '0'));
  signal b_s      : integer range 0 to 7 := 7;
  signal b_ly     : integer range 0 to 31 := 0;
  -- etapa de lectura de ROM
  signal b2_val   : std_logic := '0';
  signal b2_y     : unsigned(8 downto 0) := (others => '0');
  signal bn1, bc_a, bc_b, bc_c, bx_c : integer range -2048 to 2047 := 0;
  signal bo_a, bo_b, bo_c : boolean := false;
  signal bp_a : integer range -2**29 to 2**29 := 0;
  signal sp_fx, sp_fy, b_w : std_logic := '0';
  signal sp_code : std_logic_vector(5 downto 0) := (others => '0');
  signal sp_col  : std_logic_vector(4 downto 0) := (others => '0');
  signal sp_sxs, sp_y0 : integer range -1024 to 1023 := 0;
  signal b_hi     : std_logic := '0';
  signal rowm     : std_logic := '0';
  signal t1_x9, t2_x9 : unsigned(8 downto 0) := (others => '0');
  signal b2_pix   : std_logic_vector(1 downto 0) := (others => '0');
  signal sw       : std_logic_vector(31 downto 0) := (others => '0');   -- linea del sprite (16 pixeles x 2 bits)
  signal sf_key   : integer range 0 to 15 := 0;
  signal b2_col   : std_logic_vector(4 downto 0) := (others => '0');
  signal b2_bank  : std_logic := '0';
  -- etapa 3: alineada con rom5f_q (rom5f_a es registro y la ROM registra
  -- otra vez: el dato llega 2 ciclos despues de B_SPR)
  signal b3_val   : std_logic := '0';
  signal b3_y     : unsigned(8 downto 0) := (others => '0');
  signal b3_pix   : std_logic_vector(1 downto 0) := (others => '0');
  signal b3_col   : std_logic_vector(4 downto 0) := (others => '0');
  signal b3_bank  : std_logic := '0';
  signal lut_s_a  : std_logic_vector(7 downto 0);
  signal lut_s_q  : std_logic_vector(7 downto 0);

  -- ------------------------------------------------------------------
  function pix2 (b : std_logic_vector(7 downto 0); xx : unsigned(1 downto 0))
    return std_logic_vector is
    variable k : integer;
  begin
    k := 3 - to_integer(xx);
    return b(4 + k) & b(k);
  end function;

  -- pixel i (2 bits) de una palabra de graficos
  function pickpx (w : std_logic_vector; i : integer) return std_logic_vector is
    variable u : unsigned(w'length - 1 downto 0);
  begin
    u := shift_right(unsigned(w), 2 * i);
    return std_logic_vector(u(1 downto 0));
  end function;

  -- direccion de byte en la PSRAM: pagina (1 tiles col, 2 tiles fila, 3 sprites col, 4 sprites fila)
  function gaddr (pg : integer; w : std_logic_vector(11 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(21 downto 0) := (others => '0');
  begin
    r(18 downto 16) := std_logic_vector(to_unsigned(pg, 3));
    r(12 downto 1)  := w;
    return r;
  end function;

  -- resistencias del original: 1K / 470 / 220 ohm (rojo, verde) y 470/220 (azul)
  function starc (c : std_logic_vector(1 downto 0)) return std_logic_vector is
  begin
    case c is
      when "00"   => return x"00";
      when "01"   => return x"C2";      -- 194 (MAME 0.289: 224*130/150)
      when "10"   => return x"D6";      -- 214
      when others => return x"FF";
    end case;
  end function;

  -- Galaxian: red de resistencias con 470 ohm a masa (valores de MAME): R/G 29, 62, 133; B 69, 148
  function gal_rgb (c : std_logic_vector(7 downto 0)) return std_logic_vector is
    variable r, g, b : integer;
  begin
    r := 0; g := 0; b := 0;
    if c(0) = '1' then r := r + 29;  end if;
    if c(1) = '1' then r := r + 62;  end if;
    if c(2) = '1' then r := r + 133; end if;
    if c(3) = '1' then g := g + 29;  end if;
    if c(4) = '1' then g := g + 62;  end if;
    if c(5) = '1' then g := g + 133; end if;
    if c(6) = '1' then b := b + 69;  end if;
    if c(7) = '1' then b := b + 148; end if;
    return std_logic_vector(to_unsigned(r, 8)) &
           std_logic_vector(to_unsigned(g, 8)) &
           std_logic_vector(to_unsigned(b, 8));
  end function;

  function pal_rgb (c : std_logic_vector(7 downto 0)) return std_logic_vector is
    variable r, g, b : integer;
  begin
    r := 0; g := 0; b := 0;
    if c(0) = '1' then r := r + 16#21#; end if;
    if c(1) = '1' then r := r + 16#47#; end if;
    if c(2) = '1' then r := r + 16#97#; end if;
    if c(3) = '1' then g := g + 16#21#; end if;
    if c(4) = '1' then g := g + 16#47#; end if;
    if c(5) = '1' then g := g + 16#97#; end if;
    if c(6) = '1' then b := b + 16#51#; end if;
    if c(7) = '1' then b := b + 16#AE#; end if;
    return std_logic_vector(to_unsigned(r, 8)) &
           std_logic_vector(to_unsigned(g, 8)) &
           std_logic_vector(to_unsigned(b, 8));
  end function;

  -- destinos de la carga: 1 tiles, 2 sprites, 3 PROMs (0-255 lookup,
  -- 256-511 ondas (audio), 512-543 paleta)
  signal w_lut, w_pal : std_logic;

begin

  gal <= gal_s(1);
  jr  <= mc_s2 and not gal and not inv;
  inv <= inv_s(1);
  iv_ra <= iv_ra_r;
  w_lut  <= ld_we when ld_tgt = "11" and ld_a(9 downto 8) = "00" else '0';
  w_pal  <= ld_we when ld_tgt = "11" and ld_a(9 downto 5) = "10000" else '0';

  -- ##################################################################
  -- CDC: dominio core
  -- ##################################################################
  -- Solo se reenvian las escrituras que importan al video, y solo si
  -- cambian (un mismo ciclo de escritura de la CPU genera varios pulsos
  -- identicos). Entre dos escrituras distintas pasa >= 1 us, de sobra
  -- para que el dominio de pixel recoja c_hold, que no cambia mientras.
  p_cdc_core : process(clk_core)
    variable nv : std_logic_vector(20 downto 0);
    variable a  : integer;
  begin
    if rising_edge(clk_core) then
      if snp_we = '1' then
        nv := snp_xy & snp_a & snp_d;
        a  := to_integer(unsigned(snp_a));
        if (snp_xy = '1') or (a < 16#800#) or (a >= 16#FF0#) then
          if nv /= c_hold then
            c_hold <= nv;
            c_tog  <= not c_tog;
          end if;
        end if;
      end if;
    end if;
  end process;

  -- ##################################################################
  -- CDC: dominio pixel + escritura de la memoria propia
  -- ##################################################################
  p_cdc_pix : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      p_tog <= p_tog(1 downto 0) & c_tog;
      ev_we <= '0';
      if p_tog(2) /= p_tog(1) then
        ev_we <= '1';
        ev_xy <= c_hold(20);
        ev_a  <= c_hold(19 downto 8);
        ev_d  <= c_hold(7 downto 0);
      end if;
    end if;
  end process;

  p_banks : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      bank_s1 <= gfxbank & ctbank & palbank;
      bank_s2 <= bank_s1;
      mc_s1 <= mc_mode; mc_s2 <= mc_s1;
      mg_s1 <= mc_gbk;  mg_s2 <= mg_s1;
    end if;
  end process;
  gfx_b <= bank_s2(2);
  -- Moon Cresta: los tiles 0x80-0xBF y los sprites 0x20-0x2F pasan a la segunda tanda de graficos si A002 = 1;
  -- A000/A001 eligen el cuarto (verificado contra MAME 0.289)
  tx_bank <= '1' when (mc_s2 = '1' and gal = '1' and vram_q(7 downto 6) = "10" and mg_s2(2) = '1') else mg_s2(0) when jr = '1' else gfx_b;
  tx_code <= (mg_s2(1) & mg_s2(0) & vram_q(5 downto 0)) when (mc_s2 = '1' and gal = '1' and vram_q(7 downto 6) = "10" and mg_s2(2) = '1') else vram_q;
  sx_bank <= '1' when (mc_s2 = '1' and gal = '1' and sp_code(5 downto 4) = "10" and mg_s2(2) = '1') else mg_s2(1) when jr = '1' else gfx_b;
  sx_code <= (mg_s2(1) & mg_s2(0) & sp_code(3 downto 0)) when (mc_s2 = '1' and gal = '1' and sp_code(5 downto 4) = "10" and mg_s2(2) = '1') else sp_code;
  ct_b  <= bank_s2(1);
  pal_b <= bank_s2(0);

  p_vram : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      if (ev_we = '1') and (ev_xy = '0') and ((ev_a(11 downto 10) = "00") or (jr = '1' and ev_a(11 downto 10) = "01")) then
        vram(to_integer(unsigned(ev_a(10 downto 0)))) <= ev_d;
      end if;
      vram_q <= vram(to_integer(tf_va));
    end if;
  end process;

  p_cram : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      if (ev_we = '1') and (ev_xy = '0') and (ev_a(11 downto 10) = "01") then
        cram(to_integer(unsigned(ev_a(9 downto 0)))) <= ev_d;
      end if;
      cram_q <= cram(to_integer(t1_addr));
    end if;
  end process;

  p_regs : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      if (h = 0) and (v = 0) then
        xy_f <= xy; attr_f <= attr; jr_scr_f <= jr_scr;
      end if;
      if gal = '0' then stars_on <= '0'; end if;
      if (ev_we = '1') and (ev_xy = '0') then
        if ev_a(11 downto 5) = "0000000" then jcol(to_integer(unsigned(ev_a(4 downto 0)))) <= ev_d(4 downto 0); end if;
        if ev_a(11 downto 7) = "01111" then jside(to_integer(unsigned(ev_a(6 downto 0)))) <= ev_d(4 downto 0); end if;
      end if;
      if (ev_we = '1') and (ev_xy = '1') and (ev_a(11 downto 4) = x"01") then jr_scr <= unsigned(ev_d); end if;
      if ev_we = '1' then
        if ev_xy = '1' then
          if ev_a(11 downto 4) /= x"01" then xy(to_integer(unsigned(ev_a(3 downto 0)))) <= ev_d; end if;
        elsif (ev_a = x"FF0") and (gal = '1') then       -- Galaxian: 0x7004 = estrellas
          stars_on <= ev_d(0);
        elsif ev_a(11 downto 4) = x"FF" then
          attr(to_integer(unsigned(ev_a(3 downto 0)))) <= ev_d;
        elsif ev_a(11 downto 8) = "0100" then            -- Galaxian: RAM de objetos
          if ev_a(7 downto 6) = "00" then
            if ev_a(0) = '0' then gscr(to_integer(unsigned(ev_a(5 downto 1)))) <= ev_d;
            else                  gcol(to_integer(unsigned(ev_a(5 downto 1)))) <= ev_d;
            end if;
          elsif ev_a(7 downto 5) = "010" then
            gspr(to_integer(unsigned(ev_a(4 downto 0)))) <= ev_d;
          elsif ev_a(7 downto 5) = "011" then
            gblt(to_integer(unsigned(ev_a(4 downto 0)))) <= ev_d;
          end if;
        end if;
      end if;
    end if;
  end process;

  -- ##################################################################
  -- RASTER
  -- ##################################################################
  p_raster : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      if h = H_TOTAL - 1 then
        h <= 0;
        if v = V_TOTAL - 1 then
          v <= 0;
        else
          v <= v + 1;
        end if;
      else
        h <= h + 1;
      end if;
    end if;
  end process;

  -- ##################################################################
  -- TILES
  -- ##################################################################
  -- T1: geometria y direccion de VRAM/CRAM (la RAM la registra en el
  --     flanco siguiente y entrega codigo/color durante T2)
  -- T0: resta y comparaciones para un pixel dos posiciones por delante (h+2), registradas.
  --     Geometria segun el modo de imagen (disp):
  --       0: 336x432 (x1,5, vecino mas cercano)    1: 224x288 (x1)
  --       2/3: 576x448 (x2 exacto, imagen nativa sin girar: se gira el monitor)
  p_a0 : process(clk_pix)
    variable sx, sy, w, hh, xo, yo : integer;
    variable m : std_logic_vector(1 downto 0);
  begin
    if rising_edge(clk_pix) then
      disp_s <= disp_s(1 downto 0) & disp;
      m := disp_s(3 downto 2);
      case m is
        when "00"   => w := DST_W; hh := DST_H; xo := X_OFF; yo := Y_OFF;
        when "01"   => w := 224;   hh := 288;   xo := (H_VIS - 224) / 2; yo := (V_VIS - 288) / 2;
        when others => w := 576;   hh := 448;   xo := (H_VIS - 576) / 2; yo := (V_VIS - 448) / 2;
      end case;
      sx := h + 3 - xo;
      sy := v - yo;
      sx0 <= sx;
      sy0 <= sy;
      md0 <= m;
      if (sx >= 0) and (sx < w) and (sy >= 0) and (sy < hh) then win0 <= '1'; else win0 <= '0'; end if;
    end if;
  end process;

  -- T1: la multiplicacion de escala (modo 0), registrada aparte
  p_a1 : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      sx1 <= sx0; sy1 <= sy0; win1 <= win0; md1 <= md0;
      if sx0 >= 0 and sx0 < 1024 then uyp <= sx0 * (SC_DEN * RCP); else uyp <= 0; end if;
      if sy0 >= 0 and sy0 < 1024 then uxp <= sy0 * (SC_DEN * RCP); else uxp <= 0; end if;
      sx2 <= sx1; sy2 <= sy1; win2 <= win1; md2 <= md1;
      uy1 <= uyp / 2**18;
      ux1 <= uxp / 2**18;
    end if;
  end process;

  p_a : process(clk_pix)
    variable sx, sy, x, y : integer;
    variable de, hs, vs : std_logic;
  begin
    if rising_edge(clk_pix) then
      de := '0'; hs := '1'; vs := '1';
      if (h < H_VIS) and (v < V_VIS) then de := '1'; end if;
      if (h >= H_VIS + H_FP) and (h < H_VIS + H_FP + H_SYNC) then hs := '0'; end if;
      -- VSYNC cambia en el flanco de HSYNC (CEA-861), como espera el paquete de InfoFrame
      if ((v > V_VIS + V_FP) or (v = V_VIS + V_FP and h >= H_VIS + H_FP)) and
         ((v < V_VIS + V_FP + V_SYNC) or (v = V_VIS + V_FP + V_SYNC and h < H_VIS + H_FP)) then vs := '0'; end if;

      sx := sx2;
      sy := sy2;
      if win2 = '1' then
        case md2 is
          when "00" =>
            x := ux1;
            y := 223 - uy1;
          when "01" =>
            x := sy;
            y := 223 - sx;
          when "10" =>
            x := sx / 2;
            y := sy / 2;
          when others =>
            x := 287 - sx / 2;
            y := 223 - sy / 2;
        end case;
        a_x   <= to_unsigned(x, 9);
        a_y   <= to_unsigned(y, 8);
        a_win <= '1';
      else
        a_win <= '0';
        a_y   <= (others => '0');
      end if;
      a_de <= de; a_hs <= hs; a_vs <= vs;
    end if;
  end process;

  -- Space Invaders (a_x = fila de pantalla nativa de Pac-Man 0..287, a_y = 223 - columna): se dibuja con la
  -- imagen de MAME 260x224 girada 270 grados, centrada en las 288 filas. k = 269 - a_x (0..255), fila yb = 223 - a_y.
  p_inv1 : process(clk_pix)
    variable k, yb : integer;
    variable ok : boolean;
  begin
    if rising_edge(clk_pix) then
      k  := 269 - to_integer(a_x);
      yb := 223 - to_integer(a_y);
      ok := (a_win = '1') and (k >= 0) and (k <= 255) and (yb >= 0) and (yb <= 223);
      if ok then i1_val <= '1'; else i1_val <= '0'; end if;
      iv_ra_r <= std_logic_vector(to_unsigned(yb + 32, 8)) & std_logic_vector(to_signed(k, 11)(7 downto 3));
      i1_bit  <= unsigned(std_logic_vector(to_signed(k, 11)(2 downto 0)));
      -- superposicion de color (invaders.lay): rojo en las filas de pantalla 32..61, verde en 184..239 y
      -- (240..259 si la columna esta entre 16 y 133); fila de pantalla = 255 - k, columna = yb
      i1_cls <= "00";
      if (k >= 194) and (k <= 223) then i1_cls <= "10"; end if;
      if (k <= 71) and ((k >= 16) or ((yb >= 16) and (yb < 134))) then i1_cls <= "01"; end if;
      i2_val <= i1_val; i2_bit <= i1_bit; i2_cls <= i1_cls;
      if i2_val = '1' then i3_on <= iv_rq(to_integer(i2_bit)); else i3_on <= '0'; end if;
      i3_cls <= i2_cls;
      i4_on <= i3_on; i4_cls <= i3_cls;
    end if;
  end process;

  -- T1: direccion de VRAM/CRAM (la RAM la registra en el flanco siguiente y
  --     entrega codigo/color durante T2)
  p_t1 : process(clk_pix)
    variable tc, vr : integer;
    variable y16, scr : unsigned(7 downto 0);
    variable jsv : unsigned(7 downto 0);
    variable ya, yb : unsigned(9 downto 0);
    variable jsi : unsigned(6 downto 0);
  begin
    if rising_edge(clk_pix) then
      t1_y  <= a_y;
      t1_x9 <= a_x;
      if gal = '1' then
        -- Galaxian: mapa de 32 x 32 tiles, scroll vertical por columna, visible desde la fila 2
        if disp_s(3) = '0' then
          -- el banco que se muestra es el que NO se escribe (tbk)
          if tbk = '0' then scr := scr_l1; t1_gc <= gc_l1;
          else              scr := scr_l0; t1_gc <= gc_l0;
          end if;
        else
          scr  := unsigned(gscr(to_integer(a_x(7 downto 3))));
          t1_gc <= gcol(to_integer(a_x(7 downto 3)))(2 downto 0);
        end if;
        y16  := a_y + to_unsigned(16, 8) + scr;
        t1_addr <= y16(7 downto 3) & a_x(7 downto 3);
        if disp_s(3) = '0' then
          t1_j   <= "0" & y16(7 downto 3);
          t1_sel <= y16(2 downto 0);
        else
          t1_j   <= a_x(8 downto 3);
          t1_sel <= a_x(2 downto 0);
        end if;
        t1_win  <= a_win and not a_x(8);
      elsif jr = '1' then
        -- columnas 2..33: fila de tile = ((y + scroll) mod 432) / 8 (54 filas); laterales: fila = y / 8
        tc := to_integer(a_x) / 8;
        if tbk = '0' then jsv := jsl1; else jsv := jsl0; end if;
        ya  := resize(a_y, 10) + resize(jsv, 10);
        yb  := resize(a_y, 10) + resize(jsv, 10) - to_unsigned(432, 10);
        if ya >= 432 then ya := yb; end if;
        if (tc >= 2) and (tc <= 33) then
          t1_jc <= jcol(tc - 2);
        else
          jsi(6) := not a_x(4);
          jsi(5) := a_x(3);
          jsi(4 downto 0) := a_y(7 downto 3) + 2;
          t1_jc <= jside(to_integer(jsi));
        end if;
        if disp_s(3) = '0' then
          if (tc >= 2) and (tc <= 33) then
            t1_j   <= ya(8 downto 3);
            t1_sel <= ya(2 downto 0);
          else
            t1_j   <= "0" & a_y(7 downto 3);
            t1_sel <= a_y(2 downto 0);
          end if;
        else
          t1_j   <= a_x(8 downto 3);
          t1_sel <= a_x(2 downto 0);
        end if;
        t1_win <= a_win;
      else
        tc := to_integer(a_x) / 8;
        vr := to_integer(a_y) / 8 + 2;
        if tc < 2 then
          t1_addr <= to_unsigned(16#3C0# + tc * 32 + vr, 10);
        elsif tc >= 34 then
          t1_addr <= to_unsigned((tc - 34) * 32 + vr, 10);
        else
          t1_addr <= to_unsigned(vr * 32 + (tc - 2), 10);
        end if;
        if disp_s(3) = '0' then
          t1_j   <= "0" & a_y(7 downto 3);
          t1_sel <= a_y(2 downto 0);
        else
          t1_j   <= a_x(8 downto 3);
          t1_sel <= a_x(2 downto 0);
        end if;
        t1_win <= a_win;
      end if;
      t1_de <= a_de; t1_hs <= a_hs; t1_vs <= a_vs;
    end if;
  end process;

  -- T1: el buffer de linea se lee con el indice de T1 (dato registrado en T2)
  tb_ra <= (not tbk) & t1_j;

  -- buffer de sprites: la direccion se presenta en T2 (y de T2) y la RAM
  -- entrega el dato registrado durante T3, junto al pixel de tile.
  sb_ra <= (not b_bank) & t2_x9 when disp_s(3) = '1' else (not b_bank) & '0' & t2_y;   -- banco que NO se esta construyendo

  -- T2: palabra de la linea de tiles (de la PSRAM) -> pixel

  p_t2 : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      t2_sel <= t1_sel; t2_y <= t1_y; t2_x9 <= t1_x9;
      t2_win <= t1_win; t2_de <= t1_de; t2_hs <= t1_hs; t2_vs <= t1_vs;

      t2_gc  <= t1_gc;
      t2_jc  <= t1_jc;
      t3_pixr <= pickpx(tw_q, to_integer(t2_sel));
      if gal = '1' then
        t3_col <= "00" & t2_gc;
      elsif jr = '1' then
        t3_col <= t2_jc;
      else
        t3_col <= cram_q(4 downto 0);
      end if;
      t3_win <= t2_win; t3_de <= t2_de; t3_hs <= t2_hs; t3_vs <= t2_vs;
    end if;
  end process;

  -- T3: pixel de tile + PROM 4A, mezcla con sprite
  t3_pix  <= t3_pixr;
  lut_t_a <= ct_b & t3_col & t3_pix;

  u_lut_t : entity work.ARC_ROM_LUT
    port map (ADDR => lut_t_a, DATA => lut_t_q,
              WCLK => clk_core, WE => w_lut, WADDR => ld_a(7 downto 0), WDATA => ld_d);

  p_t3 : process(clk_pix)
    variable spr : std_logic_vector(5 downto 0);
  begin
    if rising_edge(clk_pix) then
      spr := sb_q(5 downto 0);
      t4_star <= '0';
      t4_scol <= sb_q(11 downto 6);
      if (spr /= "000000") and not ((jr = '1') and (mg_s2(2) = '1') and (t3_pix /= "00")) then
        t4_idx <= spr;
      else
        t4_idx <= "0" & lut_t_q(4 downto 0);
        if (gal = '1') and (lut_t_q(4 downto 0) = "00000") and (sb_q(11 downto 6) /= "000000") then
          t4_star <= '1';
        end if;
      end if;
      t4_win <= t3_win; t4_de <= t3_de; t4_hs <= t3_hs; t4_vs <= t3_vs;
    end if;
  end process;

  -- T4: paleta y salida
  pal_a <= (pal_b or t4_idx(4)) & t4_idx(3 downto 0);

  u_pal : entity work.ARC_ROM_PAL
    port map (ADDR => pal_a, DATA => pal_q,
              WCLK => clk_core, WE => w_pal, WADDR => ld_a(4 downto 0), WDATA => ld_d);

  p_out : process(clk_pix)
    variable rgb : std_logic_vector(23 downto 0);
  begin
    if rising_edge(clk_pix) then
      rgb := pal_rgb(pal_q);
      if gal = '1' then rgb := gal_rgb(pal_q); end if;
      if t4_star = '1' then                      -- estrella de Galaxian
        rgb := starc(t4_scol(4) & t4_scol(5)) & starc(t4_scol(2) & t4_scol(3)) & starc(t4_scol(0) & t4_scol(1));
      end if;
      if t4_idx(5) = '1' then                    -- bala de Galaxian: amarilla (misil) o blanca
        rgb := x"EFEF00";
        if t4_idx(0) = '1' then rgb := x"EFEFEF"; end if;
      end if;
      if inv = '1' then                          -- Space Invaders: blanco y negro con la superposicion de color
        rgb := x"000000";
        if i4_on = '1' then
          case i4_cls is
            when "10"   => rgb := x"FF2020";
            when "01"   => rgb := x"20FF20";
            when others => rgb := x"FFFFFF";
          end case;
        end if;
      end if;
      out_de <= t4_de;
      out_hs <= t4_hs;
      out_vs <= t4_vs;
      if (t4_de = '1') and (t4_win = '1') then
        out_r <= rgb(23 downto 16);
        out_g <= rgb(15 downto 8);
        out_b <= rgb(7 downto 0);
      else
        out_r <= (others => '0');
        out_g <= (others => '0');
        out_b <= (others => '0');
      end if;
    end if;
  end process;

  -- contadores para el codificador HDMI (retraso de 3 ciclos)
  p_hv : process(clk_pix)
    type dly_t is array (0 to 3) of unsigned(9 downto 0);
    variable dh, dv : dly_t := (others => (others => '0'));
  begin
    if rising_edge(clk_pix) then
      out_h <= dh(3); out_v <= dv(3);
      dh := to_unsigned(h, 10) & dh(0 to 2);
      dv := to_unsigned(v, 10) & dv(0 to 2);
    end if;
  end process;

  -- ##################################################################
  -- BUFFER DE LINEA DE TILES + MOTOR DE LECTURA DE GRAFICOS (PSRAM)
  -- ##################################################################
  p_tbuf : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      if tb_we = '1' then
        tbuf(to_integer(tb_wa)) <= tb_wd;
      end if;
      tw_q <= tbuf(to_integer(tb_ra));
    end if;
  end process;

  -- una lectura de palabra a la vez. Cada consumidor levanta su peticion (tf_req / sf_req) y la mantiene hasta
  -- recibir su pulso gf_done_t / gf_done_s; el motor sirve primero los tiles y se alternan palabra a palabra.
  p_gfx : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      gf_done_t <= '0';
      gf_done_s <= '0';
      gf_ack_s  <= gf_ack_s(1 downto 0) & gfx_ack;
      if tf_req = '0' then t_srv <= '0'; end if;
      if sf_req = '0' then s_srv <= '0'; end if;
      if gf_busy = '1' then
        if gf_ack_s(2) /= gf_ack_s(1) then
          gf_busy <= '0';
          gf_q    <= gfx_d;
          if gf_who = '0' then gf_done_t <= '1'; else gf_done_s <= '1'; end if;
        end if;
      elsif (tf_req = '1') and (t_srv = '0') and (inv = '0') then
        gf_a_r <= tf_adr; gf_req_t <= not gf_req_t; gf_busy <= '1'; gf_who <= '0'; t_srv <= '1';
      elsif (sf_req = '1') and (s_srv = '0') and (inv = '0') then
        gf_a_r <= sf_adr; gf_req_t <= not gf_req_t; gf_busy <= '1'; gf_who <= '1'; s_srv <= '1';
      end if;
    end if;
  end process;
  gfx_req <= gf_req_t;
  gfx_a   <= gf_a_r;

  -- Prelectura de la linea siguiente (la que construye el banco tbk, ver p_build):
  --   columna (modos 0/1): la linea HDMI es la columna nativa tf_x; una palabra por tile de
  --     la columna (8 pixeles verticales); indice = fila de tile.
  --   fila (modos 2/3): la linea HDMI es la fila nativa tf_x; una palabra por tile de la fila
  --     (8 pixeles horizontales); indice = columna de tile.
  tf_busy <= '0' when tf_st = TF_IDLE else '1';

  p_tf : process(clk_pix)
    variable tc, vr, r, j : integer;
    variable y16, scr : unsigned(7 downto 0);
    variable va  : integer;
    variable ix  : integer;
    variable sl  : unsigned(2 downto 0);
    variable ok  : boolean;
    variable n   : integer;
    variable mpg : integer;
    variable pk  : std_logic_vector(11 downto 0);
    variable kk  : integer;
    variable yq  : integer;

    function vmap (tcv, vrv : integer) return integer is
    begin
      if tcv < 2 then
        return 16#3C0# + tcv * 32 + vrv;
      elsif tcv >= 34 then
        return (tcv - 34) * 32 + vrv;
      else
        return vrv * 32 + (tcv - 2);
      end if;
    end function;
  begin
    if rising_edge(clk_pix) then
      tb_we <= '0';
      if h = 0 then tbk <= not tbk; end if;
      -- synthesis translate_off
      if h = 0 and tf_st /= TF_IDLE then report "OVERRUN tiles" severity warning; end if;
      if h = 0 and bst /= B_IDLE then report "OVERRUN sprites bst=" & bstate_t'image(bst) & " s=" & integer'image(b_s) & " cnt=" & integer'image(to_integer(b_cnt)) & " tf=" & tf_t'image(tf_st) & " gfb=" & std_logic'image(gf_busy) severity warning; end if;
      if h = 0 then ovc <= 0; elsif bst /= B_IDLE or ovc > 0 then ovc <= ovc + 1; end if;
      if bst = B_IDLE and ovc > 0 and h < 100 and h > 0 then report "LATE by " & integer'image(ovc) severity warning; ovc <= 0; end if;
      -- synthesis translate_on
      if spr_s(1) = '0' then mpg := 4; else mpg := 0; end if;

      -- direccion de VRAM, indice y seleccion de palabra del hueco j (se calculan a la vez)
      j := tf_j;
      if tf_st = TF_AD0 or tf_st = TF_Q then
        if tf_st = TF_Q then j := tf_j + 1; end if;
        if tf_row = '0' then
          tc := to_integer(tf_x(8 downto 3));
          sl := tf_x(2 downto 0);
          if gal = '1' then
            y16 := to_unsigned(16, 8) + tf_scr;
            r   := (to_integer(y16(7 downto 3)) + j) mod 32;
            va  := r * 32 + (tc mod 32);
            ix  := r;
          elsif jr = '1' then
            if (tc >= 2) and (tc <= 33) then
              r := to_integer(tf_jr0) + j;
              if r >= 54 then r := r - 54; end if;
              va := (r + 2) * 32 + (tc - 2);
              ix := r;
            else
              kk := (tc + 2) mod 4;
              va := 16#700# + kk * 32 + (j + 2);
              ix := j;
            end if;
          else
            va  := vmap(tc, j + 2);
            ix  := j;
          end if;
        else
          if gal = '1' then
            scr := unsigned(gscr(j mod 32));
            y16 := tf_x(7 downto 0) + to_unsigned(16, 8) + scr;
            va  := to_integer(y16(7 downto 3)) * 32 + (j mod 32);
            sl  := y16(2 downto 0);
          elsif jr = '1' then
            if (j >= 2) and (j <= 33) then
              va := (to_integer(tf_yq(8 downto 3)) + 2) * 32 + (j - 2);
              sl := tf_yq(2 downto 0);
            else
              kk := (j + 2) mod 4;
              va := 16#700# + kk * 32 + (to_integer(tf_x(7 downto 3)) + 2);
              sl := tf_x(2 downto 0);
            end if;
          else
            va  := vmap(j, to_integer(tf_x(7 downto 3)) + 2);
            sl  := tf_x(2 downto 0);
          end if;
          ix := j;
        end if;
        tf_va  <= to_unsigned(va mod 2048, 11);
        tf_idx <= to_unsigned(ix mod 64, 6);
        tf_sel <= sl;
      end if;

      case tf_st is
        when TF_IDLE =>
          if h = 12 then
            tf_row <= disp_s(3);
            tf_x   <= to_unsigned(bx_c mod 512, 9);
            if jr = '1' then
              tf_jr0 <= jr_scr_f(7 downto 3);
              if disp_s(3) = '0' then
                if tbk = '0' then jsl0 <= jr_scr_f; else jsl1 <= jr_scr_f; end if;
              end if;
              yq := bx_c + to_integer(jr_scr_f);
              if yq >= 432 then yq := yq - 432; end if;
              if (yq >= 0) and (yq < 432) then tf_yq <= to_unsigned(yq, 9); end if;
            end if;
            if (gal = '1') and (disp_s(3) = '0') and (bx_c >= 0) and (bx_c < 256) then
              tf_scr <= unsigned(gscr(bx_c / 8));
              if tbk = '0' then
                scr_l0 <= unsigned(gscr(bx_c / 8));
                gc_l0  <= gcol(bx_c / 8)(2 downto 0);
              else
                scr_l1 <= unsigned(gscr(bx_c / 8));
                gc_l1  <= gcol(bx_c / 8)(2 downto 0);
              end if;
            end if;
            ok := false;
            if disp_s(3) = '0' then
              ok := (bx_c >= 0) and (bx_c < 288) and not ((gal = '1') and (bx_c >= 256));
              if (gal = '1') or (jr = '1') then n := 29; else n := 28; end if;
            else
              ok := (bx_c >= 0) and (bx_c < 224);
              if gal = '1' then n := 32; else n := 36; end if;
            end if;
            if ok then
              tf_n  <= n;
              tf_j  <= 0;
              tf_pv <= '0';
              tf_st <= TF_AD0;
            end if;
          end if;

        when TF_AD0 =>
          tf_st <= TF_W1;

        when TF_W1 =>
          tf_st <= TF_Q;

        when TF_Q =>
          -- vram_q = codigo del hueco tf_j; tf_va/idx/sel ya apuntan al hueco siguiente (se calcula arriba)
          cur_idx <= tf_idx;
          if tf_row = '0' then pk := tx_bank & tx_code & std_logic_vector(tf_x(2 downto 0));
          else                 pk := tx_bank & tx_code & std_logic_vector(tf_sel);
          end if;
          tf_pk <= pk;
          -- el menu (spr_en = 0) tiene su propia fuente en las paginas 5 y 6: no se pisa al cargar un juego
          if tf_row = '0' then
            tf_adr <= gaddr(1 + mpg, tx_bank & tx_code & std_logic_vector(tf_x(2 downto 0)));
          else
            tf_adr <= gaddr(2 + mpg, tx_bank & tx_code & std_logic_vector(tf_sel));
          end if;
          if (tf_pv = '1') and (pk = tf_pk) then
            -- mismo tile que el hueco anterior: se copia la palabra
            tb_we <= '1';
            tb_wa <= tbk & tf_idx;
            tb_wd <= tf_pw;
            if tf_j = tf_n - 1 then
              tf_st <= TF_IDLE;
            else
              tf_j  <= tf_j + 1;
              tf_st <= TF_W1;
            end if;
          else
            tf_req <= '1';
            tf_st  <= TF_WT;
          end if;

        when TF_WT =>
          if gf_done_t = '1' then
            tf_req <= '0';
            tb_we <= '1';
            tb_wa <= tbk & cur_idx;
            tb_wd <= gf_q;
            tf_pw <= gf_q;
            tf_pv <= '1';
            if tf_j = tf_n - 1 then
              tf_st <= TF_IDLE;
            else
              tf_j  <= tf_j + 1;
              tf_st <= TF_Q;
            end if;
          end if;
      end case;
    end if;
  end process;

  -- ##################################################################
  -- BUFFER DE SPRITES
  -- ##################################################################
  sidx <= pf_s when pf_act = '1' else b_s;

  p_sbuf : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      if sb_we = '1' then
        sbuf(to_integer(sb_wa)) <= sb_wd;
      end if;
      sb_q <= sbuf(to_integer(sb_ra));
    end if;
  end process;

  -- ##################################################################
  -- CONSTRUCTOR DE COLUMNA DE SPRITES
  -- ##################################################################
  -- Al empezar cada linea HDMI v se construye la columna de la linea v+1
  -- (x nativa = unscale(v + 1 - Y_OFF)) en el banco que no se muestra:
  --   B_CLEAR  256 ciclos: banco a 0
  --   B_SPR    sprites 6..1 x 16 filas (el 1 queda encima; 0 y 7 no se
  --            ven en el hardware original);
  --            un pixel por ciclo; 2 ciclos de latencia hasta la escritura.
  -- candidato de b_x (tubería libre; v es estable durante toda la línea)
  p_bx : process(clk_pix)
    variable r : integer;
  begin
    if rising_edge(clk_pix) then
      bn1 <= v + 1;
      bp_a <= (bn1 - Y_OFF) * (SC_DEN * RCP); bc_a <= bp_a / 2**18;  bo_a <= (bn1 - Y_OFF >= 0) and (bn1 - Y_OFF < DST_H);
      bc_b <= bn1 - 96;              bo_b <= (bn1 - 96 >= 0) and (bn1 - 96 < 288);
      bc_c <= (bn1 - 16) / 2;        bo_c <= (bn1 - 16 >= 0) and (bn1 - 16 < 448);
      case disp_s(3 downto 2) is
        when "00"   => if bo_a then bx_c <= bc_a; else bx_c <= -1000; end if;
        when "01"   => if bo_b then bx_c <= bc_b; else bx_c <= -1000; end if;
        when "10"   => if bo_c then bx_c <= bc_c; else bx_c <= -1000; end if;
        when others => if bo_c then bx_c <= 223 - bc_c; else bx_c <= -1000; end if;
      end case;
    end if;
  end process;

  p_build : process(clk_pix)
    variable X, Y, lx, ly, ys, sxs : integer;
    variable bxx, byy : integer;
    variable a0     : std_logic_vector(7 downto 0);
    variable code6  : std_logic_vector(5 downto 0);
    variable colv   : std_logic_vector(4 downto 0);
    variable fx, fy : boolean;
    variable lxf, lyf, xn, lastly : integer;
    variable hit    : boolean;
    variable lhit   : boolean;
    variable key    : integer;
    variable pg     : integer;
    variable sumv   : unsigned(17 downto 0);
  begin
    if rising_edge(clk_pix) then
      sb_we  <= '0';
      b2_val <= '0';
      spr_s  <= spr_s(0) & spr_en;
      gal_s  <= gal_s(0) & gal_mode;
      inv_s  <= inv_s(0) & inv_mode;

      -- parametros del sprite b_s (registro; B_SPR espera un ciclo tras cambiar b_s)
      if gal = '1' then
        a0 := gspr(4 * sidx + 1);
        sp_fx   <= a0(6); sp_fy <= a0(7);
        sp_code <= a0(5 downto 0);
        sp_col  <= "00" & gspr(4 * sidx + 2)(2 downto 0);
        sp_sxs  <= (to_integer(unsigned(gspr(4 * sidx + 3))) + 1) mod 256;
        if sidx < 3 then
          sp_y0 <= ((240 - to_integer(unsigned(gspr(4 * sidx))) + 1) mod 256) - 16;
        else
          sp_y0 <= ((240 - to_integer(unsigned(gspr(4 * sidx)))) mod 256) - 16;
        end if;
      else
        a0 := attr_f(2 * sidx);
        sp_fx   <= a0(0); sp_fy <= a0(1);
        sp_code <= a0(7 downto 2);
        sp_col  <= attr_f(2 * sidx + 1)(4 downto 0);
        sp_sxs  <= SXC - to_integer(unsigned(xy_f(2 * sidx + 1)));
        if sidx <= 2 then
          sp_y0 <= to_integer(unsigned(xy_f(2 * sidx))) - SYC + 1;
        else
          sp_y0 <= to_integer(unsigned(xy_f(2 * sidx))) - SYC;
        end if;
      end if;

      -- prelectura de las lineas de sprite (en paralelo con el borrado del banco)
      case pfst is
        when PF_CHK =>
          if pf_w = '1' then
            pf_w <= '0';
          else
            sxs := sp_sxs;
            if gal = '1' then
              if rowm = '1' then
                ly := b_x - sp_y0;
                lhit := (ly >= 0) and (ly <= 15) and (b_x >= 0) and (b_x < 224);
                if sp_fy = '1' then key := 15 - ly; else key := ly; end if;
              else
                lx := b_x - sxs;
                lhit := (b_x >= 17) and (b_x < 256) and (lx >= 0) and (lx <= 15);
                if sp_fx = '1' then key := 15 - lx; else key := lx; end if;
              end if;
            else
              if rowm = '1' then
                ly := b_x - sp_y0;
                lhit := (ly >= 0) and (ly <= 15) and (b_x >= 0) and (b_x < 224) and (spr_s(1) = '1');
                if sp_fy = '1' then key := 15 - ly; else key := ly; end if;
              else
                lx := b_x - sxs;
                if (lx < 0) or (lx > 15) then
                  lx := lx + 256;
                end if;
                lhit := (b_x >= SXC - 256) and (b_x < SXC) and (lx >= 0) and (lx <= 15) and (spr_s(1) = '1');
                if sp_fx = '1' then key := 15 - lx; else key := lx; end if;
              end if;
            end if;
            if not lhit then
              phit(pf_s) <= '0';
              if (gal = '1' and pf_s = 0) or (gal = '0' and pf_s = 1) then
                pfst <= PF_DONE; pf_act <= '0';
              else
                pf_s <= pf_s - 1; pf_w <= '1';
              end if;
            else
              phit(pf_s) <= '1';
              if key < 0 then key := 0; end if;
              if key > 15 then key := 15; end if;
              sf_key <= key;
              if rowm = '1' then pg := 4; else pg := 3; end if;
              sf_adr <= gaddr(pg, sx_bank & sx_code & std_logic_vector(to_unsigned(key, 4)) & "0");
              sf_req <= '1';
              pfst   <= PF_W0;
            end if;
          end if;
        when PF_W0 =>
          if gf_done_s = '1' then
            pword(pf_s)(15 downto 0) <= gf_q;
            sf_req <= '0';
            pfst   <= PF_A1;
          end if;
        when PF_A1 =>
          if rowm = '1' then pg := 4; else pg := 3; end if;
          sf_adr <= gaddr(pg, sx_bank & sx_code & std_logic_vector(to_unsigned(sf_key, 4)) & "1");
          sf_req <= '1';
          pfst   <= PF_W1;
        when PF_W1 =>
          if gf_done_s = '1' then
            pword(pf_s)(31 downto 16) <= gf_q;
            sf_req <= '0';
            if (gal = '1' and pf_s = 0) or (gal = '0' and pf_s = 1) then
              pfst <= PF_DONE; pf_act <= '0';
            else
              pf_s <= pf_s - 1; pf_w <= '1'; pfst <= PF_CHK;
            end if;
          end if;
        when others => null;
      end case;

      case bst is
        when B_IDLE =>
          if h = 0 then
            b_bank <= not b_bank;      -- el banco recien construido pasa a mostrarse
            rowm <= disp_s(3);
            pfst <= PF_OFF; pf_act <= '0';
            b_hi <= '0';
            b_cnt  <= (others => '0');
            bst    <= B_CLEAR;
          end if;

        when B_CLEAR =>
          sb_we <= '1';
          sb_wa <= b_bank & b_hi & b_cnt;
          sb_wd <= (others => '0');
          b_cnt <= b_cnt + 1;
          if b_cnt = 40 and b_hi = '0' then
            b_x <= bx_c;
            pfst <= PF_CHK; pf_act <= '1'; pf_w <= '1';
            if gal = '1' then pf_s <= 7; else pf_s <= 6; end if;
          end if;
          if rowm = '1' and b_hi = '0' and b_cnt = 255 then
            b_hi <= '1';
          end if;
          if (rowm = '0' and b_cnt = 223) or (rowm = '1' and b_hi = '1' and b_cnt = 31) then
            b_hi <= '0';
            b_cnt <= (others => '0');
            b_ly <= 0;
            if gal = '1' then
              bst <= B_STAR;
            else
              b_s <= 6;
              b_w <= '1';
              bst <= B_SCHK;
            end if;
          end if;

        when B_STAR =>
          -- 252 estrellas (la ROM las lee una por ciclo; la escritura va en la etapa 2)
          b_cnt <= b_cnt + 1;
          if b_cnt = 251 or stars_on = '0' then
            b_s <= 0;
            bst <= B_BUL;
          end if;

        when B_BUL =>
          -- Galaxian: 8 balas, cada una 4 pixeles a la izquierda de X (x-1 .. x-4);
          -- la 7 es el misil amarillo, las demas son blancas
          bxx := 255 - to_integer(unsigned(gblt(4 * b_s + 3)));
          byy := 255 - to_integer(unsigned(gblt(4 * b_s + 1)));
          if rowm = '1' then
            if (b_x = byy - 16) and (bxx - 4 + b_ly >= 0) and (byy >= 16) and (byy <= 239) then
              sb_we <= '1';
              sb_wa <= b_bank & to_unsigned(bxx - 4 + b_ly, 9);
              if b_s = 7 then sb_wd <= x"020"; else sb_wd <= x"021"; end if;
            end if;
          elsif (b_x >= 0) and (b_x <= bxx - 1) and (b_x >= bxx - 4) and
             (byy >= 16) and (byy <= 239) then
            sb_we <= '1';
            sb_wa <= b_bank & '0' & to_unsigned(byy - 16, 8);
            if b_s = 7 then sb_wd <= x"020"; else sb_wd <= x"021"; end if;
          end if;
          if rowm = '1' and b_ly /= 3 then
            b_ly <= b_ly + 1;
          else
            b_ly <= 0;
            if b_s = 7 then
              b_w <= '1';
              bst  <= B_SCHK;
            else
              b_s <= b_s + 1;
            end if;
          end if;

        when B_SCHK =>
          -- los datos del sprite b_s ya los trajo la prelectura (pfst) durante el borrado
          if pfst /= PF_DONE then
            b_w <= '1';
          elsif b_w = '1' then
            b_w <= '0';
          else
            if phit(b_s) = '0' then
              b_w <= '1';
              if (gal = '1' and b_s = 0) or (gal = '0' and b_s = 1) then
                bst <= B_IDLE;
              else
                b_s <= b_s - 1;
              end if;
            else
              sw   <= pword(b_s);
              b_ly <= 0;
              bst  <= B_SPR;
            end if;
          end if;

        when B_SF0 | B_SF1A | B_SF1 =>
          bst <= B_IDLE;

        when B_SPR =>
          fx := sp_fx = '1';
          fy := sp_fy = '1';
          code6 := sp_code;
          colv  := sp_col;
          sxs := sp_sxs;
          if gal = '1' then
            if rowm = '1' then
              lx   := b_ly;
              ly   := b_x - sp_y0;
              xn   := sxs + lx;
              ys   := b_x;
              hit  := (xn >= 17) and (xn < 256) and (ly >= 0) and (ly <= 15) and
                      (b_x >= 0) and (b_x < 224);
            else
              lx   := b_x - sxs;
              ly   := b_ly;
              ys   := sp_y0 + ly;
              hit  := (b_x >= 17) and (b_x < 256) and (lx >= 0) and (lx <= 15) and
                      (ys >= 0) and (ys < 224);
            end if;
          else
            if rowm = '1' then
              lx := b_ly mod 16;
              xn := sxs + lx;
              if b_ly >= 16 then xn := xn - 256; end if;
              ly := b_x - sp_y0;
              ys := b_x;
              hit := (xn >= SXC - 256) and (xn < SXC) and (ly >= 0) and (ly <= 15) and
                     (b_x >= 0) and (b_x < 224) and (spr_s(1) = '1');
            else
              lx := b_x - sxs;
              if (lx < 0) or (lx > 15) then
                lx := lx + 256;            -- copia desplazada 256 (vuelta)
              end if;
              ly := b_ly;
              ys := sp_y0 + ly;
              hit := (b_x >= SXC - 256) and (b_x < SXC) and (lx >= 0) and (lx <= 15) and
                     (ys >= 0) and (ys < 224) and (spr_s(1) = '1');
            end if;
          end if;
          if fx then lxf := 15 - lx; else lxf := lx; end if;
          if fy then lyf := 15 - ly; else lyf := ly; end if;
          if hit then
            if rowm = '1' then
              b2_pix <= pickpx(sw, lxf);
            else
              b2_pix <= pickpx(sw, lyf);
            end if;
            b2_val  <= '1';
            if rowm = '1' then b2_y <= to_unsigned(xn, 9);
            else b2_y <= to_unsigned(ys, 9); end if;
            b2_col  <= colv;
            b2_bank <= b_bank;
          end if;

          -- la copia desplazada 256 (vuelta) solo se ve si el sprite esta junto al borde derecho
          if rowm = '1' and gal = '0' and sxs >= SXC - 15 then lastly := 31; else lastly := 15; end if;
          if b_ly = lastly then
            b_w <= '1';
            b_ly <= 0;
            if (gal = '1' and b_s = 0) or (gal = '0' and b_s = 1) then
              bst <= B_IDLE;
            else
              b_s <= b_s - 1;
              bst <= B_SCHK;
            end if;
          else
            b_ly <= b_ly + 1;
          end if;
      end case;

      -- etapa 2: la ROM 5F registra rom5f_a; las etiquetas esperan un ciclo
      b3_val  <= b2_val;
      b3_y    <= b2_y;
      b3_pix  <= b2_pix;
      b3_col  <= b2_col;
      b3_bank <= b2_bank;

      -- etapa 3: dato de ROM 5F -> PROM 4A -> escritura si no es transparente
      if (b3_val = '1') and (lut_s_q(4 downto 0) /= "00000") then
        sb_we <= '1';
        sb_wa <= b3_bank & b3_y;
        sb_wd <= "000000" & "0" & lut_s_q(4 downto 0);
      end if;

      -- estrellas: etapa 1 (posicion), etapa 2 (escritura)
      s1_val <= '0';
      if bst = B_STAR then s1_val <= '1'; end if;
      -- etapa 1: indice + desplazamiento; etapa 1b: modulo 2^17-1; etapa 2: x, y
      s1_sum <= resize(unsigned(st_q(22 downto 6)), 18) + resize(scrollpos, 18);
      s1_c   <= st_q(5 downto 0);
      s1b_v  <= s1_val and stars_on;
      if s1_sum >= 131071 then sumv := s1_sum - 131071; else sumv := s1_sum; end if;
      s2_x   <= sumv(8 downto 1);
      s2_y   <= sumv(16 downto 9);
      s2_c   <= s1_c;
      if (s1b_v = '1') and (s1_c /= "000000") then s2_val <= '1'; else s2_val <= '0'; end if;
      if (s2_val = '1') and (((rowm = '0') and (to_integer(s2_x) = b_x)) or
         ((rowm = '1') and (to_integer(s2_y) - 16 = b_x))) and ((s2_y(0) xor s2_x(3)) = '1') and
         (s2_y >= 16) and (s2_y <= 239) then
        sb_we <= '1';
        if rowm = '1' then sb_wa <= b_bank & '0' & s2_x;
        else sb_wa <= b_bank & '0' & (s2_y - 16); end if;
        sb_wd <= s2_c & "000000";
      end if;

      -- desplazamiento: una vez por cuadro (a 0 si las estrellas estan apagadas)
      if (h = 700) and (v = 0) then
        if stars_on = '1' then
          if scrollpos = 131070 then scrollpos <= (others => '0'); else scrollpos <= scrollpos + 1; end if;
        else scrollpos <= (others => '0'); end if;
      end if;
    end if;
  end process;

  u_stars : entity work.ARC_STARS
    port map (CLK => clk_pix, ADDR => std_logic_vector(b_cnt), DATA => st_q);

  lut_s_a <= ct_b & b3_col & b3_pix;

  u_lut_s : entity work.ARC_ROM_LUT
    port map (ADDR => lut_s_a, DATA => lut_s_q,
              WCLK => clk_core, WE => w_lut, WADDR => ld_a(7 downto 0), WDATA => ld_d);

end RTL;
