import sys
sys.path.insert(0, 'tools/jr')
from patchlib import patch
E = []
# ---- declaraciones
E.append(("  type ram1k_t is array (0 to 1023) of std_logic_vector(7 downto 0);\n",
 "  type ram1k_t is array (0 to 1023) of std_logic_vector(7 downto 0);\n  type ram2k_t is array (0 to 2047) of std_logic_vector(7 downto 0);\n"))
E.append(("  signal vram  : ram1k_t;\n", "  signal vram  : ram2k_t;\n"))
E.append(("  signal gblt  : reg32_t := (others => (others => '0'));\n",
 "  signal gblt  : reg32_t := (others => (others => '0'));\n"
 "  -- Jr. Pac-Man (jr = maquina 1 + variante): las columnas 2..33 son un mapa de 54 filas con scroll vertical\n"
 "  -- (py = (y + scroll) mod 432), el color de tile va por columna (RAM de video 0x000-0x01F) y las columnas\n"
 "  -- laterales 34,35,0,1 tienen su atributo en 0x780-0x7FF\n"
 "  type reg5x32_t  is array (0 to 31)  of std_logic_vector(4 downto 0);\n"
 "  type reg5x128_t is array (0 to 127) of std_logic_vector(4 downto 0);\n"
 "  signal jr      : std_logic := '0';\n"
 "  signal jcol    : reg5x32_t  := (others => (others => '0'));\n"
 "  signal jside   : reg5x128_t := (others => (others => '0'));\n"
 "  signal jr_scr  : unsigned(7 downto 0) := (others => '0');\n"
 "  signal jsl0, jsl1 : unsigned(7 downto 0) := (others => '0');   -- scroll con el que se prelee cada banco\n"
 "  signal tf_jr0  : unsigned(4 downto 0) := (others => '0');       -- fila de tile de la primera casilla (modo columna)\n"
 "  signal tf_yq   : unsigned(8 downto 0) := (others => '0');       -- (y + scroll) mod 432 de la fila nativa (modo fila)\n"
 "  signal t1_jc, t2_jc : std_logic_vector(4 downto 0) := (others => '0');\n"))
E.append(("  signal tf_va   : unsigned(9 downto 0) := (others => '0');\n", "  signal tf_va   : unsigned(10 downto 0) := (others => '0');\n"))
# ---- bancos / codigos: la extension de Moon Cresta solo es de Galaxian; Jr. Pac-Man usa mc_gbk = {prio, banco sprites, banco caracteres}
E.append(("  tx_bank <= '1' when (mc_s2 = '1' and vram_q(7 downto 6) = \"10\" and mg_s2(2) = '1') else gfx_b;\n"
          "  tx_code <= (mg_s2(1) & mg_s2(0) & vram_q(5 downto 0)) when (mc_s2 = '1' and vram_q(7 downto 6) = \"10\" and mg_s2(2) = '1') else vram_q;\n"
          "  sx_bank <= '1' when (mc_s2 = '1' and sp_code(5 downto 4) = \"10\" and mg_s2(2) = '1') else gfx_b;\n"
          "  sx_code <= (mg_s2(1) & mg_s2(0) & sp_code(3 downto 0)) when (mc_s2 = '1' and sp_code(5 downto 4) = \"10\" and mg_s2(2) = '1') else sp_code;\n",
 "  tx_bank <= '1' when (mc_s2 = '1' and gal = '1' and vram_q(7 downto 6) = \"10\" and mg_s2(2) = '1') else mg_s2(0) when jr = '1' else gfx_b;\n"
 "  tx_code <= (mg_s2(1) & mg_s2(0) & vram_q(5 downto 0)) when (mc_s2 = '1' and gal = '1' and vram_q(7 downto 6) = \"10\" and mg_s2(2) = '1') else vram_q;\n"
 "  sx_bank <= '1' when (mc_s2 = '1' and gal = '1' and sp_code(5 downto 4) = \"10\" and mg_s2(2) = '1') else mg_s2(1) when jr = '1' else gfx_b;\n"
 "  sx_code <= (mg_s2(1) & mg_s2(0) & sp_code(3 downto 0)) when (mc_s2 = '1' and gal = '1' and sp_code(5 downto 4) = \"10\" and mg_s2(2) = '1') else sp_code;\n"))
E.append(("  gal <= gal_s(1);\n", "  gal <= gal_s(1);\n  jr  <= mc_s2 and not gal;\n"))
# ---- RAM de video de 2 KB en Jr. Pac-Man
E.append(("      if (ev_we = '1') and (ev_xy = '0') and (ev_a(11 downto 10) = \"00\") then\n        vram(to_integer(unsigned(ev_a(9 downto 0)))) <= ev_d;\n      end if;\n      vram_q <= vram(to_integer(tf_va));\n",
 "      if (ev_we = '1') and (ev_xy = '0') and ((ev_a(11 downto 10) = \"00\") or (jr = '1' and ev_a(11 downto 10) = \"01\")) then\n        vram(to_integer(unsigned(ev_a(10 downto 0)))) <= ev_d;\n      end if;\n      vram_q <= vram(to_integer(tf_va));\n"))
# ---- registros: scroll, color por columna, atributos laterales
E.append(("      if gal = '0' then stars_on <= '0'; end if;\n      if ev_we = '1' then\n        if ev_xy = '1' then\n          xy(to_integer(unsigned(ev_a(3 downto 0)))) <= ev_d;\n",
 "      if gal = '0' then stars_on <= '0'; end if;\n      if (ev_we = '1') and (ev_xy = '0') then\n        if ev_a(11 downto 5) = \"0000000\" then jcol(to_integer(unsigned(ev_a(4 downto 0)))) <= ev_d(4 downto 0); end if;\n        if ev_a(11 downto 7) = \"01111\" then jside(to_integer(unsigned(ev_a(6 downto 0)))) <= ev_d(4 downto 0); end if;\n      end if;\n      if (ev_we = '1') and (ev_xy = '1') and (ev_a(11 downto 4) = x\"01\") then jr_scr <= unsigned(ev_d); end if;\n      if ev_we = '1' then\n        if ev_xy = '1' then\n          if ev_a(11 downto 4) /= x\"01\" then xy(to_integer(unsigned(ev_a(3 downto 0)))) <= ev_d; end if;\n"))
# ---- p_t1: geometria de Jr. Pac-Man
E.append(("      else\n        tc := to_integer(a_x) / 8;\n        vr := to_integer(a_y) / 8 + 2;\n        if tc < 2 then\n",
 "      elsif jr = '1' then\n"
 "        -- columnas 2..33: fila de tile = ((y + scroll) mod 432) / 8 (54 filas); laterales: fila = y / 8\n"
 "        tc := to_integer(a_x) / 8;\n"
 "        if tbk = '0' then jsv := jsl1; else jsv := jsl0; end if;\n"
 "        ya  := ('0' & '0' & a_y) + ('0' & '0' & jsv);\n"
 "        yb  := ('0' & '0' & a_y) + ('0' & '0' & jsv) - to_unsigned(432, 10);\n"
 "        if ya >= 432 then ya := yb; end if;\n"
 "        if (tc >= 2) and (tc <= 33) then\n"
 "          t1_jc <= jcol(tc - 2);\n"
 "        else\n"
 "          t1_jc <= jside(to_integer(((not a_x(4)) & a_x(3)) & (a_y(7 downto 3) + 2)));\n"
 "        end if;\n"
 "        if disp_s(3) = '0' then\n"
 "          if (tc >= 2) and (tc <= 33) then\n"
 "            t1_j   <= ya(8 downto 3);\n"
 "            t1_sel <= ya(2 downto 0);\n"
 "          else\n"
 "            t1_j   <= \"0\" & a_y(7 downto 3);\n"
 "            t1_sel <= a_y(2 downto 0);\n"
 "          end if;\n"
 "        else\n"
 "          t1_j   <= a_x(8 downto 3);\n"
 "          t1_sel <= a_x(2 downto 0);\n"
 "        end if;\n"
 "        t1_win <= a_win;\n"
 "      else\n        tc := to_integer(a_x) / 8;\n        vr := to_integer(a_y) / 8 + 2;\n        if tc < 2 then\n"))
E.append(("    variable y16, scr : unsigned(7 downto 0);\n  begin\n    if rising_edge(clk_pix) then\n      t1_y  <= a_y;",
 "    variable y16, scr : unsigned(7 downto 0);\n    variable jsv : unsigned(7 downto 0);\n    variable ya, yb : unsigned(9 downto 0);\n  begin\n    if rising_edge(clk_pix) then\n      t1_y  <= a_y;"))
# ---- p_t2: color
E.append(("      t2_gc  <= t1_gc;\n", "      t2_gc  <= t1_gc;\n      t2_jc  <= t1_jc;\n"))
E.append(("      if gal = '1' then\n        t3_col <= \"00\" & t2_gc;\n      else\n",
 "      if gal = '1' then\n        t3_col <= \"00\" & t2_gc;\n      elsif jr = '1' then\n        t3_col <= t2_jc;\n      else\n"))
# ---- p_t3: prioridad del fondo (Jr. Pac-Man): los pixeles de tile distintos de 0 tapan los sprites; con el fondo
#      de prioridad y sin sprite ni pixel de tile, MAME deja el color del pen 0 (= entrada 0 de la lookup)
E.append(("      if spr /= \"000000\" then\n        t4_idx <= spr;\n      else\n",
 "      if (spr /= \"000000\") and not ((jr = '1') and (mg_s2(2) = '1') and (t3_pix /= \"00\")) then\n        t4_idx <= spr;\n      else\n"))
# ---- p_tf: prelectura
E.append(("    variable pk  : std_logic_vector(11 downto 0);\n",
 "    variable pk  : std_logic_vector(11 downto 0);\n    variable kk  : integer;\n    variable yq  : integer;\n"))
E.append(("          if gal = '1' then\n            y16 := to_unsigned(16, 8) + tf_scr;\n            r   := (to_integer(y16(7 downto 3)) + j) mod 32;\n            va  := r * 32 + (tc mod 32);\n            ix  := r;\n          else\n",
 "          if gal = '1' then\n            y16 := to_unsigned(16, 8) + tf_scr;\n            r   := (to_integer(y16(7 downto 3)) + j) mod 32;\n            va  := r * 32 + (tc mod 32);\n            ix  := r;\n"
 "          elsif jr = '1' then\n"
 "            if (tc >= 2) and (tc <= 33) then\n"
 "              r := to_integer(tf_jr0) + j;\n"
 "              if r >= 54 then r := r - 54; end if;\n"
 "              va := (r + 2) * 32 + (tc - 2);\n"
 "              ix := r;\n"
 "            else\n"
 "              kk := (tc + 2) mod 4;\n"
 "              va := 16#700# + kk * 32 + (j + 2);\n"
 "              ix := j;\n"
 "            end if;\n"
 "          else\n"))
E.append(("          if gal = '1' then\n            scr := unsigned(gscr(j mod 32));\n            y16 := tf_x(7 downto 0) + to_unsigned(16, 8) + scr;\n            va  := to_integer(y16(7 downto 3)) * 32 + (j mod 32);\n            sl  := y16(2 downto 0);\n          else\n",
 "          if gal = '1' then\n            scr := unsigned(gscr(j mod 32));\n            y16 := tf_x(7 downto 0) + to_unsigned(16, 8) + scr;\n            va  := to_integer(y16(7 downto 3)) * 32 + (j mod 32);\n            sl  := y16(2 downto 0);\n"
 "          elsif jr = '1' then\n"
 "            if (j >= 2) and (j <= 33) then\n"
 "              va := (to_integer(tf_yq(8 downto 3)) + 2) * 32 + (j - 2);\n"
 "              sl := tf_yq(2 downto 0);\n"
 "            else\n"
 "              kk := (j + 2) mod 4;\n"
 "              va := 16#700# + kk * 32 + (to_integer(tf_x(7 downto 3)) + 2);\n"
 "              sl := tf_x(2 downto 0);\n"
 "            end if;\n"
 "          else\n"))
E.append(("        tf_va  <= to_unsigned(va mod 1024, 10);\n", "        tf_va  <= to_unsigned(va mod 2048, 11);\n"))
E.append(("            tf_x   <= to_unsigned(bx_c mod 512, 9);\n",
 "            tf_x   <= to_unsigned(bx_c mod 512, 9);\n"
 "            if jr = '1' then\n"
 "              tf_jr0 <= jr_scr(7 downto 3);\n"
 "              if disp_s(3) = '0' then\n"
 "                if tbk = '0' then jsl0 <= jr_scr; else jsl1 <= jr_scr; end if;\n"
 "              end if;\n"
 "              yq := bx_c + to_integer(jr_scr);\n"
 "              if yq >= 432 then yq := yq - 432; end if;\n"
 "              if (yq >= 0) and (yq < 432) then tf_yq <= to_unsigned(yq, 9); end if;\n"
 "            end if;\n"))
E.append(("              if gal = '1' then n := 29; else n := 28; end if;\n", "              if (gal = '1') or (jr = '1') then n := 29; else n := 28; end if;\n"))
patch('src/core/arc_render.vhd', E, 'cp1252')
