import sys; sys.path.insert(0,'tools/jr')
from patchlib import patch
E=[]
# puertos
E.append(("    O_GFX_D               : out   std_logic_vector(15 downto 0);\n",
"""    O_GFX_D               : out   std_logic_vector(15 downto 0);

    -- RAM de Space Invaders (la instancia esta en el top: puerto de la CPU)
    O_IV_WE               : out   std_logic;
    O_IV_A                : out   std_logic_vector(12 downto 0);
    O_IV_D                : out   std_logic_vector(7 downto 0);
    I_IV_Q                : in    std_logic_vector(7 downto 0) := (others => '0');
"""))
# senales
E.append(("    signal is_jr            : std_logic;   -- Jr. Pac-Man: maquina 1 con el bit de variante\n",
"""    signal is_jr            : std_logic;   -- Jr. Pac-Man: maquina 1 con el bit de variante
    signal is_inv           : std_logic;   -- Space Invaders: maquina 2 con el bit de variante
    signal cpu_inte         : std_logic;
    signal cpu_int_pac      : std_logic;
    signal inv_int_l        : std_logic := '1';
    signal inv_vec          : std_logic_vector(7 downto 0) := x"CF";
    signal inv_acc1, inv_acc2 : unsigned(15 downto 0) := (others => '0');
    signal inv_cpu_en       : std_logic := '0';
    signal inv_h            : unsigned(8 downto 0) := (others => '0');
    signal inv_v            : unsigned(8 downto 0) := (others => '0');
    signal sh_data          : std_logic_vector(15 downto 0) := (others => '0');
    signal sh_cnt           : std_logic_vector(2 downto 0) := (others => '0');
    signal sh_res           : std_logic_vector(7 downto 0);
    signal iv_snd1, iv_snd2 : std_logic_vector(7 downto 0) := (others => '0');
    signal io_wr_q          : std_logic := '0';
    signal io_d_q           : std_logic_vector(7 downto 0) := (others => '0');
    signal io_a_q           : std_logic_vector(2 downto 0) := (others => '0');
    signal iv_in2           : std_logic_vector(7 downto 0);
"""))
E.append(("  is_pengo <= '1' when machine = \"10\" else '0';\n",
"""  is_pengo <= '1' when machine = "10" and gal_mc = '0' else '0';
  is_inv   <= '1' when machine = "10" and gal_mc = '1' else '0';
"""))
E.append(("O_MC      <= gal_mc and (is_gal or is_pac);", "O_MC      <= gal_mc and (is_gal or is_pac or is_inv);"))
# interrupcion Pac-Man -> senal propia
E.append(("""      if (control_reg(0) = '0') then
        cpu_int_l <= '1';
      elsif rising_vblank then -- 1EF
        cpu_int_l <= '0';
      end if;""","""      if (control_reg(0) = '0') then
        cpu_int_pac <= '1';
      elsif rising_vblank then -- 1EF
        cpu_int_pac <= '0';
      end if;"""))
E.append(("""  p_cpu_ena : process(hcnt, ena_6)
  begin
    cpu_ena <= '0';
    if (ena_6 = '1') then
      cpu_ena <= hcnt(0);
    end if;
  end process;
""","""  p_cpu_ena : process(hcnt, ena_6, is_inv, inv_cpu_en)
  begin
    cpu_ena <= '0';
    if (ena_6 = '1') then
      if is_inv = '1' then
        cpu_ena <= inv_cpu_en;
      else
        cpu_ena <= hcnt(0);
      end if;
    end if;
  end process;

  cpu_int_l <= inv_int_l when is_inv = '1' else cpu_int_pac;

  -- Space Invaders: base de tiempos propia (MAME mw8080bw: pixel 4,992 MHz, 320 x 262, CPU 1,9968 MHz;
  -- interrupcion en la linea 96 (RST 1, 0xCF) y en la 224 (RST 2, 0xD7), solo si la CPU las tiene habilitadas)
  p_inv_time : process
    variable s1, s2 : unsigned(16 downto 0);
    variable pe     : std_logic;
    variable nh, nv : unsigned(8 downto 0);
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      s1 := resize(inv_acc1, 17) + to_unsigned(52874, 17);
      s2 := resize(inv_acc2, 17) + to_unsigned(21149, 17);
      inv_acc1 <= s1(15 downto 0);
      inv_acc2 <= s2(15 downto 0);
      inv_cpu_en <= s2(16);
      pe := s1(16);
      if (is_inv = '1') and (pe = '1') then
        nh := inv_h + 1;
        nv := inv_v;
        if inv_h = 319 then
          nh := (others => '0');
          if inv_v = 261 then nv := (others => '0'); else nv := inv_v + 1; end if;
          if (nv = 96) or (nv = 224) then
            if cpu_inte = '1' then
              inv_int_l <= '0';
              if nv = 96 then inv_vec <= x"CF"; else inv_vec <= x"D7"; end if;
            else
              inv_int_l <= '1';
            end if;
          end if;
        end if;
        inv_h <= nh;
        inv_v <= nv;
      end if;
      if (cpu_iorq_l = '0') and (cpu_m1_l = '0') then
        inv_int_l <= '1';            -- INTA
      end if;
      if is_inv = '0' then inv_int_l <= '1'; end if;
    end if;
  end process;

  -- Space Invaders: registro de desplazamiento (MB14241) y latches de sonido (OUT 2..5).
  -- Se actua al terminar el pulso de escritura, con la direccion y el dato del ultimo ciclo.
  p_inv_io : process
    variable wr : std_logic;
  begin
    wait until rising_edge(clk);
    if (ena_6 = '1') then
      wr := '0';
      if (is_inv = '1') and (cpu_iorq_l = '0') and (cpu_wr_l = '0') then wr := '1'; end if;
      io_wr_q <= wr;
      if wr = '1' then
        io_d_q <= cpu_data_out;
        io_a_q <= cpu_addr(2 downto 0);
      end if;
      if (io_wr_q = '1') and (wr = '0') then
        case io_a_q is
          when "010"  => sh_cnt <= io_d_q(2 downto 0);
          when "100"  => sh_data <= io_d_q & sh_data(15 downto 8);
          when "011"  => iv_snd1 <= io_d_q;
          when "101"  => iv_snd2 <= io_d_q;
          when others => null;
        end case;
      end if;
    end if;
  end process;

  p_sh_res : process(sh_data, sh_cnt)
  begin
    sh_res <= sh_data(15 - to_integer(unsigned(sh_cnt)) downto 8 - to_integer(unsigned(sh_cnt)));
  end process;

  O_IV_WE <= '1' when (is_inv = '1') and (ena_6 = '1') and (cpu_mreq_l = '0') and (cpu_wr_l = '0') and (cpu_addr(13) = '1') else '0';
  O_IV_A  <= cpu_addr(12 downto 0);
  O_IV_D  <= cpu_data_out;
"""))
# T80sed
E.append(("              DO      => cpu_data_out\n              );","              DO      => cpu_data_out,\n              IntE    => cpu_inte\n              );"))
# decodificacion de memoria
E.append(("p_mem_decode_comb : process(cpu_rfsh_l, cpu_mreq_l, cpu_addr, machine, is_jr)","p_mem_decode_comb : process(cpu_rfsh_l, cpu_mreq_l, cpu_addr, machine, is_jr, is_inv)"))
E.append(("""        when "10" =>
          if cpu_addr(15) = '1' then sync_bus_cs_l <= '0'; end if;
        when others =>""","""        when "10" =>
          if cpu_addr(15) = '1' and is_inv = '0' then sync_bus_cs_l <= '0'; end if;
        when others =>"""))
E.append(("""                        (is_jr = '1' and cpu_addr(15) = '1') or
                        (is_pengo = '1' and cpu_addr(15) = '0')) else '0';""","""                        (is_jr = '1' and cpu_addr(15) = '1') or
                        (is_inv = '1' and cpu_addr(14 downto 13) = "00") or
                        (is_pengo = '1' and cpu_addr(15) = '0')) else '0';"""))
E.append(("""              cpu_addr when is_jr = '1' else""","""              cpu_addr when is_jr = '1' else
              ("000" & cpu_addr(12 downto 0)) when is_inv = '1' else"""))
# mux de datos
E.append(("""                                   mio_cs, mio_dout, is_jr)""","""                                   mio_cs, mio_dout, is_jr, is_inv, inv_vec, I_IV_Q, sh_res, button_debounced,
                                   iv_in2, cpu_rd_l)"""))
E.append(("""      if machine = "01" then cpu_data_in <= cpu_vec_reg;
      else cpu_data_in <= x"FF"; end if;""","""      if machine = "01" then cpu_data_in <= cpu_vec_reg;
      elsif is_inv = '1' then cpu_data_in <= inv_vec;
      else cpu_data_in <= x"FF"; end if;
    elsif (is_inv = '1') and (cpu_iorq_l = '0') then
      -- Space Invaders: IN 0..3 (los puertos 4..7 son espejos)
      case cpu_addr(1 downto 0) is
        when "00"   => cpu_data_in <= '0' & button_debounced(0) & button_debounced(0) & '0' & "1000";   -- IN0 (no se usa)
        when "01"   => cpu_data_in <= '0' & button_debounced(3) & button_debounced(2) & button_debounced(4) & '1' &
                                      button_debounced(5) & button_debounced(6) & (not button_debounced(7));
        when "10"   => cpu_data_in <= iv_in2;
        when others => cpu_data_in <= sh_res;
      end case;
    elsif (is_inv = '1') and (cpu_addr(13) = '1') then
      cpu_data_in <= I_IV_Q;"""))
E.append(("""          (machine = "10" and cpu_addr(15) = '0') then
      cpu_data_in <= rom_data_r;""","""          (is_pengo = '1' and cpu_addr(15) = '0') or
          (is_inv = '1' and cpu_addr(14 downto 13) = "00") then
      cpu_data_in <= rom_data_r;"""))
patch('src/core/arc.vhd', E)
