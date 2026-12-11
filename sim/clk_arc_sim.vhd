--
-- Modelo de simulacion del rPLL del core (clk_arc), solo GHDL.
--
-- Replica la configuracion real (src/gowin/clk_arc.vhd):
--   clkmem  49,5 MHz  (CLKOUT,  20,202 ns)
--   clkmemp 47,25 MHz  (CLKOUTP, desfasado 90 grados)
--   clkout  23,625 MHz (CLKOUTD = CLKOUT / 2), flancos alineados con clkmem
--   lock    a 1 tras 50 us
--
-- La alineacion clkout/clkmem importa: el puerto Z80 <-> PSRAM cruza entre
-- los dos dominios suponiendolos sincronos, como en el PLL real.
-- En los flancos coincidentes, clkout sube un ciclo delta ANTES que clkmem:
-- asi el core ve los registros del dominio de memoria con su valor previo,
-- como en el hardware. En el sentido contrario, la memoria ve el valor
-- nuevo del core un ciclo de 21 ns antes que en el hardware: el margen
-- que mida la simulacion es optimista en un ciclo de clkmem como mucho.

library ieee;
  use ieee.std_logic_1164.all;

entity clk_arc is
  port (
    clkin   : in  std_logic;
    clkout  : out std_logic;
    clkmem  : out std_logic;
    clkmemp : out std_logic;
    lock    : out std_logic
  );
end;

architecture sim of clk_arc is
  constant T_MEM : time := 20.202 ns;
  signal b, m1, m2, m3, m4, m, mp, c : std_logic := '0';
begin
  b  <= not b after T_MEM / 2;
  -- clkmem: 6 deltas despues de b (clkout: 1), para que el core siga yendo
  -- por delante aunque su reloj pase por asignaciones intermedias
  m1 <= b;  m2 <= m1;  m3 <= m2;  m4 <= m3;
  m  <= m4;
  mp <= transport m after T_MEM / 4;
  process(b)
  begin
    if rising_edge(b) then
      c <= not c;               -- clkout: 1 delta despues de b
    end if;
  end process;
  clkmem  <= m;
  clkmemp <= mp;
  clkout  <= c;
  lock    <= '0', '1' after 50 us;
end sim;
