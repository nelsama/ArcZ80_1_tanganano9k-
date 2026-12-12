--
-- Modelo de comportamiento del controlador de PSRAM (solo simulacion).
--
-- Sustituye a psram_controller (zf3) con la MISMA entidad y los mismos
-- puertos: se compila este fichero en lugar del real. No modela los pines
-- de la HyperRAM, solo la interfaz read/write/busy/dout y su temporizacion
-- en ciclos de clk, tal y como la describe el autor del controlador:
--
--   - tras resetn = 1, busy = 1 durante ~160 us (INIT + CONFIG);
--   - en IDLE (busy = 0), un pulso de read o write se acepta en el flanco;
--     busy sube en el ciclo siguiente;
--   - la operacion termina RD_1X/WR_1X ciclos despues de aceptarla, o
--     RD_2X/WR_2X si toca latencia doble (refresco interno). En ese mismo
--     flanco se actualiza dout (lectura) y busy vuelve a 0;
--   - valores por defecto: los MEDIDOS en la placa a 47,25 MHz (psram_test,
--     2026-11-20): la prueba vio lectura 13/16 y escritura <= 10 ciclos,
--     que incluyen 2 ciclos de su propio protocolo -> 11/14 y 5/8 aqui
--     (la escritura 1x no se midio; se supone 3 menos que la 2x);
--   - la latencia doble se elige con un LFSR: 1 de cada RATE_2X accesos
--     en promedio (0 = nunca). El chip real: ~0,05 %; aqui se exagera.
--
-- Memoria: 2^ABITS bytes (direccion de byte; palabra = addr(ABITS-1..1)).
-- INIT_FILE: binario que se carga desde la direccion 0 (vacio = ceros).
-- FAULT_WORD: indice de palabra cuya lectura se corrompe (para probar la
-- deteccion de errores); -1 = ninguna. Tambien se puede fijar desde el
-- testbench con la senal global psram_fault_word (paquete de abajo), ya que
-- -g de GHDL solo alcanza a los generics del nivel superior.
--

library ieee;
  use ieee.std_logic_1164.all;

package psram_model_pkg is
  signal psram_fault_word : integer := -1;
  signal psram_dump       : std_logic := '0';    -- '1' = vuelca la memoria a build/psram_dump.bin
end package;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.psram_model_pkg.all;

entity psram_controller is
  generic (
    FREQ       : integer := 47250000;
    LATENCY    : integer := 3;
    RD_1X      : integer := 11;
    RD_2X      : integer := 14;
    WR_1X      : integer := 5;
    WR_2X      : integer := 8;
    RATE_2X    : integer := 64;
    ABITS      : integer := 19;
    INIT_FILE  : string  := "";
    FAULT_WORD : integer := -1
  );
  port (
    clk           : in    std_logic;
    clk_p         : in    std_logic;
    resetn        : in    std_logic;
    read          : in    std_logic;
    write         : in    std_logic;
    addr          : in    std_logic_vector(21 downto 0);
    din           : in    std_logic_vector(15 downto 0);
    byte_write    : in    std_logic;
    dout          : out   std_logic_vector(15 downto 0);
    busy          : out   std_logic;
    O_psram_ck    : out   std_logic_vector(1 downto 0);
    IO_psram_rwds : inout std_logic_vector(1 downto 0);
    IO_psram_dq   : inout std_logic_vector(15 downto 0);
    O_psram_cs_n  : out   std_logic_vector(1 downto 0)
  );
end entity;

architecture sim of psram_controller is

  constant NWORDS    : integer := 2 ** (ABITS - 1);
  constant INIT_TIME : integer := FREQ / 1000 * 160 / 1000 + 6;

  type mem_t is array (0 to NWORDS - 1) of std_logic_vector(15 downto 0);

  impure function load_mem return mem_t is
    type char_file_t is file of character;
    file f      : char_file_t;
    variable m  : mem_t := (others => (others => '0'));
    variable c  : character;
    variable i  : integer := 0;
    variable st : file_open_status;
  begin
    -- sin INIT_FILE se intenta build/psram_init.bin (lo deja sim/run_arc.sh
    -- para arrancar un juego directamente); si no existe, ceros
    if INIT_FILE'length = 0 then
      file_open(st, f, "build/psram_init.bin", read_mode);
      if st /= open_ok then
        return m;
      end if;
    else
      file_open(st, f, INIT_FILE, read_mode);
      assert st = open_ok
        report "psram_model: no se puede abrir " & INIT_FILE severity failure;
    end if;
    while not endfile(f) and i < 2 * NWORDS loop
      read(f, c);
      if i mod 2 = 0 then
        m(i / 2)(7 downto 0) := std_logic_vector(to_unsigned(character'pos(c), 8));
      else
        m(i / 2)(15 downto 8) := std_logic_vector(to_unsigned(character'pos(c), 8));
      end if;
      i := i + 1;
    end loop;
    file_close(f);
    report "psram_model: " & integer'image(i) & " bytes cargados de " & INIT_FILE;
    return m;
  end function;

  procedure dump_mem (m : in mem_t) is
    type char_o_t is file of character;
    file fo : char_o_t;
  begin
    file_open(fo, "build/psram_dump.bin", write_mode);
    for i in 0 to NWORDS - 1 loop
      write(fo, character'val(to_integer(unsigned(m(i)(7 downto 0)))));
      write(fo, character'val(to_integer(unsigned(m(i)(15 downto 8)))));
    end loop;
    file_close(fo);
  end procedure;

  type st_t is (INIT_ST, IDLE_ST, READ_ST, WRITE_ST);

begin

  O_psram_ck    <= (others => '0');
  O_psram_cs_n  <= (others => '1');
  IO_psram_rwds <= (others => 'Z');
  IO_psram_dq   <= (others => 'Z');

  process(clk)
    variable mem   : mem_t := load_mem;
    variable st    : st_t := INIT_ST;
    variable cnt   : integer := 0;
    variable lim   : integer := 0;
    variable w     : integer;
    variable a     : std_logic_vector(21 downto 0);
    variable d     : std_logic_vector(15 downto 0);
    variable bw    : std_logic;
    variable lfsr  : unsigned(15 downto 0) := x"ACE1";
    variable slow  : boolean;
    variable dreg  : std_logic_vector(15 downto 0) := (others => '0');
    variable dumped : boolean := false;
  begin
    if rising_edge(clk) then
      if psram_dump = '1' and not dumped then
        dumped := true;
        dump_mem(mem);
        report "psram_model: memoria volcada";
      end if;
      if resetn = '0' then
        st  := INIT_ST;
        cnt := 0;
      else
        case st is
          when INIT_ST =>
            cnt := cnt + 1;
            if cnt >= INIT_TIME then
              st := IDLE_ST;
            end if;

          when IDLE_ST =>
            if read = '1' or write = '1' then
              a  := addr;
              d  := din;
              bw := byte_write;
              lfsr := lfsr(14 downto 0) & (lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10));
              slow := RATE_2X > 0 and (to_integer(lfsr) mod RATE_2X) = 0;
              cnt := 0;
              if write = '1' then
                st := WRITE_ST;
                if slow then lim := WR_2X; else lim := WR_1X; end if;
              else
                st := READ_ST;
                if slow then lim := RD_2X; else lim := RD_1X; end if;
              end if;
            end if;

          when READ_ST | WRITE_ST =>
            cnt := cnt + 1;
            if cnt >= lim then
              w := to_integer(unsigned(a(ABITS - 1 downto 1)));
              if st = WRITE_ST then
                if bw = '0' then
                  mem(w) := d;
                elsif a(0) = '1' then
                  mem(w)(15 downto 8) := d(15 downto 8);
                else
                  mem(w)(7 downto 0) := d(7 downto 0);
                end if;
              else
                dreg := mem(w);
                if w = FAULT_WORD or w = psram_fault_word then
                  dreg := dreg xor x"0100";
                end if;
              end if;
              st := IDLE_ST;
            end if;
        end case;
      end if;

      if st = IDLE_ST then
        busy <= '0';
      else
        busy <= '1';
      end if;
      dout <= dreg;
    end if;
  end process;

end architecture;
