--
-- A simulation model of Pacman hardware
-- Copyright (c) MikeJ - January 2006
--
-- Port a Gowin (Tang Nano 9K) del generador de relojes.
--
-- IMPORTANTE: el bus de video alterna CPU/VRAM con hcnt(1); ese reparto
-- de 4 ciclos por ENA_6 es lo que permite que ambos compartan la memoria.
--
--   reloj base = 23,625 MHz (rPLL clk_arc, CLKOUTD)
--   ENA_6      = 1 de cada 4 ciclos  -> 5,906 MHz
--   ENA_12     = 1 de cada 2 ciclos  -> 11,8 MHz
--
-- Pengo: el mismo rPLL da ademas el reloj de la PSRAM (47,25 MHz, CLKOUT)
-- y su copia a 90 grados (CLKOUTP), sincronos con el del core.

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.std_logic_unsigned.all;
  use ieee.numeric_std.all;

use work.pkg_arc.all;

entity ARC_CLOCKS is
  port (
    I_CLK_REF         : in    std_logic;
    I_RESET_L         : in    std_logic;
    --
    O_CLK_REF         : out   std_logic;
    --
    O_ENA_12          : out   std_logic;
    O_ENA_6           : out   std_logic;
    O_CLK             : out   std_logic;
    O_CLK_MEM         : out   std_logic;  -- 47,25 MHz (PSRAM)
    O_CLK_MEM_P       : out   std_logic;  -- 47,25 MHz a 90 grados
    O_PLL_LOCK        : out   std_logic;
    O_RESET           : out   std_logic
    );
end;

architecture RTL of ARC_CLOCKS is

  signal clk            : std_logic;
  signal clk_mem        : std_logic;
  signal clk_mem_p      : std_logic;
  signal pll_lock       : std_logic;
  signal delay_count    : std_logic_vector(7 downto 0);
  signal div_cnt        : std_logic_vector(1 downto 0);

begin

  u_pll : entity work.clk_arc
    port map (
      clkin   => I_CLK_REF,
      clkout  => clk,
      clkmem  => clk_mem,
      clkmemp => clk_mem_p,
      lock    => pll_lock
      );

  O_CLK       <= clk;
  O_CLK_MEM   <= clk_mem;
  O_CLK_MEM_P <= clk_mem_p;
  O_PLL_LOCK  <= pll_lock;
  O_CLK_REF <= clk;

  -- Reset diferido (256 ciclos), sujeto al lock de la PLL.
  p_delay : process
  begin
    wait until rising_edge(clk);
    if (I_RESET_L = '0') or (pll_lock = '0') then
      delay_count <= x"00";
      O_RESET     <= '1';
    elsif (delay_count = x"FF") then
      O_RESET     <= '0';
    else
      delay_count <= delay_count + "1";
      O_RESET     <= '1';
    end if;
  end process;

  p_clk_div : process
  begin
    wait until rising_edge(clk);
    if (I_RESET_L = '0') or (pll_lock = '0') then
      div_cnt <= (others => '0');
    else
      div_cnt <= div_cnt + "1";
    end if;
  end process;

  -- Igual que el original: ENA_12 = div(0), ENA_6 = div(0) and not div(1)
  O_ENA_12 <= div_cnt(0);
  O_ENA_6  <= div_cnt(0) and not div_cnt(1);

end RTL;
