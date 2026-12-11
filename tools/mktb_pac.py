s=open('sim/tb_gal.vhd').read()
s=s.replace('tb_gal','tb_pac').replace("gal_mode => '1'","gal_mode => '0'")
a=s.index('    variable k : integer := 0;'); b=s.index('    wait for 40 ms;')
body='''    file fe : text open read_mode is "build/rt/pev.txt";
    variable xv : std_logic_vector(3 downto 0);
    variable av : std_logic_vector(11 downto 0);
    variable k : integer := 0;
  begin
    while not endfile(f) loop
      readline(f, l); hread(l, x); m(k) := x; k := k + 1;
    end loop;
    wait for 1 us;
    for i in 0 to 8191 loop ld(1, i, m(i)); end loop;
    for i in 0 to 8191 loop ld(2, i, m(8192 + i)); end loop;
    for i in 0 to 255 loop ld(3, i, m(16384 + i)); end loop;
    for i in 0 to 31 loop ld(3, 512 + i, m(16384 + 256 + i)); end loop;
    while not endfile(fe) loop
      readline(fe, l); hread(l, xv); hread(l, av); hread(l, x);
      ev(xv(0), to_integer(unsigned(av)), x);
    end loop;
'''
s=s[:a]+body+s[b:]
s=s.replace('"build/rt/frame.txt"','"build/rt/pframe.txt"').replace('wait for 40 ms;\n    cap','wait for 20 ms;\n    cap')
open('sim/tb_pac.vhd','w').write(s)
