extends Node
## Autoload singleton managing 2-player LAN networking (ENetMultiplayerPeer),
## host-authoritative CMY painting sync, and the epsilon-window dual-reset mechanic.

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 2
const DEFAULT_RESET_EPSILON_SEC: float = 0.75
const DEATH_DEBOUNCE_MS: int = 250

const LEVEL_01_PATH := "res://scenes/levels/Level_01.tscn"
const MAIN_MENU_PATH := "res://scenes/ui/MainMenu.tscn"

signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal connection_succeeded()
signal connection_failed()
signal server_disconnected()

signal solo_respawn_requested(peer_id: int, reason: String)
signal full_level_reset_requested(reason: String)
signal surface_stroke_synced(surface_path: NodePath, stroke_id: int)
signal player_zone_color_synced(peer_id: int, zone_name: String, new_cmy: Vector3i)
signal status_banner_requested(message: String, accent_color: Color)
signal reset_stats_changed(last_summary: String, solo_count: int, full_count: int)
## A team checkpoint was activated (parkour): every player now respawns there.
signal checkpoint_reached(index: int)
## Everyone reached the finish; the HUD shows "Level Completed" and returns to the menu.
signal level_completed()

## Highest team checkpoint reached in the current level (0 = level start).
var current_checkpoint: int = 0

var reset_epsilon_sec: float = DEFAULT_RESET_EPSILON_SEC
var connected_peers: Array[int] = []
var current_level_path: String = LEVEL_01_PATH
var is_offline_test_mode: bool = false

## Host-only map of peer_id -> last death timestamp in msec.
var _last_death_time_ms: Dictionary = {}
var _last_reset_summary: String = "Ready (Epsilon: 0.75s)"
var _solo_reset_count: int = 0
var _full_reset_count: int = 0
var _next_local_stroke_seq: int = 1


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_host() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()


func get_local_peer_id() -> int:
	if multiplayer.multiplayer_peer == null:
		return 1
	return multiplayer.get_unique_id()


func get_local_lan_ip() -> String:
	var fallback_ipv4 := "127.0.0.1"
	for addr in IP.get_local_addresses():
		if ":" in addr or addr == "127.0.0.1":
			continue
		if addr.begins_with("192.168.") or addr.begins_with("10."):
			return addr
		if addr.begins_with("172."):
			var parts := addr.split(".")
			if parts.size() >= 2:
				var second := int(parts[1])
				if second >= 16 and second <= 31:
					return addr
		if fallback_ipv4 == "127.0.0.1":
			fallback_ipv4 = addr
	return fallback_ipv4


func host_game(port: int = DEFAULT_PORT, level_path: String = LEVEL_01_PATH) -> Error:
	disconnect_game()
	var peer := ENetMultiplayerPeer.new()
	# MAX_PLAYERS - 1 remote clients + 1 host = strictly 2 players total.
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		push_error("NetworkManager: Failed to start LAN host on port %d (err=%d)" % [port, err])
		return err
	multiplayer.multiplayer_peer = peer
	is_offline_test_mode = false
	connected_peers = [1]
	_reset_death_tracking()
	current_level_path = level_path
	_change_scene_local(level_path)
	return OK


func join_game(address: String = "127.0.0.1", port: int = DEFAULT_PORT) -> Error:
	disconnect_game()
	var clean_addr := address.strip_edges()
	if clean_addr.is_empty():
		clean_addr = "127.0.0.1"
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(clean_addr, port)
	if err != OK:
		push_error("NetworkManager: Failed to join %s:%d (err=%d)" % [clean_addr, port, err])
		return err
	multiplayer.multiplayer_peer = peer
	is_offline_test_mode = false
	connected_peers.clear()
	_reset_death_tracking()
	return OK


func start_local_solo(level_path: String = LEVEL_01_PATH) -> void:
	disconnect_game()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	is_offline_test_mode = true
	connected_peers = [1]
	_reset_death_tracking()
	current_level_path = level_path
	_change_scene_local(level_path)


func disconnect_game() -> void:
	if multiplayer.multiplayer_peer != null:
		if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
			multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	connected_peers.clear()
	is_offline_test_mode = false
	_reset_death_tracking()


func return_to_main_menu() -> void:
	disconnect_game()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_change_scene_local(MAIN_MENU_PATH)


func switch_level(level_path: String) -> void:
	if not is_host():
		return
	current_level_path = level_path
	_reset_death_tracking()
	_load_level_rpc.rpc(level_path)


func _reset_death_tracking() -> void:
	_last_death_time_ms.clear()


func _change_scene_local(scene_path: String) -> void:
	if scene_path.is_empty():
		return
	current_checkpoint = 0
	var err := get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("NetworkManager: Failed to change scene to %s (err=%d)" % [scene_path, err])


func _on_peer_connected(peer_id: int) -> void:
	if not connected_peers.has(peer_id):
		connected_peers.append(peer_id)
	if is_host():
		# Sync current level to newly connected peer.
		_load_level_rpc.rpc_id(peer_id, current_level_path)
	player_connected.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	connected_peers.erase(peer_id)
	_last_death_time_ms.erase(peer_id)
	player_disconnected.emit(peer_id)


func _on_connected_to_server() -> void:
	var my_id := multiplayer.get_unique_id()
	if not connected_peers.has(1):
		connected_peers.append(1)
	if not connected_peers.has(my_id):
		connected_peers.append(my_id)
	connection_succeeded.emit()


func _on_connection_failed() -> void:
	disconnect_game()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	disconnect_game()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	server_disconnected.emit()
	_change_scene_local(MAIN_MENU_PATH)


# ==============================================================================
# Host-Authoritative Level Switching & Late-Join State Sync
# ==============================================================================

@rpc("any_peer", "call_local", "reliable")
func _load_level_rpc(level_path: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	current_level_path = level_path
	_reset_death_tracking()
	_change_scene_local(level_path)


@rpc("any_peer", "call_local", "reliable")
func request_world_state_sync() -> void:
	if not is_host():
		return
	var requester := multiplayer.get_remote_sender_id()
	if requester == 0 or requester == 1:
		return
	# Sync every painted PaintableSurface's compact stroke state to the newly joined client.
	for node in get_tree().get_nodes_in_group("paintable_surfaces"):
		if node.has_method("has_strokes") and node.has_strokes():
			var data: Variant = node.export_strokes_data()
			sync_surface_full_strokes.rpc_id(requester, node.get_path(), data)
	# Sync existing players' body-zone colors.
	for player in get_tree().get_nodes_in_group("players"):
		if player.has_method("get_zone_cmy") and "peer_id" in player:
			for zone_name in ["Head", "Torso", "Legs"]:
				var cmy: Vector3i = player.get_zone_cmy(zone_name)
				if not ColorMath.is_white(cmy):
					sync_player_zone_color.rpc_id(requester, player.peer_id, zone_name, cmy)
	# Colour locks / paint basins and the team checkpoint.
	for node in get_tree().get_nodes_in_group("ink_targets"):
		var state: Vector3i = node.get_ink_state()
		if state != Vector3i.ZERO:
			sync_ink_target.rpc_id(requester, node.get_path(), state)
	if current_checkpoint > 0:
		sync_checkpoint.rpc_id(requester, current_checkpoint)


# ==============================================================================
# Colour Locks & Paint Basins ("ink targets"), Leg Dips, Checkpoints, Finish
# ==============================================================================

## Mixes the flashlight ink into a colour lock / paint basin (host-authoritative).
func paint_ink_target(target_path: NodePath, incoming: Vector3i) -> void:
	if is_host():
		request_paint_ink_target(target_path, incoming)
	else:
		request_paint_ink_target.rpc_id(1, target_path, incoming)


@rpc("any_peer", "call_local", "reliable")
func request_paint_ink_target(target_path: NodePath, incoming: Vector3i) -> void:
	if not is_host():
		return
	var target := get_node_or_null(target_path)
	if target == null or not target.has_method("mix_ink"):
		return
	sync_ink_target.rpc(target_path, target.mix_ink(incoming))


## Wipes a colour lock / paint basin back to white (reset plate).
func reset_ink_target(target_path: NodePath) -> void:
	if is_host():
		request_reset_ink_target(target_path)
	else:
		request_reset_ink_target.rpc_id(1, target_path)


@rpc("any_peer", "call_local", "reliable")
func request_reset_ink_target(target_path: NodePath) -> void:
	if not is_host():
		return
	var target := get_node_or_null(target_path)
	if target == null or not target.has_method("set_ink_state"):
		return
	sync_ink_target.rpc(target_path, Vector3i.ZERO)


@rpc("any_peer", "call_local", "reliable")
func sync_ink_target(target_path: NodePath, state: Vector3i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	var target := get_node_or_null(target_path)
	if target != null and target.has_method("set_ink_state"):
		target.set_ink_state(state)


## A player stepped into a paint basin: their legs take its colour.
func set_player_legs(peer_id: int, cmy: Vector3i) -> void:
	if is_host():
		request_set_player_legs(peer_id, cmy)
	else:
		request_set_player_legs.rpc_id(1, peer_id, cmy)


@rpc("any_peer", "call_local", "reliable")
func request_set_player_legs(peer_id: int, cmy: Vector3i) -> void:
	if not is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1 and sender != peer_id:
		return
	if _find_player_by_peer_id(peer_id) == null:
		return
	sync_player_zone_color.rpc(peer_id, "Legs", ColorMath.clamp_cmy(cmy))


## Activates a team checkpoint (only ever moves forward).
func reach_checkpoint(index: int) -> void:
	if is_host():
		request_reach_checkpoint(index)
	else:
		request_reach_checkpoint.rpc_id(1, index)


@rpc("any_peer", "call_local", "reliable")
func request_reach_checkpoint(index: int) -> void:
	if not is_host() or index <= current_checkpoint:
		return
	sync_checkpoint.rpc(index)


@rpc("any_peer", "call_local", "reliable")
func sync_checkpoint(index: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	if index <= current_checkpoint:
		return
	current_checkpoint = index
	checkpoint_reached.emit(index)
	status_banner_requested.emit("Checkpoint reached", Color(0.25, 1.0, 0.65))


## Host only: everyone is on the finish — show "Level Completed" on every peer.
func complete_level() -> void:
	if is_host():
		announce_level_complete.rpc()


@rpc("any_peer", "call_local", "reliable")
func announce_level_complete() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	level_completed.emit()


# ==============================================================================
# Host-Authoritative Freeform Stroke & Body-Zone Painting RPCs
# ==============================================================================

func allocate_stroke_id() -> int:
	# Unique per peer so Host (1) and Client (peer_id) never collide on stroke IDs.
	var pid := get_local_peer_id()
	var sid := (pid & 0xFFFF) * 100000 + _next_local_stroke_seq
	_next_local_stroke_seq += 1
	return sid


func begin_surface_stroke(surface_path: NodePath, stroke_id: int, point_2d: Vector2, radius: float, incoming_cmy: Vector3i) -> void:
	if is_host():
		request_begin_surface_stroke(surface_path, stroke_id, point_2d, radius, incoming_cmy)
	else:
		request_begin_surface_stroke.rpc_id(1, surface_path, stroke_id, point_2d, radius, incoming_cmy)


func extend_surface_stroke(surface_path: NodePath, stroke_id: int, point_2d: Vector2, radius: float) -> void:
	if is_host():
		request_extend_surface_stroke(surface_path, stroke_id, point_2d, radius)
	else:
		request_extend_surface_stroke.rpc_id(1, surface_path, stroke_id, point_2d, radius)


@rpc("any_peer", "call_local", "reliable")
func request_begin_surface_stroke(surface_path: NodePath, stroke_id: int, point_2d: Vector2, radius: float, incoming_cmy: Vector3i) -> void:
	if not is_host():
		return
	var surface := get_node_or_null(surface_path)
	if surface == null or not surface.has_method("begin_stroke"):
		return
	if "is_paintable" in surface and not surface.is_paintable:
		return
	var clamped_cmy := ColorMath.clamp_cmy(incoming_cmy)
	if ColorMath.is_white(clamped_cmy):
		return
	sync_begin_surface_stroke.rpc(surface_path, stroke_id, point_2d, clampf(radius, 0.15, 2.5), clamped_cmy)


@rpc("any_peer", "call_local", "reliable")
func sync_begin_surface_stroke(surface_path: NodePath, stroke_id: int, point_2d: Vector2, radius: float, incoming_cmy: Vector3i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	var surface := get_node_or_null(surface_path)
	if surface != null and surface.has_method("begin_stroke"):
		surface.begin_stroke(stroke_id, point_2d, radius, incoming_cmy)
	surface_stroke_synced.emit(surface_path, stroke_id)


@rpc("any_peer", "call_local", "reliable")
func request_extend_surface_stroke(surface_path: NodePath, stroke_id: int, point_2d: Vector2, radius: float) -> void:
	if not is_host():
		return
	var surface := get_node_or_null(surface_path)
	if surface == null or not surface.has_method("extend_stroke"):
		return
	sync_extend_surface_stroke.rpc(surface_path, stroke_id, point_2d, clampf(radius, 0.15, 2.5))


@rpc("any_peer", "call_local", "reliable")
func sync_extend_surface_stroke(surface_path: NodePath, stroke_id: int, point_2d: Vector2, radius: float) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	var surface := get_node_or_null(surface_path)
	if surface != null and surface.has_method("extend_stroke"):
		surface.extend_stroke(stroke_id, point_2d, radius)
	surface_stroke_synced.emit(surface_path, stroke_id)


@rpc("any_peer", "call_local", "reliable")
func sync_surface_full_strokes(surface_path: NodePath, strokes_data: Variant) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	var surface := get_node_or_null(surface_path)
	if surface != null and surface.has_method("import_strokes_data"):
		surface.import_strokes_data(strokes_data)


func paint_player_zone(target_peer_id: int, zone_name: String, incoming_cmy: Vector3i) -> void:
	if is_host():
		request_paint_player_zone(target_peer_id, zone_name, incoming_cmy)
	else:
		request_paint_player_zone.rpc_id(1, target_peer_id, zone_name, incoming_cmy)


@rpc("any_peer", "call_local", "reliable")
func request_paint_player_zone(target_peer_id: int, zone_name: String, incoming_cmy: Vector3i) -> void:
	if not is_host():
		return
	var target_player := _find_player_by_peer_id(target_peer_id)
	if target_player == null or not target_player.has_method("get_zone_cmy"):
		return
	var current_cmy: Vector3i = target_player.get_zone_cmy(zone_name)
	var new_cmy := ColorMath.mix(current_cmy, incoming_cmy)
	sync_player_zone_color.rpc(target_peer_id, zone_name, new_cmy)


@rpc("any_peer", "call_local", "reliable")
func sync_player_zone_color(target_peer_id: int, zone_name: String, new_cmy: Vector3i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	var target_player := _find_player_by_peer_id(target_peer_id)
	if target_player != null and target_player.has_method("set_zone_cmy"):
		target_player.set_zone_cmy(zone_name, new_cmy)
	player_zone_color_synced.emit(target_peer_id, zone_name, new_cmy)


## A player asked to wipe their own Head / Torso / Legs back to white (Enter).
## Host-authoritative like painting: the host applies it and syncs every peer.
func reset_player_colors(peer_id: int) -> void:
	if is_host():
		request_reset_player_colors(peer_id)
	else:
		request_reset_player_colors.rpc_id(1, peer_id)


@rpc("any_peer", "call_local", "reliable")
func request_reset_player_colors(peer_id: int) -> void:
	if not is_host():
		return
	# Clients may only reset their own colours.
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1 and sender != peer_id:
		return
	if _find_player_by_peer_id(peer_id) == null:
		return
	for zone_name in ["Head", "Torso", "Legs"]:
		sync_player_zone_color.rpc(peer_id, zone_name, ColorMath.WHITE)


func paint_mannequin_zone(mannequin_path: NodePath, zone_name: String, incoming_cmy: Vector3i) -> void:
	if is_host():
		request_paint_mannequin_zone(mannequin_path, zone_name, incoming_cmy)
	else:
		request_paint_mannequin_zone.rpc_id(1, mannequin_path, zone_name, incoming_cmy)


@rpc("any_peer", "call_local", "reliable")
func request_paint_mannequin_zone(mannequin_path: NodePath, zone_name: String, incoming_cmy: Vector3i) -> void:
	if not is_host():
		return
	var mannequin := get_node_or_null(mannequin_path)
	if mannequin == null or not mannequin.has_method("get_zone_cmy"):
		return
	var current_cmy: Vector3i = mannequin.get_zone_cmy(zone_name)
	var new_cmy := ColorMath.mix(current_cmy, incoming_cmy)
	sync_mannequin_zone_color.rpc(mannequin_path, zone_name, new_cmy)


@rpc("any_peer", "call_local", "reliable")
func sync_mannequin_zone_color(mannequin_path: NodePath, zone_name: String, new_cmy: Vector3i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	var mannequin := get_node_or_null(mannequin_path)
	if mannequin != null and mannequin.has_method("set_zone_cmy"):
		mannequin.set_zone_cmy(zone_name, new_cmy)


# ==============================================================================
# Death & Epsilon Dual-Reset Logic (Host-Authoritative)
# ==============================================================================

func report_player_death(dead_peer_id: int, reason: String = "Color Mismatch") -> void:
	if is_host():
		_handle_player_death_on_host(dead_peer_id, reason)
	else:
		_report_player_death_rpc.rpc_id(1, dead_peer_id, reason)


@rpc("any_peer", "call_local", "reliable")
func _report_player_death_rpc(dead_peer_id: int, reason: String) -> void:
	if not is_host():
		return
	_handle_player_death_on_host(dead_peer_id, reason)


## Pure deterministic evaluator for solo vs. simultaneous epsilon-window reset.
## Returns {"action": "ignore" | "solo" | "full_reset", "delta_ms": int}.
func evaluate_death_event(dead_peer_id: int, now_ms: int) -> Dictionary:
	if _last_death_time_ms.has(dead_peer_id):
		var self_delta := now_ms - int(_last_death_time_ms[dead_peer_id])
		if self_delta >= 0 and self_delta < DEATH_DEBOUNCE_MS:
			return {"action": "ignore", "delta_ms": self_delta}

	var epsilon_ms := int(round(reset_epsilon_sec * 1000.0))
	for other_id in _last_death_time_ms.keys():
		if int(other_id) == dead_peer_id:
			continue
		var partner_time := int(_last_death_time_ms[other_id])
		var delta := absi(now_ms - partner_time)
		if delta <= epsilon_ms:
			_last_death_time_ms.clear()
			return {"action": "full_reset", "delta_ms": delta}

	_last_death_time_ms[dead_peer_id] = now_ms
	return {"action": "solo", "delta_ms": -1}


func _handle_player_death_on_host(dead_peer_id: int, reason: String) -> void:
	var now_ms := Time.get_ticks_msec()
	var result := evaluate_death_event(dead_peer_id, now_ms)
	match result["action"]:
		"ignore":
			return
		"full_reset":
			var delta_s := float(result["delta_ms"]) / 1000.0
			var full_reason := "Simultaneous death (dt=%.2fs <= %.2fs): %s" % [delta_s, reset_epsilon_sec, reason]
			execute_full_level_reset.rpc(full_reason)
		"solo":
			execute_solo_respawn.rpc(dead_peer_id, reason)


@rpc("any_peer", "call_local", "reliable")
func execute_solo_respawn(peer_id: int, reason: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	_solo_reset_count += 1
	_last_reset_summary = "SOLO RESET (P%d): %s" % [_peer_display_index(peer_id), reason]
	solo_respawn_requested.emit(peer_id, reason)
	status_banner_requested.emit("Player %d died (%s) — Personal colors reset" % [_peer_display_index(peer_id), reason], Color(0.95, 0.35, 0.35))
	reset_stats_changed.emit(_last_reset_summary, _solo_reset_count, _full_reset_count)


@rpc("any_peer", "call_local", "reliable")
func execute_full_level_reset(reason: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	_full_reset_count += 1
	_last_reset_summary = "FULL LEVEL RESET: %s" % reason
	full_level_reset_requested.emit(reason)
	status_banner_requested.emit("SIMULTANEOUS DEATH — FULL LEVEL RESET!", Color(0.1, 0.85, 0.95))
	reset_stats_changed.emit(_last_reset_summary, _solo_reset_count, _full_reset_count)


func get_reset_stats_text() -> String:
	return "%s\nEpsilon: %.2fs | Solo Resets: %d | Full Resets: %d" % [
		_last_reset_summary,
		reset_epsilon_sec,
		_solo_reset_count,
		_full_reset_count
	]


func _peer_display_index(peer_id: int) -> int:
	return 1 if peer_id == 1 else 2


func _find_player_by_peer_id(peer_id: int) -> Node:
	for node in get_tree().get_nodes_in_group("players"):
		if "peer_id" in node and int(node.peer_id) == peer_id:
			return node
	return null
