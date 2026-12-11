"""Self-tests of the four-frame pieces (PyTorch) on exact fields: what goes in is the truth, so what comes out can
be held against the truth. No network is run.

    PY=~/np-scratch-int/n-frame/learned-ceiling/venv-torch/bin/python
    $PY -I truth/estimators/selftest.py

    unwind   a pair's exact half-way fields, read on a frame's own pixels (ifnet.from_first, from_second), against
             the exact frame-to-frame motion
    seed     exact leads and exact in-between motions give the exact accelerations (ifnet.measured)
    bend     the law's bend from exact accelerations against the true one, at three times between the frames:
             exact on a quadratic or cubic path; and the miss of the paper's two one-sided parabolas beside it
    trust    a true lead is trusted and a lead into another shot (a cut) is not (ifnet.trust)
    agree    two accelerations that are the same are kept whole, one that stands alone is not (ifnet.seed)

Everything is judged where the point can be seen in all four frames, away from the frame's edge. Where one thing
passes in front of another the fields are torn, and a point beside the tear can be read from the wrong side of it:
there the test asks only that nearly every point is right, and prints the share.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))

import numpy as np                                                                   # noqa: E402
import torch                                                                         # noqa: E402

from truth import suite                                                              # noqa: E402
from truth.estimators.ifnet import bend, from_first, from_second, measured, seed, trust, warp  # noqa: E402

EDGE = 48                                            # px of the frame's border left out


def t64(x):
    return torch.from_numpy(np.ascontiguousarray(x)).double()[None]


def inner(mask):
    m = np.zeros_like(mask)
    m[EDGE:-EDGE, EDGE:-EDGE] = mask[EDGE:-EDGE, EDGE:-EDGE]
    return torch.from_numpy(m)


def err(got, want, mask):
    d = torch.linalg.vector_norm(got - want, dim=1)[0][mask]
    return float(d.mean()), float(d.max()), float((d < 0.01).double().mean())


def case_tests(cid, exact, torn=False):
    """exact: the path is a polynomial of degree three or less, so the law must be right to rounding. torn: things
    pass in front of each other."""
    case = suite.CASES[cid]
    sc, out, ok = case.scene, [], True
    a, b = sc.flows(2.0, [1.0, 3.0]), sc.flows(3.0, [2.0, 4.0])
    tol = 1e-6 if exact else 0.05
    fine = (lambda e: e[2] > 0.97) if torn else (lambda e: e[1] < tol)
    show = (lambda e: "%.1f%% of points within 0.01 px" % (100.0 * e[2])) if torn else (lambda e: "worst %.2e px" % e[1])

    # unwind: the pairs 1-2, 2-3 and 3-4, each from its exact half-way fields
    worst = None
    for t0, how, want, seen in ((2.0, from_first, a["flow"][1], a["valid"] & a["vis"][1]),
                                (1.0, from_second, a["flow"][0], a["valid"] & a["vis"][0]),
                                (3.0, from_first, b["flow"][1], b["valid"] & b["vis"][1])):
        h = sc.flows(t0 + 0.5, [t0, t0 + 1.0])
        e = err(how(torch.cat((t64(h["flow"][0]), t64(h["flow"][1])), 1), rounds=6), t64(want), inner(seen))
        worst = e if worst is None or (e[2], -e[1]) < (worst[2], -worst[1]) else worst
    ok &= fine(worst)
    out.append("unwind %s %s" % ("ok  " if fine(worst) else "FAIL", show(worst)))

    for tau in (2.25, 2.5, 2.75):
        w = tau - 2.0
        f = sc.flows(tau, [1.0, 2.0, 3.0, 4.0])
        f1, f2, f3, f4 = (t64(x) for x in f["flow"])
        seen = inner(f["valid"] & f["vis"][0] & f["vis"][1] & f["vis"][2] & f["vis"][3])
        acc = torch.cat((f1 - 2.0 * f2 + f3, f2 - 2.0 * f3 + f4), 1)
        one = torch.ones_like(f1[:, :1])
        lead = (torch.cat((t64(a["flow"][0]), one), 1), torch.cat((t64(b["flow"][1]), one), 1), torch.ones(1, 2, dtype=torch.bool))
        mean, jerk, sure = measured(lead, torch.cat((f2, f3), 1))
        got = torch.cat((mean - jerk / 2.0, mean + jerk / 2.0), 1)
        e = min(err(got[:, :2], acc[:, :2], seen), err(got[:, 2:], acc[:, 2:], seen), key=lambda e: (e[2], -e[1]))
        ok &= fine(e)
        out.append("%.2f: seed %s %s" % (tau, "ok  " if fine(e) else "FAIL", show(e)))
        true = (1.0 - w) * f2 + w * f3                       # how far the point is from the straight line
        ts = torch.full_like(one, w)
        law = err(bend(acc, ts), true, seen)
        k = w * (1.0 - w) / 2.0
        paper = 0.5 * (err(k * acc[:, :2], true, seen)[0] + err(k * acc[:, 2:], true, seen)[0])
        size = float(torch.linalg.vector_norm(true, dim=1)[0][seen].mean())
        good = law[1] < 1e-6 if exact and not torn else law[0] < 0.35 * size + 1e-3
        ok &= good
        out.append("bend %s %.3f px, the law leaves %.2e (worst %.2e), the paper's parabolas %.2e" % ("ok  " if good else "FAIL", size, law[0], law[1], paper))
    case.drop()
    return ok, out


def trust_test(cid, other):
    case, far = suite.CASES[cid], suite.CASES[other]
    clip, alien = suite.load(case), suite.load(far)
    pic = lambda c, cl, t: torch.from_numpy(cl.src[list(c.src).index(t)]).double().permute(2, 0, 1)[None] / 255.0   # noqa: E731
    f = case.scene.flows(2.0, [1.0])
    lead, seen = t64(f["flow"][0]), inner(f["valid"] & f["vis"][0])
    true = float(trust(warp(pic(case, clip, 1.0), lead), pic(case, clip, 2.0))[0, 0][seen].mean())
    cut = float(trust(warp(pic(far, alien, 1.0), lead), pic(case, clip, 2.0))[0, 0][seen].mean())
    case.drop(), far.drop()
    return true > 0.9 and cut < 0.1, "trust of a true lead %.3f, of a lead across a cut %.3f" % (true, cut)


def agree_test():
    """Uniform fields: the pair moves 10 px a frame; the leads say 6 before and 14 after (A0 = A1 = 4), or 10 before
    and 18 after (A0 = 0, A1 = 8: one stands alone)."""
    one = torch.ones(1, 1, 64, 64, dtype=torch.float64)
    field = lambda x: torch.cat((x * one, 0.0 * one), 1)                                 # noqa: E731
    flow = torch.cat((field(-5.0), field(5.0)), 1)
    lead = lambda a, b: (torch.cat((field(-a), one), 1), torch.cat((field(b), one), 1), torch.ones(1, 2, dtype=torch.bool))   # noqa: E731
    same, alone = seed(lead(6.0, 14.0), flow)[0, :, 32, 32], seed(lead(10.0, 18.0), flow)[0, :, 32, 32]
    kept = float(alone[2]) / 8.0
    good = abs(float(same[0]) - 4.0) < 1e-9 and abs(float(same[2]) - 4.0) < 1e-9 and kept < 0.25
    return good, "two that agree are kept whole (%.3f, %.3f of 4, 4); of one alone, %.2f is kept" % (float(same[0]), float(same[2]), kept)


def main():
    suite.load_all()
    ok = True
    for cid, exact, torn in (("accel/pan-acc", True, False), ("accel/pan-jerk", True, False), ("accel/rot-acc", False, False),
                             ("accel/crash-zoom", False, False), ("accel/fall", True, True), ("accel/pendulum", False, True)):
        good, lines = case_tests(cid, exact, torn)
        ok &= good
        print("%-18s %s%s" % (cid, "the path is a cubic or less" if exact else "the path is not a polynomial", ", things pass in front of each other" if torn else ""))
        for line in lines:
            print("    " + line)
    good, line = trust_test("accel/pan-acc", "accel/rot-acc")
    ok &= good
    print("%-18s %s %s" % ("trust", "ok  " if good else "FAIL", line))
    good, line = agree_test()
    ok &= good
    print("%-18s %s %s" % ("agree", "ok  " if good else "FAIL", line))
    print("all pass" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
