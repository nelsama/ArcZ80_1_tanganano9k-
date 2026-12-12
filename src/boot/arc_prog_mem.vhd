--
-- Memoria de programa de la placa: 64 KB en la PSRAM integrada.
--
-- Derivada de pengo_prog_mem (validada en la placa, 0 estados de espera),
-- pero sin flash: la imagen la escribe el menu desde la SD, palabra a
-- palabra, por el puerto de escritura (pw_t / pw_a / pw_d).
--
--   - psram_controller (zf3) a clk_mem = 47,25 MHz;
--   - puerto de escritura: un cambio de pw_t pide escribir la palabra
--     pw_d en la direccion de byte pw_a. clk y clk_mem son sincronos (1:2),
--     asi que basta con muestrear pw_t dos veces;
--   - puerto de lectura del Z80, con una cache de una palabra por vista.
--
-- Imagen (la genera tools/mkarc.py): direccion de byte rom_a(15:0) dentro
-- de los 64 KB; el core la calcula segun la maquina (ver arc.vhd):
--   Pengo:  {M1_n, A14..A0}    (vista de opcodes y vista de datos)
--   Pac-Man / Ms. Pac-Man: {1, A15, A13..A0}
-- rom_view elige la entrada de la cache (M1_n en Pengo, '1' en Pac-Man).
--
-- rom_sel (combinacional, del core) = "la CPU esta direccionando la ROM de
-- programa" (fuera de refresco). La lectura se lanza en cuanto cambian
-- {rom_view, rom_a}, sin esperar a MREQ/RD. rom_hit/rom_data son
-- combinacionales sobre la direccion actual; el core los registra con ENA_6.
--

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity arc_prog_mem is
  generic (
    FREQ       : integer := 49500000
  );
  port (
    clk_mem         : in    std_logic;
    clk_mem_p       : in    std_logic;
    resetn          : in    std_logic;   -- asincrono; se sincroniza aqui

    -- lado del core (dominio de clk_core, sincrono con clk_mem)
    rom_sel         : in    std_logic;
    rom_view        : in    std_logic;
    rom_a           : in    std_logic_vector(15 downto 0);
    rom_hit         : out   std_logic;
    rom_data        : out   std_logic_vector(7 downto 0);

    -- lectura de graficos para el renderizador (dominio de clk_pix, asincrono: toggles)
    gfx_req         : in    std_logic;
    gfx_a           : in    std_logic_vector(21 downto 0);   -- direccion de byte (par), estable mientras se atiende
    gfx_ack         : out   std_logic;
    gfx_d           : out   std_logic_vector(15 downto 0);

    -- puerto de escritura (lo maneja el menu)
    pw_t            : in    std_logic;
    pw_a            : in    std_logic_vector(21 downto 0);
    pw_d            : in    std_logic_vector(15 downto 0);
    ready           : out   std_logic;   -- controlador inicializado
    wbusy           : out   std_logic;   -- escritura pendiente

    -- PSRAM integrada
    O_psram_ck      : out   std_logic_vector(1 downto 0);
    O_psram_ck_n    : out   std_logic_vector(1 downto 0);
    IO_psram_rwds   : inout std_logic_vector(1 downto 0);
    IO_psram_dq     : inout std_logic_vector(15 downto 0);
    O_psram_reset_n : out   std_logic_vector(1 downto 0);
    O_psram_cs_n    : out   std_logic_vector(1 downto 0)
  );
end entity;

architecture rtl of arc_prog_mem is

  signal rst_sr   : std_logic_vector(3 downto 0) := (others => '0');
  signal rstn     : std_logic := '0';

  -- controlador
  signal mem_rd, mem_wr : std_logic := '0';
  signal mem_addr       : std_logic_vector(21 downto 0);
  signal mem_din        : std_logic_vector(15 downto 0);
  signal mem_dout       : std_logic_vector(15 downto 0);
  signal mem_busy       : std_logic;

  -- arranque: el controlador necesita unos ciclos antes de que busy sea fiable
  signal init_cnt : unsigned(6 downto 0) := (others => '0');
  signal ready_r  : std_logic := '0';

  -- puerto de escritura
  signal wt_s     : std_logic_vector(2 downto 0) := (others => '0');
  signal w_pend   : std_logic := '0';
  signal w_busy   : std_logic := '0';
  signal w_cyc    : unsigned(1 downto 0) := (others => '0');
  signal w_addr   : std_logic_vector(21 downto 0) := (others => '0');
  signal w_din    : std_logic_vector(15 downto 0) := (others => '0');

  -- peticion registrada desde el core
  signal k_v      : std_logic := '0';
  signal k_view   : std_logic := '1';
  signal k_a      : std_logic_vector(15 downto 1) := (others => '0');

  -- cache: indice 0 = vista 0, 1 = vista 1
  type a_t is array (0 to 1) of std_logic_vector(15 downto 1);
  type w_t is array (0 to 1) of std_logic_vector(15 downto 0);
  signal e_v      : std_logic_vector(0 to 1) := (others => '0');
  signal e_a      : a_t := (others => (others => '0'));
  signal e_w      : w_t := (others => (others => '0'));

  -- lectura en curso
  signal p_busy   : std_logic := '0';
  signal p_rd     : std_logic := '0';
  signal p_view   : std_logic := '1';
  signal p_a      : std_logic_vector(15 downto 1) := (others => '0');
  signal p_cyc    : unsigned(1 downto 0) := (others => '0');
  signal k_hit    : std_logic;

  -- lectura de graficos (la CPU tiene prioridad; un acceso en curso no se interrumpe)
  signal gq_s     : std_logic_vector(2 downto 0) := (others => '0');
  signal g_pend   : std_logic := '0';
  signal g_a      : std_logic_vector(21 downto 1) := (others => '0');
  signal p_gfx    : std_logic := '0';
  signal g_ack_r  : std_logic := '0';
  signal g_d_r    : std_logic_vector(15 downto 0) := (others => '0');
  attribute syn_preserve : boolean;
  attribute syn_preserve of gq_s : signal is true;

  function idx(m1 : std_logic) return integer is
  begin
    if m1 = '0' then return 0; else return 1; end if;
  end function;

begin

  process(clk_mem)
  begin
    if rising_edge(clk_mem) then
      rst_sr <= rst_sr(2 downto 0) & resetn;
      rstn   <= rst_sr(3);
    end if;
  end process;

  O_psram_reset_n <= (others => rstn);
  O_psram_ck_n    <= (others => '0');

  u_ctrl : entity work.psram_controller
    generic map (FREQ => FREQ, LATENCY => 3)
    port map (
      clk           => clk_mem,
      clk_p         => clk_mem_p,
      resetn        => rstn,
      read          => mem_rd,
      write         => mem_wr,
      addr          => mem_addr,
      din           => mem_din,
      byte_write    => '0',
      dout          => mem_dout,
      busy          => mem_busy,
      O_psram_ck    => O_psram_ck,
      IO_psram_rwds => IO_psram_rwds,
      IO_psram_dq   => IO_psram_dq,
      O_psram_cs_n  => O_psram_cs_n
    );

  mem_addr <= w_addr when w_busy = '1' else
              g_a & '0' when p_gfx = '1' else
              "000000" & p_a & '0';
  gfx_ack  <= g_ack_r;
  gfx_d    <= g_d_r;
  mem_din  <= w_din;
  ready    <= ready_r;
  wbusy    <= w_pend or w_busy;

  k_hit <= '1' when e_v(idx(k_view)) = '1' and e_a(idx(k_view)) = k_a else '0';

  process(clk_mem)
  begin
    if rising_edge(clk_mem) then
      mem_rd <= '0';
      mem_wr <= '0';

      -- peticion actual del core
      k_view <= rom_view;
      k_a    <= rom_a(15 downto 1);
      k_v    <= rom_sel;

      -- peticion de graficos: toggle asincrono -> sincroniza (3 etapas) y la anota
      gq_s <= gq_s(1 downto 0) & gfx_req;
      if gq_s(2) /= gq_s(1) then
        g_pend <= '1';
        g_a    <= gfx_a(21 downto 1);
      end if;

      -- sincroniza pw_t (relojes sincronos) y detecta el cambio
      wt_s <= wt_s(1 downto 0) & pw_t;
      if wt_s(2) /= wt_s(1) then
        w_pend <= '1';
        w_addr <= pw_a;
        w_din  <= pw_d;
      end if;

      if rstn = '0' then
        ready_r <= '0';
        init_cnt <= (others => '0');
        e_v     <= (others => '0');
        p_busy  <= '0';
        p_gfx   <= '0';
        g_pend  <= '0';
        -- una peticion de graficos hecha durante el reset (o a medias) se da por atendida: el renderizador
        -- no se queda esperando para siempre (los dos lados vuelven a tener la misma paridad)
        g_ack_r <= gq_s(2);
        w_pend  <= '0';
        w_busy  <= '0';
        wt_s    <= (others => pw_t);
      elsif ready_r = '0' then
        if init_cnt /= 127 then
          init_cnt <= init_cnt + 1;
        elsif mem_busy = '0' then
          ready_r <= '1';
        end if;
      elsif w_busy = '1' then
        -- escritura en curso: busy no es fiable hasta 2 ciclos despues
        if w_cyc /= 3 then
          w_cyc <= w_cyc + 1;
        end if;
        if w_cyc >= 1 and mem_busy = '0' then
          w_busy <= '0';
        end if;
      elsif p_busy = '0' and w_pend = '1' then
        mem_wr  <= '1';
        w_pend  <= '0';
        w_busy  <= '1';
        w_cyc   <= (others => '0');
        e_v     <= (others => '0');   -- la imagen cambia: cache invalida
      elsif p_busy = '0' then
        if k_v = '1' and k_hit = '0' then
          mem_rd <= '1';
          p_view <= k_view;
          p_a    <= k_a;
          p_gfx  <= '0';
          p_cyc  <= (others => '0');
          p_busy <= '1';
        elsif g_pend = '1' then
          mem_rd <= '1';
          p_gfx  <= '1';
          g_pend <= '0';
          p_cyc  <= (others => '0');
          p_busy <= '1';
        end if;
      else
        if p_cyc /= 3 then
          p_cyc <= p_cyc + 1;
        end if;
        if p_cyc >= 1 and mem_busy = '0' then
          if p_gfx = '1' then
            g_d_r   <= mem_dout;
            g_ack_r <= not g_ack_r;
            p_gfx   <= '0';
          else
            e_v(idx(p_view)) <= '1';
            e_a(idx(p_view)) <= p_a;
            e_w(idx(p_view)) <= mem_dout;
          end if;
          p_busy           <= '0';
        end if;
      end if;
    end if;
  end process;

  -- Respuesta al core (combinacional; el core la registra con ENA_6)
  process(rom_a, rom_view, e_v, e_a, e_w)
    variable i : integer;
  begin
    i := idx(rom_view);
    if e_v(i) = '1' and e_a(i) = rom_a(15 downto 1) then
      rom_hit <= '1';
    else
      rom_hit <= '0';
    end if;
    if rom_a(0) = '1' then
      rom_data <= e_w(i)(15 downto 8);
    else
      rom_data <= e_w(i)(7 downto 0);
    end if;
  end process;

end architecture;
