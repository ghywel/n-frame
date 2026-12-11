"""A two-frame network in the form that runs on the Neural Engine in real time, converted and checked.

    CV=~/np-scratch-int/n-frame/ane-spike/venv/bin/python           # the environment with coremltools
    $CV -I truth/estimators/coreml.py [--weights RUN/last.pt] [--name NAME] [--size 768x448] [--case hard/head-pan]

The form is the one the earlier Core ML study settled on (~/np-scratch-int/n-frame/rife-coreml, `fs_skip4_fold` with
the `ap` encoder: an encoder run once per source frame, and a core without RIFE's last block, at about 17.6 ms an
in-between at 1080p). Its wrappers are used as they are; only the weights differ. Three questions are asked:

    plan        which device Core ML plans each operation for under the CPU + Neural Engine setting
    agreement   the Core ML models (float16) against the same PyTorch modules (float32) on a pair from the suite
    truth       both against the exact in-between, and against the four-block network they restructure

Nothing here is a timing. The models are written under <cache>/coreml/<name>/. A heavy job at film sizes: note it
in LOAD.md first.
"""
import argparse
import copy
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
STUDY = os.path.expanduser("~/np-scratch-int/n-frame/rife-coreml/py")
sys.path.insert(0, STUDY)

import numpy as np                                                                   # noqa: E402
import torch                                                                         # noqa: E402
import torch.nn.functional as F                                                      # noqa: E402

from truth import suite                                                              # noqa: E402
from truth.estimators.ifnet import is_wide, ladder, load_ifnet, merge                # noqa: E402

LEVELS = [16, 8, 4, 2]                                                               # RIFE's blocks without the last


def psnr8(a, b):
    """PSNR of two pictures in 0-1 after rounding to 8 bits."""
    d = torch.round(a.clamp(0, 1) * 255.0) - torch.round(b.clamp(0, 1) * 255.0)
    return float(-10.0 * torch.log10(((d * d).mean() / 65025.0).clamp_min(1e-10)))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--weights"); ap.add_argument("--name"); ap.add_argument("--size", default="768x448")
    ap.add_argument("--case", default="hard/head-pan"); ap.add_argument("--keep", action="store_true", help="reuse models already converted")
    ap.add_argument("--dry", action="store_true", help="PyTorch only: no conversion, no Core ML")
    args = ap.parse_args()
    from rife_fast import PyrEncFS, RifePyrFS, blend_up
    if not args.dry:
        import coremltools as ct
        from coremltools.models.compute_plan import MLComputePlan

    W, H = (int(v) for v in args.size.split("x"))
    assert W % 32 == 0 and H % 32 == 0, "the size must be a multiple of 32 each way"
    name = args.name or ("released" if not args.weights else os.path.basename(os.path.dirname(os.path.abspath(args.weights))))
    out = os.path.join(suite.cache_dir(), "coreml", name)
    os.makedirs(out, exist_ok=True)
    net = load_ifnet(args.weights)
    if is_wide(net):
        raise SystemExit("this is the four-frame network: it needs its own wrappers (two more frames in, two more warps a block)")

    with torch.no_grad():
        enc = PyrEncFS(copy.deepcopy(net), LEVELS, box="ap").eval()
        core = RifePyrFS(copy.deepcopy(net), W, H, LEVELS, direct=False, fold=True).eval()
        ex_enc = (torch.rand(1, 3, H, W),)
        ex_core = (torch.rand(1, 7, H // 16, W // 16),) * 2 + (torch.rand(1, 7, H + 1, W + 1),) * 2 + (torch.full((1, 1, 1, 1), 0.5),)
        jobs = (("enc", enc, ex_enc, ["img"], ["p", "b"]), ("core", core, ex_core, ["p0", "p1", "b0", "b1", "timestep"], ["out"]))
        models = {}
        for tag, mod, ex, ins, outs in () if args.dry else jobs:
            p = os.path.join(out, "%s_%dx%d.mlpackage" % (tag, W, H))
            if not (args.keep and os.path.exists(p)):
                ml = ct.convert(torch.jit.trace(mod, ex), inputs=[ct.TensorType(name=n, shape=e.shape, dtype=np.float16) for n, e in zip(ins, ex)],
                                outputs=[ct.TensorType(name=o, dtype=np.float16) for o in outs], convert_to="mlprogram",
                                compute_precision=ct.precision.FLOAT16, minimum_deployment_target=ct.target.macOS15)
                ml.save(p)
            models[tag] = ct.models.MLModel(p, compute_units=ct.ComputeUnit.CPU_AND_NE)
            print("%s: %s" % (tag, p), flush=True)

        # --- where Core ML plans to run it --------------------------------------------------------------------------
        for tag in () if args.dry else ("enc", "core"):
            plan = MLComputePlan.load_from_path(models[tag].get_compiled_model_path(), compute_units=ct.ComputeUnit.CPU_AND_NE)
            where, cost, off = {}, {}, {}
            for op in plan.model_structure.program.functions["main"].block.operations:
                use = plan.get_compute_device_usage_for_mlprogram_operation(op)
                if use is None:
                    continue
                dev = type(use.preferred_compute_device).__name__.replace("ML", "").replace("ComputeDevice", "")
                c = plan.get_estimated_cost_for_mlprogram_operation(op)
                where[dev] = where.get(dev, 0) + 1
                cost[dev] = cost.get(dev, 0.0) + (c.weight if c is not None else 0.0)
                if dev != "NeuralEngine":
                    off[op.operator_name] = off.get(op.operator_name, 0) + 1
            total = sum(cost.values()) or 1.0
            print("plan, %s: %s%s" % (tag, ", ".join("%s %d operations (%.1f%% of the estimated cost)" % (d, n, 100.0 * cost[d] / total)
                                                    for d, n in sorted(where.items(), key=lambda kv: -kv[1])),
                                      "; not on the Neural Engine: " + ", ".join("%s x%d" % kv for kv in sorted(off.items())) if off else ""), flush=True)

        # --- agreement, and against the truth -----------------------------------------------------------------------
        suite.load_all()
        case = suite.select([args.case])[0]
        clip = suite.load(case)
        cw, ch = clip.size
        assert cw <= W and ch <= H, "the case is %dx%d, larger than the model" % (cw, ch)
        to = lambda f: F.pad(torch.from_numpy(np.ascontiguousarray(f)).permute(2, 0, 1)[None].float() / 255.0, (0, W - cw, 0, H - ch))  # noqa: E731
        a, b, gt = to(clip.frame(2.0)), to(clip.frame(3.0)), to(clip.mid[clip.index(2.5)])
        h16 = lambda x: x.numpy().astype(np.float16)                                 # noqa: E731
        f16 = lambda x: torch.from_numpy(h16(x)).float()                             # noqa: E731  what float16 inputs hold
        t = torch.full((1, 1, 1, 1), 0.5)
        pa, pb = enc(f16(a)), enc(f16(b))
        fm_t = core(pa[0], pb[0], pa[1], pb[1], t)
        if args.dry:
            fm_c = fm_t
        else:
            ea, eb = models["enc"].predict({"img": h16(a)}), models["enc"].predict({"img": h16(b)})
            fm_c = torch.from_numpy(models["core"].predict({"p0": ea["p"], "p1": eb["p"], "b0": ea["b"], "b1": eb["b"],
                                                            "timestep": np.full((1, 1, 1, 1), 0.5, np.float16)})["out"].astype(np.float32))
        crop = lambda x: x[:, :, :ch, :cw]                                           # noqa: E731
        img_t, img_c = crop(blend_up(a, b, fm_t)[0]), crop(blend_up(a, b, fm_c)[0])
        four = crop(merge(ladder(net, a, b, 0.5)[3]))
        five = crop(merge(ladder(net, a, b, 0.5)[4]))
        d = (fm_c - fm_t)[:, :4].abs()
        print("agreement on %s (%dx%d in a %dx%d model):" % (case.id, cw, ch, W, H))
        print("  Core ML (float16, CPU + Neural Engine) against the same PyTorch modules (float32): picture %.2f dB; motion at half "
              "size differs by %.4f px on average, %.3f px at most" % (psnr8(img_c, img_t), float(d.mean()), float(d.max())))
        print("  the restructured form (PyTorch) against the four-block network it comes from: %.2f dB" % psnr8(img_t, four))
        print("truth (the exact in-between at 2.5): Core ML %.2f dB; PyTorch, same form %.2f dB; four blocks %.2f dB; all five blocks %.2f dB"
              % (psnr8(img_c, crop(gt)), psnr8(img_t, crop(gt)), psnr8(four, crop(gt)), psnr8(five, crop(gt))))


if __name__ == "__main__":
    main()
