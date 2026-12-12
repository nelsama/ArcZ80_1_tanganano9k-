-- Sonido de Galaxian reconstruido del esquematico de la placa logica (Midway, pagina 19)
-- y comprobado contra el modelo discreto de MAME 0.289 (galaxian_a.cpp):
--   * tono:   contador de 1,536 MHz (pitch 0x7800), salidas QA/QC/QD en un divisor resistivo
--             (R51 33k, R50 22k, R49 10k si VOL1, R52 15k si VOL2, R34 5,1k hacia el fondo)
--   * fondo:  DAC R15-R18 -> 555 de corriente constante (LFO, C15 1 uF) -> tension de control
--             de tres 555 astables (8R, 8S, 8T), mezclados con R24/R27/R30 y C20 (paso bajo 478 Hz)
--   * golpe:  ruido (LFSR) muestreado a 2V (7920 Hz) cortado por el 4066, C21 2,2 uF cargado por
--             HIT (R35+R36), filtro pasabanda MFB (167 Hz, Q 2,47) -> variable de estado
--   * disparo: 555 (7S) con control = C28 (R47, 47 uF) y ruido; C25 1 uF cargado por FIRE se
--             descarga por R41 mientras conduce el 555; paso alto C26/R43
--   * salida: suma con las ganancias de R34/R40/R43, paso alto de 10 ms (C46) y 8 bits.
-- Reloj de entrada 24,75 MHz. Tensiones en Q4.20 (voltios x 2^20); K = 4255 cuentas/V.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.arc_gal_snd_tab.all;

entity arc_gal_snd_ref is
  port (
    clk    : in  std_logic;
    rst    : in  std_logic;
    wr     : in  std_logic;                       -- escritura de la CPU (puede durar varios ciclos)
    a      : in  std_logic_vector(15 downto 0);
    d      : in  std_logic_vector(7 downto 0);
    audio  : out std_logic_vector(7 downto 0)     -- sin signo, 128 = silencio
  );
end entity;

architecture rtl of arc_gal_snd_ref is
  constant NCO_INC  : unsigned(31 downto 0) := to_unsigned(1066193094, 32);   -- 6,144 MHz a 24,75 MHz
  constant NCO7_INC : unsigned(31 downto 0) := to_unsigned(1374390, 32);      -- 7920 Hz
  constant V34      : integer := 3565158;     -- 3,4 V en Q4.20
  constant V15      : integer := 1572864;     -- 1,5 V
  constant V4       : integer := 4194304;     -- 4 V
  constant V072     : integer := 756356;      -- 0,7213 V

  signal nco, nco7  : unsigned(31 downto 0) := (others => '0');
  signal tick       : std_logic := '0';
  signal sub4       : unsigned(1 downto 0) := (others => '0');
  signal ena        : std_logic := '0';       -- 1,536 MHz
  signal cnt32      : unsigned(4 downto 0) := (others => '0');
  signal ena48      : std_logic := '0';       -- 48 kHz
  signal ena7       : std_logic := '0';       -- 7920 Hz (2V)
  signal cnt50      : integer range 0 to 49 := 0;

  -- ruido
  signal lfsr       : std_logic_vector(16 downto 0) := (others => '0');
  signal nbit       : std_logic := '0';

  -- tono
  signal pitch      : unsigned(7 downto 0) := (others => '1');
  signal vol        : unsigned(1 downto 0) := "00";
  signal tcnt       : unsigned(3 downto 0) := (others => '0');
  signal tcd        : unsigned(8 downto 0) := (others => '0');

  -- fondo
  signal bg_en      : std_logic_vector(2 downto 0) := "000";
  signal lfobits    : std_logic_vector(3 downto 0) := "0000";
  signal lfop       : unsigned(31 downto 0) := (others => '0');
  signal o_q        : std_logic_vector(2 downto 0) := "000";
  type rem_t is array (0 to 2) of integer range 0 to 16383;
  signal o_rem      : rem_t := (others => 0);
  signal v120       : unsigned(23 downto 0) := (others => '0');

  -- golpe
  signal hit_en     : std_logic := '0';
  signal vc21       : unsigned(23 downto 0) := (others => '0');
  signal svf_lp     : signed(31 downto 0) := (others => '0');
  signal svf_bp     : signed(31 downto 0) := (others => '0');
  signal hit_term   : signed(23 downto 0) := (others => '0');

  -- disparo
  signal fire_en    : std_logic := '0';
  signal v28        : unsigned(23 downto 0) := to_unsigned(V4, 24);
  signal cv_idx     : integer range 0 to 127 := 100;
  signal f_q        : std_logic := '0';
  signal f_rem      : integer range 0 to 1023 := 0;
  signal v25        : unsigned(23 downto 0) := (others => '0');
  signal f_lp       : signed(25 downto 0) := (others => '0');
  signal f_hp       : signed(25 downto 0) := (others => '0');

  -- salida
  signal lp1, lp2   : signed(25 downto 0) := (others => '0');
  signal sum_q      : signed(21 downto 0) := (others => '0');
  signal dcv        : signed(25 downto 0) := (others => '0');       -- x16

  -- productos registrados (corren libres: sus entradas cambian muy despacio)
  signal pr21a, pr21b : unsigned(33 downto 0) := (others => '0');
  signal pr25a, pr25b : unsigned(33 downto 0) := (others => '0');
  signal pr28a, pr28b : unsigned(33 downto 0) := (others => '0');
  signal pr28c        : unsigned(33 downto 0) := (others => '0');
  signal m1, m2, m3   : signed(47 downto 0) := (others => '0');
  signal m4           : signed(47 downto 0) := (others => '0');
  signal pbg          : unsigned(27 downto 0) := (others => '0');
  signal pbg_l, pbg_h : unsigned(27 downto 0) := (others => '0');
  signal cbg_q        : unsigned(11 downto 0) := (others => '0');
  signal pfire        : signed(34 downto 0) := (others => '0');
  signal svf_hp       : signed(31 downto 0) := (others => '0');
  signal st           : integer range 0 to 15 := 15;
  signal hit_in       : signed(31 downto 0) := (others => '0');
begin

  p_main : process(clk)
    variable gs     : std_logic;
    variable v      : integer;
    variable cvq    : unsigned(31 downto 0);
    variable ci     : integer;
    variable ph     : integer;
    variable v182   : signed(25 downto 0);
    variable tn_t, bg_t, t1, s, y : integer;
    variable vcn    : unsigned(23 downto 0);
  begin
    if rising_edge(clk) then
      -- ---------------------------------------------------------------- relojes
      nco  <= nco + NCO_INC;
      nco7 <= nco7 + NCO7_INC;
      tick <= '0'; ena <= '0'; ena48 <= '0'; ena7 <= '0';
      if nco + NCO_INC < nco then tick <= '1'; end if;
      if nco7 + NCO7_INC < nco7 then ena7 <= '1'; end if;

      if tick = '1' then
        sub4 <= sub4 + 1;
        if sub4 = "11" then
          ena   <= '1';
          cnt32 <= cnt32 + 1;
          if cnt32 = 31 then ena48 <= '1'; end if;
        end if;
        if cnt50 = 49 then                                        -- LFSR a 122,88 kHz
          cnt50 <= 0;
          gs := lfsr(4) xor (not lfsr(16));
          lfsr <= lfsr(15 downto 0) & gs;
        else
          cnt50 <= cnt50 + 1;
        end if;
      end if;

      -- ---------------------------------------------------------------- productos libres
      if ena = '1' then
        pr21a <= resize(resize(to_unsigned(V34, 24) - vc21, 34) * 57, 34);
        pr21b <= resize(resize(vc21, 34) * 342, 34);
        pr25a <= resize(resize(to_unsigned(V34, 24) - v25, 34) * 683, 34);
        pr25b <= resize(resize(v25, 34) * 7, 34);
        pr28a <= resize(resize(v28, 34) * 211, 34);
        pr28b <= resize(resize(to_unsigned(V4, 24) - v28, 34) * 211, 34);
        pr28c <= resize(resize(v28, 34) * 839, 34);
        cbg_q <= to_unsigned(CBG(to_integer(vol)), 12);
        pbg_l <= resize(v120(23 downto 8) * cbg_q(5 downto 0), 28);
        pbg_h <= resize(v120(23 downto 8) * cbg_q(11 downto 6), 28);
        pbg   <= pbg_l + shift_left(pbg_h, 6);
        pfire <= resize(f_hp(25 downto 6) * to_signed(6500, 14), 35);
      end if;
      if st /= 15 then                      -- productos del SVF: solo durante la ventana de 48 kHz
        m1 <= resize(svf_bp * to_signed(1438, 17), 48);
        m2 <= resize(svf_bp * to_signed(26482, 17), 48);
        m3 <= resize(svf_hp * to_signed(1438, 17), 48);
        m4 <= resize(svf_bp(31 downto 6) * to_signed(11700, 17), 48);
      end if;

      -- ---------------------------------------------------------------- escrituras
      if wr = '1' then
        if a(15 downto 3) = "0110000000000" and a(2) = '1' then          -- 6004..6007: bits del LFO
          lfobits(to_integer(unsigned(a(1 downto 0)))) <= d(0);
        elsif a(15 downto 3) = "0110100000000" then                       -- 6800..6807
          case a(2 downto 0) is
            when "000" | "001" | "010" =>
              bg_en(to_integer(unsigned(a(1 downto 0)))) <= d(0);
            when "011" => hit_en  <= d(0);
            when "101" => fire_en <= d(0);
            when "110" => vol(0) <= d(0);
            when "111" => vol(1) <= d(0);
            when others => null;
          end case;
        elsif a(15 downto 11) = "01111" then                              -- 7800..7FFF tono
          pitch <= unsigned(d);
        end if;
      end if;

      -- ---------------------------------------------------------------- 2V (7920 Hz): ruido y C21
      if ena7 = '1' then
        nbit <= lfsr(0);
        vcn := vc21;
        if hit_en = '1' then                         -- HIT carga C21 (R89 1k, 2,2 ms)
          vcn := vcn + resize(pr21a(33 downto 10), 24);
        end if;
        if nbit = '1' then                           -- el 4066 descarga C21 por R35+R36 (0,378 s)
          vcn := vcn - resize(pr21b(33 downto 20), 24);
        end if;
        vc21 <= vcn;
      end if;

      -- ---------------------------------------------------------------- 1,536 MHz
      if ena = '1' then
        -- tono
        if tcd >= 256 then
          tcnt <= tcnt + 1;
          tcd  <= ('0' & pitch) + 1;
        else
          tcd  <= tcd + 1;
        end if;

        -- LFO (rampa de C15) y osciladores 555 (indice = fase del LFO)
        lfop <= lfop + to_unsigned(LFOINC(to_integer(unsigned(lfobits))), 32);
        ph := to_integer(lfop(31 downto 25));
        for i in 0 to 2 loop
          if bg_en(i) = '0' then
            o_q(i) <= '0'; o_rem(i) <= 0;
          elsif o_rem(i) = 0 then
            if o_q(i) = '1' then
              o_q(i) <= '0';
              if i = 0 then o_rem(i) <= TLO0; elsif i = 1 then o_rem(i) <= TLO1; else o_rem(i) <= TLO2; end if;
            else
              o_q(i) <= '1';
              if i = 0 then o_rem(i) <= THI0(ph); elsif i = 1 then o_rem(i) <= THI1(ph); else o_rem(i) <= THI2(ph); end if;
            end if;
          else
            o_rem(i) <= o_rem(i) - 1;
          end if;
        end loop;
        -- V120: media de las tres salidas (4,5 V / 3 = 1,5 V) con paso bajo C20 (0,33 ms)
        v := 0;
        for i in 0 to 2 loop
          if o_q(i) = '1' then v := v + V15; end if;
        end loop;
        if v >= to_integer(v120) then
          v120 <= v120 + to_unsigned((v - to_integer(v120)) / 512, 24);
        else
          v120 <= v120 - to_unsigned((to_integer(v120) - v) / 512, 24);
        end if;

        -- disparo: 555 7S y C25
        if f_rem = 0 then
          if f_q = '1' then
            f_q <= '0'; f_rem <= TLOF;
          else
            f_q <= '1'; f_rem <= THF(cv_idx);
          end if;
        else
          f_rem <= f_rem - 1;
        end if;
        if fire_en = '1' then
          v25 <= v25 + resize(pr25a(33 downto 20), 24);
        elsif f_q = '1' then
          v25 <= v25 - resize(pr25b(33 downto 20), 24);
        end if;
        if f_q = '1' then v182 := signed(resize(v25, 26)); else v182 := (others => '0'); end if;
        f_lp <= f_lp + shift_right(v182 - f_lp, 5);
        f_hp <= v182 - f_lp;

        -- mezcla (ganancias 4255 por voltio y R34/R40/R43)
        tn_t := TOUT(to_integer(vol) * 8 + to_integer(tcnt(3 downto 3)) * 4 + to_integer(tcnt(2 downto 2)) * 2 + to_integer(tcnt(0 downto 0)));
        bg_t := to_integer(pbg(27 downto 12));
        t1   := to_integer(pfire(34 downto 14));
        s := tn_t + bg_t + t1 + to_integer(hit_term);
        if s > 2097151 then s := 2097151; elsif s < -2097152 then s := -2097152; end if;
        -- paso bajo de dos polos (~15 kHz) antes de la decimacion: el amplificador real no deja
        -- pasar el tono ultrasonico (pitch 0xFF) y, muestreado a 48 kHz, se oiria como un pitido
        lp1 <= lp1 + shift_right(to_signed(s, 26) - lp1, 4);
        lp2 <= lp2 + shift_right(lp1 - lp2, 4);
        s := to_integer(lp2(21 downto 0));
        sum_q <= to_signed(s, 22);
        y := (s - to_integer(shift_right(dcv, 4))) / 128;
        if y > 127 then y := 127; elsif y < -128 then y := -128; end if;
        audio <= std_logic_vector(to_unsigned(y + 128, 8));
      end if;

      -- ---------------------------------------------------------------- 48 kHz (secuencia de pasos)
      if ena48 = '1' then st <= 0; end if;
      if st /= 15 then st <= st + 1; end if;
      case st is
        when 0 =>
          -- bloqueo de continua (C46: 10 ms)
          dcv <= dcv + shift_right(shift_left(resize(sum_q, 26), 4) - dcv, 9);
          -- golpe: V155 = C21 si el 4066 conduce
          if nbit = '1' then hit_in <= signed(resize(vc21, 32)); else hit_in <= (others => '0'); end if;
          svf_lp <= svf_lp + resize(m1(47 downto 16), 32);
        when 2 =>
          svf_hp <= hit_in - svf_lp - resize(m2(47 downto 16), 32);
        when 5 =>
          svf_bp <= svf_bp + resize(m3(47 downto 16), 32);
        when 8 =>
          hit_term <= resize(m4(37 downto 14), 24);
          -- C28: se descarga con FIRE, se recarga sin FIRE (R47 2,2k, 47 uF)
          if fire_en = '1' then
            v28 <= v28 - resize(pr28a(33 downto 20), 24);
          else
            v28 <= v28 + resize(pr28b(33 downto 20), 24);
          end if;
        when 11 =>
          cvq := resize(pr28c(33 downto 10), 32);
          if nbit = '1' then cvq := cvq + to_unsigned(V072, 32); end if;
          ci := to_integer(cvq(31 downto 15));
          if ci > 127 then ci := 127; end if;
          cv_idx <= ci;
        when others => null;
      end case;

      -- ---------------------------------------------------------------- reinicio
      if rst = '1' then
        hit_en <= '0'; fire_en <= '0'; pitch <= x"FF"; vol <= "00";
        bg_en <= "000"; lfobits <= "0000";
      end if;
    end if;
  end process;
end architecture;
