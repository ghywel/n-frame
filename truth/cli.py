"""Command line: python3 -m truth <command>   (or: python3 -I truth/__main__.py <command>)

    check                       self-tests of the generator
    list   [cases]              the catalogue
    build  [cases] [-j N] [--force]     render frames into the cache
    sheet  [cases] -o DIR       contact sheets to look at
    verify [cases] [-j N] [--warp]      render again and compare with the cache; with --warp, pull frame 3 back
                                along the true motion and compare it with frame 2 (the truth must carry the picture)
    score  ESTIMATOR [cases] [-j N] [--by tag] [--against NAME]
                                score an estimator: repeat, blend, oracle, straight, or a directory of answers
                                (name=DIR, or the name of answers a host left in the cache)
    show   NAME [cases] [--by tag] [--against NAME]     saved scores again, without running anything
    cases  A,B,... [cases] [--key psnr] saved scores side by side, one row a case
    compare A,B,... [cases] -o DIR      one sheet a case: the truth at 2.5, each estimator's answer, where it is wrong
    export [cases] -o DIR       frames and truth as plain files for a host that is not Python
    dataset DIR --count N [--start S] [--size WxH] [--mix front] [-j N]   a training set of random scenes (truth/sample.py)
    dataset DIR --far [-j N]                                     add each point's place in frames 1 and 4 to that set

[cases] are globs on family/name, family names, or tag:word. None means all.
"""
import argparse
import os
import sys
import time

import numpy as np


def _class_map(reg):
    """Visibility classes as colours: seen in both white, first frame only red, second only blue, neither black,
    no surface grey; motion edges dimmed."""
    out = np.full(reg["valid"].shape + (3,), 128, dtype=np.uint8)
    out[reg["both"]] = (255, 255, 255)
    out[reg["only0"]] = (230, 60, 50)
    out[reg["only1"]] = (50, 90, 230)
    out[reg["neither"]] = (0, 0, 0)
    return out


def cmd_list(args):
    from . import suite
    cases = suite.select(args.cases)
    fam = None
    for c in cases:
        if c.family != fam:
            fam = c.family
            print("\n%s (%d)" % (fam, sum(1 for k in cases if k.family == fam)))
        print("  %-30s %s%s" % (c.name, c.notes, ("   [" + " ".join(c.tags) + "]") if args.tags and c.tags else ""))
    print("\n%d cases" % len(cases))


def cmd_check(args):
    from . import check
    return 1 if check.run(args.cases or None) else 0


def cmd_build(args):
    from . import suite
    cases = suite.select(args.cases)
    t0 = time.time()
    n = suite.build(cases, jobs=args.jobs, force=args.force)
    print("%d rendered, %d already cached, %.0f s, in %s" % (n, len(cases) - n, time.time() - t0, suite.cache_dir()))


def cmd_sheet(args):
    from . import suite, viz
    cases = suite.select(args.cases)
    os.makedirs(args.out, exist_ok=True)
    per = args.per
    page, rows, labels, fam = 0, [], [], None

    def flush():
        nonlocal page, rows, labels
        if rows:
            p = os.path.join(args.out, "%s-%02d.png" % (fam, page))
            viz.write_png(p, viz.sheet(rows, cols=7, labels=labels, shrink=args.shrink))
            print(p)
            page += 1
        rows, labels = [], []

    for c in cases:
        if c.family != fam:
            flush()
            fam, page = c.family, 0
        clip = suite.load(c)
        sc = clip.scene
        f = sc.flow(2.0, 3.0)
        reg = suite.regions(sc, 2.5, 2.0, 3.0)
        rows += [clip.frame(0.0), clip.frame(2.0), clip.frame(2.5), clip.frame(3.0), clip.frame(5.0),
                 viz.flow_rgb(f["flow"], mask=f["valid"]), _class_map(reg)]
        mx = float(np.hypot(f["flow"][0], f["flow"][1])[f["valid"]].max()) if f["valid"].any() else 0.0
        labels += [c.name, "t=2", "truth 2.5", "t=3", "t=5", "flow max %.1f" % mx,
                   "hid %.1f%%" % (100.0 * (reg["only0"] | reg["only1"] | reg["neither"]).mean())]
        c.drop()
        if len(rows) >= 7 * per:
            flush()
    flush()


def _verify_one(cid):
    from . import suite
    suite.load_all()
    case = suite.CASES[cid]
    d = suite.digest(suite.render(case))
    case.drop()
    return cid, d


def _warp_one(cid):
    """Mean error between frame 2 and frame 3 pulled back along the true motion, where the point is seen in both and
    away from motion boundaries (0-255 scale); None when there is no such place."""
    from . import suite, viz
    suite.load_all()
    case = suite.CASES[cid]
    clip = suite.load(case)
    f = clip.scene.flow(2.0, 3.0)
    back = viz.warp(clip.frame(3.0).astype(np.float64), f["flow"])
    m = f["valid"] & f["vis"] & ~suite.motion_edges(f["owner"], f["flow"], 3)
    case.drop()
    return cid, (float(np.abs(back - clip.frame(2.0))[m].mean()) if m.sum() >= 64 else None)


def _pool(fn, ids, jobs):
    if jobs > 1 and len(ids) > 1:
        import multiprocessing as mp
        with mp.get_context("spawn").Pool(jobs) as pool:
            yield from pool.imap_unordered(fn, ids)
    else:
        yield from map(fn, ids)


def cmd_verify(args):
    from . import suite
    cases = suite.select(args.cases)
    ids = [c.id for c in cases]
    if args.warp:
        rows = sorted(((e, cid) for cid, e in _pool(_warp_one, ids, args.jobs) if e is not None), reverse=True)
        print("frame 3 pulled back to frame 2 along the true motion: mean difference where seen in both, 0-255 scale")
        for e, cid in rows[:args.top]:
            print("%8.3f  %-34s %s" % (e, cid, " ".join(suite.CASES[cid].tags)))
        print("median %.3f over %d cases" % (rows[len(rows) // 2][0], len(rows)))
        return 0
    man = suite.read_manifest()
    bad = 0
    for cid, d in _pool(_verify_one, ids, args.jobs):
        want = man.get(cid, {}).get("digest")
        if d != want:
            bad += 1
            print("DIFFERS  %-34s rendered %s, cached %s" % (cid, d, want))
    print("%d of %d cases render to the cached bytes" % (len(ids) - bad, len(ids)))
    return 1 if bad else 0


def _report(score, res, args):
    other = score.read(args.against) if args.against else None
    print(score.table(res, by=args.by))
    if other is not None:
        print()
        print(score.table(res, by=args.by, against=other))
    worst, best = score.ranking(res, other)
    if worst:
        print()
        print("lowest PSNR at 2.5" if other is None else "loses most to %s at 2.5 (dB)" % args.against)
        for d, cid, v, w in worst:
            print("  %7.2f  %-34s" % (d, cid) if other is None else "  %+7.2f  %-34s %6.2f against %6.2f" % (d, cid, v, w))
    if best and other is not None:
        print("gains most over %s at 2.5 (dB)" % args.against)
        for d, cid, v, w in best:
            print("  %+7.2f  %-34s %6.2f against %6.2f" % (d, cid, v, w))


def cmd_score(args):
    from . import suite, score
    cases = suite.select(args.cases)
    est = score.get(args.estimator)
    t0, n = time.time(), [0]

    def tick(cid):
        n[0] += 1
        if n[0] % 40 == 0:
            print("  %d of %d, %.0f s" % (n[0], len(cases), time.time() - t0), file=sys.stderr)

    res = score.run(args.estimator, cases, flow=not args.no_flow, jobs=args.jobs, out=tick)
    print("%s on %d cases, %.0f s%s" % (est.name, len(cases), time.time() - t0,
                                         "" if args.no_save else ", saved to " + score.save(est.name, res)))
    _report(score, res, args)


def cmd_show(args):
    from . import suite, score
    keep = {c.id for c in suite.select(args.cases)}
    _report(score, {k: v for k, v in score.read(args.name).items() if k in keep}, args)


def cmd_cases(args):
    """Saved scores side by side, one row a case: PSNR at 2.5 for each estimator named."""
    from . import suite, score
    names = args.names.split(",")
    res = [score.read(n) for n in names]
    key = args.key
    print("%-30s " % "case" + " ".join("%9s" % n[:9] for n in names) + "   " + ("in-between at 2.5, %s (dB)" % key))
    cols = [[] for _ in names]
    for c in suite.select(args.cases):
        vals = [r.get(c.id, {}).get("frames", {}).get("2.5", {}).get(key) for r in res]
        for col, v in zip(cols, vals):
            if all(x is not None for x in vals):
                col.append(v)
        print("%-30s " % c.id[:30] + " ".join("%9s" % ("-" if v is None else "%.2f" % v) for v in vals) + "   " + c.notes[:70])
    print("%-30s " % "mean (cases all have)" + " ".join("%9s" % ("-" if not col else "%.2f" % np.mean(col)) for col in cols))


def cmd_compare(args):
    """One sheet a case: the truth at 2.5, then each estimator's answer and where it is wrong."""
    from . import suite, score, viz
    ests = [score.get(e) for e in args.estimators.split(",")]
    os.makedirs(args.out, exist_ok=True)
    for c in suite.select(args.cases):
        clip = suite.load(c)
        truth = clip.frame(2.5)
        top, bottom = [clip.frame(2.0), truth], [clip.frame(3.0), _class_map(suite.regions(clip.scene, 2.5, 2.0, 3.0))]
        lt, lb = ["t=2", "truth 2.5"], ["t=3", "seen in"]
        for e in ests:
            f = e.frame(clip, 2.5)
            if f is None:
                continue
            d = np.abs(f.astype(np.int16) - truth.astype(np.int16)).max(axis=2)
            top.append(f); lt.append("%s %.1f db" % (e.name, score.frame_scores(f, clip, 2.5)["psnr"]))
            bottom.append(np.repeat(np.clip(d * args.gain, 0, 255).astype(np.uint8)[..., None], 3, axis=2)); lb.append("error x%d" % args.gain)
        p = os.path.join(args.out, "%s-%s.png" % (c.family, c.name))
        viz.write_png(p, viz.sheet(top + bottom, cols=len(top), labels=lt + lb, shrink=args.shrink))
        print(p)
        c.drop()


def cmd_export(args):
    """Each case as a folder of plain files: PNG frames, the motion from frame 2 to frame 3 as raw little-endian
    float32 (dx plane then dy plane, row by row, pixels), and meta.json saying what is what."""
    import json
    from . import suite, viz
    for c in suite.select(args.cases):
        clip = suite.load(c)
        d = os.path.join(args.out, c.family, c.name)
        os.makedirs(d, exist_ok=True)
        files = {"src": [], "mid": [], "alt": [], "regions": []}
        for t in c.src:
            files["src"].append("src_%g.png" % t)
            viz.write_png(os.path.join(d, files["src"][-1]), clip.frame(t))
        for i, t in enumerate(c.mid):
            files["mid"].append("mid_%g.png" % t)
            viz.write_png(os.path.join(d, files["mid"][-1]), clip.mid[i])
            files["regions"].append("regions_%g.png" % t)
            viz.write_png(os.path.join(d, files["regions"][-1]), np.repeat(clip.reg[i][..., None], 3, axis=2))
            for k, alt in enumerate(clip.alts):
                files["alt"].append("alt%d_%g.png" % (k, t))
                viz.write_png(os.path.join(d, files["alt"][-1]), alt[i])
        f = clip.scene.flow(2.0, 3.0)
        f["flow"].astype("<f4").tofile(os.path.join(d, "flow_2_3.f32"))
        viz.write_png(os.path.join(d, "seen_2_3.png"), viz.mask_rgb(f["valid"] & f["vis"]))
        g = clip.scene.flows(2.0, [1.0, 4.0])                # the further motions, for acceleration and jerk
        for t, fl, vis in zip((1, 4), g["flow"], g["vis"]):
            fl.astype("<f4").tofile(os.path.join(d, "flow_2_%d.f32" % t))
            viz.write_png(os.path.join(d, "seen_2_%d.png" % t), viz.mask_rgb(g["valid"] & vis))
        meta = {"id": c.id, "notes": c.notes, "tags": list(c.tags), "width": clip.size[0], "height": clip.size[1],
                "src_t": list(c.src), "mid_t": list(c.mid), "pairs": {"%g" % t: list(suite.pair_of(t)) for t in c.mid},
                "encoding": "sRGB, 8 bit", "files": files,
                "flow": {"file": "flow_2_3.f32", "from": 2, "to": 3, "layout": "float32 little-endian, 2 x height x width, dx then dy, "
                         "in pixels; a pixel centre is at (column + 0.5, row + 0.5)", "seen": "seen_2_3.png"},
                "more_flows": [{"file": "flow_2_%d.f32" % t, "from": 2, "to": t, "seen": "seen_2_%d.png" % t} for t in (1, 4)],
                "regions": "one byte a pixel (all three channels equal): low three bits 0 no surface, 1 seen in both source "
                           "frames, 2 in the earlier only, 3 in the later only, 4 in neither; 8 added along motion boundaries",
                "alternatives": [a[0] for a in c.alts], "flow_rule": c.flow_rule}
        with open(os.path.join(d, "meta.json"), "w") as fh:
            json.dump(meta, fh, indent=1)
        c.drop()
        print(d)


def cmd_dataset(args):
    from .train import data
    if args.far:                                             # the outer frames' truth, for a set that is there
        n = data.add_far(args.out, args.jobs)
        print("%s: the places in frames 1 and 4 are written for %d shards" % (args.out, n))
        return 0
    if args.count is None:
        raise SystemExit("dataset: give --count (or --far for a set that is already there)")
    w, h = (int(v) for v in args.size.lower().split("x"))
    info = data.build(args.out, args.count, args.start, (w, h), args.seed, args.jobs, mix=args.mix)
    m = data.Set(args.out).meta()
    print("%s: %d samples of %d x %d; the truth explains the picture to %.1f dB at the median, %.1f dB at the worst tenth"
          % (args.out, len(m), w, h, float(np.median(m[:, 3])), float(np.percentile(m[:, 3], 10))))
    return 0 if len(m) >= info["count"] else 1


def main(argv=None):
    ap = argparse.ArgumentParser(prog="truth", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("check"); p.add_argument("cases", nargs="*"); p.set_defaults(fn=cmd_check)
    p = sub.add_parser("list"); p.add_argument("cases", nargs="*"); p.add_argument("--tags", action="store_true")
    p.set_defaults(fn=cmd_list)
    p = sub.add_parser("build"); p.add_argument("cases", nargs="*"); p.add_argument("-j", "--jobs", type=int, default=1)
    p.add_argument("--force", action="store_true"); p.set_defaults(fn=cmd_build)
    p = sub.add_parser("sheet"); p.add_argument("cases", nargs="*"); p.add_argument("-o", "--out", required=True)
    p.add_argument("--per", type=int, default=8); p.add_argument("--shrink", type=int, default=3)
    p.set_defaults(fn=cmd_sheet)
    p = sub.add_parser("verify"); p.add_argument("cases", nargs="*"); p.add_argument("-j", "--jobs", type=int, default=1)
    p.add_argument("--warp", action="store_true"); p.add_argument("--top", type=int, default=25); p.set_defaults(fn=cmd_verify)
    for name, fn in (("score", cmd_score), ("show", cmd_show)):
        p = sub.add_parser(name); p.add_argument("estimator" if name == "score" else "name"); p.add_argument("cases", nargs="*")
        p.add_argument("--by", choices=("family", "tag"), default="family"); p.add_argument("--against")
        if name == "score":
            p.add_argument("-j", "--jobs", type=int, default=1); p.add_argument("--no-flow", action="store_true")
            p.add_argument("--no-save", action="store_true")
        p.set_defaults(fn=fn)
    p = sub.add_parser("export"); p.add_argument("cases", nargs="*"); p.add_argument("-o", "--out", required=True)
    p.set_defaults(fn=cmd_export)
    p = sub.add_parser("cases"); p.add_argument("names"); p.add_argument("cases", nargs="*")
    p.add_argument("--key", default="psnr"); p.set_defaults(fn=cmd_cases)
    p = sub.add_parser("compare"); p.add_argument("estimators"); p.add_argument("cases", nargs="*")
    p.add_argument("-o", "--out", required=True); p.add_argument("--shrink", type=int, default=1)
    p.add_argument("--gain", type=int, default=4); p.set_defaults(fn=cmd_compare)
    p = sub.add_parser("dataset"); p.add_argument("out"); p.add_argument("--count", type=int)
    p.add_argument("--far", action="store_true", help="add where each point is in frames 1 and 4 to a set that is there")
    p.add_argument("--start", type=int, default=0); p.add_argument("--size", default="448x256")
    p.add_argument("--seed", type=int, default=0); p.add_argument("-j", "--jobs", type=int, default=1)
    p.add_argument("--mix", default="any", choices=("any", "front"), help="the kind of draw (truth/sample.py: draw)")
    p.set_defaults(fn=cmd_dataset)
    args = ap.parse_args(argv)
    return args.fn(args) or 0
