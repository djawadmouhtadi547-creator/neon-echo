#!/usr/bin/env python3
"""Checks level geometry and coarse reachability for NEON ECHO levels."""
import json, os, sys, glob
from collections import deque

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "levels")

def solid_cells(d):
    cells = set()
    for s in d.get("solids", []):
        x0, y0, w, h = s[:4]
        for x in range(int(x0), int(x0 + w)):
            for y in range(int(y0), int(y0 + h)):
                cells.add((x, y))
    for t in d.get("traps", []):
        if t.get("t") == "fake_floor":
            for x in range(int(t["x"]), int(t["x"]) + int(t.get("w", 1))):
                for y in range(int(t["y"]), int(t["y"]) + int(t.get("h", 1))):
                    cells.add((x, y))
    return cells

def top_segments(d, cells):
    """top surface segments of all solid cells: (x0, x1, y) where y is the top row."""
    W = d["size"][0]
    segs = []
    rows = {}
    for (x, y) in cells:
        if (x, y - 1) not in cells:
            rows.setdefault(y, set()).add(x)
    for y, xs in rows.items():
        run = None
        prev = None
        for x in sorted(xs):
            if run is None:
                run = x
            elif x != prev + 1:
                segs.append((run, prev + 1, y))
                run = x
            prev = x
        if run is not None:
            segs.append((run, prev + 1, y))
    return segs

def validate(path):
    d = json.load(open(path, encoding="utf-8"))
    lid = d["id"]; world = d["world"]
    errs = []
    if d.get("skip_check"):
        return errs, d
    cells = solid_cells(d)
    W, H = d["size"]
    def supported(pt):
        x, y = pt
        return (x, y + 1) in cells or (x, y + 2) in cells
    def free(pt):
        x, y = pt
        return (x, y) not in cells
    for name, pt in [("spawn", d["spawn"]), ("exit", d["exit"])]:
        if not supported(pt): errs.append(f"{name} {pt} not on solid")
        if not free(pt): errs.append(f"{name} {pt} inside solid")
    cps = d.get("checkpoints") or ([d["checkpoint"]] if "checkpoint" in d else [])
    for cp in cps:
        if not supported(cp): errs.append(f"checkpoint {cp} not on solid")
        if not free(cp): errs.append(f"checkpoint {cp} inside solid")
    if "gem" in d and d["gem"] is not None:
        if not free(d["gem"]): errs.append(f"gem {d['gem']} inside solid")
    if d.get("skip_check"):
        return errs, d
    # nodes
    segs = top_segments(d, cells)
    nodes = []  # (x0, x1, r) where surface row r (player stands on r-1); vertical span = r
    for (a, b, y) in segs:
        nodes.append((a, b, y, "solid"))
    # movers
    for m in d.get("movers", []):
        x, y, w = int(m["x"]), int(m["y"]), int(m["w"])
        tx, ty = m["to"]
        nodes.append((x, x + w, y, "mover"))
        nodes.append((int(tx), int(tx) + w, int(ty), "mover"))
    for cv in d.get("conveyors", []):
        nodes.append((int(cv["x"]), int(cv["x"]) + int(cv["w"]), int(cv["y"]), "conveyor"))
    for sp in d.get("spinners", []):
        cx, cy, ln = sp["cx"], sp["cy"], sp.get("len", 3)
        r = ((cx - sp["pivot"][0]) ** 2 + (cy - sp["pivot"][1]) ** 2) ** 0.5
        nodes.append((int(cx - ln / 2 - r) - 1, int(cx + ln / 2 + r) + 1, int(cy), "spinner"))
    # launchers create reach nodes above the pad
    launchers = d.get("launchers", [])
    abilities_extra = (2.0 if world >= 2 else 0.0) + (1.0 if world >= 4 else 0.0)
    MAXGAP = 3.2 + abilities_extra
    RISE = 3 if world < 4 else 5

    def gap_between(a, b):
        (a0, a1, ay, _), (b0, b1, by, _) = a, b
        if a1 > b0 and b1 > a0:
            return 0
        return max(b0 - a1, a0 - b1)

    def can(a, b):
        if a[3] == "mover" and b[3] == "mover" and a[0] == b[0] and a[1] == b[1]:
            return True
        ay = a[2]; by = b[2]
        gap = gap_between(a, b)
        dy = by - ay  # positive = lower
        if dy >= 0:
            return gap <= MAXGAP
        rise = -dy
        if rise <= 3 and gap <= 2.6:
            return True
        if world >= 4 and rise <= 5 and gap <= 1.4:
            return True
        return False

    # find start / exit nodes
    sp = d["spawn"]; ex = d["exit"]
    start = None; goal = None
    for i, n in enumerate(nodes):
        if n[0] <= sp[0] < n[1] and n[2] == sp[1] + 1:
            start = i
    for i, n in enumerate(nodes):
        if n[0] <= ex[0] < n[1] and n[2] == ex[1] + 1:
            goal = i
    if start is None: errs.append("no start node")
    if goal is None: errs.append("no goal node")
    if start is None or goal is None:
        return errs, d
    # BFS
    seen = {start}
    q = deque([start])
    while q:
        a = q.popleft()
        na = nodes[a]
        for b in range(len(nodes)):
            if b in seen: continue
            nb = nodes[b]
            ok = can(na, nb)
            if not ok and na[3] == "mover" or nb[3] == "mover":
                # stepping on/off a mover within 2 tiles
                if abs(na[2] - nb[2]) <= 2 and gap_between(na, nb) <= 2.5:
                    ok = True
            if ok:
                seen.add(b); q.append(b)
        # portals: standing on a source teleports to the destination floor
        for pt in d.get("portals", []):
            if na[0] <= pt["x"] < na[1] and na[2] == pt["y"] + 2:
                tx, ty = pt["to"]
                for b in range(len(nodes)):
                    if b in seen: continue
                    nb = nodes[b]
                    if nb[0] <= tx < nb[1] and nb[2] == ty + 2:
                        seen.add(b); q.append(b)
        # launchers: from any reachable node that overlaps a pad, reach a point above it
        for lz in launchers:
            lx, ly, lw = int(lz["x"]), int(lz["y"]), int(lz.get("w", 1))
            if na[0] <= lx < na[1] and na[2] == ly:
                # high reach node above the pad (7 tiles up, drifting in dir)
                hx0 = lx - 3; hx1 = lx + lw + 7
                hy = ly - 7
                for b in range(len(nodes)):
                    if b in seen: continue
                    nb = nodes[b]
                    if nb[2] >= ly - 9 and nb[2] <= ly and gap_between((hx0, hx1, hy, "jump"), nb) <= 1.0:
                        seen.add(b); q.append(b)
    if goal not in seen:
        errs.append("exit NOT reachable from spawn (coarse model)")
    # gems
    if "gem" in d and d["gem"] is not None:
        gx, gy = d["gem"]
        ok = False
        for i in seen:
            n = nodes[i]
            if n[0] - 1 <= gx <= n[1] and n[2] - 5 <= gy <= n[2] - 1:
                ok = True
                break
        if not ok:
            errs.append(f"gem {d['gem']} not near any reachable platform")
    return errs, d

if __name__ == "__main__":
    files = sorted(glob.glob(os.path.join(ROOT, "world*", "level_*.json")))
    bad = 0
    for f in files:
        errs, d = validate(f)
        if errs:
            bad += 1
            print(f"[{d['id']:02d}] {d['name_en']}: " + "; ".join(errs))
    print(f"checked {len(files)} levels, {bad} with issues")
    sys.exit(1 if bad else 0)
