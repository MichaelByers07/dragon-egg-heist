# Moor Nest

First playable map for Dragon Egg Heist. A kitten pen on a foggy moor, a walk north through heather and dead trees, then a rocky dragon lair where a giant dog patrols a nest.

The server builds this every time it starts (`MapService` → `Map/Builder`). `Workspace.Map` is destroyed and rebuilt, so Studio edits inside `Map` do not survive a play test. Change `tools/moor_nest_layout.py` and rerun it. Gameplay finds every interactive piece by CollectionService tag, never by path. See `docs/MAP_CONTRACT.md`. If `docs/CONTRACTS.md` disagrees with this file, `CONTRACTS.md` wins.

Coordinates: **X is east, Y is up, Z is north.** The ground surface is Y = 0. Distances below are horizontal studs. Seed `20261206`.

## Zones

| Zone | Where | Size |
| --- | --- | --- |
| Pen | south, outside the leash | X −40 to 40, Z −236 to −168 (80 × 68) |
| Home Gate | middle of the north fence | clear opening 4 wide × 6 tall |
| Moor path | gate to nest entrance | about 68 studs, dirt ribbon 9.5 wide |
| Nest entrance | catch-toss pad | (0, -100), 12-stud stone disc |
| Patrol loop | inside the lair | 6 waypoints, 260.7 studs around |
| Den / nest bowl | inside the loop | center (0, -20), straw bowl radius ~10 |
| Leash | circle around DogDen | radius 110. Patrol stays within 46.6. Pen's north fence is 148 away |

The kitten is about 5 studs tall and jumps 5 (3 while carrying). Fence posts are 11 tall, so the pen is a real wall for the kitten. The gate hole is too small for the ~30-stud dog. The dog never reaches the pen anyway: the closest fence is 148 studs from the den, and the leash is 110.

## Top-down

```
        Z+  rocky rise / cliff
              sight rocks
         W2 (24, 12) ---- W3 (-24, 12)
            \                 /
        W1 (44, -24)     W4 (-44, -24)
              \    DEN     /
               \  bowl   /     epic egg in the bowl
                \ rare  /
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

DogDen is a small invisible marker centered on the bowl, which is where the dog pauses. The south side of the straw ring is open so the kitten can walk in.

## Egg paths

Walking length is the designed route from NestEntrance, not a straight line through walls. Targets are ±20%.

| Egg | Tier | Path | Target |
| --- | --- | --- | --- |
| Egg_Common_1 | Common | 28.8 | 30 |
| Egg_Common_2 | Common | 25.1 | 30 |
| Egg_Common_3 | Common | 26.0 | 30 |
| Egg_Common_4 | Common | 25.2 | 30 |
| Egg_Common_5 | Common | 29.5 | 30 |
| Egg_Uncommon_1 | Uncommon | 50.8 | 50 |
| Egg_Uncommon_2 | Uncommon | 50.0 | 50 |
| Egg_Uncommon_3 | Uncommon | 50.8 | 50 |
| Egg_Rare | Rare | 77.2 | 80 |
| Egg_Epic | Epic | 118.8 | 120 |

- **Common** sits on the outer arc, south of the patrol. While the dog walks the south leg it faces along the leg, so those eggs sit outside its 80° cone for most of the loop. Each one has a HideSpot within 15 studs, on the side away from the dog.
- **Uncommon** is just inside the south leg. The straight walk from the entrance crosses that one leg and no other. HideSpots along the return are at most 25 studs apart.
- **Rare** is inside the loop, off the bowl. Return hides are at most 20 studs apart.
- **Epic** is in the den, in the straw bowl. The route bends through the lair so the walk is about 120 studs. Return hides are at most 18 studs apart.

HideSpots are never within 6 studs of the patrol (closest is 6.5). Pairs sit at least 8.0 studs apart, so a player can leave one bush and reset at another. Count: 30.

## Patrol

| Order | X | Z | Leg to next |
| --- | --- | --- | --- |
| 1 | 44.0 | -24.0 | 41.2 |
| 2 | 24.0 | 12.0 | 48.0 |
| 3 | -24.0 | 12.0 | 41.2 |
| 4 | -44.0 | -24.0 | 41.2 |
| 5 | -24.0 | -60.0 | 48.0 |
| 6 | 24.0 | -60.0 | 41.2 |

Loop length **260.7** studs. Farthest point from DogDen center **46.6** (limit 110). NestEntrance is **40.0** studs from the nearest point on the loop (limit 40).

The corridor the dog walks is flat ground (terrain plus the nest slab). Large props stay 12 studs off the polyline; egg pads (radius under 2.5) stay 8 studs off it. Nothing overhangs below 34 studs. Legs are long and straight so pathfinding can take them directly.

Waypoint parts, DogDen, and DogSpawn are invisible non-colliding markers. The den pause (5 seconds) is gameplay's job; the map only places the marker.

## Sightlines

Dog vision in the design is 40 studs and an 80° cone, facing along the current leg. Common eggs sit broadside of the south leg (about 90° off the facing), so the dog is looking away from them on that whole leg and on the far side of the loop. Uncommon eggs are just inside the south leg, still broadside rather than in front of the dog. Rare and epic are deeper: the dog looks across them from the north and east legs, which is why those return routes have tighter hide spacing and the lair rocks are tagged `DogSightBlocker`.

## Part count

**1066** parts. Budget 2,500. Everything is anchored. Small flora has `CastShadow` off. No unions, no per-frame scripts, no asset ids.

## What Michael can tweak in Studio

Play mode rebuilds `Map` from this layout, so treat Studio as a preview.

1. **Move a bush** for a screenshot: select it under `Workspace.Map.Moor.Hides` while editing, not during play. To keep it, change the hide list in `tools/moor_nest_layout.py` and rerun. Stay 6+ studs off the orange patrol line.
2. **Lantern warmth:** `MapService` lighting and the lantern `PointLight` brightness in the layout tool. Four lanterns flank the pen; don't add many more if you care about phones.
3. **Fog:** `Atmosphere.Density` and `Lighting.ClockTime` in `src/server/Services/MapService.luau`. Clock is late afternoon so the dog stays readable. Pushing it to full night will hide the patrol on a phone.
4. **Streaming:** `Workspace.StreamingTargetRadius` in `default.project.json` (512). The pen-to-den walk is about 200 studs, so don't drop the radius under ~256 or the nest will pop in late.
5. **Fence gap:** the hole is 4 studs wide and 6 tall (`GateLintel` bottom at Y = 6). Wider than ~6 lets the giant dog's chest through; shorter than ~5 forces the kitten to jump while carrying.
6. **Egg glow:** rarer slots already have a neon ring and, for Rare and Epic, a light. If Epic reads too hot on mobile, lower that light's range in the layout tool.
7. **Don't rename tags or the `Map` folder, don't unanchor parts, and don't give decor `CanQuery`.** Gameplay raycasts use those flags. `DogWaypoint`, `DogDen`, `DogSpawn`, and `HomeGate` stay fully transparent and non-colliding.
