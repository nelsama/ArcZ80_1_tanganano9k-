--
-- Placa de arcades en Tang Nano 9K (Gowin GW1NR-9): Pac-Man, Ms. Pac-Man,
-- Pengo y los juegos futuros que se anadan, con menu y carga desde la SD.
-- Base: pacman_arcade / ms-pacman_arcade / pengo_arcade (proyectos hermanos)
-- y la idea del menu/SD de NEC-PCENGINE_tangnano9k.
--
--   CLOCK_27     pin 52, 27 MHz
--   HDMI         pines 69..75 (TMDS + reloj)
--   Audio        pines 76 (R) y 77 (L)
--   Joystick 1   pines 30/33/34/40 (arriba/abajo/izquierda/derecha)
--   Botones del joystick: pin 35 (start 1; aceptar en el menu) y pin 29 (empujar
--                el bloque de Pengo; fuego en el menu)
--   Botones      pines 4 (S1 = reset), 3 (S2 = volver al menu, mantener
--                ~0,7 s), 85 (insert coin), 86 (volver al menu)
--   SD (SPI)     pines 36 (sck), 37 (cmd/mosi), 38 (cs), 39 (dat0/miso)
--   PSRAM        integrada (puertos O_psram_*/IO_psram_*, sin .cst)
--
-- Video: el core exporta las escrituras de la CPU en la memoria de video
-- (espia O_SNP_*). arc_render mantiene su propia copia y dibuja la imagen
-- ya girada (ROT90) en 720x480 @ 60 Hz por HDMI. No hay framebuffer.
--
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.std_logic_unsigned.all;
  use ieee.numeric_std.all;

entity ARC_top is
  port (
    CLOCK_27      : in  std_logic;

    joy_up        : in  std_logic;
    joy_down      : in  std_logic;
    joy_left      : in  std_logic;
    joy_right     : in  std_logic;
    joy_fire      : in  std_logic;
    joy_start     : in  std_logic;

    btn_reset     : in  std_logic;
    btn_s2        : in  std_logic;
    btn_start1    : in  std_logic;
    btn_credit    : in  std_logic;

    hdmi_tmds_c0_p : out std_logic;
    hdmi_tmds_c0_n : out std_logic;
    hdmi_tmds_c1_p : out std_logic;
    hdmi_tmds_c1_n : out std_logic;
    hdmi_tmds_c2_p : out std_logic;
    hdmi_tmds_c2_n : out std_logic;
    hdmi_tmds_ck_p : out std_logic;
    hdmi_tmds_ck_n : out std_logic;

    audio_out_l   : out std_logic;
    audio_out_r   : out std_logic;

    sd_sck        : out std_logic;
    sd_cmd        : out std_logic;
    sd_cs         : out std_logic;
    sd_dat0       : in  std_logic;

    led_n         : out std_logic_vector(5 downto 0);

    O_psram_ck      : out   std_logic_vector(1 downto 0);
    O_psram_ck_n    : out   std_logic_vector(1 downto 0);
    IO_psram_rwds   : inout std_logic_vector(1 downto 0);
    IO_psram_dq     : inout std_logic_vector(15 downto 0);
    O_psram_reset_n : out   std_logic_vector(1 downto 0);
    O_psram_cs_n    : out   std_logic_vector(1 downto 0)
    );
end;

architecture Behavioral of ARC_top is

  signal core_audio   : std_logic;
  signal core_pcm8    : std_logic_vector(7 downto 0);
  signal pcm16        : unsigned(15 downto 0);
  signal spr_en       : std_logic;
  signal gal_mode     : std_logic;
  signal inv_mode     : std_logic;
  signal iv_we        : std_logic;
  signal iv_a, iv_ra  : std_logic_vector(12 downto 0);
  signal iv_d, iv_q, iv_rq : std_logic_vector(7 downto 0);
  signal mc_mode      : std_logic;
  signal mc_gbk       : std_logic_vector(2 downto 0);
  signal haudio       : std_logic_vector(31 downto 0);
  signal audio_req    : std_logic;
  signal h_tx, v_tx   : unsigned(9 downto 0);
  signal tq0, tq1, tq2 : std_logic_vector(9 downto 0);
  signal core_clk25   : std_logic;

  signal snp_we       : std_logic;
  signal snp_xy       : std_logic;
  signal snp_a        : std_logic_vector(11 downto 0);
  signal snp_d        : std_logic_vector(7 downto 0);

  signal clk135       : std_logic;   -- reloj serie TMDS (27 x 5)
  signal hdmi_lock    : std_logic;
  signal clk_pix      : std_logic;   -- 27 MHz = clk135 / 5 (CLKDIV)
  signal pix_rst_sr   : std_logic_vector(3 downto 0) := (others => '1');
  signal pix_rst      : std_logic;

  component CLKDIV
    generic (
      DIV_MODE : string := "2";
      GSREN    : string := "false"
    );
    port (
      CLKOUT : out std_logic;
      HCLKIN : in  std_logic;
      RESETN : in  std_logic;
      CALIB  : in  std_logic
    );
  end component;

  signal vga_r        : std_logic_vector(7 downto 0);
  signal vga_g        : std_logic_vector(7 downto 0);
  signal vga_b        : std_logic_vector(7 downto 0);
  signal vga_hs       : std_logic;
  signal vga_vs       : std_logic;
  signal vga_de       : std_logic;

  signal i_sw         : std_logic_vector(3 downto 0);
  signal i_button     : std_logic_vector(3 downto 0);

  signal reset_n      : std_logic;
  signal reset_core   : std_logic;

  signal palbank, ctbank, gfxbank : std_logic;
  signal cfg_disp : std_logic_vector(1 downto 0);
  signal ld_we        : std_logic;
  signal ld_tgt       : std_logic_vector(1 downto 0);
  signal ld_a         : std_logic_vector(15 downto 0);
  signal ld_d         : std_logic_vector(7 downto 0);
  signal gfx_req      : std_logic;
  signal gfx_a        : std_logic_vector(21 downto 0);
  signal gfx_ack      : std_logic;
  signal gfx_d        : std_logic_vector(15 downto 0);
  signal machine      : std_logic_vector(1 downto 0);
  signal sd_cs_i      : std_logic;

  -- S2 mantenido ~0,7 s = volver al menu
  signal s2_s         : std_logic_vector(1 downto 0) := "11";
  signal s2_cnt       : unsigned(23 downto 0) := (others => '0');
  signal to_menu      : std_logic := '0';
  signal s2_menu      : std_logic := '0';
  -- boton 86 = volver al menu (con antirrebote)
  signal bk_s         : std_logic_vector(1 downto 0) := "11";
  signal bk_cnt       : unsigned(17 downto 0) := (others => '0');
  signal bk_menu      : std_logic := '0';

begin

  reset_n <= btn_reset;   -- S1 activo en bajo: pulsado = '0'

  -- Reset del core sincronizado y prolongado: la PLL tarda en enganchar
  -- y la RAM de video necesita unos ciclos antes de la primera lectura.
  p_reset : process(core_clk25)
    variable cnt : std_logic_vector(7 downto 0) := (others => '0');
  begin
    if rising_edge(core_clk25) then
      if (reset_n = '0') or (cnt /= x"FF") then
        if (cnt /= x"FF") then
          cnt := cnt + 1;
        end if;
        reset_core <= '1';
      else
        reset_core <= '0';
      end if;
    end if;
  end process;

  p_s2 : process(core_clk25)
  begin
    if rising_edge(core_clk25) then
      s2_s <= s2_s(0) & btn_s2;
      if s2_s(1) = '1' then
        s2_cnt  <= (others => '0');
        s2_menu <= '0';
      else
        if s2_cnt(23) = '0' then s2_cnt <= s2_cnt + 1; end if;
        s2_menu <= s2_cnt(23);
      end if;
      bk_s <= bk_s(0) & btn_credit;
      if bk_s(1) = '1' then
        bk_cnt  <= (others => '0');
        bk_menu <= '0';
      else
        if bk_cnt(17) = '0' then bk_cnt <= bk_cnt + 1; end if;
        bk_menu <= bk_cnt(17);                    -- ~5 ms pulsado
      end if;
    end if;
  end process;
  to_menu <= s2_menu or bk_menu;

  -- ------------------------------------------------------------------
  -- Relojes HDMI
  --   rPLL  27 MHz -> 135 MHz (serie, FCLK de los OSER10)
  --   CLKDIV 135 / 5 -> 27 MHz (pixel, PCLK de los OSER10)
  -- ------------------------------------------------------------------
  u_clk_hdmi : entity work.clk_27x5
    port map (
      clkin  => CLOCK_27,
      clkout => clk135,
      lock   => hdmi_lock
      );

  u_clkdiv : CLKDIV
    generic map (
      DIV_MODE => "5",
      GSREN    => "false"
      )
    port map (
      CLKOUT => clk_pix,
      HCLKIN => clk135,
      RESETN => hdmi_lock,
      CALIB  => '0'
      );

  p_pix_rst : process(clk_pix, hdmi_lock)
  begin
    if hdmi_lock = '0' then
      pix_rst_sr <= (others => '1');
    elsif rising_edge(clk_pix) then
      pix_rst_sr <= pix_rst_sr(2 downto 0) & '0';
    end if;
  end process;
  pix_rst <= pix_rst_sr(3);

  -- ------------------------------------------------------------------
  -- Entradas (activas en bajo en la placa)
  -- ------------------------------------------------------------------
  -- I_SW del core (activo en alto): 3 moneda, 2 start 2, 1 start 1, 0 boton
  i_sw <= (3 => not btn_start1,            -- insert coin
           2 => '0',
           1 => not joy_start,             -- start 1
           0 => not joy_fire);

  i_button <= (3 => not joy_right,
               2 => not joy_left,
               1 => not joy_down,
               0 => not joy_up);

  -- ------------------------------------------------------------------
  -- Core (menu / Pac-Man / Ms. Pac-Man / Pengo)
  -- ------------------------------------------------------------------
  u_core : entity work.ARC
    port map (
      O_AUDIO    => core_audio,
      O_AUDIO8   => core_pcm8,
      I_SW       => i_sw,
      I_BUTTON   => i_button,
      I_RESET    => reset_core,
      I_TO_MENU  => to_menu,
      I_CLK_REF  => CLOCK_27,
      O_CLK_25   => core_clk25,
      O_SNP_WE   => snp_we,
      O_SNP_XY   => snp_xy,
      O_SNP_A    => snp_a,
      O_SNP_D    => snp_d,
      O_FLIP     => open,
      O_PALBANK  => palbank,
      O_CTBANK   => ctbank,
      O_GFXBANK  => gfxbank,
      O_MC       => mc_mode,
      O_GBK      => mc_gbk,
      O_CFG_DISP => cfg_disp,
      O_LD_WE    => ld_we,
      O_LD_TGT   => ld_tgt,
      O_LD_A     => ld_a,
      O_LD_D     => ld_d,
      I_GFX_REQ  => gfx_req,
      I_GFX_A    => gfx_a,
      O_GFX_ACK  => gfx_ack,
      O_GFX_D    => gfx_d,
      O_IV_WE    => iv_we,
      O_IV_A     => iv_a,
      O_IV_D     => iv_d,
      I_IV_Q     => iv_q,
      O_MACHINE  => machine,
      O_SD_SCK   => sd_sck,
      O_SD_CMD   => sd_cmd,
      O_SD_CS    => sd_cs_i,
      I_SD_DAT0  => sd_dat0,
      O_psram_ck      => O_psram_ck,
      O_psram_ck_n    => O_psram_ck_n,
      IO_psram_rwds   => IO_psram_rwds,
      IO_psram_dq     => IO_psram_dq,
      O_psram_reset_n => O_psram_reset_n,
      O_psram_cs_n    => O_psram_cs_n
      );
  sd_cs <= sd_cs_i;
  spr_en <= '0' when machine = "00" else '1';
  gal_mode <= '1' when machine = "11" else '0';
  inv_mode <= '1' when (machine = "10") and (mc_mode = '1') else '0';

  -- RAM de Space Invaders (puerto A: CPU; puerto B: renderizador)
  u_ivram : entity work.arc_inv_ram
    port map (
      clk_a => core_clk25, we_a => iv_we, a_a => iv_a, d_a => iv_d, q_a => iv_q,
      clk_b => clk_pix, a_b => iv_ra, q_b => iv_rq);

  -- ------------------------------------------------------------------
  -- Video: renderizador propio a 27 MHz (ROT90, 720x480)
  -- ------------------------------------------------------------------
  u_video : entity work.arc_render
    port map (
      clk_core => core_clk25,
      snp_we   => snp_we,
      snp_xy   => snp_xy,
      snp_a    => snp_a,
      snp_d    => snp_d,
      gfxbank  => gfxbank,
      mc_mode  => mc_mode,
      mc_gbk   => mc_gbk,
      spr_en   => spr_en,
      gal_mode => gal_mode,
      inv_mode => inv_mode,
      iv_ra    => iv_ra,
      iv_rq    => iv_rq,
      disp     => cfg_disp,
      ctbank   => ctbank,
      palbank  => palbank,
      ld_we    => ld_we,
      ld_tgt   => ld_tgt,
      ld_a     => ld_a,
      ld_d     => ld_d,
      gfx_req  => gfx_req,
      gfx_a    => gfx_a,
      gfx_ack  => gfx_ack,
      gfx_d    => gfx_d,
      clk_pix  => clk_pix,
      out_r    => vga_r,
      out_g    => vga_g,
      out_b    => vga_b,
      out_hs   => vga_hs,
      out_h    => h_tx,
      out_v    => v_tx,
      out_vs   => vga_vs,
      out_de   => vga_de
      );

  -- HDMI con audio de 48 kHz (hdmi_tx / hdmi_audio del proyecto NEC-PCENGINE)
  u_pcm : entity work.arc_hdmi_pcm
    port map (clk => core_clk25, audio => core_pcm8, pcm => pcm16);

  u_haud : entity work.hdmi_audio
    port map (clk => core_clk25, left => pcm16, right => pcm16, req => audio_req, audio => haudio);

  u_tx : entity work.hdmi_tx
    generic map (FULL => true)
    port map (
      clk => clk_pix, h_cnt => h_tx, v_cnt => v_tx,
      hs => vga_hs, vs => vga_vs, de => vga_de,
      rgb => vga_r & vga_g & vga_b,
      audio_req => audio_req, audio => haudio,
      q0 => tq0, q1 => tq1, q2 => tq2);

  u_phy : entity work.hdmi_phy
    port map (
      clk_135 => clk135, clk_pix => clk_pix, lock => hdmi_lock,
      q0 => tq0, q1 => tq1, q2 => tq2,
      tmds_c0_p => hdmi_tmds_c0_p, tmds_c0_n => hdmi_tmds_c0_n,
      tmds_c1_p => hdmi_tmds_c1_p, tmds_c1_n => hdmi_tmds_c1_n,
      tmds_c2_p => hdmi_tmds_c2_p, tmds_c2_n => hdmi_tmds_c2_n,
      tmds_ck_p => hdmi_tmds_ck_p, tmds_ck_n => hdmi_tmds_ck_n);

  audio_out_l <= core_audio;
  audio_out_r <= core_audio;

  -- LEDs (activos en bajo): 0 HDMI, 1 menu, 2 Pac-Man, 3 Pengo, 4 SD activa
  led_n(0) <= not hdmi_lock;
  led_n(1) <= '0' when machine = "00" else '1';
  led_n(2) <= '0' when machine = "01" else '1';
  led_n(3) <= '0' when machine = "10" else '1';
  led_n(4) <= sd_cs_i;
  led_n(5) <= '1';

end Behavioral;
