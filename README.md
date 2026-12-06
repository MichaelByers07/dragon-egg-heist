# Dragon Egg Heist

A polished, cartoon-style Roblox game for mobile and PC. You play as a little **knight kitten**
who sneaks into a dragon's nest past a giant guard dog, steals eggs, carries them back to your
base pen, hatches baby dragons that earn cash, and spends that cash on upgrades.

This repository is the game's source code, managed with [Rojo](https://rojo.space/docs/v7/).
The playable greybox covers the core loop: sneak, steal, deliver, hatch, collect, and bonk.
The interface the UI and the map build against is
[docs/CONTRACTS.md](docs/CONTRACTS.md). The knight kitten `StarterCharacter` is still not in
the repo: you spawn as your normal avatar, and the server sets walk, sneak, and sprint speed.

**Server size.** The design cap is 8 players (`Config.Server.MaxPlayers` in `src/shared/Config.luau`).
Set **Players.MaxPlayers** to 8 yourself in Studio **Game Settings**. This repo does not change it.

**Streaming.** `Workspace.StreamingEnabled` is on. Client scripts wait for tagged parts
instead of assuming the map is already there. See CONTRACTS for which models are `Atomic`
or `Persistent`.

---

## Try the greybox in Studio

1. Sync with Rojo (steps below) and press **Play**.
2. You appear in a pen, facing the nest. In Studio the leaderboard shows **Cash 5000** (`Config.Debug.StudioCash`). A published server starts at 0. A hint near the nest entrance lists the controls.
3. **WASD** walks, **C** toggles sneak, **Left Shift** holds sprint (stamina runs out after about 4 seconds). On a phone, **Sneak**, **Sprint**, and **Bonk** buttons sit above the thumbstick. Jump is the normal jump button / spacebar. A wooden sword is already in your hand. It is a normal Tool, not part of the avatar.
4. Walk through the cyan **gate** into the sandy nest. Ten eggs have tier labels (`Common · Pebble Egg`, and so on). Rarer eggs are deeper in. Hold **E** on a pedestal to grab. The egg rides in front of you, and you cannot sprint while carrying it.
5. The tan dog patrols, then investigates noise and vision. Sneak. **H** tucks you into a bush when the dog is not looking. **F** bonks with the equipped sword (8 second cooldown, no bonk while carrying). Getting caught tosses you onto the nest entrance pad and returns the egg.
6. Carry the egg back through **your** cyan gate. It lands in the first open cradle. The first egg you ever deliver hatches in 5 seconds. Later eggs use the tier time (20s common, 60s uncommon, 180s rare, 360s epic). The cradle label counts down, then a small dragon appears.
7. Stand on the gold **Hoard** pad for half a second (or use its prompt and keep standing) to bank the cash into the leaderboard. The blue **Expand** post buys the next cradle. The first one costs 600. In Studio the leaderboard shows 5000, so buy it and the next cradle unlocks (`Locked` becomes false). That 5000 is not written to the DataStore. A published server starts at 0, and a common dragon makes 1 cash per second.
8. Saving: with **Game Settings → Security → Enable Studio Access to API Services** on, leave and rejoin and the dragons, pen level, and real cash should still be there. Studio writes `DragonEggHeist_v1_studio`, not the live store `DragonEggHeist_v1`. A fresh profile saves cash 0 even though the leaderboard showed 5000. With API access off, the server warns once and keeps the session in memory only. The 5000 still appears, because the grant does not need the DataStore.

The pull request lists the cuts against the design (greybox distances, placeholder art, no HUD).

## What is Rojo, in one paragraph

Normally all your scripts live inside a `.rbxl` place file that only Roblox Studio can open.
Rojo lets you keep scripts as normal text files in this repo (so you can use Git, VS Code, code
review, etc.) and **syncs them into Studio live** while you work. `default.project.json` tells
Rojo which folder on disk becomes which object in the game.
Docs: [Rojo 7 docs](https://rojo.space/docs/v7/) and the
[project file format](https://rojo.space/docs/v7/project-format/).

---

## Folder layout

```
dragon-egg-heist/
├── default.project.json      Rojo project: maps folders on disk to places in the game
├── rokit.toml                Pinned tool versions (Rojo, selene, StyLua)
├── selene.toml               Linter config  (https://kampfkarren.github.io/selene/)
├── stylua.toml               Formatter config (https://github.com/JohnnyMorganz/StyLua)
├── assets/
│   └── StarterCharacter.rbxm (not added yet) the knight kitten rig goes here
└── src/
    ├── server/               -> ServerScriptService.Server           (Script)
    │   ├── init.server.luau      server entry point
    │   ├── RateLimiter.luau      per-player token bucket
    │   ├── RemoteGuard.luau      rate-limit + validate wrapper for client remotes
    │   └── Services/
    │       └── HandshakeService.luau   example guarded remote (ClientReady)
    ├── client/               -> StarterPlayer.StarterPlayerScripts.Client  (LocalScript)
    │   ├── init.client.luau      client entry point
    │   └── Controllers/
    │       └── HandshakeController.luau  fires ClientReady once loaded
    ├── shared/               -> ReplicatedStorage.Shared             (Folder)
    │   ├── Config.luau           game constants (name, version, rate limits)
    │   └── Remotes.luau          list of RemoteEvent names + create/get helper
    └── modules/              -> ReplicatedStorage.Modules            (Folder)
        └── Validate.luau         small argument type guards
```

Plus `ReplicatedStorage.Remotes`, an empty Folder declared in `default.project.json` (see
[Remotes](#remotes-how-and-why) below).

### Rojo file naming rules used here

From [Rojo sync details](https://rojo.space/docs/v7/sync-details/):

| On disk | Becomes in Studio |
| --- | --- |
| `Foo.luau` | `ModuleScript` named `Foo` |
| `Foo.server.luau` | `Script` named `Foo` |
| `Foo.client.luau` | `LocalScript` named `Foo` |
| folder | `Folder` |
| folder containing `init.server.luau` / `init.client.luau` | the folder itself becomes a `Script` / `LocalScript`, and the other files become its children |

That last rule is why `src/server` shows up in Studio as a single `Script` called `Server`, with
`RateLimiter`, `RemoteGuard` and `Services` inside it. The entry script can then use
`require(script.Services.HandshakeService)`.

### Where new code goes

- **Server-only logic** (anything that changes game state, cash, saving): new ModuleScript in
  `src/server/Services/`, then `require` it and call `.start()` in `src/server/init.server.luau`.
- **Client-only logic** (input, camera, UI, effects): new ModuleScript in
  `src/client/Controllers/`, then start it from `src/client/init.client.luau`.
- **Constants and the client/server contract**: `src/shared/`.
- **Reusable helpers that both sides can use**: `src/modules/`.

Every script starts with `--!strict` so Luau's type checker catches mistakes
([Luau type checking](https://create.roblox.com/docs/luau/type-checking)).

---

## Remotes: how and why

Client and server talk through `RemoteEvent`s
([Remote events and callbacks](https://create.roblox.com/docs/scripting/events/remote)).

**Approach chosen:** the `ReplicatedStorage.Remotes` **folder** is declared in
`default.project.json`, but the **RemoteEvents inside it are created by the server at runtime**
from one list of names in `src/shared/Remotes.luau`.

Why this is cleaner than declaring each RemoteEvent in the project file:

- **One source of truth.** Remote names live in Luau as a typed list (`RemoteName`). If you
  misspell a name in `Remotes.get("ClientRedy")`, the type checker flags it. Names written in JSON
  can't be checked.
- **The folder always exists**, so there's a stable path, it shows up in Studio as soon as Rojo
  connects, and clients never race against the folder being created.
- **The server owns the remotes**, matching the server-authoritative design.

Usage:

```lua
-- server (once, at startup; already done in init.server.luau)
Remotes.createAll()
local remote = Remotes.get("ClientReady")   -- FindFirstChild, errors if missing

-- client
local remote = Remotes.get("ClientReady")   -- WaitForChild (10 s timeout)
remote:FireServer()
```

To add a remote: add its name to both the `RemoteName` type and the `NAMES` list in
`src/shared/Remotes.luau`.

### Server-authoritative pattern (important)

Exploiters can fire any remote, at any rate, with any arguments. Roblox's
[security tactics guide](https://create.roblox.com/docs/scripting/security/security-tactics)
says the server must validate everything. In this project, **never call
`remote.OnServerEvent:Connect` directly**. Use `RemoteGuard.onServerEvent`, which rate-limits per
player and runs your validator before your handler:

```lua
RemoteGuard.onServerEvent(Remotes.get("SomeRemote"), {
	validate = function(eggId: unknown): boolean
		return Validate.isIntegerInRange(eggId, 1, 1000)
	end,
	limiter = RateLimiter.new(5, 1), -- optional; defaults to Config.RemoteRateLimit
}, function(player: Player, eggId: number)
	-- Still check game rules here, e.g. is the player actually close to that egg?
end)
```

`src/server/Services/HandshakeService.luau` is the working reference example. Clients should send
**intent** ("I want to pick up egg 12"), never results ("give me 500 cash").

---

## Setup and syncing (step by step)

### 1. Install the tools

**Option A: Rokit (recommended).** [Rokit](https://github.com/rojo-rbx/rokit) is a toolchain
manager from the Rojo team (successor to Aftman). It reads `rokit.toml` and installs the exact
versions this project uses.

1. Install Rokit by following the instructions in the
   [Rokit README](https://github.com/rojo-rbx/rokit#installation) (Windows: download and run the
   release; macOS/Linux: a one-line install script).
2. Open a terminal **in this repo folder** and run:

   ```bash
   rokit install
   ```

   Accept the trust prompts for `rojo-rbx/rojo`, `Kampfkarren/selene` and
   `JohnnyMorganz/StyLua`.
3. Check it worked:

   ```bash
   rojo --version   # should print: Rojo 7.7.1
   ```

**Option B: release binary.** Download Rojo 7.7.1 for your OS from
[Rojo releases](https://github.com/rojo-rbx/rojo/releases), unzip it, and put `rojo` on your
`PATH`. See [Rojo installation](https://rojo.space/docs/v7/getting-started/installation/).
(Aftman also works if you already use it; copy the `[tools]` lines into an `aftman.toml`.)

### 2. Install the Rojo Studio plugin

Either run this once from a terminal (installs the plugin version matching your Rojo):

```bash
rojo plugin install
```

or install [Rojo 7 from the Creator Store](https://create.roblox.com/store/asset/13916111004/Rojo-7).
Restart Studio afterwards. You should see a **Rojo** button in the **Plugins** tab.

### 3. Start the Rojo server

In a terminal in this repo folder:

```bash
rojo serve
```

Leave it running. It prints something like `Rojo server listening ... port 34872`.

### 4. Connect from Studio

1. Open **Roblox Studio** and open a place. For development a fresh **Baseplate** is perfect.
2. **Plugins** tab -> click **Rojo** -> the Rojo panel opens.
3. Click **Connect** (default address `localhost`, port `34872`). Accept the changes Rojo shows you.
4. Edit any `.luau` file in your editor and save; the change appears in Studio within a second.

Guide: [Rojo: creating a new game](https://rojo.space/docs/v7/getting-started/new-game/).

> Rojo syncs **disk -> Studio**. Edits you make to synced scripts *inside Studio* are not written
> back to disk and get overwritten. Always edit the files in this repo.

### 5. Verify it worked

In the Studio **Explorer** you should see:

- `ReplicatedStorage > Shared` with `Config` and `Remotes`
- `ReplicatedStorage > Modules` with `Validate`
- `ReplicatedStorage > Remotes` (empty Folder in edit mode)
- `ServerScriptService > Server` (a Script) with `RateLimiter`, `RemoteGuard`, `Services`
- `StarterPlayer > StarterPlayerScripts > Client` (a LocalScript) with `Controllers`

Open **View > Output** ([Output window](https://create.roblox.com/docs/studio/output)) and press
**Play**. You should see the greybox lines plus:

```
[DragonEggHeist][Server] DevGreybox ready: ...
[DragonEggHeist][Server] Dog patrolling 6 waypoints, route ... studs
[DragonEggHeist][Server] Bootstrap complete (Dragon Egg Heist v0.3.0, design cap 8 players)
[DragonEggHeist][Client] Bootstrap complete (Dragon Egg Heist v0.3.0)
[DragonEggHeist][Server] ClientReady received from <YourName>
```

While playing, `ReplicatedStorage > Remotes` contains the events listed in
[docs/CONTRACTS.md](docs/CONTRACTS.md). `Workspace` contains a `DevGreybox` folder.
You spawn as your normal Roblox avatar (there's no StarterCharacter yet).

### 6. Build a place file (no Studio needed)

```bash
rojo build -o DragonEggHeist.rbxl
```

This writes a place file you can open in Studio or publish. Built `.rbxl`/`.rbxlx` files are
ignored by Git; don't commit them.

### Optional: lint and format

```bash
selene src          # lint
stylua src          # format (use `stylua --check src` to only check)
```

For editor autocomplete, install the **Luau Language Server** VS Code extension and run
`rojo sourcemap --watch -o sourcemap.json` so it understands the game tree (`sourcemap.json` is
Git-ignored).

---

## StarterCharacter (the knight kitten)

### The target look

The playable character must match a specific meme kitten exactly:

- a **cream/tan, fluffy** kitten
- a **pink bow**
- **silver plate armor**
- a **white cape**
- a **sword**

No model or mesh is included yet. This repo only prepares the slot.

### Where the rig goes

Save the finished rig as:

```
assets/StarterCharacter.rbxm
```

`default.project.json` maps that file to **`StarterPlayer.StarterCharacter`**:

```json
"StarterCharacter": {
  "$path": { "optional": "assets/StarterCharacter.rbxm" }
}
```

Because the path is `optional`, while the file doesn't exist Rojo just skips it. There is no
`StarterCharacter` in the game, so Roblox spawns every player with their own avatar as usual.
As soon as the file exists, Rojo puts it at `StarterPlayer.StarterCharacter` (Rojo names it
`StarterCharacter` regardless of the model's name inside the file), and every player spawns as
the kitten. Per the
[StarterPlayer docs](https://create.roblox.com/docs/reference/engine/classes/StarterPlayer), a
`Model` named `StarterCharacter` there is used as the character model for all players.

How to export it from Studio: select the finished rig Model in the Explorer -> right-click ->
**Save to File...** -> choose `.rbxm` -> save over `assets/StarterCharacter.rbxm`. Then delete the
hand-placed copy from Studio so the synced one is the only one. If `rojo serve` was already
running when you added the file, restart it and reconnect.

### Requirements the rig must meet

References: [Characters overview](https://create.roblox.com/docs/characters),
[Character specifications](https://create.roblox.com/docs/art/characters/specifications),
[Humanoid](https://create.roblox.com/docs/reference/engine/classes/Humanoid),
[HumanoidRigType](https://create.roblox.com/docs/reference/engine/enums/HumanoidRigType),
[Model](https://create.roblox.com/docs/reference/engine/classes/Model).

1. **A `Model`** (Rojo will name it `StarterCharacter`).
2. **A `Humanoid`** named `Humanoid` directly inside the model. This is what makes it a walkable
   character with health, movement and camera following.
3. **A `HumanoidRootPart`**: an invisible, unanchored part named exactly `HumanoidRootPart`
   that the Humanoid moves around. Set the model's **`PrimaryPart`** to it.
4. **Every part unanchored** and connected to `HumanoidRootPart` through joints (`Motor6D` for
   parts that animate, welds for rigid pieces like armor plates, bow, and sword). An anchored
   part freezes the character in place. A part with no joint falls off.
5. **Pick a rig type** (`Humanoid.RigType`):
   - **R15**: the current standard. 15 body parts (`Head`, `UpperTorso`, `LowerTorso`, upper/
     lower arms and legs, hands, feet) joined by the standard `Motor6D` names. Roblox's default
     walk/jump/idle animations and avatar features work out of the box. The
     [specifications page](https://create.roblox.com/docs/art/characters/specifications) lists the
     exact part and joint names.
   - **R6**: legacy 6-part rig. Not recommended for new work.
   - **Custom rig** (e.g. a stylised kitten with different proportions or extra bones such as a
     tail or ears): allowed, but the default animations expect R15/R6 joint names, so a custom
     rig needs its **own animations** and an Animate script that plays them
     ([using animations](https://create.roblox.com/docs/animation/using)). Set
     `Humanoid.HipHeight` so the root part sits the right height above the ground.
   - **Recommendation for the kitten:** build it as an **R15-compatible** rig (standard part and
     joint names, cartoon proportions) and attach the bow, armor, cape, and sword as welded
     accessories/parts. Default animations then keep working on mobile and PC with no extra code,
     and custom kitten animations can be added later.
6. **Head and neck.** Keep a part named `Head` joined by a `Motor6D` named `Neck`. By default
   `Humanoid.RequiresNeck` is `true`, and a character without its neck joint dies immediately.
   If a custom rig has no neck, set `RequiresNeck` to `false`.
7. **Meshes must be uploaded to Roblox.** `MeshPart`s and textures reference asset IDs, not
   files. Upload them under the same account or group that owns the game, or they won't load in
   live servers.

### If players still spawn as their normal avatar after adding the file

Check that the file is named exactly `assets/StarterCharacter.rbxm`, restart `rojo serve` and
reconnect, and confirm `StarterPlayer > StarterCharacter` exists in the Explorer.

---

## Packages / Wally: not yet

[Wally](https://wally.run/) is a package manager for Roblox. It's **left out for now** because
the project has **no third-party dependencies** (and the project rule is no third-party or
free-model code without a deliberate decision). Adding it now would mean an extra tool, a
`wally.toml`, a `Packages` folder mapping and type-generation steps, all with nothing to install.

How to add it later, when there's a real need:

1. `rokit add UpliftGames/wally` (pins Wally in `rokit.toml`).
2. `wally init` to create `wally.toml`, add dependencies under `[dependencies]`, then
   `wally install`.
3. Map the generated folder in `default.project.json`, inside `ReplicatedStorage`:
   `"Packages": { "$path": "Packages" }`.
4. `Packages/` is already in `.gitignore`.

See the [Wally README](https://github.com/UpliftGames/wally) for details.

---

## Useful links

- Rojo: [docs](https://rojo.space/docs/v7/) ·
  [installation](https://rojo.space/docs/v7/getting-started/installation/) ·
  [project format](https://rojo.space/docs/v7/project-format/) ·
  [sync details](https://rojo.space/docs/v7/sync-details/) ·
  [existing games](https://rojo.space/docs/v7/getting-started/existing-game/)
- Gameplay contract (UI + map): [docs/CONTRACTS.md](docs/CONTRACTS.md)
- Roblox Creator Docs: [data model](https://create.roblox.com/docs/projects/data-model) ·
  [instance streaming](https://create.roblox.com/docs/workspace/streaming) ·
  [remote events](https://create.roblox.com/docs/scripting/events/remote) ·
  [security tactics](https://create.roblox.com/docs/scripting/security/security-tactics) ·
  [Luau type checking](https://create.roblox.com/docs/luau/type-checking) ·
  [StarterPlayer](https://create.roblox.com/docs/reference/engine/classes/StarterPlayer) ·
  [StarterPlayerScripts](https://create.roblox.com/docs/reference/engine/classes/StarterPlayerScripts) ·
  [characters](https://create.roblox.com/docs/characters)
