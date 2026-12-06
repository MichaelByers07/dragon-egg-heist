#!/usr/bin/env python3
"""Deterministic moor-nest layout compiler.

Builds the part plan for Dragon Egg Heist's first map, writes the Luau data
module the server builder instantiates, exports JSON, renders the top-down
diagram, and writes docs/maps/moor-nest.md from the measured coordinates.

    python3 tools/moor_nest_layout.py
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.lines import Line2D
from matplotlib.patches import Circle, FancyBboxPatch, Polygon, Rectangle

sys.path.insert(0, str(Path(__file__).resolve().parent))
from validate_layout import validate  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
JSON_PATH = ROOT / "docs" / "maps" / "moor-nest-layout.json"
LUAU_PATH = ROOT / "src" / "server" / "Map" / "Layout.luau"
DOC_PATH = ROOT / "docs" / "maps" / "moor-nest.md"
PNG_PATH = Path("/opt/cursor/artifacts/moor-nest-topdown.png")
PNG_3D_PATH = Path("/opt/cursor/artifacts/moor-nest-3d.png")

SEED = 20261206

# Ground plane is X east, Z north. DogDen sits inside the patrol loop.
DEN_XZ = (0.0, -20.0)
ENTRANCE_XZ = (0.0, -102.0)
GATE_XZ = (0.0, -168.0)
PEN = {"xmin": -40.0, "xmax": 40.0, "zmin": -236.0, "zmax": -168.0}

# Hex-like loop, perimeter ~261. Flat south side so the kitten crosses one leg.
WAYPOINTS = [
    (44.0, -24.0),
    (24.0, 12.0),
    (-24.0, 12.0),
    (-44.0, -24.0),
    (-24.0, -60.0),
    (24.0, -60.0),
]

COMMONS = [(-24.0, -84.0), (-12.0, -78.0), (0.0, -76.0), (14.0, -79.0), (26.0, -86.0)]
UNCOMMONS = [(-14.0, -44.0), (0.0, -44.0), (14.0, -44.0)]
RARE_XZ = (20.0, -30.0)
EPIC_XZ = (0.0, -20.0)

RARE_ROUTE = [ENTRANCE_XZ, (0.0, -78.0), (0.0, -60.0), (16.0, -44.0), RARE_XZ]
EPIC_ROUTE = [
    ENTRANCE_XZ,
    (0.0, -78.0),
    (0.0, -60.0),
    (16.0, -44.0),
    (-10.0, -32.0),
    (6.0, -18.0),
    EPIC_XZ,
]
MOOR_PATH = [GATE_XZ, (8.0, -152.0), (-6.0, -136.0), (4.0, -120.0), ENTRANCE_XZ]


class Rng:
    def __init__(self, seed: int):
        self.state = seed & 0xFFFFFFFF

    def next(self) -> int:
        x = self.state
        x ^= (x << 13) & 0xFFFFFFFF
        x ^= (x >> 17) & 0xFFFFFFFF
        x ^= (x << 5) & 0xFFFFFFFF
        self.state = x & 0xFFFFFFFF
        return self.state

    def unit(self) -> float:
        return self.next() / 4294967295.0

    def range(self, a: float, b: float) -> float:
        return a + (b - a) * self.unit()

    def pick(self, options):
        return options[self.next() % len(options)]


def dist(a, b) -> float:
    return math.hypot(a[0] - b[0], a[1] - b[1])


def dist_to_seg(p, a, b) -> float:
    ax, az = a
    bx, bz = b
    px, pz = p
    dx, dz = bx - ax, bz - az
    length_sq = dx * dx + dz * dz
    if length_sq <= 1e-9:
        return dist(p, a)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / length_sq))
    return math.hypot(px - (ax + t * dx), pz - (az + t * dz))


def dist_to_poly(p, points, closed: bool = False) -> float:
    segs = [(points[i], points[i + 1]) for i in range(len(points) - 1)]
    if closed:
        segs.append((points[-1], points[0]))
    return min(dist_to_seg(p, a, b) for a, b in segs)


def polyline_length(points) -> float:
    return sum(dist(points[i], points[i + 1]) for i in range(len(points) - 1))


def point_at(points, arc: float):
    left = arc
    for i in range(len(points) - 1):
        a, b = points[i], points[i + 1]
        length = dist(a, b)
        if left <= length or i == len(points) - 2:
            t = 0.0 if length < 1e-9 else max(0.0, min(1.0, left / length))
            return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        left -= length
    return points[-1]


def tangent(points, arc: float):
    left = arc
    for i in range(len(points) - 1):
        a, b = points[i], points[i + 1]
        length = dist(a, b)
        if left <= length or i == len(points) - 2:
            if length < 1e-9:
                return (0.0, 1.0)
            return ((b[0] - a[0]) / length, (b[1] - a[1]) / length)
        left -= length
    return (0.0, 1.0)


def r2(value: float) -> float:
    return round(float(value), 2)


class World:
    def __init__(self):
        self.parts: list[dict] = []
        self.terrain: list[dict] = []
        self.lights: list[dict] = []
        self.hides: list[tuple[float, float]] = []
        self._n = 0

    def add(self, **kwargs):
        self._n += 1
        name = kwargs.get("name") or f"Part{self._n}"
        if any(part["name"] == name for part in self.parts):
            name = f"{name}_{self._n}"
        part = {
            "name": name,
            "className": kwargs.get("className", "Part"),
            "shape": kwargs.get("shape", "Block"),
            "size": tuple(kwargs["size"]),
            "position": tuple(kwargs["position"]),
            "rotation": tuple(kwargs.get("rotation", (0.0, 0.0, 0.0))),
            "look": kwargs.get("look"),
            "color": tuple(kwargs["color"]),
            "material": kwargs.get("material", "SmoothPlastic"),
            "transparency": float(kwargs.get("transparency", 0.0)),
            "canCollide": bool(kwargs.get("canCollide", True)),
            "canQuery": bool(kwargs.get("canQuery", False)),
            "canTouch": bool(kwargs.get("canTouch", False)),
            "castShadow": bool(kwargs.get("castShadow", False)),
            "folder": kwargs.get("folder", "Decor"),
            "model": kwargs.get("model", ""),
            "primary": bool(kwargs.get("primary", False)),
            "tags": list(kwargs.get("tags", ())),
            "attributes": dict(kwargs.get("attributes", {})),
        }
        self.parts.append(part)
        return part

    def light(self, parent: str, brightness: float, range_: float, color: tuple[int, int, int]):
        self.lights.append(
            {
                "parent": parent,
                "brightness": brightness,
                "range": range_,
                "r": color[0],
                "g": color[1],
                "b": color[2],
            }
        )


def ground_top(x: float, z: float) -> float:
    if -55 <= x <= 55 and -74 <= z <= 28:
        return 0.45
    if PEN["xmin"] + 2 <= x <= PEN["xmax"] - 2 and PEN["zmin"] + 2 <= z <= PEN["zmax"] - 2:
        return 0.4
    return 0.0


def yaw_between(a, b) -> float:
    return math.degrees(math.atan2(b[0] - a[0], b[1] - a[1]))


# ---------------------------------------------------------------------------
# Terrain and ground slabs
# ---------------------------------------------------------------------------

def build_terrain(world: World):
    world.terrain.append(
        {"op": "block", "x": 0, "y": -16, "z": -90, "sx": 680, "sy": 32, "sz": 720, "yaw": 0, "material": "Grass"}
    )
    hills = [
        (-160, -70, 48, "Grass"),
        (170, -50, 54, "LeafyGrass"),
        (-130, -250, 42, "Grass"),
        (145, -255, 46, "Grass"),
        (0, 86, 58, "Rock"),
        (-90, 62, 36, "Slate"),
        (96, 58, 32, "Rock"),
        (-190, -160, 34, "Grass"),
        (200, -180, 38, "LeafyGrass"),
    ]
    for x, z, radius, material in hills:
        # Buried so the crown rises gently. Kept well clear of the patrol.
        world.terrain.append(
            {
                "op": "ball",
                "x": x,
                "y": -radius * 0.72,
                "z": z,
                "sx": radius,
                "sy": 0,
                "sz": 0,
                "yaw": 0,
                "material": material,
            }
        )

    # Terrain is the walkable moor. A second grass slab at the same height
    # z-fights with it, so the hills and the base fill are the ground.
    world.add(
        name="NestFloor",
        shape="Cylinder",
        size=(0.5, 108, 108),
        position=(0, 0.2, -24),
        rotation=(0, 0, 90),
        color=(96, 98, 108),
        material="Slate",
        canCollide=True,
        canQuery=False,
        castShadow=False,
        folder="Nest",
    )
    world.add(
        name="PenFloor",
        size=(76, 0.35, 64),
        position=(0, 0.22, -202),
        color=(118, 96, 64),
        material="Ground",
        canCollide=True,
        canQuery=False,
        castShadow=False,
        folder="Pen",
    )
    # Worn dirt ribbon. Slightly above the grass so it reads as a path.
    ribbon = list(MOOR_PATH)
    for i in range(len(ribbon) - 1):
        a, b = ribbon[i], ribbon[i + 1]
        length = dist(a, b)
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        world.add(
            name=f"Path_{i+1}",
            size=(9.5, 0.28, length + 1.2),
            position=(mid[0], 0.2, mid[1]),
            look=(b[0] - a[0], 0, b[1] - a[1]),
            color=(154, 122, 78),
            material="Mud",
            canCollide=True,
            canQuery=False,
            castShadow=False,
            folder="Moor",
        )


# ---------------------------------------------------------------------------
# Pen: fence, gate, spawn, cradles, hoard, expansion post
# ---------------------------------------------------------------------------

def build_pen(world: World):
    post_h = 11.0
    post = (1.35, post_h, 1.35)
    wood = (118, 78, 46)
    wood_dark = (86, 56, 36)
    spacing = 6.0

    def posts_along(x0, z0, x1, z1, skip_gate=False):
        length = math.hypot(x1 - x0, z1 - z0)
        steps = max(1, int(round(length / spacing)))
        points = []
        for i in range(steps + 1):
            t = i / steps
            x = x0 + (x1 - x0) * t
            z = z0 + (z1 - z0) * t
            if skip_gate and abs(x) < 2.6:
                continue
            points.append((x, z))
        return points

    x0, x1 = PEN["xmin"], PEN["xmax"]
    z0, z1 = PEN["zmin"], PEN["zmax"]
    walls = {
        "South": posts_along(x0, z0, x1, z0),
        "North": posts_along(x0, z1, x1, z1, skip_gate=True),
        "West": posts_along(x0, z0 + spacing, x0, z1 - spacing),
        "East": posts_along(x1, z0 + spacing, x1, z1 - spacing),
    }
    # Gate jambs, 4 studs of clear width between the inner faces.
    walls["North"].extend([(-2.7, z1), (2.7, z1)])

    for wall, points in walls.items():
        points.sort()
        for index, (x, z) in enumerate(points):
            world.add(
                name=f"FencePost_{wall}_{index+1}",
                size=post,
                position=(x, post_h / 2, z),
                color=wood if index % 2 == 0 else wood_dark,
                material="Wood",
                canCollide=True,
                castShadow=True,
                folder="Pen/Fence",
            )
        for index in range(len(points) - 1):
            a, b = points[index], points[index + 1]
            gap = dist(a, b)
            if gap > 8.0 or gap < 0.4:
                continue
            if wall == "North" and a[0] < 0 < b[0]:
                continue
            mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
            for rail_i, y in enumerate((3.1, 7.4)):
                world.add(
                    name=f"FenceRail_{wall}_{index+1}_{rail_i+1}",
                    size=(0.45, 0.55, gap),
                    position=(mid[0], y, mid[1]),
                    look=(b[0] - a[0], 0, b[1] - a[1]),
                    color=wood_dark,
                    material="Wood",
                    canCollide=True,
                    castShadow=False,
                    folder="Pen/Fence",
                )

    # Lintel over the kitten gap. Opening below it is 6 studs tall and 4 wide.
    world.add(
        name="GateLintel",
        size=(6.8, 5.0, 1.5),
        position=(0, 8.5, z1),
        color=wood,
        material="Wood",
        canCollide=True,
        castShadow=True,
        folder="Pen/Fence",
    )
    world.add(
        name="HomeGate",
        size=(3.6, 5.6, 3.2),
        position=(0, 2.8, z1),
        color=(255, 255, 255),
        material="SmoothPlastic",
        transparency=1,
        canCollide=False,
        canQuery=True,
        canTouch=True,
        castShadow=False,
        folder="Pen",
        tags=("HomeGate",),
    )

    world.add(
        name="PlayerSpawn",
        className="SpawnLocation",
        size=(7, 1, 7),
        position=(0, 0.9, -224),
        rotation=(0, 180, 0),
        color=(226, 186, 120),
        material="WoodPlanks",
        canCollide=True,
        canQuery=True,
        canTouch=True,
        castShadow=False,
        folder="Pen",
        tags=("PlayerSpawn",),
    )

    xs = [-20, -12, -4, 4, 12, 20]
    zs = [-196, -212]
    index = 1
    for row, z in enumerate(zs):
        for x in xs:
            model = f"Cradle_{index:02d}"
            y0 = ground_top(x, z)
            world.add(
                name=f"{model}_Base",
                size=(3.3, 1.15, 3.3),
                position=(x, y0 + 0.58, z),
                color=(132, 86, 52),
                material="Wood",
                canCollide=True,
                canQuery=True,
                canTouch=True,
                castShadow=True,
                folder="Pen",
                model=model,
                primary=True,
                tags=("PenCradle",),
                attributes={"Index": index},
            )
            world.add(
                name=f"{model}_Bowl",
                shape="Cylinder",
                size=(0.55, 2.5, 2.5),
                position=(x, y0 + 1.35, z),
                rotation=(0, 0, 90),
                color=(168, 122, 74),
                material="Wood",
                canCollide=True,
                canQuery=True,
                canTouch=True,
                castShadow=False,
                folder="Pen",
                model=model,
            )
            cloth = (236, 206, 196) if index > 4 else (255, 228, 210)
            world.add(
                name=f"{model}_Cloth",
                size=(2.15, 0.22, 2.15),
                position=(x, y0 + 1.55, z),
                color=cloth,
                material="Fabric",
                canCollide=False,
                canQuery=True,
                canTouch=False,
                castShadow=False,
                folder="Pen",
                model=model,
            )
            index += 1

    world.add(
        name="HoardPad",
        shape="Cylinder",
        size=(0.7, 11, 11),
        position=(-30, 0.75, -204),
        rotation=(0, 0, 90),
        color=(120, 124, 132),
        material="Cobblestone",
        canCollide=True,
        canQuery=True,
        canTouch=True,
        castShadow=True,
        folder="Pen",
        model="HoardPad",
        primary=True,
        tags=("HoardPad",),
    )
    world.add(
        name="HoardRim",
        shape="Cylinder",
        size=(0.35, 12.2, 12.2),
        position=(-30, 0.55, -204),
        rotation=(0, 0, 90),
        color=(212, 170, 70),
        material="Metal",
        canCollide=False,
        canQuery=True,
        castShadow=False,
        folder="Pen",
        model="HoardPad",
    )

    world.add(
        name="ExpansionPost",
        size=(1.15, 8.5, 1.15),
        position=(30, 4.65, -180),
        color=(110, 74, 42),
        material="Wood",
        canCollide=True,
        canQuery=True,
        canTouch=True,
        castShadow=True,
        folder="Pen",
        model="ExpansionPost",
        primary=True,
        tags=("ExpansionPost",),
    )
    world.add(
        name="ExpansionBoard",
        size=(2.4, 1.6, 0.28),
        position=(30, 7.3, -179.2),
        color=(196, 154, 92),
        material="WoodPlanks",
        canCollide=False,
        canQuery=True,
        castShadow=False,
        folder="Pen",
        model="ExpansionPost",
    )

    for side, x in (("L", -8.0), ("R", 8.0)):
        _lantern(world, f"PenLantern{side}", x, -174.0, folder="Pen")
    for side, x in (("L", -9.0), ("R", 9.0)):
        _lantern(world, f"GateLantern{side}", x, -160.0, folder="Moor")


def _lantern(world: World, name: str, x: float, z: float, folder: str):
    y0 = ground_top(x, z)
    world.add(
        name=f"{name}Post",
        size=(0.45, 5.2, 0.45),
        position=(x, y0 + 2.6, z),
        color=(72, 64, 58),
        material="Metal",
        canCollide=True,
        castShadow=True,
        folder=folder,
    )
    head = f"{name}Head"
    world.add(
        name=head,
        size=(1.15, 1.35, 1.15),
        position=(x, y0 + 5.6, z),
        color=(255, 186, 96),
        material="Neon",
        canCollide=False,
        castShadow=False,
        folder=folder,
    )
    world.add(
        name=f"{name}Cap",
        size=(1.55, 0.28, 1.55),
        position=(x, y0 + 6.4, z),
        color=(58, 52, 48),
        material="Metal",
        canCollide=False,
        castShadow=False,
        folder=folder,
    )
    world.light(head, 1.35, 22, (255, 186, 110))


# ---------------------------------------------------------------------------
# Nest gameplay: entrance, eggs, dog markers, bowl
# ---------------------------------------------------------------------------

def build_nest_gameplay(world: World):
    world.add(
        name="NestEntrance",
        shape="Cylinder",
        size=(0.45, 12, 12),
        position=(ENTRANCE_XZ[0], 0.55, ENTRANCE_XZ[1]),
        rotation=(0, 0, 90),
        color=(168, 164, 150),
        material="Limestone",
        canCollide=True,
        canQuery=True,
        canTouch=True,
        castShadow=True,
        folder="Nest",
        model="NestEntrance",
        primary=True,
        tags=("NestEntrance",),
    )
    world.add(
        name="NestEntranceRing",
        shape="Cylinder",
        size=(0.18, 13.4, 13.4),
        position=(ENTRANCE_XZ[0], 0.82, ENTRANCE_XZ[1]),
        rotation=(0, 30, 90),
        color=(255, 214, 140),
        material="Neon",
        transparency=0.45,
        canCollide=False,
        canQuery=True,
        castShadow=False,
        folder="Nest",
        model="NestEntrance",
    )
    world.light("NestEntranceRing", 0.6, 14, (255, 206, 140))

    for order, (x, z) in enumerate(WAYPOINTS, start=1):
        world.add(
            name=f"DogWaypoint_{order}",
            size=(4, 4, 4),
            position=(x, 3, z),
            color=(255, 255, 255),
            transparency=1,
            canCollide=False,
            canQuery=True,
            canTouch=False,
            castShadow=False,
            folder="Nest/Dog",
            tags=("DogWaypoint",),
            attributes={"Order": order},
        )

    world.add(
        name="DogDen",
        size=(26, 16, 26),
        position=(DEN_XZ[0], 9, DEN_XZ[1]),
        color=(255, 255, 255),
        transparency=1,
        canCollide=False,
        canQuery=True,
        canTouch=False,
        castShadow=False,
        folder="Nest/Dog",
        tags=("DogDen",),
    )
    world.add(
        name="DogSpawn",
        size=(6, 6, 6),
        position=(8, 4, -32),
        color=(255, 255, 255),
        transparency=1,
        canCollide=False,
        canQuery=True,
        canTouch=False,
        castShadow=False,
        folder="Nest/Dog",
        tags=("DogSpawn",),
    )

    _egg(world, "Egg_Common_1", COMMONS[0], "Common")
    _egg(world, "Egg_Common_2", COMMONS[1], "Common")
    _egg(world, "Egg_Common_3", COMMONS[2], "Common")
    _egg(world, "Egg_Common_4", COMMONS[3], "Common")
    _egg(world, "Egg_Common_5", COMMONS[4], "Common")
    _egg(world, "Egg_Uncommon_1", UNCOMMONS[0], "Uncommon")
    _egg(world, "Egg_Uncommon_2", UNCOMMONS[1], "Uncommon")
    _egg(world, "Egg_Uncommon_3", UNCOMMONS[2], "Uncommon")
    _egg(world, "Egg_Rare", RARE_XZ, "Rare")
    _egg(world, "Egg_Epic", EPIC_XZ, "Epic")

    _bowl(world)


def _egg(world: World, name: str, xz, tier: str):
    x, z = xz
    y0 = ground_top(x, z)
    styles = {
        "Common": {"pedestal": 0.0, "disc": 3.1, "ring": 0.0, "color": (150, 148, 142), "neon": (186, 186, 180)},
        "Uncommon": {"pedestal": 0.8, "disc": 3.6, "ring": 5.0, "color": (126, 158, 124), "neon": (110, 230, 150)},
        "Rare": {"pedestal": 2.4, "disc": 4.2, "ring": 6.2, "color": (110, 140, 190), "neon": (90, 170, 255)},
        "Epic": {"pedestal": 4.2, "disc": 5.0, "ring": 7.4, "color": (186, 140, 64), "neon": (255, 186, 70)},
    }
    style = styles[tier]
    model = name
    foot = y0
    if style["pedestal"] > 0:
        world.add(
            name=f"{name}_Pedestal",
            size=(1.35, style["pedestal"], 1.35),
            position=(x, foot + style["pedestal"] / 2, z),
            color=style["color"],
            material="Slate",
            canCollide=True,
            canQuery=True,
            canTouch=True,
            castShadow=True,
            folder="Nest/Eggs",
            model=model,
        )
        foot += style["pedestal"]
    world.add(
        name=f"{name}_Pad",
        shape="Cylinder",
        size=(0.32, style["disc"], style["disc"]),
        position=(x, foot + 0.16, z),
        rotation=(0, 0, 90),
        color=style["color"],
        material="Limestone",
        canCollide=True,
        canQuery=True,
        canTouch=True,
        castShadow=True,
        folder="Nest/Eggs",
        model=model,
        primary=True,
        tags=("EggSlot",),
        attributes={"Tier": tier},
    )
    if style["ring"] > 0:
        ring_name = f"{name}_Ring"
        world.add(
            name=ring_name,
            shape="Cylinder",
            size=(0.16, style["ring"], style["ring"]),
            position=(x, foot + 0.42, z),
            rotation=(0, 20, 90),
            color=style["neon"],
            material="Neon",
            transparency=0.35 if tier != "Epic" else 0.18,
            canCollide=False,
            canQuery=True,
            castShadow=False,
            folder="Nest/Eggs",
            model=model,
        )
        if tier in ("Rare", "Epic"):
            world.light(ring_name, 0.85 if tier == "Rare" else 1.25, 18 if tier == "Rare" else 28, style["neon"])


def _bowl(world: World):
    cx, cz = DEN_XZ
    y0 = ground_top(cx, cz)
    world.add(
        name="BowlHay",
        shape="Cylinder",
        size=(0.5, 22, 22),
        position=(cx, y0 + 0.28, cz),
        rotation=(0, 0, 90),
        color=(214, 176, 96),
        material="Fabric",
        canCollide=True,
        canQuery=False,
        castShadow=False,
        folder="Nest/Bowl",
    )
    panels = 14
    for i in range(panels):
        theta = (i / panels) * math.tau
        # theta 0 faces +Z (north). Leave the south side open for the kitten.
        x = cx + math.sin(theta) * 12.8
        z = cz + math.cos(theta) * 12.8
        if z < cz - 8.0:
            continue
        world.add(
            name=f"BowlStraw_{i+1}",
            size=(5.4, 6.4, 1.8),
            position=(x, y0 + 3.3, z),
            look=(x - cx, 0.85, z - cz),
            color=(206, 164, 82) if i % 2 == 0 else (184, 142, 70),
            material="Wood",
            canCollide=True,
            castShadow=True,
            folder="Nest/Bowl",
        )
    rng = Rng(SEED + 7)
    for i in range(10):
        theta = rng.range(0.4, math.tau - 0.4)
        radius = rng.range(10.5, 15.2)
        x = cx + math.sin(theta) * radius
        z = cz + math.cos(theta) * radius
        if z < cz - 7:
            z = cz - 4
        world.add(
            name=f"Twig_{i+1}",
            shape="Cylinder",
            size=(rng.range(4.5, 7.5), 0.45, 0.45),
            position=(x, y0 + rng.range(3.2, 6.4), z),
            rotation=(rng.range(-30, 30), rng.range(0, 180), rng.range(50, 130)),
            color=(102, 72, 44),
            material="Wood",
            canCollide=False,
            castShadow=False,
            folder="Nest/Bowl",
        )


# ---------------------------------------------------------------------------
# Hides, sight blockers, dressing
# ---------------------------------------------------------------------------

def build_hides(world: World):
    hides: list[tuple[float, float]] = []

    def far_enough(x, z, minimum=8.0) -> bool:
        return all(dist((x, z), other) >= minimum for other in hides)

    def try_add(x, z) -> bool:
        if dist_to_poly((x, z), WAYPOINTS, closed=True) < 6.15:
            return False
        if not far_enough(x, z):
            return False
        hides.append((r2(x), r2(z)))
        return True

    # One bush just south of each common egg, away from the dog.
    for x, z in COMMONS:
        try_add(x, z - 8.0)

    def cover(route, max_gap: float):
        length = polyline_length(route)
        step = max(8.5, max_gap * 0.62)
        targets = []
        arc = min(step, max_gap * 0.7)
        while arc < length - 1:
            targets.append(arc)
            arc += step
        if not targets or length - targets[-1] > max_gap * 0.55:
            targets.append(max(0.0, length - max_gap * 0.6))
        for target in targets:
            placed = False
            for delta in (0, 2, -2, 4, -4, 6, -6, 8, -8, 10, -10):
                sample_arc = min(length, max(0.0, target + delta))
                x, z = point_at(route, sample_arc)
                tx, tz = tangent(route, sample_arc)
                candidates = [(x, z)]
                for offset in (3.5, -3.5, 5.5, -5.5):
                    candidates.append((x + -tz * offset, z + tx * offset))
                for cx, cz in candidates:
                    if dist_to_poly((cx, cz), route) > 7.6:
                        continue
                    if try_add(cx, cz):
                        placed = True
                        break
                if placed:
                    break

    for route in (EPIC_ROUTE, RARE_ROUTE):
        cover(route, 16.0 if route is EPIC_ROUTE else 18.0)
    for egg in UNCOMMONS:
        cover([ENTRANCE_XZ, egg], 22.0)
    # Approach bushes on the moor, outside the leash.
    for arc_point in (MOOR_PATH[1], MOOR_PATH[2], MOOR_PATH[3], (-14.0, -158.0), (16.0, -144.0)):
        try_add(arc_point[0] + (6 if arc_point[0] <= 0 else -6), arc_point[1])

    world.hides = hides
    for index, (x, z) in enumerate(hides, start=1):
        # Barrels are solid. Keep them well off the patrol so the dog's corridor stays clear.
        if index % 5 == 0 and dist_to_poly((x, z), WAYPOINTS, closed=True) >= 16:
            _barrel(world, index, x, z)
        else:
            _bush(world, index, x, z)


def _bush(world: World, index: int, x: float, z: float):
    model = f"HideBush_{index:02d}"
    y0 = ground_top(x, z)
    rng = Rng(SEED + index * 17)
    greens = [(64, 120, 62), (78, 138, 70), (92, 112, 64), (54, 102, 78)]
    world.add(
        name=f"{model}_Stem",
        size=(0.5, 1.4, 0.5),
        position=(x, y0 + 0.7, z),
        color=(70, 58, 40),
        material="Wood",
        canCollide=False,
        canQuery=True,
        castShadow=False,
        folder="Moor/Hides",
        model=model,
        primary=True,
        tags=("HideSpot",),
    )
    for n, (dx, dz, h, s) in enumerate(
        ((0.0, 0.0, 1.7, 2.5), (1.1, 0.4, 1.35, 1.8), (-0.9, 0.5, 1.25, 1.7), (0.2, -1.0, 1.15, 1.5))
    ):
        world.add(
            name=f"{model}_Leaf_{n+1}",
            shape="Ball",
            size=(s, s * 0.85, s),
            position=(x + dx, y0 + h, z + dz),
            color=rng.pick(greens),
            material="Grass",
            canCollide=False,
            canQuery=True,
            castShadow=False,
            folder="Moor/Hides",
            model=model,
        )


def _barrel(world: World, index: int, x: float, z: float):
    model = f"HideBarrel_{index:02d}"
    y0 = ground_top(x, z)
    world.add(
        name=f"{model}_Body",
        shape="Cylinder",
        size=(2.4, 1.8, 1.8),
        position=(x, y0 + 1.2, z),
        rotation=(0, 0, 90),
        color=(122, 78, 44),
        material="Wood",
        canCollide=True,
        canQuery=True,
        canTouch=True,
        castShadow=True,
        folder="Moor/Hides",
        model=model,
        primary=True,
        tags=("HideSpot",),
    )
    world.add(
        name=f"{model}_Band",
        shape="Cylinder",
        size=(0.28, 1.95, 1.95),
        position=(x, y0 + 1.7, z),
        rotation=(0, 0, 90),
        color=(70, 70, 74),
        material="Metal",
        canCollide=False,
        canQuery=True,
        castShadow=False,
        folder="Moor/Hides",
        model=model,
    )


def build_sight_blockers(world: World):
    # Rocky teeth inside the loop, beside the sneak path, clear of the dog corridor.
    # Keep each rock's footprint outside the dog corridor (12 studs + radius).
    rocks = [
        (28, -40, 3.2, 8.0),
        (-28, -40, 3.2, 7.5),
        (8, -34, 3.0, 8.0),
        (-10, -26, 3.0, 7.5),
        (16, -12, 3.0, 8.0),
        (-16, -10, 3.0, 7.5),
        (34, -46, 3.6, 9.0),
        (-36, -46, 3.4, 8.5),
        (0, 36, 6.0, 14.0),
        (22, 40, 5.5, 12.0),
        (-24, 38, 5.2, 12.0),
    ]
    for index, (x, z, radius, height) in enumerate(rocks, start=1):
        if dist_to_poly((x, z), WAYPOINTS, closed=True) < 13.0 + radius:
            continue
        y0 = ground_top(x, z)
        world.add(
            name=f"SightRock_{index}",
            shape="Ball",
            size=(radius * 2.1, height, radius * 1.7),
            position=(x, y0 + height * 0.38, z),
            color=(112, 116, 122) if index % 2 == 0 else (86, 96, 90),
            material="Rock",
            canCollide=True,
            canQuery=True,
            castShadow=True,
            folder="Nest/Rocks",
            tags=("DogSightBlocker",),
        )
        if index % 2 == 0:
            world.add(
                name=f"SightMoss_{index}",
                shape="Ball",
                size=(radius * 0.9, radius * 0.45, radius * 0.8),
                position=(x + 0.6, y0 + height * 0.72, z - 0.4),
                color=(78, 128, 74),
                material="Grass",
                canCollide=False,
                canQuery=False,
                castShadow=False,
                folder="Nest/Rocks",
            )


def build_dressing(world: World):
    rng = Rng(SEED)
    trees = [
        (-36, -150, 30, 8),
        (34, -144, 34, -6),
        (-52, -124, 26, 12),
        (48, -118, 32, 4),
        (-72, -196, 38, -10),
        (68, -214, 28, 6),
        (-64, -86, 36, 14),
        (70, -78, 30, -8),
        (-96, -40, 40, 5),
        (88, -36, 34, -12),
        (18, 48, 42, 7),
        (-28, 46, 36, -5),
        (110, -160, 44, 3),
        (-120, -170, 32, 9),
        (40, -230, 24, -4),
        (-46, -250, 28, 6),
    ]
    for index, (x, z, height, lean) in enumerate(trees, start=1):
        if dist_to_poly((x, z), WAYPOINTS, closed=True) < 22:
            continue
        if dist_to_poly((x, z), MOOR_PATH) < 8 and z < -100:
            continue
        _tree(world, index, x, z, height, lean)

    # Scattered moor rocks that are dressing, not sight blockers.
    for index in range(42):
        x = rng.range(-150, 150)
        z = rng.range(-250, 60)
        radius = rng.range(1.6, 4.2)
        if _blocked(x, z, radius):
            continue
        y0 = ground_top(x, z)
        world.add(
            name=f"MoorRock_{index+1}",
            shape="Ball",
            size=(radius * 2, radius * 1.3, radius * 1.8),
            position=(x, y0 + radius * 0.35, z),
            rotation=(0, rng.range(0, 180), 0),
            color=rng.pick([(120, 124, 128), (98, 108, 104), (140, 136, 128)]),
            material="Rock",
            canCollide=radius > 2.8,
            canQuery=False,
            castShadow=radius > 3,
            folder="Moor/Rocks",
        )

    for index in range(420):
        x = rng.range(-170, 170)
        z = rng.range(-260, 70)
        if _blocked(x, z, 0.8):
            continue
        y0 = ground_top(x, z)
        height = rng.range(1.1, 2.8)
        world.add(
            name=f"Grass_{index+1}",
            className="WedgePart",
            size=(rng.range(0.7, 1.5), height, rng.range(1.2, 2.4)),
            position=(x, y0 + height / 2, z),
            rotation=(0, rng.range(0, 360), 0),
            color=rng.pick([(112, 164, 78), (86, 140, 68), (134, 156, 72), (96, 132, 90)]),
            material="Grass",
            canCollide=False,
            canQuery=False,
            castShadow=False,
            folder="Moor/Flora",
        )

    for index in range(140):
        x = rng.range(-155, 155)
        z = rng.range(-255, 40)
        if _blocked(x, z, 0.6):
            continue
        y0 = ground_top(x, z)
        world.add(
            name=f"Heather_{index+1}",
            shape="Ball",
            size=(rng.range(1.2, 2.2), rng.range(0.7, 1.3), rng.range(1.2, 2.0)),
            position=(x, y0 + 0.6, z),
            color=rng.pick([(168, 120, 176), (146, 104, 164), (186, 140, 170)]),
            material="Grass",
            canCollide=False,
            canQuery=False,
            castShadow=False,
            folder="Moor/Flora",
        )

    clusters = [
        (-18, -110),
        (16, -108),
        (-30, -96),
        (22, -92),
        (8, -66),
        (-20, -58),
        (48, -150),
        (-55, -180),
        (60, -200),
        (-70, -210),
        (30, -240),
        (-18, -250),
        (90, -90),
        (-100, -100),
    ]
    m_index = 1
    for cx, cz in clusters:
        for _ in range(3):
            x = cx + rng.range(-3.5, 3.5)
            z = cz + rng.range(-3.5, 3.5)
            if dist_to_poly((x, z), WAYPOINTS, closed=True) < 14:
                continue
            cap = rng.pick([(80, 230, 170), (120, 255, 190), (186, 120, 255)])
            stem_h = rng.range(1.2, 3.4)
            y0 = ground_top(x, z)
            world.add(
                name=f"MushroomStem_{m_index}",
                shape="Cylinder",
                size=(stem_h, 0.55, 0.55),
                position=(x, y0 + stem_h / 2, z),
                rotation=(0, 0, 90),
                color=(232, 222, 206),
                material="SmoothPlastic",
                canCollide=False,
                canQuery=False,
                castShadow=False,
                folder="Moor/Flora",
            )
            cap_name = f"MushroomCap_{m_index}"
            world.add(
                name=cap_name,
                shape="Ball",
                size=(1.8, 0.9, 1.8),
                position=(x, y0 + stem_h + 0.15, z),
                color=cap,
                material="Neon",
                canCollide=False,
                canQuery=False,
                castShadow=False,
                folder="Moor/Flora",
            )
            if m_index in (1, 7, 13):
                world.light(cap_name, 0.45, 9, cap)
            m_index += 1

    # Bones and coins spilled just north of the bowl, still inside the den.
    for index, (x, z, length, yaw) in enumerate(
        [
            (-6, -8, 6.5, 20),
            (5, -6, 5.5, -30),
            (-3, -4, 4.2, 70),
            (7, -12, 7.0, 10),
            (2, -9, 3.6, 110),
            (-8, -14, 5.0, -15),
        ]
    ):
        y0 = ground_top(x, z)
        world.add(
            name=f"Bone_{index+1}",
            shape="Cylinder",
            size=(length, 0.55, 0.55),
            position=(x, y0 + 0.35, z),
            rotation=(0, yaw, 90),
            color=(232, 224, 204),
            material="Limestone",
            canCollide=False,
            canQuery=False,
            castShadow=False,
            folder="Nest/Hoard",
        )
    for index in range(14):
        theta = rng.range(0, math.tau)
        radius = rng.range(13.5, 18.5)
        x = DEN_XZ[0] + math.cos(theta) * radius
        z = DEN_XZ[1] + math.sin(theta) * radius * 0.7 + 6
        if dist_to_poly((x, z), WAYPOINTS, closed=True) < 14:
            continue
        y0 = ground_top(x, z)
        world.add(
            name=f"Coin_{index+1}",
            shape="Cylinder",
            size=(0.16, rng.range(1.3, 2.1), rng.range(1.3, 2.1)),
            position=(x, y0 + 0.12, z),
            rotation=(0, rng.range(0, 180), 90),
            color=(255, 204, 72),
            material="Metal",
            canCollide=False,
            canQuery=False,
            castShadow=False,
            folder="Nest/Hoard",
        )


def _tree(world: World, index: int, x: float, z: float, height: float, lean: float):
    y0 = 0.0
    trunk = f"Tree_{index}_Trunk"
    world.add(
        name=trunk,
        shape="Cylinder",
        size=(height, 1.7, 1.7),
        position=(x + lean * 0.15, y0 + height / 2, z),
        rotation=(0, 0, 90 + lean * 0.15),
        color=(78, 60, 46),
        material="Wood",
        canCollide=True,
        canQuery=False,
        castShadow=True,
        folder="Moor/Trees",
    )
    for n, (dy, dx, dz, length) in enumerate(
        ((0.72, 4.5, 1.2, height * 0.38), (0.58, -3.8, -1.4, height * 0.32), (0.84, 1.5, -3.6, height * 0.28))
    ):
        world.add(
            name=f"Tree_{index}_Branch_{n+1}",
            shape="Cylinder",
            size=(length, 0.55, 0.55),
            position=(x + dx, y0 + height * dy, z + dz),
            rotation=(20 * (n - 1), 40 * n + lean, 70),
            color=(64, 50, 40),
            material="Wood",
            canCollide=False,
            canQuery=False,
            castShadow=False,
            folder="Moor/Trees",
        )


def _blocked(x: float, z: float, radius: float) -> bool:
    if PEN["xmin"] - 2 <= x <= PEN["xmax"] + 2 and PEN["zmin"] - 2 <= z <= PEN["zmax"] + 4:
        return True
    if dist_to_poly((x, z), WAYPOINTS, closed=True) < 16 + radius:
        return True
    if dist_to_poly((x, z), MOOR_PATH) < 6 + radius:
        return True
    if dist((x, z), DEN_XZ) < 14 + radius:
        return True
    if dist((x, z), ENTRANCE_XZ) < 8:
        return True
    return False


# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------

def egg_records():
    records = []
    for index, xz in enumerate(COMMONS, start=1):
        records.append(
            {
                "name": f"Egg_Common_{index}",
                "tier": "Common",
                "x": xz[0],
                "z": xz[1],
                "route": [list(ENTRANCE_XZ), list(xz)],
            }
        )
    for index, xz in enumerate(UNCOMMONS, start=1):
        records.append(
            {
                "name": f"Egg_Uncommon_{index}",
                "tier": "Uncommon",
                "x": xz[0],
                "z": xz[1],
                "route": [list(ENTRANCE_XZ), list(xz)],
            }
        )
    records.append({"name": "Egg_Rare", "tier": "Rare", "x": RARE_XZ[0], "z": RARE_XZ[1], "route": [list(p) for p in RARE_ROUTE]})
    records.append({"name": "Egg_Epic", "tier": "Epic", "x": EPIC_XZ[0], "z": EPIC_XZ[1], "route": [list(p) for p in EPIC_ROUTE]})
    return records


def build_payload(world: World) -> dict:
    instances = []
    models: dict[str, dict] = {}
    for part in world.parts:
        instances.append(
            {
                "kind": "part",
                "name": part["name"],
                "shape": part["shape"],
                "tags": [] if part["model"] else part["tags"],
                "attributes": {} if part["model"] else part["attributes"],
                "transparency": part["transparency"],
                "canCollide": part["canCollide"],
                "canQuery": part["canQuery"],
                "canTouch": part["canTouch"],
                "anchored": True,
                "castShadow": part["castShadow"],
                "x": part["position"][0],
                "y": part["position"][1],
                "z": part["position"][2],
                "sx": part["size"][0],
                "sy": part["size"][1],
                "sz": part["size"][2],
                "rx": part["rotation"][0],
                "ry": part["rotation"][1],
                "rz": part["rotation"][2],
                "model": part["model"],
            }
        )
        if part["model"]:
            bucket = models.setdefault(
                part["model"],
                {"kind": "model", "name": part["model"], "tags": [], "attributes": {}, "anchored": True, "canQuery": True},
            )
            if part["primary"]:
                bucket["tags"] = part["tags"]
                bucket["attributes"] = part["attributes"]
                bucket["x"] = part["position"][0]
                bucket["y"] = part["position"][1]
                bucket["z"] = part["position"][2]
                bucket["transparency"] = part["transparency"]
                bucket["canCollide"] = part["canCollide"]
    instances.extend(models.values())

    cradles = []
    for part in world.parts:
        if "PenCradle" in part["tags"]:
            cradles.append({"index": part["attributes"]["Index"], "x": part["position"][0], "z": part["position"][2]})
    cradles.sort(key=lambda c: c["index"])

    return {
        "seed": SEED,
        "partCount": len(world.parts),
        "den": {"x": DEN_XZ[0], "y": 9, "z": DEN_XZ[1]},
        "entrance": {"x": ENTRANCE_XZ[0], "y": 0.55, "z": ENTRANCE_XZ[1]},
        "gate": {"x": GATE_XZ[0], "y": 2.8, "z": GATE_XZ[1]},
        "spawn": {"x": 0, "y": 0.9, "z": -224},
        "pen": PEN,
        "waypoints": [
            {"order": order, "x": x, "y": 3, "z": z} for order, (x, z) in enumerate(WAYPOINTS, start=1)
        ],
        "eggs": egg_records(),
        "hides": [{"x": x, "z": z} for x, z in world.hides],
        "cradles": cradles,
        "instances": instances,
    }


def lua_num(value: float) -> str:
    value = r2(value) if isinstance(value, float) else value
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    if isinstance(value, float):
        return f"{value:.2f}".rstrip("0").rstrip(".")
    return str(value)


def lua_vec(values) -> str:
    return "{" + ", ".join(lua_num(v) for v in values) + "}"


def lua_attrs(attrs: dict) -> str:
    if not attrs:
        return "{}"
    bits = []
    for key, value in attrs.items():
        if isinstance(value, str):
            bits.append(f'{key} = "{value}"')
        else:
            bits.append(f"{key} = {int(value)}")
    return "{ " + ", ".join(bits) + " }"


def emit_luau(world: World) -> str:
    lines = [
        "--!strict",
        "-- Generated by tools/moor_nest_layout.py. Do not edit by hand.",
        "-- Rebuild with: python3 tools/moor_nest_layout.py",
        f"-- Seed {SEED}. Parts {len(world.parts)}.",
        "-- stylua: ignore start",
        "",
        "local Layout = {}",
        f"Layout.seed = {SEED}",
        f"Layout.partCount = {len(world.parts)}",
        "",
        "Layout.terrain = {",
    ]
    for op in world.terrain:
        lines.append(
            "\t{ op = \"%s\", x = %s, y = %s, z = %s, sx = %s, sy = %s, sz = %s, yaw = %s, material = \"%s\" },"
            % (
                op["op"],
                lua_num(op["x"]),
                lua_num(op["y"]),
                lua_num(op["z"]),
                lua_num(op["sx"]),
                lua_num(op["sy"]),
                lua_num(op["sz"]),
                lua_num(op["yaw"]),
                op["material"],
            )
        )
    lines.append("}")
    lines.append("")
    lines.append("Layout.lights = {")
    for light in world.lights:
        lines.append(
            "\t{ parent = \"%s\", brightness = %s, range = %s, r = %d, g = %d, b = %d },"
            % (light["parent"], lua_num(light["brightness"]), lua_num(light["range"]), light["r"], light["g"], light["b"])
        )
    lines.append("}")
    lines.append("")
    lines.append("Layout.parts = {")
    for part in world.parts:
        look = "nil" if not part["look"] else lua_vec(part["look"])
        tags = "{" + ", ".join(f'"{tag}"' for tag in part["tags"]) + "}"
        lines.append(
            "\t{ name = \"%s\", className = \"%s\", shape = \"%s\", size = %s, position = %s, rotation = %s, look = %s, color = {%d, %d, %d}, material = \"%s\", transparency = %s, canCollide = %s, canQuery = %s, canTouch = %s, castShadow = %s, folder = \"%s\", model = \"%s\", primary = %s, tags = %s, attributes = %s },"
            % (
                part["name"],
                part["className"],
                part["shape"],
                lua_vec(part["size"]),
                lua_vec(part["position"]),
                lua_vec(part["rotation"]),
                look,
                part["color"][0],
                part["color"][1],
                part["color"][2],
                part["material"],
                lua_num(part["transparency"]),
                "true" if part["canCollide"] else "false",
                "true" if part["canQuery"] else "false",
                "true" if part["canTouch"] else "false",
                "true" if part["castShadow"] else "false",
                part["folder"],
                part["model"],
                "true" if part["primary"] else "false",
                tags,
                lua_attrs(part["attributes"]),
            )
        )
    lines.append("}")
    lines.append("")
    lines.append("return Layout")
    lines.append("-- stylua: ignore end")
    lines.append("")
    return "\n".join(lines)


def write_doc(metrics: dict):
    eggs = {egg["tier"]: [] for egg in metrics["eggs"]}
    for egg in metrics["eggs"]:
        eggs[egg["tier"]].append(egg)
    egg_lines = []
    for tier in ("Common", "Uncommon", "Rare", "Epic"):
        for egg in eggs[tier]:
            egg_lines.append(f"| {egg['name']} | {tier} | {egg['length']:.1f} | {egg['target']:.0f} |")
    wp_lines = []
    loop_bits = []
    for order, (x, z) in enumerate(WAYPOINTS, start=1):
        nxt = WAYPOINTS[order % 6]
        leg = dist((x, z), nxt)
        loop_bits.append(leg)
        wp_lines.append(f"| {order} | {x:.1f} | {z:.1f} | {leg:.1f} |")
    text = f"""# Moor Nest

First playable map for Dragon Egg Heist. A kitten pen on a foggy moor, a walk north through heather and dead trees, then a rocky dragon lair where a giant dog patrols a nest.

The server builds this every time it starts (`MapService` → `Map/Builder`). `Workspace.Map` is destroyed and rebuilt, so Studio edits inside `Map` do not survive a play test. Change `tools/moor_nest_layout.py` and rerun it. Gameplay finds every interactive piece by CollectionService tag, never by path. See `docs/MAP_CONTRACT.md`. If `docs/CONTRACTS.md` disagrees with this file, `CONTRACTS.md` wins.

Coordinates: **X is east, Y is up, Z is north.** The ground surface is Y = 0. Distances below are horizontal studs. Seed `{SEED}`.

## Zones

| Zone | Where | Size |
| --- | --- | --- |
| Pen | south, outside the leash | X −40 to 40, Z −236 to −168 (80 × 68) |
| Home Gate | middle of the north fence | clear opening 4 wide × 6 tall |
| Moor path | gate to nest entrance | about {dist(GATE_XZ, ENTRANCE_XZ):.0f} studs, dirt ribbon 9.5 wide |
| Nest entrance | catch-toss pad | ({ENTRANCE_XZ[0]:.0f}, {ENTRANCE_XZ[1]:.0f}), 12-stud stone disc |
| Patrol loop | inside the lair | 6 waypoints, {metrics['patrolLength']:.1f} studs around |
| Den / nest bowl | inside the loop | center ({DEN_XZ[0]:.0f}, {DEN_XZ[1]:.0f}), straw bowl radius ~10 |
| Leash | circle around DogDen | radius 110. Patrol stays within {metrics['leashMax']:.1f}. Pen's north fence is {metrics['penClearance']:.0f} away |

The kitten is about 5 studs tall and jumps 5 (3 while carrying). Fence posts are 11 tall, so the pen is a real wall for the kitten. The gate hole is too small for the ~30-stud dog. The dog never reaches the pen anyway: the closest fence is {metrics['penClearance']:.0f} studs from the den, and the leash is 110.

## Top-down

```
        Z+  rocky rise / cliff
              sight rocks
         W2 (24, 12) ---- W3 (-24, 12)
            \\                 /
        W1 (44, -24)     W4 (-44, -24)
              \\    DEN     /
               \\  bowl   /     epic egg in the bowl
                \\ rare  /
         W6 (24, -60) -- W5 (-24, -60)
              uncommon eggs just inside this leg
              common eggs on the outer arc
              NEST ENTRANCE (0, -102)
              moor path, bushes, dead trees
              HOME GATE (0, -168)  4×6 hole
         +----------------------------------+
         |  hoard     cradles 1-12   post   |  pen
         |            spawn                 |
         +----------------------------------+
        Z-   X- left, X+ right
```

DogDen is the invisible volume centered on the bowl, which is where the dog pauses. The south side of the straw ring is open so the kitten can walk in.

## Egg paths

Walking length is the designed route from NestEntrance, not a straight line through walls. Targets are ±20%.

| Egg | Tier | Path | Target |
| --- | --- | --- | --- |
{chr(10).join(egg_lines)}

- **Common** sits on the outer arc, south of the patrol. While the dog walks the south leg it faces along the leg, so those eggs sit outside its 80° cone for most of the loop. Each one has a HideSpot within 15 studs, on the side away from the dog.
- **Uncommon** is just inside the south leg. The straight walk from the entrance crosses that one leg and no other. HideSpots along the return are at most 25 studs apart.
- **Rare** is inside the loop, off the bowl. Return hides are at most 20 studs apart.
- **Epic** is in the den, in the straw bowl. The route bends through the lair so the walk is about 120 studs. Return hides are at most 18 studs apart.

HideSpots are never within 6 studs of the patrol (closest is {metrics['minHidePatrol']:.1f}). Pairs sit at least {metrics['minHidePair']:.1f} studs apart, so a player can leave one bush and reset at another. Count: {metrics['hideCount']}.

## Patrol

| Order | X | Z | Leg to next |
| --- | --- | --- | --- |
{chr(10).join(wp_lines)}

Loop length **{metrics['patrolLength']:.1f}** studs. Farthest point from DogDen center **{metrics['leashMax']:.1f}** (limit 110). NestEntrance is **{metrics['entrancePatrolClearance']:.1f}** studs from the nearest point on the loop (limit 40).

The corridor the dog walks is flat ground (terrain plus the nest slab) with no collidable prop within 12 studs of the polyline and no overhang below 34 studs. Legs are long and straight so pathfinding can take them directly.

Waypoint parts, DogDen, and DogSpawn are invisible non-colliding markers. The den pause (5 seconds) is gameplay's job; the map only places the volume.

## Sightlines

Dog vision in the design is 40 studs and an 80° cone, facing along the current leg. Common eggs sit broadside of the south leg (about 90° off the facing), so the dog is looking away from them on that whole leg and on the far side of the loop. Uncommon eggs are just inside the south leg, still broadside rather than in front of the dog. Rare and epic are deeper: the dog looks across them from the north and east legs, which is why those return routes have tighter hide spacing and the lair rocks are tagged `DogSightBlocker`.

## Part count

**{metrics['partCount']}** parts. Budget 2,500. Everything is anchored. Small flora has `CastShadow` off. No unions, no per-frame scripts, no asset ids.

## What Michael can tweak in Studio

Play mode rebuilds `Map` from this layout, so treat Studio as a preview.

1. **Move a bush** for a screenshot: select it under `Workspace.Map.Moor.Hides` while editing, not during play. To keep it, change the hide list in `tools/moor_nest_layout.py` and rerun. Stay 6+ studs off the orange patrol line.
2. **Lantern warmth:** `MapService` lighting and the lantern `PointLight` brightness in the layout tool. Four lanterns flank the pen; don't add many more if you care about phones.
3. **Fog:** `Atmosphere.Density` and `Lighting.ClockTime` in `src/server/Services/MapService.luau`. Clock is late afternoon so the dog stays readable. Pushing it to full night will hide the patrol on a phone.
4. **Streaming:** `Workspace.StreamingTargetRadius` in `default.project.json` (512). The pen-to-den walk is about 200 studs, so don't drop the radius under ~256 or the nest will pop in late.
5. **Fence gap:** the hole is 4 studs wide and 6 tall (`GateLintel` bottom at Y = 6). Wider than ~6 lets the giant dog's chest through; shorter than ~5 forces the kitten to jump while carrying.
6. **Egg glow:** rarer slots already have a neon ring and, for Rare and Epic, a light. If Epic reads too hot on mobile, lower that light's range in the layout tool.
7. **Don't rename tags or the `Map` folder, don't unanchor parts, and don't give decor `CanQuery`.** Gameplay raycasts use those flags. `DogWaypoint`, `DogDen`, `DogSpawn`, and `HomeGate` stay fully transparent and non-colliding.
"""
    DOC_PATH.write_text(text)


def _preview_box(inst: dict) -> tuple[float, float, float]:
    """World X size, height, world Z size. Upright cylinders are un-rolled."""
    sx, sy, sz = inst["sx"], inst["sy"], inst["sz"]
    shape = inst.get("shape") or "Block"
    rz = abs(inst.get("rz", 0.0))
    if shape == "Cylinder" and abs(rz - 90.0) < 1.5:
        return sy, sx, sz
    return sx, sy, sz


def render(data: dict, metrics: dict):
    PNG_PATH.parent.mkdir(parents=True, exist_ok=True)
    fig, ax = plt.subplots(figsize=(12.5, 15.5), dpi=140)
    fig.patch.set_facecolor("#1c2620")
    ax.set_facecolor("#24342b")

    pen = data["pen"]
    ax.add_patch(
        FancyBboxPatch(
            (pen["xmin"], pen["zmin"]),
            pen["xmax"] - pen["xmin"],
            pen["zmax"] - pen["zmin"],
            boxstyle="round,pad=0.4,rounding_size=2",
            facecolor="#6d5336",
            edgecolor="#e6c48a",
            linewidth=1.6,
            alpha=0.95,
            zorder=2,
        )
    )
    patrol = [(wp["x"], wp["z"]) for wp in sorted(data["waypoints"], key=lambda w: w["order"])]
    ax.add_patch(Polygon(patrol, closed=True, facecolor="#5c4038", edgecolor="none", alpha=0.55, zorder=1))
    # Nest floor disc.
    ax.add_patch(Circle((0, -24), 54, facecolor="#3e424c", edgecolor="none", alpha=0.85, zorder=1))
    den = data["den"]
    ax.add_patch(Circle((den["x"], den["z"]), 110, fill=False, linestyle=(0, (4, 3)), edgecolor="#e3c56a", linewidth=1.3, zorder=3))
    entrance = data["entrance"]
    ax.add_patch(
        Circle(
            (entrance["x"], entrance["z"]),
            40,
            fill=False,
            linestyle=(0, (1, 2)),
            edgecolor="#8fd0ff",
            linewidth=1.3,
            zorder=4,
        )
    )
    # Moor path.
    moor = MOOR_PATH
    ax.plot([p[0] for p in moor], [p[1] for p in moor], color="#c4a06a", linewidth=6, alpha=0.45, solid_capstyle="round", zorder=2)

    px = [p[0] for p in patrol] + [patrol[0][0]]
    pz = [p[1] for p in patrol] + [patrol[0][1]]
    ax.plot(px, pz, color="#ff8a3d", linewidth=2.2, zorder=5)
    for wp in data["waypoints"]:
        ax.scatter([wp["x"]], [wp["z"]], s=46, color="#ff8a3d", zorder=6, edgecolors="white", linewidths=0.6)
        ax.text(wp["x"] + 2.2, wp["z"] + 2.2, str(wp["order"]), color="#ffd7b0", fontsize=8, zorder=7)

    tier_color = {"Common": "#d9d9d4", "Uncommon": "#5de08a", "Rare": "#5aa2ff", "Epic": "#ffc14d"}
    for egg in data["eggs"]:
        route = egg["route"]
        ax.plot([p[0] for p in route], [p[1] for p in route], color=tier_color[egg["tier"]], linewidth=0.7, alpha=0.75, zorder=4)
        ax.scatter([egg["x"]], [egg["z"]], s=70 if egg["tier"] != "Epic" else 110, color=tier_color[egg["tier"]], zorder=6, edgecolors="#1c2620", linewidths=0.5)
        ax.text(egg["x"] + 1.6, egg["z"] + 1.6, egg["tier"][0], color="white", fontsize=7, zorder=7)

    hx = [h["x"] for h in data["hides"]]
    hz = [h["z"] for h in data["hides"]]
    ax.scatter(hx, hz, s=28, marker="^", color="#9be07a", zorder=5, linewidths=0)

    for cradle in data["cradles"]:
        ax.add_patch(Rectangle((cradle["x"] - 1.3, cradle["z"] - 1.3), 2.6, 2.6, facecolor="#f0d2c4", edgecolor="#6b4228", linewidth=0.4, zorder=5))

    gate = data["gate"]
    ax.scatter([gate["x"]], [gate["z"]], marker="s", s=40, color="#fff2cc", zorder=6, edgecolors="#6b4228")
    ax.scatter([entrance["x"]], [entrance["z"]], marker="o", s=80, facecolors="none", edgecolors="#fff4d2", linewidths=1.6, zorder=6)
    ax.scatter([den["x"]], [den["z"]], marker="*", s=160, color="#ffd15c", zorder=7)
    spawn = data["spawn"]
    ax.scatter([spawn["x"]], [spawn["z"]], marker="P", s=50, color="#ffe1a8", zorder=6)

    ax.text(0, -202, "PEN", color="#f6e6cf", ha="center", va="center", fontsize=9, zorder=4)
    ax.text(0, -24, "LAIR", color="#d5d8e0", ha="center", va="center", fontsize=9, alpha=0.8, zorder=2)
    ax.annotate("Home Gate", xy=(gate["x"], gate["z"]), xytext=(-28, -158), color="#fff2cc", fontsize=8, arrowprops=dict(arrowstyle="-", color="#fff2cc", lw=0.6))
    ax.annotate("Nest entrance", xy=(entrance["x"], entrance["z"]), xytext=(18, -112), color="#fff4d2", fontsize=8, arrowprops=dict(arrowstyle="-", color="#fff4d2", lw=0.6))
    ax.annotate("Den", xy=(den["x"], den["z"]), xytext=(-22, -8), color="#ffd15c", fontsize=8, arrowprops=dict(arrowstyle="-", color="#ffd15c", lw=0.6))

    handles = [
        Line2D([0], [0], color="#ff8a3d", lw=2, label=f"Patrol ({metrics['patrolLength']:.0f} studs)"),
        Line2D([0], [0], color="#e3c56a", lw=1.3, linestyle=(0, (4, 3)), label="110-stud leash"),
        Line2D([0], [0], color="#8fd0ff", lw=1.3, linestyle=(0, (1, 2)), label="40-stud check"),
        Line2D([0], [0], marker="o", color="none", markerfacecolor="#d9d9d4", markeredgecolor="none", label="Common"),
        Line2D([0], [0], marker="o", color="none", markerfacecolor="#5de08a", markeredgecolor="none", label="Uncommon"),
        Line2D([0], [0], marker="o", color="none", markerfacecolor="#5aa2ff", markeredgecolor="none", label="Rare"),
        Line2D([0], [0], marker="o", color="none", markerfacecolor="#ffc14d", markeredgecolor="none", label="Epic"),
        Line2D([0], [0], marker="^", color="none", markerfacecolor="#9be07a", markeredgecolor="none", label="HideSpot"),
        Line2D([0], [0], marker="s", color="none", markerfacecolor="#f0d2c4", markeredgecolor="#6b4228", label="Cradle"),
    ]
    legend = ax.legend(handles=handles, loc="upper left", fontsize=8, framealpha=0.92, facecolor="#1c2620", edgecolor="#44564c", labelcolor="#e7f0e4")
    ax.set_aspect("equal")
    ax.set_xlim(-185, 185)
    ax.set_ylim(-270, 120)
    ax.set_xlabel("X  (studs, east)", color="#d5e0d6")
    ax.set_ylabel("Z  (studs, north)", color="#d5e0d6")
    ax.set_title(
        f"Dragon Egg Heist  ·  Moor Nest\n{metrics['partCount']} parts   ·   patrol within {metrics['leashMax']:.0f} of den   ·   entrance {metrics['entrancePatrolClearance']:.0f} from patrol",
        color="#f3f7f2",
        fontsize=13,
        pad=12,
    )
    ax.tick_params(colors="#b7c4b8")
    for spine in ax.spines.values():
        spine.set_color("#44564c")
    fig.tight_layout()
    fig.savefig(PNG_PATH, dpi=140)
    plt.close(fig)

    # 3D preview from the same part centers the builder instantiates.
    # Boxes are axis-aligned stand-ins (cylinders that stand up are un-rolled).
    fig = plt.figure(figsize=(12, 8.5), dpi=120)
    fig.patch.set_facecolor("#1c2620")
    ax3 = fig.add_subplot(111, projection="3d")
    ax3.set_facecolor("#24342b")
    for inst in data["instances"]:
        if inst.get("kind") != "part" or inst.get("transparency", 0) > 0.9:
            continue
        dx, height, dz = _preview_box(inst)
        if max(dx, height, dz) < 2.4 or max(dx, dz) > 40:
            continue
        name = inst["name"]
        if name.startswith("Fence") or name.startswith("Gate") or name.startswith("Cradle") or name.startswith("Expansion"):
            color = "#b5814e"
        elif name.startswith("Tree"):
            color = "#6a4a34"
        elif name.startswith("Bowl") or name.startswith("Twig") or name.startswith("Bone"):
            color = "#e0c07a"
        elif name.startswith("Sight") or "Rock" in name:
            color = "#8d9394"
        elif "Mushroom" in name:
            color = "#7ddec4"
        elif name.startswith("Hide"):
            color = "#6eae68"
        elif name.startswith("Path") or name.startswith("PenFloor") or name.startswith("NestFloor"):
            color = "#8a734c"
        else:
            continue
        ax3.bar3d(
            inst["x"] - dx / 2,
            inst["z"] - dz / 2,
            inst["y"] - height / 2,
            dx,
            dz,
            height,
            color=color,
            shade=True,
            alpha=0.92,
            linewidth=0,
        )
    ax3.plot(px, pz, [1.2] * len(px), color="#ff8a3d", lw=2.4)
    for egg in data["eggs"]:
        ax3.scatter([egg["x"]], [egg["z"]], [3.5], color=tier_color[egg["tier"]], s=36, depthshade=False)
    ax3.set_xlim(-80, 80)
    ax3.set_ylim(-250, 50)
    ax3.set_zlim(0, 40)
    ax3.set_xlabel("X", color="#d5e0d6")
    ax3.set_ylabel("Z", color="#d5e0d6")
    ax3.set_zlabel("Y", color="#d5e0d6")
    ax3.set_title("Moor Nest  ·  3D preview of builder parts", color="#f3f7f2")
    ax3.view_init(elev=32, azim=-62)
    fig.tight_layout()
    fig.savefig(PNG_3D_PATH, dpi=120)
    plt.close(fig)


def main() -> int:
    world = World()
    build_terrain(world)
    build_pen(world)
    build_nest_gameplay(world)
    build_hides(world)
    build_sight_blockers(world)
    build_dressing(world)
    payload = build_payload(world)
    errors, metrics = validate(payload)
    JSON_PATH.parent.mkdir(parents=True, exist_ok=True)
    JSON_PATH.write_text(json.dumps(payload, indent=2) + "\n")
    render(payload, metrics if not errors else {**metrics, "partCount": payload["partCount"]})
    if errors:
        print(f"FAIL ({len(errors)}) — JSON written, Luau not updated")
        for error in errors:
            print(f"  - {error}")
        return 1
    LUAU_PATH.write_text(emit_luau(world))
    write_doc(metrics)
    print(f"PASS  parts={metrics['partCount']}  loop={metrics['patrolLength']:.1f}  hides={metrics['hideCount']}")
    print(f"wrote {LUAU_PATH.relative_to(ROOT)}")
    print(f"wrote {JSON_PATH.relative_to(ROOT)}")
    print(f"wrote {PNG_PATH}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
