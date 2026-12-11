#!/usr/bin/env python
"""menu.bin -> src/core/arc_menu_rom.vhd (ROM de 8 KB del menu, BSRAM).

Uso: python tools/mkmenurom.py [menu/build/menu.bin]
Sin argumento (o sin fichero) genera una ROM vacia (todo NOP).
"""
import os, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(root, 'menu', 'build', 'menu.bin')
data = open(src, 'rb').read() if os.path.exists(src) else b''
assert len(data) <= 8192, 'menu.bin mayor de 8 KB: %d' % len(data)
data = data + bytes(8192 - len(data))
rows = []
for i in range(0, 8192, 16):
    rows.append('    ' + ', '.join('x"%02X"' % b for b in data[i:i+16]))
vhd = '''--
-- ROM del menu (8 KB, BSRAM). GENERADO por tools/mkmenurom.py: no editar.
-- Lectura sincrona con ENA_6, como la ROM de programa original.
--
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;

entity ARC_MENU_ROM is
  port (
    CLK    : in  std_logic;
    ENA_6  : in  std_logic;
    ADDR   : in  std_logic_vector(12 downto 0);
    DATA   : out std_logic_vector(7 downto 0)
  );
end;

architecture RTL of ARC_MENU_ROM is
  type rom_t is array (0 to 8191) of std_logic_vector(7 downto 0);
  constant ROM : rom_t := (
%s
  );
begin
  process(CLK)
  begin
    if rising_edge(CLK) then
      if ENA_6 = '1' then
        DATA <= ROM(to_integer(unsigned(ADDR)));
      end if;
    end if;
  end process;
end;
''' % ',\n'.join(rows)
out = os.path.join(root, 'src', 'core', 'arc_menu_rom.vhd')
open(out, 'w', newline='\n').write(vhd)
print('arc_menu_rom.vhd: %d bytes de programa' % len(open(src,'rb').read() if os.path.exists(src) else b''))
