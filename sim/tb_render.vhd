library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use ieee.std_logic_textio.all;

entity tb_render is
  generic (GAL : std_logic := '0'; LAT : integer := 8; JIT : integer := 1;
           GFXB : std_logic := '0'; CTB : std_logic := '0'; PALB : std_logic := '0');
end;

architecture sim of tb_render is
  signal clk_pix  : std_logic := '0';
  signal clk_core : std_logic := '0';
  signal snp_we, snp_xy : std_logic := '0';
  signal snp_a : std_logic_vector(11 downto 0) := (others => '0');
  signal snp_d : std_logic_vector(7 downto 0) := (others => '0');
  signal ld_we : std_logic := '0';
  signal ld_tgt : std_logic_vector(1 downto 0) := "00";
  signal ld_a : std_logic_vector(15 downto 0) := (others => '0');
  signal ld_d : std_logic_vector(7 downto 0) := (others => '0');
  signal gfx, ct, pal : std_logic := '0';
  signal r1, g1, b1, r2, g2, b2 : std_logic_vector(7 downto 0);
  signal hs1, vs1, de1, hs2, vs2, de2 : std_logic;
  signal h1, v1, h2, v2 : unsigned(9 downto 0);
  signal done : boolean := false;
  signal lfsr : unsigned(31 downto 0) := x"ACE1BEEF";
  signal gq_req, gq_ack : std_logic;
  signal gq_a : std_logic_vector(21 downto 0);
  signal gq_d : std_logic_vector(15 downto 0);
begin
  gfx <= GFXB after 5 ms; ct <= CTB after 6 ms; pal <= PALB after 7 ms;
  u_gm : entity work.gfx_model generic map (LAT => LAT, JIT => JIT, FILE_N => "build/rt/gfx_rand.txt") port map (clk_pix, gq_req, gq_a, gq_ack, gq_d);
  clk_pix  <= not clk_pix  after 18.518 ns when not done;
  clk_core <= not clk_core after 21.164 ns when not done;

  u_old : entity work.arc_render_old
    port map (clk_core => clk_core, snp_we => snp_we, snp_xy => snp_xy, snp_a => snp_a, snp_d => snp_d,
              gfxbank => gfx, ctbank => ct, palbank => pal, spr_en => '1',
              ld_we => ld_we, ld_tgt => ld_tgt, ld_a => ld_a, ld_d => ld_d,
              clk_pix => clk_pix, out_r => r1, out_g => g1, out_b => b1,
              out_hs => hs1, out_h => h1, out_v => v1, out_vs => vs1, out_de => de1);
  u_new : entity work.arc_render generic map (SXC => 273)
    port map (clk_core => clk_core, snp_we => snp_we, snp_xy => snp_xy, snp_a => snp_a, snp_d => snp_d,
              gfxbank => gfx, ctbank => ct, palbank => pal, spr_en => '1', gal_mode => '0', disp => "00",
              ld_we => ld_we, ld_tgt => ld_tgt, ld_a => ld_a, ld_d => ld_d,
              gfx_req => gq_req, gfx_a => gq_a, gfx_ack => gq_ack, gfx_d => gq_d,
              clk_pix => clk_pix, out_r => r2, out_g => g2, out_b => b2,
              out_hs => hs2, out_h => h2, out_v => v2, out_vs => vs2, out_de => de2);

  -- estimulos en el dominio de clk_core
  p_stim : process
    variable s : unsigned(31 downto 0) := x"1234ABCD";
    file fr : text open read_mode is "build/rt/rom_rand.txt";
    variable l : line;
    variable x : std_logic_vector(7 downto 0);
    type ba is array (natural range <>) of std_logic_vector(7 downto 0);
    variable m : ba(0 to 16384 + 256 + 32 - 1);
    variable k : integer := 0;
    procedure rnd is begin
      s := s xor shift_left(s, 13); s := s xor shift_right(s, 17); s := s xor shift_left(s, 5);
    end procedure;
    procedure ld(t : integer; a : integer; d : integer) is begin
      wait until rising_edge(clk_core);
      ld_tgt <= std_logic_vector(to_unsigned(t, 2)); ld_a <= std_logic_vector(to_unsigned(a, 16));
      ld_d <= std_logic_vector(to_unsigned(d, 8)); ld_we <= '1';
      wait until rising_edge(clk_core); ld_we <= '0';
    end procedure;
    procedure ev(xy : std_logic; a : integer; d : integer) is begin
      wait until rising_edge(clk_core);
      snp_xy <= xy; snp_a <= std_logic_vector(to_unsigned(a, 12)); snp_d <= std_logic_vector(to_unsigned(d, 8));
      snp_we <= '1';
      wait until rising_edge(clk_core); snp_we <= '0';
      for i in 1 to 30 loop wait until rising_edge(clk_core); end loop;
    end procedure;
  begin
    wait for 1 us;
    -- ROMs aleatorias de build/rt/rom_rand.txt (tiles, sprites, lookup, paleta)
    while not endfile(fr) loop readline(fr, l); hread(l, x); m(k) := x; k := k + 1; end loop;
    for i in 0 to 8191 loop ld(1, i, to_integer(unsigned(m(i)))); end loop;
    for i in 0 to 8191 loop ld(2, i, to_integer(unsigned(m(8192 + i)))); end loop;
    for i in 0 to 255 loop ld(3, i, to_integer(unsigned(m(16384 + i)))); end loop;
    for i in 0 to 31 loop ld(3, 512 + i, to_integer(unsigned(m(16384 + 256 + i)))); end loop;
    for i in 0 to 1023 loop rnd; ev('0', i, to_integer(s(7 downto 0))); end loop;           -- vram
    for i in 0 to 1023 loop rnd; ev('0', 1024 + i, to_integer(s(11 downto 4))); end loop;   -- cram
    for i in 0 to 15 loop rnd; ev('1', i, 20 + to_integer(s(7 downto 0)) mod 200); end loop;       -- posiciones
    for i in 0 to 15 loop rnd; ev('0', 16#FF0# + i, to_integer(s(7 downto 0))); end loop;   -- atributos
    wait for 36 ms;
    done <= true;
    wait;
  end process;

  -- comparacion: el nuevo = el viejo retrasado 1 ciclo de clk_pix
  p_cmp : process(clk_pix)
    variable pr, pg, pb : std_logic_vector(7 downto 0) := (others => '0');
    variable ph, pv, pd : std_logic := '0';
    variable n, bad, nz : integer := 0;
  begin
    if rising_edge(clk_pix) then
      if now > 20 ms then
        n := n + 1;
        if r2 /= pr or g2 /= pg or b2 /= pb or hs2 /= ph or vs2 /= pv or de2 /= pd then bad := bad + 1; end if;
        if r1 /= x"00" or g1 /= x"00" or b1 /= x"00" then nz := nz + 1; end if;
      end if;
      pr := r1; pg := g1; pb := b1; ph := hs1; pv := vs1; pd := de1;
      if done and n > 0 then
        report "comparados " & integer'image(n) & " pixeles, distintos " & integer'image(bad) &
               ", no negros (viejo) " & integer'image(nz) severity note;
        n := 0;
      end if;
    end if;
  end process;
end;
