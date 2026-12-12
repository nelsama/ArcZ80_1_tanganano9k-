-- Compara el sonido de Galaxian refactorizado (arc_gal_snd) con la referencia (arc_gal_snd_ref)
-- con el mismo estimulo. Vuelca la salida (media de 516 ciclos ~ 48 kHz) y una muestra instantanea.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
entity tb_snd_cmp is generic (SC : integer := 0); end;
architecture sim of tb_snd_cmp is
  signal clk : std_logic := '0';
  signal rst, wr : std_logic := '0';
  signal a : std_logic_vector(15 downto 0) := (others => '0');
  signal d : std_logic_vector(7 downto 0) := (others => '0');
  signal au_n, au_r : std_logic_vector(7 downto 0);
  signal done : boolean := false;
begin
  clk <= not clk after 20.202 ns when not done;
  un : entity work.arc_gal_snd     port map (clk => clk, rst => rst, wr => wr, a => a, d => d, audio => au_n);
  ur : entity work.arc_gal_snd_ref port map (clk => clk, rst => rst, wr => wr, a => a, d => d, audio => au_r);

  p_stim : process
    procedure w(addr : integer; dat : integer) is begin
      wait until rising_edge(clk);
      a <= std_logic_vector(to_unsigned(addr, 16)); d <= std_logic_vector(to_unsigned(dat, 8)); wr <= '1';
      wait until rising_edge(clk); wait until rising_edge(clk); wr <= '0';
    end procedure;
  begin
    rst <= '1'; wait for 1 us; rst <= '0';
    if SC = 0 then          -- tono
      w(16#7800#, 16#80#); w(16#6806#, 1); w(16#6807#, 1); wait for 40 ms;
    elsif SC = 1 then       -- fondo con las tres voces y LFO
      w(16#6004#, 1); w(16#6800#, 1); w(16#6801#, 1); w(16#6802#, 1); wait for 200 ms;
    elsif SC = 2 then       -- golpe
      w(16#6803#, 1); wait for 60 ms; w(16#6803#, 0); wait for 80 ms;
    elsif SC = 3 then       -- disparo
      w(16#6805#, 1); wait for 10 ms; w(16#6805#, 0); wait for 150 ms;
    elsif SC = 4 then       -- reposo
      wait for 30 ms;
    else                    -- todo junto, con cambios de volumen, LFO y pitch
      w(16#7800#, 16#A0#); w(16#6806#, 1); w(16#6004#, 1); w(16#6005#, 1);
      w(16#6800#, 1); w(16#6801#, 1); w(16#6802#, 1);
      wait for 40 ms; w(16#6803#, 1); wait for 25 ms; w(16#6803#, 0);
      wait for 20 ms; w(16#6805#, 1); wait for 8 ms; w(16#6805#, 0);
      w(16#6807#, 1); w(16#7800#, 16#C0#);
      wait for 60 ms; w(16#6806#, 0); w(16#6803#, 1); wait for 15 ms; w(16#6803#, 0);
      wait for 30 ms; w(16#6805#, 1); wait for 30 ms; w(16#6805#, 0); w(16#6800#, 0);
      wait for 60 ms;
    end if;
    done <= true; wait;
  end process;

  p_dump : process
    file fn : text open write_mode is "build/snd4/n" & integer'image(SC) & ".txt";
    file fr : text open write_mode is "build/snd4/r" & integer'image(SC) & ".txt";
    variable l : line;
    variable accn, accr : integer;
  begin
    while not done loop
      accn := 0; accr := 0;
      for i in 1 to 516 loop
        wait until rising_edge(clk);
        accn := accn + to_integer(unsigned(au_n)); accr := accr + to_integer(unsigned(au_r));
      end loop;
      write(l, real(accn) / 516.0); writeline(fn, l);
      write(l, real(accr) / 516.0); writeline(fr, l);
    end loop;
    wait;
  end process;
end;
