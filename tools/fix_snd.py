p='src/core/arc_gal_snd.vhd'
s=open(p,encoding='utf-8').read()
rep={
"pr21a <= resize((to_unsigned(V34, 24) - vc21) * 57, 34);":"pr21a <= resize(resize(to_unsigned(V34, 24) - vc21, 34) * 57, 34);",
"pr21b <= resize(vc21 * 342, 34);":"pr21b <= resize(resize(vc21, 34) * 342, 34);",
"pr25a <= resize((to_unsigned(V34, 24) - v25) * 683, 34);":"pr25a <= resize(resize(to_unsigned(V34, 24) - v25, 34) * 683, 34);",
"pr25b <= resize(v25 * 7, 34);":"pr25b <= resize(resize(v25, 34) * 7, 34);",
"pr28a <= resize(v28 * 211, 34);":"pr28a <= resize(resize(v28, 34) * 211, 34);",
"pr28b <= resize((to_unsigned(V4, 24) - v28) * 211, 34);":"pr28b <= resize(resize(to_unsigned(V4, 24) - v28, 34) * 211, 34);",
"pr28c <= resize(v28 * 839, 34);":"pr28c <= resize(resize(v28, 34) * 839, 34);",
"m1 <= resize(svf_bp, 48) * 1438;":"m1 <= resize(svf_bp, 48) * to_signed(1438, 48);",
"m2 <= resize(svf_bp, 48) * 26482;":"m2 <= resize(svf_bp, 48) * to_signed(26482, 48);",
"m3 <= resize(svf_hp, 48) * 1438;":"m3 <= resize(svf_hp, 48) * to_signed(1438, 48);",
"m4 <= resize(svf_bp(31 downto 6), 48) * 10423;":"m4 <= resize(svf_bp(31 downto 6), 48) * to_signed(10423, 48);",
}
for k,v in rep.items():
    assert k in s,k
    s=s.replace(k,v)
open(p,'w',encoding='utf-8').write(s)
