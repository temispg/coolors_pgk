class_name UiPalette
extends RefCounted
## Single source of truth for the COOLORS interface look: "overprint" print-shop
## styling — warm paper, ink-black type and process CMY inks that mix
## subtractively, exactly like the game's colour mechanic.
##
## UI chrome uses these process inks. Anything that shows a real in-world
## colour (body zones, flashlight, hovered surfaces) must keep using
## ColorMath.to_rgb() so it matches the 3D world exactly.

# --- Paper & ink -----------------------------------------------------------
const PAPER := Color("#f2eee6")
const PAPER_DEEP := Color("#e6e0d4")
const PAPER_EDGE := Color("#d6cebf")
const INK := Color("#16151a")
const INK_SOFT := Color("#46444d")
const INK_MUTED := Color("#87838c")
const LINE := Color(0.086, 0.082, 0.102, 0.16)

# --- Process inks ----------------------------------------------------------
const CYAN := Color("#00a3e0")
const MAGENTA := Color("#e6007e")
const YELLOW := Color("#ffd400")

# Overprint results (multiplied inks) — used for semantic states.
const RED := Color("#e0301e")    # magenta x yellow — errors / danger
const GREEN := Color("#00a05a")  # cyan x yellow — success
const BLUE := Color("#2b3990")   # cyan x magenta — info

# --- HUD (dark ink glass over the white world) -----------------------------
const HUD_BG := Color(0.086, 0.082, 0.102, 0.86)
const HUD_BG_SOFT := Color(0.086, 0.082, 0.102, 0.6)
const HUD_TEXT := Color("#f2eee6")
const HUD_MUTED := Color(0.949, 0.933, 0.902, 0.58)
const HUD_LINE := Color(0.949, 0.933, 0.902, 0.16)

# --- Type --------------------------------------------------------------------
const FONT_DISPLAY := preload("res://assets/fonts/display_black.tres")
const FONT_DISPLAY_BOLD := preload("res://assets/fonts/display_bold.tres")
const FONT_BODY := preload("res://assets/fonts/body_regular.tres")
const FONT_BODY_BOLD := preload("res://assets/fonts/body_bold.tres")
const FONT_MONO := preload("res://assets/fonts/mono_regular.tres")
const FONT_MONO_CAPS := preload("res://assets/fonts/mono_caps.tres")


static func ink_for_channel(channel: int) -> Color:
	match channel:
		0:
			return CYAN
		1:
			return MAGENTA
		2:
			return YELLOW
		_:
			return INK


## A process ink lightened towards paper, for 1/3 · 2/3 · 3/3 tint swatches.
static func tint(ink: Color, tier: int, max_tier: int = 3) -> Color:
	return PAPER.lerp(ink, clampf(float(tier) / float(max_tier), 0.0, 1.0))


## Readable text colour on top of an arbitrary swatch.
static func text_on(bg: Color) -> Color:
	return INK if bg.get_luminance() > 0.45 else PAPER
