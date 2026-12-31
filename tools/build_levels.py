#!/usr/bin/env python3
"""NEON ECHO — level data builder.
Generates res://levels/worldN/level_XX.json for all 50 levels plus index.json.
The layouts are hand-designed in tile coordinates (16 px per tile).
"""
import json, os, sys

TILE = 16
PI = 3.141592653589793
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "levels")

class LB:
    def __init__(self, lid, w, h, name_ar, name_en, spawn, exit, checkpoint=None, gem=None,
                 floor_y=20, hint_ar="", hint_en="", **kw):
        self.id = lid
        self.world = (lid - 1) // 10 + 1
        self.w = w
        self.h = h
        self.floor_y = floor_y
        self.d = {
            "id": lid, "world": self.world, "name_ar": name_ar, "name_en": name_en,
            "size": [w, h], "spawn": list(spawn), "exit": list(exit),
        }
        self.solids = []
        self.hazards = []
        self.capsules = []
        self.movers = []
        self.spinners = []
        self.conveyors = []
        self.launchers = []
        self.buttons = []
        self.gates = []
        self.portals = []
        self.anchors = []
        self.zones = []
        self.traps = []
        self.cands = []
        self.fake_doors = []
        self.checkpoints_ = []
        self.echoes = None
        self.trap_budget = 0
        self.door_flee = None
        self.boss = None
        self.arena = None
        self.hint_ar = hint_ar
        self.hint_en = hint_en
        self.extra = kw
        if checkpoint:
            self.checkpoints_.append(list(checkpoint))
        self.gem = list(gem) if gem else None

    # ---- geometry
    def solid(self, x, y, w, h):
        self.solids.append([int(x), int(y), int(w), int(h)])
        return self

    def floor(self, x, w, y=None, thick=None):
        y = self.floor_y if y is None else y
        thick = (self.h - y) if thick is None else thick
        return self.solid(x, y, w, thick)

    def plat(self, x, y, w, h=1):
        return self.solid(x, y, w, h)

    def ceil(self, x, w, y=0, h=2):
        return self.solid(x, y, w, h)

    def pillar(self, x, y0, y1, w=1):
        return self.solid(x, y0, w, y1 - y0)

    # ---- hazards (static / moving)
    def spikes(self, x, y, n=1, d="up"):
        self.hazards.append({"t": "spikes", "x": x, "y": y, "n": n, "d": d})
        return self

    def saw(self, x, y, path=None, r=6, speed=60):
        h = {"t": "saw", "x": x, "y": y, "r": r, "speed": speed}
        if path:
            h["path"] = [list(p) for p in path]
        self.hazards.append(h)
        return self

    def laser(self, x, y, d="down", length=6, on=0.9, off=1.2, phase=0.0):
        self.hazards.append({"t": "laser", "x": x, "y": y, "d": d, "len": length, "on": on, "off": off, "phase": phase})
        return self

    def capsule(self, x, y, half=2, speed=30):
        self.capsules.append({"x": x, "y": y, "half": half, "speed": speed})
        return self

    def mover(self, x, y, w, to, t=2.0, mode="pingpong", **kw):
        m = {"x": x, "y": y, "w": w, "to": list(to), "t": t, "mode": mode}
        m.update(kw)
        self.movers.append(m)
        return self

    def spinner(self, cx, cy, pivot, r_ang=0.0, length=3, speed=0.9, ang=0.0):
        self.spinners.append({"cx": cx, "cy": cy, "pivot": list(pivot), "len": length, "speed": speed, "ang": ang})
        return self

    def conveyor(self, x, y, w, speed=60):
        self.conveyors.append({"x": x, "y": y, "w": w, "speed": speed})
        return self

    def launcher(self, x, y, w=1, d="up", power=520):
        self.launchers.append({"x": x, "y": y, "w": w, "dir": d, "power": power})
        return self

    def button(self, bid, x, y, mode="hold"):
        self.buttons.append({"id": bid, "x": x, "y": y, "mode": mode})
        return self

    def gate(self, gid, x, y, w, h, invert=False):
        g = {"id": gid, "x": x, "y": y, "w": w, "h": h}
        if invert:
            g["invert"] = True
        self.gates.append(g)
        return self

    def portal(self, x, y, to):
        self.portals.append({"x": x, "y": y, "to": list(to)})
        return self

    def anchor(self, x, y):
        self.anchors.append([x, y])
        return self

    def zone(self, t, x, y, w, h, **kw):
        z = {"t": t, "x": x, "y": y, "w": w, "h": h}
        z.update(kw)
        self.zones.append(z)
        return self

    # ---- traps
    def trap(self, t, **kw):
        d = {"t": t}
        d.update(kw)
        self.traps.append(d)
        return self

    def cand(self, x, y, k="jump", w=1):
        self.cands.append({"x": x, "y": y, "k": k, "w": w})
        return self

    def budget(self, n):
        self.trap_budget = n
        return self

    def echo(self, *delays, mirror=False):
        self.echoes = [float(x) for x in delays]
        if mirror:
            self.extra["echo_mirror"] = True
        return self

    def fake_door(self, x, y):
        self.fake_doors.append([x, y])
        return self

    def flee(self, positions, moves=3, radius=32, warn=0.22):
        self.door_flee = {"positions": [list(p) for p in positions], "moves": moves, "radius": radius, "warn": warn}
        return self

    def hint(self, ar, en):
        self.hint_ar = ar
        self.hint_en = en
        return self

    def checkpoint(self, x, y):
        self.checkpoints_.append([x, y])
        return self

    def gem_at(self, x, y):
        self.gem = [x, y]
        return self

    def set_boss(self, kind, arena):
        self.boss = kind
        self.arena = list(arena)
        return self

    def to_dict(self):
        d = dict(self.d)
        d["solids"] = self.solids
        if self.hazards: d["hazards"] = self.hazards
        if self.capsules: d["capsules"] = self.capsules
        if self.movers: d["movers"] = self.movers
        if self.spinners: d["spinners"] = self.spinners
        if self.conveyors: d["conveyors"] = self.conveyors
        if self.launchers: d["launchers"] = self.launchers
        if self.buttons: d["buttons"] = self.buttons
        if self.gates: d["gates"] = self.gates
        if self.portals: d["portals"] = self.portals
        if self.anchors: d["anchors"] = self.anchors
        if self.zones: d["zones"] = self.zones
        if self.traps: d["traps"] = self.traps
        if self.cands:
            d["trap_candidates"] = self.cands
            d["trap_budget"] = self.trap_budget or max(3, len(self.cands) // 2)
        if self.fake_doors: d["fake_doors"] = self.fake_doors
        if self.echoes is not None: d["echo"] = self.echoes
        if self.door_flee: d["door_flee"] = self.door_flee
        if self.boss:
            d["boss"] = self.boss
            d["arena"] = self.arena
        if self.checkpoints_:
            if len(self.checkpoints_) == 1:
                d["checkpoint"] = self.checkpoints_[0]
            else:
                d["checkpoints"] = self.checkpoints_
        if self.gem: d["gem"] = self.gem
        if self.hint_ar or self.hint_en:
            d["hint_ar"] = self.hint_ar
            d["hint_en"] = self.hint_en
        for k, v in self.extra.items():
            d[k] = v
        return d


# ============================================================================
#  WORLD 1 — Spark City (no extra abilities; warm-up for traps and illusions)
# ============================================================================
def world1():
    L = []

    # 1 أول خطوة — First Step
    b = LB(1, 92, 23, "أول خطوة", "First Step", (3, 19), (88, 19), checkpoint=(50, 19), gem=(28, 16),
           hint_ar="تحرك بالأسهم، اقفز بالمسافة. الفخاخ تظهر بتحذير — راقبها.", hint_en="Move with the arrows, jump with Space. Traps warn before they strike.")
    b.floor(0, 16); b.ceil(0, 20)
    b.floor(18, 12); b.plat(26, 18, 4)
    b.floor(32, 14); b.spikes(40, 19, 2)
    b.floor(48, 14); b.plat(55, 17, 4)
    b.floor(64, 8); b.floor(74, 18)
    b.spikes(78, 19, 1)
    b.cand(69, 19, "jump"); b.cand(80, 19, "land"); b.budget(1)
    b.trap("spike_pop", x=83, y=19, w=1, trig="zone", tx=82, tw=2, warn=0.36, stay=0.7, retract=True)
    L.append(b)

    # 2 الأرض الكاذبة — The Lying Ground
    b = LB(2, 100, 23, "الأرض الكاذبة", "The Lying Ground", (3, 19), (95, 19), checkpoint=(52, 19), gem=(35, 15),
           hint_ar="بعض البلاطات ليست أرضاً حقاً... لا تقف طويلاً.", hint_en="Some tiles are not real floor... don't linger.")
    b.floor(0, 14); b.ceil(0, 30)
    b.floor(16, 4); b.trap("fake_floor", x=20, y=20, w=3, h=3, delay=0.26, respawn=3.0, trig="step")
    b.floor(23, 3); b.trap("fake_floor", x=26, y=20, w=3, h=3, delay=0.24, respawn=3.0, trig="step")
    b.floor(29, 8); b.plat(33, 17, 4); b.gem_at(35, 15)
    b.solid(30, 16, 3, 1); b.spikes(30, 17, 3, "down")
    b.floor(40, 8); b.spikes(45, 19, 2)
    b.floor(51, 10)
    b.trap("spike_pop", x=56, y=19, w=2, trig="zone", tx=45, tw=3, warn=0.34, stay=0.8, retract=True)
    b.plat(58, 18, 4)
    b.floor(63, 3); b.trap("fake_floor", x=66, y=20, w=4, h=3, delay=0.22, respawn=3.0, trig="step")
    b.floor(70, 4); b.trap("fake_floor", x=74, y=20, w=3, h=3, delay=0.22, respawn=3.0, trig="step")
    b.floor(77, 22); b.spikes(81, 19, 1); b.spikes(86, 19, 1)
    b.cand(82, 19, "land"); b.cand(88, 19, "jump"); b.budget(1)
    L.append(b)

    # 3 أشواك مفاجئة — Sudden Spikes
    b = LB(3, 100, 23, "أشواك مفاجئة", "Sudden Spikes", (3, 19), (96, 19), checkpoint=(54, 19), gem=(71, 16),
           hint_ar="أين تهبط، تظهر الأشواك. غيّر مكان هبوطك.", hint_en="Spikes rise where you land. Change where you land.")
    b.floor(0, 12); b.ceil(0, 24)
    for (x, w) in [(15, 6), (24, 5), (32, 7), (42, 6), (51, 8), (62, 5), (70, 9), (82, 6), (91, 9)]:
        b.floor(x, w)
    b.spikes(19, 19, 1); b.spikes(36, 19, 2); b.spikes(66, 19, 1); b.spikes(86, 19, 1)
    b.plat(72, 17, 4); b.gem_at(73, 15)
    b.cand(16, 19, "land"); b.cand(26, 19, "land"); b.cand(53, 19, "land"); b.cand(80, 19, "land"); b.cand(93, 19, "jump"); b.budget(3)
    b.trap("spike_pop", x=45, y=19, w=2, trig="zone", tx=43, tw=3, warn=0.32, stay=0.75, retract=True)
    b.trap("spike_pop", x=75, y=19, w=2, trig="stand", tx=73, tw=3, stand_delay=0.28, warn=0.3, stay=0.7, retract=True)
    b.capsule(56, 18, half=3, speed=26)
    L.append(b)

    # 4 السقف النازل — The Lowering Ceiling
    b = LB(4, 104, 23, "السقف النازل", "The Lowering Ceiling", (3, 19), (100, 19), checkpoint=(57, 19), gem=(40, 15),
           hint_ar="السقوف تنزل ببطء ثم تنهض. اعبرها دون توقف.", hint_en="Ceilings sink slowly, then lift. Cross without stopping.")
    b.floor(0, 31); b.ceil(0, 104, 0, 2)
    b.trap("crusher", x=22, y=2, w=4, h=7, drop=11, trig="zone", tx=21, tw=3, warn=0.45, speed=110, stay=0.55, retract=True)
    b.spikes(29, 19, 1)
    b.floor(33, 12)
    b.trap("crusher", x=34, y=2, w=5, h=8, drop=10, trig="zone", tx=33, tw=3, warn=0.42, speed=130, stay=0.5, retract=True)
    b.plat(38, 17, 4); b.gem_at(40, 15)
    b.floor(47, 6); b.spikes(50, 19, 1)
    b.floor(55, 14)
    b.trap("crusher", x=58, y=2, w=4, h=9, drop=9, trig="zone", tx=57, tw=2, warn=0.4, speed=120, stay=0.55, retract=True)
    b.trap("crusher", x=64, y=2, w=4, h=9, drop=9, trig="zone", tx=63, tw=2, warn=0.4, speed=120, stay=0.55, retract=True)
    b.floor(71, 5); b.floor(79, 6)
    b.trap("crusher", x=82, y=2, w=3, h=10, drop=8, trig="zone", tx=81, tw=2, warn=0.38, speed=140, stay=0.5, retract=True)
    b.floor(88, 14); b.cand(92, 19, "jump"); b.cand(74, 19, "land"); b.budget(2)
    L.append(b)

    # 5 الباب الهارب — The Fleeing Door
    b = LB(5, 92, 23, "الباب الهارب", "The Fleeing Door", (3, 19), (20, 19), checkpoint=(48, 19), gem=(61, 15),
           hint_ar="الباب يخاف منك. قرّبه عدة مرات حتى يتعب.", hint_en="The door is shy. Corner it a few times until it gives up.")
    b.floor(0, 92); b.ceil(0, 92)
    b.flee([(20, 19), (46, 19), (64, 19), (82, 19)], moves=3, radius=30, warn=0.22)
    b.spikes(30, 19, 2); b.spikes(55, 19, 2); b.spikes(74, 19, 2)
    b.capsule(38, 18, half=3, speed=30)
    b.plat(60, 17, 4); b.gem_at(61, 15)
    b.trap("spike_pop", x=44, y=19, w=1, trig="zone", tx=43, tw=2, warn=0.34, stay=0.7, retract=True)
    b.trap("spike_pop", x=77, y=19, w=1, trig="zone", tx=76, tw=2, warn=0.34, stay=0.7, retract=True)
    b.cand(68, 19, "hesit"); b.budget(1)
    L.append(b)

    # 6 منصات الإطلاق — Launch Pads
    b = LB(6, 104, 23, "منصات الإطلاق", "Launch Pads", (3, 19), (100, 19), checkpoint=(61, 19), gem=(31, 10),
           hint_ar="المنصات ذات الأسهم تقذفك للأعلى — أمسك الاتجاه في الهواء.", hint_en="Arrow pads throw you upward — hold a direction in the air.")
    b.floor(0, 14); b.launcher(12, 20, 2, "up", 480)
    b.floor(19, 9); b.launcher(26, 20, 2, "up", 480)
    b.floor(33, 8); b.launcher(37, 20, 2, "up", 580)
    b.plat(30, 12, 6); b.gem_at(31, 10); b.spikes(30, 13, 6, "down")
    b.floor(46, 7); b.launcher(51, 20, 2, "up", 500)
    b.floor(58, 9); b.launcher(65, 20, 2, "up", 500)
    b.floor(72, 8); b.spikes(75, 19, 2); b.launcher(78, 20, 2, "up", 480)
    b.floor(85, 6)
    b.floor(94, 10)
    b.cand(62, 19, "land"); b.cand(87, 19, "land"); b.budget(2)
    b.trap("spike_pop", x=53, y=19, w=1, trig="zone", tx=52, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=97, y=19, w=1, trig="zone", tx=96, tw=2, warn=0.34, stay=0.6, retract=True)
    L.append(b)

    # 7 جدار يلاحقك — The Chasing Wall
    b = LB(7, 112, 23, "جدار يلاحقك", "The Chasing Wall", (4, 19), (106, 19), checkpoint=(60, 19), gem=(32, 14),
           hint_ar="لا تلتفت. الجدار الأحمر لا يتوقف عند الأقدام.", hint_en="Don't look back. The red wall doesn't stop for feet.")
    b.floor(0, 30); b.spikes(22, 19, 2)
    b.plat(30, 17, 5); b.gem_at(32, 15)
    b.floor(36, 8); b.spikes(40, 19, 2)
    b.floor(47, 6); b.plat(45, 17, 3)
    b.floor(56, 14); b.spikes(62, 19, 2)
    b.floor(73, 6); b.floor(82, 8); b.spikes(86, 19, 1)
    b.floor(93, 16)
    b.trap("chaser_wall", x=0, y=0, dir="right", thick=2, rows=23, trig_x=8, speed=46, accel=7, max_speed=104, stop_x=102)
    b.trap("spike_pop", x=66, y=19, w=1, trig="zone", tx=65, tw=2, warn=0.32, stay=0.6, retract=True)
    b.trap("spike_pop", x=48, y=19, w=1, trig="zone", tx=47, tw=2, warn=0.32, stay=0.6, retract=True)
    b.cand(78, 19, "jump"); b.budget(1)
    L.append(b)

    # 8 أزرار خادعة — Deceptive Buttons
    b = LB(8, 104, 23, "أزرار خادعة", "Deceptive Buttons", (3, 19), (100, 19), checkpoint=(70, 19), gem=(53, 15),
           hint_ar="زر واحد فقط يفتح الباب. الآخر يفتحه ما دمت واقفاً عليه.", hint_en="Only one button opens the door. The other only works while you stand on it.")
    b.floor(0, 56); b.ceil(0, 104)
    b.gate("g1", 24, 12, 1, 8)
    b.button("g1", 10, 20, "hold"); b.button("g1", 16, 20, "toggle")
    b.floor(59, 45); b.spikes(30, 19, 2)
    b.gate("g2", 46, 11, 1, 9)
    b.button("g2", 34, 20, "toggle"); b.button("g2", 40, 20, "hold")
    b.capsule(36, 18, half=3, speed=30)
    b.plat(52, 17, 4); b.gem_at(53, 15)
    b.spikes(72, 19, 1); b.spikes(80, 18, 1)
    b.spikes(86, 19, 2)
    b.trap("spike_pop", x=62, y=19, w=1, trig="zone", tx=61, tw=2, warn=0.32, stay=0.6, retract=True)
    b.trap("spike_pop", x=92, y=19, w=1, trig="zone", tx=91, tw=2, warn=0.32, stay=0.6, retract=True)
    b.cand(76, 19, "land"); b.budget(1)
    L.append(b)

    # 9 ظهور الصدى — The Echo Appears
    b = LB(9, 104, 23, "ظهور الصدى", "The Echo Appears", (3, 19), (100, 19), checkpoint=(54, 19), gem=(31, 15),
           hint_ar="صدى أحمر يقلّدك بعد ثانيتين. لا تعد إلى ما مضى.", hint_en="A red echo repeats you two seconds late. Don't walk back.")
    b.floor(0, 104); b.ceil(0, 104)
    b.spikes(18, 19, 2); b.spikes(36, 19, 2); b.spikes(60, 19, 2); b.spikes(80, 19, 2)
    b.plat(30, 17, 4); b.gem_at(31, 15)
    b.capsule(47, 18, half=4, speed=34); b.capsule(70, 18, half=4, speed=34)
    b.trap("spike_pop", x=24, y=19, w=1, trig="zone", tx=23, tw=2, warn=0.34, stay=0.65, retract=True)
    b.trap("spike_pop", x=44, y=19, w=1, trig="zone", tx=43, tw=2, warn=0.34, stay=0.65, retract=True)
    b.trap("spike_pop", x=88, y=19, w=1, trig="zone", tx=87, tw=2, warn=0.34, stay=0.65, retract=True)
    b.echo(2.0)
    b.cand(50, 19, "hesit"); b.budget(1)
    L.append(b)

    # 10 الزعيم "المراقب" — The Watcher
    b = LB(10, 40, 23, "المراقب", "The Watcher", (6, 19), (6, 19), checkpoint=(4, 19), gem=(19, 18),
           hint_ar="اضغط J لإطلاق نبضة الصدى حين يتوهج القلب الأبيض. اقفز لتفادي موجات الأرض.", hint_en="Press J for the echo pulse when the white core glows. Jump to dodge ground waves.")
    b.floor(0, 40); b.ceil(0, 40)
    b.plat(2, 12, 4); b.plat(34, 12, 4)
    b.gem_at(19, 18)
    b.set_boss("watcher", (2, 3, 36, 17))
    L.append(b)
    return L




# ============================================================================
#  WORLD 2 — Mirror Factory (Dash)
# ============================================================================
def world2():
    L = []

    # 11 تعلم Dash — Learn Dash
    b = LB(11, 100, 23, "تعلم Dash", "Learn Dash", (3, 19), (96, 19), checkpoint=(46, 19), gem=(28, 16),
           hint_ar="اضغط Shift (أو K) للانطلاق في الهواء أو على الأرض. اقفز ثم انطلق لتعبر الحفر الواسعة.", hint_en="Press Shift (or K) to dash in the air or on the ground. Jump, then dash to cross wide pits.")
    b.floor(0, 16); b.ceil(0, 16)
    b.floor(21, 14); b.plat(27, 18, 4)
    b.floor(40, 13); b.spikes(46, 19, 2)
    b.floor(56, 15); b.spikes(63, 19, 2); b.plat(59, 17, 4)
    b.floor(76, 24); b.spikes(81, 19, 1)
    b.trap("spike_pop", x=86, y=19, w=1, trig="zone", tx=85, tw=2, warn=0.34, stay=0.65, retract=True)
    b.cand(73, 19, "jump"); b.cand(90, 19, "land"); b.budget(2)
    L.append(b)

    # 12 تحكم معكوس — Inverted Controls
    b = LB(12, 100, 23, "تحكم معكوس", "Inverted Controls", (3, 19), (96, 19), checkpoint=(60, 19), gem=(39, 15),
           hint_ar="داخل المنطقة الحمراء تنعكس اتجاهاتك: اضغط عكس الاتجاه الذي تريد الذهاب إليه.", hint_en="Inside the red zone your directions flip: press opposite to where you want to go.")
    b.floor(0, 16)
    b.floor(19, 30); b.zone("invert", 22, 8, 25, 12)
    b.spikes(26, 19, 1); b.plat(38, 17, 4)
    b.floor(52, 18)
    b.spikes(60, 19, 2)
    b.floor(73, 27); b.zone("invert", 78, 8, 18, 12)
    b.spikes(86, 19, 1)
    b.trap("spike_pop", x=34, y=19, w=1, trig="zone", tx=33, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=68, y=19, w=1, trig="zone", tx=67, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(56, 19, "hesit"); b.budget(1)
    L.append(b)

    # 13 أرض مرآة — Mirror Floor
    b = LB(13, 104, 23, "أرض مرآة", "Mirror Floor", (3, 19), (100, 19), checkpoint=(60, 19), gem=(27, 15),
           hint_ar="أرض المرآة تنكسر عند لمسها. اعبرها دون توقف.", hint_en="Mirror floor shatters when you step on it. Cross without pausing.")
    b.floor(0, 13); b.ceil(0, 24)
    b.trap("fake_floor", x=13, y=20, w=3, h=3, delay=0.24, respawn=3.2, trig="step")
    b.trap("fake_floor", x=16, y=20, w=3, h=3, delay=0.22, respawn=3.2, trig="step")
    b.trap("fake_floor", x=19, y=20, w=3, h=3, delay=0.22, respawn=3.2, trig="step")
    b.floor(22, 13); b.plat(26, 17, 4)
    b.floor(38, 13); b.spikes(45, 19, 2)
    b.trap("fake_floor", x=51, y=20, w=3, h=3, delay=0.24, respawn=3.2, trig="step")
    b.trap("fake_floor", x=54, y=20, w=3, h=3, delay=0.24, respawn=3.2, trig="step")
    b.floor(57, 14); b.plat(64, 17, 4); b.spikes(67, 19, 1)
    b.floor(74, 30); b.spikes(80, 19, 2); b.spikes(90, 19, 1)
    b.capsule(44, 18, half=4, speed=32)
    b.trap("spike_pop", x=48, y=19, w=1, trig="zone", tx=47, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=86, y=19, w=1, trig="zone", tx=85, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(96, 19, "land"); b.budget(2)
    L.append(b)

    # 14 صدى معكوس — Mirrored Echo
    b = LB(14, 104, 23, "صدى معكوس", "Mirrored Echo", (3, 19), (100, 19), checkpoint=(30, 19), gem=(47, 15),
           hint_ar="صدى أحمر معكوس يقلّدك من الجهة الأخرى. لا تقف قرب المنتصف طويلاً.", hint_en="A mirrored red echo copies you from the other side. Don't linger near the middle.")
    b.floor(0, 51)
    b.plat(46, 17, 3)
    b.plat(52, 17, 3); b.plat(56, 17, 3)
    b.floor(61, 43)
    b.checkpoint(72, 19)
    b.spikes(36, 19, 1); b.spikes(68, 19, 1); b.spikes(84, 19, 1)
    b.trap("spike_pop", x=26, y=19, w=1, trig="zone", tx=25, tw=2, warn=0.34, stay=0.65, retract=True)
    b.trap("spike_pop", x=76, y=19, w=1, trig="zone", tx=75, tw=2, warn=0.34, stay=0.65, retract=True)
    b.echo(2.0, mirror=True)
    b.cand(90, 19, "land"); b.budget(1)
    L.append(b)

    # 15 ليزر يتبع التوقع — Prediction Laser
    b = LB(15, 100, 23, "ليزر يتبع التوقع", "Prediction Laser", (3, 19), (96, 19), checkpoint=(58, 19), gem=(71, 15),
           hint_ar="الليزر يهدف حيث ستكون بعد لحظة. توقف أو غيّر اتجاهك لتفلت.", hint_en="The laser aims where you will be in a moment. Stop or turn to dodge.")
    b.floor(0, 100); b.ceil(0,100, 0, 2)
    b.laser(12, 2, "down", 18, 0.8, 1.2, 0.0)
    b.laser(31, 2, "down", 18, 0.8, 1.2, 0.5)
    b.trap("laser_pred", x=22, y=2, w=1, dir="down", len=18, trig="zone", tx=19, tw=2, warn=0.5, fire=0.22, cooldown=1.4, xmin=17, xmax=34)
    b.trap("laser_pred", x=46, y=2, w=1, dir="down", len=18, trig="zone", tx=43, tw=2, warn=0.45, fire=0.22, cooldown=1.4, xmin=41, xmax=58)
    b.trap("laser_pred", x=68, y=2, w=1, dir="down", len=18, trig="zone", tx=65, tw=2, warn=0.45, fire=0.22, cooldown=1.4, xmin=63, xmax=80)
    b.trap("laser_pred", x=88, y=2, w=1, dir="down", len=18, trig="zone", tx=85, tw=2, warn=0.45, fire=0.22, cooldown=1.4, xmin=83, xmax=97)
    b.spikes(52, 19, 2); b.spikes(78, 19, 2)
    b.plat(70, 17, 4)
    b.spikes(76, 19, 1)
    b.cand(36, 19, "hesit"); b.budget(1)
    b.capsule(40, 18, half=4, speed=30)
    L.append(b)

    # 16 مكابس — Presses
    b = LB(16, 104, 23, "مكابس", "Presses", (3, 19), (100, 19), checkpoint=(48, 19), gem=(71, 15),
           hint_ar="المكبس يهبط بسرعة بعد تحذير. اعبر تحته بعد أن يرتفع.", hint_en="Presses slam down after a warning. Slip under right after they lift.")
    b.floor(0, 104); b.ceil(0, 104, 0, 2)
    for cx in [16, 26, 36]:
        b.trap("crusher", x=cx, y=2, w=4, h=8, drop=10, trig="zone", tx=cx - 3, tw=2, warn=0.42, speed=150, stay=0.45, retract=True)
    for cx in [54, 64]:
        b.trap("crusher", x=cx, y=2, w=4, h=9, drop=9, trig="zone", tx=cx - 3, tw=2, warn=0.4, speed=155, stay=0.45, retract=True)
    for cx in [82, 92]:
        b.trap("crusher", x=cx, y=2, w=4, h=10, drop=8, trig="zone", tx=cx - 3, tw=2, warn=0.38, speed=160, stay=0.4, retract=True)
    b.spikes(21, 19, 1); b.spikes(31, 19, 1); b.spikes(59, 19, 1); b.spikes(87, 19, 1)
    b.plat(70, 17, 4); b.spikes(75, 19, 1)
    b.cand(45, 19, "hesit"); b.budget(1)
    L.append(b)

    # 17 أبواب مزيفة — Fake Doors
    b = LB(17, 100, 23, "أبواب مزيفة", "Fake Doors", (3, 19), (96, 19), checkpoint=(58, 19), gem=(45, 15),
           hint_ar="ليست كل الأبواب أبواباً. الباب الحقيقي لا ينكسر.", hint_en="Not every door is a door. The real one doesn't shatter.")
    b.floor(0, 100)
    b.fake_door(18, 19); b.fake_door(34, 19); b.fake_door(52, 19); b.fake_door(70, 19)
    b.spikes(28, 19, 2); b.spikes(62, 19, 2); b.spikes(78, 19, 2)
    b.plat(44, 17, 4)
    b.capsule(24, 18, half=3, speed=30); b.capsule(86, 18, half=3, speed=34)
    b.trap("spike_pop", x=40, y=19, w=1, trig="zone", tx=39, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=84, y=19, w=1, trig="zone", tx=83, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(48, 19, "hesit"); b.cand(90, 19, "land"); b.budget(2)
    L.append(b)

    # 18 سير متحرك — Conveyors
    b = LB(18, 104, 23, "سير متحرك", "Conveyors", (3, 19), (100, 19), checkpoint=(47, 19), gem=(73, 15),
           hint_ar="السير المتحرك يدفعك. اقفز مبكراً حين يدفعك نحو الحفرة.", hint_en="Belts push you. Jump early when one pushes you toward a pit.")
    b.floor(0, 16)
    b.conveyor(16, 20, 8, 70)
    b.floor(24, 8); b.spikes(28, 19, 1)
    b.floor(35, 3)
    b.conveyor(38, 20, 6, -80)
    b.floor(44, 7)
    b.floor(54, 3)
    b.conveyor(57, 20, 5, 110)
    b.floor(65, 4); b.spikes(66, 19, 1)
    b.conveyor(69, 20, 6, -90)
    b.floor(75, 5); b.spikes(77, 19, 1)
    b.plat(72, 17, 4)
    b.floor(83, 21)
    b.checkpoint(88, 19)
    b.trap("spike_pop", x=26, y=19, w=1, trig="zone", tx=25, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=94, y=19, w=1, trig="zone", tx=93, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(48, 19, "jump"); b.budget(1)
    L.append(b)

    # 19 صديان — Two Echoes
    b = LB(19, 104, 23, "صديان", "Two Echoes", (3, 19), (100, 19), checkpoint=(48, 19), gem=(73, 15),
           hint_ar="صدى من ثانيتين وصدى من ثلاث. تقدّم ولا تتراجع.", hint_en="An echo from two seconds, an echo from three. Keep advancing.")
    b.floor(0, 17); b.ceil(0, 17)
    b.floor(21, 18); b.spikes(28, 19, 2)
    b.floor(43, 18); b.spikes(52, 19, 2)
    b.checkpoint(70, 19)
    b.floor(65, 18); b.spikes(76, 19, 2); b.plat(72, 17, 4)
    b.floor(87, 17); b.spikes(92, 19, 1)
    b.trap("spike_pop", x=34, y=19, w=1, trig="zone", tx=33, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=58, y=19, w=1, trig="zone", tx=57, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=82, y=19, w=1, trig="zone", tx=81, tw=2, warn=0.34, stay=0.6, retract=True)
    b.echo(2.0, 3.4)
    b.cand(30, 19, "land"); b.budget(1)
    L.append(b)

    # 20 الزعيم "التوأم" — The Twin
    b = LB(20, 40, 23, "التوأم", "The Twin", (6, 19), (6, 19), checkpoint=(4, 19), gem=(19, 18),
           hint_ar="جسدان يتقاسمان القلب. حين يتوهج القلب اضرب نبضة الصدى J.", hint_en="Two bodies share one core. When the core glows, hit it with the echo pulse J.")
    b.floor(0, 40); b.ceil(0, 40)
    b.plat(2, 12, 4); b.plat(34, 12, 4)
    b.set_boss("twin", (2, 3, 36, 17))
    L.append(b)
    return L


# ============================================================================
#  WORLD 3 — Wire Towers (Wall jump)
# ============================================================================
def world3():
    L = []

    # 21 قفز الجدار — Wall Jump
    b = LB(21, 30, 60, "قفز الجدار", "Wall Jump", (16, 56), (16, 4), checkpoint=(16, 30), gem=(16, 20),
           floor_y=57, skip_check=True,
           hint_ar="اقفز قرب الجدار وأنت ملتصق به لتنطلق منه. تنقّل بين الجدارين صعوداً.", hint_en="Press jump while touching a wall to kick off it. Bounce between the walls to climb.")
    b.solid(0, 0, 15, 57)      # left wall
    b.solid(18, 0, 12, 57)     # right wall
    b.solid(10, 57, 10, 3)     # bottom floor
    b.solid(15, 31, 3, 1)      # resting ledge with checkpoint
    b.solid(15, 5, 3, 1)       # top platform
    L.append(b)

    # 22 جدران تختفي — Walls That Vanish
    b = LB(22, 32, 56, "جدران تختفي", "Walls That Vanish", (15, 52), (16, 2), checkpoint=None, gem=None,
           floor_y=53,
           hint_ar="الجدران المتصدعة تختفي بعد لمسها. اقفز بسرعة إلى الرف التالي.", hint_en="Cracked ledges vanish after you touch them. Hop to the next ledge quickly.")
    b.solid(0, 0, 13, 50); b.solid(19, 0,13, 50)
    b.solid(13, 3, 6, 1); b.solid(10, 53, 12, 3)
    rows = [50 - 2 * i for i in range(23)]
    for i, r in enumerate(rows):
        x = 13 if i % 2 == 0 else 16
        if i % 2 == 1:
            b.trap("fake_floor", x=x, y=r, w=3, h=1, delay=0.3, respawn=2.4, trig="step")
        else:
            b.solid(x, r, 3, 1)
    b.gem_at(17, 10)
    b.checkpoint(14, 25)
    L.append(b)

    # 23 صعود الكهرباء — Electric Climb
    b = LB(23, 32, 70, "صعود الكهرباء", "Electric Climb", (15, 66), (16, 6), checkpoint=(13, 45), gem=(13, 20),
           floor_y=67,
           hint_ar="المناشير تتحرك على الأسلاك. انتظر فرجة وتسلق.", hint_en="Saws ride the wires. Wait for the gap and climb.")
    b.solid(0, 0, 6, 67); b.solid(26, 0, 6, 67)
    b.solid(8, 67, 16, 3)
    b.solid(10, 7, 12, 1)
    for i in range(19):
        r = 64 - i * 3
        x = 11 if i % 2 == 0 else 16
        b.plat(x, r, 5)
        if i in (3, 8, 13):
            b.spikes(x + 4, r - 1, 1)
    b.checkpoint(15, 27)
    b.saw(14, 50, path=[[9, 50], [22, 50]], r=6, speed=64)
    b.saw(17, 38, path=[[22, 38], [9, 38]], r=6, speed=70)
    b.saw(14, 26, path=[[9, 26], [22, 26]], r=6, speed=76)
    b.saw(17, 14, path=[[22, 14], [9, 14]], r=6, speed=80)
    L.append(b)

    # 24 منصات دوارة — Rotating Platforms
    b = LB(24, 96, 23, "منصات دوارة", "Rotating Platforms", (3, 19), (92, 19), checkpoint=(56, 19), gem=(38, 8),
           floor_y=20, skip_check=True,
           hint_ar="المنصات الدوارة تحملك. اقفز عليها حين تمر قربك.", hint_en="Spinning bars carry you. Hop on when one swings near.")
    b.floor(0, 14)
    b.floor(18, 12)
    b.floor(34, 14)
    b.floor(52, 14)
    b.floor(70, 26)
    b.spinner(38, 17, (38, 14), length=4, speed=0.9, ang=PI * 0.5)
    b.plat(36, 10, 5)
    b.spinner(50, 18, (50, 15), length=3, speed=0.8, ang=PI * 0.5)
    b.spinner(83, 16, (83, 13), length=4, speed=1.0, ang=PI * 0.5)
    b.spikes(44, 19, 2); b.spikes(60, 19, 2); b.spikes(76, 19, 2)
    b.capsule(24, 18, half=3, speed=32)
    b.trap("spike_pop", x=29, y=19, w=1, trig="zone", tx=28, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=66, y=19, w=1, trig="zone", tx=65, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(88, 19, "land"); b.budget(1)
    L.append(b)

    # 25 رياح — Winds
    b = LB(25, 104, 23, "رياح", "Winds", (3, 19), (100, 19), checkpoint=(55, 19), gem=(73, 15),
           hint_ar="الريح تدفعك في الهواء. استخدمها أو قاومها.", hint_en="Wind pushes you mid-air. Use it, or fight it.")
    b.floor(0, 14); b.zone("wind", 12, 6, 8, 14, fy=-90)
    b.floor(17, 12); b.spikes(24, 19, 2)
    b.floor(32, 16); b.zone("wind", 34, 6, 14, 14, fx=90)
    b.floor(51, 14); b.zone("wind", 53, 6, 12, 14, fx=-45); b.spikes(58, 19, 1)
    b.floor(68, 12); b.zone("wind", 70, 4, 10, 16, fy=-80); b.plat(72, 17, 4); b.spikes(75, 19, 2)
    b.zone("wind", 79, 6, 6, 14, fy=-95)
    b.floor(83, 21); b.spikes(88, 19, 2)
    b.trap("spike_pop", x=42, y=19, w=1, trig="zone", tx=41, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=96, y=19, w=1, trig="zone", tx=95, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(20, 19, "land"); b.budget(1)
    L.append(b)

    # 26 مصاعد خادعة — Fake Elevators
    b = LB(26, 92, 23, "مصاعد خادعة", "Fake Elevators", (3, 19), (88, 19), checkpoint=(35, 11), gem=(33, 10),
           hint_ar="مصعدان: أحدهما يصعد بك والآخر ينزل إلى الأشواك. اختر الصاعد.", hint_en="Two lifts: one takes you up, the other drops you into spikes. Pick the one that rises.")
    b.floor(0, 18)
    b.spikes(13, 24, 11)         # spikes at the bottom of the pit (row 24)
    b.mover(15, 20, 3, (15, 26), t=0.1, mode="trig", speed=90, hold=0.8)
    b.mover(19, 20, 3, (19, 12), t=0.1, mode="trig", speed=80, hold=1.5)
    b.floor(22, 5, y=12)
    b.floor(27, 18, y=12); b.checkpoint(40, 11)
    b.spikes(38, 11, 2)
    b.floor(45, 47)
    b.checkpoint(60, 19)
    b.spikes(52, 19, 2); b.spikes(70, 19, 2); b.spikes(80, 19, 1)
    b.trap("spike_pop", x=64, y=19, w=1, trig="zone", tx=63, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(84, 19, "land"); b.budget(1)
    L.append(b)

    # 27 مناشير على أسلاك — Saws on Wires
    b = LB(27, 104, 23, "مناشير على أسلاك", "Saws on Wires", (3, 19), (100, 19), checkpoint=(52, 19), gem=(73, 15),
           hint_ar="المناشير تتنقل على الأسلاك. احسب إيقاعها واعبر.", hint_en="Saws shuttle on wires. Read their rhythm and cross.")
    b.floor(0, 104); b.ceil(0, 104, 0, 2)
    b.saw(14, 19, path=[[10, 19], [28, 19]], r=6, speed=60)
    b.saw(42, 19, path=[[36, 19], [54, 19]], r=6, speed=70)
    b.saw(68, 19, path=[[62, 19], [80, 19]], r=6, speed=75)
    b.saw(89, 19, path=[[84, 19], [98, 19]], r=6, speed=85)
    b.saw(30, 14, path=[[30, 10], [30, 16]], r=6, speed=60)
    b.saw(56, 14, path=[[56, 10], [56, 16]], r=6, speed=64)
    b.spikes(22, 19, 1); b.spikes(50, 19, 1); b.spikes(82, 19, 1)
    b.plat(72, 17, 4)
    b.trap("spike_pop", x=33, y=19, w=1, trig="zone", tx=32, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(46, 19, "hesit"); b.budget(1)
    L.append(b)

    # 28 السقوط الطويل — The Long Fall
    b = LB(28, 30, 84, "السقوط الطويل", "The Long Fall", (15, 1), (25, 80), checkpoint=(11, 42), gem=(11, 27),
           floor_y=81,
           hint_ar="اسقط وتشبث بالمنصات. الأشواك تغطي الجهة اليسرى من الأسفل.", hint_en="Fall and catch ledges. Spikes cover the left side of the ground.")
    b.solid(10, 2, 10, 1)
    b.floor(0, 30, y=81, thick=3)
    b.spikes(0, 80, 16)
    for i in range(11):
        r = 8 + i * 7
        x = 16 if i % 2 == 0 else 9
        b.plat(x, r, 5)
        if i == 4:
            b.spikes(16, r - 1, 2)
        if i == 7:
            b.spikes(9, r - 1, 2)
    b.checkpoint(18, 63)
    L.append(b)

    # 29 هروب عمودي — Vertical Escape
    b = LB(29, 30, 72, "هروب عمودي", "Vertical Escape", (15, 67), (15, 5), checkpoint=(12, 48), gem=(18, 33),
           floor_y=68,
           hint_ar="الجدار الأحمر يصعد خلفك. لا تتباطأ.", hint_en="The red wall climbs behind you. Don't slow down.")
    b.floor(0, 30, y=68, thick=4)
    b.solid(10, 6, 10, 1)
    for i in range(29):
        r = 65 - i * 2
        x = 10 if i % 2 == 0 else 16
        b.plat(x, r, 5)
    b.checkpoint(18, 26)
    b.trap("chaser_wall", x=0, y=71, dir="up", thick=2, cols=30, trig_y=63, speed=22, accel=2.5, max_speed=46, stop_y=5)
    L.append(b)

    # 30 الزعيم "ناسج الأسلاك" — The Wire Weaver
    b = LB(30, 40, 23, "ناسج الأسلاك", "The Wire Weaver", (6, 19), (6, 19), checkpoint=(4, 19), gem=(19, 18),
           hint_ar="انتبه للأسلاك الأفقية: اقفز أو اسقط للنجاة. اضرب القلب عند ظهوره.", hint_en="Watch the horizontal wires: jump or drop to survive. Strike the core when it shows.")
    b.floor(0, 40); b.ceil(0, 40)
    b.plat(2, 12, 4); b.plat(34, 12, 4)
    b.set_boss("weaver", (2, 3, 36, 17))
    L.append(b)
    return L


# ============================================================================
#  WORLD 4 — Void Depths (Double jump)
# ============================================================================
def world4():
    L = []

    # 31 قفزة مزدوجة — Double Jump
    b = LB(31, 104, 23, "قفزة مزدوجة", "Double Jump", (3, 19), (100, 19), checkpoint=(60, 19), gem=(45, 13),
           hint_ar="اضغط زر القفز مرة ثانية في الهواء لقفزة مزدوجة.", hint_en="Press jump a second time in mid-air for a double jump.")
    b.floor(0, 15); b.ceil(0, 15)
    b.floor(20, 13)
    b.floor(37, 14); b.spikes(40, 19, 2)
    b.floor(57, 14); b.spikes(64, 19, 2); b.plat(44, 15, 4)
    b.floor(75, 14)
    b.floor(93, 11); b.spikes(96, 19, 1)
    b.trap("spike_pop", x=28, y=19, w=1, trig="zone", tx=27, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=84, y=19, w=1, trig="zone", tx=83, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(70, 19, "land"); b.budget(1)
    L.append(b)

    # 32 ظلام — Darkness
    b = LB(32, 100, 23, "ظلام", "Darkness", (3, 19), (96, 19), checkpoint=(50, 19), gem=(61, 15),
           dark=0.36,
           hint_ar="الظلام يخفي الطريق. أضواء النيون هي دليلك.", hint_en="Darkness hides the way. Neon lights are your guide.")
    b.floor(0, 16)
    b.floor(21, 16); b.spikes(26, 19, 2)
    b.floor(42, 16); b.plat(60, 17, 4); b.spikes(47, 19, 2)
    b.floor(63, 15); b.spikes(70, 19, 2)
    b.floor(83, 17); b.spikes(88, 19, 2)
    b.capsule(30, 18, half=4, speed=30)
    b.trap("spike_pop", x=36, y=19, w=1, trig="zone", tx=35, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=78, y=19, w=1, trig="zone", tx=77, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(56, 19, "land"); b.budget(1)
    L.append(b)

    # 33 منصات تظهر بالنبض — Pulse Platforms
    b = LB(33, 100, 23, "منصات تظهر بالنبض", "Pulse Platforms", (3, 19), (96, 19), checkpoint=(46, 19), gem=(65, 15),
           skip_check=True,
           hint_ar="المنصات المضيئة تظهر وتختفي بنبضة. اقفز عليها وهي ثابتة.", hint_en="Glowing platforms blink in a pulse. Step on while they are solid.")
    b.floor(0, 13)
    for i, x in enumerate([14, 19, 24, 29, 34]):
        b.trap("pulse_plat", x=x, y=18 if i % 2 else 19, w=4, h=1, period=2.2, phase=i * 0.12, duty=0.55)
    b.floor(41, 14); b.spikes(48, 19, 2)
    b.floor(58, 15); b.plat(64, 17, 4); b.spikes(66, 19, 2)
    b.floor(76, 24); b.spikes(82, 19, 2)
    b.trap("spike_pop", x=54, y=19, w=1, trig="zone", tx=53, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=90, y=19, w=1, trig="zone", tx=89, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(74, 19, "land"); b.budget(1)
    L.append(b)

    # 34 جاذبية معكوسة — Inverted Gravity
    b = LB(34, 100, 23, "جاذبية معكوسة", "Inverted Gravity", (3, 19), (96, 19), checkpoint=(24, 5), gem=(35, 5),
           skip_check=True,
           hint_ar="في المنطقة البنفسجية تسقط للأعلى! امشِ على السقف حتى تعود الجاذبية.",
           hint_en="In the violet zone you fall upward! Walk the ceiling until gravity returns.")
    b.floor(0, 20)
    b.zone("grav", 20, 4, 8, 19, g="up")
    b.solid(20, 3, 8, 2)
    b.solid(32, 3, 6, 2)
    b.solid(42, 3, 10, 2)
    b.zone("grav", 48, 4, 4, 19, g="down")
    b.floor(48, 52)
    b.spikes(62, 19, 2); b.spikes(80, 19, 2)
    b.checkpoint(70, 19)
    b.plat(66, 17, 4)
    b.gem_at(35, 5)
    b.trap("spike_pop", x=58, y=19, w=1, trig="zone", tx=57, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=90, y=19, w=1, trig="zone", tx=89, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(76, 19, "land"); b.budget(1)
    L.append(b)

    # 35 بوابات انتقال — Portals
    b = LB(35, 110, 23, "بوابات انتقال", "Portals", (3, 19), (105, 19), checkpoint=(52, 19), gem=(79, 15),
           hint_ar="البوابات المزدوجة تنقلك. لا يوجد جسر حيث انتهت الأرض.", hint_en="Paired gates move you. There is no bridge where the ground ends.")
    b.floor(0, 16); b.ceil(0, 16)
    b.floor(19, 14); b.spikes(24, 19, 2)
    b.portal(30, 18, (73, 18))
    b.floor(36, 10); b.spikes(42, 19, 1)
    b.floor(49, 10); b.spikes(55, 19, 2); b.plat(53, 17, 4)
    b.floor(72, 18); b.plat(78, 17, 4); b.spikes(84, 19, 2)
    b.floor(93, 17); b.spikes(98, 19, 1)
    b.trap("spike_pop", x=34, y=19, w=1, trig="zone", tx=33, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=90, y=19, w=1, trig="zone", tx=89, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(46, 19, "hesit"); b.budget(1)
    L.append(b)

    # 36 ثلاثة أصداء — Three Echoes
    b = LB(36, 104, 23, "ثلاثة أصداء", "Three Echoes", (3, 19), (100, 19), checkpoint=(50, 19), gem=(76, 15),
           hint_ar="ثلاثة أصداء تطارد خطاك. الدروب لا تعود.", hint_en="Three echoes follow your steps. Forward is the only way.")
    b.floor(0, 18); b.ceil(0, 18)
    b.floor(22, 19); b.spikes(30, 19, 2)
    b.floor(45, 20); b.spikes(58, 19, 2); b.plat(50, 17, 4)
    b.floor(69, 18); b.spikes(80, 19, 2); b.plat(75, 17, 4)
    b.floor(91, 13); b.spikes(94, 19, 1)
    b.trap("spike_pop", x=36, y=19, w=1, trig="zone", tx=35, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=66, y=19, w=1, trig="zone", tx=65, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=96, y=19, w=1, trig="zone", tx=95, tw=2, warn=0.34, stay=0.6, retract=True)
    b.echo(2.0, 2.0, 3.2)
    b.cand(40, 19, "land"); b.budget(1)
    L.append(b)

    # 37 وحش الفراغ يطاردك — The Void Beast
    b = LB(37, 110, 23, "وحش الفراغ يطاردك", "The Void Beast", (4, 19), (106, 19), checkpoint=(48, 19), gem=(57, 15),
           hint_ar="وحش الفراغ يتبعك ببطء لكنه يتسارع. لا تتوقف، واضغط الزر قبل الباب.",
           hint_en="The void beast is slow but accelerates. Don't stop, and press the button before the gate.")
    b.floor(0, 18)
    b.floor(22, 17); b.spikes(32, 19, 2)
    b.floor(43, 18); b.spikes(54, 19, 2); b.plat(56, 17, 4)
    b.floor(65, 18); b.spikes(72, 19, 2)
    b.floor(87, 23); b.spikes(92, 19, 2)
    b.gate("b1", 100, 12, 1, 8)
    b.button("b1", 94, 20, "toggle")
    b.trap("beast", x=6, y=18, trig_x=4, speed=30, accel=7, max_speed=62)
    b.trap("spike_pop", x=60, y=19, w=1, trig="zone", tx=59, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(84, 19, "land"); b.budget(1)
    L.append(b)

    # 38 وقت متباطئ — Slow Time
    b = LB(38, 104, 23, "وقت متباطئ", "Slow Time", (3, 19), (100, 19), checkpoint=(45, 19), gem=(58, 15),
           hint_ar="داخل الدائرة الباردة يتباطأ الزمن لك وللفخاخ معاً.", hint_en="Inside the cold zone time slows for you and the traps alike.")
    b.floor(0, 16)
    b.zone("slow", 16, 6, 15, 15, scale=0.55)
    b.floor(16, 5); b.floor(24, 6); b.floor(33, 7)
    b.floor(40, 10); b.spikes(42, 19, 2)
    b.floor(53, 12); b.plat(57, 17, 4); b.zone("slow", 55, 6, 8, 15, scale=0.55); b.spikes(60, 19, 2)
    b.floor(68, 36); b.spikes(72, 19, 2); b.spikes(84, 19, 1)
    b.trap("spike_pop", x=96, y=19, w=1, trig="zone", tx=95, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(66, 19, "land"); b.budget(1)
    L.append(b)

    # 39 متاهة حية — Living Maze
    b = LB(39, 100, 23, "متاهة حية", "Living Maze", (3, 19), (96, 19), checkpoint=(72, 19), gem=(64, 10),
           hint_ar="بعض الجدران ليست جدراناً. ابحث عن الفراغ الذي يمر منه الضوء.", hint_en="Some walls are not walls. Look for the gap the light slips through.")
    b.floor(0, 60); b.ceil(0, 100, 0, 2)
    b.pillar(14, 10, 20)            # wall A rows 10..19
    b.plat(10, 17, 3); b.plat(12, 14, 3); b.plat(13, 11, 3)
    b.extra["fake_walls"] = [[26, 13, 2, 7]]
    b.pillar(30, 12, 20)            # real wall B
    b.plat(26, 17, 3); b.plat(28, 14, 3)
    b.spikes(36, 19, 2)
    b.gate("m1", 40, 12, 1, 8); b.button("m1", 33, 20, "toggle")
    b.plat(52, 17, 3); b.plat(55, 15, 3); b.plat(58, 12, 3)
    b.solid(60, 12, 8, 1)
    b.floor(68, 32); b.spikes(76, 19, 2); b.plat(74, 17, 4)
    b.gem_at(64, 10)
    b.echo(2.2)
    b.trap("spike_pop", x=46, y=19, w=1, trig="zone", tx=45, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=84, y=19, w=1, trig="zone", tx=83, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(20, 19, "land"); b.budget(1)
    L.append(b)

    # 40 الزعيم "الظل" — The Shadow
    b = LB(40, 40, 23, "الظل", "The Shadow", (6, 19), (6, 19), checkpoint=(4, 19), gem=(19, 18),
           hint_ar="الظل يقلّد انطلاقك وقفزاتك. غيّر إيقاعك، واضرب القلب حين يظهر.", hint_en="The shadow copies your dashes and jumps. Change your rhythm, and hit the core when it shows.")
    b.floor(0, 40); b.ceil(0, 40)
    b.plat(2, 12, 4); b.plat(34, 12, 4)
    b.set_boss("shadow", (2, 3, 36, 17))
    L.append(b)
    return L


# ============================================================================
#  WORLD 5 — Machine Mind (Grapple + everything)
# ============================================================================
def world5():
    L = []

    # 41 الخطاف — The Grapple
    b = LB(41, 104, 23, "الخطاف", "The Grapple", (3, 19), (100, 19), checkpoint=(46, 19), gem=(39, 10),
           skip_check=True,
           hint_ar="اضغط L قرب الحلقة المضيئة لتسحب نفسك إليها، واستمر بالضغط للصعود.", hint_en="Press L near a glowing ring to pull yourself to it; hold to keep climbing.")
    b.floor(0, 12)
    b.anchor(15, 13); b.anchor(19, 12)
    b.floor(22, 10); b.spikes(28, 19, 2)
    b.anchor(35, 13); b.anchor(39, 12)
    b.floor(42, 10); b.spikes(48, 19, 2)
    b.anchor(55, 13)
    b.floor(58, 12); b.spikes(63, 19, 2)
    b.anchor(73, 13)
    b.floor(77, 27); b.spikes(82, 19, 2); b.spikes(94, 19, 1)
    b.trap("spike_pop", x=88, y=19, w=1, trig="zone", tx=87, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(84, 19, "land"); b.budget(1)
    L.append(b)

    # 42 فخاخ من عاداتك — Traps From Your Habits
    b = LB(42, 100, 23, "فخاخ من عاداتك", "Traps From Your Habits", (3, 19), (96, 19), checkpoint=(52, 19), gem=(65, 15),
           hint_ar="الفخاخ تختار أماكنها من عاداتك المكتسبة. بدّل أماكن قفزك وهبوطك.",
           hint_en="Traps pick their spots from your learned habits. Change where you jump and land.")
    b.floor(0, 16); b.ceil(0, 16)
    b.floor(19, 26); b.spikes(30, 19, 2)
    b.floor(48, 24); b.spikes(58, 19, 2); b.plat(64, 17, 4)
    b.floor(75, 25); b.spikes(84, 19, 1); b.spikes(90, 19, 1)
    for c in [(20, "land"), (23, "jump"), (28, "hesit"), (33, "land"), (37, "jump"), (41, "hesit"), (50, "land"),
              (55, "jump"), (60, "hesit"), (66, "jump"), (70, "land"), (78, "land"), (82, "jump"), (88, "hesit"), (93, "land")]:
        b.cand(c[0], 19, c[1])
    b.budget(10)
    b.trap("spike_pop", x=44, y=19, w=1, trig="zone", tx=43, tw=2, warn=0.34, stay=0.65, retract=True)
    b.trap("spike_pop", x=72, y=19, w=1, trig="zone", tx=71, tw=2, warn=0.34, stay=0.65, retract=True)
    L.append(b)

    # 43 الصدى يستخدم كل قدراتك — The Echo Knows You
    b = LB(43, 104, 23, "الصدى يستخدم كل قدراتك", "The Echo Knows You", (3, 19), (100, 19), checkpoint=(50, 19), gem=(61, 15),
           hint_ar="صدى أسرع يستخدم انطلاقك وقفزك المزدوج. ابقَ متقدماً.", hint_en="A faster echo now uses your dash and double jump. Stay ahead.")
    b.floor(0, 18); b.ceil(0, 18)
    b.floor(22, 19); b.spikes(30, 19, 2)
    b.floor(45, 22); b.spikes(56, 19, 2); b.plat(60, 17, 4)
    b.checkpoint(76, 19)
    b.floor(71, 18); b.spikes(80, 19, 2)
    b.floor(93, 11); b.spikes(96, 19, 1)
    b.trap("spike_pop", x=36, y=19, w=1, trig="zone", tx=35, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=66, y=19, w=1, trig="zone", tx=65, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=98, y=19, w=1, trig="zone", tx=97, tw=2, warn=0.34, stay=0.6, retract=True)
    b.echo(1.6, 2.4)
    b.cand(40, 19, "land"); b.budget(1)
    L.append(b)

    # 44 العالم يدور — The World Turns
    b = LB(44, 24, 36, "العالم يدور", "The World Turns", (4, 29), (14, 2), checkpoint=(6, 29), gem=(12, 16),
           floor_y=30, skip_check=True,
           hint_ar="في الدائرة الدوارة يدور العالم 90 درجة: الجدار يصبح أرضية. اتبع الباب المضيء.",
           hint_en="In the turning ring the world rotates 90 degrees: the wall becomes the floor. Follow the glowing door.")
    b.solid(0, 30, 24, 3)       # bottom floor (rows 30..32)
    b.solid(0, 0, 2, 30)        # left wall
    b.solid(22, 0, 2, 30)       # right wall
    b.solid(0, 0, 24, 2)        # ceiling
    b.zone("rot", 18, 27, 3, 3, rot=90)
    b.zone("rot", 2, 9, 3, 3, rot=180)
    L.append(b)

    # 45 تعاون مع صداك — Cooperate With Your Echo
    b = LB(45, 100, 23, "تعاون مع صداك", "Cooperate With Your Echo", (3, 19), (96, 19), checkpoint=(35, 19), gem=(61, 15),
           hint_ar="اللوحة تفتح الباب فقط عندما يقف عليها صداك. قف عليها برهة ثم اسبق صدىك للباب.",
           hint_en="The plate opens the gate only while your echo stands on it. Stand on it a moment, then race your echo to the gate.")
    b.floor(0, 100); b.ceil(0, 100)
    b.trap("echo_plate", x=16, y=19, w=3, gate="ep")
    b.gate("ep", 27, 12, 1, 8)
    b.echo(2.0)
    b.spikes(44, 19, 2); b.spikes(72, 19, 2); b.spikes(86, 19, 1)
    b.plat(60, 17, 4)
    b.trap("spike_pop", x=50, y=19, w=1, trig="zone", tx=49, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=80, y=19, w=1, trig="zone", tx=79, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(68, 19, "land"); b.budget(1)
    L.append(b)

    # 46 خداع التوقع — Fool the Prediction
    b = LB(46, 104, 23, "خداع التوقع", "Fool the Prediction", (3, 19), (100, 19), checkpoint=(52, 19), gem=(69, 15),
           hint_ar="الفخاخ محسوبة على إيقاعك. توقف، انتظر، اقفز متأخراً أو مبكراً — غيّر أسلوبك لتنجو.",
           hint_en="The traps are set to your rhythm. Stop, wait, jump late or early — change your style to survive.")
    b.floor(0, 104); b.ceil(0, 104, 0, 2)
    for i in range(6):
        x = 18 + i * 12
        b.spikes(x, 19, 1)
    for i in range(18):
        x = 10 + i * 5
        b.cand(x, 19, ["jump", "land", "hesit", "dash"][i % 4])
    b.budget(13)
    b.spikes(66, 19, 1)
    b.plat(68, 17, 4)
    b.capsule(42, 18, half=4, speed=30)
    L.append(b)

    # 47 ذكريات العوالم — Memories of Worlds
    b = LB(47, 110, 23, "ذكريات العوالم", "Memories of Worlds", (3, 19), (105, 19), checkpoint=(40, 19), gem=(71, 13),
           hint_ar="كل ما تعلمته يعود في مكان واحد: إطلاق، مناشير، جسور متحركة، وبوابات.",
           hint_en="Everything you learned returns at once: launches, saws, moving bridges and portals.")
    b.floor(0, 15); b.launcher(13, 20, 2, "up", 500)
    b.floor(20, 15); b.saw(28, 19, path=[[24, 19], [33, 19]], r=6, speed=65)
    b.floor(38, 14); b.spikes(44, 19, 2)
    b.mover(52, 17, 3, (58, 17), t=2.4)
    b.floor(63, 12); b.plat(70, 15, 4); b.spikes(68, 19, 2)
    b.portal(72, 18, (84, 18))
    b.floor(83, 27); b.spikes(88, 19, 1); b.spikes(96, 19, 2)
    b.checkpoint(42, 19); b.checkpoint(88, 19)
    b.trap("spike_pop", x=35, y=19, w=1, trig="zone", tx=34, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(48, 19, "land"); b.budget(1)
    L.append(b)

    # 48 الانهيار — The Collapse
    b = LB(48, 112, 23, "الانهيار", "The Collapse", (3, 19), (106, 19), checkpoint=(56, 19), gem=(75, 15),
           hint_ar="السقف يسقط والجدار يقترب. لا تتردد.", hint_en="The ceiling falls and the wall closes in. Don't hesitate.")
    b.floor(0, 110); b.ceil(0, 112, 0, 2)
    for fx in [14, 24, 34]:
        b.trap("faller", x=fx, y=2, w=2, h=2, delay=0.3)
    for cx in [46, 66, 86]:
        b.trap("crusher", x=cx, y=2, w=4, h=8, drop=10, trig="zone", tx=cx - 3, tw=2, warn=0.4, speed=150, stay=0.45, retract=True)
    b.spikes(30, 19, 1); b.spikes(58, 19, 2); b.spikes(78, 19, 2)
    b.plat(74, 17, 4)
    b.trap("spike_pop", x=52, y=19, w=1, trig="zone", tx=51, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=94, y=19, w=1, trig="zone", tx=93, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("chaser_wall", x=0, y=0, dir="right", thick=2, rows=23, trig_x=26, speed=50, accel=6, max_speed=105, stop_x=100)
    b.cand(62, 19, "land"); b.budget(1)
    L.append(b)

    # 49 الهروب الأخير — The Final Escape
    b = LB(49, 116, 23, "الهروب الأخير", "The Final Escape", (3, 19), (112, 19), checkpoint=(55, 19), gem=(81, 15),
           skip_check=True,
           hint_ar="كل شيء خلفك ينهار: اقفز، انطلق، اخطف، ولا تنظر للأسفل.", hint_en="Everything behind you is collapsing: jump, dash, grapple, and don't look down.")
    b.floor(0, 17)
    b.floor(21, 18); b.spikes(30, 19, 2)
    b.anchor(42, 13); b.anchor(47, 12)
    b.floor(51, 13); b.spikes(60, 19, 2)
    b.floor(68, 18); b.plat(80, 17, 4); b.spikes(84, 19, 2)
    b.floor(91, 25); b.spikes(96, 19, 2)
    b.checkpoint(74, 19)
    b.trap("chaser_wall", x=0, y=0, dir="right", thick=2, rows=23, trig_x=6, speed=55, accel=9, max_speed=115, stop_x=112)
    b.trap("spike_pop", x=64, y=19, w=1, trig="zone", tx=63, tw=2, warn=0.34, stay=0.6, retract=True)
    b.trap("spike_pop", x=104, y=19, w=1, trig="zone", tx=103, tw=2, warn=0.34, stay=0.6, retract=True)
    b.cand(88, 19, "land"); b.budget(1)
    L.append(b)

    # 50 الزعيم "أنت" — Yourself
    b = LB(50, 40, 23, "أنت", "Yourself", (6, 19), (6, 19), checkpoint=(4, 19), gem=(19, 18),
           hint_ar="هو يعرف كل حركاتك لأنه أنت. راقب القلب الأبيض واضرب نبضة الصدى.", hint_en="It knows every move because it is you. Watch for the white core and strike with the echo pulse.")
    b.floor(0, 40); b.ceil(0, 40)
    b.plat(2, 12, 4); b.plat(34, 12, 4)
    b.set_boss("self", (2, 3, 36, 17))
    L.append(b)
    return L


WORLDS = [world1, world2, world3, world4, world5]

def main():
    all_levels = []
    for fn in WORLDS:
        all_levels += fn()
    if "--partial" not in sys.argv:
        assert len(all_levels) == 50, "expected 50 levels, got %d" % len(all_levels)
    seen = set()
    index = {"levels": {}}
    for b in all_levels:
        assert b.id not in seen, "duplicate %d" % b.id
        seen.add(b.id)
        d = b.to_dict()
        wdir = os.path.join(ROOT, "world%d" % b.world)
        os.makedirs(wdir, exist_ok=True)
        with open(os.path.join(wdir, "level_%02d.json" % b.id), "w", encoding="utf-8") as f:
            json.dump(d, f, ensure_ascii=False, separators=(",", ":"))
        index["levels"][str(b.id)] = {
            "ar": b.d["name_ar"], "en": b.d["name_en"], "world": b.world,
            "boss": bool(b.boss), "mech": sorted(set([t.get("t") for t in b.traps] + b.extra.get("mech", [])))
        }
        print("level %02d  %-28s w=%d h=%d solids=%d traps=%d cands=%d" % (b.id, b.d["name_en"], b.w, b.h, len(b.solids), len(b.traps), len(b.cands)))
    with open(os.path.join(ROOT, "index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, separators=(",", ":"))

if __name__ == "__main__":
    main()
