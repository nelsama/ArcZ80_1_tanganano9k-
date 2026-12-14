-- Generado por tools/mkinvsnd.py: segmentos de sonido de Space Invaders en la PSRAM (pagina 0, desde 0x2000)
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

package arc_inv_snd_tab is
  constant NSEG : integer := 10;
  type seg_u16_t is array (0 to NSEG - 1) of unsigned(15 downto 0);
  type seg_u3_t  is array (0 to NSEG - 1) of unsigned(2 downto 0);
  type seg_b_t   is array (0 to NSEG - 1) of std_logic;
  constant SEG_BASE : seg_u16_t := (x"2000", x"39EC", x"3B3F", x"47F1", x"70B0", x"9067", x"DA56", x"DD02", x"DF6A", x"E1E1");
  constant SEG_END  : seg_u16_t := (x"39EC", x"3B3F", x"47F1", x"70B0", x"9067", x"DA56", x"DD02", x"DF6A", x"E1E1", x"E46A");
  constant SEG_DIV  : seg_u3_t  := ("000", "000", "001", "111", "001", "010", "111", "111", "111", "111");   -- D - 1
  constant SEG_LOOP : seg_b_t   := ('1', '1', '1', '0', '0', '0', '0', '0', '0', '0');
end package;
