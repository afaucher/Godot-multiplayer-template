class_name UiScale
extends RefCounted
## How the 2D UI scales with the window (from babamech). The project stretches canvas_items / expand from a 1600x900
## base, so the UI scales by min(window / base) and the canvas grows on the longer axis (ultrawide gets a wider canvas,
## 4:3 a taller one). Below the base that scale drops under 1, which would draw 15 px text at 12 px; with a FLOOR
## (Settings > Gameplay > UI scale floor) the canvas is the window divided by the floor instead, so text never draws
## smaller than floor x its nominal size and the layout gets less room. One rule, on the root window; nothing scales
## per control.

const BASE := Vector2i(1600, 900)


## The canvas (content_scale_size) for a window of `window` pixels with UI scale floor `floor_scale` (0 = none).
static func canvas_for(window: Vector2i, floor_scale: float) -> Vector2i:
	if window.x <= 0 or window.y <= 0 or floor_scale <= 0.0:
		return BASE
	var s := minf(float(window.x) / BASE.x, float(window.y) / BASE.y)
	if s >= floor_scale:
		return BASE
	return Vector2i(floori(window.x / floor_scale), floori(window.y / floor_scale))


## Set `win`'s canvas for its current size and the floor.
static func apply(win: Window, floor_scale: float) -> void:
	if win == null:
		return
	var want := canvas_for(win.size, floor_scale)
	if win.content_scale_size != want:
		win.content_scale_size = want
