--
-- Banco de pruebas del core unificado: ARC + modelo de SD (imagen FAT32 con
-- los .ARC) + modelo de PSRAM. Pulsa el joystick como lo haria el usuario:
-- espera a que salga el menu, baja DOWNS veces y pulsa fuego. Despues vuelca
-- el estado de video (espia O_SNP_*) cada DUMP_MS ms en sim/arc/fNNN.txt.
--
-- Formato de cada volcado (lo dibuja tools/dumpimg.py):
--   M <maquina>    V <1024 B VRAM>   C <1024 B color RAM>
--   A <16 B 0x8FF0>   X <16 B posiciones>   B <gfx><ct><pal>
--
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use std.textio.all;
  use work.psram_model_pkg.all;

entity tb_arc is
  generic (
    DOWNS    : integer := 0;
    PRESS_AT : integer := 300;      -- ms: primera pulsacion
    DUMP_MS  : integer := 250;
    DUMP_N   : integer := 40;
    SD_IMG   : string  := "build/sd.img";
    PC_TRACE : boolean := false;
    DUMP_DIR : string  := "build/arc";
    BOOT_MACHINE : integer := 0
  );
end;

architecture sim of tb_arc is
  signal clk27   : std_logic := '1';
  signal reset   : std_logic := '1';
  signal clk     : std_logic;
  signal au      : std_logic;
  signal sw      : std_logic_vector(3 downto 0) := (others => '0');
  signal btn     : std_logic_vector(3 downto 0) := (others => '0');
  signal snp_we, snp_xy, flip : std_logic;
  signal snp_a : std_logic_vector(11 downto 0);
  signal snp_d : std_logic_vector(7 downto 0);
  signal palbank, ctbank, gfxbank : std_logic;
  signal ps_ck, ps_ckn, ps_rwds, ps_rst, ps_cs : std_logic_vector(1 downto 0);
  signal ps_dq : std_logic_vector(15 downto 0);
  signal machine : std_logic_vector(1 downto 0);
  signal sd_sck, sd_cmd, sd_cs, sd_miso : std_logic;
  signal cpu_a : std_logic_vector(15 downto 0);
  signal cpu_m1, cpu_mreq : std_logic;
  signal ld_we : std_logic;
  signal ld_tgt : std_logic_vector(1 downto 0);
  signal ld_a : std_logic_vector(15 downto 0);
  signal ld_d : std_logic_vector(7 downto 0);
  type mem_t is array (natural range <>) of std_logic_vector(7 downto 0);
begin
  clk27 <= not clk27 after 18.5 ns;

  p_reset : process
  begin
    reset <= '1'; wait for 60 us; reset <= '0'; wait;
  end process;

  u_core : entity work.ARC
    generic map (BOOT_MACHINE => BOOT_MACHINE)
    port map (
      O_AUDIO => au, I_SW => sw, I_BUTTON => btn,
      I_RESET => reset, I_TO_MENU => '0', I_CLK_REF => clk27, O_CLK_25 => clk,
      O_SNP_WE => snp_we, O_SNP_XY => snp_xy, O_SNP_A => snp_a,
      O_SNP_D => snp_d, O_FLIP => flip,
      O_PALBANK => palbank, O_CTBANK => ctbank, O_GFXBANK => gfxbank,
      O_LD_WE => ld_we, O_LD_TGT => ld_tgt, O_LD_A => ld_a, O_LD_D => ld_d,
      I_GFX_REQ => '0', I_GFX_A => (others => '0'), O_GFX_ACK => open, O_GFX_D => open,
      O_MACHINE => machine,
      O_DBG_ADDR => cpu_a, O_DBG_M1_L => cpu_m1, O_DBG_MREQ_L => cpu_mreq,
      O_SD_SCK => sd_sck, O_SD_CMD => sd_cmd, O_SD_CS => sd_cs, I_SD_DAT0 => sd_miso,
      O_psram_ck => ps_ck, O_psram_ck_n => ps_ckn,
      IO_psram_rwds => ps_rwds, IO_psram_dq => ps_dq,
      O_psram_reset_n => ps_rst, O_psram_cs_n => ps_cs
      );

  u_sd : entity work.sd_model
    generic map (IMG_FILE => SD_IMG)
    port map (cs_n => sd_cs, sclk => sd_sck, mosi => sd_cmd, miso => sd_miso);

  -- pulsaciones: DOWNS veces abajo y fuego
  p_pad : process
  begin
    wait for PRESS_AT * 1 ms;
    for i in 1 to DOWNS loop
      btn(1) <= '1'; wait for 80 ms; btn(1) <= '0'; wait for 200 ms;
    end loop;
    sw(0) <= '1'; wait for 100 ms; sw(0) <= '0';
    wait;
  end process;

  p_mach : process
    variable last : std_logic_vector(1 downto 0) := "11";
  begin
    wait until rising_edge(clk);
    if machine /= last then
      last := machine;
      if machine /= "00" then
        wait for 2 ms;
        psram_dump <= '1';
      end if;
      report "maquina = " & integer'image(to_integer(unsigned(machine))) & " (t = " & time'image(now) & ")";
    end if;
  end process;

  -- histograma de PC (bloques de 16 B), cada 10 ms
  p_pc : process
    type hist_t is array (0 to 4095) of natural;
    variable h    : hist_t := (others => 0);
    variable last : std_logic_vector(15 downto 0) := (others => '1');
    variable best, bi : natural;
    variable t0   : time := 0 ns;
    variable l    : line;
  begin
    wait until rising_edge(clk);
    if PC_TRACE then
      if cpu_m1 = '0' and cpu_mreq = '0' and cpu_a /= last then
        last := cpu_a;
        h(to_integer(unsigned(cpu_a(15 downto 4)))) := h(to_integer(unsigned(cpu_a(15 downto 4)))) + 1;
      end if;
      if now - t0 >= 10 ms then
        t0 := now;
        write(l, string'("PC @") & time'image(now) & ": ");
        for k in 1 to 6 loop
          best := 0; bi := 0;
          for i in h'range loop
            if h(i) > best then best := h(i); bi := i; end if;
          end loop;
          exit when best = 0;
          write(l, to_hstring(std_logic_vector(to_unsigned(bi * 16, 16))) & "x" & integer'image(best) & " ");
          h(bi) := 0;
        end loop;
        writeline(output, l);
        h := (others => 0);
      end if;
    end if;
  end process;

  p_load : process
    variable n : integer := 0;
  begin
    wait until rising_edge(clk);
    if ld_we = '1' then n := n + 1; end if;
    if n > 0 and (n mod 4096) = 0 and ld_we = '1' then
      report "carga graficos/PROMs: " & integer'image(n) & " bytes";
    end if;
  end process;

  -- espia -> memoria reconstruida; volcados periodicos
  p_run : process
    variable vram, cram : mem_t(0 to 1023) := (others => x"00");
    variable attr, xy   : mem_t(0 to 15) := (others => x"00");
    variable a, nd      : integer := 0;
    file f              : text;
    variable l          : line;
    variable fname      : line;
    variable t0         : time := 0 ns;

    procedure put_mem (tag : string; m : mem_t) is
    begin
      write(l, tag);
      for i in m'range loop write(l, to_hstring(m(i))); end loop;
      writeline(f, l);
    end procedure;
  begin
    wait until rising_edge(clk);
    if snp_we = '1' then
      a := to_integer(unsigned(snp_a));
      if snp_xy = '1' then xy(a mod 16) := snp_d;
      elsif a < 16#400# then vram(a) := snp_d;
      elsif a < 16#800# then cram(a - 16#400#) := snp_d;
      elsif a >= 16#FF0# then attr(a - 16#FF0#) := snp_d;
      end if;
    end if;
    if now - t0 >= DUMP_MS * 1 ms and nd < DUMP_N then
      t0 := now;
      nd := nd + 1;
      deallocate(fname);
      write(fname, DUMP_DIR & "/f" & integer'image(1000 + nd)(2 to 4) & ".txt");
      file_open(f, fname.all, write_mode);
      write(l, string'("M ") & integer'image(to_integer(unsigned(machine))));
      writeline(f, l);
      put_mem("V ", vram);
      put_mem("C ", cram);
      put_mem("A ", attr);
      put_mem("X ", xy);
      write(l, string'("B ") & std_logic'image(gfxbank)(2) & std_logic'image(ctbank)(2) & std_logic'image(palbank)(2));
      writeline(f, l);
      file_close(f);
      report "volcado " & integer'image(nd) & " t=" & time'image(now) & " maquina " & integer'image(to_integer(unsigned(machine)));
    end if;
  end process;
end sim;
