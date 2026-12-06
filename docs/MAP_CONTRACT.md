# Map contract

Gameplay finds the map **only** through `CollectionService` tags. There is no fixed path. The parts live under `Workspace.Map` so a person can find them in Studio, but scripts must not depend on that folder layout.

Tag strings live in `src/shared/Tags.luau` (`ReplicatedStorage.Shared.Tags`). Attribute names live in `src/shared/Attributes.luau`. Those two files are the same modules as the gameplay branch. Do not add a second list.

**`docs/CONTRACTS.md` wins** if it disagrees with this file. If a merge with the gameplay branch conflicts on `Tags.luau` or `Attributes.luau`, keep the gameplay branch's copy.

## Where the map comes from

`MapService` runs once from the server bootstrap. It destroys `Workspace.DevGreybox` when that folder is present, destroys `Workspace.Map` if a previous run left one, and builds a new `Map`. The build is deterministic (seed `20261206`) and does no per-frame work. Terrain is cleared and refilled as part of the build. The default `Baseplate` and the default top-level `SpawnLocation` are removed so players spawn on the pen's `PlayerSpawn`.

## Tags

| Tag | Count | What it is | Attributes |
| --- | --- | --- | --- |
| `PlayerSpawn` | 1 | `SpawnLocation` on the welcome mat inside the pen, facing the gate | — |
| `NestEntrance` | 1 | Catch-toss pad outside the Home Gate, at the mouth of the lair | — |
| `HomeGate` | 1 | Trigger volume in the kitten-sized fence gap | — |
| `PenCradle` | 12 | All twelve cradles, including the ones gameplay will lock. 1–4 are the front row, left to right | `Index` integer 1..12, unique |
| `HoardPad` | 1 | Round pad inside the pen, west of the cradles | — |
| `ExpansionPost` | 1 | Post inside the pen, near the gate | — |
| `EggSlot` | 10 | Pedestals in the lair | `Tier` string: `Common` ×5, `Uncommon` ×3, `Rare` ×1, `Epic` ×1 |
| `DogWaypoint` | 6 | Invisible patrol markers | `Order` integer 1..6, unique. The dog walks 1→2→3→4→5→6→1 |
| `DogDen` | 1 | Small invisible marker where the dog pauses. Center is the leash origin | — |
| `DogSpawn` | 1 | Invisible point where the dog appears, just south of the bowl | — |
| `HideSpot` | many | Bush or barrel the kitten can reset in. Bushes are models; the **root** is tagged and has a `PrimaryPart` | — |
| `DogSightBlocker` | many | Rocks the dog's line-of-sight ray should hit | — |

`Index`, `Order`, and `Tier` are `Attributes.Index`, `Attributes.Order`, and `Attributes.Tier`. Tier values are the strings `Common`, `Uncommon`, `Rare`, and `Epic`.

## Streaming

`EggSlot`, `PenCradle`, `HoardPad`, and `ExpansionPost` are Models with `ModelStreamingMode = Persistent`. `HomeGate` stays tagged on its invisible part; that part is parented under a Persistent model. Decor, hide spots, and sight blockers use the default streaming mode. There are no MeshParts. If one is added, the builder sets `RenderFidelity = Automatic` and `CollisionFidelity = Box`. Decor parts are `CanTouch` false and `CanQuery` false. Hide spots and sight blockers stay `CanQuery` true.

Dynamic lights: four pen lanterns, plus one on the Rare slot and one on the Epic slot. No particle emitters. The den marker is a 4-stud invisible part, not a large transparent volume.

## Part rules

- Every part the builder creates is **Anchored**.
- `DogWaypoint`, `DogDen`, `DogSpawn`, and `HomeGate` are **Transparency 1** and **CanCollide false**.
- Every tagged gameplay instance can be queried: **CanQuery true**. On a Model, that means every part in the model. `DogSightBlocker` is included.
- Decor that should not block raycasts (grass, trees, coins, the ground slab, fence) is **CanQuery false**.
- `CastShadow` is off on small flora and other tiny dressing.
- No asset ids, no unions, no toolbox meshes.

## Counts the validator enforces

`python3 tools/validate_layout.py` reads `docs/maps/moor-nest-layout.json` (written by `python3 tools/moor_nest_layout.py`) and checks:

- the tag counts and attribute values above
- `Index` and `Order` are unique and cover 1..12 and 1..6
- every patrol point is within 110 studs of the DogDen center
- NestEntrance is at least 40 studs from every point on the patrol polyline
- egg route lengths are within 20% of Common 30, Uncommon 50, Rare 80, Epic 120
- uncommon routes cross exactly one patrol leg; rare is inside the loop; epic is in the den
- no HideSpot is within 6 studs of the patrol, and at least one pair is 8+ studs apart
- each common egg has a HideSpot within 15 studs
- hide spacing along the return route is ≤25 (Uncommon), ≤20 (Rare), ≤18 (Epic)
- the pen sits clearly outside the 110-stud leash
- large collidable props leave a 12-stud corridor around the patrol; pads with radius ≤ 2.5 stay 8 studs off the polyline
- part count is under 2,500

Measured numbers for this layout are in `docs/maps/moor-nest.md`.
