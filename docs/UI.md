# Dragon Egg Heist client UI

The HUD lives in `src/client/UI` and is started from `src/client/init.client.luau` with `require(script.UI).start()`. ScreenGuis are created at runtime under `PlayerGui`. Rojo does not need new mappings.

The UI displays server state and sends requests. It does not decide prices, grants, or movement.

## Layout

| Path | Role |
| --- | --- |
| `UI/init.luau` | Builds `DEH_Hud`, `DEH_Touch`, `DEH_Popups`, `DEH_Overlay`, `DEH_Shop` and starts each controller inside `pcall` |
| `UI/Theme.luau` | Palette, fonts, stroke width, HUD scale |
| `UI/State.luau` | Player attributes with defaults and change signals |
| `UI/Net.luau` | The only file that waits on remotes and reads payloads |
| `UI/Components/` | Button, Panel, Pill, Meter, Label, Coin, Ring, Pool, ScreenGui factory |
| `UI/Hud/` | Cash pill (hoard line inside), stamina, carried-egg chip, pen button, status chips, key hints |
| `UI/Shop/PenShop.luau` | Pen expansion popup |
| `UI/World/CradleBillboards.luau` | Hatch labels on `PenCradle` parts |
| `UI/Touch/` | Sneak, Sprint, Grab, Bonk, placed around the real Jump button |
| `UI/Popups/FeedbackPopups.luau` | Caught!, Delivered!, toasts |
| `UI/Dev/Preview.luau` | Studio-only demo |
| `UI/Sfx.luau` | Named cues. Silent until asset ids are filled in |

## Add a component

1. Add `src/client/UI/Hud/MyChip.luau` (or Shop / World / Touch) with `--!strict`, a `start` function, and `destroy` that disconnects every connection.
2. Read attributes through `State` and remotes through `Net`. Do not call `Remotes.get` for names Jimmy has not added to the shared union, and do not edit `src/shared/Remotes.luau`.
3. Place HUD slots with `Theme.place` so tablet and gamepad scale stay anchored.
4. Call `MyChip.start` from `UI/init.luau` inside `guard`.
5. Run `stylua src` and `selene src`.

## Contract names the UI uses

Attributes on the local player: `Cash`, `CarriedEggTier`, `Stamina`, `StaminaMax`, `MoveMode`, `IsHidden`, `PenLevel`, `PenSlotsUnlocked`, `NextPenCost`, `HoardAmount`, `HoardCap`, `DogAlert`.

Cradle parts tagged `PenCradle`: `Tier`, `Occupied`, `HatchEndsAt`, `Locked`.

Client to server: `RequestMoveMode` (string `Walk`, `Sneak`, or `Sprint`), `RequestBonk`, `RequestBuyPenSlot`, `RequestCollectHoard`. No price is sent with a purchase.

Server to client: `EggGrabbed`, `EggDelivered`, `Caught`, `DragonHatched`, `PenSlotBought`.

`docs/CONTRACTS.md` was not on the branch this UI was built from. If a payload shape changes, edit `UI/Net.luau` only. The assumed shapes are commented at the top of that file.

A grab prompt is a `ProximityPrompt` named `GrabPrompt`.

The layout follows `UserInputService.PreferredInput` and updates when it changes (`TouchEnabled` / `KeyboardEnabled` are the fallback). Cash and the hoard meter share one top-left pill. The carried egg is a small top-centre chip with the tier word. Touch shows a round pen button at the top-right (a badge when cash covers `NextPenCost` and the pen is not maxed) and the four action buttons. Keyboard shows those as hint chips under the stamina bar (`Shift Sprint`, `C Sneak`, `E Grab`, `F Bonk`) and a labelled Upgrade pen button on the right. Gamepad hides the hint row and uses the labelled pen button. Walking onto the hoard pad still collects; the HUD no longer has a separate collect panel.

Mirror constants in `UI/Config.luau` (`MAX_PEN_LEVEL`, `MAX_PEN_SLOTS`, `BONK_COOLDOWN_SECONDS`, `SPRINT_MIN_STAMINA`) copy design.md for cosmetics. The server stays the authority. "Pen full" prefers `NextPenCost` nil, 0, or negative.

## Preview mode

Preview runs only when `RunService:IsStudio()` is true and `ReplicatedStorage` has attribute `UIPreview` (boolean) = true. It writes demo attributes on the local player and spawns four local cradle parts. It does nothing in a live server.

1. `rojo serve`, connect from the Rojo plugin.
2. Select `ReplicatedStorage` in Explorer and add attribute `UIPreview` = true.
3. Press Play. Output includes `[DragonEggHeist][UI] Ready` and `[DragonEggHeist][UI] Preview on`.

## Touch buttons

Sneak, Sprint, Grab, and Bonk are shown only while touch is the preferred input. They are slightly smaller than the jump button and stay at least 44px. Roblox's Jump button is not replaced. Positions come from `PlayerGui.TouchGui.TouchControlFrame.JumpButton` when that frame exists. If it does not, phone uses a 70px button 25px from the right and 20px from the bottom; tablet uses 120px, 50px from the right, and 90px from the bottom. Buttons are pushed out of the jump keep box (95x90 phone, 170x210 tablet) and out of the left thumbstick zone.
