class_name ColorMath
extends Object
## Deterministic integer subtractive CMY color math utility.
##
## Every color is represented as a Vector3i(c, m, y) with each channel in [0, 3]:
##   0 = none (0/3), 1 = 1/3, 2 = 2/3, 3 = full (3/3)
## Pure White is (0, 0, 0). Pure Black is (3, 3, 3) and is universally lethal.

const WHITE := Vector3i(0, 0, 0)
const BLACK := Vector3i(3, 3, 3)
const CYAN := Vector3i(3, 0, 0)
const MAGENTA := Vector3i(0, 3, 0)
const YELLOW := Vector3i(0, 0, 3)

const CHANNEL_CYAN := 0
const CHANNEL_MAGENTA := 1
const CHANNEL_YELLOW := 2

const MIN_CHANNEL := 0
const MAX_CHANNEL := 3
const MIN_INTENSITY := 1
const MAX_INTENSITY := 3


static func clamp_cmy(cmy: Vector3i) -> Vector3i:
	return Vector3i(
		clampi(cmy.x, MIN_CHANNEL, MAX_CHANNEL),
		clampi(cmy.y, MIN_CHANNEL, MAX_CHANNEL),
		clampi(cmy.z, MIN_CHANNEL, MAX_CHANNEL)
	)


static func from_channel(channel: int, intensity: int) -> Vector3i:
	var tier := clampi(intensity, MIN_INTENSITY, MAX_INTENSITY)
	match channel:
		CHANNEL_CYAN:
			return Vector3i(tier, 0, 0)
		CHANNEL_MAGENTA:
			return Vector3i(0, tier, 0)
		CHANNEL_YELLOW:
			return Vector3i(0, 0, tier)
		_:
			return WHITE


## Subtractive CMY mixing using per-channel maximum (non-additive intensity):
## Painting a channel with the same or lower intensity leaves it unchanged;
## painting with a higher intensity or another channel deepens/blends deterministically.
static func mix(current: Vector3i, incoming: Vector3i) -> Vector3i:
	return Vector3i(
		clampi(maxi(current.x, incoming.x), MIN_CHANNEL, MAX_CHANNEL),
		clampi(maxi(current.y, incoming.y), MIN_CHANNEL, MAX_CHANNEL),
		clampi(maxi(current.z, incoming.z), MIN_CHANNEL, MAX_CHANNEL)
	)


static func to_rgb(cmy: Vector3i) -> Color:
	var clamped := clamp_cmy(cmy)
	return Color(
		1.0 - float(clamped.x) / 3.0,
		1.0 - float(clamped.y) / 3.0,
		1.0 - float(clamped.z) / 3.0,
		1.0
	)


## Fine (0–255 per channel) colours used by the hard colour-lock levels.
const FINE_MAX := 255


static func clamp_fine(v: Vector3i) -> Vector3i:
	return Vector3i(clampi(v.x, 0, FINE_MAX), clampi(v.y, 0, FINE_MAX), clampi(v.z, 0, FINE_MAX))


static func to_rgb_fine(v: Vector3i) -> Color:
	var c := clamp_fine(v)
	return Color(1.0 - float(c.x) / 255.0, 1.0 - float(c.y) / 255.0, 1.0 - float(c.z) / 255.0, 1.0)


## RGB for an ink state in either scale (tiers 0–3 or fine 0–255).
static func ink_to_rgb(state: Vector3i, fine: bool) -> Color:
	return to_rgb_fine(state) if fine else to_rgb(state)


## Compares an ink state with its target. Tier colours must match exactly; fine
## colours match within `tolerance` per channel. Returns "match", "over" (some
## channel is past the target — irreversible without a reset) or "under".
static func ink_progress(state: Vector3i, target: Vector3i, tolerance: int = 0) -> String:
	var over := state.x > target.x + tolerance or state.y > target.y + tolerance or state.z > target.z + tolerance
	if over:
		return "over"
	var close := absi(state.x - target.x) <= tolerance and absi(state.y - target.y) <= tolerance and absi(state.z - target.z) <= tolerance
	return "match" if close else "under"


static func equals(a: Vector3i, b: Vector3i) -> bool:
	return a == b


static func is_white(cmy: Vector3i) -> bool:
	return cmy == WHITE


static func is_black(cmy: Vector3i) -> bool:
	return cmy == BLACK


## Returns true if a player body zone with zone_cmy safely phases through a surface with surface_cmy.
## White surfaces are solid (not phase-through). Black surfaces are always lethal.
static func can_phase(zone_cmy: Vector3i, surface_cmy: Vector3i) -> bool:
	if is_black(surface_cmy) or is_black(zone_cmy):
		return false
	if is_white(surface_cmy):
		return false
	return zone_cmy == surface_cmy


## Returns true if contact between a body zone (zone_cmy) and a colored/black surface (surface_cmy)
## causes instant death.
static func is_lethal(zone_cmy: Vector3i, surface_cmy: Vector3i) -> bool:
	if is_black(surface_cmy):
		return true
	if is_white(surface_cmy):
		return false
	return zone_cmy != surface_cmy


static func channel_name(channel: int) -> String:
	match channel:
		CHANNEL_CYAN:
			return "Cyan"
		CHANNEL_MAGENTA:
			return "Magenta"
		CHANNEL_YELLOW:
			return "Yellow"
		_:
			return "None"


static func intensity_label(intensity: int) -> String:
	return "%d/3" % clampi(intensity, MIN_INTENSITY, MAX_INTENSITY)


static func short_tuple(cmy: Vector3i) -> String:
	return "(%d,%d,%d)" % [cmy.x, cmy.y, cmy.z]


## Human-readable breakdown of the discrete CMY components making up a color.
## Examples:
##   (0,0,0) -> "White (No Pigment)"
##   (1,0,0) -> "Cyan 1/3"
##   (1,2,0) -> "Cyan 1/3 + Magenta 2/3"
##   (3,3,3) -> "Cyan 3/3 + Magenta 3/3 + Yellow 3/3 (Black)"
static func format_components(cmy: Vector3i) -> String:
	var c := clamp_cmy(cmy)
	if c == WHITE:
		return "White (No Pigment)"
	var parts: Array[String] = []
	if c.x > 0:
		parts.append("Cyan %d/3" % c.x)
	if c.y > 0:
		parts.append("Magenta %d/3" % c.y)
	if c.z > 0:
		parts.append("Yellow %d/3" % c.z)
	var joined := " + ".join(parts)
	if c == BLACK:
		return "%s (Black)" % joined
	return joined


static func describe(cmy: Vector3i) -> String:
	var c := clamp_cmy(cmy)
	if c == WHITE:
		return "(0,0,0) White"
	if c == BLACK:
		return "(3,3,3) BLACK"
	if c.y == 0 and c.z == 0:
		return "%s Cyan %d/3" % [short_tuple(c), c.x]
	if c.x == 0 and c.z == 0:
		return "%s Magenta %d/3" % [short_tuple(c), c.y]
	if c.x == 0 and c.y == 0:
		return "%s Yellow %d/3" % [short_tuple(c), c.z]
	if c == Vector3i(3, 0, 3):
		return "(3,0,3) Green"
	if c == Vector3i(3, 3, 0):
		return "(3,3,0) Blue"
	if c == Vector3i(0, 3, 3):
		return "(0,3,3) Red"
	return "%s Mix" % short_tuple(c)


## Creates or updates a clean matte/unshaded-friendly StandardMaterial3D so 1/3, 2/3, 3/3 CMY
## shades read clearly without lighting distortion while preserving subtle 3D depth cues.
static func apply_to_material(mat: StandardMaterial3D, cmy: Vector3i, is_phaseable: bool = false) -> void:
	var clamped := clamp_cmy(cmy)
	var rgb := to_rgb(clamped)
	mat.metallic = 0.0
	mat.roughness = 0.95
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	if is_black(clamped):
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
		mat.emission_enabled = false
		mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	else:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.albedo_color = rgb
		mat.emission_enabled = true
		# Subtle self-illumination preserves accurate 1/3 vs 2/3 vs 3/3 luminance under soft lighting.
		mat.emission = rgb
		mat.emission_energy_multiplier = 0.35 if not is_phaseable else 0.45
		mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED


static func create_cmy_material(cmy: Vector3i, is_phaseable: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	apply_to_material(mat, cmy, is_phaseable)
	return mat
