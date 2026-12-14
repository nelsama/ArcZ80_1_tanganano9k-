import sys; sys.path.insert(0,'tools/jr')
from patchlib import patch
E=[]
E.append(("    gal_mode : in  std_logic;   -- '1' = hardware Galaxian (maquina 3)\n",
"""    gal_mode : in  std_logic;   -- '1' = hardware Galaxian (maquina 3)
    inv_mode : in  std_logic := '0';   -- '1' = Space Invaders (mapa de bits de 1 bit por pixel en la RAM del top)
    iv_ra    : out std_logic_vector(12 downto 0);   -- lectura de la RAM de Space Invaders (dominio de pixel, 1 ciclo de latencia)
    iv_rq    : in  std_logic_vector(7 downto 0) := (others => '0');
"""))
E.append(("  signal t4_win, t4_de, t4_hs, t4_vs : std_logic := '0';\n  signal pal_q   : std_logic_vector(7 downto 0);\n",
"""  signal t4_win, t4_de, t4_hs, t4_vs : std_logic := '0';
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
"""))
E.append(("  jr  <= mc_s2 and not gal;\n","  jr  <= mc_s2 and not gal and not inv;\n  inv <= inv_s(1);\n  iv_ra <= iv_ra_r;\n"))
E.append(("      gal_s  <= gal_s(0) & gal_mode;\n","      gal_s  <= gal_s(0) & gal_mode;\n      inv_s  <= inv_s(0) & inv_mode;\n"))
# pipeline de pixeles de Space Invaders: tras p_a
E.append(("""  -- T1: direccion de VRAM/CRAM (la RAM la registra en el flanco siguiente y
  --     entrega codigo/color durante T2)
  p_t1 : process(clk_pix)""",
"""  -- Space Invaders (a_x = fila de pantalla nativa de Pac-Man 0..287, a_y = 223 - columna): se dibuja con la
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
      iv_ra_r <= std_logic_vector(to_unsigned(yb + 32, 8)) & std_logic_vector(to_unsigned(k, 8)(7 downto 3));
      i1_bit  <= to_unsigned(k, 8)(2 downto 0);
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
  p_t1 : process(clk_pix)"""))
E.append(("""      if t4_idx(5) = '1' then                    -- bala de Galaxian: amarilla (misil) o blanca
        rgb := x"EFEF00";
        if t4_idx(0) = '1' then rgb := x"EFEFEF"; end if;
      end if;
""","""      if t4_idx(5) = '1' then                    -- bala de Galaxian: amarilla (misil) o blanca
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
"""))
patch('src/core/arc_render.vhd', E, 'cp1252')
