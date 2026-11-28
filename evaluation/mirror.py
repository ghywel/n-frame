#!/usr/bin/env python3
"""mirror.py SHADER: diff every A->B pass against its B->A twin with A and B swapped (a direction audit).

Run it on an unpruned build (generate.py --switches ... --prune 0 --out x.glsl).

The A->B code is mirrored (LUMA_A_* <-> LUMA_B_*, *_AB* <-> *_BA*, HOOKED <-> NEXT, uv_a <-> uv_b, *_a/*_b
suffixes on short locals) and compared, comments stripped and whitespace normalised, with the B->A code. What remains
is every place where the two directions are not the same computation.

Pairs: separate passes whose DESC differs only by A->B / B->A (or AB / BA), and fused passes (hook() and hook_ba()).
"""
import difflib
import re
import sys

text = open(sys.argv[1]).read()
blocks = re.split(r"(?m)^(?=//!(?:HOOK|TEXTURE|PARAM|BUFFER)\b)", text)
passes = []
for b in blocks:
    if not b.startswith("//!HOOK"):
        continue
    desc = re.search(r"(?m)^//!DESC (.*)$", b)
    directives = "\n".join(l for l in b.split("\n") if l.startswith("//!"))
    body = "\n".join(l for l in b.split("\n") if not l.startswith("//!"))
    passes.append(dict(desc=desc.group(1) if desc else "", directives=directives, body=body))


def strip(s):
    s = re.sub(r"//[^\n]*", "", s)
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.S)
    out = []
    for l in s.split("\n"):
        l = re.sub(r"\s+", " ", l).strip()
        if not l or l == "hook_ba();":
            continue
        # benign forms: A and B textures share sizes; a fused twin reads/writes storage where its partner uses textures
        l = re.sub(r"\bLUMA_[AB]_(\w)_(pt|size)\b", r"LUMA_X_\1_\2", l)
        l = re.sub(r"\b(FLOW_\w+?)_(?:AB|BA)(\w*?)_(pos|pt|size)\b", r"\1_XX\2_\3", l)
        l = re.sub(r"imageLoad\((\w+?)(?:_ST\d*)?, ivec2\(floor\(\(\w+_size\) \* \((.*?)\)\)\)\)", r"\1_tex(\2)", l)
        l = re.sub(r"\{ imageStore\(\w+, ivec2\(gl_FragCoord\.xy\), (.*)\); return; \}", r"return \1;", l)
        l = re.sub(r"\b(\w+_[seqhf])2\b", r"\1", l)
        l = re.sub(r"_ST\d*\b", "", l)
        out.append(l)
    return out


SWAPS = [(r"LUMA_A_", r"LUMA_B_"), (r"_AB\b", r"_BA\b"), (r"_AB_", r"_BA_"), (r"\bHOOKED\b", r"\bNEXT\b"),
         (r"\buv_a\b", r"\buv_b\b"), (r"\bA->B\b", r"\bB->A\b")]


def mirror(s):
    out = s
    for i, (a, b) in enumerate(SWAPS):
        pa, pb = a.replace("\\b", ""), b.replace("\\b", "")
        out = re.sub(a, f"@@{i}A@@", out)
        out = re.sub(b, f"@@{i}B@@", out)
        out = out.replace(f"@@{i}A@@", pb).replace(f"@@{i}B@@", pa)
    return out


def func(body, name):
    m = re.search(r"(?m)^\s*(?:vec4|void) " + name + r"\(\)\s*\{", body)
    if not m:
        return None
    depth, j = 0, m.end() - 1
    while True:
        if body[j] == "{":
            depth += 1
        elif body[j] == "}":
            depth -= 1
            if depth == 0:
                return body[m.start():j + 1]
        j += 1


def report(title, ab, ba):
    x, y = strip(mirror(ab)), strip(ba)
    d = [l for l in difflib.unified_diff(x, y, "A->B mirrored", "B->A", lineterm="", n=1)]
    print(f"\n=== {title}: {'IDENTICAL' if not d else f'{sum(1 for l in d if l[:1] in "+-" and l[:3] not in ("+++", "---"))} differing lines'}")
    for l in d[2:]:
        print("   " + l[:200])


seen = set()
for i, p in enumerate(passes):
    if "void hook_ba" in p["body"]:
        ab, ba = func(p["body"], "hook"), func(p["body"], "hook_ba")
        # the helpers both use are shared text; compare only the two entry points
        report(f"fused: {p['desc'][:90]}", ab.replace("vec4 hook()", "void hook_ba()"), ba)
        continue
    d = p["desc"]
    if "A->B" in d and "B->A" not in d:
        twin = d.replace("A->B", "B->A")
    elif re.search(r"\(AB\b", d) or re.search(r"\bAB\)", d):
        twin = re.sub(r"\bAB\b", "BA", d)
    else:
        continue
    for q in passes:
        if q["desc"] == twin:
            report(f"{d[:90]}", p["directives"] + "\n" + p["body"], q["directives"] + "\n" + q["body"])
            seen.add(twin)
            break
    else:
        print(f"\n=== {d[:90]}: no B->A twin found")


# Shared helpers in fused passes: both hook() and hook_ba() may call them, so a helper that reads one frame's luma
# serves both directions with that frame. List, per fused pass, each helper hook_ba() reaches and the frames it reads.
print("\n\n##### helpers a fused B->A twin calls, and the frames they read")
for p in passes:
    if "void hook_ba" not in p["body"]:
        continue
    body = p["body"]
    ba = func(body, "hook_ba")
    defs = {m.group(1): func(body, m.group(1)) if False else None for m in re.finditer(r"(?m)^\s*(?:float|vec2|vec3|vec4|bool|int) (\w+)\(", body)}
    for name in defs:
        m = re.search(r"(?m)^\s*(?:float|vec2|vec3|vec4|bool|int) " + name + r"\([^)]*\)\s*\{", body)
        depth, j = 0, m.end() - 1
        while True:
            if body[j] == "{": depth += 1
            elif body[j] == "}":
                depth -= 1
                if depth == 0: break
            j += 1
        defs[name] = body[m.start():j + 1]
    called = [n for n in defs if re.search(r"\b" + n + r"\(", strip_text := re.sub(r"//[^\n]*", "", ba))]
    for n in called:
        frames = sorted(set(re.findall(r"\bLUMA_([AB])_\w+_tex\b", re.sub(r"//[^\n]*", "", defs[n]))))
        print(f"  {p['desc'][:70]:72} {n}() reads frame {'/'.join(frames) or '-'}")
