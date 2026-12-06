--!strict
-- MeshParts must render at Automatic fidelity so low graphics settings can
-- simplify them. The greybox itself is made of Parts; this still runs so any
-- later mesh goes through the same door.
-- https://create.roblox.com/docs/reference/engine/classes/MeshPart#RenderFidelity

local RenderPrep = {}

function RenderPrep.prepare(inst: Instance)
	if inst:IsA("MeshPart") then
		inst.RenderFidelity = Enum.RenderFidelity.Automatic
	end
end

return table.freeze(RenderPrep)
