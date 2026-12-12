--
-- arc_menu_io.vhd : perifericos del menu (maquina 0): SD por SPI y cargador
-- de juegos. Idea y motor SPI tomados de cart.vhd del proyecto PC Engine.
--
-- Puertos en la ventana del Z80 0xC000-0xC00F (solo en la maquina del menu):
--   0 W envia un byte por SPI            R ultimo byte recibido (completo)
--   1 W bit 0 = CS (1 = sin seleccionar), bit 1 = reloj rapido
--     R bit 7 = SPI o DMA ocupado, bit 6 = PSRAM lista, bit 5 = escritura
--       a PSRAM pendiente
--   2 W direccion de destino (byte), parte baja      3 W parte alta
--   4 W destino de la DMA y de las escrituras directas:
--       0 PSRAM (programa y graficos de tiles/sprites; ver E)
--       3 PROMs (0-255 lookup, 256-511 ondas, 512-543 paleta)
--       (1 y 2 ya no se usan: los graficos van a la PSRAM)
--   5 W copia 512 bytes de la SD al destino (la direccion avanza)
--   6 W lanza la maquina din(1:0) (1 = Pac-Man/Ms. Pac-Man, 2 = Pengo)
--   7 W escribe din en el destino (PSRAM o PROMs) y avanza la direccion
--   E W pagina de la PSRAM (bits 21:16 de la direccion de byte): 0 programa (64 KB),
--       1 tiles por columna, 2 tiles por fila, 3 sprites por columna, 4 sprites por fila
--   A R ultimo byte recibido (completo) y envia otro 0xFF (lectura en rafaga)
--   8 W modo de imagen (1:0)   9 W DIP A   C W DIP B   D W varios (1:0 = volumen)
--   B R botones (activos en alto): 0 arriba, 1 abajo, 2 izquierda,
--       3 derecha, 4 fuego, 5 start 1, 6 start 2, 7 moneda
--
-- Destino 0 (PSRAM): las palabras se forman con dos bytes consecutivos
-- (primero el par) y se piden con un cambio de pw_t.
--
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity arc_menu_io is
  port (
    clk        : in  std_logic;
    reset      : in  std_logic;
    sel        : in  std_logic;                      -- ventana seleccionada
    wr, rd     : in  std_logic;                      -- niveles (activos en alto)
    a          : in  std_logic_vector(3 downto 0);
    din        : in  std_logic_vector(7 downto 0);
    dout       : out std_logic_vector(7 downto 0);
    pads       : in  std_logic_vector(7 downto 0);
    -- bus de carga de RAMs de graficos / PROMs
    ld_we      : out std_logic;
    ld_tgt     : out std_logic_vector(1 downto 0);
    ld_a       : out std_logic_vector(15 downto 0);
    ld_d       : out std_logic_vector(7 downto 0);
    -- escritura de palabra a la PSRAM
    pw_t       : out std_logic;
    pw_a       : out std_logic_vector(21 downto 0);
    pw_d       : out std_logic_vector(15 downto 0);
    pw_ready   : in  std_logic;
    pw_busy    : in  std_logic;
    -- lanzar un juego
    launch     : out std_logic;
    launch_m   : out std_logic_vector(2 downto 0);
    -- configuracion (la escribe el menu; persiste mientras no haya reset)
    cfg_disp   : out std_logic_vector(1 downto 0);
    cfg_dip_a  : out std_logic_vector(7 downto 0);
    cfg_dip_b  : out std_logic_vector(7 downto 0);
    cfg_misc   : out std_logic_vector(7 downto 0);
    -- SD (modo SPI)
    sd_sck, sd_cmd, sd_cs : out std_logic;
    sd_dat0    : in  std_logic
  );
end entity;

architecture rtl of arc_menu_io is
  signal wr_q, rd_q, wr_p, rd_p : std_logic := '0';
  signal csn, fast, go, dma, t : std_logic := '0';
  signal tx, lo, rx : std_logic_vector(7 downto 0) := x"FF";
  signal da   : unsigned(15 downto 0) := (others => '0');
  signal tgt  : std_logic_vector(1 downto 0) := "00";
  signal pg   : std_logic_vector(5 downto 0) := (others => '0');
  signal dcnt : unsigned(8 downto 0) := (others => '0');
  signal sr   : std_logic_vector(7 downto 0) := x"FF";
  signal div  : unsigned(4 downto 0) := (others => '0');
  signal n    : unsigned(2 downto 0) := "000";
  signal busy, done, sck, bitin, tick, miso_s : std_logic := '0';
  signal we_r : std_logic := '0';
  signal csn_r : std_logic := '1';
  signal c_disp : std_logic_vector(1 downto 0) := "00";
  signal c_a    : std_logic_vector(7 downto 0) := x"C9";
  signal c_b    : std_logic_vector(7 downto 0) := x"B0";
  signal c_m    : std_logic_vector(7 downto 0) := x"00";
begin
  cfg_disp <= c_disp; cfg_dip_a <= c_a; cfg_dip_b <= c_b; cfg_misc <= c_m;
  -- flancos de las senales de bus (duran varios ciclos de clk)
  process(clk)
  begin
    if rising_edge(clk) then
      wr_q <= sel and wr;
      rd_q <= sel and rd;
      miso_s <= sd_dat0;
    end if;
  end process;
  wr_p <= (sel and wr) and not wr_q;
  rd_p <= (sel and rd) and not rd_q;

  process(clk)
    variable w : std_logic;
  begin
    if rising_edge(clk) then
      go <= '0'; launch <= '0'; we_r <= '0';
      if wr_p = '1' then
        case a is
          when x"0" => tx <= din; go <= '1';
          when x"1" => csn <= din(0); fast <= din(1);
          when x"2" => da(7 downto 0)  <= unsigned(din);
          when x"3" => da(15 downto 8) <= unsigned(din);
          when x"4" => tgt <= din(1 downto 0);
          when x"5" => dma <= '1'; dcnt <= (others => '0'); tx <= x"FF"; go <= '1';
          when x"6" => launch <= '1'; launch_m <= din(2 downto 0);
          when x"7" =>
            if tgt = "00" then
              if da(0) = '0' then lo <= din;
              else
                pw_a <= pg & std_logic_vector(da(15 downto 1)) & '0';
                pw_d <= din & lo;
                t <= not t;
              end if;
            else
              ld_d <= din; ld_a <= std_logic_vector(da); ld_tgt <= tgt;
              we_r <= '1';
            end if;
            da <= da + 1;
          when x"E" => pg <= din(5 downto 0);
          when x"8" => c_disp <= din(1 downto 0);
          when x"9" => c_a <= din;
          when x"C" => c_b <= din;
          when x"D" => c_m <= din;
          when others => null;
        end case;
      end if;
      if rd_p = '1' and a = x"A" then tx <= x"FF"; go <= '1'; end if;
      if dma = '1' and done = '1' then
        dcnt <= dcnt + 1;
        if tgt = "00" then
          if dcnt(0) = '0' then lo <= rx;
          else
            pw_a <= pg & std_logic_vector(da);
            pw_d <= rx & lo;
            t <= not t;
            da <= da + 2;
          end if;
        else
          ld_d <= rx; ld_a <= std_logic_vector(da); ld_tgt <= tgt;
          we_r <= '1'; da <= da + 1;
        end if;
        if dcnt = 511 then dma <= '0'; else go <= '1'; end if;
      end if;
      if reset = '1' then csn <= '1'; fast <= '0'; dma <= '0'; pg <= (others => '0'); end if;
    end if;
  end process;
  ld_we <= we_r;
  pw_t  <= t;

  dout <= (busy or go or dma) & pw_ready & pw_busy & "00000" when a = x"1" else
          pads when a = x"B" else rx;

  sd_cs  <= csn;
  sd_sck <= sck;
  sd_cmd <= sr(7) when busy = '1' else '1';
  tick <= div(0) when fast = '1' else '1' when div = 31 else '0';
  process(clk)
  begin
    if rising_edge(clk) then
      done <= '0';
      if busy = '0' then
        sck <= '0'; div <= (others => '0'); n <= "000";
        if go = '1' then busy <= '1'; sr <= tx; end if;
      elsif tick = '1' then
        div <= (others => '0');
        sck <= not sck;
        if sck = '0' then bitin <= miso_s;             -- flanco de subida
        else
          sr <= sr(6 downto 0) & bitin;
          n <= n + 1;
          if n = 7 then
            busy <= '0'; done <= '1';
            rx <= sr(6 downto 0) & bitin;     -- ultimo byte completo
          end if;
        end if;
      else
        div <= div + 1;
      end if;
    end if;
  end process;
end architecture;
