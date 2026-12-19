--- Zero-dependency Lua library for validating Live2D Cubism PSD layer manifests.
-- Online reference: https://makevtuber.com/live2d-layer-splitter
local M = {}

M.CANONICAL_GROUPS = {
  "head",
  "face",
  "eyes",
  "mouth",
  "hair",
  "body",
  "accessories",
}

M.MAX_NESTING_DEPTH = 4

local CANONICAL_GROUP_SET = {}
for _, g in ipairs(M.CANONICAL_GROUPS) do
  CANONICAL_GROUP_SET[g] = true
end

local function trim(s)
  if type(s) ~= "string" then
    return ""
  end
  return s:match("^%s*(.-)%s*$")
end

local function ends_with(s, suffix)
  return #s >= #suffix and s:sub(#s - #suffix + 1) == suffix
end

local function contains_any(haystack, needles)
  for _, needle in ipairs(needles) do
    if haystack:find(needle, 1, true) ~= nil then
      return true
    end
  end
  return false
end

local function is_valid_opacity(opacity)
  return type(opacity) == "number"
    and opacity == opacity
    and opacity >= 0.0
    and opacity <= 1.0
end

local function init_group_counts()
  local counts = {}
  for _, g in ipairs(M.CANONICAL_GROUPS) do
    counts[g] = 0
  end
  return counts
end

function M.is_canonical_group(group)
  if type(group) ~= "string" then
    return false
  end
  local normalized = trim(group):lower()
  return CANONICAL_GROUP_SET[normalized] == true
end

function M.is_valid_layer_name(name)
  if type(name) ~= "string" then
    return false
  end
  local trimmed = trim(name)
  if #trimmed == 0 or #trimmed ~= #name then
    return false
  end
  return name:match("^[A-Za-z0-9_%.%- ]+$") ~= nil
end

function M.is_visible_layer(layer)
  if type(layer) ~= "table" then
    return false
  end
  local width = layer.width or 0
  local height = layer.height or 0
  local opacity = layer.opacity
  return type(width) == "number" and width > 0
    and type(height) == "number" and height > 0
    and is_valid_opacity(opacity) and opacity > 0.0
end

function M.find_unpaired_symmetry(layers)
  local left_stems = {}
  local right_stems = {}

  for _, layer in ipairs(layers or {}) do
    local trimmed = trim(layer.name)
    if #trimmed > 2 and ends_with(trimmed, "_L") then
      left_stems[trimmed:sub(1, #trimmed - 2)] = true
    elseif #trimmed > 2 and ends_with(trimmed, "_R") then
      right_stems[trimmed:sub(1, #trimmed - 2)] = true
    end
  end

  local unpaired = {}
  for stem in pairs(left_stems) do
    if not right_stems[stem] then
      table.insert(unpaired, stem .. "_L")
    end
  end
  for stem in pairs(right_stems) do
    if not left_stems[stem] then
      table.insert(unpaired, stem .. "_R")
    end
  end
  table.sort(unpaired)
  return unpaired
end

function M.lint_manifest(layers)
  local group_counts = init_group_counts()
  local errors = {}
  local warnings = {}

  if type(layers) ~= "table" or #layers == 0 then
    table.insert(errors, "Layer manifest is empty")
    return {
      valid = false,
      score = 0,
      errors = errors,
      warnings = warnings,
      group_counts = group_counts,
    }
  end

  local seen_names = {}
  local duplicate_names = {}
  local hygiene_warning_count = 0

  local has_face_base = false
  local eye_layer_count = 0
  local mouth_layer_count = 0
  local hair_layer_count = 0
  local has_hair_front = false
  local has_hair_back = false
  local body_layer_count = 0

  for i, layer in ipairs(layers) do
    local idx = i - 1
    local raw_name = type(layer.name) == "string" and layer.name or ""
    local trimmed_name = trim(raw_name)
    local display_name = #trimmed_name > 0 and trimmed_name or ("#" .. tostring(idx))

    -- 1. Layer name hygiene & duplicates
    if #trimmed_name == 0 then
      table.insert(errors, string.format("Layer #%d has an empty or whitespace-only name", idx))
    else
      if not M.is_valid_layer_name(raw_name) then
        table.insert(
          errors,
          string.format('Layer "%s" contains invalid characters or surrounding whitespace', display_name)
        )
      end
      if trimmed_name == "_L" or trimmed_name == "_R" then
        table.insert(
          errors,
          string.format('Symmetry layer "%s" is missing a base name before suffix', trimmed_name)
        )
      end
      if seen_names[trimmed_name] then
        duplicate_names[trimmed_name] = true
      else
        seen_names[trimmed_name] = true
      end
    end

    -- 2. Canonical 7-part group check
    local group_lc = trim(layer.group):lower()
    if #group_lc == 0 then
      table.insert(errors, string.format('Layer "%s" has an empty part group', display_name))
    else
      group_counts[group_lc] = (group_counts[group_lc] or 0) + 1
      if not CANONICAL_GROUP_SET[group_lc] then
        table.insert(
          errors,
          string.format('Layer "%s" uses unknown part group "%s"', display_name, group_lc)
        )
      end
    end

    -- 3. Nesting depth, opacity, and dimensions hygiene
    local depth = type(layer.depth) == "number" and layer.depth or 0
    if depth > M.MAX_NESTING_DEPTH then
      table.insert(
        warnings,
        string.format(
          'Excessive nesting depth (%d > %d) on layer "%s"',
          depth,
          M.MAX_NESTING_DEPTH,
          display_name
        )
      )
      hygiene_warning_count = hygiene_warning_count + 1
    end

    local opacity = layer.opacity
    if not is_valid_opacity(opacity) then
      table.insert(
        errors,
        string.format(
          'Out-of-range opacity (%s) on layer "%s" (expected 0.0..=1.0)',
          tostring(opacity),
          display_name
        )
      )
    elseif opacity == 0.0 then
      table.insert(warnings, string.format('Zero-opacity invisible layer: "%s"', display_name))
      hygiene_warning_count = hygiene_warning_count + 1
    end

    local width = type(layer.width) == "number" and layer.width or 0
    local height = type(layer.height) == "number" and layer.height or 0
    if width <= 0 or height <= 0 then
      table.insert(
        warnings,
        string.format('Zero-dimension layer (%dx%d): "%s"', width, height, display_name)
      )
      hygiene_warning_count = hygiene_warning_count + 1
    end

    -- 4. Essential rig layer coverage (visible layers only)
    if M.is_visible_layer(layer) and #trimmed_name > 0 then
      local name_lc = trimmed_name:lower()

      if (group_lc == "face" or group_lc == "head")
        and contains_any(name_lc, { "face", "skin", "head_base" })
      then
        has_face_base = true
      end

      if group_lc == "eyes"
        or contains_any(name_lc, { "eye", "iris", "sclera", "pupil", "eyelash" })
      then
        eye_layer_count = eye_layer_count + 1
      end

      if group_lc == "mouth" or contains_any(name_lc, { "mouth", "lip" }) then
        mouth_layer_count = mouth_layer_count + 1
      end

      if group_lc == "hair"
        or contains_any(name_lc, { "hair", "bang", "ahoge", "ponytail" })
      then
        hair_layer_count = hair_layer_count + 1
        if contains_any(name_lc, { "front", "bang", "side", "fringe" }) then
          has_hair_front = true
        end
        if contains_any(name_lc, { "back", "rear" }) then
          has_hair_back = true
        end
      end

      if group_lc == "body"
        or contains_any(name_lc, { "body", "torso", "neck", "chest", "outfit", "cloth" })
      then
        body_layer_count = body_layer_count + 1
      end
    end
  end

  local dup_list = {}
  for dup in pairs(duplicate_names) do
    table.insert(dup_list, dup)
  end
  table.sort(dup_list)
  for _, dup in ipairs(dup_list) do
    table.insert(errors, string.format('Duplicate layer name: "%s"', dup))
  end

  -- 5. Symmetry pairing (_L / _R)
  for _, unpaired in ipairs(M.find_unpaired_symmetry(layers)) do
    local counterpart
    if ends_with(unpaired, "_L") then
      counterpart = unpaired:sub(1, #unpaired - 2) .. "_R"
    elseif ends_with(unpaired, "_R") then
      counterpart = unpaired:sub(1, #unpaired - 2) .. "_L"
    end
    if counterpart then
      table.insert(
        errors,
        string.format(
          'Unpaired symmetry layer: "%s" is missing matching "%s"',
          unpaired,
          counterpart
        )
      )
    end
  end

  -- 6. Essential rig layer coverage & deterministic score (0..100)
  local coverage_score = 0

  if has_face_base then
    coverage_score = coverage_score + 20
  else
    table.insert(warnings, "Missing essential rig layer: face base (face/head group)")
  end

  if eye_layer_count == 0 then
    table.insert(warnings, "Missing essential rig layers: eyes")
  elseif eye_layer_count == 1 then
    coverage_score = coverage_score + 10
    table.insert(
      warnings,
      "Incomplete eye rig: provide paired _L/_R or open/closed/iris eye layers"
    )
  else
    coverage_score = coverage_score + 20
  end

  if mouth_layer_count == 0 then
    table.insert(warnings, "Missing essential rig layers: mouth")
  elseif mouth_layer_count == 1 then
    coverage_score = coverage_score + 10
    table.insert(
      warnings,
      "Incomplete mouth rig: separate open/closed or upper/lower mouth layers recommended"
    )
  else
    coverage_score = coverage_score + 20
  end

  if hair_layer_count == 0 then
    table.insert(warnings, "Missing essential rig layers: hair")
  elseif has_hair_front and has_hair_back then
    coverage_score = coverage_score + 20
  else
    coverage_score = coverage_score + 10
    table.insert(
      warnings,
      "Incomplete hair rig: include both front and back hair layers for head-turn parallax"
    )
  end

  if body_layer_count > 0 then
    coverage_score = coverage_score + 20
  else
    table.insert(warnings, "Missing essential rig layer: body")
  end

  local raw_score = coverage_score - (#errors * 10) - (hygiene_warning_count * 3)
  if raw_score < 0 then
    raw_score = 0
  elseif raw_score > 100 then
    raw_score = 100
  end

  return {
    valid = (#errors == 0),
    score = raw_score,
    errors = errors,
    warnings = warnings,
    group_counts = group_counts,
  }
end

function M.rig_readiness_score(layers)
  return M.lint_manifest(layers).score
end

return M
