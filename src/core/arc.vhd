--
-- A simulation model of Pacman hardware
-- Copyright (c) MikeJ - January 2006
--
-- All rights reserved
--
-- Redistribution and use in source and synthezised forms, with or without
-- modification, are permitted provided that the following conditions are met:
--
-- Redistributions of source code must retain the above copyright notice,
-- this list of conditions and the following disclaimer.
--
-- Redistributions in synthesized form must reproduce the above copyright
-- notice, this list of conditions and the following disclaimer in the
-- documentation and/or other materials provided with the distribution.
--
-- Neither the name of the author nor the names of other contributors may
-- be used to endorse or promote products derived from this software without
-- specific prior written permission.
--
-- THIS CODE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
-- AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO,
-- THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
-- PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE
-- LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
-- CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
-- SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
-- INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
-- CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
-- ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
-- POSSIBILITY OF SUCH DAMAGE.
--
-- You are responsible for any legal issues arising from your use of this code.
--
-- The latest version of this file can be found at: www.fpgaarcade.com
--
-- Email pacman@fpgaarcade.com
--
-- Revision list
--
-- Core unificado de la placa: una sola CPU Z80 (T80) y tres "maquinas"
-- que se eligen en marcha (I_MACHINE interno, ver arc_menu_io):
--   0 menu     ROM de 8 KB en BSRAM (arc_menu_rom) en 0x0000; RAM, video y E/S
--              como Pengo (0x8000...); perifericos del menu en 0xC000.
--   1 pacman   Pac-Man y Ms. Pac-Man: ROM en la PSRAM con A14 = 0, RAM
--              0x4000, E/S 0x5000, interrupcion por vector (IM 2).
--   2 pengo    Pengo (Sega, 1982): ROM de 32 KB en la PSRAM (dos vistas,
--              opcodes y datos), RAM 0x8000, E/S 0x9000, IM 1, latch 0x9040
--              con los bancos de paleta, tabla de color y graficos.
-- El programa de los juegos va en la PSRAM y los graficos y PROMs en RAMs
-- de BSRAM: los llena el menu desde la SD (paquetes .ARC).
--
-- version 005 ARTIX7 release - targetting Zedboard  modified by J.Hofmann EBV Elektronk
-- version 004 spartan3e release
-- version 003 Jan 2006 release, general tidy up
-- version 002 optional vga scan doubler
-- version 001 initial release
--
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.std_logic_unsigned.all;
  use ieee.numeric_std.all;

use work.pkg_arc.all;
entity ARC is
  generic (
    -- maquina al arrancar (0 = menu). Solo para simulacion: en la placa, 0.
    BOOT_MACHINE          : integer range 0 to 7 := 0
  );
  port (
   -- O_STRATAFLASH_ADDR    : out   std_logic_vector(23 downto 0);
   -- B_STRATAFLASH_DATA    : inout std_logic_vector(7 downto 0);
   -- O_STRATAFLASH_CE_L    : out   std_logic;
   -- O_STRATAFLASH_OE_L    : out   std_logic;
   -- O_STRATAFLASH_WE_L    : out   std_logic;
   -- O_STRATAFLASH_BYTE    : out   std_logic;
    -- disable other onboard devices
   -- O_LCD_RW              : out   std_logic;
   -- O_LCD_E               : out   std_logic;
   -- O_SPI_ROM_CS          : out   std_logic;
   -- O_SPI_ADC_CONV        : out   std_logic;
   -- O_SPI_DAC_CS          : out   std_logic;
   -- O_PLATFORMFLASH_OE    : out   std_logic;
    --
    O_AUDIO               : out   std_logic;
    O_AUDIO8              : out   std_logic_vector(7 downto 0);  -- muestra sin signo (para HDMI)
    --
    I_SW                  : in    std_logic_vector(3 downto 0); -- activos en alto
    I_BUTTON              : in    std_logic_vector(3 downto 0);
    I_RESET               : in    std_logic;
    I_TO_MENU             : in    std_logic;  -- nivel: volver al menu (flanco de subida)
    I_CLK_REF             : in    std_logic;
    O_CLK_25              : out   std_logic;  -- reloj del core (23,625 MHz)

    -- Espia de escrituras de la CPU para el renderizador de placa.
    --   O_SNP_WE : pulso de 1 ciclo de clk por cada escritura (dominio core)
    --   O_SNP_XY : '0' = RAM (O_SNP_A = ab(11:0): 000-3FF VRAM, 400-7FF
    --                    color RAM, C00-FFF RAM de trabajo)
    --              '1' = registro de posicion de sprite (O_SNP_A(3:0))
    O_SNP_WE              : out   std_logic;
    O_SNP_XY              : out   std_logic;
    O_SNP_A               : out   std_logic_vector(11 downto 0);
    O_SNP_D               : out   std_logic_vector(7 downto 0);
    O_FLIP                : out   std_logic;

    -- Bancos para el renderizador (solo Pengo; a 0 en Pac-Man y en el menu)
    O_PALBANK             : out   std_logic;
    O_CTBANK              : out   std_logic;
    O_GFXBANK             : out   std_logic;
    O_MC                  : out   std_logic;
    O_GBK                 : out   std_logic_vector(2 downto 0);
    O_CFG_DISP            : out   std_logic_vector(1 downto 0);   -- modo de imagen (menu)

    -- Bus de carga de las RAMs de graficos y PROMs (dominio core)
    O_LD_WE               : out   std_logic;
    O_LD_TGT              : out   std_logic_vector(1 downto 0);
    O_LD_A                : out   std_logic_vector(15 downto 0);
    O_LD_D                : out   std_logic_vector(7 downto 0);
    -- lectura de graficos de la PSRAM para el renderizador (dominio de clk_pix, toggles)
    I_GFX_REQ             : in    std_logic;
    I_GFX_A               : in    std_logic_vector(21 downto 0);
    O_GFX_ACK             : out   std_logic;
    O_GFX_D               : out   std_logic_vector(15 downto 0);

    -- RAM de Space Invaders (la instancia esta en el top: puerto de la CPU)
    O_IV_WE               : out   std_logic;
    O_IV_A                : out   std_logic_vector(12 downto 0);
    O_IV_D                : out   std_logic_vector(7 downto 0);
    I_IV_Q                : in    std_logic_vector(7 downto 0) := (others => '0');

    -- Estado
    O_MACHINE             : out   std_logic_vector(1 downto 0);
    -- Depuracion (solo simulacion; en la placa quedan sin conectar)
    O_DBG_ADDR            : out   std_logic_vector(15 downto 0);
    O_DBG_M1_L            : out   std_logic;
    O_DBG_MREQ_L          : out   std_logic;

    -- SD (modo SPI)
    O_SD_SCK              : out   std_logic;
    O_SD_CMD              : out   std_logic;
    O_SD_CS               : out   std_logic;
    I_SD_DAT0             : in    std_logic;

    -- PSRAM integrada
    O_psram_ck            : out   std_logic_vector(1 downto 0);
    O_psram_ck_n          : out   std_logic_vector(1 downto 0);
    IO_psram_rwds         : inout std_logic_vector(1 downto 0);
    IO_psram_dq           : inout std_logic_vector(15 downto 0);
    O_psram_reset_n       : out   std_logic_vector(1 downto 0);
    O_psram_cs_n          : out   std_logic_vector(1 downto 0)
    );
end;

architecture RTL of ARC is

    signal I_RESET_L        : std_logic;
    signal reset            : std_logic;
    signal clk_ref          : std_logic;
    signal clk              : std_logic;
    signal ena_12           : std_logic;
    signal ena_6            : std_logic;

    -- timing
    signal hcnt             : std_logic_vector(8 downto 0) := "010000000"; -- 80
    signal vcnt             : std_logic_vector(8 downto 0) := "011111000"; -- 0F8

    signal do_hsync         : boolean;
    signal hsync            : std_logic;
    signal vsync            : std_logic;
    signal hblank           : std_logic;
    signal vblank           : std_logic := '1';
    signal h1_inv           : std_logic;
    signal comp_sync_l      : std_logic;

    -- cpu
    signal cpu_ena          : std_logic;
    signal cpu_m1_l         : std_logic;
    signal cpu_mreq_l       : std_logic;
    signal cpu_iorq_l       : std_logic;
    signal cpu_rd_l         : std_logic;
    signal cpu_wr_l         : std_logic;
    signal cpu_rfsh_l       : std_logic;
    signal cpu_halt_l       : std_logic;
    signal cpu_wait_l       : std_logic;
    signal cpu_int_l        : std_logic;
    signal cpu_nmi_l        : std_logic;
    signal cpu_busrq_l      : std_logic;
    signal cpu_busak_l      : std_logic;
    signal cpu_addr         : std_logic_vector(15 downto 0);
    -- direccion propia de la ROM del menu: evita que la sintesis meta funciones de decodificacion
    -- (launch, ld_we, go...) en el ancho libre de sus bloques de BSRAM
    signal menu_rom_a       : std_logic_vector(12 downto 0);
    attribute syn_keep : boolean;
    attribute syn_keep of menu_rom_a : signal is true;
    signal cpu_data_out     : std_logic_vector(7 downto 0);
    signal cpu_data_in      : std_logic_vector(7 downto 0);

    signal sync_bus_cs_l    : std_logic;

    -- maquina en marcha
    constant BOOT_M3        : std_logic_vector(2 downto 0) := std_logic_vector(to_unsigned(BOOT_MACHINE, 3));
    signal machine          : std_logic_vector(1 downto 0) := BOOT_M3(1 downto 0);
    signal is_menu          : std_logic;
    signal is_pac           : std_logic;
    signal is_pengo         : std_logic;
    signal is_gal           : std_logic;
    signal is_jr            : std_logic;   -- Jr. Pac-Man: maquina 1 con el bit de variante
    signal iv_a_req         : std_logic;
    signal iv_a_adr         : std_logic_vector(15 downto 0);
    signal iv_audio         : std_logic_vector(7 downto 0);
    signal iv_rst           : std_logic;
    signal gfx_req_i        : std_logic;
    signal gfx_a_i          : std_logic_vector(21 downto 0);
    signal gfx_ack_w        : std_logic;
    signal gfx_d_w          : std_logic_vector(15 downto 0);
    signal is_inv           : std_logic;   -- Space Invaders: maquina 2 con el bit de variante
    signal cpu_inte         : std_logic;
    signal cpu_int_pac      : std_logic;
    signal inv_int_l        : std_logic := '1';
    signal inv_vec          : std_logic_vector(7 downto 0) := x"CF";
    signal inv_acc1, inv_acc2 : unsigned(15 downto 0) := (others => '0');
    signal inv_cpu_en       : std_logic := '0';
    signal inv_h            : unsigned(8 downto 0) := (others => '0');
    signal inv_v            : unsigned(8 downto 0) := (others => '0');
    signal sh_data          : std_logic_vector(15 downto 0) := (others => '0');
    signal sh_cnt           : std_logic_vector(2 downto 0) := (others => '0');
    signal sh_res           : std_logic_vector(7 downto 0);
    signal iv_snd1, iv_snd2 : std_logic_vector(7 downto 0) := (others => '0');
    signal io_wr_q          : std_logic := '0';
    signal io_d_q           : std_logic_vector(7 downto 0) := (others => '0');
    signal io_a_q           : std_logic_vector(2 downto 0) := (others => '0');
    signal iv_in2           : std_logic_vector(7 downto 0);
    signal jr_l2            : std_logic_vector(7 downto 0) := (others => '0');   -- latch 1H (0x5070-0x5077)
    signal ctl2_wr, scr_wr  : std_logic;
    signal nmi_en           : std_logic := '0';
    signal nmi_cnt          : unsigned(3 downto 0) := (others => '0');
    signal soft_cnt         : unsigned(7 downto 0) := (others => '0');
    signal soft_rst         : std_logic;
    signal to_menu_q        : std_logic := '0';
    signal launch           : std_logic;
    signal launch_m         : std_logic_vector(2 downto 0);
    signal gal_mc           : std_logic := BOOT_M3(2);
    signal gal_gbk          : std_logic_vector(2 downto 0) := "000";
    signal cpu_addr_t       : std_logic_vector(15 downto 0);

    -- memoria de programa en PSRAM
    signal clk_mem          : std_logic;
    signal clk_mem_p        : std_logic;
    signal pll_lock         : std_logic;
    signal mem_resetn       : std_logic;
    signal rom_sel          : std_logic;
    signal rom_view         : std_logic;
    signal rom_a            : std_logic_vector(15 downto 0);
    signal rom_hit          : std_logic;
    signal rom_data         : std_logic_vector(7 downto 0);
    signal rom_hit_r        : std_logic := '0';
    signal rom_data_r       : std_logic_vector(7 downto 0) := (others => '0');
    signal rom_wait_l       : std_logic;
    signal latch_l          : std_logic;
    signal ctl_wr           : std_logic;
    signal pw_t             : std_logic;
    signal pw_a             : std_logic_vector(21 downto 0);
    signal pw_d             : std_logic_vector(15 downto 0);
    signal pw_ready         : std_logic;
    signal pw_busy          : std_logic;

    -- menu: ROM en BSRAM y perifericos
    signal menu_rom_q       : std_logic_vector(7 downto 0);
    signal mio_cs           : std_logic;
    signal mio_dout         : std_logic_vector(7 downto 0);
    signal ld_we            : std_logic;
    signal ld_tgt           : std_logic_vector(1 downto 0);
    signal ld_a             : std_logic_vector(15 downto 0);
    signal ld_d             : std_logic_vector(7 downto 0);
    signal cpu_vec_reg      : std_logic_vector(7 downto 0) := x"00";

    signal control_reg      : std_logic_vector(7 downto 0);
    --
    signal vram_addr_ab     : std_logic_vector(11 downto 0);
    signal ab               : std_logic_vector(11 downto 0);

    signal sync_bus_db      : std_logic_vector(7 downto 0);
    signal sync_bus_r_w_l   : std_logic;
    signal sync_bus_wreq_l  : std_logic;
    signal sync_bus_stb     : std_logic;

    signal sync_bus_reg     : std_logic_vector(7 downto 0);

    signal vram_l           : std_logic;
    signal rams_data_out    : std_logic_vector(7 downto 0);
    -- more decode
    signal wr0_l            : std_logic;
    signal wr1_l            : std_logic;
    signal wr2_l            : std_logic;
    signal iodec_dsw1_l     : std_logic;
    signal iodec_dec        : std_logic_vector(7 downto 0);
    signal iodec_wdr_l      : std_logic;
    signal iodec_in0_l      : std_logic;
    signal iodec_in1_l      : std_logic;
    signal iodec_dipsw_l    : std_logic;

    -- watchdog
    signal watchdog_cnt     : std_logic_vector(3 downto 0);
    signal watchdog_reset_l : std_logic;
    signal freeze           : std_logic;

    -- ip registers
    signal button_in        : std_logic_vector(7 downto 0);
    signal button_debounced : std_logic_vector(7 downto 0);
    signal in0_reg          : std_logic_vector(7 downto 0);
    signal in1_reg          : std_logic_vector(7 downto 0);
    signal dipsw_reg        : std_logic_vector(7 downto 0);
    signal dsw1_reg         : std_logic_vector(7 downto 0);

    signal audio            : std_logic_vector(7 downto 0);
    signal audio_wsg        : std_logic_vector(7 downto 0);
    signal audio_gal        : std_logic_vector(7 downto 0);
    signal audio_pre        : std_logic_vector(7 downto 0);
    signal cfg_dip_a        : std_logic_vector(7 downto 0);
    signal cfg_dip_b        : std_logic_vector(7 downto 0);
    signal cfg_misc         : std_logic_vector(7 downto 0);
    signal cfg_disp         : std_logic_vector(1 downto 0);
    signal gal_snd_wr       : std_logic;
    signal gal_snd_rst      : std_logic;
    signal audio_pwm        : std_logic;


begin
  -- disable unused bits of board
 -- O_LCD_RW <= '0';                --Always writing to display prevents display driving out.
 -- O_LCD_E  <= '0';                --No enable pulses to the display ensures that display contents do not change.
 -- O_SPI_ROM_CS <= '1';            --Disable SPI FLASH device used in SPI configuration.
 --O_SPI_ADC_CONV <= '0';          --Prevent SPI based A/D converter from generating sample data.
 -- O_SPI_DAC_CS <= '1';            --Disable SPI based D/A converter interface.
 -- O_PLATFORMFLASH_OE <= '0';      --Disable (reset) Platform FLASH device used in master serial configuration.
  --
  I_RESET_L <= not I_RESET;  -- I_RESET activo en alto
  --
  -- clocks
  O_CLK_25 <= clk; -- Testoutput 25Mhz
  --
  u_clocks : entity work.ARC_CLOCKS
    port map (
      I_CLK_REF  => I_CLK_REF,
      I_RESET_L  => I_RESET_L,
      --
      O_CLK_REF  => clk_ref,
      --
      O_ENA_12   => ena_12,
      O_ENA_6    => ena_6,
      O_CLK      => clk,
      O_CLK_MEM  => clk_mem,
      O_CLK_MEM_P => clk_mem_p,
      O_PLL_LOCK => pll_lock,
      O_RESET    => reset
      );

  is_menu  <= '1' when machine = "00" else '0';
  is_pac   <= '1' when machine = "01" else '0';
  is_pengo <= '1' when machine = "10" and gal_mc = '0' else '0';
  is_inv   <= '1' when machine = "10" and gal_mc = '1' else '0';
  is_gal   <= '1' when machine = "11" else '0';
  is_jr    <= '1' when (machine = "01") and (gal_mc = '1') else '0';
  O_MACHINE <= machine;
  O_MC      <= gal_mc and (is_gal or is_pac or is_inv);   -- Jr. Pac-Man (maquina 1 + variante): lo ve el renderizador
  -- Jr. Pac-Man: O_GBK = {prioridad del fondo, banco de sprites, banco de caracteres}
  O_GBK     <= (jr_l2(3) & jr_l2(5) & jr_l2(4)) when is_jr = '1' else gal_gbk;
  -- Moon Cresta: misma placa que Galaxian con los bits A15 y A14 del mapa intercambiados
  -- (RAM 0x8000, video 0x9000, objetos 0x9800, E/S 0xA000); el resto del diseno ve el mapa de Galaxian
  cpu_addr <= (cpu_addr_t(14) & cpu_addr_t(15) & cpu_addr_t(13 downto 0))
              when (is_gal = '1' and gal_mc = '1') else cpu_addr_t;
  O_DBG_ADDR   <= cpu_addr;
  O_DBG_M1_L   <= cpu_m1_l;
  O_DBG_MREQ_L <= cpu_mreq_l;
  --
  -- video timing
  --
  p_hvcnt : process
    variable hcarry,vcarry : boolean;
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      hcarry := (hcnt = "111111111");
      if hcarry then
        hcnt <= "010000000"; -- 080
      else
        hcnt <= hcnt +"1";
      end if;
      -- hcnt 8 on circuit is 256H_L
      vcarry := (vcnt = "111111111");
      if do_hsync then
        if vcarry then
          vcnt <= "011111000"; -- 0F8
        else
          vcnt <= vcnt +"1";
        end if;
      end if;
    end if;
  end process;

  p_sync_comb : process(hcnt, vcnt)
  begin
    vsync <= not vcnt(8);
    do_hsync <= (hcnt = "010101111"); -- 0AF
  end process;

  p_sync : process
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      -- Timing hardware is coded differently to the real hw
      -- to avoid the use of multiple clocks. Result is identical.

      if (hcnt = "010001111") then -- 08F
        hblank <= '1';
      elsif (hcnt = "011101111") then
        hblank <= '0'; -- 0EF
      end if;

      if do_hsync then
        hsync <= '1';
      elsif (hcnt = "011001111") then -- 0CF
        hsync <= '0';
      end if;

      if do_hsync then
        if (vcnt = "111101111") then -- 1EF
          vblank <= '1';
        elsif (vcnt = "100001111") then -- 10F
          vblank <= '0';
        end if;
      end if;
    end if;
  end process;

  p_comp_sync : process(hsync, vsync)
  begin
    comp_sync_l <= (not vsync) and (not hsync);
  end process;
  --
  -- cpu
  --
  p_cpu_wait_comb : process(freeze, sync_bus_wreq_l, rom_wait_l)
  begin
    cpu_wait_l  <= '1';
    if (freeze = '1') or (sync_bus_wreq_l = '0') or (rom_wait_l = '0') then
      cpu_wait_l  <= '0';
    end if;
  end process;

  p_irq_req_watchdog : process
    variable rising_vblank : boolean;
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      rising_vblank := do_hsync and (vcnt = "111101111"); -- 1EF
      --rising_vblank := do_hsync; -- debug
      -- interrupt 8c

      if (control_reg(0) = '0') then
        cpu_int_pac <= '1';
      elsif rising_vblank then -- 1EF
        cpu_int_pac <= '0';
      end if;

      -- watchdog 8c
      -- note sync reset
      if (reset = '1') then
        watchdog_cnt <= "1111";
      elsif (iodec_wdr_l = '0') then
        watchdog_cnt <= "0000";
      elsif rising_vblank and (freeze = '0') then
        watchdog_cnt <= watchdog_cnt + "1";
      end if;

      watchdog_reset_l <= '1';
      if (watchdog_cnt = "1111") then
        watchdog_reset_l <= '0';
      end if;

      -- Watchdog DESACTIVADO explicitamente.
      -- El original lo anulaba con 'pragma translate_off', que Gowin no
      -- interpreta: las dos asignaciones se sintetizaban y el resultado
      -- dependia del optimizador. Se deja solo la version de hardware,
      -- que es "sin watchdog": el CPU sale de reset con la senal.
      -- La CPU se reinicia ademas al lanzar un juego o volver al menu
      -- (soft_rst); el juego solo se lanza con su programa ya en la PSRAM.
      watchdog_reset_l <= (not reset) and (not soft_rst);
    end if;
  end process;

  -- other cpu signals
  cpu_busrq_l <= '1';
  -- NMI de Galaxian: un pulso en cada vblank si el juego la habilito (0x7001)
  cpu_nmi_l   <= '0' when (is_gal = '1' and nmi_cnt /= 0) else '1';
  h1_inv <= not hcnt(0);

  p_nmi : process
  begin
    wait until rising_edge(clk);
    if (reset = '1') or (soft_rst = '1') then
      nmi_en  <= '0';
      nmi_cnt <= (others => '0');
    elsif (ena_6 = '1') then
      if (is_gal = '1') and (cpu_mreq_l = '0') and (cpu_wr_l = '0') and
         ((cpu_addr = x"7001" and gal_mc = '0') or (cpu_addr = x"7000" and gal_mc = '1')) then
        nmi_en <= cpu_data_out(0);
      end if;
      if (reset = '1') or (soft_rst = '1') then
        gal_gbk <= "000";
      elsif (is_gal = '1') and (gal_mc = '1') and (cpu_mreq_l = '0') and (cpu_wr_l = '0') and
            (cpu_addr(15 downto 2) = x"600" & "00") and (cpu_addr(1 downto 0) /= "11") then
        gal_gbk(to_integer(unsigned(cpu_addr(1 downto 0)))) <= cpu_data_out(0);
      end if;
      if do_hsync and (vcnt = "111101111") and (nmi_en = '1') then
        nmi_cnt <= x"8";
      elsif nmi_cnt /= 0 then
        nmi_cnt <= nmi_cnt - 1;
      end if;
    end if;
  end process;

  p_cpu_ena : process(hcnt, ena_6, is_inv, inv_cpu_en)
  begin
    cpu_ena <= '0';
    if (ena_6 = '1') then
      if is_inv = '1' then
        cpu_ena <= inv_cpu_en;
      else
        cpu_ena <= hcnt(0);
      end if;
    end if;
  end process;

  cpu_int_l <= inv_int_l when is_inv = '1' else cpu_int_pac;

  -- Space Invaders: base de tiempos propia (MAME mw8080bw: pixel 4,992 MHz, 320 x 262, CPU 1,9968 MHz;
  -- interrupcion en la linea 96 (RST 1, 0xCF) y en la 224 (RST 2, 0xD7), solo si la CPU las tiene habilitadas)
  p_inv_time : process
    variable s1, s2 : unsigned(16 downto 0);
    variable pe     : std_logic;
    variable nh, nv : unsigned(8 downto 0);
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      s1 := resize(inv_acc1, 17) + to_unsigned(52874, 17);
      s2 := resize(inv_acc2, 17) + to_unsigned(21149, 17);
      inv_acc1 <= s1(15 downto 0);
      inv_acc2 <= s2(15 downto 0);
      inv_cpu_en <= s2(16);
      pe := s1(16);
      if (is_inv = '1') and (pe = '1') then
        nh := inv_h + 1;
        nv := inv_v;
        if inv_h = 319 then
          nh := (others => '0');
          if inv_v = 261 then nv := (others => '0'); else nv := inv_v + 1; end if;
          if (nv = 96) or (nv = 224) then
            if cpu_inte = '1' then
              inv_int_l <= '0';
              if nv = 96 then inv_vec <= x"CF"; else inv_vec <= x"D7"; end if;
            else
              inv_int_l <= '1';
            end if;
          end if;
        end if;
        inv_h <= nh;
        inv_v <= nv;
      end if;
      if (cpu_iorq_l = '0') and (cpu_m1_l = '0') then
        inv_int_l <= '1';            -- INTA
      end if;
      if is_inv = '0' then inv_int_l <= '1'; end if;
    end if;
  end process;

  -- Space Invaders: registro de desplazamiento (MB14241) y latches de sonido (OUT 2..5).
  -- Se actua al terminar el pulso de escritura, con la direccion y el dato del ultimo ciclo.
  p_inv_io : process
    variable wr : std_logic;
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      wr := '0';
      if (is_inv = '1') and (cpu_iorq_l = '0') and (cpu_wr_l = '0') then wr := '1'; end if;
      io_wr_q <= wr;
      if wr = '1' then
        io_d_q <= cpu_data_out;
        io_a_q <= cpu_addr(2 downto 0);
      end if;
      if (io_wr_q = '1') and (wr = '0') then
        case io_a_q is
          when "010"  => sh_cnt <= io_d_q(2 downto 0);
          when "100"  => sh_data <= io_d_q & sh_data(15 downto 8);
          when "011"  => iv_snd1 <= io_d_q;
          when "101"  => iv_snd2 <= io_d_q;
          when others => null;
        end case;
      end if;
    end if;
  end process;

  -- IN2: DIP (vidas b1-0, bonus b3, monedas en pantalla b7) y controles del jugador 1
  iv_in2 <= cfg_dip_a(7) & button_debounced(3) & button_debounced(2) & button_debounced(4) &
            cfg_dip_a(3) & '0' & cfg_dip_a(1 downto 0);

  p_sh_res : process(sh_data, sh_cnt)
  begin
    sh_res <= sh_data(15 - to_integer(unsigned(sh_cnt)) downto 8 - to_integer(unsigned(sh_cnt)));
  end process;

  O_IV_WE <= '1' when (is_inv = '1') and (ena_6 = '1') and (cpu_mreq_l = '0') and (cpu_wr_l = '0') and (cpu_addr(13) = '1') else '0';
  O_IV_A  <= cpu_addr(12 downto 0);
  O_IV_D  <= cpu_data_out;

  u_cpu : entity work.T80sed
          port map (
              RESET_n => watchdog_reset_l,
              CLK_n   => clk,
              CLKEN   => cpu_ena,
              WAIT_n  => cpu_wait_l,
              INT_n   => cpu_int_l,
              NMI_n   => cpu_nmi_l,
              BUSRQ_n => cpu_busrq_l,
              M1_n    => cpu_m1_l,
              MREQ_n  => cpu_mreq_l,
              IORQ_n  => cpu_iorq_l,
              RD_n    => cpu_rd_l,
              WR_n    => cpu_wr_l,
              RFSH_n  => cpu_rfsh_l,
              HALT_n  => cpu_halt_l,
              BUSAK_n => cpu_busak_l,
              A       => cpu_addr_t,
              DI      => cpu_data_in,
              DO      => cpu_data_out,
              IntE    => cpu_inte
              );
  --
  -- primary addr decode
  --
  p_mem_decode_comb : process(cpu_rfsh_l, cpu_mreq_l, cpu_addr, machine, is_jr, is_inv)
  begin
    -- pac    : ROM 0x0000-0x3FFF (y 0x8000-0xBFFF), sync bus A14 = 1
    --          (RAM 0x4000-0x4FFF, E/S 0x5000-0x50FF)
    -- pengo  : ROM 0x0000-0x7FFF, sync bus A15 = 1
    --          (RAM 0x8000-0x8FFF, E/S 0x9000-0x90FF)
    -- menu   : ROM de BSRAM 0x0000-0x7FFF (espejo de 8 KB), sync bus como
    --          Pengo, y 0xC000-0xFFFF = perifericos del menu (arc_menu_io)
    sync_bus_cs_l <= '1';
    mio_cs        <= '0';
    if (cpu_mreq_l = '0') and (cpu_rfsh_l = '1') then
      case machine is
        when "01" | "11" =>
          if cpu_addr(14) = '1' and not (is_jr = '1' and cpu_addr(15) = '1') then sync_bus_cs_l <= '0'; end if;
        when "10" =>
          if cpu_addr(15) = '1' and is_inv = '0' then sync_bus_cs_l <= '0'; end if;
        when others =>
          if cpu_addr(15) = '1' then
            if cpu_addr(14) = '1' then mio_cs <= '1';
            else sync_bus_cs_l <= '0'; end if;
          end if;
      end case;
    end if;
  end process;

  -- ROM de programa en PSRAM (solo juegos)
  rom_sel  <= '1' when (cpu_rfsh_l = '1') and
                       (((is_pac = '1' or is_gal = '1') and cpu_addr(14) = '0') or
                        (is_jr = '1' and cpu_addr(15) = '1') or
                        (is_inv = '1' and cpu_addr(14 downto 13) = "00") or
                        (is_pengo = '1' and cpu_addr(15) = '0')) else '0';
  rom_view <= cpu_m1_l when is_pengo = '1' else '1';
  rom_a    <= (cpu_m1_l & cpu_addr(14 downto 0)) when is_pengo = '1' else
              cpu_addr when is_jr = '1' else
              ("000" & cpu_addr(12 downto 0)) when is_inv = '1' else
              ('1' & cpu_addr(15) & cpu_addr(13 downto 0));

  mem_resetn <= pll_lock and not I_RESET;

  u_prog_mem : entity work.arc_prog_mem
    port map (
      clk_mem         => clk_mem,
      clk_mem_p       => clk_mem_p,
      resetn          => mem_resetn,
      rom_sel         => rom_sel,
      rom_view        => rom_view,
      rom_a           => rom_a,
      rom_hit         => rom_hit,
      rom_data        => rom_data,
      gfx_req         => gfx_req_i,
      gfx_a           => gfx_a_i,
      gfx_ack         => gfx_ack_w,
      gfx_d           => gfx_d_w,
      pw_t            => pw_t,
      pw_a            => pw_a,
      pw_d            => pw_d,
      ready           => pw_ready,
      wbusy           => pw_busy,
      O_psram_ck      => O_psram_ck,
      O_psram_ck_n    => O_psram_ck_n,
      IO_psram_rwds   => IO_psram_rwds,
      IO_psram_dq     => IO_psram_dq,
      O_psram_reset_n => O_psram_reset_n,
      O_psram_cs_n    => O_psram_cs_n
      );

  -- Acierto y dato de la ROM registrados con ENA_6: asi todo lo que llega
  -- al T80 cambia solo en flancos de ENA_6, que es lo que suponen las
  -- restricciones multiciclo del SDC. La CPU captura el dato al final de
  -- T2, 16 ciclos de clk despues de presentar la direccion (inicio de T1):
  -- la PSRAM tiene hasta el flanco de ENA_6 anterior (~12 ciclos, 508 ns).
  -- Si no llega, WAIT_n detiene la CPU en T2 hasta que llegue.
  p_rom_reg : process
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      rom_hit_r  <= rom_hit;
      rom_data_r <= rom_data;
    end if;
  end process;

  rom_wait_l <= '0' when (rom_sel = '1') and (cpu_mreq_l = '0') and
                         (cpu_rd_l = '0') and (rom_hit_r = '0') else '1';

  -- ROM del menu (BSRAM)
  menu_rom_a <= cpu_addr(12 downto 0);
  u_menu_rom : entity work.ARC_MENU_ROM
    port map (
      CLK   => clk,
      ENA_6 => ena_6,
      ADDR  => menu_rom_a,
      DATA  => menu_rom_q
      );

  -- perifericos del menu: ventana 0xC000 (bits A3..A0)
  u_mio : entity work.arc_menu_io
    port map (
      clk      => clk,
      reset    => reset,
      sel      => mio_cs,
      wr       => not cpu_wr_l,
      rd       => not cpu_rd_l,
      a        => cpu_addr(3 downto 0),
      din      => cpu_data_out,
      dout     => mio_dout,
      pads     => button_debounced,
      ld_we    => ld_we,
      ld_tgt   => ld_tgt,
      ld_a     => ld_a,
      ld_d     => ld_d,
      pw_t     => pw_t,
      pw_a     => pw_a,
      pw_d     => pw_d,
      pw_ready => pw_ready,
      pw_busy  => pw_busy,
      launch   => launch,
      launch_m => launch_m,
      cfg_disp => cfg_disp,
      cfg_dip_a => cfg_dip_a,
      cfg_dip_b => cfg_dip_b,
      cfg_misc => cfg_misc,
      sd_sck   => O_SD_SCK,
      sd_cmd   => O_SD_CMD,
      sd_cs    => O_SD_CS,
      sd_dat0  => I_SD_DAT0
      );
  O_LD_WE  <= ld_we;
  O_LD_TGT <= ld_tgt;
  O_LD_A   <= ld_a;
  O_LD_D   <= ld_d;

  -- Maquina en marcha: la elige el menu (launch) o el boton (I_TO_MENU).
  -- La CPU queda en reset 128 ciclos de clk (soft_rst) al cambiar.
  p_machine : process
  begin
    wait until rising_edge(clk);
    to_menu_q <= I_TO_MENU;
    if (reset = '1') then
      machine  <= BOOT_M3(1 downto 0);
      gal_mc   <= BOOT_M3(2);
      soft_cnt <= (others => '0');
    elsif (launch = '1') then
      machine  <= launch_m(1 downto 0);
      gal_mc   <= launch_m(2);
      soft_cnt <= (others => '0');
    elsif (I_TO_MENU = '1') and (to_menu_q = '0') then
      machine  <= "00";
      soft_cnt <= (others => '0');
    elsif (soft_cnt(7) = '0') then
      soft_cnt <= soft_cnt + 1;
    end if;
  end process;
  soft_rst <= not soft_cnt(7);
  --
  -- sync bus custom ic
  --
  p_sync_bus_reg : process
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      -- registro del vector de interrupcion (Pac-Man: OUT (0),A)
      if (cpu_iorq_l = '0') and (cpu_m1_l = '1') then
        cpu_vec_reg <= cpu_data_out;
      end if;

      -- read holding reg
      if (hcnt(1 downto 0) = "01") then
        sync_bus_reg <= cpu_data_in;
      end if;
    end if;
  end process;

  p_sync_bus_comb : process(cpu_rd_l, sync_bus_cs_l, hcnt)
  begin
    -- sync_bus_stb is now an active low clock enable signal
    sync_bus_stb <= '1';
    sync_bus_r_w_l <= '1';

    if (sync_bus_cs_l = '0') and (hcnt(1) = '0') then
      if (cpu_rd_l = '1') then
        sync_bus_r_w_l <= '0';
      end if;
      sync_bus_stb <= '0';
    end if;

    sync_bus_wreq_l <= '1';
    if (sync_bus_cs_l = '0') and (hcnt(1) = '1') and (cpu_rd_l = '0') then
      sync_bus_wreq_l <= '0';
    end if;
  end process;
  --
  -- vram addr custom ic
  --
  u_vram_addr : entity work.ARC_VRAM_ADDR
    port map (
      AB      => vram_addr_ab,
      H256_L  => hcnt(8),
      H128    => hcnt(7),
      H64     => hcnt(6),
      H32     => hcnt(5),
      H16     => hcnt(4),
      H8      => hcnt(3),
      H4      => hcnt(2),
      H2      => hcnt(1),
      H1      => hcnt(0),
      V128    => vcnt(7),
      V64     => vcnt(6),
      V32     => vcnt(5),
      V16     => vcnt(4),
      V8      => vcnt(3),
      V4      => vcnt(2),
      V2      => vcnt(1),
      V1      => vcnt(0),
      FLIP    => control_reg(3)
      );

  p_ab_mux_comb : process(hcnt, cpu_addr, vram_addr_ab, is_gal)
  begin
    --When 2H is low, the CPU controls the bus.
    if (hcnt(1) = '0') then
      if is_gal = '1' then
        -- Galaxian: 4000-47FF RAM de trabajo (2 KB) -> 800-FFF; 5000-57FF video RAM -> 000-3FF;
        -- 5800-58FF RAM de objetos -> 400-4FF (dentro de la RAM de color de la placa)
        if cpu_addr(12) = '0' then
          ab <= '1' & cpu_addr(10 downto 0);
        elsif cpu_addr(11) = '0' then
          ab <= "00" & cpu_addr(9 downto 0);
        else
          ab <= "010000000000" or ("0000" & cpu_addr(7 downto 0));
        end if;
      else
        ab <= cpu_addr(11 downto 0);
      end if;
    else
      ab <= vram_addr_ab;
    end if;
  end process;

  p_vram_comb : process(hcnt, cpu_addr, sync_bus_stb, is_gal)
    variable a,b : std_logic;
  begin

    -- Galaxian: la RAM es 4000-5FFF (A13 = 0); 6000-7FFF son E/S
    if is_gal = '1' then
      a := not (cpu_addr(13) or sync_bus_stb);
    else
      a := not (cpu_addr(12) or sync_bus_stb);
    end if;
    b := hcnt(1) and hcnt(0);
    vram_l <= not (a or b);
  end process;

  p_io_decode_comb : process(sync_bus_r_w_l, sync_bus_stb, ab, cpu_addr, machine)
    variable sel : std_logic_vector(2 downto 0);
    variable dec : std_logic_vector(7 downto 0);
    variable selb : std_logic_vector(1 downto 0);
    variable decb : std_logic_vector(3 downto 0);
    variable snd : std_logic;
  begin
    -- Pac-Man (0x5000-0x50FF):
    --   W 5000-503F control (latch)   W 5040/5050/5060 sonido y sprites
    --   W 50C0 watchdog               R 5000 IN0, 5040 IN1, 5080 DIP
    -- Pengo (0x9000-0x90FF), tambien en el menu:
    --   W 9000/9010/9020 sonido y sprites   W 9040-9047 latch   W 9070 wdog
    --   R 9000 DSW2, 9040 DSW1, 9080 IN1, 90C0 IN0
    dec := "11111111";
    sel := sync_bus_r_w_l & ab(7) & ab(6);
    if (cpu_addr(12) = '1') and ( sync_bus_stb = '0')  then
      case sel is
        when "000" => dec := "11111110";
        when "001" => dec := "11111101";
        when "010" => dec := "11111011";
        when "011" => dec := "11110111";
        when "100" => dec := "11101111";
        when "101" => dec := "11011111";
        when "110" => dec := "10111111";
        when "111" => dec := "01111111";
        when others => null;
      end case;
    end if;

    snd := '1';              -- '0' = zona de sonido / sprites
    ctl_wr <= '0';
    ctl2_wr <= '0';
    scr_wr  <= '0';
    latch_l     <= '1';
    iodec_wdr_l <= '1';
    iodec_in0_l <= '1'; iodec_in1_l <= '1';
    iodec_dipsw_l <= '1'; iodec_dsw1_l <= '1';
    if (machine = "01") then
      snd := dec(1);
      if dec(0) = '0' then ctl_wr <= '1'; end if;
      if dec(1) = '0' and ab(5 downto 3) = "110" then ctl2_wr <= '1'; end if;   -- Jr. Pac-Man: 0x5070-0x5077
      if dec(2) = '0' then scr_wr <= '1'; end if;                                -- Jr. Pac-Man: scroll 0x5080
      iodec_wdr_l   <= dec(3);
      iodec_in0_l   <= dec(4);
      iodec_in1_l   <= dec(5);
      iodec_dipsw_l <= dec(6);
    elsif (machine = "11") then
      -- Galaxian (lecturas): 6000 IN0, 6800 IN1, 7000 DSW0. Las escrituras de
      -- sonido/lamparas se ignoran; la NMI se habilita en p_nmi.
      if (cpu_addr(14 downto 13) = "11") and (sync_bus_stb = '0') and (sync_bus_r_w_l = '1') then
        case cpu_addr(12 downto 11) is
          when "00"   => iodec_in0_l   <= '0';
          when "01"   => iodec_in1_l   <= '0';
          when "10"   => iodec_dipsw_l <= '0';
          when others => null;
        end case;
      end if;
    else
      snd := dec(0);
      if dec(1) = '0' then
        if ab(5 downto 3) = "000" then ctl_wr <= '1'; end if;
        if ab(5 downto 4) = "11" then iodec_wdr_l <= '0'; end if;
      end if;
      iodec_dipsw_l <= dec(4);
      iodec_dsw1_l  <= dec(5);
      iodec_in1_l   <= dec(6);
      iodec_in0_l   <= dec(7);
    end if;
    latch_l <= not ctl_wr;

    decb := "1111";
    selb := ab(5) & ab(4);
    if (snd = '0') then
      case selb is
        when "00" => decb := "1110";
        when "01" => decb := "1101";
        when "10" => decb := "1011";
        when others => null;
      end case;
    end if;
    wr0_l <= decb(0);
    wr1_l <= decb(1);
    wr2_l <= decb(2);
  end process;

  p_control_reg : process
    variable ena : std_logic_vector(7 downto 0);
  begin
    -- 8 bit addressable latch 7K
    -- (made into register)

    -- Pengo (0x9040-0x9047):
    -- 0 interrupt ena
    -- 1 sound ena
    -- 2 banco de paleta
    -- 3 flip
    -- 4 contador de monedas 1
    -- 5 contador de monedas 2
    -- 6 banco de tabla de color
    -- 7 banco de graficos (tiles y sprites)

    wait until rising_edge(clk);
    if (ena_6 = '1') then
      ena := "00000000";
      if (ctl_wr = '1') then
        case ab(2 downto 0) is
          when "000" => ena := "00000001";
          when "001" => ena := "00000010";
          when "010" => ena := "00000100";
          when "011" => ena := "00001000";
          when "100" => ena := "00010000";
          when "101" => ena := "00100000";
          when "110" => ena := "01000000";
          when "111" => ena := "10000000";
          when others => null;
        end case;
      end if;

      if (watchdog_reset_l = '0') then
        control_reg <= (others => '0');
      else
        for i in 0 to 7 loop
          if (ena(i) = '1') then
            control_reg(i) <= cpu_data_out(0);
          end if;
        end loop;
      end if;
    end if;
  end process;

  -- Jr. Pac-Man, latch 1H (0x5070-0x5077): 0 banco de paleta, 1 banco de tabla de color, 3 prioridad del fondo,
  -- 4 banco de caracteres, 5 banco de sprites
  p_jr_latch : process
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      if (is_jr = '0') or (watchdog_reset_l = '0') then
        jr_l2 <= (others => '0');
      elsif ctl2_wr = '1' then
        jr_l2(to_integer(unsigned(ab(2 downto 0)))) <= cpu_data_out(0);
      end if;
    end if;
  end process;

  p_db_mux_comb : process(hcnt, cpu_data_out, rams_data_out)
  begin
    -- simplified data source for video subsystem
    -- only cpu or ram are sources of interest
    if (hcnt(1) = '0') then
      sync_bus_db <= cpu_data_out;
    else
      sync_bus_db <= rams_data_out;
    end if;
  end process;

  p_cpu_data_in_mux_comb : process(cpu_addr, cpu_iorq_l, cpu_m1_l,
                                   sync_bus_wreq_l, sync_bus_reg,
                                   rom_data_r, rams_data_out, machine,
                                   iodec_in0_l, iodec_in1_l, iodec_dipsw_l,
                                   iodec_dsw1_l, in0_reg, in1_reg, dipsw_reg,
                                   dsw1_reg, cpu_vec_reg, menu_rom_q,
                                   mio_cs, mio_dout, is_jr, is_inv, inv_vec, I_IV_Q, sh_res, button_debounced,
                                   iv_in2, cpu_rd_l)
  begin
    cpu_data_in <= rams_data_out;
    if (cpu_iorq_l = '0') and (cpu_m1_l = '0') then
      -- INTA: Pac-Man pone el vector que escribio con OUT; Pengo no usa
      -- vector (IM 1): 0xFF = RST 38h tambien en IM 0
      if machine = "01" then cpu_data_in <= cpu_vec_reg;
      elsif is_inv = '1' then cpu_data_in <= inv_vec;
      else cpu_data_in <= x"FF"; end if;
    elsif (is_inv = '1') and (cpu_iorq_l = '0') then
      -- Space Invaders: IN 0..3 (los puertos 4..7 son espejos)
      case cpu_addr(1 downto 0) is
        when "00"   => cpu_data_in <= '0' & button_debounced(3) & button_debounced(2) & button_debounced(4) & '1' & "000";   -- IN0 (no se usa)
        when "01"   => cpu_data_in <= '0' & button_debounced(3) & button_debounced(2) & button_debounced(4) & '1' &
                                      button_debounced(5) & button_debounced(6) & (not button_debounced(7));
        when "10"   => cpu_data_in <= iv_in2;
        when others => cpu_data_in <= sh_res;
      end case;
    elsif (is_inv = '1') and (cpu_addr(13) = '1') then
      cpu_data_in <= I_IV_Q;
    elsif (sync_bus_wreq_l = '0') then
      cpu_data_in <= sync_bus_reg;
    elsif (mio_cs = '1') then
      cpu_data_in <= mio_dout;
    elsif ((machine = "01" or machine = "11") and cpu_addr(14) = '0') or
          (is_jr = '1' and cpu_addr(15) = '1') or
          (is_pengo = '1' and cpu_addr(15) = '0') or
          (is_inv = '1' and cpu_addr(14 downto 13) = "00") then
      cpu_data_in <= rom_data_r;
    elsif (machine = "00" and cpu_addr(15) = '0') then
      cpu_data_in <= menu_rom_q;
    else
      if (iodec_in0_l = '0')   then cpu_data_in <= in0_reg; end if;
      if (iodec_in1_l = '0')   then cpu_data_in <= in1_reg; end if;
      if (iodec_dipsw_l = '0') then cpu_data_in <= dipsw_reg; end if;
      if (iodec_dsw1_l = '0')  then cpu_data_in <= dsw1_reg; end if;
    end if;
  end process;

  u_rams : entity work.ARC_RAMS
    port map (
      -- note, we get a one clock delay from our rams
      I_AB     => ab,
      I_DATA   => cpu_data_out, -- cpu only source of ram data
      O_DATA   => rams_data_out,
      I_R_W_L  => sync_bus_r_w_l,
      I_VRAM_L => vram_l,
      ENA_6    => ena_6,
      CLK      => clk
      );

  -- Espia: mismas condiciones que las escrituras reales de PACMAN_RAMS
  -- (we_v/we_c/we_w) y de la RAM de posiciones de sprite (wr2_l).
  p_snoop : process
  begin
    wait until rising_edge(clk);
    O_SNP_WE <= '0';
    if (ena_6 = '1') then
      if (vram_l = '0') and (sync_bus_r_w_l = '0') then
        O_SNP_WE <= '1';
        O_SNP_XY <= '0';
        O_SNP_A  <= ab;
        O_SNP_D  <= cpu_data_out;
      elsif (is_gal = '1') and (cpu_mreq_l = '0') and (cpu_wr_l = '0') and (cpu_addr = x"7004") then
        O_SNP_WE <= '1';                 -- Galaxian: habilitacion de estrellas
        O_SNP_XY <= '0';
        O_SNP_A  <= x"FF0";
        O_SNP_D  <= cpu_data_out;
      elsif (wr2_l = '0') then
        O_SNP_WE <= '1';
        O_SNP_XY <= '1';
        O_SNP_A  <= ab;
        O_SNP_D  <= sync_bus_db;
      elsif (is_jr = '1') and (scr_wr = '1') then
        O_SNP_WE <= '1';                 -- Jr. Pac-Man: scroll
        O_SNP_XY <= '1';
        O_SNP_A  <= x"010";
        O_SNP_D  <= sync_bus_db;
      end if;
    end if;
  end process;

  O_FLIP    <= control_reg(3);
  -- los bits 2, 6 y 7 del latch solo son bancos en Pengo
  O_PALBANK <= (control_reg(2) and is_pengo) or (jr_l2(0) and is_jr);
  O_CTBANK  <= (control_reg(6) and is_pengo) or (jr_l2(1) and is_jr);
  O_GFXBANK <= control_reg(7) and is_pengo;

  --
  --
  -- audio subsystem
  --
  u_audio : entity work.ARC_AUDIO
    port map (
      I_HCNT        => hcnt,
      --
      I_AB          => ab,
      I_DB          => sync_bus_db,
      --
      I_WR1_L       => wr1_l,
      I_WR0_L       => wr0_l,
      I_SOUND_ON    => control_reg(1),
      I_LD_WE       => ld_we,
      I_LD_TGT      => ld_tgt,
      I_LD_A        => ld_a,
      I_LD_D        => ld_d,
      --
      O_AUDIO       => audio_wsg,
      ENA_6         => ena_6,
      CLK           => clk
      );
  -- Galaxian: sonido propio (tono, fondo, ruido, disparo)
  gal_snd_wr  <= '1' when (is_gal = '1') and (cpu_mreq_l = '0') and (cpu_wr_l = '0') else '0';
  gal_snd_rst <= '1' when (is_gal = '0') or (reset = '1') or (soft_rst = '1') else '0';
  u_gal_snd : entity work.arc_gal_snd
    port map (clk => clk, rst => gal_snd_rst, wr => gal_snd_wr,
              a => cpu_addr, d => cpu_data_out, audio => audio_gal);
  -- Space Invaders: muestras desde la PSRAM por el puerto de graficos (el renderizador no lo usa en este modo)
  iv_rst <= '1' when (is_inv = '0') or (reset = '1') or (soft_rst = '1') else '0';
  u_inv_snd : entity work.arc_inv_snd
    port map (clk => clk, rst => iv_rst, snd1 => iv_snd1, snd2 => iv_snd2,
              gfx_req => iv_a_req, gfx_a => iv_a_adr, gfx_ack => gfx_ack_w, gfx_d => gfx_d_w,
              audio => iv_audio);
  gfx_req_i <= I_GFX_REQ xor iv_a_req;
  gfx_a_i   <= ("000000" & iv_a_adr) when is_inv = '1' else I_GFX_A;
  O_GFX_ACK <= gfx_ack_w;
  O_GFX_D   <= gfx_d_w;
  audio_pre <= audio_gal when is_gal = '1' else iv_audio when is_inv = '1' else audio_wsg;
  -- volumen del menu de configuracion: 0 = 100 %, 1 = 50 %, 2 = 25 %, 3 = silencio
  p_vol : process(clk)
    variable v : signed(7 downto 0);
  begin
    if rising_edge(clk) then
      v := signed(audio_pre xor x"80");
      case cfg_misc(1 downto 0) is
        when "00" => null;
        when "01" => v := shift_right(v, 1);
        when "10" => v := shift_right(v, 2);
        when others => v := (others => '0');
      end case;
      audio <= std_logic_vector(v) xor x"80";
    end if;
  end process;
  O_CFG_DISP <= cfg_disp;
  --
  -- Audio DAC
  --
  u_dac : entity work.dac
    generic map(
      msbi_g => 7
    )
    port  map(
      clk_i   => clk_ref,
      res_n_i => I_RESET_L,
      dac_i   => audio,
      dac_o   => audio_pwm
    );

  O_AUDIO <= audio_pwm;
  O_AUDIO8 <= audio;
  

  button_in(7 downto 4) <= I_SW(3 downto 0);
  button_in(3 downto 0) <= I_BUTTON(3 downto 0);

  u_debounce : entity work.ARC_DEBOUNCE
  generic map (
    G_WIDTH => 8
    )
  port map (
    I_BUTTON => button_in,
    O_BUTTON => button_debounced,
    CLK      => clk
    );

  p_input_registers : process
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      -- button_debounced (activo en alto): 0 arriba, 1 abajo, 2 izquierda,
      -- 3 derecha, 4 boton (empujar), 5 start 1, 6 start 2, 7 moneda.
      -- Todo activo a nivel bajo en el bus.
      if (machine = "01") then
        -- Pac-Man
        in0_reg <= '1' & '1' & (not button_debounced(7)) & '1' &
                   (not button_debounced(1)) & (not button_debounced(3)) &
                   (not button_debounced(2)) & (not button_debounced(0));
        in1_reg <= '1' & (not button_debounced(6)) & (not button_debounced(5)) & '1' &
                   (not button_debounced(1)) & (not button_debounced(3)) &
                   (not button_debounced(2)) & (not button_debounced(0));
      elsif (machine = "11") then
        -- Galaxian: activas en alto. IN0 b0 moneda, b2 izq, b3 der, b4 boton;
        -- IN1 b0 start 1, b1 start 2
        in0_reg <= "000" & button_debounced(4) & button_debounced(3) & button_debounced(2) &
                   '0' & button_debounced(7);
        if gal_mc = '1' then
          in1_reg <= "10" & "0000" & button_debounced(6) & button_debounced(5);   -- bonus 30000, ingles
        else
          in1_reg <= cfg_dip_b(7 downto 6) & "0000" & button_debounced(6) & button_debounced(5);
        end if;
      else
        -- Pengo (y menu)
        in0_reg <= (not button_debounced(4)) & '1' & '1' & (not button_debounced(7)) &
                   (not button_debounced(3)) & (not button_debounced(2)) &
                   (not button_debounced(1)) & (not button_debounced(0));
        in1_reg <= '1' & (not button_debounced(6)) & (not button_debounced(5)) & '1' &
                   "1111";
      end if;

      freeze <= '0';
      -- DSW1 (0x9040) = 0xB0, valores por defecto de MAME:
      --   b0 vida extra a 30000 (0), b1 sonidos de demo on (0),
      --   b2 upright (0), b4-3 3 vidas (10), b5 rack test off (1),
      --   b7-6 dificultad media (10)
      dsw1_reg  <= x"B0";            -- (Pengo lo sobrescribe con DIP B del menu)
      -- DSW2 de Pengo (0x9000) = 0xCC: 1 moneda 1 credito en A y en B
      -- DIP de Pac-Man (0x5080) = 0xC9: 3 vidas, bonus a 10000, 1 moneda
      -- Los DIP los escribe el menu (pantalla de configuracion) antes de lanzar el juego:
      --   Pac-Man/Ms. Pac-Man: DIP A = 0x5080; Pengo: A = DSW2 (0x9000), B = DSW1 (0x9040);
      --   Galaxian: A = DSW0 (0x7000), B(7:6) = coinage (IN1).
      dipsw_reg <= cfg_dip_a;
      if (machine = "11") and (gal_mc = '1') then dipsw_reg <= x"00"; end if;   -- Moon Cresta: 1 moneda/1 credito
      if (machine = "10") then
        dsw1_reg <= cfg_dip_b;
      end if;
    end if;
  end process;

 -- p_flash : process
--  begin
--    wait until rising_edge(clk);
 --   O_STRATAFLASH_CE_L <= '1';
 --   O_STRATAFLASH_OE_L <= '1';
 --   O_STRATAFLASH_WE_L <= '1';
 --   O_STRATAFLASH_BYTE <= '0';

 --   O_STRATAFLASH_ADDR(23 downto  0) <= (others => '0');
 --   B_STRATAFLASH_DATA <= (others => 'Z');
 -- end process;


end RTL;
