-- **************************************************
-- Provide Moho with the name of this script object
-- **************************************************

ScriptName = "AE_TransformPicker"

-- **************************************************
-- General information about this script
-- **************************************************

AE_TransformPicker = {}
AE_TransformPicker.BASE_STR = MOHO.MSG_BASE

function AE_TransformPicker:Name()
	return "Transform Picker"
end

function AE_TransformPicker:Version()
	return "1.5 - PIVOT FIXED"
end

function AE_TransformPicker:Description()
	return "Click to select layers, then transform them. Supports translate, rotate and scale, and interactive shear by dragging between the orange and purple boxes. Multi-select shows unified bounding box."
end

function AE_TransformPicker:Creator()
	return "Combined by User Request"
end

function AE_TransformPicker:UILabel()
	return "Transform Picker"
end

-- **************************************************
-- Preferences
-- **************************************************

function AE_TransformPicker:SavePrefs(prefs)
	prefs:SetBool("AE_TransformPicker.noRefs", self.dontSelectReferences)
	prefs:SetBool("AE_TransformPicker.includeHidden", self.includeHidden)
	prefs:SetBool("AE_TransformPicker.displayOn", self.displayOn)
	
	-- Note: We don't save pivotWorld because it should reset per session
end

function AE_TransformPicker:LoadPrefs(prefs)
	self.dontSelectReferences = prefs:GetBool("AE_TransformPicker.noRefs", false)
	self.includeHidden = prefs:GetBool("AE_TransformPicker.includeHidden", false)
	self.displayOn = prefs:GetBool("AE_TransformPicker.displayOn", true)
	self.pivotWorld = nil  -- Always start with nil - will auto-calculate on first use
self.pivotOffset = LM.Vector2:new_local()  -- Initialize for compatibility  -- Always start with nil - will auto-calculate on first use
end

function AE_TransformPicker:ResetPrefs()
	self.dontSelectReferences = false
	self.includeHidden = false
	self.displayOn = true
	self.pivotWorld = nil  -- Always start with nil - will auto-calculate on first use
self.pivotOffset = LM.Vector2:new_local()  -- Initialize for compatibility
end


function AE_TransformPicker:NonDragMouseMove()
	return true
end

-- **************************************************
-- Recurring values
-- **************************************************

AE_TransformPicker.dragging = false
AE_TransformPicker.keyMovement = false
AE_TransformPicker.selCount = 1
AE_TransformPicker.mode = 0 -- 0:translate, 1:rotate, 2:uniform scale, 3:x scale/x left, 4:y scale/y top, 5:x right, 6:y bottom, 7:shear-drag, 8:pivot drag
AE_TransformPicker.startVal = {}
AE_TransformPicker.dragPath = false
AE_TransformPicker.when = -10000
AE_TransformPicker.startAngle = 0
AE_TransformPicker.startScale = LM.Vector3:new_local()
AE_TransformPicker.matrix = LM.Matrix:new_local()
AE_TransformPicker.lastVec = LM.Vector2:new_local()
AE_TransformPicker.rotate3D = false
AE_TransformPicker.TOLERANCE = 10
AE_TransformPicker.dontSelectReferences = false
AE_TransformPicker.includeHidden = false
AE_TransformPicker.displayOn = true
AE_TransformPicker.debugMode = false  -- Set to false to disable debug prints
AE_TransformPicker.debugPrintOnPivotRelease = true -- prints one line when you release the pivot

-- **************************************************
-- DEBUG HELPER
-- **************************************************
function AE_TransformPicker:DebugPrint(msg)
    if AE_TransformPicker.debugEnabled then
        print("[TransformPicker DEBUG] " .. tostring(msg))
    end
end
-- shear interactive state
AE_TransformPicker.startShear = LM.Vector2:new_local()
AE_TransformPicker.layerSkews = {}
AE_TransformPicker.SHEAR_PAD_FACTOR = 0.18
AE_TransformPicker.shearAxis = "both"
AE_TransformPicker.shearDragStart = LM.Vector2:new_local()
AE_TransformPicker.shearAxisLocked = false
AE_TransformPicker.SHEAR_DRAG_THRESHOLD = 5

-- unified bounds for multi-selection
AE_TransformPicker.unifiedBBox = nil
-- Store pivot in ABSOLUTE world coordinates
AE_TransformPicker.pivotWorld = nil
AE_TransformPicker.pivotOffset = LM.Vector2:new_local()

-- pivot-transform drag caches
AE_TransformPicker.layerTrans = nil
AE_TransformPicker.rotStartWorld = nil
AE_TransformPicker.scaleStartWorld = nil
AE_TransformPicker.pivotWorldStart = nil

-- **************************************************
-- UI Constants
-- **************************************************

AE_TransformPicker.DONTSELECTREFS_CHECK = AE_TransformPicker.BASE_STR
AE_TransformPicker.INCLUDEHIDDEN_CHECK = AE_TransformPicker.BASE_STR + 1
AE_TransformPicker.CHANGE_T = AE_TransformPicker.BASE_STR + 2
AE_TransformPicker.CHANGE_S = AE_TransformPicker.BASE_STR + 3
AE_TransformPicker.CHANGE_R = AE_TransformPicker.BASE_STR + 4
AE_TransformPicker.RESET_T = AE_TransformPicker.BASE_STR + 5
AE_TransformPicker.RESET_S = AE_TransformPicker.BASE_STR + 6
AE_TransformPicker.RESET_R = AE_TransformPicker.BASE_STR + 7
AE_TransformPicker.TOGGLE_DISPLAY = AE_TransformPicker.BASE_STR + 8
AE_TransformPicker.FLIP_H = AE_TransformPicker.BASE_STR + 9
AE_TransformPicker.FLIP_V = AE_TransformPicker.BASE_STR + 10
AE_TransformPicker.SELECTALIGNMENT = AE_TransformPicker.BASE_STR + 11
AE_TransformPicker.TRANSPARENCY = AE_TransformPicker.BASE_STR + 17
AE_TransformPicker.BLUR = AE_TransformPicker.BASE_STR + 18
AE_TransformPicker.TOGGLE_VISIBLE = AE_TransformPicker.BASE_STR + 19
AE_TransformPicker.CHANGE_SHEAR = AE_TransformPicker.BASE_STR + 20
AE_TransformPicker.RESET_SHEAR  = AE_TransformPicker.BASE_STR + 21

-- **************************************************
-- Utility Functions
-- **************************************************

function AE_TransformPicker:GetLayerByUUID(moho, UUID)
	local function IterateAllLayers(moho)
		local function IterateLayer(layer, index)
			index = index + 1
			coroutine.yield(index, layer)
			if layer:IsGroupType() then
				for i = 0, layer:CountLayers() - 1 do
					index = IterateLayer(layer:Layer(i), index)
				end
			end
			return index
		end
		return coroutine.wrap(function()
			IterateLayer(moho.document:Layer(0), -1)
		end)
	end
	
	for i, layer in IterateAllLayers(moho) do
		if layer:UUID() == UUID then return layer end
	end
	return nil
end

function AE_TransformPicker:IsLayerVisible(moho, layer)
	if not layer:IsVisible() then return false end
	if not layer.fVisibility.value then return false end
	local switch = layer:AncestorSwitchLayer()
	if switch and switch:CountLayers()>1 then	
		if switch:SwitchValues().value:Buffer() ~= layer:AncestorSwitchChild():Name() then
			if switch:Layer(switch:CountLayers()-1) ~= layer:AncestorSwitchChild() then 
				return false
			end
			for i=0, switch:CountLayers()-1 do
				if switch:Layer(i):Name() == switch:SwitchValues().value:Buffer() then
					return false
				end
			end
		end
	end	 
	if not layer:Parent() then return true
	else return self:IsLayerVisible(moho, layer:Parent())
	end
end

function AE_TransformPicker:IsLayerValid(moho, layer)
	if layer:IsGroupType() then return false end
	if self.dontSelectReferences and layer:IsReferencedLayer() then return false end
	if not self.includeHidden and not self:IsLayerVisible(moho, layer) then return false end
	return true
end

function AE_TransformPicker:IsLayerPicked(moho, layer, mouseEvent)
	if layer:LayerType() ~= MOHO.LT_VECTOR then return false end
	local wasSelected = layer:SecondarySelection()
	local selectedLayer = moho.layer 
	moho:SetSelLayer(layer, true)
	local pickShape = mouseEvent.view:PickShape(mouseEvent.pt)
	layer:SetSecondarySelection(wasSelected)
	moho:SetSelLayer(selectedLayer, true)
	if pickShape >= 0 then return true else return false end 
end

function AE_TransformPicker:IterateAllLayers(moho)
	local function IterateLayer(layer, index)
		index = index + 1
		coroutine.yield(index, layer)
		if layer:IsGroupType() then
			for i = 0, layer:CountLayers() - 1 do
				index = IterateLayer(layer:Layer(i), index)
			end
		end
		return index
	end
	return coroutine.wrap(function()
		IterateLayer(moho.document:Layer(0), -1)
	end)
end

-- **************************************************
-- Unified Bounding Box Calculation
-- **************************************************

function AE_TransformPicker:CalculateUnifiedBounds(moho, frame, view)
	local selCount = moho.document:CountSelectedLayers()
	if selCount <= 1 then
		return nil
	end
	
	-- Calculate world-space bounding box encompassing all selected layers
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	
	for i = 0, selCount - 1 do
		local layer = moho.document:GetSelectedLayer(i)
		local layerBBox = layer:Bounds(frame)
		local m = LM.Matrix:new_local()
		layer:GetFullTransform(frame, m, moho.document)
		
		-- Transform all 4 corners to world space
		local corners = {
			LM.Vector2:new_local(),
			LM.Vector2:new_local(),
			LM.Vector2:new_local(),
			LM.Vector2:new_local()
		}
		
		corners[1]:Set(layerBBox.fMin.x, layerBBox.fMin.y)
		corners[2]:Set(layerBBox.fMax.x, layerBBox.fMin.y)
		corners[3]:Set(layerBBox.fMax.x, layerBBox.fMax.y)
		corners[4]:Set(layerBBox.fMin.x, layerBBox.fMax.y)
		
		for _, corner in ipairs(corners) do
			m:Transform(corner)
			if corner.x < minX then minX = corner.x end
			if corner.y < minY then minY = corner.y end
			if corner.x > maxX then maxX = corner.x end
			if corner.y > maxY then maxY = corner.y end
		end
	end
	
	-- Create unified bbox as a simple table mimicking BoundsBox3
	local bbox = {
		fMin = LM.Vector3:new_local(),
		fMax = LM.Vector3:new_local()
	}
	bbox.fMin:Set(minX, minY, 0)
	bbox.fMax:Set(maxX, maxY, 0)
	
	-- Ensure minimum size
	local halfWidth = 0.5
	local xLen = bbox.fMax.x - bbox.fMin.x
	local yLen = bbox.fMax.y - bbox.fMin.y
	
	if xLen < 0.0001 and yLen < 0.0001 then
		local centerX = (bbox.fMin.x + bbox.fMax.x) / 2.0
		local centerY = (bbox.fMin.y + bbox.fMax.y) / 2.0
		bbox.fMin:Set(centerX - halfWidth, centerY - halfWidth, 0)
		bbox.fMax:Set(centerX + halfWidth, centerY + halfWidth, 0)
	end
	
	return bbox
end


----****

function AE_TransformPicker:ShouldFlipShearDirection(layer)
	-- Normalize angle to 0-360 range
	local angle = layer.fRotationZ.value
	angle = angle % (2 * math.pi)
	if angle < 0 then
		angle = angle + (2 * math.pi)
	end
	
	local degrees = math.deg(angle)
	
	-- Flip shear when rotated approximately 90° (45-135) or 270° (225-315)
	-- Use modulo 180 to catch both cases
	local mod180 = degrees % 180
	return (mod180 > 45 and mod180 < 135)
end
-- **************************************************
-- Transform Functions
-- **************************************************

function AE_TransformPicker:LayerBounds(moho, layer, frame, view)
	local selCount = moho.document:CountSelectedLayers()
	
	-- Return unified bounds for multi-selection
	if selCount > 1 and self.unifiedBBox then
		return self.unifiedBBox
	end
	
	-- Single layer bounds
	local halfWidth = 0.5
	local bbox = layer:Bounds(frame)
	if (bbox.fMin.x > bbox.fMax.x or bbox.fMin.y > bbox.fMax.y or (bbox.fMax.x - bbox.fMin.x < 0.0001 and bbox.fMax.y - bbox.fMin.y < 0.0001)) then
		local origin = layer:Origin()
		bbox.fMin:Set(origin.x - halfWidth, origin.y - halfWidth, 0.0)
		bbox.fMax:Set(origin.x + halfWidth, origin.y + halfWidth, 0.0)
	end
	halfWidth = ((bbox.fMax.x - bbox.fMin.x) + (bbox.fMax.y - bbox.fMin.y)) / 4.0
	local origin = layer:Origin()
	if (bbox.fMin.x > origin.x) then bbox.fMin.x = origin.x - halfWidth end
	if (bbox.fMin.y > origin.y) then bbox.fMin.y = origin.y - halfWidth end
	if (bbox.fMax.x < origin.x) then bbox.fMax.x = origin.x + halfWidth end
	if (bbox.fMax.y < origin.y) then bbox.fMax.y = origin.y + halfWidth end

	local xLen = bbox.fMax.x - bbox.fMin.x
	local yLen = bbox.fMax.y - bbox.fMin.y
	if (xLen < yLen / 10.0) then
		local center = (bbox.fMin.x + bbox.fMax.x) / 2.0
		bbox.fMin.x = center - yLen / 10.0
		bbox.fMax.x = center + yLen / 10.0
	elseif (yLen < xLen / 10.0) then
		local center = (bbox.fMin.y + bbox.fMax.y) / 2.0
		bbox.fMin.y = center - xLen / 10.0
		bbox.fMax.y = center + xLen / 10.0
	end

	local minLength = 150
	local m = LM.Matrix:new_local()
	local v = LM.Vector2:new_local()
	local pt1 = LM.Point:new_local()
	local pt2 = LM.Point:new_local()

	layer:GetFullTransform(frame, m, moho.document)
	v:Set(bbox.fMin.x, bbox.fMin.y)
	m:Transform(v)
	view:Graphics():WorldToScreen(v, pt1)
	v:Set(bbox.fMax.x, bbox.fMax.y)
	m:Transform(v)
	view:Graphics():WorldToScreen(v, pt2)
	pt1 = pt2 - pt1
	local length = math.sqrt(pt1.x * pt1.x + pt1.y * pt1.y)
	if (length < minLength) then
		center = (bbox.fMin + bbox.fMax) / 2.0
		v = bbox.fMax - center
		bbox.fMax = center + v * (minLength / length) / 2.0
		v = bbox.fMin - center
		bbox.fMin = center + v * (minLength / length) / 2.0
	end

	return bbox
end

function AE_TransformPicker:GetPivotPoint(moho, bbox)
	-- If we have a stored world pivot, use it
	if self.pivotWorld then
		-- Multi-select: return world space
		if self.selCount > 1 then
			return self.pivotWorld
		end
		
		-- Single layer: convert world → layer space
		if moho.layer then
			local pivot = LM.Vector2:new_local()
			pivot:Set(self.pivotWorld.x, self.pivotWorld.y)
			
			-- Inverse transform: world → layer
			local m = LM.Matrix:new_local()
			moho.layer:GetFullTransform(moho.frame, m, moho.document)
			m:Invert()
			m:Transform(pivot)
			
			return pivot
		end
	end
	
	-- Fallback: calculate from bbox center
	local center = LM.Vector2:new_local()
	center.x = (bbox.fMin.x + bbox.fMax.x) * 0.5
	center.y = (bbox.fMin.y + bbox.fMax.y) * 0.5
	return center
end

function AE_TransformPicker:TestMousePoint(moho, mouseEvent)
	if (self.keyMovement) then
		return 0
	end

	local markerR = 4
	local pivotR = 6
	local bbox = self:LayerBounds(moho, moho.layer, moho.frame, mouseEvent.view)
	local v = LM.Vector2:new_local()
	local pt = LM.Point:new_local()
	local m = LM.Matrix:new_local()

	local selCount = moho.document:CountSelectedLayers()
	
	-- For multi-selection, work in world space
	if selCount > 1 then
		-- Test pivot gizmo first (in world space)
		local pivot = self:GetPivotPoint(moho, bbox)
		mouseEvent.view:Graphics():WorldToScreen(pivot, pt)
		if (math.abs(pt.x - mouseEvent.pt.x) < pivotR and math.abs(pt.y - mouseEvent.pt.y) < pivotR) then
			return 8 -- pivot drag mode
		end
		
		-- Convert mouse to world point for tests
		local worldPt = LM.Vector2:new_local()
		mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, worldPt)
		
		-- Test scale corners (in world coordinates)
		local corners = {
			{bbox.fMin.x, bbox.fMin.y},
			{bbox.fMin.x, bbox.fMax.y},
			{bbox.fMax.x, bbox.fMax.y},
			{bbox.fMax.x, bbox.fMin.y}
		}
		
		for _, corner in ipairs(corners) do
			v:Set(corner[1], corner[2])
			mouseEvent.view:Graphics():WorldToScreen(v, pt)
			if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
				return 2 -- uniform scale
			end
		end
		
		-- Edge handles (world coords)
		v:Set(bbox.fMin.x, (bbox.fMin.y + bbox.fMax.y) * 0.5)
		mouseEvent.view:Graphics():WorldToScreen(v, pt)
		if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
			return 3
		end
		v:Set(bbox.fMax.x, (bbox.fMin.y + bbox.fMax.y) * 0.5)
		mouseEvent.view:Graphics():WorldToScreen(v, pt)
		if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
			return 5
		end
		v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMin.y)
		mouseEvent.view:Graphics():WorldToScreen(v, pt)
		if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
			return 6
		end
		v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMax.y)
		mouseEvent.view:Graphics():WorldToScreen(v, pt)
		if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
			return 4
		end
		
		-- rotation/shear zone (use slightly smaller rotWidth and pad for multi-select)
		local rotWidth = math.max(bbox.fMax.x - bbox.fMin.x, bbox.fMax.y - bbox.fMin.y) * 0.08 -- smaller than single-layer 0.1
		local pad = math.max(bbox.fMax.x - bbox.fMin.x, bbox.fMax.y - bbox.fMin.y) * (self.SHEAR_PAD_FACTOR * 0.55) -- shrink pad for multi-select
		
		-- Shear zone (worldPt compared against world bbox)
		if not (worldPt.x < bbox.fMin.x - pad or worldPt.x > bbox.fMax.x + pad or worldPt.y < bbox.fMin.y - pad or worldPt.y > bbox.fMax.y + pad) then
			if (worldPt.x < bbox.fMin.x - rotWidth or worldPt.x > bbox.fMax.x + rotWidth or worldPt.y < bbox.fMin.y - rotWidth or worldPt.y > bbox.fMax.y + rotWidth) then
				return 7
			end
		end
		
		-- Rotation zone
		local checkRotPad = rotWidth
		if (worldPt.x < bbox.fMin.x - checkRotPad or worldPt.x > bbox.fMax.x + checkRotPad or worldPt.y < bbox.fMin.y - checkRotPad or worldPt.y > bbox.fMax.y + checkRotPad) then
			return 0
		end
		
		if (worldPt.x < bbox.fMin.x or worldPt.x > bbox.fMax.x or worldPt.y < bbox.fMin.y or worldPt.y > bbox.fMax.y) then
			return 1
		end
		
		return 0
	end

	-- Single layer - original behavior in local layer coordinates
	moho.layer:GetFullTransform(moho.frame, m, moho.document)
	
	-- Test pivot gizmo first (in layer space)
	local pivot = self:GetPivotPoint(moho, bbox)
	m:Transform(pivot)
	mouseEvent.view:Graphics():WorldToScreen(pivot, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < pivotR and math.abs(pt.y - mouseEvent.pt.y) < pivotR) then
		return 8
	end

	-- Corners (uniform scale)
	v:Set(bbox.fMin.x, bbox.fMin.y)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 2
	end
	v:Set(bbox.fMin.x, bbox.fMax.y)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 2
	end
	v:Set(bbox.fMax.x, bbox.fMax.y)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 2
	end
	v:Set(bbox.fMax.x, bbox.fMin.y)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 2
	end

	-- X scaling
	v:Set(bbox.fMin.x, (bbox.fMin.y + bbox.fMax.y) * 0.5)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 3
	end
	v:Set(bbox.fMax.x, (bbox.fMin.y + bbox.fMax.y) * 0.5)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 5
	end
	
	-- Y scaling
	v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMin.y)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 6
	end
	v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMax.y)
	m:Transform(v)
	mouseEvent.view:Graphics():WorldToScreen(v, pt)
	if (math.abs(pt.x - mouseEvent.pt.x) < markerR and math.abs(pt.y - mouseEvent.pt.y) < markerR) then
		return 4
	end

	-- single-layer rotWidth/pad (unchanged)
	local rotWidth = bbox.fMax.x - bbox.fMin.x
	if (bbox.fMax.y - bbox.fMin.y > rotWidth) then
		rotWidth = bbox.fMax.y - bbox.fMin.y
	end
	rotWidth = rotWidth * 0.1

	local pad = math.max(bbox.fMax.x - bbox.fMin.x, bbox.fMax.y - bbox.fMin.y) * self.SHEAR_PAD_FACTOR

	if not (mouseEvent.vec.x < bbox.fMin.x - pad or mouseEvent.vec.x > bbox.fMax.x + pad or mouseEvent.vec.y < bbox.fMin.y - pad or mouseEvent.vec.y > bbox.fMax.y + pad) then
		if (mouseEvent.vec.x < bbox.fMin.x - rotWidth or mouseEvent.vec.x > bbox.fMax.x + rotWidth or mouseEvent.vec.y < bbox.fMin.y - rotWidth or mouseEvent.vec.y > bbox.fMax.y + rotWidth) then
			return 7
		end
	end

	local checkRotPad = rotWidth
	if (mouseEvent.vec.x < bbox.fMin.x - checkRotPad or mouseEvent.vec.x > bbox.fMax.x + checkRotPad or mouseEvent.vec.y < bbox.fMin.y - checkRotPad or mouseEvent.vec.y > bbox.fMax.y + checkRotPad) then
		return 0
	end
	
	if (mouseEvent.vec.x < bbox.fMin.x or mouseEvent.vec.x > bbox.fMax.x or mouseEvent.vec.y < bbox.fMin.y or mouseEvent.vec.y > bbox.fMax.y) then
		return 1
	end

	return 0
end


--***
function AE_TransformPicker:CopyBBox(bbox)
	if not bbox then return nil end
	local copy = {
		fMin = LM.Vector3:new_local(),
		fMax = LM.Vector3:new_local()
	}
	copy.fMin:Set(bbox.fMin.x, bbox.fMin.y, bbox.fMin.z or 0)
	copy.fMax:Set(bbox.fMax.x, bbox.fMax.y, bbox.fMax.z or 0)
	return copy
end

---***

--
function AE_TransformPicker:OnMouseMoved(moho, mouseEvent)
	-- If not dragging, just update cursor based on hover test
	if (not self.dragging) then
		local mode = self:TestMousePoint(moho, mouseEvent)

		if (mode == 0) then
			mouseEvent.view:SetCursor(MOHO.moveCursor)
		elseif (mode == 1) then
			mouseEvent.view:SetCursor(MOHO.rotateCursor)
		elseif (mode == 7) then
			-- shear hover: make it distinct from rotate
			mouseEvent.view:SetCursor(MOHO.scaleCursor)
		elseif (mode == 8) then
			-- pivot hover: use move cursor (or pick another cursor if you prefer)
			mouseEvent.view:SetCursor(MOHO.moveCursor)
		else
			mouseEvent.view:SetCursor(MOHO.scaleCursor)
		end

		mouseEvent.view:DrawMe()
		return
	end

	-- While dragging, dispatch to the appropriate handler
	if (self.mode == 0) then
		self:OnMouseMoved_T(moho, mouseEvent)
	elseif (self.mode == 1) then
		self:OnMouseMoved_R(moho, mouseEvent)
	elseif (self.mode == 7) then
		mouseEvent.view:SetCursor(MOHO.scaleCursor)
		self:OnMouseMoved_Shear(moho, mouseEvent)
	elseif (self.mode == 8) then
		self:OnMouseMoved_Pivot(moho, mouseEvent)
	else
		-- modes 2..6 are scale variants
		self:OnMouseMoved_S(moho, mouseEvent)
	end
end

--
-- Utility: stub pivot hit test (replace with your real test)
function AE_TransformPicker:IsPivotHit(mouseEvent)
    -- This is a simple placeholder. In your original script you check distance to pivot handle.
    -- Here we just return false so it won't accidentally capture clicks.
    -- Replace this with your pivot hit test, e.g. distance to screen-projected pivot point < threshold.
    return false
end
-- **************************************************
-- Mouse Event Handlers
-- **************************************************
function AE_TransformPicker:OnMouseDown(moho, mouseEvent)
    if self:IsPivotHit(mouseEvent) then
        -- mark pivot-drag mode in your tool state if needed
        self.draggingPivot = true
        self:StartPivotDrag(moho, mouseEvent)
        return true
    end

	-- Calculate unified bounds FIRST
	self.selCount = moho.document:CountSelectedLayers()
	if self.selCount > 1 then
		self.unifiedBBox = self:CalculateUnifiedBounds(moho, moho.frame, mouseEvent.view)
	else
		self.unifiedBBox = nil
	end
	
	-- NOW calculate pivot (after bbox exists!)
	local bbox
	if self.selCount > 1 and self.unifiedBBox then
		bbox = self.unifiedBBox
	elseif moho.layer then
		bbox = self:LayerBounds(moho, moho.layer, moho.frame, mouseEvent.view)
	end
	
	if bbox then
		self.pivotWorldStart = self:GetPivotWorld(moho, mouseEvent.view)
		-- This pivot is now locked for the entire drag operation
		self:DebugPrint("Pivot locked at: (" .. self.pivotWorldStart.x .. ", " .. self.pivotWorldStart.y .. ")")
	end

	-- Determine hit mode
	local mode = self:TestMousePoint(moho, mouseEvent)

	-- Selection logic
	if mode == 0 and not self.dragging and not mouseEvent.ctrlKey then
		local layer = mouseEvent.view:PickGlobalLayer(mouseEvent.pt)
		if layer == nil then return end
		if not self:IsLayerValid(moho, layer) then layer = nil end

		if layer == nil or mouseEvent.altKey then
			local layerCollection = {}
			local maxLayerNumber = -1
			for n, nextLayer in self:IterateAllLayers(moho) do
				if mouseEvent.altKey and nextLayer == moho.layer then 
					maxLayerNumber = #layerCollection + 1 
				end
				if self:IsLayerValid(moho, nextLayer) then 
					table.insert(layerCollection, nextLayer) 
				end
			end
			if maxLayerNumber <= 1 then maxLayerNumber = #layerCollection end
			local counter = maxLayerNumber-1
			while counter ~= maxLayerNumber do
				local nextLayer = layerCollection[counter]
				if self:IsLayerPicked(moho, nextLayer, mouseEvent) then
					layer = nextLayer
					break
				end
				counter = counter - 1
				if counter <= 0 then counter = #layerCollection end
			end
		end

		if (layer ~= nil and layer ~= moho.layer) then
			if (not mouseEvent.shiftKey and not mouseEvent.ctrlKey) then 
				moho.document:ClearSecondarySelection()	
				moho:SetSelLayer(layer)
				self.pivotWorld = nil  -- RESET PIVOT when changing selection
			else
				if mouseEvent.ctrlKey and layer:SecondarySelection() then
				else moho:SetSelLayer(layer, true) end
			end
			moho:ShowLayerInLayersPalette(layer)
			-- Recalculate unified bbox after selection change
			self.selCount = moho.document:CountSelectedLayers()
			if self.selCount > 1 then
				self.unifiedBBox = self:CalculateUnifiedBounds(moho, moho.frame, mouseEvent.view)
			else
				self.unifiedBBox = nil
			end
			mouseEvent.view:DrawMe()
			moho:UpdateUI()
			return
		end
	end

	-- Begin transform
	self.dragging = true
	self.mode = mode
	self.dragPath = false
	self.depthShift = false

	moho.document:PrepMultiUndo(true)
	moho.document:SetDirty()
	self.when = -10000

	-- LOCK the active bounding box and primary layer for the whole drag
	local startBBox = nil
	if self.selCount > 1 and self.unifiedBBox then
		startBBox = self.unifiedBBox
	elseif moho.layer then
		startBBox = self:LayerBounds(moho, moho.layer, moho.frame, mouseEvent.view)
	end
	if startBBox then
		self.activeBBox = { fMin = LM.Vector3:new_local(), fMax = LM.Vector3:new_local() }
		self.activeBBox.fMin:Set(startBBox.fMin.x, startBBox.fMin.y, startBBox.fMin.z or 0)
		self.activeBBox.fMax:Set(startBBox.fMax.x, startBBox.fMax.y, startBBox.fMax.z or 0)
	else
		self.activeBBox = nil
	end
	self.activePrimary = moho.layer

	-- Pivot drag
	if (self.mode == 8) then
		self:StartPivotDrag(moho, mouseEvent)
		if self.selCount > 1 then
			mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, self.lastVec)
		else
			moho.layer:GetFullTransform(moho.frame, self.matrix, moho.document)
			self.lastVec:Set(mouseEvent.view:Point2Vec(mouseEvent.pt, self.matrix))
		end
		mouseEvent.view:DrawMe()
		return
	end

	-- Shear: collect starting shear values (store plain tables)
	if (self.mode == 7) then
		self.layerSkews = {}
		for i = 0, self.selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			if layer and layer.fShear then
				-- prefer direct .value when available to capture current channel default
				if layer.fShear.value then
					table.insert(self.layerSkews, {x = layer.fShear.value.x, y = layer.fShear.value.y})
				else
					local currentFrame = moho.frame + layer:TotalTimingOffset()
					local skewVal = LM.Vector2:new_local()
					layer.fShear:GetValue(currentFrame, skewVal)
					table.insert(self.layerSkews, {x = skewVal.x, y = skewVal.y})
				end
			else
				table.insert(self.layerSkews, {x = 0, y = 0})
			end
			if (not layer:IsAncestorSelected()) and layer.fShear then
				layer.fShear:AddKey(moho.frame + layer:TotalTimingOffset())
			end
		end

		self.shearAxisLocked = false
		self.shearAxis = "both"
		self.shearDragStart:Set(mouseEvent.pt.x, mouseEvent.pt.y)

		-- init lastVec consistent with drag coordinate space
		if self.selCount > 1 then
			mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, self.lastVec)
		else
			moho.layer:GetFullTransform(moho.frame, self.matrix, moho.document)
			self.lastVec:Set(mouseEvent.view:Point2Vec(mouseEvent.pt, self.matrix))
		end

		mouseEvent.view:DrawMe()
		return
	end

	-- Translate / Rotate / Scale: set up per-layer start values
	if (self.mode == 0) then -- translate
		self.startVal = {}
		for i = 0, self.selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local startVal = LM.Vector3:new_local()
			startVal:Set(layer.fTranslation.value)
			table.insert(self.startVal, startVal)
			if (not layer:IsAncestorSelected()) then
				layer.fTranslation:AddKey(moho.frame + layer:TotalTimingOffset())
			end
		end
		if (mouseEvent.altKey and mouseEvent.shiftKey) then
			self.depthShift = true
			self.startScale = LM.Vector3:new_local()
			self.startScale:Set(moho.layer.fScale.value)
			self.layerScales = {}
			for i = 0, self.selCount - 1 do
				local layer = moho.document:GetSelectedLayer(i)
				local layerScale = LM.Vector3:new_local()
				layerScale:Set(layer.fScale.value)
				table.insert(self.layerScales, layerScale)
			end
		end
	elseif (self.mode == 1) then -- rotate
		self.startAngle = moho.layer.fRotationZ.value
		self.originalAngle = moho.layer.fRotationZ.value
		self.layerAngles = {}
		self.layerTrans = {}
		for i = 0, self.selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			table.insert(self.layerAngles, layer.fRotationZ.value)
			local t0 = LM.Vector3:new_local()
			t0:Set(layer.fTranslation.value)
			table.insert(self.layerTrans, t0)
			if (not layer:IsAncestorSelected()) then
				layer.fRotationZ:AddKey(moho.frame + layer:TotalTimingOffset())
				layer.fTranslation:AddKey(moho.frame + layer:TotalTimingOffset())
			end
		end
		-- store start mouse in WORLD for pivot-based rotation (total delta)
		self.rotStartWorld = LM.Vector2:new_local()
		mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.startPt, self.rotStartWorld)
	else -- scale
		self.startScale = LM.Vector3:new_local()
		self.startScale:Set(moho.layer.fScale.value)
		self.layerScales = {}
		self.layerTrans = {}
		for i = 0, self.selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local layerScale = LM.Vector3:new_local()
			layerScale:Set(layer.fScale.value)
			table.insert(self.layerScales, layerScale)
			local t0 = LM.Vector3:new_local()
			t0:Set(layer.fTranslation.value)
			table.insert(self.layerTrans, t0)
			if (not layer:IsAncestorSelected()) then
				layer.fScale:AddKey(moho.frame + layer:TotalTimingOffset())
				layer.fTranslation:AddKey(moho.frame + layer:TotalTimingOffset())
			end
		end
		-- store start mouse in WORLD for pivot-based scaling (total delta)
		self.scaleStartWorld = LM.Vector2:new_local()
		mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.startPt, self.scaleStartWorld)
	end

	-- store initial click vector in correct space
	if self.selCount > 1 then
		mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, self.lastVec)
	else
		moho.layer:GetFullTransform(moho.frame, self.matrix, moho.document)
		self.lastVec:Set(mouseEvent.view:Point2Vec(mouseEvent.pt, self.matrix))
	end

	mouseEvent.view:DrawMe()
end
--- *******
--- Apply Pivot
--***
function AE_TransformPicker:GetPivotWorld(moho, view)
	-- KEY FIX: If we have a stored pivot, use it!
	if self.pivotWorld then
		return self.pivotWorld
	end
	
	-- Otherwise, calculate default pivot at bbox center
	local bbox = nil
	if self.selCount > 1 and self.unifiedBBox then
		bbox = self.unifiedBBox
		-- For multi-select, bbox is already in world space
		local pivotW = LM.Vector2:new_local()
		pivotW.x = (bbox.fMin.x + bbox.fMax.x) * 0.5
		pivotW.y = (bbox.fMin.y + bbox.fMax.y) * 0.5
		return pivotW
	end
	
	-- Single layer: get layer-local bbox, then transform to world
	if moho.layer then
		local frame = moho.frame
		bbox = moho.layer:Bounds(frame)
		
		-- If bounds is empty/invalid, use origin
		if (bbox.fMin.x > bbox.fMax.x or bbox.fMin.y > bbox.fMax.y) then
			local origin = moho.layer:Origin()
			bbox.fMin:Set(origin.x - 0.5, origin.y - 0.5, 0.0)
			bbox.fMax:Set(origin.x + 0.5, origin.y + 0.5, 0.0)
		end
		
		-- Center in layer-local space
		local center = LM.Vector2:new_local()
		center.x = (bbox.fMin.x + bbox.fMax.x) * 0.5
		center.y = (bbox.fMin.y + bbox.fMax.y) * 0.5
		
		-- Transform to world space
		local m = LM.Matrix:new_local()
		moho.layer:GetFullTransform(frame, m, moho.document)
		m:Transform(center)
		
		return center
	end
	
	-- Fallback
	return LM.Vector2:new_local(0, 0)
end
	
function AE_TransformPicker:RotateLayerAroundPivotInteractive(layer, pivotW, dAngle, moho)
		local frame = moho.frame + layer:TotalTimingOffset()
	
		-- World → Local
		local layerMatrix = LM.Matrix:new_local()
		layer:GetFullTransform(frame, layerMatrix, moho.document)
	
		local inv = LM.Matrix:new_local()
		layerMatrix:Invert(inv)
	
		local pivotL = LM.Vector2:new_local(pivotW.x, pivotW.y)
		inv:Transform(pivotL)
	
		-- Current state
		local curAngle = layer.fRotationZ:GetValue(frame)
		local curTrans = layer.fTranslation:GetValue(frame)
	
		local rad = math.rad(dAngle)
		local cosA = math.cos(rad)
		local sinA = math.sin(rad)
	
		-- displacement so pivot stays fixed
		local dx = pivotL.x - (pivotL.x * cosA - pivotL.y * sinA)
		local dy = pivotL.y - (pivotL.x * sinA + pivotL.y * cosA)
	
		layer.fRotationZ:SetValue(frame, curAngle + dAngle)
		layer.fTranslation:SetValue(
			frame,
			LM.Vector2:new_local(curTrans.x + dx, curTrans.y + dy)
		)
	end
	
	function AE_TransformPicker:ScaleLayerAroundPivotInteractive(layer, pivotW, scaleRatio, moho)
		local frame = moho.frame + layer:TotalTimingOffset()
	
		local layerMatrix = LM.Matrix:new_local()
		layer:GetFullTransform(frame, layerMatrix, moho.document)
	
		local inv = LM.Matrix:new_local()
		layerMatrix:Invert(inv)
	
		local pivotL = LM.Vector2:new_local(pivotW.x, pivotW.y)
		inv:Transform(pivotL)
	
		local curScale = layer.fScale:GetValue(frame)
		local curTrans = layer.fTranslation:GetValue(frame)
	
		local dx = pivotL.x * (1 - scaleRatio)
		local dy = pivotL.y * (1 - scaleRatio)
	
		layer.fScale:SetValue(
			frame,
			LM.Vector2:new_local(curScale.x * scaleRatio, curScale.y * scaleRatio)
		)
		layer.fTranslation:SetValue(
			frame,
			LM.Vector2:new_local(curTrans.x + dx, curTrans.y + dy)
		)
	end
	
-- Rotate all selected layers around the pivot
function AE_TransformPicker:RotateSelectionAroundPivotInteractive(dAngle, moho, frame, finalize)
	local pivotWorld = self:GetPivotWorld(moho)
	for i = 0, self.selCount - 1 do
		local layer = moho.document:GetSelectedLayer(i)
		self:RotateLayerAroundPivotInteractive(layer, pivotWorld, dAngle, moho, frame, finalize)
	end
end

-- Scale all selected layers around the pivot (sx,sy are factors)
function AE_TransformPicker:ScaleSelectionAroundPivotInteractive(sx, sy, moho, frame, finalize)
	local pivotWorld = self:GetPivotWorld(moho)
	for i = 0, self.selCount - 1 do
		local layer = moho.document:GetSelectedLayer(i)
		self:ScaleLayerAroundPivotInteractive(layer, pivotWorld, sx, sy, moho, frame, finalize)
	end
end


-- **************************************************
-- Pivot Movement
-- **************************************************
-- Helper constructors (safe)
local function newVec(x, y)
    local v = LM.Vector2:new_local()
    if x and y then v:Set(x, y) end
    return v
end

-- START PIVOT DRAG: call this from your OnMouseDown pivot branch
function AE_TransformPicker:StartPivotDrag(moho, mouseEvent)
    if not self.lastVec then self.lastVec = LM.Vector2:new_local() end

    local selCount = moho.document:CountSelectedLayers()
    if selCount > 1 then
        -- World space
        mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, self.lastVec)
    else
        -- Single layer: store layer-local point
        if moho.layer then
            local m = LM.Matrix:new_local()
            moho.layer:GetFullTransform(moho.frame, m, moho.document)
            self.lastVec:Set(mouseEvent.view:Point2Vec(mouseEvent.pt, m))
        else
            mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, self.lastVec)
        end
    end

    if not self.pivotWorld then self.pivotWorld = LM.Vector2:new_local(0,0) end
    if not self._lastNonZeroWorldDelta then self._lastNonZeroWorldDelta = LM.Vector2:new_local(0,0) end

    if AE_TransformPicker.debugEnabled then
        print(string.format("StartPivotDrag lastVec=(%.3f,%.3f) pivotWorld=(%.3f,%.3f)",
            self.lastVec.x, self.lastVec.y, self.pivotWorld.x, self.pivotWorld.y))
    end
end

-- **************************************************
-- Pivot Movement (fixed)
-- **************************************************

function AE_TransformPicker:OnMouseMoved_Pivot(moho, mouseEvent)
    -- safety
    if not self.pivotWorld then self.pivotWorld = newVec(0,0) end
    if not self.lastVec then
        self:StartPivotDrag(moho, mouseEvent)
    end
    if not self._lastNonZeroWorldDelta then self._lastNonZeroWorldDelta = newVec(0,0) end

    local selCount = moho.document:CountSelectedLayers()

    if selCount > 1 then
        -- Multi-select: operate in world coords
        local nextWorld = newVec()
        mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, nextWorld)

        local worldDelta = newVec(nextWorld.x - self.lastVec.x, nextWorld.y - self.lastVec.y)

        -- Edge-extrapolation when OS cursor pinned (zero delta)
        if math.abs(worldDelta.x) < 1e-9 and math.abs(worldDelta.y) < 1e-9 then
            worldDelta:Set(self._lastNonZeroWorldDelta.x, self._lastNonZeroWorldDelta.y)
        else
            self._lastNonZeroWorldDelta:Set(worldDelta.x, worldDelta.y)
        end

        self.pivotWorld.x = self.pivotWorld.x + worldDelta.x
        self.pivotWorld.y = self.pivotWorld.y + worldDelta.y

        self.lastVec:Set(nextWorld) -- update in world space

        if AE_TransformPicker.debugEnabled then
            print(string.format("OnMouseMoved_Pivot MULTI worldDelta=(%.3f,%.3f) pivotWorld=(%.3f,%.3f)",
                worldDelta.x, worldDelta.y, self.pivotWorld.x, self.pivotWorld.y))
        end

    else
        -- Single-layer: convert layer-local -> world by transforming points then subtracting
        if moho.layer then
            local m = LM.Matrix:new_local()
            moho.layer:GetFullTransform(moho.frame, m, moho.document)

            local nextLocal = newVec()
            nextLocal:Set(mouseEvent.view:Point2Vec(mouseEvent.pt, m))

            -- world points for last and next (transform points, not deltas)
            local worldLast = newVec(self.lastVec.x, self.lastVec.y)
            local worldNext = newVec(nextLocal.x, nextLocal.y)
            m:Transform(worldLast)
            m:Transform(worldNext)

            local worldDelta = newVec(worldNext.x - worldLast.x, worldNext.y - worldLast.y)

            if math.abs(worldDelta.x) < 1e-9 and math.abs(worldDelta.y) < 1e-9 then
                worldDelta:Set(self._lastNonZeroWorldDelta.x, self._lastNonZeroWorldDelta.y)
            else
                self._lastNonZeroWorldDelta:Set(worldDelta.x, worldDelta.y)
            end

            self.pivotWorld.x = self.pivotWorld.x + worldDelta.x
            self.pivotWorld.y = self.pivotWorld.y + worldDelta.y

            -- update lastVec in layer-local space
            self.lastVec:Set(nextLocal)

            if AE_TransformPicker.debugEnabled then
                print(string.format("OnMouseMoved_Pivot SINGLE worldDelta=(%.3f,%.3f) pivotWorld=(%.3f,%.3f)",
                    worldDelta.x, worldDelta.y, self.pivotWorld.x, self.pivotWorld.y))
            end
        else
            -- fallback: world
            local nextWorld = newVec()
            mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, nextWorld)

            local worldDelta = newVec(nextWorld.x - self.lastVec.x, nextWorld.y - self.lastVec.y)
            if math.abs(worldDelta.x) < 1e-9 and math.abs(worldDelta.y) < 1e-9 then
                worldDelta:Set(self._lastNonZeroWorldDelta.x, self._lastNonZeroWorldDelta.y)
            else
                self._lastNonZeroWorldDelta:Set(worldDelta.x, worldDelta.y)
            end

            self.pivotWorld.x = self.pivotWorld.x + worldDelta.x
            self.pivotWorld.y = self.pivotWorld.y + worldDelta.y

            self.lastVec:Set(nextWorld)

            if AE_TransformPicker.debugEnabled then
                print(string.format("OnMouseMoved_Pivot FALLBACK worldDelta=(%.3f,%.3f) pivotWorld=(%.3f,%.3f)",
                    worldDelta.x, worldDelta.y, self.pivotWorld.x, self.pivotWorld.y))
            end
        end
    end

    -- request redraw
    mouseEvent.view:DrawMe()
end

-- **************************************************
-- Move
-- **************************************************
-- Move (T)
-- **************************************************

function AE_TransformPicker:OnMouseMoved_T(moho, mouseEvent)
	local frame = self.when
	if (frame <= -10000) then
		frame = moho.frame
	end

	if (not moho.layer:IsImmuneToCamera()) then
		local v1 = LM.Vector3:new_local()
		local v2 = LM.Vector3:new_local()
		local vec = LM.Vector3:new_local()
		local origin = LM.Vector3:new_local()
		local m = LM.Matrix:new_local()

		for i = 0, self.selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			
			if (not layer:IsAncestorSelected()) then
				local tempO = moho.layer:Origin()
				origin:Set(tempO.x, tempO.y, 0)
				moho.layer:GetFullTransform(moho.frame, m, moho.document)
				m:Transform(origin)

				m:Identity()
				if (layer:Parent()) then
					layer:Parent():GetFullTransform(moho.frame, m, moho.document)
				elseif (moho.document:IsOutsideViewEnabled()) then
					moho.document:GetOutsideViewMatrix(m)
				else
					moho.document:GetCameraMatrix(moho.frame, m)
				end
				if (layer:LayerParentBone() ~= -1 and layer:Parent() and layer:Parent():IsBoneType()) then
					local parentM = LM.Matrix:new_local()
					layer:GetParentBoneTransform(moho.frame, parentM, moho.document)
					m:Multiply(parentM)
				end
				m:Invert()
				mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.startPt, v1)
				mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, v2)

				if (not mouseEvent.altKey) then
					v1.z = origin.z
					v2.z = origin.z
				end

				vec.x = v2.x - v1.x
				vec.y = v2.y - v1.y
	
				if (mouseEvent.altKey) then
					v2.z = v1.z - (v2.y - v1.y) * 0.25
					v2.x = 0.0
					v1.x = 0.0
					v2.y = 0.0
					v1.y = 0.0
				else
					if (mouseEvent.shiftKey) then
						if (math.abs(vec.x) > math.abs(vec.y)) then
							v2.y = v1.y
						else
							v2.x = v1.x
						end
					end
				end

				if (mouseEvent.altKey) then
					v1.z = v1.z - 0.885
					v2.z = v2.z - 0.885
				end

				m:Transform(v1)
				m:Transform(v2)

				if (self.depthShift) then
					local layerFrame = frame + layer:TotalTimingOffset()
					vec = v2 - v1
					local distance = vec:Mag()
					local layerM = LM.Matrix:new_local()
					local parentM = LM.Matrix:new_local()
					layer.fTranslation:SetValue(layerFrame, self.startVal[i + 1])
					layer:GetFullTransform(frame, layerM, nil)
					if (layer:Parent()) then
						layer:Parent():GetFullTransform(frame, parentM, nil)
					end
					local origin2D = layer:Origin()
					local origin = LM.Vector3:new_local()
					origin:Set(origin2D.x, origin2D.y, 0)
					layerM:Transform(origin)
					vec = origin - moho.document.fCameraTrack.value
					vec:NormMe()
					if (v2.z > v1.z) then
						distance = -distance
					end
					vec = origin + vec * distance
					parentM:Invert()
					parentM:Transform(origin)
					parentM:Transform(vec)
					layer.fTranslation:SetValue(layerFrame, self.startVal[i + 1] + vec - origin)
				else
					vec = self.startVal[i + 1] + v2 - v1
					layer.fTranslation:SetValue(frame + layer:TotalTimingOffset(), vec)
				end
			end
		end
	else
		for i = 0, self.selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			if (not layer:IsAncestorSelected()) then
				layer.fTranslation:SetValue(frame + layer:TotalTimingOffset(), self.startVal[i + 1])

				local layerM = LM.Matrix:new_local()
				local tempLayer = MOHO.MohoLayer:new_local()
				tempLayer.fTranslation:SetValue(0, layer.fTranslation.value)

				if (layer:Parent()) then
					local parentM = LM.Matrix:new_local()
					tempLayer:GetFullTransform(moho.frame, layerM, nil)
					layer:Parent():GetFullTransform(moho.frame, parentM, moho.document)
					layerM:Multiply(parentM)
					if (layer:LayerParentBone() ~= -1 and layer:Parent():IsBoneType()) then
						layer:GetParentBoneTransform(moho.frame, parentM, moho.document)
						layerM:Multiply(parentM)
					end
				elseif (layer:IsImmuneToCamera()) then
					tempLayer:GetFullTransform(moho.frame, layerM, nil)
				else
					tempLayer:GetFullTransform(moho.frame, layerM, moho.document)
				end
				self.startVec = mouseEvent.view:Point2Vec(mouseEvent.startPt, layerM)
				self.nextVec = mouseEvent.view:Point2Vec(mouseEvent.pt, layerM)
	
				local vec = LM.Vector3:new_local()

				if (mouseEvent.altKey) then
					mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.startPt, self.startVec)
					mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, self.nextVec)
					vec:Set(self.startVal[i + 1])
					vec.z = self.startVal[i + 1].z - (self.nextVec.y - self.startVec.y)
					layer.fTranslation:SetValue(frame + layer:TotalTimingOffset(), vec)
	
					if (layer:Parent()) then
						layer:Parent():DepthSort(moho.document)
					end
				else
					vec.x = self.nextVec.x - self.startVec.x
					vec.y = self.nextVec.y - self.startVec.y
	
					if (mouseEvent.shiftKey) then
						if (math.abs(vec.x) > math.abs(vec.y)) then
							vec.y = 0
						else
							vec.x = 0
						end
					end

					vec = vec + self.startVal[i + 1]
					layer.fTranslation:SetValue(frame + layer:TotalTimingOffset(), vec)
				end
			end
		end
	end

	if (frame ~= moho.frame) then
		moho:SetCurFrame(moho.frame)
	end

	moho.document:DepthSort()
	mouseEvent.view:DrawMe()
end

-- **************************************************
-- Scale (S)
-- **************************************************

function AE_TransformPicker:OnMouseMoved_S(moho, mouseEvent)
	local pivotWorld = self.pivotWorldStart or self:GetPivotWorld(moho, mouseEvent.view)
	self:DebugPrint("Scaling around pivot: (" .. pivotWorld.x .. ", " .. pivotWorld.y .. ")")
	-- Use draggable pivot (in world space) as the center of scaling for
	-- both single-layer and multi-layer selection.
	local frame = self.when
	if (frame <= -10000) then
		frame = moho.frame
	end

	-- Work in WORLD coordinates for the mouse so that the same pivot can
	-- drive all selected layers consistently.
	local startWorld = LM.Vector2:new_local()
	local nextWorld  = LM.Vector2:new_local()
	mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.startPt, startWorld)
	mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, nextWorld)

	local v1 = startWorld - pivotWorld
	local v2 = nextWorld  - pivotWorld
	-- guard against zero-length v1
	if v1:Mag() < 1e-6 then
		v1.x = v1.x + 1e-6
		v1.y = v1.y + 1e-6
	end

	local scaling = LM.Vector3:new_local()
	scaling:Set(v2.x / v1.x, v2.y / v1.y, 1)

	if (self.mode == 3 or self.mode == 5) then
		-- horizontal edge handles => X scale
		scaling.y = 1
		if (mouseEvent.shiftKey) then
			scaling.y = 1 / scaling.x
		end
	elseif (self.mode == 4 or self.mode == 6) then
		-- vertical edge handles => Y scale
		scaling.x = 1
		if (mouseEvent.shiftKey) then
			scaling.x = 1 / scaling.y
		end
	elseif (self.mode == 2) then
		-- corner handles => uniform scale (optionally unconstrained with shift)
		scaling.z = (scaling.x + scaling.y) / 2
		if (not mouseEvent.shiftKey) then
			scaling.x = scaling.z
			scaling.y = scaling.z
		end
	else
		-- fallback: radial scaling around pivot
		scaling.z = v2:Mag() / v1:Mag()
		scaling.x = scaling.z
		scaling.y = scaling.z
	end

	-- Apply scale around the shared pivot by adjusting BOTH scale and translation.
	-- Do this from cached start-of-drag values to avoid jump/drift.
	local pivot3 = LM.Vector3:new_local()
	pivot3:Set(pivotWorld.x, pivotWorld.y, 0)

	for i = 0, self.selCount - 1 do
		local layer = moho.document:GetSelectedLayer(i)
		if (not layer:IsAncestorSelected()) then
			local t = frame + layer:TotalTimingOffset()

			-- compute pivot in this layer's parent space
			local parentM = LM.Matrix:new_local()
			if layer:Parent() then
				layer:Parent():GetFullTransform(frame, parentM, moho.document)
			elseif (moho.document:IsOutsideViewEnabled()) then
				moho.document:GetOutsideViewMatrix(parentM)
			else
				moho.document:GetCameraMatrix(frame, parentM)
			end
			if (layer:LayerParentBone() ~= -1 and layer:Parent() and layer:Parent():IsBoneType()) then
				local boneM = LM.Matrix:new_local()
				layer:GetParentBoneTransform(frame, boneM, moho.document)
				parentM:Multiply(boneM)
			end
			parentM:Invert()

			local pivotParent = LM.Vector3:new_local()
			pivotParent:Set(pivot3)
			parentM:Transform(pivotParent)

			-- start translation in parent space (cached)
			local t0 = self.layerTrans and self.layerTrans[i + 1] or layer.fTranslation.value

			-- translate origin around pivot by scaling in parent space
			local newTrans = LM.Vector3:new_local()
			newTrans:Set(
				pivotParent.x + (t0.x - pivotParent.x) * scaling.x,
				pivotParent.y + (t0.y - pivotParent.y) * scaling.y,
				t0.z
			)
			layer.fTranslation:SetValue(t, newTrans)

			-- scale from cached scale
			local s0 = self.layerScales and self.layerScales[i + 1] or layer.fScale.value
			local newScale = LM.Vector3:new_local()
			newScale:Set(s0.x * scaling.x, s0.y * scaling.y, s0.z)
			layer.fScale:SetValue(t, newScale)
		end
	end

	moho.document:DepthSort()
	mouseEvent.view:DrawMe()
end


-- **************************************************
-- Rotate (R)
-- **************************************************
function AE_TransformPicker:OnMouseMoved_R(moho, mouseEvent)
		-- Use the LOCKED pivot from mouse-down
		local pivotWorld = self.pivotWorldStart
		if not pivotWorld then
			self:DebugPrint("ERROR: pivotWorldStart is nil in rotate!")
			return
		end
		self:DebugPrint("Rotating around pivot: (" .. pivotWorld.x .. ", " .. pivotWorld.y .. ")")
	-- Total-delta rotation around frozen pivot in WORLD space,
	-- then apply by adjusting both rotation and translation from cached starts.
	local frame = self.when
	if (frame <= -10000) then frame = moho.frame end


	local startWorld = self.rotStartWorld
	if not startWorld then
		startWorld = LM.Vector2:new_local()
		mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.startPt, startWorld)
	end

	local nowWorld = LM.Vector2:new_local()
	mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, nowWorld)

	local v1 = startWorld - pivotWorld
	local v2 = nowWorld   - pivotWorld
	if v1:Mag() < 1e-6 or v2:Mag() < 1e-6 then
		return
	end

	local dAngle = math.atan2(v2.y, v2.x) - math.atan2(v1.y, v1.x)

	-- Respect flip flags like the original implementation (use primary as reference)
	local flipH = moho.layer.fFlipH.value
	local flipV = moho.layer.fFlipV.value
	if ((flipH and not flipV) or (flipV and not flipH)) then
		dAngle = -dAngle
	end

	-- Snap when Shift is held
	if (mouseEvent.shiftKey) then
		local snap = math.pi / 4
		dAngle = LM.Round(dAngle / snap) * snap
	end

	-- apply to each selected layer from cached starts
	local pivot3 = LM.Vector3:new_local()
	pivot3:Set(pivotWorld.x, pivotWorld.y, 0)

	local c = math.cos(dAngle)
	local s = math.sin(dAngle)

	for i = 0, self.selCount - 1 do
		local layer = moho.document:GetSelectedLayer(i)
		if (not layer:IsAncestorSelected()) then
			local t = frame + layer:TotalTimingOffset()

			-- parent matrix to convert pivot world -> parent space
			local parentM = LM.Matrix:new_local()
			if layer:Parent() then
				layer:Parent():GetFullTransform(frame, parentM, moho.document)
			elseif (moho.document:IsOutsideViewEnabled()) then
				moho.document:GetOutsideViewMatrix(parentM)
			else
				moho.document:GetCameraMatrix(frame, parentM)
			end
			if (layer:LayerParentBone() ~= -1 and layer:Parent() and layer:Parent():IsBoneType()) then
				local boneM = LM.Matrix:new_local()
				layer:GetParentBoneTransform(frame, boneM, moho.document)
				parentM:Multiply(boneM)
			end
			parentM:Invert()

			local pivotParent = LM.Vector3:new_local()
			pivotParent:Set(pivot3)
			parentM:Transform(pivotParent)

			-- cached start translation in parent space
			local t0 = self.layerTrans and self.layerTrans[i + 1] or layer.fTranslation.value
			local relX = t0.x - pivotParent.x
			local relY = t0.y - pivotParent.y
			local newTrans = LM.Vector3:new_local()
			newTrans:Set(
				pivotParent.x + relX * c - relY * s,
				pivotParent.y + relX * s + relY * c,
				t0.z
			)
			layer.fTranslation:SetValue(t, newTrans)

			local a0 = (self.layerAngles and self.layerAngles[i + 1]) or layer.fRotationZ.value
			layer.fRotationZ:SetValue(t, a0 + dAngle)
		end
	end

	moho.document:DepthSort()
	mouseEvent.view:DrawMe()
end

-- **************************************************
-- Shear interactive drag
-- **************************************************

function AE_TransformPicker:OnMouseMoved_Shear(moho, mouseEvent)
	local frame = self.when
	if (frame <= -10000) then frame = moho.frame end

	-- axis-lock detection (unchanged)
	local dragDeltaX = mouseEvent.pt.x - self.shearDragStart.x
	local dragDeltaY = mouseEvent.pt.y - self.shearDragStart.y
	local totalDrag = math.sqrt(dragDeltaX * dragDeltaX + dragDeltaY * dragDeltaY)

	if not self.shearAxisLocked and totalDrag > self.SHEAR_DRAG_THRESHOLD then
		if math.abs(dragDeltaX) > math.abs(dragDeltaY) then
			self.shearAxis = "x"
		else
			self.shearAxis = "y"
		end
		self.shearAxisLocked = true
	end

	-- compute nextVec in the appropriate space
	local nextVec = LM.Vector2:new_local()
	if self.selCount > 1 then
		mouseEvent.view:Graphics():ScreenToWorld(mouseEvent.pt, nextVec)
	else
		nextVec:Set(mouseEvent.view:Point2Vec(mouseEvent.pt, self.matrix))
	end

	-- bounding box: prefer the locked active one
	local pbbox = self.activeBBox
	if not pbbox then
		local primary = moho.layer
		if not primary then return end
		pbbox = self:LayerBounds(moho, primary, frame, mouseEvent.view)
		if not pbbox then return end
	end

	local delta = nextVec - self.lastVec

	local width = pbbox.fMax.x - pbbox.fMin.x
	local height = pbbox.fMax.y - pbbox.fMin.y
	if (width < 0.0001) then width = 1.0 end
	if (height < 0.0001) then height = 1.0 end

	-- determine flip once (use the activePrimary or moho.layer)
	local primaryLayer = self.activePrimary or moho.layer
	local flip = false
	if primaryLayer then
		flip = self:ShouldFlipShearDirection(primaryLayer)
	end

	local dShearX = 0
	local dShearY = 0

	-- FREE mapping: small per-pixel delta normalized by size (keeps it smooth)
	if not self.shearAxisLocked then
		dShearX = delta.x / height
		dShearY = delta.y / width

	-- AXIS-LOCK mapping: use the original working mapping (multiplication) but clamp
	else
		if not flip then
			if self.shearAxis == "x" then
				-- horizontal drag -> X shear (scale by height like original)
				dShearX = delta.x * (1.0 / (height == 0 and 1 or 1/height)) -- keep semantic but protect denom
				-- the above preserves the original feel but avoid division by zero; we will clamp below
				dShearY = 0
			elseif self.shearAxis == "y" then
				dShearX = 0
				dShearY = delta.y * (1.0 / (width == 0 and 1 or 1/width))
			end
		else
			if self.shearAxis == "x" then
				dShearX = 0
				dShearY = delta.y * (1.0 / (height == 0 and 1 or 1/height))
			elseif self.shearAxis == "y" then
				dShearX = delta.x * (1.0 / (width == 0 and 1 or 1/width))
				dShearY = 0
			end
		end
	end

	-- CLAMP per-frame delta to avoid enormous jumps (prevents channel snap/zero behaviour)
	local MAX_DELTA = 2.5 -- tweakable: limits how much shear can change in one move
	if dShearX > MAX_DELTA then dShearX = MAX_DELTA elseif dShearX < -MAX_DELTA then dShearX = -MAX_DELTA end
	if dShearY > MAX_DELTA then dShearY = MAX_DELTA elseif dShearY < -MAX_DELTA then dShearY = -MAX_DELTA end

	-- Apply shear to each selected layer (accumulate into stored Lua tables)
	for i = 0, self.selCount - 1 do
		local layer = moho.document:GetSelectedLayer(i)
		if (not layer:IsAncestorSelected()) and layer.fShear then
			local offsetFrame = frame + layer:TotalTimingOffset()
			local accumulatedShear = self.layerSkews[i + 1]
			-- ensure existence
			if not accumulatedShear then accumulatedShear = {x = 0, y = 0}; self.layerSkews[i + 1] = accumulatedShear end
			accumulatedShear.x = accumulatedShear.x + dShearX * .6
			accumulatedShear.y = accumulatedShear.y + dShearY * .6

			-- safety clamp absolute channel values too (prevent runaway)
			local ABS_LIMIT = 50 -- very large, unlikely to be hit, but protects against corruption
			if accumulatedShear.x > ABS_LIMIT then accumulatedShear.x = ABS_LIMIT elseif accumulatedShear.x < -ABS_LIMIT then accumulatedShear.x = -ABS_LIMIT end
			if accumulatedShear.y > ABS_LIMIT then accumulatedShear.y = ABS_LIMIT elseif accumulatedShear.y < -ABS_LIMIT then accumulatedShear.y = -ABS_LIMIT end

			local shearVec = LM.Vector2:new_local()
			shearVec:Set(accumulatedShear.x, accumulatedShear.y)
			layer.fShear:SetValue(offsetFrame, shearVec)
		end
	end

	self.lastVec:Set(nextVec)
	moho.document:SetDirty()
	moho.document:DepthSort()
	mouseEvent.view:DrawMe()
end


-- **************************************************
-- Mouse Up / finalize
-- **************************************************

function AE_TransformPicker:OnMouseUp(moho, mouseEvent)
	if (not self.dragging) then
		return
	end
	if self.draggingPivot then
        self.draggingPivot = false
        -- clear lastVec if you want, or keep it to continue dragging smoothly next time
        -- self.lastVec = nil
        return true
    end
	if (self.when < 0) then
		if (self.mode == 0) then
			if (MOHO.MohoGlobals.EditMultipleKeys) then
				for i = 0, self.selCount - 1 do
					local layer = moho.document:GetSelectedLayer(i)
					if (not layer:IsAncestorSelected()) then
						local timingOffset = layer:TotalTimingOffset()
						local offset = layer.fTranslation:GetValue(moho.frame + timingOffset)
						if (self.startVal[i + 1] ~= nil) then
							offset = offset - self.startVal[i + 1]
						end

						for j = 0, layer.fTranslation:CountKeys() - 1 do
							if (layer.fTranslation:IsKeySelectedByID(j) and layer.fTranslation:GetKeyWhen(j) ~= moho.frame + timingOffset) then
								local vec = layer.fTranslation:GetValueByID(j) + offset
								layer.fTranslation:SetValueByID(j, vec)
							end
						end
					end
				end
			end
			moho:NewKeyframe(CHANNEL_LAYER_T)
		elseif (self.mode == 1) then
			if (MOHO.MohoGlobals.EditMultipleKeys) then
				local offset = moho.layer.fRotationZ.value
				if (self.originalAngle ~= nil) then
					offset = offset - self.originalAngle
				end
				for i = 0, self.selCount - 1 do
					local layer = moho.document:GetSelectedLayer(i)
					if (not layer:IsAncestorSelected()) then
						local timingOffset = layer:TotalTimingOffset()
						for j = 0, layer.fRotationZ:CountKeys() - 1 do
							if (layer.fRotationZ:IsKeySelectedByID(j) and layer.fRotationZ:GetKeyWhen(j) ~= moho.frame + timingOffset) then
								local angle = layer.fRotationZ:GetValueByID(j) + offset
								layer.fRotationZ:SetValueByID(j, angle)
							end
						end
					end
				end
			end
			-- rotation around a movable pivot also changes translation, so
			-- key both rotation and translation at the current frame
			moho:NewKeyframe(CHANNEL_LAYER_ROT_Z)
			moho:NewKeyframe(CHANNEL_LAYER_T)
		elseif (self.mode == 7) then
			moho:NewKeyframe(CHANNEL_LAYER_SKEW)
		elseif (self.mode == 8) then
			-- Pivot mode - nothing to keyframe
		else
			if (MOHO.MohoGlobals.EditMultipleKeys) then
				local offset = LM.Vector3:new_local()
				offset.x = moho.layer.fScale.value.x / self.startScale.x
				offset.y = moho.layer.fScale.value.y / self.startScale.y
				offset.z = moho.layer.fScale.value.z / self.startScale.z
				for i = 0, self.selCount - 1 do
					local layer = moho.document:GetSelectedLayer(i)
					if (not layer:IsAncestorSelected()) then
						local timingOffset = layer:TotalTimingOffset()
						offset.x = layer.fScale.value.x / self.layerScales[i + 1].x
						offset.y = layer.fScale.value.y / self.layerScales[i + 1].y
						offset.z = layer.fScale.value.z / self.layerScales[i + 1].z
						for j = 0, layer.fScale:CountKeys() - 1 do
							if (layer.fScale:IsKeySelectedByID(j) and layer.fScale:GetKeyWhen(j) ~= moho.frame + timingOffset) then
								local scale = layer.fScale:GetValueByID(j)
								scale.x = scale.x * offset.x
								scale.y = scale.y * offset.y
								scale.z = scale.z * offset.z
								layer.fScale:SetValueByID(j, scale)
							end
						end
					end
				end
			end
			-- scaling around a movable pivot affects translation as well,
			-- so key both scale and translation at the current frame
			moho:NewKeyframe(CHANNEL_LAYER_S)
			moho:NewKeyframe(CHANNEL_LAYER_T)
		end
	end
	    -- If we just finished dragging the pivot (mode == 8), print ONE line with final pivot world pos
		if (self.mode == 8) and AE_TransformPicker.debugPrintOnPivotRelease then
			-- Recompute pivot world (bbox + offset) and print it once
			local finalPivot = self:GetPivotWorld(moho)
			print(string.format("[AE_TransformPicker] Pivot released world = %.4f, %.4f", finalPivot.x, finalPivot.y))
		end
		
	moho:UpdateUI()
	self.dragging = false
	
	-- Reset shear axis locking
	self.shearAxisLocked = false
	self.shearAxis = "both"

	-- clear locked drag bbox/primary
	self.activeBBox = nil
	self.activePrimary = nil
end

-- **************************************************
-- Key and keyboard handling
-- **************************************************

function AE_TransformPicker:OnKeyDown(moho, keyEvent)
	if (keyEvent.keyCode == LM.GUI.KEY_BIND) then
		if moho.layer:IsReferencedLayer() then
			local layerRef = MOHO.MohoLayerRef:new_local()
			moho.layer:GetLayerRefInfo(layerRef)
			local sourceLayer = self:GetLayerByUUID(moho, layerRef.fLayerUUID:Buffer())			
			if sourceLayer then 
				local multipleSelection = (moho.document:CountSelectedLayers() > 1)
				moho:SetSelLayer(sourceLayer, multipleSelection)
				moho:ShowLayerInLayersPalette(sourceLayer)
			end
		end
		return
	end
	
	-- Reset pivot offset with 'P' key
	if (keyEvent.keyCode == string.byte('P')) then
		self.pivotOffset:Set(0, 0)
		if keyEvent.view then keyEvent.view:DrawMe() end
		return
	end
	
		-- Delete / Backspace: delete selected layers
		if (keyEvent.keyCode == LM.GUI.KEY_DELETE or keyEvent.keyCode == LM.GUI.KEY_BACKSPACE) then
			local selCount = moho.document:CountSelectedLayers()
			if selCount > 0 then
				moho.document:PrepUndo(true)
				-- collect layers first (deleting modifies selection)
				local layers = {}
				for i = 0, selCount - 1 do
					table.insert(layers, moho.document:GetSelectedLayer(i))
				end
				for _, layer in ipairs(layers) do
					moho:DeleteLayer(layer)
				end
				moho.document:SetDirty()
				moho:UpdateUI()
			end
			return
		end
	
		-- Arrow keys: nudge selection (1 px) or with Shift (10 px). Works without Ctrl.

 return false
end

---nudge;
function AE_TransformPicker:NudgeSelection(moho, dx, dy)
    if dx == 0 and dy == 0 then return end
    local doc = moho.document
    local sc = doc:CountSelectedLayers()
    if sc == 0 then return end

    doc:PrepUndo(true)

    for i = 0, sc - 1 do
        local layer = doc:GetSelectedLayer(i)
        if layer then
            local ok, err = pcall(function()
                -- Only attempt to write translation when that channel exists
                if layer.fTranslation and type(layer.fTranslation.SetValue) == "function" then
                    local curX, curY = 0, 0
                    if layer.fTranslation.value and layer.fTranslation.value.x and layer.fTranslation.value.y then
                        curX = layer.fTranslation.value.x
                        curY = layer.fTranslation.value.y
                    else
                        local okget, val = pcall(function() return layer.fTranslation:GetValue(moho.frame) end)
                        if okget and val then
                            curX = val.x or 0
                            curY = val.y or 0
                        end
                    end
                    layer.fTranslation:SetValue(moho.frame, curX + dx, curY + dy)
                else
                    if AE_TransformPicker.debugEnabled then
                        print("NudgeSelection: skipping layer (no fTranslation): " .. tostring(layer:Name()))
                    end
                end
            end)

            if not ok then
                print("NudgeSelection: error nudging '" .. tostring(layer:Name()) .. "': " .. tostring(err))
            end
        end
    end

    doc:SetDirty()
    moho:UpdateUI()
end

-- **************************************************

-- Drawing
-- **************************************************

function AE_TransformPicker:DrawMe(moho, view)
	
	if (moho.layer == nil or moho:IsPlaying()) then
		return
	end
	
	local selCount = moho.document:CountSelectedLayers()
	local g = view:Graphics()
	local markerR = 4
	local pivotR = 6
	local matrix = LM.Matrix:new_local()
	local originWidth = 0.05
	local v = LM.Vector2:new_local()

	-- Draw pivot crosshair even when dragging in pivot mode
	if self.dragging and self.mode == 8 and selCount > 0 then
		local bbox = self:LayerBounds(moho, moho.layer, moho.frame, view)
		if bbox then
			local pivot = self:GetPivotPoint(moho, bbox)
			
			g:Push()
			if selCount > 1 then
				-- World space - no transform
			else
				-- Layer space
				moho.layer:GetFullTransform(moho.frame, matrix, moho.document)
				g:ApplyMatrix(matrix)
			end
			
			g:SetColor(255, 200, 0)
			g:FillCirclePixelRadius(pivot, pivotR)
			g:SetColor(255, 140, 0)
			g:SetPenWidth(2)
			g:FrameCirclePixelRadius(pivot, pivotR)
			
			g:SetPenWidth(1)
			if selCount > 1 then
				-- World space crosshair
				local pt1 = LM.Point:new_local()
				local pt2 = LM.Point:new_local()
				local v1 = LM.Vector2:new_local()
				local v2 = LM.Vector2:new_local()
				view:Graphics():WorldToScreen(pivot, pt1)
				pt2:Set(pt1.x + 12, pt1.y)
				view:Graphics():ScreenToWorld(pt1, v1)
				view:Graphics():ScreenToWorld(pt2, v2)
				local crossSize = math.abs(v2.x - v1.x)
				g:DrawLine(pivot.x - crossSize, pivot.y, pivot.x + crossSize, pivot.y)
				g:DrawLine(pivot.x, pivot.y - crossSize, pivot.x, pivot.y + crossSize)
			else
				-- Layer space crosshair
				local crossSize = 0.15
				g:DrawLine(pivot.x - crossSize, pivot.y, pivot.x + crossSize, pivot.y)
				g:DrawLine(pivot.x, pivot.y - crossSize, pivot.x, pivot.y + crossSize)
			end
			
			g:Pop()
		end
	end

	if (not self.dragging) then
		-- Draw individual layer boxes (or unified)
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local isPrimaryLayer = (layer == moho.layer)
			
			-- Skip individual boxes if multi-select (we draw unified world-space box)
			if selCount > 1 and not isPrimaryLayer then
				goto continue
			end
			
			local bbox
			if self.activeBBox then
				-- While transforming, use the locked bbox captured at mouse-down
				-- so the visible pivot/handles match the actual transform pivot.
				bbox = self.activeBBox
			elseif selCount > 1 and self.unifiedBBox then
				bbox = self.unifiedBBox
			else
				bbox = self:LayerBounds(moho, layer, moho.frame, view)
			end
	
			local origin = layer:Origin()
			
			if selCount > 1 then
				-- World-space drawing for the unified set
				g:Push()
				
				g:SetSmoothing(true)
				g:SetColor(30, 144, 255)
				g:SetPenWidth(1)
				
				-- Bounding box
				g:DrawLine(bbox.fMin.x, bbox.fMin.y, bbox.fMin.x, bbox.fMax.y)
				g:DrawLine(bbox.fMin.x, bbox.fMax.y, bbox.fMax.x, bbox.fMax.y)
				g:DrawLine(bbox.fMax.x, bbox.fMax.y, bbox.fMax.x, bbox.fMin.y)
				g:DrawLine(bbox.fMax.x, bbox.fMin.y, bbox.fMin.x, bbox.fMin.y)
				
				-- Orange rotation box (use smaller rotWidth for multi-select)
				g:SetColor(255, 140, 0)
				local padFactor = self.SHEAR_PAD_FACTOR * 0.55 -- same factor you used for purple when multi-select
				local rotWidth = math.max(bbox.fMax.x - bbox.fMin.x, bbox.fMax.y - bbox.fMin.y) * (padFactor * 0.6)
				g:DrawLine(bbox.fMin.x - rotWidth, bbox.fMin.y - rotWidth, bbox.fMin.x - rotWidth, bbox.fMax.y + rotWidth)
				g:DrawLine(bbox.fMin.x - rotWidth, bbox.fMax.y + rotWidth, bbox.fMax.x + rotWidth, bbox.fMax.y + rotWidth)
				g:DrawLine(bbox.fMax.x + rotWidth, bbox.fMax.y + rotWidth, bbox.fMax.x + rotWidth, bbox.fMin.y - rotWidth)
				g:DrawLine(bbox.fMax.x + rotWidth, bbox.fMin.y - rotWidth, bbox.fMin.x - rotWidth, bbox.fMin.y - rotWidth)
				
				-- Handles
				g:SetColor(30, 144, 255)
				g:SetPenWidth(2)
				v:Set(bbox.fMin.x, bbox.fMin.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMin.x, bbox.fMax.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMax.x, bbox.fMax.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMax.x, bbox.fMin.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMin.x, (bbox.fMin.y + bbox.fMax.y) * 0.5) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMax.x, (bbox.fMin.y + bbox.fMax.y) * 0.5) g:FrameCirclePixelRadius(v, markerR)
				v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMin.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMax.y) g:FrameCirclePixelRadius(v, markerR)
				
				-- Pivot gizmo (world)
				local pivot = self:GetPivotPoint(moho, bbox)
				g:SetColor(255, 200, 0)
				g:FillCirclePixelRadius(pivot, pivotR)
				g:SetColor(255, 140, 0)
				g:SetPenWidth(2)
				g:FrameCirclePixelRadius(pivot, pivotR)
				
				-- Crosshair for pivot (pixel->world conversion)
				g:SetPenWidth(1)
				local pt1 = LM.Point:new_local()
				local pt2 = LM.Point:new_local()
				local v1 = LM.Vector2:new_local()
				local v2 = LM.Vector2:new_local()
				view:Graphics():WorldToScreen(pivot, pt1)
				pt2:Set(pt1.x + 12, pt1.y)
				view:Graphics():ScreenToWorld(pt1, v1)
				view:Graphics():ScreenToWorld(pt2, v2)
				local crossSize = math.abs(v2.x - v1.x)
				g:DrawLine(pivot.x - crossSize, pivot.y, pivot.x + crossSize, pivot.y)
				g:DrawLine(pivot.x, pivot.y - crossSize, pivot.x, pivot.y + crossSize)
				
				g:SetSmoothing(false)
				g:SetPenWidth(1)
				g:Pop()
			else
				-- Single layer - unchanged drawing in layer space
				layer:GetFullTransform(moho.frame, matrix, moho.document)
				g:Push()
				g:ApplyMatrix(matrix)
		
				g:SetSmoothing(true)
			
				g:SetColor(30, 144, 255)
				g:SetPenWidth(1)
		
				-- Origin cross
				g:DrawLine(origin.x - originWidth, origin.y, origin.x + originWidth, origin.y)
				g:DrawLine(origin.x, origin.y - originWidth, origin.x, origin.y + originWidth)
		
				-- Inner bounding box
				g:DrawLine(bbox.fMin.x, bbox.fMin.y, bbox.fMin.x, bbox.fMax.y)
				g:DrawLine(bbox.fMin.x, bbox.fMax.y, bbox.fMax.x, bbox.fMax.y)
				g:DrawLine(bbox.fMax.x, bbox.fMax.y, bbox.fMax.x, bbox.fMin.y)
				g:DrawLine(bbox.fMax.x, bbox.fMin.y, bbox.fMin.x, bbox.fMin.y)
		
				g:SetPenWidth(1)
				g:SetColor(255, 140, 0)
				
				local rotWidth = bbox.fMax.x - bbox.fMin.x
				if (bbox.fMax.y - bbox.fMin.y > rotWidth) then
					rotWidth = bbox.fMax.y - bbox.fMin.y
				end
				rotWidth = rotWidth * 0.1
				-- Outer rotation box
				g:DrawLine(bbox.fMin.x - rotWidth, bbox.fMin.y - rotWidth, bbox.fMin.x - rotWidth, bbox.fMax.y + rotWidth)
				g:DrawLine(bbox.fMin.x - rotWidth, bbox.fMax.y + rotWidth, bbox.fMax.x + rotWidth, bbox.fMax.y + rotWidth)
				g:DrawLine(bbox.fMax.x + rotWidth, bbox.fMax.y + rotWidth, bbox.fMax.x + rotWidth, bbox.fMin.y - rotWidth)
				g:DrawLine(bbox.fMax.x + rotWidth, bbox.fMin.y - rotWidth, bbox.fMin.x - rotWidth, bbox.fMin.y - rotWidth)
		
				g:SetPenWidth(1)
				g:SetColor(30, 144, 255)
				g:SetPenWidth(2)
			
				-- Corner and edge handles
				v:Set(bbox.fMin.x, bbox.fMin.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMin.x, bbox.fMax.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMax.x, bbox.fMax.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMax.x, bbox.fMin.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMin.x, (bbox.fMin.y + bbox.fMax.y) * 0.5) g:FrameCirclePixelRadius(v, markerR)
				v:Set(bbox.fMax.x, (bbox.fMin.y + bbox.fMax.y) * 0.5) g:FrameCirclePixelRadius(v, markerR)
				v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMin.y) g:FrameCirclePixelRadius(v, markerR)
				v:Set((bbox.fMin.x + bbox.fMax.x) * 0.5, bbox.fMax.y) g:FrameCirclePixelRadius(v, markerR)
				
				-- Pivot gizmo
				local pivot = self:GetPivotPoint(moho, bbox)
				g:SetColor(255, 200, 0)
				g:FillCirclePixelRadius(pivot, pivotR)
				g:SetColor(255, 140, 0)
				g:SetPenWidth(2)
				g:FrameCirclePixelRadius(pivot, pivotR)
				
				-- Crosshair
				g:SetPenWidth(1)
				local crossSize = 0.15
				g:DrawLine(pivot.x - crossSize, pivot.y, pivot.x + crossSize, pivot.y)
				g:DrawLine(pivot.x, pivot.y - crossSize, pivot.x, pivot.y + crossSize)
				
				g:SetSmoothing(false)
				g:SetPenWidth(1)
		
				g:Pop()
			end
			
			::continue::
		end
	
		-- Purple shear box (draw once for primary/unified)
		if selCount > 0 and moho.layer then
			local primary = moho.layer
			local pbbox
			if self.activeBBox then
				-- Match the bbox used during the current transform
				pbbox = self.activeBBox
			elseif selCount > 1 and self.unifiedBBox then
				pbbox = self.unifiedBBox
			else
				pbbox = self:LayerBounds(moho, primary, moho.frame, view)
			end
			
			if pbbox then
				g:Push()
				
				if selCount > 1 then
					-- World space for multi-select (no transform)
				else
					-- Layer space for single select
					local pm = LM.Matrix:new_local()
					primary:GetFullTransform(moho.frame, pm, moho.document)
					g:ApplyMatrix(pm)
				end
	
				local w = pbbox.fMax.x - pbbox.fMin.x
				local h = pbbox.fMax.y - pbbox.fMin.y
				local maxDim = w
				if h > maxDim then maxDim = h end
				
				local padFactor = self.SHEAR_PAD_FACTOR
				if selCount > 1 then padFactor = padFactor * 0.55 end -- reduce pad when multi-select
				local pad = maxDim * padFactor
	
				g:SetColor(160, 32, 240)
				g:SetPenWidth(2)
				g:SetSmoothing(true)
	
				g:DrawLine(pbbox.fMin.x - pad, pbbox.fMin.y - pad, pbbox.fMin.x - pad, pbbox.fMax.y + pad)
				g:DrawLine(pbbox.fMin.x - pad, pbbox.fMax.y + pad, pbbox.fMax.x + pad, pbbox.fMax.y + pad)
				g:DrawLine(pbbox.fMax.x + pad, pbbox.fMax.y + pad, pbbox.fMax.x + pad, pbbox.fMin.y - pad)
				g:DrawLine(pbbox.fMax.x + pad, pbbox.fMin.y - pad, pbbox.fMin.x - pad, pbbox.fMin.y - pad)
	
				g:SetSmoothing(false)
				g:SetPenWidth(1)
				g:Pop()
			end
		end
	end

	-- Motion path (single layer only) — unchanged
	if (not self.displayOn or selCount > 1) then
		return
	end
	if (moho.layer:PhysicsParent(-1) ~= nil) then
		return
	end

	local startFrame = moho.layer.fTranslation:GetKeyWhen(0)
	local endFrame = moho.layer.fTranslation:Duration()
	local totalTimingOffset = moho.layer:TotalTimingOffset()
	local interp = MOHO.InterpSetting:new_local()
	moho.layer.fTranslation:GetKeyInterp(endFrame, interp)
	if (interp:IsAdditiveCycle()) then
		endFrame = moho.document:EndFrame() + totalTimingOffset
	end

	if (startFrame < 0) then
		startFrame = 0
	end
	if (endFrame > startFrame) then
		local m = LM.Matrix:new_local()
		local vec = LM.Vector3:new_local()
		local oldVec = LM.Vector3:new_local()
		local origin = moho.layer:Origin()
		local splitDimensions = moho.layer.fTranslation:AreDimensionsSplit()

		g:SetColor(102, 152, 203)
		g:SetSmoothing(true)
		for frame = startFrame, endFrame do
			moho.layer:GetFullTransform(frame - totalTimingOffset, m, moho.document)
			vec:Set(origin.x, origin.y, 0)
			m:Transform(vec)
			if (frame > startFrame) then
				g:DrawLine(oldVec.x, oldVec.y, vec.x, vec.y)
			end
			if ((not splitDimensions) and moho.layer.fTranslation:HasKey(frame)) then
				g:DrawFatMarker(vec.x, vec.y, 5)
			else
				g:DrawMarker(vec.x, vec.y)
			end
			oldVec:Set(vec)
		end
		g:SetSmoothing(false)
	end
end


-- **************************************************
-- UI Layout
-- **************************************************

function AE_TransformPicker:DoLayout(moho, layout)
	self.dontSelectRefsCheck = LM.GUI.CheckBox("Don't select references", AE_TransformPicker.DONTSELECTREFS_CHECK)
	layout:AddChild(self.dontSelectRefsCheck)
	self.includeHiddenCheck = LM.GUI.CheckBox("Include hidden", AE_TransformPicker.INCLUDEHIDDEN_CHECK)
	layout:AddChild(self.includeHiddenCheck)
	
	layout:AddChild(LM.GUI.Divider(true))
	
	layout:AddChild(LM.GUI.StaticText("Position"))
	layout:AddChild(LM.GUI.StaticText("X:"))
	self.text_TX = LM.GUI.TextControl(0, "00.00", self.CHANGE_T, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_TX)
	layout:AddChild(LM.GUI.StaticText("Y:"))
	self.text_TY = LM.GUI.TextControl(0, "00.00", self.CHANGE_T, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_TY)
	layout:AddChild(LM.GUI.StaticText("Z:"))
	self.text_TZ = LM.GUI.TextControl(0, "00.00", self.CHANGE_T, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_TZ)
	layout:AddChild(LM.GUI.Button("Reset", self.RESET_T))

	layout:AddChild(LM.GUI.StaticText("Scale"))
	layout:AddChild(LM.GUI.StaticText("X:"))
	self.text_SX = LM.GUI.TextControl(0, "00.00", self.CHANGE_S, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_SX)
	layout:AddChild(LM.GUI.StaticText("Y:"))
	self.text_SY = LM.GUI.TextControl(0, "00.00", self.CHANGE_S, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_SY)
	layout:AddChild(LM.GUI.StaticText("Z:"))
	self.text_SZ = LM.GUI.TextControl(0, "00.00", self.CHANGE_S, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_SZ)
	layout:AddChild(LM.GUI.Button("Reset", self.RESET_S))

	layout:AddChild(LM.GUI.StaticText("Angle:"))
	self.text_R = LM.GUI.TextControl(0, "000.00", self.CHANGE_R, LM.GUI.FIELD_FLOAT)
	self.text_R:SetWheelInc(1)
	layout:AddChild(self.text_R)
	layout:AddChild(LM.GUI.Button("Reset", self.RESET_R))
	
	self.displayCheck = LM.GUI.CheckBox("Show path", self.TOGGLE_DISPLAY)
	layout:AddChild(self.displayCheck)

	layout:AddChild(LM.GUI.ImageButton("ScriptResources/flip_layer_h", "Flip Layer Horizontally", false, self.FLIP_H, true))
	layout:AddChild(LM.GUI.ImageButton("ScriptResources/flip_layer_v", "Flip Layer Vertically", false, self.FLIP_V, true))
	
	self.menu = LM.GUI.Menu("Align")
	self.menu:AddItem("Left", 0, AE_TransformPicker.SELECTALIGNMENT)
	self.menu:AddItem("Right", 0, AE_TransformPicker.SELECTALIGNMENT + 1)
	self.menu:AddItem("Center Horizontally", 0, AE_TransformPicker.SELECTALIGNMENT + 2)
	self.menu:AddItem("Top", 0, AE_TransformPicker.SELECTALIGNMENT + 3)
	self.menu:AddItem("Bottom", 0, AE_TransformPicker.SELECTALIGNMENT + 4)
	self.menu:AddItem("Center Vertically", 0, AE_TransformPicker.SELECTALIGNMENT + 5)
	self.popup = LM.GUI.ImagePopupMenu("ScriptResources/align_layers", false, true)
	self.popup:SetMenu(self.menu)
	self.popup:SetToolTip("Align Layers")
	layout:AddChild(self.popup)
	
	self.transP = LM.GUI.TextControl(0, "000", self.TRANSPARENCY, LM.GUI.FIELD_UINT, "Opacity:")
	layout:AddChild(self.transP)
	self.blurred = LM.GUI.TextControl(0, "000", self.BLUR, LM.GUI.FIELD_UFLOAT, "Blur:")
	layout:AddChild(self.blurred)
	self.isVisible = LM.GUI.CheckBox("Visible", self.TOGGLE_VISIBLE)
	layout:AddChild(self.isVisible)

	layout:AddChild(LM.GUI.StaticText("Shear"))
	layout:AddChild(LM.GUI.StaticText("Shear X:"))
	self.text_ShearX = LM.GUI.TextControl(0, "00.00", self.CHANGE_SHEAR, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_ShearX)
	layout:AddChild(LM.GUI.StaticText("Shear Y:"))
	self.text_ShearY = LM.GUI.TextControl(0, "00.00", self.CHANGE_SHEAR, LM.GUI.FIELD_FLOAT)
	layout:AddChild(self.text_ShearY)
	layout:AddChild(LM.GUI.Button("Reset Shear", self.RESET_SHEAR))
	
	layout:AddChild(LM.GUI.StaticText("Press 'P' to reset pivot"))
end

function AE_TransformPicker:UpdateWidgets(moho)
	self.dontSelectRefsCheck:SetValue(self.dontSelectReferences)
	self.includeHiddenCheck:SetValue(self.includeHidden)
	
	local enableAlignmentPopup = moho.document:CountSelectedLayers() > 1

	self.text_TX:SetValue(moho.layer.fTranslation.value.x)
	self.text_TY:SetValue(moho.layer.fTranslation.value.y)
	self.text_TZ:SetValue(moho.layer.fTranslation.value.z)

	self.text_SX:SetValue(moho.layer.fScale.value.x)
	self.text_SY:SetValue(moho.layer.fScale.value.y)
	self.text_SZ:SetValue(moho.layer.fScale.value.z)

	self.text_R:SetValue(math.deg(moho.layer.fRotationZ.value))

	self.displayCheck:SetValue(self.displayOn)
	
	self.menu:UncheckAll()
	for i = 0, 5 do
		self.menu:SetEnabled(AE_TransformPicker.SELECTALIGNMENT + i, enableAlignmentPopup)
	end
	self.popup:Redraw()
	
	local transValue = moho.layer.fAlpha.value * 100
	transValue = LM.Clamp(transValue, 0, 100)
	self.transP:SetValue(transValue)
	self.blurred:SetValue(moho.layer.fBlur.value * moho.document:Height())
	self.isVisible:SetValue(moho.layer.fVisibility.value)

	if moho.layer and moho.layer.fShear then
		self.text_ShearX:SetValue(moho.layer.fShear.value.x)
		self.text_ShearY:SetValue(moho.layer.fShear.value.y)
	else
		self.text_ShearX:SetValue(0)
		self.text_ShearY:SetValue(0)
	end
end

function AE_TransformPicker:HandleMessage(moho, view, msg)
	self.dontSelectReferences = self.dontSelectRefsCheck:Value()
	self.includeHidden = self.includeHiddenCheck:Value()
	
	local newVal = LM.Vector3:new_local()
	local selCount = moho.document:CountSelectedLayers()

	if (msg == self.RESET_T) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			if (moho.frame == 0) then
				newVal:Set(0, 0, 0)
				layer.fTranslation:SetValue(0, newVal)
			else
				newVal:Set(layer.fTranslation:GetValue(0))
				layer.fTranslation:SetValue(moho.frame + timingOffset, newVal)
			end
		end
		self:UpdateWidgets(moho)
		moho:NewKeyframe(CHANNEL_LAYER_T)
		moho.document:DepthSort()
		moho:UpdateUI()
	elseif (msg == self.RESET_S) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			if (moho.frame == 0) then
				newVal:Set(1, 1, 1)
				layer.fScale:SetValue(0, newVal)
			else
				newVal:Set(layer.fScale:GetValue(0))
				layer.fScale:SetValue(moho.frame + timingOffset, newVal)
			end
		end
		self:UpdateWidgets(moho)
		moho:NewKeyframe(CHANNEL_LAYER_S)
		moho.document:DepthSort()
		moho:UpdateUI()
	elseif (msg == self.RESET_R) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			if (moho.frame == 0) then
				layer.fRotationZ:SetValue(0, 0.0)
			else
				layer.fRotationZ:SetValue(moho.frame + timingOffset, layer.fRotationZ:GetValue(0))
			end
		end
		self:UpdateWidgets(moho)
		moho:NewKeyframe(CHANNEL_LAYER_ROT_Z)
		moho.document:DepthSort()
		moho:UpdateUI()
	elseif (msg == self.CHANGE_T) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		newVal.x = self.text_TX:FloatValue()
		newVal.y = self.text_TY:FloatValue()
		newVal.z = self.text_TZ:FloatValue()
		local offset = newVal - moho.layer.fTranslation:GetValue(moho.frame + moho.layer:TotalTimingOffset())
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			if (offset:Mag() > 0.0001) then
				layer.fTranslation:SetValue(moho.frame + layer:TotalTimingOffset(), newVal)
				for j = 0, layer.fTranslation:CountKeys() - 1 do
					if (layer.fTranslation:IsKeySelectedByID(j) and layer.fTranslation:GetKeyWhen(j) ~= moho.frame + timingOffset) then
						local vec = layer.fTranslation:GetValueByID(j) + offset
						layer.fTranslation:SetValueByID(j, vec)
					end
				end
				moho:NewKeyframe(CHANNEL_LAYER_T)
			end
		end
		moho.document:DepthSort()
		moho:UpdateUI()
	elseif (msg == self.CHANGE_S) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		newVal.x = self.text_SX:FloatValue()
		newVal.y = self.text_SY:FloatValue()
		newVal.z = self.text_SZ:FloatValue()
		local offset = moho.layer.fScale:GetValue(moho.frame + moho.layer:TotalTimingOffset())
		offset.x = newVal.x / offset.x
		offset.y = newVal.y / offset.y
		offset.z = newVal.z / offset.z
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			local vec = moho.layer.fScale:GetValue(moho.frame + moho.layer:TotalTimingOffset()) - newVal
			if (vec:Mag() > 0.0001) then
				layer.fScale:SetValue(moho.frame + timingOffset, newVal)
				for j = 0, layer.fScale:CountKeys() - 1 do
					if (layer.fScale:IsKeySelectedByID(j) and layer.fScale:GetKeyWhen(j) ~= moho.frame + timingOffset) then
						local scale = layer.fScale:GetValueByID(j)
						scale.x = scale.x * offset.x
						scale.y = scale.y * offset.y
						scale.z = scale.z * offset.z
						layer.fScale:SetValueByID(j, scale)
					end
				end
				moho:NewKeyframe(CHANNEL_LAYER_S)
			end
		end
		moho:UpdateUI()
	elseif (msg == self.CHANGE_R) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		newVal = math.rad(self.text_R:FloatValue())
		local d = newVal - moho.layer.fRotationZ:GetValue(moho.frame + moho.layer:TotalTimingOffset())
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			if (math.abs(d) > 0.0001) then
				layer.fRotationZ:SetValue(moho.frame + timingOffset, newVal)
				for j = 0, layer.fRotationZ:CountKeys() - 1 do
					if (layer.fRotationZ:IsKeySelectedByID(j) and layer.fRotationZ:GetKeyWhen(j) ~= moho.frame + timingOffset) then
						local angle = layer.fRotationZ:GetValueByID(j) + d
						layer.fRotationZ:SetValueByID(j, angle)
					end
				end
				moho:NewKeyframe(CHANNEL_LAYER_ROT_Z)
			end
		end
	elseif (msg == self.TOGGLE_DISPLAY) then
		self.displayOn = self.displayCheck:Value()
	elseif (msg == self.FLIP_H) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			layer.fFlipH:SetValue(moho.frame + layer:TotalTimingOffset(), not layer.fFlipH.value)
			moho:NewKeyframe(CHANNEL_LAYER_FLIP_H)
		end
	elseif (msg == self.FLIP_V) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			layer.fFlipV:SetValue(moho.frame + layer:TotalTimingOffset(), not layer.fFlipV.value)
			moho:NewKeyframe(CHANNEL_LAYER_FLIP_V)
		end
	elseif (msg >= AE_TransformPicker.SELECTALIGNMENT and msg <= AE_TransformPicker.SELECTALIGNMENT + 5) then
		moho:AlignLayers(msg - AE_TransformPicker.SELECTALIGNMENT)
	elseif (msg == self.TOGGLE_VISIBLE) then
		moho.document:PrepMultiUndo()
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			layer.fVisibility:SetValue(moho.frame + layer:TotalTimingOffset(), not layer.fVisibility.value)
			moho:NewKeyframe(CHANNEL_LAYER_VIS)
			moho:UpdateUI()
		end
	elseif (msg == self.TRANSPARENCY) then
		local alphaValue = 0.0
		if self.transP:IntValue() == 0 then
			alphaValue = 0.0
		else
			alphaValue = self.transP:IntValue()/100
		end
		moho.document:PrepMultiUndo()
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			layer.fAlpha:SetValue(moho.frame + layer:TotalTimingOffset(), alphaValue)
			moho:NewKeyframe(CHANNEL_LAYER_ALPHA)
			moho:UpdateUI()
		end
	elseif (msg == self.BLUR) then
		local blurValue = 0.0
		if self.blurred:FloatValue() == 0 then
			blurValue = 0.0
		else
			blurValue = self.blurred:FloatValue()/moho.document:Height()
		end
		moho.document:PrepMultiUndo()
		moho.document:SetDirty()
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			layer.fBlur:SetValue(moho.frame + layer:TotalTimingOffset(), blurValue)
			moho:NewKeyframe(CHANNEL_LAYER_BLUR)
			moho:UpdateUI()
		end
	elseif (msg == self.CHANGE_SHEAR) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		local sx = self.text_ShearX:FloatValue()
		local sy = self.text_ShearY:FloatValue()
		local newShear = LM.Vector2:new_local()
		newShear:Set(sx, sy)
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			if layer.fShear then
				layer.fShear:SetValue(moho.frame + timingOffset, newShear)
			end
		end
		moho:NewKeyframe(CHANNEL_LAYER_SKEW)
		moho:UpdateUI()
	elseif (msg == self.RESET_SHEAR) then
		moho.document:PrepMultiUndo(true)
		moho.document:SetDirty()
		local zero = LM.Vector2:new_local()
		zero:Set(0,0)
		for i = 0, selCount - 1 do
			local layer = moho.document:GetSelectedLayer(i)
			local timingOffset = layer:TotalTimingOffset()
			if layer.fShear then
				layer.fShear:SetValue(moho.frame + timingOffset, zero)
			end
		end
		moho:NewKeyframe(CHANNEL_LAYER_SKEW)
		self:UpdateWidgets(moho)
		moho:UpdateUI()
	end
end