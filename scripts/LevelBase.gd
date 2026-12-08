class_name LevelBase
extends Node3D
## Base controller for co-op puzzle levels and the Test Sandbox.
## Manages race-free 2-player LAN spawning, MultiplayerSynchronizer visibility gating,
## HUD binding, solo respawn, and epsilon-synced full level resets.

const PLAYER_SCENE := preload("res://scenes/prefabs/Player.tscn")
const HUD_SCENE := preload("res://scenes/ui/HUD.tscn")

## Shown in the main-menu level drop-down and the pause menu, e.g.
## "COOLORS — Level 02: Name". Empty = derived from the scene file name.
@export var level_title: String = ""

## Hard levels: flashlights and colour locks use 0–255 channels.
@export var fine_color_mode: bool = false

@onready var players_root: Node3D = $Players
@onready var spawn_p1: Marker3D = $Spawns/SpawnP1
@onready var spawn_p2: Marker3D = $Spawns/SpawnP2

var hud: GameHUD = null
var _ready_remote_peers: Array[int] = []


func _ready() -> void:
	# Disable legacy auto-replication on MultiplayerSpawner node if present in scene;
	# we manage spawning explicitly after each client finishes loading the level scene
	# so late-joining clients never receive spawn/delta packets while still on MainMenu.
	var spawner := get_node_or_null("MultiplayerSpawner") as MultiplayerSpawner
	if spawner != null:
		spawner.clear_spawnable_scenes()

	hud = HUD_SCENE.instantiate() as GameHUD
	add_child(hud)
	hud.set_level_title(level_title if level_title.strip_edges() != "" else LevelCatalog.title_from_path(scene_file_path))

	if has_node("/root/NetworkManager"):
		var nm := get_node("/root/NetworkManager")
		nm.player_disconnected.connect(_on_player_disconnected)
		nm.solo_respawn_requested.connect(_on_solo_respawn)
		nm.full_level_reset_requested.connect(_on_full_level_reset)

		if nm.is_host():
			_spawn_player_local(1, spawn_p1.global_position, spawn_p1.global_rotation.y)
		else:
			_notify_client_level_ready.rpc_id(1)
			nm.request_world_state_sync.rpc_id(1)
	else:
		_spawn_player_local(1, spawn_p1.global_position, spawn_p1.global_rotation.y)


@rpc("any_peer", "call_remote", "reliable")
func _notify_client_level_ready() -> void:
	if has_node("/root/NetworkManager") and not get_node("/root/NetworkManager").is_host():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1:
		return
	if not _ready_remote_peers.has(sender):
		_ready_remote_peers.append(sender)

	# 1) Tell the newly-ready client to spawn every existing player (e.g. Host P1).
	for child in players_root.get_children():
		if child is PlayerController:
			var existing := child as PlayerController
			_spawn_player_rpc.rpc_id(sender, existing.peer_id, existing.global_position, existing.rotation.y)

	# 2) Spawn the new client's player on Host and on all ready clients.
	var p2_pos := spawn_p2.global_position
	var p2_yaw := spawn_p2.global_rotation.y
	_spawn_player_local(sender, p2_pos, p2_yaw)
	for ready_peer in _ready_remote_peers:
		_spawn_player_rpc.rpc_id(ready_peer, sender, p2_pos, p2_yaw)

	# 3) Enable MultiplayerSynchronizer visibility for this peer on all players now that both sides have them.
	_update_all_sync_visibilities()


@rpc("any_peer", "call_remote", "reliable")
func _spawn_player_rpc(peer_id: int, pos: Vector3, yaw: float) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	_spawn_player_local(peer_id, pos, yaw)


@rpc("any_peer", "call_remote", "reliable")
func _despawn_player_rpc(peer_id: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	var node := players_root.get_node_or_null(str(peer_id))
	if node != null:
		node.queue_free()


func _spawn_player_local(peer_id: int, pos: Vector3, yaw: float) -> void:
	var node_name := str(peer_id)
	if players_root.has_node(node_name):
		return
	var player: PlayerController = PLAYER_SCENE.instantiate() as PlayerController
	player.name = node_name
	player.peer_id = peer_id
	player.fine_mode = fine_color_mode
	var marker := _get_spawn_marker(peer_id)
	player.spawn_position = marker.global_position
	player.spawn_yaw = marker.global_rotation.y
	player.position = pos
	player.rotation.y = yaw
	# Joining after a team checkpoint: start there instead of the level start.
	var cp := _active_checkpoint()
	if cp != null:
		player.spawn_position = cp.spawn_for(peer_id)
		player.spawn_yaw = cp.global_rotation.y
		player.position = player.spawn_position
	players_root.add_child(player, true)

	_configure_player_sync_visibility(player)

	if player.is_multiplayer_authority():
		call_deferred("_bind_hud_to_player", player)


func _configure_player_sync_visibility(player: PlayerController) -> void:
	var sync := player.get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	if sync == null:
		return
	# Host gates visibility so clients still on MainMenu never receive premature delta packets.
	if has_node("/root/NetworkManager") and get_node("/root/NetworkManager").is_host():
		sync.public_visibility = false
		for ready_peer in _ready_remote_peers:
			sync.set_visibility_for(ready_peer, true)
	else:
		sync.public_visibility = true


func _update_all_sync_visibilities() -> void:
	for child in players_root.get_children():
		if child is PlayerController:
			_configure_player_sync_visibility(child as PlayerController)


func _active_checkpoint() -> Checkpoint:
	var nm := get_node_or_null("/root/NetworkManager")
	if nm == null or nm.current_checkpoint <= 0:
		return null
	for cp in get_tree().get_nodes_in_group("checkpoints"):
		if (cp as Checkpoint).index == nm.current_checkpoint:
			return cp as Checkpoint
	return null


func _get_spawn_marker(peer_id: int) -> Marker3D:
	return spawn_p1 if peer_id == 1 else spawn_p2


func _bind_hud_to_player(player: PlayerController) -> void:
	if hud != null and is_instance_valid(player):
		hud.bind_local_player(player)


func _on_player_disconnected(peer_id: int) -> void:
	_ready_remote_peers.erase(peer_id)
	if has_node("/root/NetworkManager") and not get_node("/root/NetworkManager").is_host():
		return
	var node := players_root.get_node_or_null(str(peer_id))
	if node != null:
		node.queue_free()
	for ready_peer in _ready_remote_peers:
		_despawn_player_rpc.rpc_id(ready_peer, peer_id)


func _on_solo_respawn(peer_id: int, _reason: String) -> void:
	var node := players_root.get_node_or_null(str(peer_id))
	if node is PlayerController:
		var player := node as PlayerController
		if player.is_multiplayer_authority():
			player.respawn_as_white()
		else:
			player.reset_colors_to_white()


func _on_full_level_reset(_reason: String) -> void:
	for child in players_root.get_children():
		if child is PlayerController:
			var player := child as PlayerController
			if player.is_multiplayer_authority():
				player.respawn_as_white()
			else:
				player.reset_colors_to_white()
