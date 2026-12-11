# Genera la tabla de estrellas de Galaxian (LFSR de 17 bits, como vidhrdw/galaxian.c de MAME)
# -> src/core/arc_stars_rom.vhd y build/stars.txt (x y color)
import sys
def stars():
    # algoritmo de MAME 0.289 (galaxian_v.cpp, stars_init): LFSR de 17 bits, periodo 2^17-1
    P = (1 << 17) - 1
    sr = 0; out = []
    for i in range(P):
        if (sr & 0x1fe01) == 0x1fe00:
            c = (~sr & 0x1f8) >> 3
            if c: out.append((i & 511, i >> 9, c))     # (x en reloj de 12 MHz, y, color); color 0 = negro
        sr = (sr >> 1) | ((((sr >> 12) ^ ~sr) & 1) << 16)
    return out
if __name__ == "__main__":
    s = stars()
    print(len(s), "estrellas")
    with open("build/stars.txt", "w") as f:
        for x, y, c in s: f.write("%d %d %d\n" % (x, y, c))
    n = len(s)
    L = []
    L.append("-- GENERADO por tools/genstars.py: %d estrellas de Galaxian (indice 17 bits (y*512+x), color 6 bits)" % n)
    L.append("library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all;")
    L.append("entity ARC_STARS is port (CLK : in std_logic; ADDR : in std_logic_vector(7 downto 0);")
    L.append("  DATA : out std_logic_vector(22 downto 0)); end ARC_STARS;")
    L.append("architecture RTL of ARC_STARS is")
    L.append("  type rom_t is array (0 to 255) of std_logic_vector(22 downto 0);")
    L.append("  constant ROM : rom_t := (")
    for i in range(256):
        x, y, c = s[i] if i < n else (0, 0, 0)
        L.append('    %d => "%s"%s' % (i, format((((y << 9) | x) << 6) | c, "023b"), "," if i < 255 else ""))
    L.append("  );")
    L.append("begin")
    L.append("  process(CLK) begin if rising_edge(CLK) then DATA <= ROM(to_integer(unsigned(ADDR))); end if; end process;")
    L.append("end RTL;")
    open("src/core/arc_stars_rom.vhd", "w").write("\n".join(L) + "\n")
