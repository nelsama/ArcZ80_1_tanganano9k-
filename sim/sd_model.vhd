--
-- Modelo de tarjeta SD en modo SPI (solo simulacion). Atiende lo que usa el
-- menu: CMD0, CMD8, CMD55/ACMD41, CMD58 (SDHC) y CMD17 (lectura de un
-- sector). Los datos salen de un fichero binario (imagen de disco).
-- SPI modo 0: se muestrea MOSI en el flanco de subida de SCLK y MISO cambia
-- en el de bajada.
--
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity sd_model is
  generic (IMG_FILE : string := "build/sd.img");
  port (
    cs_n, sclk, mosi : in  std_logic;
    miso             : out std_logic
  );
end;

architecture sim of sd_model is
  type img_t is array (natural range <>) of std_logic_vector(7 downto 0);
  type bin_t is file of character;

  impure function load return img_t is
    file f : bin_t;
    variable c : character;
    variable m : img_t(0 to 1024 * 1024 - 1) := (others => x"FF");
    variable i : integer := 0;
  begin
    file_open(f, IMG_FILE, read_mode);
    while not endfile(f) loop
      read(f, c);
      m(i) := std_logic_vector(to_unsigned(character'pos(c), 8));
      i := i + 1;
    end loop;
    file_close(f);
    report "SD: imagen " & IMG_FILE & ", " & integer'image(i) & " bytes";
    return m;
  end function;

begin
  process(sclk, cs_n)
    variable img     : img_t(0 to 1024 * 1024 - 1) := load;
    variable rxs     : std_logic_vector(7 downto 0) := x"00";
    variable nbits   : integer := 0;
    variable cmd     : std_logic_vector(7 downto 0);
    variable arg     : std_logic_vector(31 downto 0);
    variable argb    : integer := -1;       -- bytes de comando recibidos (-1 = ninguno)
    variable q       : img_t(0 to 600) := (others => x"FF");
    variable qn, qi  : integer := 0;
    variable tx      : std_logic_vector(7 downto 0) := x"FF";
    variable acmd    : boolean := false;
    variable acnt    : integer := 0;
    variable lba     : integer;
    variable b       : std_logic_vector(7 downto 0);

    procedure start_resp(r1 : std_logic_vector(7 downto 0)) is
    begin
      q(0) := r1; qn := 1; qi := 0;
    end procedure;

    procedure byte_done(v : std_logic_vector(7 downto 0)) is
    begin
      if argb < 0 then
        if v(7 downto 6) = "01" then
          cmd := v; argb := 0;
        end if;
      elsif argb < 4 then
        arg(31 - 8 * argb downto 24 - 8 * argb) := v;
        argb := argb + 1;
      elsif argb = 4 then
        argb := -1;                         -- CRC: ejecuta el comando
        case to_integer(unsigned(cmd(5 downto 0))) is
          when 0  => start_resp(x"01"); acmd := false;
          when 8  => start_resp(x"01"); q(1) := x"00"; q(2) := x"00"; q(3) := x"01"; q(4) := x"AA"; qn := 5;
          when 55 => start_resp(x"01"); acmd := true;
          when 41 =>
            if acmd then
              acnt := acnt + 1;
              if acnt < 3 then start_resp(x"01"); else start_resp(x"00"); end if;
            else start_resp(x"05"); end if;
            acmd := false;
          when 58 => start_resp(x"00"); q(1) := x"C0"; q(2) := x"FF"; q(3) := x"80"; q(4) := x"00"; qn := 5;
          when 17 =>
            lba := to_integer(unsigned(arg));
            start_resp(x"00");
            q(1) := x"FE";
            for k in 0 to 511 loop q(2 + k) := img(lba * 512 + k); end loop;
            q(514) := x"FF"; q(515) := x"FF";
            qn := 516;
          when others => start_resp(x"04");
        end case;
      end if;
    end procedure;
  begin
    if cs_n = '1' then
      nbits := 0; argb := -1; qn := 0; qi := 0; tx := x"FF";
      miso <= '1';
    elsif rising_edge(sclk) then
      rxs := rxs(6 downto 0) & mosi;
      nbits := nbits + 1;
      if nbits = 8 then
        nbits := 0;
        byte_done(rxs);
        if qi < qn then tx := q(qi); qi := qi + 1; else tx := x"FF"; end if;
      end if;
    elsif falling_edge(sclk) then
      miso <= tx(7 - nbits);
    end if;
  end process;
end;
