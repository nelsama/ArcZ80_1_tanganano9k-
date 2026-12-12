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
--
-- Organizacion (version de bajo coste):
--   * ruta RAPIDA (1,536 MHz): solo contadores, comparaciones y sumas/desplazamientos: tono, LFO,
--     tres 555 del fondo, 555 del disparo con su troceado, filtros de salida.
--   * ruta LENTA (48 kHz): todos los condensadores y filtros RC (C21, C25, C28, filtro de estado
--     variable del golpe). Un unico multiplicador (un DSP) compartido en el tiempo, diez operaciones
--     de tres ciclos cada una: caben de sobra en los ~515 ciclos de cada muestra.
--   * el fondo no multiplica: la ganancia de VOL se aplica a la entrada del filtro C20 (lineal).
--   * el troceado del disparo no multiplica: la ganancia se aplica a V25 una vez por muestra.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.arc_gal_snd_tab.all;

entity arc_gal_snd is
  port (
    clk    : in  std_logic;
    rst    : in  std_logic;
    wr     : in  std_logic;                       -- escritura de la CPU (puede durar varios ciclos)
    a      : in  std_logic_vector(15 downto 0);
    d      : in  std_logic_vector(7 downto 0);
    audio  : out std_logic_vector(7 downto 0)     -- sin signo, 128 = silencio
  );
end entity;

architecture rtl of arc_gal_snd is
  constant NCO_INC  : unsigned(23 downto 0) := to_unsigned(4164817, 24);      -- 6,144 MHz a 24,75 MHz (2^24 * 6,144/24,75)
  constant V34      : integer := 3565158;     -- 3,4 V en Q4.20
  constant V4       : integer := 4194304;     -- 4 V
  constant V072     : integer := 756356;      -- 0,7213 V

  signal nco        : unsigned(23 downto 0) := (others => '0');
  signal cnt7       : integer range 0 to 3124 := 0;   -- 24,75 MHz / 3125 = 7920 Hz exactos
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
  signal nbit_p     : std_logic := '0';       -- valor anterior (el que usa C21 en el modelo)
  signal c21_pend   : std_logic := '0';
  signal c21_nb     : std_logic := '0';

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
  signal v120f      : signed(27 downto 0) := (others => '0');       -- V120 ya con la ganancia de VOL, x 2^12

  -- golpe
  signal hit_en     : std_logic := '0';
  signal vc21       : unsigned(23 downto 0) := (others => '0');
  signal c21_dch    : unsigned(23 downto 0) := (others => '0');
  signal svf_lp     : signed(23 downto 0) := (others => '0');
  signal svf_bp     : signed(23 downto 0) := (others => '0');
  signal svf_hp     : signed(23 downto 0) := (others => '0');
  signal hit_term   : signed(23 downto 0) := (others => '0');
  signal hit_in     : signed(23 downto 0) := (others => '0');

  -- disparo
  signal fire_en    : std_logic := '0';
  signal v28        : unsigned(23 downto 0) := to_unsigned(V4, 24);
  signal cv_idx     : integer range 0 to 127 := 100;
  signal f_q        : std_logic := '0';
  signal f_rem      : integer range 0 to 1023 := 0;
  signal v25        : unsigned(23 downto 0) := (others => '0');
  signal v25g       : signed(17 downto 0) := (others => '0');       -- V25 con la ganancia de la mezcla
  signal qcnt       : integer range 0 to 63 := 0;
  signal qcnt_s     : integer range 0 to 63 := 0;
  signal f_lp       : signed(23 downto 0) := (others => '0');
  signal f_hp       : signed(23 downto 0) := (others => '0');

  -- salida
  signal lp1, lp2   : signed(25 downto 0) := (others => '0');
  signal sum_q      : signed(21 downto 0) := (others => '0');
  signal dcv        : signed(25 downto 0) := (others => '0');       -- x16

  -- multiplicador compartido y secuencia lenta
  signal a_q        : signed(24 downto 0) := (others => '0');
  signal b_q        : signed(17 downto 0) := (others => '0');
  signal mul_p      : signed(42 downto 0) := (others => '0');
  signal st         : integer range 0 to 31 := 31;
begin

  p_main : process(clk)
    variable gs     : std_logic;
    variable ncox   : unsigned(24 downto 0);
    variable vsf    : integer;
    variable gf     : integer;
    variable cvq    : unsigned(31 downto 0);
    variable ci     : integer;
    variable ph     : integer;
    variable v182   : signed(23 downto 0);
    variable tn_t, bg_t, t1, s, y : integer;
    variable vcn    : unsigned(23 downto 0);
    variable tmp44  : signed(43 downto 0);
    variable ddis   : unsigned(23 downto 0);
  begin
    if rising_edge(clk) then
      -- ---------------------------------------------------------------- relojes
      ncox := ('0' & nco) + ('0' & NCO_INC);
      nco  <= ncox(23 downto 0);
      tick <= ncox(24); ena <= '0'; ena48 <= '0'; ena7 <= '0';
      if cnt7 = 3124 then cnt7 <= 0; ena7 <= '1'; else cnt7 <= cnt7 + 1; end if;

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

      -- ---------------------------------------------------------------- 2V (7920 Hz): ruido
      if ena7 = '1' then
        nbit_p   <= nbit;
        nbit     <= lfsr(0);
        c21_pend <= '1';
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
        -- V120 (media de las tres salidas, 1,5 V cada una, con paso bajo C20 de 0,33 ms) ya multiplicada por
        -- la ganancia de VOL: gf = 1,5 * CBG(vol) * 2^12 (la ganancia es lineal y se aplica a la entrada)
        gf  := CBG(to_integer(vol)) * 6144;
        vsf := 0;
        for i in 0 to 2 loop
          if o_q(i) = '1' then vsf := vsf + gf; end if;
        end loop;
        v120f <= v120f + shift_right(to_signed(vsf, 28) - v120f, 9);

        -- disparo: 555 7S, troceado de C25
        if f_rem = 0 then
          if f_q = '1' then
            f_q <= '0'; f_rem <= TLOF;
          else
            f_q <= '1'; f_rem <= THF(cv_idx);
          end if;
        else
          f_rem <= f_rem - 1;
        end if;
        if f_q = '1' and qcnt < 63 then qcnt <= qcnt + 1; end if;
        if f_q = '1' then v182 := shift_left(resize(v25g, 24), 6); else v182 := (others => '0'); end if;
        f_lp <= f_lp + shift_right(v182 - f_lp, 5);
        f_hp <= v182 - f_lp;

        -- mezcla (ganancias 4255 por voltio y R34/R40/R43)
        tn_t := TOUT(to_integer(vol) * 8 + to_integer(tcnt(3 downto 3)) * 4 + to_integer(tcnt(2 downto 2)) * 2 + to_integer(tcnt(0 downto 0)));
        bg_t := to_integer(shift_right(v120f, 12));
        t1   := to_integer(shift_right(f_hp, 6));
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

      -- ---------------------------------------------------------------- 48 kHz: secuencia lenta
      -- multiplicador compartido: en el estado 3k se cargan los operandos, en 3k+1 se multiplica y
      -- en 3k+2 se consume el producto
      mul_p <= a_q * b_q;
      if ena48 = '1' then
        st <= 0;
        -- bloqueo de continua (C46: 10 ms)
        dcv <= dcv + shift_right(shift_left(resize(sum_q, 26), 4) - dcv, 9);
        qcnt_s <= qcnt;
        qcnt   <= 0;
      elsif st /= 31 then
        st <= st + 1;
      end if;

      if ena48 = '0' then
      case st is
        -- k0: LP += BP * 1438 / 2^16
        when 0 =>
          a_q <= resize(svf_bp, 25); b_q <= to_signed(1438, 18);
        when 2 =>
          svf_lp <= svf_lp + resize(mul_p(42 downto 16), 24);
          if nbit = '1' then hit_in <= signed(resize(vc21, 24)); else hit_in <= (others => '0'); end if;
        -- k1: HP = IN - LP - BP * 26482 / 2^16
        when 3 =>
          a_q <= resize(svf_bp, 25); b_q <= to_signed(26482, 18);
        when 5 =>
          svf_hp <= hit_in - svf_lp - resize(mul_p(42 downto 16), 24);
        -- k2: BP += HP * 1438 / 2^16
        when 6 =>
          a_q <= resize(svf_hp, 25); b_q <= to_signed(1438, 18);
        when 8 =>
          svf_bp <= svf_bp + resize(mul_p(42 downto 16), 24);
        -- k3: salida del golpe = BP * 11700 / 2^20
        when 9 =>
          a_q <= resize(svf_bp(23 downto 6), 25); b_q <= to_signed(11700, 18);
        when 11 =>
          hit_term <= resize(mul_p(37 downto 14), 24);
        -- k4: C28 (R47 2,2k, 47 uF): se descarga con FIRE, se recarga sin FIRE
        when 12 =>
          a_q <= signed(resize(v28, 25)); b_q <= to_signed(211, 18);
        when 14 =>
          if fire_en = '1' then
            v28 <= v28 - unsigned(resize(mul_p(42 downto 20), 24));
          else
            tmp44 := to_signed(V4 * 211, 44) - resize(mul_p, 44);
            v28 <= v28 + unsigned(tmp44(43 downto 20));
          end if;
        -- k5: tension de control del 555 del disparo
        when 15 =>
          a_q <= signed(resize(v28, 25)); b_q <= to_signed(839, 18);
        when 17 =>
          cvq := unsigned(resize(mul_p(41 downto 10), 32));
          if nbit = '1' then cvq := cvq + to_unsigned(V072, 32); end if;
          ci := to_integer(cvq(31 downto 15));
          if ci > 127 then ci := 127; end if;
          cv_idx <= ci;
        -- k6: C25: carga con FIRE por R90 (1k), si no se descarga por R41 mientras conduce el 555
        when 18 =>
          if fire_en = '1' then
            a_q <= to_signed(V34, 25) - signed(resize(v25, 25)); b_q <= to_signed(21856, 18);
          else
            a_q <= signed(resize(v25, 25)); b_q <= to_signed(7 * qcnt_s, 18);
          end if;
        when 20 =>
          if fire_en = '1' then
            v25 <= v25 + unsigned(resize(mul_p(42 downto 20), 24));
          else
            v25 <= v25 - unsigned(resize(mul_p(42 downto 20), 24));
          end if;
        -- k7: ganancia de la mezcla aplicada a V25 (6500 / 2^20)
        when 21 =>
          a_q <= signed(resize(v25, 25)); b_q <= to_signed(6500, 18);
        when 23 =>
          v25g <= signed(resize(unsigned(mul_p(37 downto 20)), 18));
        -- k8/k9: C21 (solo una vez por cada pulso de 2V)
        when 24 =>
          if c21_pend = '1' then
            c21_pend <= '0';
            c21_nb   <= nbit_p;
            a_q <= to_signed(V34, 25) - signed(resize(vc21, 25)); b_q <= to_signed(57, 18);
          else
            st <= 31;
          end if;
        when 26 =>
          c21_dch <= unsigned(mul_p(33 downto 10));
        when 27 =>
          a_q <= signed(resize(vc21, 25)); b_q <= to_signed(342, 18);
        when 29 =>
          vcn := vc21;
          if hit_en = '1' then vcn := vcn + c21_dch; end if;
          ddis := unsigned(resize(mul_p(42 downto 20), 24));
          if c21_nb = '1' then vcn := vcn - ddis; end if;
          vc21 <= vcn;
        when others => null;
      end case;
      end if;

      -- ---------------------------------------------------------------- reinicio
      if rst = '1' then
        hit_en <= '0'; fire_en <= '0'; pitch <= x"FF"; vol <= "00";
        bg_en <= "000"; lfobits <= "0000";
      end if;
    end if;
  end process;
end architecture;
