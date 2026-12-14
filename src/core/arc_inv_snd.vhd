-- Sonido de Space Invaders: reproduccion de muestras de 8 bits desde la PSRAM (pagina 0, desde 0x2000).
-- 7 canales (UFO, disparo, bonus: por nivel; explosion, golpe, platillo, flota: por flanco), 48 kHz,
-- un motor secuencial con el estado de cada canal en un anillo. Las muestras las genera tools/mkinvsnd.py.
library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.arc_inv_snd_tab.all;

entity arc_inv_snd is
  port (
    clk      : in  std_logic;
    rst      : in  std_logic;
    snd1     : in  std_logic_vector(7 downto 0);   -- puerto 3
    snd2     : in  std_logic_vector(7 downto 0);   -- puerto 5
    gfx_req  : out std_logic;                      -- toggle
    gfx_a    : out std_logic_vector(15 downto 0);
    gfx_ack  : in  std_logic;                      -- toggle asincrono (clk_mem)
    gfx_d    : in  std_logic_vector(15 downto 0);
    audio    : out std_logic_vector(7 downto 0)    -- sin signo, 128 = silencio
  );
end entity;

architecture rtl of arc_inv_snd is
  constant TICK : integer := 516;                 -- 24,75 MHz / 516 = 47,965 kHz
  subtype ent_t is std_logic_vector(31 downto 0); -- 31 act, 30:27 seg, 26:11 ptr, 10:8 dc, 7:0 s
  type ring_t is array (0 to 6) of ent_t;
  signal ring   : ring_t := (others => (others => '0'));
  signal tcnt   : integer range 0 to TICK - 1 := 0;
  signal warm   : unsigned(7 downto 0) := (others => '0');
  type st_t is (S_IDLE, S_DEC, S_REQ, S_WAIT, S_FIN);
  signal st     : st_t := S_IDLE;
  signal ci     : unsigned(2 downto 0) := (others => '0');
  signal c_act  : std_logic;
  signal c_seg  : unsigned(3 downto 0);
  signal c_ptr  : unsigned(15 downto 0);
  signal c_dc   : unsigned(2 downto 0);
  signal c_s    : signed(7 downto 0);
  signal prev1, prev2 : std_logic_vector(7 downto 0) := (others => '0');
  signal acc    : signed(10 downto 0) := (others => '0');
  signal req_t  : std_logic := '0';
  signal a_r    : std_logic_vector(15 downto 0) := (others => '0');
  signal ack_s  : std_logic_vector(2 downto 0) := (others => '0');
  signal ack_ref: std_logic := '0';
  signal aud_r  : std_logic_vector(7 downto 0) := x"80";
  signal mute_r : std_logic := '0';
begin
  gfx_req <= req_t;
  gfx_a   <= a_r;
  audio   <= aud_r;

  process(clk)
    variable rise1, rise2 : std_logic_vector(7 downto 0);
    variable lvl, edge, go : std_logic;
    variable sg : unsigned(3 downto 0);
    variable ent : ent_t;
    variable ps : unsigned(15 downto 0);
    variable a : std_logic;
    variable sv : signed(10 downto 0);
    variable fl : integer range 0 to 3;
    variable b : std_logic_vector(7 downto 0);
  begin
    if rising_edge(clk) then
      ack_s <= ack_s(1 downto 0) & gfx_ack;
      rise1 := snd1 and not prev1;
      rise2 := snd2 and not prev2;

      if rst = '1' then
        ring <= (others => (others => '0'));
        st <= S_IDLE; warm <= (others => '0'); tcnt <= 0; ci <= (others => '0');
        prev1 <= (others => '0'); prev2 <= (others => '0');
      else
        if tcnt = TICK - 1 then tcnt <= 0; else tcnt <= tcnt + 1; end if;
        case st is
          when S_IDLE =>
            if tcnt = TICK - 1 then
              if warm /= x"FF" then
                warm <= warm + 1;
                prev1 <= snd1; prev2 <= snd2;
              else
                ci <= (others => '0'); acc <= (others => '0'); mute_r <= not snd1(5);
                ent := ring(0);
                c_act <= ent(31); c_seg <= unsigned(ent(30 downto 27)); c_ptr <= unsigned(ent(26 downto 11));
                c_dc <= unsigned(ent(10 downto 8)); c_s <= signed(ent(7 downto 0));
                st <= S_DEC;
              end if;
            end if;

          when S_DEC =>
            -- arranque / parada segun las entradas
            lvl := '0'; edge := '0'; sg := (others => '0');
            fl := 0;
            if rise2(1) = '1' then fl := 1; end if;
            if rise2(2) = '1' then fl := 2; end if;
            if rise2(3) = '1' then fl := 3; end if;
            case to_integer(ci) is
              when 0 => lvl := snd1(0); sg := to_unsigned(0, 4);
              when 1 => lvl := snd1(1); sg := to_unsigned(1, 4);
              when 2 => lvl := snd1(4); sg := to_unsigned(2, 4);
              when 3 => edge := rise1(2); sg := to_unsigned(3, 4);
              when 4 => edge := rise1(3); sg := to_unsigned(4, 4);
              when 5 => edge := rise2(4); sg := to_unsigned(5, 4);
              when others => edge := rise2(0) or rise2(1) or rise2(2) or rise2(3);
                             sg := to_unsigned(6 + fl, 4);
            end case;
            go := '0';
            a := c_act;
            if ci < 3 then
              if lvl = '0' then a := '0'; c_s <= (others => '0');
              elsif c_act = '0' then go := '1'; end if;
            elsif edge = '1' then go := '1';
            end if;
            if go = '1' then
              a := '1'; c_seg <= sg; c_ptr <= SEG_BASE(to_integer(sg)); c_dc <= (others => '0');
            end if;
            c_act <= a;
            ps := c_ptr;
            if go = '1' then ps := SEG_BASE(to_integer(sg)); end if;
            if a = '1' then
              if go = '0' and c_dc /= 0 then
                c_dc <= c_dc - 1; st <= S_FIN;
              else
                -- siguiente muestra: fin de segmento?
                if ps = SEG_END(to_integer(c_seg)) and go = '0' then
                  if SEG_LOOP(to_integer(c_seg)) = '1' then
                    ps := SEG_BASE(to_integer(c_seg));
                    c_ptr <= ps; a_r <= std_logic_vector(ps(15 downto 1)) & '0';
                    req_t <= not req_t; ack_ref <= ack_s(1); st <= S_WAIT;
                  else
                    c_act <= '0'; c_s <= (others => '0'); st <= S_FIN;
                  end if;
                else
                  a_r <= std_logic_vector(ps(15 downto 1)) & '0';
                  req_t <= not req_t; ack_ref <= ack_s(1); st <= S_WAIT;
                end if;
                -- c_ptr se avanza al capturar el dato
                c_ptr <= ps;
              end if;
            else
              st <= S_FIN;
            end if;

          when S_REQ =>
            st <= S_WAIT;

          when S_WAIT =>
            if ack_s(1) /= ack_ref then
              if c_ptr(0) = '1' then b := gfx_d(15 downto 8); else b := gfx_d(7 downto 0); end if;
              c_s <= signed(b);
              c_ptr <= c_ptr + 1;
              c_dc <= SEG_DIV(to_integer(c_seg));
              st <= S_FIN;
            end if;

          when S_FIN =>
            if c_act = '1' then sv := resize(c_s, 11); else sv := (others => '0'); end if;
            acc <= acc + sv;
            ring(0 to 5) <= ring(1 to 6);
            ring(6) <= c_act & std_logic_vector(c_seg) & std_logic_vector(c_ptr) & std_logic_vector(c_dc) &
                       std_logic_vector(c_s);
            if ci = 6 then
              prev1 <= snd1; prev2 <= snd2;
              st <= S_IDLE;
            else
              ci <= ci + 1;
              ent := ring(1);
              c_act <= ent(31); c_seg <= unsigned(ent(30 downto 27)); c_ptr <= unsigned(ent(26 downto 11));
              c_dc <= unsigned(ent(10 downto 8)); c_s <= signed(ent(7 downto 0));
              st <= S_DEC;
            end if;
        end case;

        -- salida al final de la pasada (acc ya incluye el canal 6 un ciclo despues de S_FIN)
        if st = S_IDLE and ci = 6 and tcnt = 0 then null; end if;
      end if;
    end if;
  end process;

  -- registro de salida: se actualiza al empezar la pasada siguiente (acc completa)
  process(clk)
    variable v : signed(10 downto 0);
  begin
    if rising_edge(clk) then
      if (st = S_IDLE) and (tcnt = TICK - 1) then
        v := acc;
        if v > 127 then v := to_signed(127, 11); end if;
        if v < -127 then v := to_signed(-127, 11); end if;
        if mute_r = '1' then v := (others => '0'); end if;
        aud_r <= std_logic_vector(unsigned(std_logic_vector(v(7 downto 0))) + 128);
      end if;
    end if;
  end process;
end architecture;
