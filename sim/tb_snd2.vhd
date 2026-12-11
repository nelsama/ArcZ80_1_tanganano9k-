library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
entity tb_snd2 is generic (SC : integer := 0); end;
architecture sim of tb_snd2 is
  signal clk : std_logic := '0';
  signal rst, wr : std_logic := '0';
  signal a : std_logic_vector(15 downto 0) := (others => '0');
  signal d : std_logic_vector(7 downto 0) := (others => '0');
  signal audio : std_logic_vector(7 downto 0);
  signal done : boolean := false;
begin
  clk <= not clk after 20.202 ns when not done;
  u : entity work.arc_gal_snd port map (clk => clk, rst => rst, wr => wr, a => a, d => d, audio => audio);

  p_stim : process
    procedure w(addr : integer; dat : integer) is begin
      wait until rising_edge(clk);
      a <= std_logic_vector(to_unsigned(addr, 16)); d <= std_logic_vector(to_unsigned(dat, 8)); wr <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk); wr <= '0';
    end procedure;
  begin
    rst <= '1'; wait for 1 us; rst <= '0';
    if SC = 0 then
      w(16#7800#, 16#80#); w(16#6806#, 1); w(16#6807#, 1); wait for 60 ms;
    elsif SC = 1 then
      w(16#6004#, 1); w(16#6800#, 1); w(16#6801#, 1); w(16#6802#, 1); wait for 300 ms;
    elsif SC = 4 then
      wait for 30 ms;
    elsif SC = 2 then
      w(16#6803#, 1); wait for 100 ms; w(16#6803#, 0); wait for 100 ms;
    else
      w(16#6805#, 1); wait for 10 ms; w(16#6805#, 0); wait for 240 ms;
    end if;
    done <= true; wait;
  end process;

  p_dump : process
    file o : text open write_mode is "build/snd3/a" & integer'image(SC) & ".txt";
    variable l : line;
    variable acc : integer;
  begin
    while not done loop
      acc := 0;
      for i in 1 to 516 loop wait until rising_edge(clk); acc := acc + to_integer(unsigned(audio)); end loop;   -- ~48 kHz, promediado
      if SC = 4 then acc := to_integer(unsigned(audio)) * 516; end if;   -- muestreo instantaneo (como el DAC/HDMI)
      write(l, real(acc) / 516.0); writeline(o, l);
    end loop;
    wait;
  end process;
end;
