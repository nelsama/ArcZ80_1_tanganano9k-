library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
entity tb_snd is end;
architecture sim of tb_snd is
  signal clk : std_logic := '0';
  signal rst, wr : std_logic := '0';
  signal a : std_logic_vector(15 downto 0) := (others => '0');
  signal d : std_logic_vector(7 downto 0) := (others => '0');
  signal audio : std_logic_vector(7 downto 0);
  signal done : boolean := false;
begin
  clk <= not clk after 21.164 ns when not done;
  u : entity work.arc_gal_snd port map (clk => clk, rst => rst, wr => wr, a => a, d => d, audio => audio);

  p_stim : process
    procedure w(addr : integer; dat : integer) is begin
      wait until rising_edge(clk);
      a <= std_logic_vector(to_unsigned(addr, 16)); d <= std_logic_vector(to_unsigned(dat, 8)); wr <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk); wr <= '0';
    end procedure;
  begin
    rst <= '1'; wait for 1 us; rst <= '0';
    -- 0..100 ms: tono pitch 0x80 vol 3
    w(16#7800#, 16#80#); w(16#6806#, 1); w(16#6807#, 1);
    wait for 100 ms; w(16#7800#, 16#FF#);
    -- fondo: 3 voces con LFO = 0001
    w(16#6004#, 1); w(16#6800#, 1); w(16#6801#, 1); w(16#6802#, 1);
    wait for 300 ms; w(16#6800#, 0); w(16#6801#, 0); w(16#6802#, 0);
    -- ruido 100 ms, luego decae
    w(16#6803#, 1); wait for 100 ms; w(16#6803#, 0);
    wait for 400 ms;
    -- disparo
    w(16#6805#, 1); wait for 10 ms; w(16#6805#, 0);
    wait for 1000 ms;
    done <= true; wait;
  end process;

  p_dump : process
    file o : text open write_mode is "build/snd/audio.txt";
    variable l : line;
  begin
    while not done loop
      for i in 1 to 492 loop wait until rising_edge(clk); end loop;   -- ~48 kHz
      write(l, to_integer(unsigned(audio))); writeline(o, l);
    end loop;
    wait;
  end process;
end;
