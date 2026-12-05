class_name RallyArena
extends Node2D
## Rally's look (docs/SPEC.md 3.3): flat colours, drawn in code, no imported assets. Every machine turns the arena so ITS
## OWN goal is at the bottom. Hit sparks and the goal flash are COSMETIC: local only, from this node's own RNG.

const PX_PER_M := 90.0

var mode: RallyMode = null
var fx_rng := RandomNumberGenerator.new()
var sparks: Array = []        ## [pos, vel, life]
var flash := 0.0
var flash_seat := -1


func net_fields() -> Dictionary:
	return {"mode": Net.LOCAL, "fx_rng": Net.LOCAL, "sparks": Net.LOCAL, "flash": Net.LOCAL, "flash_seat": Net.LOCAL}


func _ready() -> void:
	fx_rng.seed = Time.get_ticks_usec()


func _process(delta: float) -> void:
	var vp := get_viewport_rect().size
	position = vp * 0.5 + Vector2(0, 24)   # a little room for the HUD strip at the top
	var fit := minf(vp.x, vp.y) * 0.78 / (2.0 * RallyBall.HALF * PX_PER_M)
	scale = Vector2.ONE * fit
	var me := Net.my_seat()
	rotation = -float(maxi(me, 0)) * PI * 0.5
	for s: Array in sparks:
		s[0] = (s[0] as Vector2) + (s[1] as Vector2) * delta
		s[2] = float(s[2]) - delta
	sparks = sparks.filter(func(s: Array) -> bool: return float(s[2]) > 0.0)
	flash = maxf(flash - delta * 2.0, 0.0)
	queue_redraw()


func on_rebase(b: RallyBall) -> void:
	if b.toucher < 0:
		return
	for i in 10:
		var a := fx_rng.randf() * TAU
		sparks.append([b.p0 * PX_PER_M, Vector2(cos(a), sin(a)) * fx_rng.randf_range(60.0, 220.0), fx_rng.randf_range(0.2, 0.45)])


func on_goal(seat: int, _scorer: int) -> void:
	flash = 1.0
	flash_seat = seat


func _draw() -> void:
	if mode == null:
		return
	var h := RallyBall.HALF * PX_PER_M
	draw_rect(Rect2(-h, -h, 2 * h, 2 * h), Palette.PANEL)
	var roster := Session.roster() if Session.online() else []
	var colors: Array = Palette.seat_colors(roster) if not roster.is_empty() else [Palette.seat(0), Palette.seat(1), Palette.seat(2), Palette.seat(3)]
	for seat in 4:
		var n := RallyBall.normal(seat)
		var t := RallyBall.tangent(seat)
		var c: Color = colors[seat]
		var a := n * h + t * (h - RallyBall.POST_R * PX_PER_M)
		var b := n * h - t * (h - RallyBall.POST_R * PX_PER_M)
		var line := c.darkened(0.4)
		if flash > 0.0 and seat == flash_seat:
			line = line.lerp(Color.WHITE, flash)
		draw_line(a, b, line, 6.0)
		var pc := RallyMode.paddle_pos(seat, mode.paddle_u[seat]) * PX_PER_M
		var half := t * RallyMode.PADDLE_HALF * PX_PER_M
		var thick := n * 0.09 * PX_PER_M
		draw_colored_polygon(PackedVector2Array([pc - half - thick, pc + half - thick, pc + half + thick, pc - half + thick]), c)
	for p in RallyBall.posts():
		draw_circle(p * PX_PER_M, RallyBall.POST_R * PX_PER_M, Palette.PANEL_HI)
	for s: Array in sparks:
		draw_circle(s[0], 3.0, Palette.ACCENT * Color(1, 1, 1, clampf(float(s[2]) * 3.0, 0.0, 1.0)))
	var now := Net.host_time()
	var bp := mode.ball_display(now) * PX_PER_M
	draw_circle(bp, RallyBall.BALL_R * PX_PER_M, Palette.TEXT)
	if now < mode.ball.t0:
		var left := mode.ball.t0 - now
		draw_arc(Vector2.ZERO, 40.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(left / RallyMode.SERVE_DELAY, 0.0, 1.0), 48, Palette.ACCENT, 4.0)
