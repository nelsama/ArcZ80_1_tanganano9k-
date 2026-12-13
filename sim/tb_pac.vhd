library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_pac is generic (DISP : integer := 0; LAT : integer := 8; JIT : integer := 1); end;

architecture sim of tb_pac is
  signal clk_pix  : std_logic := '0';
  signal clk_core : std_logic := '0';
  signal snp_we, snp_xy : std_logic := '0';
  signal snp_a : std_logic_vector(11 downto 0) := (others => '0');
  signal snp_d : std_logic_vector(7 downto 0) := (others => '0');
  signal ld_we : std_logic := '0';
  signal ld_tgt : std_logic_vector(1 downto 0) := "00";
  signal ld_a : std_logic_vector(15 downto 0) := (others => '0');
  signal ld_d : std_logic_vector(7 downto 0) := (others => '0');
  signal r, g, b : std_logic_vector(7 downto 0);
  signal hs, vs, de : std_logic;
  signal hh, vv : unsigned(9 downto 0);
  signal done : boolean := false;
  signal cap : boolean := false;
  signal gq_req, gq_ack : std_logic;
  signal gq_a : std_logic_vector(21 downto 0);
  signal gq_d : std_logic_vector(15 downto 0);
begin
  u_gm : entity work.gfx_model generic map (LAT => LAT, JIT => JIT) port map (clk_pix, gq_req, gq_a, gq_ack, gq_d);
  clk_pix  <= not clk_pix  after 18.518 ns when not done;
  clk_core <= not clk_core after 21.164 ns when not done;

  u : entity work.arc_render
    port map (clk_core => clk_core, snp_we => snp_we, snp_xy => snp_xy, snp_a => snp_a, snp_d => snp_d,
              gfxbank => '0', mc_mode => '0', mc_gbk => "000", ctbank => '0', palbank => '0', spr_en => '1', gal_mode => '0', disp => std_logic_vector(to_unsigned(DISP, 2)),
              ld_we => ld_we, ld_tgt => ld_tgt, ld_a => ld_a, ld_d => ld_d,
              gfx_req => gq_req, gfx_a => gq_a, gfx_ack => gq_ack, gfx_d => gq_d,
              clk_pix => clk_pix, out_r => r, out_g => g, out_b => b,
              out_hs => hs, out_h => hh, out_v => vv, out_vs => vs, out_de => de);

  p_stim : process
    file f : text open read_mode is "build/rt/stim.txt";
    variable l : line;
    variable x : std_logic_vector(7 downto 0);
    type ba is array (natural range <>) of std_logic_vector(7 downto 0);
    variable m : ba(0 to 8192 + 8192 + 256 + 32 + 1024 + 256 - 1);
    procedure ld(t : integer; a : integer; d : std_logic_vector(7 downto 0)) is begin
      wait until rising_edge(clk_core);
      ld_tgt <= std_logic_vector(to_unsigned(t, 2)); ld_a <= std_logic_vector(to_unsigned(a, 16));
      ld_d <= d; ld_we <= '1';
      wait until rising_edge(clk_core); ld_we <= '0';
    end procedure;
    procedure ev(xy : std_logic; a : integer; d : std_logic_vector(7 downto 0)) is begin
      wait until rising_edge(clk_core);
      snp_xy <= xy; snp_a <= std_logic_vector(to_unsigned(a, 12)); snp_d <= d; snp_we <= '1';
      wait until rising_edge(clk_core); snp_we <= '0';
      for i in 1 to 30 loop wait until rising_edge(clk_core); end loop;
    end procedure;
    file fe : text open read_mode is "build/rt/pev.txt";
    variable xv : std_logic_vector(3 downto 0);
    variable av : std_logic_vector(11 downto 0);
    variable k : integer := 0;
  begin
    while not endfile(f) loop
      readline(f, l); hread(l, x); m(k) := x; k := k + 1;
    end loop;
    wait for 1 us;
    for i in 0 to 255 loop ld(3, i, m(16384 + i)); end loop;
    for i in 0 to 31 loop ld(3, 512 + i, m(16384 + 256 + i)); end loop;
    while not endfile(fe) loop
      readline(fe, l); hread(l, xv); hread(l, av); hread(l, x);
      ev(xv(0), to_integer(unsigned(av)), x);
    end loop;
    wait for 20 ms;
    cap <= true;
    wait for 40 ms;
    done <= true;
    wait;
  end process;

  -- vuelca un cuadro completo: una linea por pixel visible "r g b"
  p_dump : process(clk_pix)
    file o : text open write_mode is "build/rt/pframe.txt";
    variable l : line;
    variable started : boolean := false;
  begin
    if rising_edge(clk_pix) then
      if cap and vs = '0' and not started then started := true; end if;
      if cap and started and de = '1' then
        hwrite(l, r); hwrite(l, g); hwrite(l, b);
        writeline(o, l);
      end if;
    end if;
  end process;
end;
