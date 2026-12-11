import re
p='src/core/arc_gal_snd.vhd'
s=open(p,encoding='utf-8').read()
s=re.sub(r"(m\d) <= resize\((svf_\w+(?:\(31 downto 6\))?), 48\) \* to_signed\((\d+), 48\);",
         lambda m: f"{m[1]} <= resize({m[2]} * to_signed({m[3]}, 17), 48);", s)
s=s.replace("pfire <= resize(f_hp(25 downto 6) * 4833, 35);","pfire <= resize(f_hp(25 downto 6) * to_signed(4833, 14), 35);")
open(p,'w',encoding='utf-8').write(s)
