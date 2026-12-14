-- RAM de Space Invaders (0x2000-0x3FFF, 8 KB): 1 KB de trabajo + 7 KB de video (1 bit por pixel).
-- Puerto A: la CPU (clk_core), puerto B: lectura del renderizador (clk_pix).
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity arc_inv_ram is
  port (
    clk_a : in  std_logic;
    we_a  : in  std_logic;
    a_a   : in  std_logic_vector(12 downto 0);
    d_a   : in  std_logic_vector(7 downto 0);
    q_a   : out std_logic_vector(7 downto 0);
    clk_b : in  std_logic;
    a_b   : in  std_logic_vector(12 downto 0);
    q_b   : out std_logic_vector(7 downto 0)
  );
end;

architecture rtl of arc_inv_ram is
  type ram_t is array (0 to 8191) of std_logic_vector(7 downto 0);
  signal ram : ram_t := (others => (others => '0'));
begin
  p_a : process(clk_a)
  begin
    if rising_edge(clk_a) then
      if we_a = '1' then
        ram(to_integer(unsigned(a_a))) <= d_a;
        q_a <= d_a;                       -- write-through (el unico modo de escritura de la DPB que acepta Gowin)
      else
        q_a <= ram(to_integer(unsigned(a_a)));
      end if;
    end if;
  end process;

  p_b : process(clk_b)
  begin
    if rising_edge(clk_b) then
      q_b <= ram(to_integer(unsigned(a_b)));
    end if;
  end process;
end;
