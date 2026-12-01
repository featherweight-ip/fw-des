# Q5 (plan D1.4): which shape each goal picks, estimate vs place-and-route.
# Numbers: syn/results-q5.md (est: syn/d1_estimate.py; pnr: syn/qor_table.py rows).
# shape: (lut est, lut pnr, MHz est, MHz pnr, rate)  -- not registered; s6
S = {"rpc1": (765, 805, 137.6, 106.6, 1/17), "rpc2": (1196, 1488, 98.5, 72.2, 1/9),
     "rpc4": (2136, 2735, 50.5, 45.5, 1/5), "rpc8": (3820, 5888, 24.9, 24.4, 1/3),
     "rpc0": (6538, 9542, 292.7, 293.7, 1/2), "pl9-skid": (5768, 3848, 142.2, 144.7, 1.0)}
import sys
# period margin on the estimate (D1.4.2): pnr period / est period was 0.98-1.37 here
M = float(sys.argv[1]) if len(sys.argv) > 1 else 1.0
def pick(P, R, i):
    ok = [(v[i], k) for k, v in S.items() if 1000 / v[2 + i] * (M if i == 0 else 1) <= P and v[4] >= R]
    return min(ok)[1] if ok else None
dis = []; n = 0
for P10 in range(30, 460, 5):
    P = P10 / 10
    for R in (0.05, 0.1, 0.2, 0.3, 0.5, 1.0):
        n += 1; a, b = pick(P, R, 0), pick(P, R, 1)
        if a != b: dis.append((P, R, a, b))
print(n, "goals,", len(dis), "differ")
import itertools
for k, g in itertools.groupby(dis, key=lambda x: (x[1], x[2], x[3])):
    g = list(g); print(f"rate>={k[0]}: est {k[1]} / pnr {k[2]} for period {g[0][0]}-{g[-1][0]} ns")
