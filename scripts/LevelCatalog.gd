class_name LevelCatalog
extends RefCounted
## Discovers the playable levels: every scene in res://scenes/levels/ is a level.
## Drop a new level scene there (root using LevelBase.gd, with `level_title` set)
## and it shows up in the main-menu drop-down — no code changes needed.
##
## Order: numbered "Level_NN" scenes first (natural order), then everything else
## alphabetically (sandboxes, test arenas…).

const LEVELS_DIR := "res://scenes/levels/"
const BRAND_PREFIX := "COOLORS — "


## Returns [{path, title, kicker, name, display}] for every level scene.
static func list_levels() -> Array[Dictionary]:
	var files := _scene_files(LEVELS_DIR)
	var numbered: Array[String] = []
	var others: Array[String] = []
	for f in files:
		if f.to_lower().begins_with("level"):
			numbered.append(f)
		else:
			others.append(f)
	var by_natural := func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0
	numbered.sort_custom(by_natural)
	others.sort_custom(by_natural)

	var out: Array[Dictionary] = []
	for f in numbered + others:
		var path := LEVELS_DIR.path_join(f)
		out.append(describe(path, read_level_title(path)))
	return out


## Builds the display info for one level. Titles look like
## "COOLORS — Level 01: Chromatic Divide" or "COOLORS — Test Sandbox (Mechanic
## Showcase & QA Arena)"; an empty title falls back to the file name.
static func describe(path: String, title: String) -> Dictionary:
	var parsed := parse_title(title if title.strip_edges() != "" else title_from_path(path))
	var display: String = parsed["name"]
	var subtitle := ""
	if parsed["kicker"] != "":
		if parsed["style"] == "numbered":
			display = "%s · %s" % [parsed["kicker"], parsed["name"]]
		else:
			subtitle = parsed["kicker"]
	return {
		"path": path,
		"title": title,
		"kicker": parsed["kicker"],
		"name": parsed["name"],
		"display": display,
		"subtitle": subtitle,
	}


## Splits a level title into {kicker, name, style}:
##   "Level 01: Chromatic Divide"                → kicker "Level 01", name "Chromatic Divide"
##   "Test Sandbox (Mechanic Showcase & QA Arena)" → kicker "Mechanic Showcase & QA Arena", name "Test Sandbox"
static func parse_title(title: String) -> Dictionary:
	var t := title.strip_edges()
	if t.begins_with(BRAND_PREFIX):
		t = t.substr(BRAND_PREFIX.length())
	var colon := t.find(": ")
	if colon != -1:
		return {"kicker": t.substr(0, colon), "name": t.substr(colon + 2), "style": "numbered"}
	var paren := t.find(" (")
	if paren != -1 and t.ends_with(")"):
		return {"kicker": t.substr(paren + 2, t.length() - paren - 3), "name": t.substr(0, paren), "style": "subtitle"}
	return {"kicker": "", "name": t, "style": "plain"}


## "res://scenes/levels/Level_02.tscn" → "Level 02".
static func title_from_path(path: String) -> String:
	return path.get_file().get_basename().replace("_", " ").strip_edges()


## Reads `level_title` from a level scene without instancing it (falls back to
## the LevelBase script default, then to "").
static func read_level_title(path: String) -> String:
	var packed := load(path) as PackedScene
	if packed == null:
		return ""
	var state := packed.get_state()
	if state.get_node_count() == 0:
		return ""
	var script_res: Script = null
	for i in state.get_node_property_count(0):
		var prop := state.get_node_property_name(0, i)
		if prop == &"level_title":
			return str(state.get_node_property_value(0, i))
		if prop == &"script":
			script_res = state.get_node_property_value(0, i) as Script
	if script_res != null:
		var default_value: Variant = script_res.get_property_default_value(&"level_title")
		if default_value != null:
			return str(default_value)
	return ""


static func _scene_files(dir: String) -> PackedStringArray:
	var names := PackedStringArray()
	# list_directory() also resolves exported (remapped/binary) resources.
	for entry in ResourceLoader.list_directory(dir):
		var file_name := entry.trim_suffix(".remap")
		if (file_name.ends_with(".tscn") or file_name.ends_with(".scn")) and not names.has(file_name):
			names.append(file_name)
	return names
