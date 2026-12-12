library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_rp is generic (DISP : integer := 0; GAL : std_logic := '0'; CPU_US : integer := 1000; RST_US : integer := 1); end;

architecture sim of tb_rp is
  signal clk_pix  : std_logic := '0';
  signal clk_core : std_logic := '0';
  signal clk_mem  : std_logic := '0';
  signal resetn   : std_logic := '0';
  signal rom_sel, rom_hit : std_logic := '0';
  signal rom_a    : std_logic_vector(15 downto 0) := (others => '0');
  signal rom_data : std_logic_vector(7 downto 0);
  signal pw_t     : std_logic := '0';
  signal pw_ready, pw_busy : std_logic;
  signal ps_ck, ps_ckn, ps_rwds, ps_rst, ps_cs : std_logic_vector(1 downto 0);
  signal ps_dq    : std_logic_vector(15 downto 0);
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
  u_pm : entity work.arc_prog_mem
    port map (clk_mem => clk_mem, clk_mem_p => clk_mem, resetn => resetn,
              rom_sel => rom_sel, rom_view => '1', rom_a => rom_a, rom_hit => rom_hit, rom_data => rom_data,
              gfx_req => gq_req, gfx_a => gq_a, gfx_ack => gq_ack, gfx_d => gq_d,
              pw_t => pw_t, pw_a => (others => '0'), pw_d => (others => '0'), ready => pw_ready, wbusy => pw_busy,
              O_psram_ck => ps_ck, O_psram_ck_n => ps_ckn, IO_psram_rwds => ps_rwds, IO_psram_dq => ps_dq,
              O_psram_reset_n => ps_rst, O_psram_cs_n => ps_cs);

  -- CPU de mentira: pide una direccion nueva cada CPU_US ns (lectura de ROM con espera; carga de la PSRAM)
  p_cpu : process(clk_core)
    variable n : integer := 0;
    variable a : unsigned(15 downto 0) := x"0000";
    variable lfsr : unsigned(15 downto 0) := x"BEEF";
  begin
    if rising_edge(clk_core) then
      n := n + 1;
      if n * 40 >= CPU_US then
        n := 0;
        lfsr := lfsr(14 downto 0) & (lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10));
        if lfsr(3 downto 0) = "0000" then a := lfsr; else a := a + 1; end if;
        rom_a <= std_logic_vector(a);
        rom_sel <= '1';
      end if;
    end if;
  end process;
  clk_pix  <= not clk_pix  after 18.518 ns when not done;
  clk_mem  <= not clk_mem after 10.101 ns when not done;
  clk_core <= not clk_core when rising_edge(clk_mem) and not done;
  resetn   <= '0', '1' after RST_US * 1 us;

  u : entity work.arc_render
    port map (clk_core => clk_core, snp_we => snp_we, snp_xy => snp_xy, snp_a => snp_a, snp_d => snp_d,
              gfxbank => '0', ctbank => '0', palbank => '0', spr_en => '1', gal_mode => GAL, disp => std_logic_vector(to_unsigned(DISP, 2)),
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
