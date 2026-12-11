--
-- RAMs de graficos y PROMs (sustituyen a las ROMs fijas de cada juego).
-- Las llena el menu desde la SD (arc_menu_io, bus ld_*), en el dominio de
-- WCLK (clk del core); se leen en el dominio de CLK (clk_pix en el
-- renderizador, clk del core en el audio). Mientras se juega no se
-- escriben, asi que no hace falta sincronizar.
--
-- Mismos nombres y puertos de lectura que las ROMs de Pengo: ARC_ROM_TILE,
-- ARC_ROM_SPR (8 KB: 2 bancos de 4 KB), ARC_ROM_LUT (256 B), ARC_ROM_PAL
-- (32 B), ARC_ROM_WAVE (256 B).
--
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity ARC_ROM_TILE is
  port (
    CLK   : in  std_logic;
    ENA   : in  std_logic := '1';
    ADDR  : in  std_logic_vector(12 downto 0);
    DATA  : out std_logic_vector(7 downto 0);
    WCLK  : in  std_logic := '0';
    WE    : in  std_logic := '0';
    WADDR : in  std_logic_vector(12 downto 0) := (others => '0');
    WDATA : in  std_logic_vector(7 downto 0) := (others => '0')
  );
end;
architecture RTL of ARC_ROM_TILE is
  type ram_t is array (0 to 8191) of std_logic_vector(7 downto 0);
  signal ram : ram_t := (others => (others => '0'));
begin
  process(WCLK) begin
    if rising_edge(WCLK) then
      if WE = '1' then ram(to_integer(unsigned(WADDR))) <= WDATA; end if;
    end if;
  end process;
  process(CLK) begin
    if rising_edge(CLK) then
      DATA <= ram(to_integer(unsigned(ADDR)));
    end if;
  end process;
end;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity ARC_ROM_SPR is
  port (
    CLK   : in  std_logic;
    ENA   : in  std_logic := '1';
    ADDR  : in  std_logic_vector(12 downto 0);
    DATA  : out std_logic_vector(7 downto 0);
    WCLK  : in  std_logic := '0';
    WE    : in  std_logic := '0';
    WADDR : in  std_logic_vector(12 downto 0) := (others => '0');
    WDATA : in  std_logic_vector(7 downto 0) := (others => '0')
  );
end;
architecture RTL of ARC_ROM_SPR is
  type ram_t is array (0 to 8191) of std_logic_vector(7 downto 0);
  signal ram : ram_t := (others => (others => '0'));
begin
  process(WCLK) begin
    if rising_edge(WCLK) then
      if WE = '1' then ram(to_integer(unsigned(WADDR))) <= WDATA; end if;
    end if;
  end process;
  process(CLK) begin
    if rising_edge(CLK) then
      DATA <= ram(to_integer(unsigned(ADDR)));
    end if;
  end process;
end;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- lookup de color (4A de Pac-Man / pr1634 de Pengo), lectura asincrona
entity ARC_ROM_LUT is
  port (
    ADDR  : in  std_logic_vector(7 downto 0);
    DATA  : out std_logic_vector(7 downto 0);
    WCLK  : in  std_logic := '0';
    WE    : in  std_logic := '0';
    WADDR : in  std_logic_vector(7 downto 0) := (others => '0');
    WDATA : in  std_logic_vector(7 downto 0) := (others => '0')
  );
end;
architecture RTL of ARC_ROM_LUT is
  -- 5 bits: el bit 4 elige la mitad de la paleta (Galaxian, 8 grupos de 4 colores)
  type ram_t is array (0 to 255) of std_logic_vector(4 downto 0);
  signal ram : ram_t := (others => (others => '0'));
begin
  process(WCLK) begin
    if rising_edge(WCLK) then
      if WE = '1' then ram(to_integer(unsigned(WADDR))) <= WDATA(4 downto 0); end if;
    end if;
  end process;
  DATA <= "000" & ram(to_integer(unsigned(ADDR)));
end;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- paleta (7F de Pac-Man / pr1633 de Pengo), lectura asincrona
entity ARC_ROM_PAL is
  port (
    ADDR  : in  std_logic_vector(4 downto 0);
    DATA  : out std_logic_vector(7 downto 0);
    WCLK  : in  std_logic := '0';
    WE    : in  std_logic := '0';
    WADDR : in  std_logic_vector(4 downto 0) := (others => '0');
    WDATA : in  std_logic_vector(7 downto 0) := (others => '0')
  );
end;
architecture RTL of ARC_ROM_PAL is
  type ram_t is array (0 to 31) of std_logic_vector(7 downto 0);
  signal ram : ram_t := (others => (others => '0'));
begin
  process(WCLK) begin
    if rising_edge(WCLK) then
      if WE = '1' then ram(to_integer(unsigned(WADDR))) <= WDATA; end if;
    end if;
  end process;
  DATA <= ram(to_integer(unsigned(ADDR)));
end;

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

-- ondas del WSG (1M de Pac-Man / pr1635 de Pengo)
entity ARC_ROM_WAVE is
  port (
    CLK   : in  std_logic;
    ENA   : in  std_logic := '1';
    ADDR  : in  std_logic_vector(8 downto 0);
    DATA  : out std_logic_vector(7 downto 0);
    WCLK  : in  std_logic := '0';
    WE    : in  std_logic := '0';
    WADDR : in  std_logic_vector(7 downto 0) := (others => '0');
    WDATA : in  std_logic_vector(7 downto 0) := (others => '0')
  );
end;
architecture RTL of ARC_ROM_WAVE is
  type ram_t is array (0 to 255) of std_logic_vector(3 downto 0);
  signal ram : ram_t := (others => (others => '0'));
begin
  process(WCLK) begin
    if rising_edge(WCLK) then
      if WE = '1' then ram(to_integer(unsigned(WADDR))) <= WDATA(3 downto 0); end if;
    end if;
  end process;
  process(CLK) begin
    if rising_edge(CLK) then
      if ENA = '1' then
        DATA <= "0000" & ram(to_integer(unsigned(ADDR(7 downto 0))));
      end if;
    end if;
  end process;
end;
