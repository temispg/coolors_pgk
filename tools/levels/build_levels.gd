extends SceneTree
## Generates the COOLORS level scenes from compact layout data:
##   • Level_01 "Chromatic Loop"     — "Hi" kill wall, Cyan 2 barrier, colour platforms, 3-zone wall
##   • Level_02 "Colour Lock"        — maze with 5 colour locks, 4 dead ends with recipe hints
##   • Level_03 "Stepping Stones"    — parkour over colour platforms with paint basins
##   • Level_04 "Colour Lock: Hard"  — the Level_02 maze with 0–255 colours
##   • Level_06 "Chromatic Dropper"  — vertical dropper funnel with colour platforms, black barriers, 1-person hole
##
## Run:  Godot --headless --path . --script res://tools/levels/build_levels.gd [-- Level_01 Level_02 …]
## (no names = build all). Re-run after changing the data below; the .tscn files
## are outputs — edit this script, not the scenes.

const CELL := 4.0
const WALL_H := 4.0
const WALL_T := 0.5

const OUTER_BOX := preload("res://scenes/prefabs/OuterBlackBox.tscn")


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var wanted := OS.get_cmdline_user_args()
	var ok := true
	if wanted.is_empty() or wanted.has("Level_01"):
		ok = _save(_build_chromatic_loop(), "res://scenes/levels/Level_01.tscn") and ok
	if wanted.is_empty() or wanted.has("Level_02"):
		ok = _save(_build_maze("Level_02", "COOLORS — Level 02: Colour Lock", MAZE_NORMAL), "res://scenes/levels/Level_02.tscn") and ok
	if wanted.is_empty() or wanted.has("Level_03"):
		ok = _save(_build_parkour(), "res://scenes/levels/Level_03.tscn") and ok
	if wanted.is_empty() or wanted.has("Level_04"):
		var hard := _build_maze("Level_04", "COOLORS — Level 04: Colour Lock: Hard", MAZE_HARD)
		hard.set("fine_color_mode", true)
		ok = _save(hard, "res://scenes/levels/Level_04.tscn") and ok
	if wanted.is_empty() or wanted.has("Level_06"):
		ok = _save(_build_dropper(), "res://scenes/levels/Level_06.tscn") and ok
	print("[build_levels] done, ok=", ok)
	quit(0 if ok else 1)


# ==============================================================================
# Shared scaffolding
# ==============================================================================

func _new_level(node_name: String, title: String, spawn_a: Vector3, spawn_b: Vector3, box_center: Vector3, box_size: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	root.set_script(load("res://scripts/LevelBase.gd"))
	root.set("level_title", title)

	var env := WorldEnvironment.new()
	env.name = "WorldEnvironment"
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.05, 0.05, 0.06)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.62
	env.environment = e
	root.add_child(env)

	var sun := DirectionalLight3D.new()
	sun.name = "DirectionalLight3D"
	sun.transform = Transform3D(Basis(Vector3(0.866025, 0, -0.5), Vector3(-0.353553, 0.707107, -0.612372), Vector3(0.353553, 0.707107, 0.612372)), Vector3(0, 14, 0))
	sun.light_energy = 0.45
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.22
	root.add_child(sun)

	var box := OUTER_BOX.instantiate()
	box.name = "OuterBlackBox"
	box.position = box_center
	box.set("box_size", box_size)
	root.add_child(box)

	var players := Node3D.new()
	players.name = "Players"
	root.add_child(players)
	var spawner := MultiplayerSpawner.new()
	spawner.name = "MultiplayerSpawner"
	spawner.spawn_path = NodePath("../Players")
	root.add_child(spawner)

	var spawns := Node3D.new()
	spawns.name = "Spawns"
	root.add_child(spawns)
	for pair in [["SpawnP1", spawn_a], ["SpawnP2", spawn_b]]:
		var m := Marker3D.new()
		m.name = pair[0]
		m.position = pair[1]
		spawns.add_child(m)
	return root


func _group(parent: Node, node_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	parent.add_child(n)
	return n


func _block(parent: Node, node_name: String, size: Vector3, pos: Vector3) -> SolidWhiteBlock:
	var b := SolidWhiteBlock.new()
	b.name = node_name
	b.block_size = size
	b.tint_color = Color(0.97, 0.97, 0.98)
	b.position = pos
	parent.add_child(b)
	return b


func _sign(parent: Node, node_name: String, pos: Vector3, yaw: float, eyebrow: String, title: String, body: String,
		recipe: PackedInt32Array = PackedInt32Array(), fine := false, freestanding := false, size := Vector2(3.0, 1.4)) -> LevelSign:
	var s := LevelSign.new()
	s.name = node_name
	s.position = pos
	s.rotation.y = yaw
	s.eyebrow = eyebrow
	s.title = title
	s.body = body
	s.recipe = recipe
	s.fine_recipe = fine
	s.freestanding = freestanding
	s.board_size = size
	parent.add_child(s)
	return s


func _own_all(root: Node, node: Node) -> void:
	for c in node.get_children():
		c.owner = root
		if c.scene_file_path == "":
			_own_all(root, c)


func _save(root: Node, path: String) -> bool:
	_own_all(root, root)
	var packed := PackedScene.new()
	var err := packed.pack(root)
	root.free()
	if err != OK:
		push_error("pack failed for %s: %d" % [path, err])
		return false
	err = ResourceSaver.save(packed, path)
	if err != OK:
		push_error("save failed for %s: %d" % [path, err])
		return false
	print("[build_levels] saved ", path)
	return true


# ==============================================================================
# Colour-lock maze (Level_02, Level_04)
# ==============================================================================
# Grid: x → east, z → south (players walk north, towards −z). One cell = 4 m.
# Main route with locks L1..L5 (each lock sits in a north–south corridor cell),
# four L-shaped dead ends (each ends with a recipe hint for a later lock).

const MAZE_MAIN := [
	Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0),          # start room
	Vector2i(0, -1), Vector2i(0, -2), Vector2i(0, -3),         # L1 at (0,-2)
	Vector2i(0, -4), Vector2i(1, -4), Vector2i(2, -4),
	Vector2i(2, -5), Vector2i(2, -6), Vector2i(2, -7),         # L2 at (2,-5)
	Vector2i(1, -7), Vector2i(0, -7), Vector2i(-1, -7),
	Vector2i(-1, -8), Vector2i(-1, -9), Vector2i(-1, -10),     # L3 at (-1,-8)
	Vector2i(0, -10), Vector2i(1, -10),
	Vector2i(1, -11), Vector2i(1, -12), Vector2i(1, -13),      # L4 at (1,-11)
	Vector2i(1, -14),                                          # L5 at (1,-14)
	Vector2i(0, -15), Vector2i(1, -15), Vector2i(2, -15),      # finish room
	Vector2i(0, -16), Vector2i(1, -16), Vector2i(2, -16),
]
const MAZE_LOCK_CELLS := [Vector2i(0, -2), Vector2i(2, -5), Vector2i(-1, -8), Vector2i(1, -11), Vector2i(1, -14)]
## Dead ends: cells in walking order; the hint hangs on the far wall of the last one.
const MAZE_DEAD_ENDS := [
	[Vector2i(-1, -3), Vector2i(-2, -3), Vector2i(-2, -2)],
	[Vector2i(3, -6), Vector2i(4, -6), Vector2i(4, -7)],
	[Vector2i(-2, -9), Vector2i(-3, -9), Vector2i(-3, -10)],
	[Vector2i(2, -12), Vector2i(3, -12), Vector2i(3, -11)],
]

## Normal maze: tier colours (0–3) and dead-end recipe hints.
const MAZE_NORMAL := {
	"fine": false,
	"locks": [Vector3i(2, 0, 0), Vector3i(0, 3, 0), Vector3i(3, 0, 3), Vector3i(0, 2, 3), Vector3i(1, 2, 3)],
	"hints": [
		{"title": "Two inks, one door", "body": "Cyan and yellow print green.",
			"recipe": [3, 0, 0, 0, 0, 3, 3, 0, 3]},
		{"title": "Warm it up", "body": "Lighter magenta plus full yellow.",
			"recipe": [0, 2, 0, 0, 0, 3, 0, 2, 3]},
		{"title": "All three inks", "body": "A little cyan, more magenta, full yellow.",
			"recipe": [1, 0, 0, 0, 2, 0, 0, 0, 3, 1, 2, 3]},
		{"title": "Start light", "body": "Inks only ever add up. Mix from the lightest and use the reset plate if you overshoot.",
			"recipe": [1, 0, 0, 0, 2, 0, 1, 2, 0]},
	],
	"intro": "Paint each door until it matches the swatch on its post. Too much ink? Step on the plate in front of the door.",
}


## Hard maze: the same layout with 0–255 colours (±10 tolerance). Hints give
## rough ranges only — the doors still have to be found by "under / over".
const MAZE_HARD := {
	"fine": true,
	"locks": [Vector3i(170, 0, 0), Vector3i(0, 0, 110), Vector3i(220, 0, 140), Vector3i(0, 120, 200), Vector3i(90, 150, 230)],
	"hints": [
		{"title": "Mint, roughly", "body": "Cyan high (about 200–240), yellow in the middle (about 110–170).",
			"recipe": [210, 0, 0, 0, 0, 150, 210, 0, 150]},
		{"title": "Something orange", "body": "Magenta around half (about 90–150), yellow strong (about 180–230).",
			"recipe": [0, 130, 0, 0, 0, 190, 0, 130, 190]},
		{"title": "Earthy brown", "body": "All three: cyan low (60–120), magenta mid (120–180), yellow high (210–250).",
			"recipe": [80, 0, 0, 0, 160, 0, 0, 0, 225, 80, 160, 225]},
		{"title": "Creep up on it", "body": "Inks only add up. Climb from below with the wheel (Shift for single steps); if the door says too much, reset.",
			"recipe": []},
	],
	"intro": "Same maze, finer inks: every channel runs 0–255. Wheel ±5, Shift + wheel ±1, R +1. Within ±10 of the swatch counts as a match.",
}


func _cell_center(c: Vector2i) -> Vector3:
	return Vector3(c.x * CELL, 0.0, c.y * CELL)


func _build_maze(node_name: String, title: String, data: Dictionary) -> Node3D:
	var open := {}
	for c in MAZE_MAIN:
		open[c] = true
	for branch in MAZE_DEAD_ENDS:
		for c in branch:
			open[c] = true

	var min_c := Vector2i(999, 999)
	var max_c := Vector2i(-999, -999)
	for c in open.keys():
		min_c = Vector2i(mini(min_c.x, c.x), mini(min_c.y, c.y))
		max_c = Vector2i(maxi(max_c.x, c.x), maxi(max_c.y, c.y))
	var lo := Vector3(min_c.x * CELL - CELL, 0.0, min_c.y * CELL - CELL)
	var hi := Vector3(max_c.x * CELL + CELL, 0.0, max_c.y * CELL + CELL)
	var mid := (lo + hi) * 0.5
	var span := hi - lo

	var root := _new_level(node_name, title,
		Vector3(-0.9, 0.05, 0.6), Vector3(0.9, 0.05, 0.6),
		Vector3(mid.x, 6.0, mid.z), Vector3(span.x + 8.0, 20.0, span.z + 8.0))

	var arch := _group(root, "Architecture")
	_block(arch, "Floor", Vector3(span.x, 1.0, span.z), Vector3(mid.x, -0.5, mid.z))

	# Walls on every open/closed cell edge.
	var walls := _group(arch, "Walls")
	var dirs := [Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0)]
	var n := 0
	for c in open.keys():
		for d in dirs:
			if open.has(c + d):
				continue
			var centre := _cell_center(c) + Vector3(d.x, 0.0, d.y) * (CELL * 0.5) + Vector3(0.0, WALL_H * 0.5, 0.0)
			var size := Vector3(CELL + WALL_T, WALL_H, WALL_T) if d.x == 0 else Vector3(WALL_T, WALL_H, CELL + WALL_T)
			_block(walls, "Wall%d" % n, size, centre)
			n += 1

	# Colour locks with their reset plates (doors face south = the approach side).
	var fine: bool = data["fine"]
	var locks := _group(root, "Locks")
	for i in MAZE_LOCK_CELLS.size():
		var cell: Vector2i = MAZE_LOCK_CELLS[i]
		var lock := ColorLock.new()
		lock.name = "Lock%d" % (i + 1)
		lock.fine = fine
		lock.target_cmy = data["locks"][i]
		# Fits between the corridor walls so the swatch on the post stays visible.
		lock.opening_width = CELL - WALL_T
		lock.wall_height = WALL_H
		lock.position = _cell_center(cell)
		locks.add_child(lock)
		var plate := ResetPlate.new()
		plate.name = "ResetPlate%d" % (i + 1)
		plate.position = _cell_center(cell) + Vector3(0.0, 0.0, 1.7)
		plate.target = NodePath("../Lock%d" % (i + 1))
		locks.add_child(plate)

	# Dead-end hints on the far wall of each dead end.
	var hints := _group(root, "Hints")
	for i in MAZE_DEAD_ENDS.size():
		var branch: Array = MAZE_DEAD_ENDS[i]
		var last: Vector2i = branch[branch.size() - 1]
		var prev: Vector2i = branch[branch.size() - 2]
		var dir := last - prev
		var wall_dir := Vector3(dir.x, 0.0, dir.y)
		var hint: Dictionary = data["hints"][i]
		var pos := _cell_center(last) + wall_dir * (CELL * 0.5 - WALL_T * 0.5 - 0.06) + Vector3(0.0, 1.0, 0.0)
		_sign(hints, "Hint%d" % (i + 1), pos, atan2(-wall_dir.x, -wall_dir.z),
			"DEAD END  ·  HINT", hint["title"], hint["body"], PackedInt32Array(hint["recipe"]), fine, false, Vector2(3.0, 1.5))

	# Start sign on the north wall of the start room's west cell.
	var parsed := LevelCatalog.parse_title(title)
	_sign(root, "IntroSign", _cell_center(Vector2i(-1, 0)) + Vector3(0.0, 0.9, -CELL * 0.5 + WALL_T * 0.5 + 0.06), 0.0,
		str(parsed["kicker"]).to_upper(), str(parsed["name"]), data["intro"],
		PackedInt32Array(), fine, false, Vector2(3.2, 1.5))

	# Rainbow finish in the last room.
	var goal := GoalZone.new()
	goal.name = "GoalZone"
	goal.pad_size = Vector3(7.0, 0.2, 5.0)
	goal.position = _cell_center(Vector2i(1, -15)) + Vector3(0.0, 0.1, -CELL * 0.5)
	root.add_child(goal)
	return root


# ==============================================================================
# Parkour (Level_03 "Stepping Stones")
# ==============================================================================
# Stations from start to finish: "W" = white island (paint basin + reset plate,
# optional checkpoint index), "C" = colour platform (solid only for matching
# legs). Positions are platform-top centres. 15 jumps from the start island to
# the rainbow finish; 15 m of abyss below ends on the lethal black floor.

const PARKOUR := [
	{"kind": "W", "pos": Vector3(0.0, 0.0, 0.0), "start": true},
	{"kind": "C", "pos": Vector3(0.0, 0.3, -6.0), "cmy": Vector3i(3, 0, 0)},
	{"kind": "W", "pos": Vector3(1.5, 0.0, -11.8)},
	{"kind": "C", "pos": Vector3(1.5, 0.4, -17.6), "cmy": Vector3i(0, 0, 3)},
	{"kind": "W", "pos": Vector3(0.0, 0.2, -23.4), "checkpoint": 1},
	{"kind": "C", "pos": Vector3(-1.5, 0.5, -29.2), "cmy": Vector3i(0, 2, 0)},
	{"kind": "W", "pos": Vector3(-1.5, 0.2, -35.0)},
	{"kind": "C", "pos": Vector3(0.0, 0.6, -40.9), "cmy": Vector3i(3, 0, 3)},
	{"kind": "W", "pos": Vector3(1.5, 0.4, -46.8), "checkpoint": 2},
	{"kind": "C", "pos": Vector3(1.5, 0.8, -52.8), "cmy": Vector3i(0, 3, 3)},
	{"kind": "W", "pos": Vector3(0.0, 0.5, -58.8)},
	{"kind": "C", "pos": Vector3(-1.5, 0.9, -64.8), "cmy": Vector3i(3, 3, 0)},
	{"kind": "W", "pos": Vector3(-1.5, 0.6, -70.9), "checkpoint": 3},
	{"kind": "C", "pos": Vector3(0.0, 1.0, -77.0), "cmy": Vector3i(2, 0, 3)},
	{"kind": "W", "pos": Vector3(1.5, 0.7, -83.1)},
	{"kind": "F", "pos": Vector3(1.5, 0.9, -89.2)},
]
const ISLAND := Vector3(4.2, 0.5, 4.2)
const START_ISLAND := Vector3(6.0, 0.5, 6.4)
const PLATFORM := Vector3(2.6, 0.4, 2.6)


func _build_parkour() -> Node3D:
	var first: Vector3 = PARKOUR[0]["pos"]
	var last: Vector3 = PARKOUR[PARKOUR.size() - 1]["pos"]
	var mid_z := (first.z + last.z) * 0.5
	var root := _new_level("Level_03", "COOLORS — Level 03: Stepping Stones",
		Vector3(-0.9, 0.05, 1.8), Vector3(0.9, 0.05, 1.8),
		Vector3(0.0, 0.0, mid_z), Vector3(40.0, 30.0, absf(last.z - first.z) + 24.0))
	var course := _group(root, "Course")

	var island_no := 0
	var platform_no := 0
	for station in PARKOUR:
		var pos: Vector3 = station["pos"]
		match station["kind"]:
			"W":
				island_no += 1
				var is_start := bool(station.get("start", false))
				var island := _group(course, "Island%02d" % island_no)
				island.position = pos
				var size := START_ISLAND if is_start else ISLAND
				_block(island, "Ground", size, Vector3(0.0, -size.y * 0.5, 0.0))
				var basin := PaintBasin.new()
				basin.name = "Basin"
				basin.position = Vector3(-0.85, 0.0, -0.2)
				island.add_child(basin)
				var plate := ResetPlate.new()
				plate.name = "ResetPlate"
				plate.plate_size = 1.1
				plate.position = Vector3(1.0, 0.0, 0.3)
				plate.target = NodePath("../Basin")
				island.add_child(plate)
				if station.has("checkpoint"):
					var cp := Checkpoint.new()
					cp.name = "Checkpoint"
					cp.index = int(station["checkpoint"])
					cp.area_size = Vector3(size.x, 2.4, size.z)
					cp.beacon_offset = Vector3(-size.x * 0.5 + 0.35, 0.0, -size.z * 0.5 + 0.35)
					island.add_child(cp)
				if is_start:
					# Front-left corner of the start island, turned towards the spawns.
					_sign(island, "IntroSign", Vector3(-2.15, 0.0, -1.7), deg_to_rad(28.0),
						"LEVEL 03", "Stepping Stones",
						"Colour platforms only hold you if your legs match. Paint the basin, step in, then jump.",
						PackedInt32Array(), false, true, Vector2(2.55, 1.4))
			"C":
				platform_no += 1
				var platform := ColorPlatform.new()
				platform.name = "Platform%02d" % platform_no
				platform.cmy = station["cmy"]
				platform.size = PLATFORM
				platform.position = pos - Vector3(0.0, PLATFORM.y * 0.5, 0.0)
				course.add_child(platform)
			"F":
				var goal := GoalZone.new()
				goal.name = "GoalZone"
				goal.pad_size = Vector3(5.0, 0.3, 5.0)
				goal.solid = true
				goal.position = pos - Vector3(0.0, 0.15, 0.0)
				root.add_child(goal)
	return root


# ==============================================================================
# Chromatic Loop (Level_01)
# ==============================================================================
# C-shaped loop around a 22 m unjumpable central abyss with open sightlines from
# Spawn to the diamond Finish:
#   1) Spawn facing south at sticking-out 3D black "Hi" kill letters.
#   2) East corridor through a Cyan 2/3 (2,0,0) barrier, followed by black
#      "ENTER" wall lettering reminding players to reset colours.
#   3) North parkour lane of 4 solid platforms over the abyss:
#      Yellow (0,0,3) -> Red (0,3,3) -> White -> Green (3,0,3).
#   4) West corridor through a 3-band body-zone wall:
#      Legs Cyan 3/3, Torso Magenta 3/3, Head Yellow 3/3.
#   5) Visible diamond rainbow finish pad directly across the abyss from Spawn.

func _build_chromatic_loop() -> Node3D:
	var root := _new_level(
		"Level_01",
		"COOLORS — Level 01: Chromatic Loop",
		Vector3(-1.2, 0.05, 1.0),
		Vector3(1.2, 0.05, 1.0),
		Vector3(8.0, 0.0, -11.0),
		Vector3(56.0, 30.0, 64.0)
	)

	# Orient both spawn cameras south (+Z) straight towards the sticking-out "Hi".
	for spawn_name in ["SpawnP1", "SpawnP2"]:
		var marker := root.get_node("Spawns/%s" % spawn_name) as Marker3D
		if marker != null:
			marker.rotation.y = PI

	var arch := _group(root, "Architecture")
	var wall_tint := Color(0.94, 0.94, 0.96)

	# Floors (top surface flush at y = 0.0).
	_block(arch, "SpawnFloor", Vector3(8.0, 1.0, 9.0), Vector3(0.0, -0.5, 2.5))
	_block(arch, "EastCorridorFloor", Vector3(16.0, 1.0, 4.5), Vector3(12.0, -0.5, 0.25))
	_block(arch, "TopCorridorFloor", Vector3(18.0, 1.0, 4.5), Vector3(11.0, -0.5, -26.25))

	# Outer & inner corridor walls (y = -1.0..+5.0, flush with the bottom of the
	# 1.0 m floor slabs; Spawn's north edge stays open over the deep pit so the
	# Finish is clearly visible from the start).
	var walls := [
		["SpawnWestWall", Vector3(0.5, 6.0, 9.5), Vector3(-4.25, 2.0, 2.75)],
		["SpawnSouthWall", Vector3(8.0, 6.0, 0.5), Vector3(0.0, 2.0, 7.25)],
		["SpawnEastSouthWall", Vector3(0.5, 6.0, 5.0), Vector3(4.25, 2.0, 5.0)],
		["EastCorridorSouthWall", Vector3(15.5, 6.0, 0.5), Vector3(12.25, 2.0, 2.75)],
		["EastCorridorNorthWall", Vector3(11.0, 6.0, 0.5), Vector3(9.5, 2.0, -2.25)],
		["PlatformWestWall", Vector3(0.5, 6.0, 22.0), Vector3(15.25, 2.0, -13.0)],
		["OuterEastWall", Vector3(0.5, 6.0, 32.0), Vector3(20.25, 2.0, -13.0)],
		["TopCorridorNorthWall", Vector3(18.0, 6.0, 0.5), Vector3(11.0, 2.0, -28.75)],
		["TopCorridorSouthWall", Vector3(13.0, 6.0, 0.5), Vector3(8.5, 2.0, -23.75)],
		["ThreeColorLintel", Vector3(0.5, 2.8, 4.5), Vector3(10.0, 3.6, -26.25)],
	]
	for w in walls:
		var wb := _block(arch, w[0], w[1], w[2])
		wb.tint_color = wall_tint

	# Purely visual hairline mullions separating the 3 coloured bands cleanly
	# while preserving 0.06 m physical clearance around Legs / Torso / Head zones.
	var mullion_mat := StandardMaterial3D.new()
	mullion_mat.albedo_color = Color(0.96, 0.96, 0.97)
	mullion_mat.roughness = 0.95
	mullion_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	for pair in [["ThreeColorDivider1", Vector3(0.47, 0.12, 4.5), Vector3(10.0, 0.60, -26.25)],
			["ThreeColorDivider2", Vector3(0.47, 0.13, 4.5), Vector3(10.0, 1.355, -26.25)]]:
		var mi := MeshInstance3D.new()
		mi.name = pair[0]
		var bm := BoxMesh.new()
		bm.size = pair[1]
		mi.mesh = bm
		mi.position = pair[2]
		mi.material_override = mullion_mat
		arch.add_child(mi)

	var puzzles := _group(root, "PuzzleElements")

	# 1) Sticking-out 3D pitch-black "Hi" letters on the south spawn wall.
	# Facing +Z from Spawn, screen-left is +X ("H") and screen-right is -X ("i").
	var black_scene: PackedScene = load("res://scenes/prefabs/BlackKillZone.tscn")
	var hi_group := _group(puzzles, "HiLetters")
	var hi_parts := [
		["Hi_H_Left", Vector3(0.40, 2.50, 0.85), Vector3(1.20, 1.25, 6.575)],
		["Hi_H_Right", Vector3(0.40, 2.50, 0.85), Vector3(-0.10, 1.25, 6.575)],
		["Hi_H_Bar", Vector3(0.90, 0.38, 0.85), Vector3(0.55, 1.25, 6.575)],
		["Hi_i_Stem", Vector3(0.40, 1.64, 0.85), Vector3(-1.15, 0.82, 6.575)],
		["Hi_i_Dot", Vector3(0.44, 0.44, 0.85), Vector3(-1.15, 2.22, 6.575)],
	]
	for part in hi_parts:
		var kz := black_scene.instantiate()
		kz.name = part[0]
		kz.position = part[2]
		kz.set("zone_size", part[1])
		kz.set("kill_reason", "Black 'Hi'")
		hi_group.add_child(kz)

	# 2) First barrier wall: Cyan 2/3 (2,0,0) across the east corridor.
	var obs_scene: PackedScene = load("res://scenes/prefabs/ColoredObstacle.tscn")
	var cyan_wall := obs_scene.instantiate()
	cyan_wall.name = "Stage1_Cyan2Wall"
	cyan_wall.position = Vector3(11.5, 2.5, 0.25)
	cyan_wall.set("cmy_color", Vector3i(2, 0, 0))
	cyan_wall.set("obstacle_size", Vector3(0.45, 5.0, 4.5))
	cyan_wall.set("show_cmy_label", false)
	puzzles.add_child(cyan_wall)

	# 3) Four walkable platforms heading north over the abyss (2.0 m gaps):
	#    Yellow -> Red -> White -> Green.
	var plats := _group(puzzles, "Platforms")
	var plat_size := Vector3(3.2, 0.4, 3.0)
	for entry in [
		["Platform01_Yellow", Vector3i(0, 0, 3), -5.5],
		["Platform02_Red", Vector3i(0, 3, 3), -10.5],
		["Platform04_Green", Vector3i(3, 0, 3), -20.5],
	]:
		var cp := ColorPlatform.new()
		cp.name = entry[0]
		cp.cmy = entry[1]
		cp.size = plat_size
		cp.position = Vector3(17.75, -0.2, entry[2])
		plats.add_child(cp)

	var white_plat := _block(plats, "Platform03_White", plat_size, Vector3(17.75, -0.2, -15.5))
	white_plat.tint_color = Color(0.98, 0.98, 0.99)

	# 4) Three-colour body-zone wall in the top corridor:
	#    Legs = Cyan 3/3, Torso = Magenta 3/3, Head = Yellow 3/3.
	var tri_group := _group(puzzles, "ThreeColorWall")
	var bands := [
		["ThreeColor_LegsCyan", Vector3i(3, 0, 0), Vector3(0.45, 0.54, 4.5), Vector3(10.0, 0.27, -26.25)],
		["ThreeColor_TorsoMagenta", Vector3i(0, 3, 0), Vector3(0.45, 0.63, 4.5), Vector3(10.0, 0.975, -26.25)],
		["ThreeColor_HeadYellow", Vector3i(0, 0, 3), Vector3(0.45, 0.78, 4.5), Vector3(10.0, 1.81, -26.25)],
	]
	for b in bands:
		var band := obs_scene.instantiate()
		band.name = b[0]
		band.position = b[3]
		band.set("cmy_color", b[1])
		band.set("obstacle_size", b[2])
		band.set("show_cmy_label", false)
		tri_group.add_child(band)

	# 5) Visible diamond finish platform across the central abyss from Spawn.
	var goal := GoalZone.new()
	goal.name = "GoalZone"
	goal.pad_size = Vector3(4.6, 0.3, 4.6)
	goal.solid = true
	goal.required_players = 2
	goal.victory_message = "LEVEL 01 COMPLETE! Both players mastered Chromatic Loop!"
	goal.position = Vector3(-0.5, -0.13, -26.25)
	goal.rotation.y = PI * 0.25
	puzzles.add_child(goal)

	# Floating hollow diamond frame above the finish pad so it silhouettes clearly
	# from Spawn across the 22 m pit.
	var beacon := _group(puzzles, "FinishDiamondBeacon")
	beacon.position = Vector3(-0.5, 3.85, -26.25)
	beacon.rotation.z = PI * 0.25
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.98, 0.98, 0.99)
	frame_mat.emission_enabled = true
	frame_mat.emission = Color(0.95, 0.95, 0.98)
	frame_mat.emission_energy_multiplier = 0.45
	frame_mat.roughness = 0.85
	for bar in [
		["BarTop", Vector3(1.75, 0.14, 0.14), Vector3(0.0, 0.805, 0.0)],
		["BarBottom", Vector3(1.75, 0.14, 0.14), Vector3(0.0, -0.805, 0.0)],
		["BarLeft", Vector3(0.14, 1.75, 0.14), Vector3(-0.805, 0.0, 0.0)],
		["BarRight", Vector3(0.14, 1.75, 0.14), Vector3(0.805, 0.0, 0.0)],
	]:
		var bm_node := MeshInstance3D.new()
		bm_node.name = bar[0]
		var bm := BoxMesh.new()
		bm.size = bar[1]
		bm_node.mesh = bm
		bm_node.position = bar[2]
		bm_node.material_override = frame_mat
		beacon.add_child(bm_node)

	# 6) Bold black "Enter" wall lettering after the Cyan 2 barrier (coloured barriers stay pure colour).
	var signage := _group(root, "Signage")
	var display_font: Font = load("res://assets/fonts/display_black.tres")
	var dark_ink := Color(0.02, 0.02, 0.03, 1.0)
	for spec in [
		["EnterEastWord", "Enter", display_font, 120, 0.0085, Vector3(19.96, 2.5, 0.25), -PI * 0.5, dark_ink],
		["EnterSouthWord", "Enter", display_font, 120, 0.0085, Vector3(15.8, 2.5, 2.46), PI, dark_ink],
	]:
		var lbl := Label3D.new()
		lbl.name = spec[0]
		lbl.text = spec[1]
		lbl.font = spec[2]
		lbl.font_size = spec[3]
		lbl.pixel_size = spec[4]
		lbl.position = spec[5]
		lbl.rotation.y = spec[6]
		lbl.modulate = spec[7]
		lbl.outline_size = 0
		lbl.shaded = false
		lbl.double_sided = false
		signage.add_child(lbl)

	return root


# ==============================================================================
# Chromatic Dropper (Level_06)
# ==============================================================================
# Tall 80 m vertical tapering funnel shaft (Minecraft Dropper style):
#   • Start ledge at top-west (y = 80.0) looking east across the narrowing abyss.
#   • 8 descending spiral platforms across rich CMY colour combinations:
#       Yellow (0,0,3) -> Orange (0,1,3) -> Red (0,3,3) -> Mid White breather ->
#       Purple (1,3,0) -> Blue (3,3,0) -> Cyan 2/3 (2,0,0) -> Spring Lime (2,0,3).
#   • 8 staggered lethal black barriers (BlackKillZone) blocking shortcuts and
#     framing the drop chutes.
#   • Final lethal Green (3,0,3) lid at y = 4.0 covering the finish chamber
#     except a single-person 1.35 m x 1.35 m centre hole directly above the
#     glowing rainbow GoalZone at y = 0.0.

func _build_dropper() -> Node3D:
	var root := _new_level(
		"Level_06",
		"COOLORS — Level 06: Chromatic Dropper",
		Vector3(-7.4, 80.05, -1.2),
		Vector3(-7.4, 80.05, 1.2),
		Vector3(0.0, 44.0, 0.0),
		Vector3(54.0, 120.0, 54.0)
	)

	# Both players spawn facing east (+X) out over the dropper funnel.
	for spawn_name in ["SpawnP1", "SpawnP2"]:
		var marker := root.get_node("Spawns/%s" % spawn_name) as Marker3D
		if marker != null:
			marker.rotation.y = -PI * 0.5

	var arch := _group(root, "Architecture")
	var wall_tint := Color(0.94, 0.94, 0.96)
	var theta := atan2(7.0, 80.0)

	# Start ledge (top-west, y = 80.0) and bottom finish floor (y = 0.0).
	_block(arch, "StartLedge", Vector3(6.8, 1.0, 7.0), Vector3(-7.2, 79.5, 0.0))
	_block(arch, "FinishFloor", Vector3(8.0, 1.0, 8.0), Vector3(0.0, -0.5, 0.0))

	# 4-sided tapering funnel walls (inner half-width: 10.5 m at y=80 -> 3.5 m at y=0).
	var east_w := _block(arch, "EastFunnelWall", Vector3(0.8, 87.332, 24.0), Vector3(7.6172, 42.4651, 0.0))
	east_w.rotation.z = -theta
	east_w.tint_color = wall_tint

	var west_w := _block(arch, "WestFunnelWall", Vector3(0.8, 87.332, 24.0), Vector3(-7.6172, 42.4651, 0.0))
	west_w.rotation.z = theta
	west_w.tint_color = wall_tint

	var south_w := _block(arch, "SouthFunnelWall", Vector3(24.0, 87.332, 0.8), Vector3(0.0, 42.4651, 7.6172))
	south_w.rotation.x = theta
	south_w.tint_color = wall_tint

	var north_w := _block(arch, "NorthFunnelWall", Vector3(24.0, 87.332, 0.8), Vector3(0.0, 42.4651, -7.6172))
	north_w.rotation.x = -theta
	north_w.tint_color = wall_tint

	var puzzles := _group(root, "PuzzleElements")

	# 9 descending spiral platforms forming a full-spectrum clockwise descent:
	# Warm chain (Yellow -> Orange -> Red) -> neutral White mid-ledge ->
	# Cool/mixed chain (Magenta -> Purple -> Blue -> Cyan -> Lime).
	var plats := _group(puzzles, "Platforms")
	for entry in [
		["Platform01_Yellow", Vector3i(0, 0, 3), Vector3(5.0, 0.7, 5.0), Vector3(3.6, 72.65, -4.0)],
		["Platform02_Orange", Vector3i(0, 1, 3), Vector3(4.8, 0.7, 4.8), Vector3(4.4, 65.15, 4.2)],
		["Platform03_Red", Vector3i(0, 3, 3), Vector3(4.8, 0.7, 4.8), Vector3(-4.0, 57.65, 4.0)],
		["Platform05_Magenta", Vector3i(0, 3, 0), Vector3(4.4, 0.7, 4.4), Vector3(2.8, 42.65, -3.0)],
		["Platform06_Purple", Vector3i(1, 3, 0), Vector3(4.2, 0.7, 4.2), Vector3(2.6, 35.15, 2.6)],
		["Platform07_Blue", Vector3i(3, 3, 0), Vector3(4.0, 0.7, 4.0), Vector3(-2.4, 27.65, 2.4)],
		["Platform08_Cyan", Vector3i(2, 0, 0), Vector3(3.8, 0.7, 3.8), Vector3(-2.1, 20.15, -2.1)],
		["Platform09_Lime", Vector3i(2, 0, 3), Vector3(3.4, 0.7, 3.4), Vector3(1.8, 12.65, -1.8)],
	]:
		var cp := ColorPlatform.new()
		cp.name = entry[0]
		cp.cmy = entry[1]
		cp.size = entry[2]
		cp.position = entry[3]
		plats.add_child(cp)

	var mid_white := _block(plats, "Platform04_MidWhite", Vector3(4.6, 0.7, 4.6), Vector3(-3.8, 50.15, -3.8))
	mid_white.tint_color = Color(0.98, 0.98, 0.99)

	# 9 sleek lethal pitch-black barriers staggered down the 80 m shaft, blocking
	# direct drop shortcuts and centre-column cheese without crowding valid jumps.
	var black_scene: PackedScene = load("res://scenes/prefabs/BlackKillZone.tscn")
	var barriers := _group(puzzles, "BlackBarriers")
	for spec in [
		["BlackBarrier01_UpperWest", Vector3(-7.0, 69.5, 2.4), Vector3(4.2, 0.8, 3.2), 0.0],
		["BlackBarrier02_UpperCenter", Vector3(-0.8, 61.5, -4.0), Vector3(4.4, 0.8, 2.8), -5.0],
		["BlackBarrier03_MidEast", Vector3(4.4, 53.5, 4.0), Vector3(4.8, 0.8, 3.2), 0.0],
		["BlackBarrier04_CenterAntiCheese", Vector3(0.0, 46.5, 0.75), Vector3(3.4, 0.8, 2.9), 5.0],
		["BlackBarrier05_MidWest", Vector3(-3.6, 39.0, 2.8), Vector3(4.4, 0.8, 3.0), 0.0],
		["BlackBarrier06_LowerNorth", Vector3(0.4, 31.5, -3.2), Vector3(4.2, 0.8, 2.6), -5.0],
		["BlackBarrier07_LowerEast", Vector3(2.6, 24.0, 2.4), Vector3(3.8, 0.8, 3.0), 0.0],
		["BlackBarrier08_FinalSouth", Vector3(0.0, 8.5, 2.7), Vector3(7.4, 0.8, 2.2), 0.0],
		["BlackBarrier09_FinalWest", Vector3(-2.7, 8.5, -0.8), Vector3(2.2, 0.8, 4.8), 0.0],
	]:
		var bz := black_scene.instantiate()
		bz.name = spec[0]
		bz.position = spec[1]
		bz.rotation.z = deg_to_rad(spec[3])
		bz.set("zone_size", spec[2])
		bz.set("kill_reason", "Black Dropper Barrier")
		barriers.add_child(bz)

	# Final Green (3,0,3) lid covering the finish chamber at y = 4.0 with a tight
	# 1.35 m x 1.35 m single-person hole dead-centre over GoalZone.
	var obs_scene: PackedScene = load("res://scenes/prefabs/ColoredObstacle.tscn")
	var green_lid := _group(puzzles, "FinalGreenPlatform")
	for slab in [
		["FinalGreen_West", Vector3(3.725, 0.8, 8.8), Vector3(-2.5375, 4.0, 0.0)],
		["FinalGreen_East", Vector3(3.725, 0.8, 8.8), Vector3(2.5375, 4.0, 0.0)],
		["FinalGreen_North", Vector3(1.35, 0.8, 3.725), Vector3(0.0, 4.0, -2.5375)],
		["FinalGreen_South", Vector3(1.35, 0.8, 3.725), Vector3(0.0, 4.0, 2.5375)],
	]:
		var gs := obs_scene.instantiate()
		gs.name = slab[0]
		gs.position = slab[2]
		gs.set("cmy_color", Vector3i(3, 0, 3))
		gs.set("obstacle_size", slab[1])
		gs.set("show_cmy_label", false)
		green_lid.add_child(gs)

	# Rainbow finish pad directly beneath the 1-person hole.
	var goal := GoalZone.new()
	goal.name = "GoalZone"
	goal.pad_size = Vector3(6.8, 0.2, 6.8)
	goal.solid = true
	goal.victory_message = "LEVEL 06 COMPLETE! Both players conquered the Chromatic Dropper!"
	goal.position = Vector3(0.0, 0.05, 0.0)
	puzzles.add_child(goal)

	return root


