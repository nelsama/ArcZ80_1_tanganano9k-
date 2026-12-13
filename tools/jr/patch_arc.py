import sys
sys.path.insert(0, 'tools/jr')
from patchlib import patch
E = []
# --- senales
E.append(("    signal is_gal           : std_logic;\n",
 "    signal is_gal           : std_logic;\n    signal is_jr            : std_logic;   -- Jr. Pac-Man: maquina 1 con el bit de variante\n    signal jr_l2            : std_logic_vector(7 downto 0) := (others => '0');   -- latch 1H (0x5070-0x5077)\n    signal ctl2_wr, scr_wr  : std_logic;\n"))
E.append(("  is_gal   <= '1' when machine = \"11\" else '0';\n",
 "  is_gal   <= '1' when machine = \"11\" else '0';\n  is_jr    <= '1' when (machine = \"01\") and (gal_mc = '1') else '0';\n"))
E.append(("  O_MC      <= gal_mc and is_gal;", "  O_MC      <= gal_mc and (is_gal or is_pac);   -- Jr. Pac-Man (maquina 1 + variante): lo ve el renderizador"))
E.append(("  O_GBK     <= gal_gbk;",
 "  -- Jr. Pac-Man: O_GBK = {prioridad del fondo, banco de sprites, banco de caracteres}\n  O_GBK     <= (jr_l2(3) & jr_l2(5) & jr_l2(4)) when is_jr = '1' else gal_gbk;"))
# --- decodificacion de memoria: la ROM de Jr. Pac-Man ocupa 0x0000-0x3FFF y 0x8000-0xDFFF
E.append(("  p_mem_decode_comb : process(cpu_rfsh_l, cpu_mreq_l, cpu_addr, machine)",
 "  p_mem_decode_comb : process(cpu_rfsh_l, cpu_mreq_l, cpu_addr, machine, is_jr)"))
E.append(("        when \"01\" | \"11\" =>\n          if cpu_addr(14) = '1' then sync_bus_cs_l <= '0'; end if;",
 "        when \"01\" | \"11\" =>\n          if cpu_addr(14) = '1' and not (is_jr = '1' and cpu_addr(15) = '1') then sync_bus_cs_l <= '0'; end if;"))
E.append(("                       (((is_pac = '1' or is_gal = '1') and cpu_addr(14) = '0') or\n",
 "                       (((is_pac = '1' or is_gal = '1') and cpu_addr(14) = '0') or\n                        (is_jr = '1' and cpu_addr(15) = '1') or\n"))
E.append(("  rom_a    <= (cpu_m1_l & cpu_addr(14 downto 0)) when is_pengo = '1' else\n",
 "  rom_a    <= (cpu_m1_l & cpu_addr(14 downto 0)) when is_pengo = '1' else\n              cpu_addr when is_jr = '1' else\n"))
E.append(("                                   mio_cs, mio_dout)\n",
 "                                   mio_cs, mio_dout, is_jr)\n"))
E.append(("    elsif ((machine = \"01\" or machine = \"11\") and cpu_addr(14) = '0') or\n",
 "    elsif ((machine = \"01\" or machine = \"11\") and cpu_addr(14) = '0') or\n          (is_jr = '1' and cpu_addr(15) = '1') or\n"))
# --- decodificador de E/S: latch 5070-5077 y scroll 5080
E.append(("    ctl_wr <= '0';\n    latch_l     <= '1';",
 "    ctl_wr <= '0';\n    ctl2_wr <= '0';\n    scr_wr  <= '0';\n    latch_l     <= '1';"))
E.append(("      snd := dec(1);\n      if dec(0) = '0' then ctl_wr <= '1'; end if;\n",
 "      snd := dec(1);\n      if dec(0) = '0' then ctl_wr <= '1'; end if;\n      if dec(1) = '0' and ab(5 downto 3) = \"110\" then ctl2_wr <= '1'; end if;   -- Jr. Pac-Man: 0x5070-0x5077\n      if dec(2) = '0' then scr_wr <= '1'; end if;                                -- Jr. Pac-Man: scroll 0x5080\n"))
# --- latch 2 y salidas
E.append(("  p_db_mux_comb : process(hcnt, cpu_data_out, rams_data_out)",
 "  -- Jr. Pac-Man, latch 1H (0x5070-0x5077): 0 banco de paleta, 1 banco de tabla de color, 3 prioridad del fondo,\n  -- 4 banco de caracteres, 5 banco de sprites\n  p_jr_latch : process\n  begin\n    wait until rising_edge(clk);\n    if (ena_6 = '1') then\n      if (is_jr = '0') or (watchdog_reset_l = '0') then\n        jr_l2 <= (others => '0');\n      elsif ctl2_wr = '1' then\n        jr_l2(to_integer(unsigned(ab(2 downto 0)))) <= cpu_data_out(0);\n      end if;\n    end if;\n  end process;\n\n  p_db_mux_comb : process(hcnt, cpu_data_out, rams_data_out)"))
E.append(("  O_PALBANK <= control_reg(2) and is_pengo;\n  O_CTBANK  <= control_reg(6) and is_pengo;\n",
 "  O_PALBANK <= (control_reg(2) and is_pengo) or (jr_l2(0) and is_jr);\n  O_CTBANK  <= (control_reg(6) and is_pengo) or (jr_l2(1) and is_jr);\n"))
# --- espia: escritura del registro de scroll (evento XY con direccion 0x010)
E.append(("      elsif (wr2_l = '0') then\n        O_SNP_WE <= '1';\n        O_SNP_XY <= '1';\n        O_SNP_A  <= ab;\n        O_SNP_D  <= sync_bus_db;\n",
 "      elsif (wr2_l = '0') then\n        O_SNP_WE <= '1';\n        O_SNP_XY <= '1';\n        O_SNP_A  <= ab;\n        O_SNP_D  <= sync_bus_db;\n      elsif (is_jr = '1') and (scr_wr = '1') then\n        O_SNP_WE <= '1';                 -- Jr. Pac-Man: scroll\n        O_SNP_XY <= '1';\n        O_SNP_A  <= x\"010\";\n        O_SNP_D  <= sync_bus_db;\n"))
patch('src/core/arc.vhd', E, 'utf-8')
