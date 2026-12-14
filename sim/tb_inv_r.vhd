library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

-- Renderizador con Space Invaders: la RAM se carga con un volcado de MAME (build/inv/stim.txt, un byte por linea, 8192)
-- y se vuelca un cuadro completo (build/inv/frame.txt)
entity tb_inv_r is generic (DISP : integer := 0; LAT : integer := 8; JIT : integer := 1); end;

architecture sim of tb_inv_r is
  signal clk_pix  : std_logic := '0';
  signal clk_core : std_logic := '0';
  signal r, g, b : std_logic_vector(7 downto 0);
  signal hs, vs, de : std_logic;
  signal hh, vv : unsigned(9 downto 0);
  signal done : boolean := false;
  signal cap : boolean := false;
  signal gq_req, gq_ack : std_logic;
  signal gq_a : std_logic_vector(21 downto 0);
  signal gq_d : std_logic_vector(15 downto 0);
  signal iv_we : std_logic := '0';
  signal iv_a  : std_logic_vector(12 downto 0) := (others => '0');
  signal iv_d, iv_q, iv_rq : std_logic_vector(7 downto 0) := (others => '0');
  signal iv_ra : std_logic_vector(12 downto 0);
begin
  u_gm : entity work.gfx_model generic map (LAT => LAT, JIT => JIT, FILE_N => "build/jr/gfx.txt") port map (clk_pix, gq_req, gq_a, gq_ack, gq_d);
  clk_pix  <= not clk_pix  after 18.518 ns when not done;
  clk_core <= not clk_core after 21.164 ns when not done;

  u_ram : entity work.arc_inv_ram
    port map (clk_a => clk_core, we_a => iv_we, a_a => iv_a, d_a => iv_d, q_a => iv_q,
              clk_b => clk_pix, a_b => iv_ra, q_b => iv_rq);

  u : entity work.arc_render
    port map (clk_core => clk_core, snp_we => '0', snp_xy => '0', snp_a => (others => '0'), snp_d => (others => '0'),
              gfxbank => '0', mc_mode => '1', mc_gbk => "000", ctbank => '0', palbank => '0', spr_en => '1', gal_mode => '0',
              inv_mode => '1', iv_ra => iv_ra, iv_rq => iv_rq, disp => std_logic_vector(to_unsigned(DISP, 2)),
              ld_we => '0', ld_tgt => "00", ld_a => (others => '0'), ld_d => (others => '0'),
              gfx_req => gq_req, gfx_a => gq_a, gfx_ack => gq_ack, gfx_d => gq_d,
              clk_pix => clk_pix, out_r => r, out_g => g, out_b => b,
              out_hs => hs, out_h => hh, out_v => vv, out_vs => vs, out_de => de);

  p_stim : process
    file f : text open read_mode is "build/inv/stim.txt";
    variable l : line;
    variable x : std_logic_vector(7 downto 0);
    variable k : integer := 0;
  begin
    wait for 1 us;
    while not endfile(f) loop
      readline(f, l); hread(l, x);
      wait until rising_edge(clk_core);
      iv_a <= std_logic_vector(to_unsigned(k, 13)); iv_d <= x; iv_we <= '1';
      wait until rising_edge(clk_core); iv_we <= '0';
      k := k + 1;
    end loop;
    wait for 40 ms;
    cap <= true;
    wait for 40 ms;
    done <= true;
    wait;
  end process;

  p_dump : process(clk_pix)
    file o : text open write_mode is "build/inv/frame.txt";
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
