library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all; use ieee.std_logic_textio.all;
entity tb_invsnd is end entity;
architecture sim of tb_invsnd is
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal s1, s2 : std_logic_vector(7 downto 0) := (others => '0');
  signal req, ack : std_logic := '0';
  signal a : std_logic_vector(15 downto 0);
  signal d : std_logic_vector(15 downto 0) := (others => '0');
  signal au : std_logic_vector(7 downto 0);
  type mem_t is array (0 to 32767) of std_logic_vector(15 downto 0);
  impure function load return mem_t is
    file f : text open read_mode is "build/isnd/prog.hex";
    variable l : line; variable m : mem_t := (others => (others => '0')); variable i : integer := 0;
    variable w : std_logic_vector(15 downto 0);
  begin
    while not endfile(f) loop
      readline(f, l); hread(l, w); m(i) := w; i := i + 1;
    end loop;
    return m;
  end function;
  constant mem : mem_t := load;
begin
  clk <= not clk after 20.202 ns;
  -- PSRAM: respuesta tras ~0,4 us
  process(req)
  begin
    if req'event then
      d <= mem(to_integer(unsigned(a(15 downto 1)))) after 300 ns;
      ack <= not ack after 400 ns;
    end if;
  end process;
  u : entity work.arc_inv_snd port map (clk, rst, s1, s2, req, a, ack, d, au);
  -- eventos
  process
    file f : text open read_mode is "build/isnd/ev.txt";
    variable l : line; variable t : integer; variable v1, v2 : std_logic_vector(7 downto 0);
    variable now_us : integer := 0;
  begin
    wait for 1 us; rst <= '0';
    while not endfile(f) loop
      readline(f, l); read(l, t); hread(l, v1); hread(l, v2);
      wait for (t - now_us) * 1 us; now_us := t;
      s1 <= v1; s2 <= v2;
    end loop;
    wait;
  end process;
  -- muestreo
  process
    file o : text open write_mode is "build/isnd/out.txt";
    variable l : line;
  begin
    wait for 5 ms;
    loop
      wait for 20 us; wait for 0.8333 us;
      write(l, to_integer(unsigned(au))); writeline(o, l);
    end loop;
  end process;
end architecture;
