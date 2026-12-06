#!/usr/bin/env python3
"""Validate the exported moor-nest layout JSON.

Recomputes leash distance, NestEntrance clearance, egg-tier walking distances,
hide-spot spacing, tag counts, and part properties from the layout table.
Exits 0 on success and 1 on failure.

    python3 tools/validate_layout.py [path/to/moor-nest-layout.json]
"""

from __future__ import annotations

import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_JSON = ROOT / "docs" / "maps" / "moor-nest-layout.json"

INVISIBLE_TAGS = {"DogWaypoint", "DogDen", "DogSpawn", "HomeGate"}
GAMEPLAY_TAGS = {
    "PlayerSpawn",
    "NestEntrance",
    "HomeGate",
    "PenCradle",
    "HoardPad",
    "ExpansionPost",
    "EggSlot",
    "DogWaypoint",
    "DogDen",
    "DogSpawn",
    "HideSpot",
    "DogSightBlocker",
}
TIER_COUNTS = {"Common": 5, "Uncommon": 3, "Rare": 1, "Epic": 1}
TIER_TARGETS = {"Common": 30.0, "Uncommon": 50.0, "Rare": 80.0, "Epic": 120.0}
TIER_TOLERANCE = 0.20
ROUTE_HIDE_GAP = {"Uncommon": 25.0, "Rare": 20.0, "Epic": 18.0}
COMMON_HIDE_RADIUS = 15.0
HIDE_PATROL_CLEARANCE = 6.0
HIDE_PAIR_SEPARATION = 8.0
LEASH = 110.0
ENTRANCE_PATROL_CLEARANCE = 40.0
PATROL_TARGET = 260.0
PART_BUDGET = 2500
# Dog body corridor: collidable props stay outside this radius of the patrol polyline.
DOG_CORRIDOR = 12.0
SNAP_TO_ROUTE = 8.0


def dist(a, b) -> float:
    return math.hypot(a[0] - b[0], a[1] - b[1])


def polyline_length(points, closed: bool = False) -> float:
    if len(points) < 2:
        return 0.0
    total = sum(dist(points[i], points[i + 1]) for i in range(len(points) - 1))
    if closed:
        total += dist(points[-1], points[0])
    return total


def segments(points, closed: bool = False):
    segs = [(points[i], points[i + 1]) for i in range(len(points) - 1)]
    if closed and points:
        segs.append((points[-1], points[0]))
    return segs


def dist_to_seg(p, a, b) -> float:
    ax, az = a
    bx, bz = b
    px, pz = p
    dx, dz = bx - ax, bz - az
    length_sq = dx * dx + dz * dz
    if length_sq <= 1e-9:
        return math.hypot(px - ax, pz - az)
    t = max(0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / length_sq))
    return math.hypot(px - (ax + t * dx), pz - (az + t * dz))


def dist_to_polyline(p, points, closed: bool = False) -> float:
    segs = segments(points, closed)
    if not segs:
        return math.inf
    return min(dist_to_seg(p, a, b) for a, b in segs)


def point_at(points, arc: float):
    remaining = arc
    for a, b in segments(points, closed=False):
        length = dist(a, b)
        if remaining <= length or length < 1e-9:
            t = 0.0 if length < 1e-9 else remaining / length
            return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        remaining -= length
    return tuple(points[-1])


def project_arc(points, p) -> tuple[float, float]:
    """Return (arc length of closest point, distance) for an open polyline."""
    best_d = math.inf
    best_arc = 0.0
    walked = 0.0
    for a, b in segments(points, closed=False):
        ax, az = a
        bx, bz = b
        dx, dz = bx - ax, bz - az
        length_sq = dx * dx + dz * dz
        length = math.sqrt(length_sq) if length_sq > 0 else 0.0
        t = 0.0
        if length_sq > 1e-9:
            t = max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - az) * dz) / length_sq))
        closest = (ax + t * dx, az + t * dz)
        d = dist(p, closest)
        if d < best_d:
            best_d = d
            best_arc = walked + t * length
        walked += length
    return best_arc, best_d


def point_in_polygon(p, polygon) -> bool:
    x, z = p
    inside = False
    n = len(polygon)
    for i in range(n):
        x1, z1 = polygon[i]
        x2, z2 = polygon[(i + 1) % n]
        if ((z1 > z) != (z2 > z)) and (x < (x2 - x1) * (z - z1) / (z2 - z1 + 1e-12) + x1):
            inside = not inside
    return inside


def segment_intersection(a, b, c, d) -> bool:
    """Proper or touching intersection between segment AB and CD."""

    def cross(u, v, w):
        return (v[0] - u[0]) * (w[1] - u[1]) - (v[1] - u[1]) * (w[0] - u[0])

    def on_seg(u, v, w):
        return (
            min(u[0], v[0]) - 1e-6 <= w[0] <= max(u[0], v[0]) + 1e-6
            and min(u[1], v[1]) - 1e-6 <= w[1] <= max(u[1], v[1]) + 1e-6
        )

    c1, c2 = cross(a, b, c), cross(a, b, d)
    c3, c4 = cross(c, d, a), cross(c, d, b)
    if c1 * c2 < 0 and c3 * c4 < 0:
        return True
    if abs(c1) <= 1e-8 and on_seg(a, b, c):
        return True
    if abs(c2) <= 1e-8 and on_seg(a, b, d):
        return True
    if abs(c3) <= 1e-8 and on_seg(c, d, a):
        return True
    if abs(c4) <= 1e-8 and on_seg(c, d, b):
        return True
    return False


def crossings(route, patrol) -> int:
    """How many patrol legs a route geometrically crosses."""
    count = 0
    psegs = segments(patrol, closed=True)
    for a, b in segments(route, closed=False):
        hits = set()
        for index, (c, d) in enumerate(psegs):
            if segment_intersection(a, b, c, d):
                hits.add(index)
        count += len(hits)
    return count


def part_extents(inst: dict) -> tuple[float, float]:
    """Vertical half-height and horizontal radius after the usual rotations.

    Cylinders are authored with their length on local X and rolled 90° about Z
    to stand up. Balls use Size as the ellipsoid box. Yaw-only blocks use the
    XZ diagonal, which is conservative but fine for a corridor check.
    """
    sx, sy, sz = inst["sx"], inst["sy"], inst["sz"]
    shape = inst.get("shape") or "Block"
    rx = abs(inst.get("rx", 0.0))
    rz = abs(inst.get("rz", 0.0))
    if shape == "Cylinder" and abs(rz - 90.0) < 1.5 and rx < 1.5:
        return sx / 2.0, max(sy, sz) / 2.0
    if shape == "Ball" and rx < 1.5 and rz < 1.5:
        return sy / 2.0, max(sx, sz) / 2.0
    if rx < 1.5 and rz < 1.5:
        return sy / 2.0, 0.5 * math.hypot(sx, sz)
    return 0.5 * math.sqrt(sx * sx + sy * sy + sz * sz), 0.5 * math.sqrt(sx * sx + sy * sy + sz * sz)


def load(path: Path) -> dict:
    with path.open() as handle:
        return json.load(handle)


def validate(data: dict) -> tuple[list[str], dict]:
    errors: list[str] = []
    metrics: dict = {}

    instances = data["instances"]
    part_count = sum(1 for inst in instances if inst["kind"] == "part")
    metrics["partCount"] = part_count
    if part_count != data.get("partCount"):
        errors.append(f"partCount field {data.get('partCount')} != counted parts {part_count}")
    if part_count > PART_BUDGET:
        errors.append(f"part count {part_count} exceeds budget {PART_BUDGET}")
    if part_count <= 0:
        errors.append("no parts")

    for inst in instances:
        if not inst.get("anchored", False):
            errors.append(f"{inst['name']} is not anchored")

    by_tag: dict[str, list] = {tag: [] for tag in GAMEPLAY_TAGS}
    for inst in instances:
        for tag in inst.get("tags") or []:
            if tag not in GAMEPLAY_TAGS:
                errors.append(f"{inst['name']} has unknown tag {tag}")
            else:
                by_tag[tag].append(inst)

    expected_counts = {
        "PlayerSpawn": 1,
        "NestEntrance": 1,
        "HomeGate": 1,
        "PenCradle": 12,
        "HoardPad": 1,
        "ExpansionPost": 1,
        "EggSlot": 10,
        "DogWaypoint": 6,
        "DogDen": 1,
        "DogSpawn": 1,
    }
    for tag, count in expected_counts.items():
        got = len(by_tag[tag])
        if got != count:
            errors.append(f"{tag} count {got} != {count}")
    if len(by_tag["HideSpot"]) < 8:
        errors.append(f"HideSpot count {len(by_tag['HideSpot'])} is too small")
    if len(by_tag["DogSightBlocker"]) < 4:
        errors.append(f"DogSightBlocker count {len(by_tag['DogSightBlocker'])} is too small")

    # Tagged gameplay pieces (and every part of a tagged model) can be queried.
    model_tags = {}
    for inst in instances:
        if inst["kind"] == "model" and inst.get("tags"):
            model_tags[inst["name"]] = set(inst["tags"])
    for inst in instances:
        tags = set(inst.get("tags") or [])
        if inst["kind"] == "part" and inst.get("model"):
            tags |= model_tags.get(inst["model"], set())
        gameplay = tags & GAMEPLAY_TAGS
        if gameplay and not inst.get("canQuery", False):
            errors.append(f"{inst['name']} tagged {sorted(gameplay)} but CanQuery is false")
        if not gameplay and inst["kind"] == "part" and inst.get("canQuery", False):
            errors.append(f"decor part {inst['name']} has CanQuery true")
        if tags & INVISIBLE_TAGS:
            if inst["kind"] != "part":
                errors.append(f"{inst['name']} invisible tag should be a Part")
            if inst.get("transparency", 0) < 0.99:
                errors.append(f"{inst['name']} should be Transparency 1")
            if inst.get("canCollide", True):
                errors.append(f"{inst['name']} should be CanCollide false")

    indexes = []
    for cradle in by_tag["PenCradle"]:
        index = (cradle.get("attributes") or {}).get("Index")
        if not isinstance(index, int):
            errors.append(f"cradle {cradle['name']} Index {index!r} is not an integer")
        else:
            indexes.append(index)
    if sorted(indexes) != list(range(1, 13)):
        errors.append(f"cradle Index set {sorted(indexes)} != 1..12")

    orders = []
    for wp in by_tag["DogWaypoint"]:
        order = (wp.get("attributes") or {}).get("Order")
        if not isinstance(order, int):
            errors.append(f"waypoint {wp['name']} Order {order!r} is not an integer")
        else:
            orders.append(order)
    if sorted(orders) != list(range(1, 7)):
        errors.append(f"waypoint Order set {sorted(orders)} != 1..6")

    tiers = []
    for egg in by_tag["EggSlot"]:
        tier = (egg.get("attributes") or {}).get("Tier")
        tiers.append(tier)
        if tier not in TIER_COUNTS:
            errors.append(f"egg {egg['name']} has bad Tier {tier!r}")
    for tier, count in TIER_COUNTS.items():
        got = sum(1 for t in tiers if t == tier)
        if got != count:
            errors.append(f"EggSlot tier {tier} count {got} != {count}")

    den = (data["den"]["x"], data["den"]["z"])
    patrol = [(wp["x"], wp["z"]) for wp in sorted(data["waypoints"], key=lambda w: w["order"])]
    loop = polyline_length(patrol, closed=True)
    metrics["patrolLength"] = loop
    if abs(loop - PATROL_TARGET) / PATROL_TARGET > 0.08:
        errors.append(f"patrol loop {loop:.1f} is not about {PATROL_TARGET:.0f} studs")

    leash_max = 0.0
    for a, b in segments(patrol, closed=True):
        leash_max = max(leash_max, dist(a, den), dist(b, den))
        # Sample in case a segment bows away from the den. Distance is convex, so
        # the max is at an endpoint, but sample anyway.
        for step in range(1, 8):
            t = step / 8.0
            sample = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
            leash_max = max(leash_max, dist(sample, den))
    metrics["leashMax"] = leash_max
    if leash_max > LEASH + 1e-6:
        errors.append(f"patrol reaches {leash_max:.1f} studs from DogDen (max {LEASH:.0f})")

    entrance = (data["entrance"]["x"], data["entrance"]["z"])
    entrance_clear = dist_to_polyline(entrance, patrol, closed=True)
    metrics["entrancePatrolClearance"] = entrance_clear
    if entrance_clear < ENTRANCE_PATROL_CLEARANCE - 1e-6:
        errors.append(
            f"NestEntrance is {entrance_clear:.1f} studs from the patrol (need >= {ENTRANCE_PATROL_CLEARANCE:.0f})"
        )

    pen = data["pen"]
    closest_pen = math.inf
    corners = [
        (pen["xmin"], pen["zmin"]),
        (pen["xmin"], pen["zmax"]),
        (pen["xmax"], pen["zmin"]),
        (pen["xmax"], pen["zmax"]),
    ]
    # The north fence is the closest edge. Sample it.
    for i in range(21):
        t = i / 20.0
        x = pen["xmin"] + (pen["xmax"] - pen["xmin"]) * t
        closest_pen = min(closest_pen, dist((x, pen["zmax"]), den))
    metrics["penClearance"] = closest_pen
    if closest_pen <= LEASH + 30:
        errors.append(f"pen is only {closest_pen:.1f} studs from DogDen; base should sit clearly outside the leash")

    hides = [(h["x"], h["z"]) for h in data["hides"]]
    metrics["hideCount"] = len(hides)
    if len(hides) != len(by_tag["HideSpot"]):
        errors.append(f"hide list {len(hides)} != HideSpot tags {len(by_tag['HideSpot'])}")

    min_hide_patrol = math.inf
    for h in hides:
        min_hide_patrol = min(min_hide_patrol, dist_to_polyline(h, patrol, closed=True))
    metrics["minHidePatrol"] = min_hide_patrol
    if hides and min_hide_patrol < HIDE_PATROL_CLEARANCE - 1e-6:
        errors.append(f"a HideSpot is {min_hide_patrol:.2f} studs from the patrol (need >= {HIDE_PATROL_CLEARANCE:.0f})")

    far_pair = 0.0
    min_pair = math.inf
    for i in range(len(hides)):
        for j in range(i + 1, len(hides)):
            d = dist(hides[i], hides[j])
            far_pair = max(far_pair, d)
            min_pair = min(min_pair, d)
    metrics["maxHidePair"] = far_pair
    metrics["minHidePair"] = min_pair if hides else 0.0
    if far_pair < HIDE_PAIR_SEPARATION:
        errors.append(f"no HideSpot pair is {HIDE_PAIR_SEPARATION:.0f}+ studs apart (max pair {far_pair:.1f})")

    egg_metrics = []
    for egg in data["eggs"]:
        tier = egg["tier"]
        route = [tuple(p) for p in egg["route"]]
        length = polyline_length(route)
        target = TIER_TARGETS[tier]
        egg_metrics.append({"name": egg["name"], "tier": tier, "length": length, "target": target})
        if abs(length - target) / target > TIER_TOLERANCE + 1e-9:
            errors.append(f"{egg['name']} path {length:.1f} is outside {TIER_TOLERANCE:.0%} of {target:.0f}")
        end = route[-1]
        if dist(end, (egg["x"], egg["z"])) > 1.5:
            errors.append(f"{egg['name']} route does not end at the egg")
        start = route[0]
        if dist(start, entrance) > 1.5:
            errors.append(f"{egg['name']} route does not start at NestEntrance")
        if tier == "Uncommon":
            ncross = crossings(route, patrol)
            if ncross != 1:
                errors.append(f"{egg['name']} crosses {ncross} patrol legs (want 1)")
        if tier == "Rare" and not point_in_polygon((egg["x"], egg["z"]), patrol):
            errors.append(f"{egg['name']} is not inside the patrol loop")
        if tier == "Epic" and dist((egg["x"], egg["z"]), den) > 8.0:
            errors.append(f"{egg['name']} is {dist((egg['x'], egg['z']), den):.1f} studs from the den center")
        if tier == "Common":
            nearest = min(dist((egg["x"], egg["z"]), h) for h in hides)
            if nearest > COMMON_HIDE_RADIUS:
                errors.append(f"{egg['name']} nearest HideSpot is {nearest:.1f} (need <= {COMMON_HIDE_RADIUS:.0f})")
        if tier in ROUTE_HIDE_GAP:
            gap = max_route_gap(route, hides, SNAP_TO_ROUTE)
            limit = ROUTE_HIDE_GAP[tier]
            if gap > limit + 0.05:
                errors.append(f"{egg['name']} hide gap {gap:.1f} exceeds {limit:.0f}")
    metrics["eggs"] = egg_metrics

    # Collidable corridor, ignoring floors (top at or below 1 stud).
    conflicts = []
    for inst in instances:
        if inst["kind"] != "part" or not inst.get("canCollide"):
            continue
        half_h, radius = part_extents(inst)
        top = inst["y"] + half_h
        bottom = inst["y"] - half_h
        if top <= 1.05:
            continue
        if bottom > 34.0:
            continue
        center = (inst["x"], inst["z"])
        clearance = dist_to_polyline(center, patrol, closed=True) - radius
        # Small pads (egg discs) may sit closer than a boulder. A 30-stud dog
        # still has a gap if the pad's edge is 8 studs off the polyline.
        limit = 8.0 if radius <= 2.5 else DOG_CORRIDOR
        if clearance < limit:
            conflicts.append(f"{inst['name']} clearance {clearance:.1f}")
    if conflicts:
        errors.append("dog corridor blocked: " + "; ".join(conflicts[:8]))
    metrics["corridorConflicts"] = len(conflicts)

    # Commons should sit outside the patrol polygon (outer ring).
    for egg in data["eggs"]:
        if egg["tier"] == "Common" and point_in_polygon((egg["x"], egg["z"]), patrol):
            errors.append(f"{egg['name']} should be on the outer ring, outside the patrol loop")

    return errors, metrics


def max_route_gap(route, hides, snap: float) -> float:
    length = polyline_length(route)
    arcs = [0.0, length]
    for hide in hides:
        arc, distance = project_arc(route, hide)
        if distance <= snap:
            arcs.append(arc)
    arcs = sorted(arcs)
    gap = 0.0
    for i in range(len(arcs) - 1):
        gap = max(gap, arcs[i + 1] - arcs[i])
    return gap


def main(argv: list[str]) -> int:
    path = Path(argv[1]) if len(argv) > 1 else DEFAULT_JSON
    data = load(path)
    errors, metrics = validate(data)
    print(f"layout: {path}")
    print(f"parts: {metrics['partCount']}")
    print(f"patrol loop: {metrics['patrolLength']:.2f} studs")
    print(f"leash max: {metrics['leashMax']:.2f} studs")
    print(f"entrance clearance: {metrics['entrancePatrolClearance']:.2f} studs")
    print(f"pen clearance: {metrics['penClearance']:.2f} studs")
    print(f"hides: {metrics['hideCount']} (min pair {metrics['minHidePair']:.1f}, min patrol {metrics['minHidePatrol']:.1f})")
    for egg in metrics["eggs"]:
        print(f"  {egg['tier']:9} {egg['name']:16} {egg['length']:6.1f}  target {egg['target']:.0f}")
    if errors:
        print(f"FAIL ({len(errors)})")
        for error in errors:
            print(f"  - {error}")
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
