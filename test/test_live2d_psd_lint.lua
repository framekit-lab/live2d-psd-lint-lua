package.path = "src/?.lua;" .. package.path
local lint = require("live2d_psd_lint")

local complete = {
  { name = "Face_Base",    group = "face",        depth = 1, width = 1024, height = 1024, opacity = 1.0 },
  { name = "Eye_White_L",  group = "eyes",        depth = 2, width = 240,  height = 180,  opacity = 1.0 },
  { name = "Eye_White_R",  group = "eyes",        depth = 2, width = 240,  height = 180,  opacity = 1.0 },
  { name = "Brow_L",       group = "face",        depth = 2, width = 160,  height = 48,   opacity = 1.0 },
  { name = "Brow_R",       group = "face",        depth = 2, width = 160,  height = 48,   opacity = 1.0 },
  { name = "Mouth_Open",   group = "mouth",       depth = 2, width = 180,  height = 110,  opacity = 1.0 },
  { name = "Mouth_Closed", group = "mouth",       depth = 2, width = 180,  height = 60,   opacity = 1.0 },
  { name = "Hair_Front",   group = "hair",        depth = 1, width = 1024, height = 900,  opacity = 1.0 },
  { name = "Hair_Back",    group = "hair",        depth = 1, width = 1024, height = 1280, opacity = 1.0 },
  { name = "Body_Torso",   group = "body",        depth = 1, width = 1200, height = 1400, opacity = 1.0 },
  { name = "Ribbon_Pin",   group = "accessories", depth = 2, width = 200,  height = 150,  opacity = 0.95 },
}

local ok_report = lint.lint_manifest(complete)
assert(ok_report.valid == true, "expected complete manifest to be valid")
assert(ok_report.score == 100, "expected score 100, got " .. tostring(ok_report.score))
assert(#ok_report.errors == 0, "expected zero errors")
assert(#ok_report.warnings == 0, "expected zero warnings")
assert(ok_report.group_counts.eyes == 2, "expected 2 eye layers")

local empty_report = lint.lint_manifest({})
assert(empty_report.valid == false, "expected empty manifest to be invalid")
assert(empty_report.score == 0, "expected score 0 on empty manifest")

local broken = {
  { name = "Face_Base", group = "face",        depth = 1, width = 1024, height = 1024, opacity = 1.0 },
  { name = "Face_Base", group = "face",        depth = 1, width = 1024, height = 1024, opacity = 1.0 },
  { name = "Eye_L",     group = "eyes",        depth = 5, width = 240,  height = 180,  opacity = 1.0 },
  { name = "Bad/Name",  group = "unknown_grp", depth = 1, width = 0,    height = 100,  opacity = 0.0 },
}
local bad_report = lint.lint_manifest(broken)
assert(bad_report.valid == false, "expected broken manifest to be invalid")
assert(bad_report.score < 50, "expected degraded score on broken manifest")
local unpaired = lint.find_unpaired_symmetry(broken)
assert(#unpaired == 1 and unpaired[1] == "Eye_L", "expected Eye_L unpaired")

print("live2d_psd_lint lua tests passed")
