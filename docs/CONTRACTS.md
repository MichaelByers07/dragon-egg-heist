# Contracts

Branch: `cursor/core-loop-4685`

Stable interface for the UI builder and the map builder. Renames are breaking.
Additions are fine. The server is the only writer of player and cradle state.

Implementation status on this branch is called out in [What is live](#what-is-live).
The names below are the contract either way.

## Player attributes

Written only by the server, on the `Player` instance. Read them with
`player:GetAttribute`. Numbers that are timestamps use
[`Workspace:GetServerTimeNow`](https://create.roblox.com/docs/reference/engine/classes/Workspace#GetServerTimeNow)
(unix seconds, synced to the client).

| Attribute | Type | Values |
| --- | --- | --- |
| `Cash` | number | Banked cash. Also mirrored to `leaderstats.Cash` (IntValue). |
| `CarriedEggTier` | string | `""` when empty-handed, otherwise `Common`, `Uncommon`, `Rare`, or `Epic`. |
| `Stamina` | number | Current stamina, 0 to `StaminaMax`. |
| `StaminaMax` | number | Always the config max (100). |
| `MoveMode` | string | Effective mode: `Walk`, `Sneak`, or `Sprint`. |
| `IsHidden` | boolean | True while tucked in a hide spot. |
| `PenLevel` | number | 0 at the start, 8 when the pen is fully expanded. |
| `PenSlotsUnlocked` | number | Cradles the player may fill. Starts at 4, max 12. |
| `NextPenCost` | number | Cash to buy the next level. `0` when already maxed. |
| `HoardAmount` | number | Uncollected hoard, integer. |
| `HoardCap` | number | `max(200, cashPerSecond * 1200)`. |
| `DogAlert` | string | This player's read of the dog: `Patrol`, `Suspicious`, `Chase`, `Search`, `Return`, `Catch`, or `Dizzy`. |
| `PenId` | number | Which personal pen this player owns (1–8). |
| `DogAwareness` | number | This player's awareness, 0–100. |
| `IsStunned` | boolean | True during the post-catch dizzy. |
| `EggCooldown1` … `EggCooldown10` | number | Server time when that nest slot is stealable again. `0` means ready. The number is the slot's `SlotId`. |

`leaderstats.Cash` is a convenience for the default player list. The attribute is the source of truth.

## Cradle attributes

On each part tagged `PenCradle`. The map sets `Index` and `PenId`. The server sets the rest.

| Attribute | Who writes it | Type | Values |
| --- | --- | --- | --- |
| `Index` | Map | number | `1`–`12`. Order in that pen. 1 is the first slot. |
| `PenId` | Map | number | `1`–`8`. Which personal pen this cradle belongs to. |
| `Tier` | Server | string | `""` if empty, otherwise the tier name. |
| `HatchEndsAt` | Server | number | `GetServerTimeNow` timestamp when the egg becomes a dragon. `0` if it is not counting down. |
| `Occupied` | Server | boolean | True when an egg or a hatched dragon is in the cradle. |
| `Locked` | Server | boolean | Always a boolean. `true` when this cradle is past the owner's unlocked slots. `false` when it is unlocked. |

How to tell the states apart:

- Locked: `Locked == true` (and `Occupied == false`).
- Empty and open: `Occupied == false` and `Locked == false`.
- Hatching: `Occupied == true` and `HatchEndsAt > Workspace:GetServerTimeNow()`.
- Hatched dragon: `Occupied == true` and `HatchEndsAt == 0` and `Tier ~= ""`.

Remaining hatch time on the client is `HatchEndsAt - workspace:GetServerTimeNow()`.

## Remotes

All are `RemoteEvent`s created by the server in `ReplicatedStorage.Remotes`.
Names live in `src/shared/Remotes.luau`. Do not declare them in the Rojo project.
Every client-to-server handler goes through `RemoteGuard` (rate limit + argument check).

Grabbing an egg, hiding, and releasing a dragon are **not** remotes. The server
owns those `ProximityPrompt`s. See [Prompts](#prompts).

There is no debug-cash remote. Studio cash is granted on the server. A client
cannot ask for it.

### Client to server

| Name | Payload | Rate limit | Rules the server enforces |
| --- | --- | --- | --- |
| `ClientReady` | none | 2 per 10 s | Bootstrap ping. |
| `RequestMoveMode` | one string: `Walk` \| `Sneak` \| `Sprint` | 12 per 1 s | Not a table. Sprint is ignored while carrying, hidden, stunned, or below 20 stamina (unless a sprint is already in progress). Speed is applied on the server. |
| `RequestBonk` | none | 4 per 1 s | Not while carrying, hidden, or stunned. Personal cooldown 8 s. Range 5 studs from `HumanoidRootPart`, 100° arc in front of the character. Rejected when `Handle` is more than 4 studs from the root. |
| `RequestBuyPenSlot` | none | 2 per 2 s | Player must be within 12 studs of **their** `ExpansionPost`. Cash must cover `NextPenCost`. Level max 8. |
| `RequestCollectHoard` | none | 4 per 1 s | Player must be within 10 studs of **their** `HoardPad`. Starts the 0.5 s dwell. Walking onto the pad does the same. Neither collects before that dwell. |

### Server to client

Fired only to the player it concerns. No client should fire these.

| Name | Payload |
| --- | --- |
| `EggGrabbed` | `slotId: number`, `tier: string` |
| `EggDelivered` | `slotId: number`, `tier: string`, `cradleIndex: number`, `hatchEndsAt: number` |
| `Caught` | `tier: string` (`""` if empty-handed), `stunSeconds: number` |
| `DragonHatched` | `cradleIndex: number`, `tier: string` |
| `PenSlotBought` | `penLevel: number`, `slots: number`, `cost: number`, `cash: number` |
| `HoardCollected` | `amount: number`, `cash: number` |
| `DragonReleased` | `cradleIndex: number`, `tier: string` |
| `BonkResolved` | `result: string` = `landed` \| `immune` \| `miss`. The client uses this to scale the bonk burst. |

## Map tags

Find every gameplay part with `CollectionService`, never with a fixed
`Workspace` path. The greybox is discovered the same way. The greybox root is
a **Folder** named `DevGreybox`, tagged `DevGreybox`, so it can be deleted in
one piece.

`PenId` is required on every pen-specific part so eight personal pens can share
one server. `SlotId` on an egg is required so cooldowns survive a rejoin.

| Tag | What it is | Required attributes | Anchored | CanCollide | CanQuery | CanTouch | Transparency |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `PlayerSpawn` | Where that pen's kitten is placed. Not a `SpawnLocation`. | `PenId` (1–8) | yes | false | false | false | 1 |
| `NestEntrance` | Shared pad. Caught kittens are tossed here. | — | yes | true | true | true | 0 |
| `HomeGate` | Non-solid trigger volume in the pen fence gap. Entering ends a chase and delivers a carried egg. | `PenId` | yes | **false** | false | true | 1 on the real map. The greybox uses 0.65 so the volume is visible. |
| `PenCradle` | One cradle. 12 per pen, including locked ones. | `Index` (1–12), `PenId` | yes | true | true | false | 0 |
| `HoardPad` | Walk-on collect pad for that pen. | `PenId` | yes | true | true | true | 0 |
| `ExpansionPost` | Where that player buys the next pen level. | `PenId` | yes | true | true | false | 0 |
| `EggSlot` | Nest pedestal. 10 of them. The egg mesh is **not** part of the map; the server creates a child part named `EggVisual`. | `Tier` = `Common` \| `Uncommon` \| `Rare` \| `Epic`, `SlotId` (1–10, unique) | yes | true | true | false | 0 |
| `DogWaypoint` | One point of the patrol. The dog walks to the **bottom** of the part (its feet). | `Order` (1–6, unique). Optional `IsDen` (boolean). If no waypoint sets `IsDen`, the one closest to `DogDen` gets the 5 s pause. | yes | false | **false** | false | 1 |
| `DogDen` | Leash center. Invisible marker. | — | yes | false | false | false | 1 |
| `DogSpawn` | Where the server places the dog model. Invisible marker. | — | yes | false | false | false | 1 |
| `HideSpot` | Bush or barrel. Must contain an `Attachment` named `Exit` (local offset where a flushed kitten is placed). | — | yes | false (the player walks up to it; the prompt does the hiding) | **true** (blocks vision raycasts) | false | 0 |
| `DogSightBlocker` | Wall that blocks the dog's line of sight. Raycasts include these. | — | yes | true | **true** | false | 0 |

Counts the greybox builds, and the real map should match: 10 `EggSlot`, 6 `DogWaypoint`, 8 pens × (1 `PlayerSpawn`, 1 `HomeGate`, 12 `PenCradle`, 1 `HoardPad`, 1 `ExpansionPost`).

Tier counts on the 10 slots: Common 5, Uncommon 3, Rare 1, Epic 1.

### Prompts

The map does **not** add `ProximityPrompt`s. The server creates them when that
action is live, as a child of the tagged part:

| Prompt name | Parent | Hold | Distance | Action |
| --- | --- | --- | --- | --- |
| `GrabPrompt` | `EggSlot` | 0.5 s | 8 studs (Common, Uncommon) or 12 (Rare, Epic). Server checks the same distance, plus 1 stud of slack. | Grab. The server records `PromptButtonHoldBegan` and rejects `Triggered` before 0.5 s. |
| `HidePrompt` | `HideSpot` | 0 (tap toggles) | default | Hide or leave. Leaving is always allowed. |
| `ReleasePrompt` | occupied `PenCradle` | 1.5 s, then a second tap to confirm | on the cradle | Release a hatched dragon for 0 cash. The server ignores the confirm until 1.5 s after the first trigger. |
| `BuyPrompt` | `ExpansionPost` | 0 | on the post | Client fires `RequestBuyPenSlot`. |

`RequiresLineOfSight` is false on these so a pedestal or a bush does not hide its own prompt.

### Dog model (server-spawned, not a map part)

The map does not contain the dog mesh. The server builds a model named
`GuardDog`, tagged `GuardDog`, parented under `DevGreybox` when the greybox
exists.

| Piece | Name | Notes |
| --- | --- | --- |
| Model streaming | `Persistent` | Clients always have the dog, including from their pen. |
| Primary part | `Body` | |
| Vision origin | `Attachment` named `Eyes` on `Head` | Raycast starts here, at the scaled eye height. `Config.Dog.SightHeight` is used only when this attachment is missing. |
| Catch origin | `Attachment` named `Head` on `Head` | 2.5 studs, front 180° (`dot(look, toTarget) >= 0`), chase target only. Falls back to the Head part. design.md 5.8. |
| Mouth | `Attachment` named `Mouth` on `Snout` | 1.2 studs, cosmetic. After a catch the kitten snaps here, or tweens over 0.15 s when farther. This radius never decides a catch. |
| Parts | all | `CanCollide = false` so the dog does not push kittens. `CanQuery = false` so its own body does not block the vision ray. |

## Sword

The sword is not part of the character. `ReplicatedStorage.SwordTemplates` holds `Tool`s. The server clones the first tool into the player's backpack and equips it, which welds `Handle` to `RightHand`. Dropping is off. There is no inventory.

Bonk requires that tool to be equipped. The server measures range from `HumanoidRootPart` to the dog's `Mouth`, and rejects the swing when `Handle` is more than `Config.Bonk.HandleSlack` (4) studs from that root. Per-sword numbers are attributes on the tool:

| Attribute | Type | Fallback |
| --- | --- | --- |
| `Range` | number | `Config.Bonk.Range` (5) |
| `Cooldown` | number | `Config.Bonk.CooldownSeconds` (8) |

The arc (100°) still uses the character's facing. A later sword replaces the template; gameplay does not special-case the placeholder.

## Streaming

`Workspace.StreamingEnabled` is true (set in `default.project.json`).

Client code must not assume a tagged part exists on the first frame. Use
`CollectionService:GetTagged` for what is already present, then
`GetInstanceAddedSignal` / `GetInstanceRemovedSignal`, and `WaitForChild` for
children such as `EggVisual`.

| Model | `ModelStreamingMode` | Why |
| --- | --- | --- |
| `GreyboxShell` (inside the `DevGreybox` folder) | `Persistent` | Ground, sight blockers, hide spots, waypoints, and the nest entrance. The floor must not stream out from under a character. Primary part is `Ground`. |
| `Egg_1` … `Egg_10` | `Atomic` | Pedestal, `EggVisual`, glow, and tier billboard arrive together. Primary part is the `EggSlot` pedestal. |
| `Pen_1` … `Pen_8` | `Atomic` | That pen's floor, cradles, gate, hoard pad, post, and spawn arrive together. Primary part is `Floor`. `PenId` is also on the model. |
| `GuardDog` | `Persistent` | The patrol has to stay visible from every pen. |

The real map should follow the same split: static collision and sight
blockers that the player can be standing on should be `Persistent` (or a
small `Atomic` chunk with a primary part). Anything the client must see as
one object (an egg and its tag, a pen and its cradles) should be `Atomic`.
The dog, if the map later supplies a rig instead of the placeholder, stays
`Persistent`.

`MeshPart.RenderFidelity` must be `Automatic` so low graphics settings can
simplify meshes. The greybox is made of `Part`s, not meshes. Server code
still sets `Automatic` on any `MeshPart` it creates.

## VFX quality

Particle counts are `Config.Vfx.Rates`, index 1 (lowest) through 10, matching
`Enum.SavedQualitySetting` values. `Automatic` (value 0) uses
`Config.Vfx.AutomaticFallback` (5).

Each entry is `{ hatch, bonk, coins }` — particles for a hatch pop, a bonk
hit, and a hoard collect. Read the live budget on the client with
`Controllers/VfxBudget.rates()`, which uses
`UserSettings().GameSettings.SavedQualityLevel`.

## Studio debug

Both of these run only when `RunService:IsStudio()` is true. A published server
ignores them.

| Config | Value | Behavior |
| --- | --- | --- |
| `Config.Debug.StudioCash` | `5000` | On join, if displayed cash is lower, the leaderboard and `Cash` attribute show this. The saved cash stays at the pre-grant amount. `0` disables the grant. |
| `Config.Data.StudioStoreName` | `DragonEggHeist_v1_studio` | Studio sessions with API access read and write this DataStore. Live servers use `Config.Data.StoreName` (`DragonEggHeist_v1`). |

The grant is applied after load and before attributes are published, including
when Studio is in memory-only mode. It is not a `RemoteEvent`. Saves write the
pre-grant cash, so spending the bonus does not put 5000 into either DataStore.

## What is live

The greybox loop is playable in Studio. Art, the real HUD, and music are still someone else's.

| Live | Still not in this repo |
| --- | --- |
| DevGreybox, walk / sneak / sprint, dog patrol | Knight kitten `StarterCharacter` |
| Dog vision, hearing, chase, search, catch, dizzy, bonk | The real HUD (read the attributes above) |
| Grab, carry, deliver, per-player egg cooldown | Music sting, tutorial arrow |
| Hatch timestamps, placeholder dragons, hoard, collect, pen purchase, release for 0 cash | |
| DataStores with an in-memory fallback when Studio API access is off. Studio uses `DragonEggHeist_v1_studio`. The 5000 top-up is display-only | |
| Quality-scaled hatch, bonk, and coin bursts | |
| Telemetry prints listed in `src/server/Telemetry.luau` | |
