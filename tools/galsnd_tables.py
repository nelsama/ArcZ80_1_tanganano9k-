# Tablas del sonido de Galaxian segun el esquematico (valores = galaxian_a.cpp de MAME 0.289)
# -> src/core/arc_gal_snd_tab.vhd
import math, sys
sys.path.insert(0, 'tools/mame_ref')
import galsnd_model as m
TICK = 1.536e6
K = 4255                                    # cuentas (16 bits de MAME) por voltio en el nodo 279, medido contra MAME
RA, RC, RC10, RD, RBG = 33e3, 22e3, 10e3, 15e3, 5.1e3
def tone_out(vol, bits):
    qa, qc, qd = bits & 1, (bits >> 1) & 1, (bits >> 2) & 1
    g = 1/RA + 1/RC + (1/RC10 if vol & 1 else 0) + (1/RC10*0) + (1/RD if vol & 2 else 0) + 1/RBG
    num = 4.0 * (qa/RA + qc/RC + (qc/RC10 if vol & 1 else 0) + (qd/RD if vol & 2 else 0))
    return round(K * num / g)
def cbg(vol):
    g = 1/RA + 1/RC + (1/RC10 if vol & 1 else 0) + (1/RD if vol & 2 else 0) + 1/RBG
    return round(K * (1/RBG) / g)
TOUT = [tone_out(v, b) for v in range(4) for b in range(8)]
CBG = [cbg(v) for v in range(4)]
LFOINC = [round(2**32 / (m.lfo_period(b) * TICK)) for b in range(16)]
THI = [[max(8, round(m.thigh(i, m.cv_of((j + 0.5) / 128)) * TICK)) for j in range(128)] for i in range(3)]
TLO = [round(m.tlow(i) * TICK) for i in range(3)]
def thf(cv):
    r1, r2, c = 10e3, 22e3, 0.01e-6
    if cv < 0.02: cv = 0.02
    if cv > 4.9: cv = 4.9
    return max(8, round((r1 + r2) * c * math.log((5 - cv/2) / (5 - cv)) * TICK))
THF = [thf((j + 0.5) / 32) for j in range(128)]
TLOF = round(22e3 * 0.01e-6 * math.log(2) * TICK)
L = ["-- GENERADO por tools/galsnd_tables.py (sonido de Galaxian, esquematico / MAME 0.289)",
     "package arc_gal_snd_tab is",
     "  type i32_t  is array (natural range <>) of integer;",
     "  constant TOUT   : i32_t(0 to 31) := (" + ", ".join(map(str, TOUT)) + ");",
     "  constant CBG    : i32_t(0 to 3)  := (" + ", ".join(map(str, CBG)) + ");",
     "  constant LFOINC : i32_t(0 to 15) := (" + ", ".join(map(str, LFOINC)) + ");",
     "  constant THI0   : i32_t(0 to 127) := (" + ", ".join(map(str, THI[0])) + ");",
     "  constant THI1   : i32_t(0 to 127) := (" + ", ".join(map(str, THI[1])) + ");",
     "  constant THI2   : i32_t(0 to 127) := (" + ", ".join(map(str, THI[2])) + ");",
     "  constant TLO0   : integer := %d;" % TLO[0],
     "  constant TLO1   : integer := %d;" % TLO[1],
     "  constant TLO2   : integer := %d;" % TLO[2],
     "  constant THF    : i32_t(0 to 127) := (" + ", ".join(map(str, THF)) + ");",
     "  constant TLOF   : integer := %d;" % TLOF,
     "end package;"]
open("src/core/arc_gal_snd_tab.vhd", "w").write("\n".join(L) + "\n")
print("TOUT", TOUT); print("CBG", CBG); print("LFOINC", LFOINC); print("TLO", TLO, TLOF, "THI0", THI[0][0], THI[0][-1], "THF", THF[0], THF[-1])
print("nco7", round(7920*2**32/23.625e6))
