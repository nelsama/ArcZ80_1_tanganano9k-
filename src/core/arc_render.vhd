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
    spr_en   : in  std_logic;   -- '0' = sin sprites (menu)
    gal_mode : in  std_logic;   -- '1' = hardware Galaxian (maquina 3)
    disp     : in  std_logic_vector(1 downto 0);   -- modo de imagen: 0 = x1,5 vertical, 1 = x1, 2/3 = x2 para monitor girado
    ctbank   : in  std_logic;
    palbank  : in  std_logic;
    -- carga de las RAMs de graficos y PROMs (dominio del core)
    ld_we    : in  std_logic;
    ld_tgt   : in  std_logic_vector(1 downto 0);   -- 1 tiles, 2 sprites, 3 PROMs
    ld_a     : in  std_logic_vector(15 downto 0);
    ld_d     : in  std_logic_vector(7 downto 0);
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

  -- ------------------------------------------------------------------
  -- Memoria de video propia
  -- ------------------------------------------------------------------
  type ram1k_t is array (0 to 1023) of std_logic_vector(7 downto 0);
  type reg16_t is array (0 to 15)   of std_logic_vector(7 downto 0);
  signal vram  : ram1k_t;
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
  signal t1_xx   : unsigned(2 downto 0) := (others => '0');
  signal t1_yy   : unsigned(2 downto 0) := (others => '0');
  signal t1_y    : unsigned(7 downto 0) := (others => '0');
  signal t1_win, t1_de, t1_hs, t1_vs : std_logic := '0';

  signal vram_q, cram_q : std_logic_vector(7 downto 0) := (others => '0');

  signal t2_xx   : unsigned(2 downto 0) := (others => '0');
  signal t2_yy   : unsigned(2 downto 0) := (others => '0');
  signal t2_y    : unsigned(7 downto 0) := (others => '0');
  signal t2_win, t2_de, t2_hs, t2_vs : std_logic := '0';

  signal rom5e_a : std_logic_vector(12 downto 0);
  signal rom5e_q : std_logic_vector(7 downto 0);

  signal t3_xx   : unsigned(1 downto 0) := (others => '0');
  signal t3_col  : std_logic_vector(4 downto 0) := (others => '0');
  signal t3_win, t3_de, t3_hs, t3_vs : std_logic := '0';

  signal t3_pix  : std_logic_vector(1 downto 0);
  signal lut_t_a : std_logic_vector(7 downto 0);
  signal lut_t_q : std_logic_vector(7 downto 0);

  signal t4_idx  : std_logic_vector(5 downto 0) := (others => '0');
  signal pal_a   : std_logic_vector(4 downto 0);
  signal t4_win, t4_de, t4_hs, t4_vs : std_logic := '0';
  signal pal_q   : std_logic_vector(7 downto 0);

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
  type bstate_t is (B_IDLE, B_CLEAR, B_STAR, B_BUL, B_SPR);
  signal bst      : bstate_t := B_IDLE;
  signal b_bank   : std_logic := '0';
  signal b_x      : integer range -1024 to 1023 := 0;   -- x nativa a construir
  signal b_cnt    : unsigned(7 downto 0) := (others => '0');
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
  signal b2_xx    : unsigned(1 downto 0) := (others => '0');
  signal b2_col   : std_logic_vector(4 downto 0) := (others => '0');
  signal b2_bank  : std_logic := '0';
  signal rom5f_a  : std_logic_vector(12 downto 0) := (others => '0');
  -- etapa 3: alineada con rom5f_q (rom5f_a es registro y la ROM registra
  -- otra vez: el dato llega 2 ciclos despues de B_SPR)
  signal b3_val   : std_logic := '0';
  signal b3_y     : unsigned(8 downto 0) := (others => '0');
  signal b3_xx    : unsigned(1 downto 0) := (others => '0');
  signal b3_col   : std_logic_vector(4 downto 0) := (others => '0');
  signal b3_bank  : std_logic := '0';
  signal rom5f_q  : std_logic_vector(7 downto 0);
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
  signal w_tile, w_spr, w_lut, w_pal : std_logic;

begin

  gal <= gal_s(1);
  w_tile <= ld_we when ld_tgt = "01" else '0';
  w_spr  <= ld_we when ld_tgt = "10" else '0';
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
    end if;
  end process;
  gfx_b <= bank_s2(2);
  ct_b  <= bank_s2(1);
  pal_b <= bank_s2(0);

  p_vram : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      if (ev_we = '1') and (ev_xy = '0') and (ev_a(11 downto 10) = "00") then
        vram(to_integer(unsigned(ev_a(9 downto 0)))) <= ev_d;
      end if;
      vram_q <= vram(to_integer(t1_addr));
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
      if gal = '0' then stars_on <= '0'; end if;
      if ev_we = '1' then
        if ev_xy = '1' then
          xy(to_integer(unsigned(ev_a(3 downto 0)))) <= ev_d;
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

  -- T1: direccion de VRAM/CRAM (la RAM la registra en el flanco siguiente y
  --     entrega codigo/color durante T2)
  p_t1 : process(clk_pix)
    variable tc, vr : integer;
    variable y16, scr : unsigned(7 downto 0);
  begin
    if rising_edge(clk_pix) then
      t1_xx <= a_x(2 downto 0);
      t1_y  <= a_y;
      t1_x9 <= a_x;
      if gal = '1' then
        -- Galaxian: mapa de 32 x 32 tiles, scroll vertical por columna, visible desde la fila 2
        scr  := unsigned(gscr(to_integer(a_x(7 downto 3))));
        y16  := a_y + to_unsigned(16, 8) + scr;
        t1_addr <= y16(7 downto 3) & a_x(7 downto 3);
        t1_yy   <= y16(2 downto 0);
        t1_gc   <= gcol(to_integer(a_x(7 downto 3)))(2 downto 0);
        t1_win  <= a_win and not a_x(8);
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
        t1_yy  <= a_y(2 downto 0);
        t1_win <= a_win;
      end if;
      t1_de <= a_de; t1_hs <= a_hs; t1_vs <= a_vs;
    end if;
  end process;

  -- buffer de sprites: la direccion se presenta en T2 (y de T2) y la RAM
  -- entrega el dato registrado durante T3, junto al pixel de tile.
  sb_ra <= (not b_bank) & t2_x9 when disp_s(3) = '1' else (not b_bank) & '0' & t2_y;   -- banco que NO se esta construyendo

  -- T2: codigo de tile -> direccion de ROM 5E (dato durante T3)
  rom5e_a <= gfx_b & vram_q & std_logic_vector(not t2_xx(2) & t2_yy);

  u_rom5e : entity work.ARC_ROM_TILE
    port map (CLK => clk_pix, ENA => '1', ADDR => rom5e_a, DATA => rom5e_q,
              WCLK => clk_core, WE => w_tile, WADDR => ld_a(12 downto 0), WDATA => ld_d);

  p_t2 : process(clk_pix)
  begin
    if rising_edge(clk_pix) then
      t2_xx  <= t1_xx;  t2_yy <= t1_yy; t2_y <= t1_y; t2_x9 <= t1_x9;
      t2_win <= t1_win; t2_de <= t1_de; t2_hs <= t1_hs; t2_vs <= t1_vs;

      t2_gc  <= t1_gc;
      t3_xx  <= t2_xx(1 downto 0);
      if gal = '1' then
        t3_col <= "00" & t2_gc;
      else
        t3_col <= cram_q(4 downto 0);
      end if;
      t3_win <= t2_win; t3_de <= t2_de; t3_hs <= t2_hs; t3_vs <= t2_vs;
    end if;
  end process;

  -- T3: pixel de tile + PROM 4A, mezcla con sprite
  t3_pix  <= pix2(rom5e_q, t3_xx);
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
      if spr /= "000000" then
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
  -- BUFFER DE SPRITES
  -- ##################################################################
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
    variable lxf, lyf, xb, yb, xn, lastly : integer;
    variable hit    : boolean;
    variable sumv   : unsigned(17 downto 0);
  begin
    if rising_edge(clk_pix) then
      sb_we  <= '0';
      b2_val <= '0';
      spr_s  <= spr_s(0) & spr_en;
      gal_s  <= gal_s(0) & gal_mode;

      -- parametros del sprite b_s (registro; B_SPR espera un ciclo tras cambiar b_s)
      if gal = '1' then
        a0 := gspr(4 * b_s + 1);
        sp_fx   <= a0(6); sp_fy <= a0(7);
        sp_code <= a0(5 downto 0);
        sp_col  <= "00" & gspr(4 * b_s + 2)(2 downto 0);
        sp_sxs  <= (to_integer(unsigned(gspr(4 * b_s + 3))) + 1) mod 256;
        if b_s < 3 then
          sp_y0 <= ((240 - to_integer(unsigned(gspr(4 * b_s))) + 1) mod 256) - 16;
        else
          sp_y0 <= ((240 - to_integer(unsigned(gspr(4 * b_s)))) mod 256) - 16;
        end if;
      else
        a0 := attr(2 * b_s);
        sp_fx   <= a0(0); sp_fy <= a0(1);
        sp_code <= a0(7 downto 2);
        sp_col  <= attr(2 * b_s + 1)(4 downto 0);
        sp_sxs  <= SXC - to_integer(unsigned(xy(2 * b_s + 1)));
        if b_s <= 2 then
          sp_y0 <= to_integer(unsigned(xy(2 * b_s))) - SYC + 1;
        else
          sp_y0 <= to_integer(unsigned(xy(2 * b_s))) - SYC;
        end if;
      end if;

      case bst is
        when B_IDLE =>
          if h = 0 then
            b_bank <= not b_bank;      -- el banco recien construido pasa a mostrarse
            rowm <= disp_s(3);
            b_hi <= '0';
            b_cnt  <= (others => '0');
            bst    <= B_CLEAR;
          end if;

        when B_CLEAR =>
          sb_we <= '1';
          sb_wa <= b_bank & b_hi & b_cnt;
          sb_wd <= (others => '0');
          b_cnt <= b_cnt + 1;
          if rowm = '1' and b_hi = '0' and b_cnt = 255 then
            b_hi <= '1';
          end if;
          if (rowm = '0' and b_cnt = 255) or (rowm = '1' and b_hi = '1' and b_cnt = 31) then
            b_hi <= '0';
            b_cnt <= (others => '0');
            b_x <= bx_c;
            b_ly <= 0;
            if gal = '1' then
              bst <= B_STAR;
            else
              b_s <= 6;
              b_w <= '1';
              bst <= B_SPR;
            end if;
          end if;

        when B_STAR =>
          -- 252 estrellas (la ROM las lee una por ciclo; la escritura va en la etapa 2)
          b_cnt <= b_cnt + 1;
          if b_cnt = 255 then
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
              bst  <= B_SPR;
            else
              b_s <= b_s + 1;
            end if;
          end if;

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
          if b_w = '1' then hit := false; end if;
          if fx then lxf := 15 - lx; else lxf := lx; end if;
          if fy then lyf := 15 - ly; else lyf := ly; end if;
          if hit then
            case lxf / 4 is
              when 0      => xb := 8;
              when 1      => xb := 16;
              when 2      => xb := 24;
              when others => xb := 0;
            end case;
            if lyf < 8 then yb := lyf; else yb := lyf + 24; end if;
            rom5f_a <= gfx_b & code6 & std_logic_vector(to_unsigned(xb + yb, 6));
            b2_val  <= '1';
            if rowm = '1' then b2_y <= to_unsigned(xn, 9);
            else b2_y <= to_unsigned(ys, 9); end if;
            b2_xx   <= to_unsigned(lxf mod 4, 2);
            b2_col  <= colv;
            b2_bank <= b_bank;
          end if;

          if rowm = '1' and gal = '0' then lastly := 31; else lastly := 15; end if;
          b_w <= '0';
          if b_w = '1' then
            null;
          elsif b_ly = lastly then
            b_w <= '1';
            b_ly <= 0;
            if (gal = '1' and b_s = 0) or (gal = '0' and b_s = 1) then
              bst <= B_IDLE;
            else
              b_s <= b_s - 1;
            end if;
          else
            b_ly <= b_ly + 1;
          end if;
      end case;

      -- etapa 2: la ROM 5F registra rom5f_a; las etiquetas esperan un ciclo
      b3_val  <= b2_val;
      b3_y    <= b2_y;
      b3_xx   <= b2_xx;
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

  u_rom5f : entity work.ARC_ROM_SPR
    port map (CLK => clk_pix, ENA => '1', ADDR => rom5f_a, DATA => rom5f_q,
              WCLK => clk_core, WE => w_spr, WADDR => ld_a(12 downto 0), WDATA => ld_d);

  lut_s_a <= ct_b & b3_col & pix2(rom5f_q, b3_xx);

  u_lut_s : entity work.ARC_ROM_LUT
    port map (ADDR => lut_s_a, DATA => lut_s_q,
              WCLK => clk_core, WE => w_lut, WADDR => ld_a(7 downto 0), WDATA => ld_d);

end RTL;
