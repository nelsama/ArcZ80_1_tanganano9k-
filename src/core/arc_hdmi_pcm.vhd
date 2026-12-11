-- Muestra de 8 bits sin signo del WSG -> 16 bits offset-binary para hdmi_audio.
-- El WSG saca sus 3 voces multiplexadas en el tiempo (el original las suma con un
-- filtro RC analogico). Aqui se filtran con 3 polos de ~15 kHz a 23,6 MHz antes de
-- que hdmi_audio las muestree a 48 kHz; con un solo polo quedaba el rizado de la
-- multiplexacion (~100-300 kHz) y se plegaba a un tono agudo constante.
-- Despues se quita la componente continua (el silencio del WSG no es el punto
-- medio) con un seguidor de un polo (~60 Hz) y se satura a 16 bits.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity arc_hdmi_pcm is
  port (
    clk   : in  std_logic;
    audio : in  std_logic_vector(7 downto 0);
    pcm   : out unsigned(15 downto 0)
  );
end entity;

architecture rtl of arc_hdmi_pcm is
  signal f1, f2, f3 : unsigned(23 downto 0) := (others => '0');   -- valor x 256
  signal acc : unsigned(31 downto 0) := (others => '0');          -- promedio x 65536
begin
  process(clk)
    variable a    : unsigned(15 downto 0);
    variable y    : unsigned(15 downto 0);
    variable diff : signed(17 downto 0);
  begin
    if rising_edge(clk) then
      a  := unsigned(audio) & x"00";
      f1 <= f1 + a - f1(23 downto 8);
      f2 <= f2 + f1(23 downto 8) - f2(23 downto 8);
      f3 <= f3 + f2(23 downto 8) - f3(23 downto 8);
      y  := f3(23 downto 8);
      acc <= acc + y - ("0000000000000000" & acc(31 downto 16));
      diff := signed("00" & y) - signed("00" & acc(31 downto 16));
      if diff > 32767 then
        pcm <= x"FFFF";
      elsif diff < -32768 then
        pcm <= x"0000";
      else
        pcm <= unsigned(diff(15 downto 0)) xor x"8000";
      end if;
    end if;
  end process;
end architecture;
