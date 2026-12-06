# assets/

Binary Roblox models that Rojo syncs into the game live here.

## StarterCharacter slot

Put the knight kitten rig here as **`assets/StarterCharacter.rbxm`** (exact name, binary `.rbxm`).
`default.project.json` maps this file to `StarterPlayer.StarterCharacter`. The path is marked
`optional`, so while the file is missing Rojo skips it and every player spawns with their normal
Roblox avatar.

See the "StarterCharacter (the knight kitten)" section of the root `README.md` for the rig
requirements and how to export the model from Studio.
