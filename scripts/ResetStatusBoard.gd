class_name ResetStatusBoard
extends Label3D
## Live diagnostic readout for Station F showing Solo vs. Epsilon Dual-Reset activity.


func _ready() -> void:
	_refresh()
	if has_node("/root/NetworkManager"):
		var nm := get_node("/root/NetworkManager")
		nm.reset_stats_changed.connect(_on_stats_changed)


func _on_stats_changed(_summary: String, _solo: int, _full: int) -> void:
	_refresh()


func _refresh() -> void:
	if has_node("/root/NetworkManager"):
		var nm := get_node("/root/NetworkManager")
		text = "STATION F: SOLO vs. EPSILON DUAL-RESET\n%s" % nm.get_reset_stats_text()
	else:
		text = "STATION F: SOLO vs. EPSILON DUAL-RESET\nEpsilon: 0.75s"
