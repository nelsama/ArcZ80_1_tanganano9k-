-- Copyright (C)2014-2023 Gowin Semiconductor Corporation.
--
-- PLL del nucleo Pengo (Tang Nano 9K)
--
-- Frecuencias segun Gowin (rPLL):
--   PFD     = FCLKIN / (IDIV_SEL+1)            -> 3..400 MHz
--   CLKOUT  = PFD * (FBDIV_SEL+1)              (ODIV_SEL NO divide CLKOUT)
--   VCO     = CLKOUT * ODIV_SEL                -> 400..1200 MHz
--   CLKOUTP = CLKOUT desfasado PSDA_SEL * 22,5 grados
--   CLKOUTD = CLKOUT / DYN_SDIV_SEL
--
-- Configuracion (validada en la placa con psram_test y flash_test):
--   IDIV_SEL     = 5   -> PFD 4,5 MHz
--   FBDIV_SEL    = 10  -> x11: CLKOUT 49,5 MHz  (PSRAM y cargador)
--   ODIV_SEL     = 16  -> VCO 792 MHz
--   PSDA_SEL     = "0100" -> CLKOUTP 49,5 MHz a 90 grados (O_psram_ck)
--   DYN_SDIV_SEL = 2   -> CLKOUTD 24,75 MHz (reloj del core)
--
-- 24,75 MHz es +0,7 % respecto al cristal de la placa real (24,576 = 18,432 x 4/3
-- no se alcanza con el rPLL desde 27 MHz): ENA_6 = 1 de cada 4 da 6,1875 MHz
-- (placa real 6,144) y la CPU 3,094 MHz (real 3,072).
-- Los tres relojes salen del mismo VCO: el core (CLKOUTD) y la PSRAM
-- (CLKOUT) son sincronos, con relacion 1:2.

library IEEE;
  use IEEE.STD_LOGIC_1164.all;

entity clk_arc is
  port (
    clkin   : in  std_logic;
    clkout  : out std_logic;   -- 23,625 MHz (core)
    clkmem  : out std_logic;   -- 47,25 MHz (PSRAM)
    clkmemp : out std_logic;   -- 47,25 MHz a 90 grados
    lock    : out std_logic
  );
end;

architecture Behavioral of clk_arc is

  signal gw_gnd : std_logic;
  signal FBDSEL_i : std_logic_vector(5 downto 0);
  signal IDSEL_i  : std_logic_vector(5 downto 0);
  signal ODSEL_i  : std_logic_vector(5 downto 0);
  signal PSDA_i   : std_logic_vector(3 downto 0);
  signal DUTYDA_i : std_logic_vector(3 downto 0);
  signal FDLY_i   : std_logic_vector(3 downto 0);

  component rPLL
    generic (
      FCLKIN          : in string  := "100.0";
      DEVICE          : in string  := "GW1N-4";
      DYN_IDIV_SEL    : in string  := "false";
      IDIV_SEL        : in integer := 0;
      DYN_FBDIV_SEL   : in string  := "false";
      FBDIV_SEL       : in integer := 0;
      DYN_ODIV_SEL    : in string  := "false";
      ODIV_SEL        : in integer := 8;
      PSDA_SEL        : in string  := "0000";
      DYN_DA_EN       : in string  := "false";
      DUTYDA_SEL      : in string  := "1000";
      CLKOUT_FT_DIR   : in bit     := '1';
      CLKOUTP_FT_DIR  : in bit     := '1';
      CLKOUT_DLY_STEP : in integer := 0;
      CLKOUTP_DLY_STEP: in integer := 0;
      CLKOUTD3_SRC    : in string  := "CLKOUT";
      CLKFB_SEL       : in string  := "internal";
      CLKOUT_BYPASS   : in string  := "false";
      CLKOUTP_BYPASS  : in string  := "false";
      CLKOUTD_BYPASS  : in string  := "false";
      CLKOUTD_SRC     : in string  := "CLKOUT";
      DYN_SDIV_SEL    : in integer := 2
    );
    port (
      CLKOUT  : out std_logic;
      LOCK    : out std_logic;
      CLKOUTP : out std_logic;
      CLKOUTD : out std_logic;
      CLKOUTD3: out std_logic;
      RESET   : in  std_logic;
      RESET_P : in  std_logic;
      CLKIN   : in  std_logic;
      CLKFB   : in  std_logic;
      FBDSEL  : in  std_logic_vector(5 downto 0);
      IDSEL   : in  std_logic_vector(5 downto 0);
      ODSEL   : in  std_logic_vector(5 downto 0);
      PSDA    : in  std_logic_vector(3 downto 0);
      DUTYDA  : in  std_logic_vector(3 downto 0);
      FDLY    : in  std_logic_vector(3 downto 0)
    );
  end component;

begin
  gw_gnd  <= '0';
  FBDSEL_i <= (others => '0');
  IDSEL_i  <= (others => '0');
  ODSEL_i  <= (others => '0');
  PSDA_i   <= (others => '0');
  DUTYDA_i <= (others => '0');
  FDLY_i   <= "1111";

  rpll_inst : rPLL
    generic map (
      FCLKIN           => "27",
      DEVICE           => "GW1NR-9C",
      DYN_IDIV_SEL     => "false",
      IDIV_SEL         => 5,    -- /6  -> PFD 4,5 MHz
      DYN_FBDIV_SEL    => "false",
      FBDIV_SEL        => 10,   -- x11 -> CLKOUT 49,5 MHz
      DYN_ODIV_SEL     => "false",
      ODIV_SEL         => 16,   -- VCO 792 MHz
      PSDA_SEL         => "0100", -- CLKOUTP a 90 grados
      DYN_DA_EN        => "false",
      DUTYDA_SEL       => "1000",
      CLKOUT_FT_DIR    => '1',
      CLKOUTP_FT_DIR   => '1',
      CLKOUT_DLY_STEP  => 0,
      CLKOUTP_DLY_STEP => 0,
      CLKFB_SEL        => "internal",
      CLKOUT_BYPASS    => "false",
      CLKOUTP_BYPASS   => "false",
      CLKOUTD_BYPASS   => "false",
      DYN_SDIV_SEL     => 2,    -- CLKOUTD = CLKOUT/2 = 24,75 MHz
      CLKOUTD_SRC      => "CLKOUT",
      CLKOUTD3_SRC     => "CLKOUT"
    )
    port map (
      CLKOUT   => clkmem,
      LOCK     => lock,
      CLKOUTP  => clkmemp,
      CLKOUTD  => clkout,
      CLKOUTD3 => open,
      RESET    => gw_gnd,
      RESET_P  => gw_gnd,
      CLKIN    => clkin,
      CLKFB    => gw_gnd,
      FBDSEL   => FBDSEL_i,
      IDSEL    => IDSEL_i,
      ODSEL    => ODSEL_i,
      PSDA     => PSDA_i,
      DUTYDA   => DUTYDA_i,
      FDLY     => FDLY_i
    );

end Behavioral;
