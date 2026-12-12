-- Modelo de la lectura de graficos de la PSRAM para los bancos de prueba del renderizador.
-- Peticion/ack por toggle (como arc_prog_mem); la latencia es LAT + (n mod JIT) ciclos de clk.
-- El fichero tiene una palabra (4 hex) por linea: paginas 1..6 (tiles col, tiles fila, sprites col,
-- sprites fila, fuente del menu col y fila) de 4096 palabras cada una (lo genera tools/gfxconv.py).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity gfx_model is
  generic (LAT : integer := 8; JIT : integer := 1; FILE_N : string := "build/rt/gfx.txt");
  port (clk : in std_logic; req : in std_logic; a : in std_logic_vector(21 downto 0);
        ack : out std_logic; d : out std_logic_vector(15 downto 0));
end;

architecture sim of gfx_model is
begin
  process(clk)
    type mem_t is array (0 to 24575) of std_logic_vector(15 downto 0);
    variable m : mem_t := (others => (others => '0'));
    file f : text;
    variable l : line;
    variable w : std_logic_vector(15 downto 0);
    variable k : integer := 0;
    variable loaded : boolean := false;
    variable rq : std_logic := '0';
    variable cnt : integer := -1;
    variable n : integer := 0;
    variable ak : std_logic := '0';
    variable pg : integer;
  begin
    if not loaded then
      loaded := true;
      file_open(f, FILE_N, read_mode);
      while not endfile(f) loop
        readline(f, l); hread(l, w); m(k) := w; k := k + 1;
      end loop;
      file_close(f);
    end if;
    if rising_edge(clk) then
      if cnt < 0 then
        if req /= rq then
          rq := req;
          cnt := LAT + (n mod JIT);
          n := n + 1;
        end if;
      else
        if cnt = 0 then
          pg := to_integer(unsigned(a(18 downto 16)));
          assert a(0) = '0' and pg >= 1 and pg <= 6 report "gfx_model: direccion invalida" severity failure;
          d <= m((pg - 1) * 4096 + to_integer(unsigned(a(12 downto 1))));
          ak := not ak;
          ack <= ak;
          cnt := -1;
        else
          cnt := cnt - 1;
        end if;
      end if;
    end if;
  end process;
end;
