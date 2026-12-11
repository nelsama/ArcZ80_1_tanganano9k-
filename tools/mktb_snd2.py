s=open('sim/tb_snd.vhd').read()
s=s.replace('entity tb_snd is end;','entity tb_snd2 is generic (SC : integer := 0); end;').replace('architecture sim of tb_snd is','architecture sim of tb_snd2 is')
a=s.index('    -- 0..100 ms'); b=s.index('    done <= true')
body='''    if SC = 0 then
      w(16#7800#, 16#80#); w(16#6806#, 1); w(16#6807#, 1); wait for 60 ms;
    elsif SC = 1 then
      w(16#6004#, 1); w(16#6800#, 1); w(16#6801#, 1); w(16#6802#, 1); wait for 700 ms;
    elsif SC = 2 then
      w(16#6803#, 1); wait for 100 ms; w(16#6803#, 0); wait for 400 ms;
    else
      w(16#6805#, 1); wait for 10 ms; w(16#6805#, 0); wait for 500 ms;
    end if;
'''
s=s[:a]+body+s[b:]
s=s.replace('"build/snd/audio.txt"','"build/snd2/a" & integer\'image(SC) & ".txt"')
open('sim/tb_snd2.vhd','w').write(s)
