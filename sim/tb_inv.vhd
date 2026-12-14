--
-- Banco de pruebas de Space Invaders: ARC (BOOT_MACHINE = 6) + modelo de PSRAM + arc_inv_ram.
-- Vuelca la RAM de video (7 KB, 0x2400-0x3FFF) cada DUMP_MS ms en DUMP_DIR/fNNN.txt (una linea "V <hex>").
-- Pulsaciones: moneda a COIN_AT ms, start 1 a START_AT ms, luego derecha/fuego alternando.
--
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.textio.all;
  use work.psram_model_pkg.all;

entity tb_inv is
  generic (
    DUMP_MS  : integer := 100;
    DUMP_T0  : integer := 0;      -- ms del primer volcado
    DUMP_N   : integer := 10;
    COIN_AT  : integer := 100000;
    START_AT : integer := 100000;
    DUMP_DIR : string  := "build/inv_run"
  );
end;

architecture sim of tb_inv is
  signal clk27   : std_logic := '1';
  signal reset   : std_logic := '1';
  signal clk     : std_logic;
  signal au      : std_logic;
  signal sw      : std_logic_vector(3 downto 0) := (others => '0');
  signal btn     : std_logic_vector(3 downto 0) := (others => '0');
  signal ps_ck, ps_ckn, ps_rwds, ps_rst, ps_cs : std_logic_vector(1 downto 0);
  signal ps_dq : std_logic_vector(15 downto 0);
  signal machine : std_logic_vector(1 downto 0);
  signal iv_we : std_logic;
  signal iv_a  : std_logic_vector(12 downto 0);
  signal iv_d, iv_q, iv_rq : std_logic_vector(7 downto 0);
  signal iv_ra : std_logic_vector(12 downto 0) := (others => '0');
  signal cpu_a : std_logic_vector(15 downto 0);
  signal cpu_m1, cpu_mreq : std_logic;
  signal audio8 : std_logic_vector(7 downto 0);
begin
  clk27 <= not clk27 after 18.5 ns;

  p_reset : process
  begin
    reset <= '1'; wait for 60 us; reset <= '0'; wait;
  end process;

  u_core : entity work.ARC
    generic map (BOOT_MACHINE => 6)
    port map (
      O_AUDIO => au, O_AUDIO8 => audio8, I_SW => sw, I_BUTTON => btn,
      I_RESET => reset, I_TO_MENU => '0', I_CLK_REF => clk27, O_CLK_25 => clk,
      I_GFX_REQ => '0', I_GFX_A => (others => '0'),
      O_IV_WE => iv_we, O_IV_A => iv_a, O_IV_D => iv_d, I_IV_Q => iv_q,
      O_MACHINE => machine,
      O_DBG_ADDR => cpu_a, O_DBG_M1_L => cpu_m1, O_DBG_MREQ_L => cpu_mreq,
      I_SD_DAT0 => '1',
      O_psram_ck => ps_ck, O_psram_ck_n => ps_ckn,
      IO_psram_rwds => ps_rwds, IO_psram_dq => ps_dq,
      O_psram_reset_n => ps_rst, O_psram_cs_n => ps_cs
      );

  u_ram : entity work.arc_inv_ram
    port map (clk_a => clk, we_a => iv_we, a_a => iv_a, d_a => iv_d, q_a => iv_q,
              clk_b => clk, a_b => iv_ra, q_b => iv_rq);

  p_pad : process
  begin
    wait for COIN_AT * 1 ms;
    sw(3) <= '1'; wait for 100 ms; sw(3) <= '0';
    wait for 200 ms;
    sw(1) <= '1'; wait for 100 ms; sw(1) <= '0';
    wait;
  end process;

  p_psram : process
  begin
    wait until machine /= "00";
    wait for 2 ms;
    psram_dump <= '1';
    wait;
  end process;

  -- RAM reconstruida con las escrituras; volcados periodicos
  p_run : process
    type mem_t is array (0 to 8191) of std_logic_vector(7 downto 0);
    variable ram : mem_t := (others => x"00");
    variable nd  : integer := 0;
    variable t0  : time := 0 ns;
    file f       : text;
    variable l   : line;
    variable fname : line;
    variable a   : integer;
    variable seen : boolean := false;
  begin
    wait until rising_edge(clk);
    if iv_we = '1' then
      ram(to_integer(unsigned(iv_a))) := iv_d;
    end if;
    if not seen and now >= DUMP_T0 * 1 ms then seen := true; t0 := now - DUMP_MS * 1 ms; end if;
    if seen and now - t0 >= DUMP_MS * 1 ms and nd < DUMP_N then
      t0 := now;
      nd := nd + 1;
      deallocate(fname);
      write(fname, DUMP_DIR & "/f" & integer'image(1000 + nd)(2 to 4) & ".txt");
      file_open(f, fname.all, write_mode);
      write(l, string'("V "));
      for i in 16#400# to 16#1FFF# loop write(l, to_hstring(ram(i))); end loop;
      writeline(f, l);
      write(l, string'("W "));
      for i in 0 to 16#3FF# loop write(l, to_hstring(ram(i))); end loop;
      writeline(f, l);
      file_close(f);
      report "volcado " & integer'image(nd) & " t=" & time'image(now);
    end if;
  end process;
end sim;
