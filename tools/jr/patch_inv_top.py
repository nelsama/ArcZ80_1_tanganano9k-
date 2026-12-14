import sys; sys.path.insert(0,'tools/jr')
from patchlib import patch
patch('src/top/ARC_top.vhd',[
("      O_GFX_D    => gfx_d,\n      O_MACHINE  => machine,\n",
 "      O_GFX_D    => gfx_d,\n      O_IV_WE    => iv_we,\n      O_IV_A     => iv_a,\n      O_IV_D     => iv_d,\n      I_IV_Q     => iv_q,\n      O_MACHINE  => machine,\n"),
("  gal_mode <= '1' when machine = \"11\" else '0';\n",
 """  gal_mode <= '1' when machine = "11" else '0';
  inv_mode <= '1' when (machine = "10") and (mc_mode = '1') else '0';

  -- RAM de Space Invaders (puerto A: CPU; puerto B: renderizador)
  u_ivram : entity work.arc_inv_ram
    port map (
      clk_a => core_clk25, we_a => iv_we, a_a => iv_a, d_a => iv_d, q_a => iv_q,
      clk_b => clk_pix, a_b => iv_ra, q_b => iv_rq);
"""),
("      gal_mode => gal_mode,\n","      gal_mode => gal_mode,\n      inv_mode => inv_mode,\n      iv_ra    => iv_ra,\n      iv_rq    => iv_rq,\n"),
])
