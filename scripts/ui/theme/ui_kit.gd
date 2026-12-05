class_name UiKit
extends RefCounted
## The template's look and the small builders every screen uses (UI is built in code: docs/SPEC.md 4). One Theme from
## Palette colours; widgets are sized with set_anchors_and_offsets_preset (a Control already in the tree keeps a zero
## size with set_anchors_preset: babamech's empty-screen bug). Change the look here, not per screen.

const FONT := 18
const FONT_SMALL := 15
const FONT_TITLE := 44
const FONT_HEAD := 26
const PAD := 16
const BUTTON_H := 44

static var _theme: Theme = null


static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font_size = FONT
	t.set_color("font_color", "Label", Palette.TEXT)
	for cls: String in ["Button", "OptionButton", "CheckBox", "CheckButton", "MenuButton"]:
		t.set_stylebox("normal", cls, _box(Palette.PANEL_HI, Color(0, 0, 0, 0), 0))
		t.set_stylebox("hover", cls, _box(Palette.PANEL_HI.lightened(0.12), Color(0, 0, 0, 0), 0))
		t.set_stylebox("pressed", cls, _box(Palette.ACCENT.darkened(0.35), Color(0, 0, 0, 0), 0))
		t.set_stylebox("disabled", cls, _box(Palette.PANEL.darkened(0.1), Color(0, 0, 0, 0), 0))
		t.set_stylebox("focus", cls, _box(Color(0, 0, 0, 0), Palette.ACCENT, 3))
		t.set_color("font_color", cls, Palette.TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_focus_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, Palette.TEXT_DIM.darkened(0.3))
	t.set_stylebox("panel", "PanelContainer", _box(Palette.PANEL, Color(0, 0, 0, 0), 0, 10))
	t.set_stylebox("panel", "Panel", _box(Palette.PANEL, Color(0, 0, 0, 0), 0, 10))
	t.set_stylebox("normal", "LineEdit", _box(Palette.BG, Palette.PANEL_HI, 2))
	t.set_stylebox("focus", "LineEdit", _box(Color(0, 0, 0, 0), Palette.ACCENT, 3))
	t.set_color("font_color", "LineEdit", Palette.TEXT)
	t.set_stylebox("slider", "HSlider", _box(Palette.PANEL_HI, Color(0, 0, 0, 0), 0, 4))
	t.set_stylebox("focus", "HSlider", _box(Color(0, 0, 0, 0), Palette.ACCENT, 3))
	t.set_stylebox("tab_selected", "TabBar", _box(Palette.ACCENT.darkened(0.3), Color(0, 0, 0, 0), 0))
	t.set_stylebox("tab_unselected", "TabBar", _box(Palette.PANEL_HI, Color(0, 0, 0, 0), 0))
	t.set_stylebox("tab_hovered", "TabBar", _box(Palette.PANEL_HI.lightened(0.12), Color(0, 0, 0, 0), 0))
	t.set_stylebox("tab_focus", "TabBar", _box(Color(0, 0, 0, 0), Palette.ACCENT, 3))
	t.set_stylebox("panel", "TooltipPanel", _box(Palette.PANEL_HI, Palette.ACCENT, 1))
	_theme = t
	return t


static func _box(bg: Color, border: Color, width: int, pad: int = 8) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(width)
	b.set_corner_radius_all(6)
	b.content_margin_left = pad + 4
	b.content_margin_right = pad + 4
	b.content_margin_top = pad * 0.6
	b.content_margin_bottom = pad * 0.6
	return b


## Fill `parent` with `c` (added if it isn't a child yet).
static func fill(parent: Node, c: Control, margin: float = 0.0) -> Control:
	if c.get_parent() == null:
		parent.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(margin))
	return c


static func label(text: String, size: int = FONT, color: Color = Palette.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func title(text: String) -> Label:
	return label(text, FONT_TITLE, Palette.TEXT)


static func heading(text: String) -> Label:
	return label(text, FONT_HEAD, Palette.ACCENT)


static func dim(text: String) -> Label:
	return label(text, FONT_SMALL, Palette.TEXT_DIM)


static func button(text: String, on_press: Callable = Callable(), name_: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, BUTTON_H)
	b.focus_mode = Control.FOCUS_ALL
	if name_ != "":
		b.name = name_
	if on_press.is_valid():
		b.pressed.connect(on_press)
	b.pressed.connect(func() -> void: _sound("ui_accept"))
	b.focus_entered.connect(func() -> void: _sound("ui_move"))
	return b


static func vbox(sep: int = 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep: int = 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func panel(name_: String = "") -> PanelContainer:
	var p := PanelContainer.new()
	if name_ != "":
		p.name = name_
	return p


## A full-screen opaque backdrop.
static func backdrop(parent: Node, color: Color = Palette.BG) -> ColorRect:
	var bg := ColorRect.new()
	bg.name = "Backdrop"
	bg.color = color
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	fill(parent, bg)
	return bg


## A centred column `width` wide inside `parent` (the menus' layout), returned to add rows to.
static func centre_column(parent: Control, width: float, name_: String = "Column") -> VBoxContainer:
	var cc := CenterContainer.new()
	cc.name = name_ + "Centre"
	fill(parent, cc)
	var v := vbox(12)
	v.name = name_
	v.custom_minimum_size = Vector2(width, 0)
	cc.add_child(v)
	return v


## A spacer that takes the free room in a box.
static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


## A colour swatch.
static func swatch(color: Color, size: float = 22.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(size, size)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func _sound(id: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var a := tree.root.get_node_or_null("Audio") as AudioDirector if tree != null else null
	if a != null:
		a.play(id)


## Every visible, enabled, focusable Control under `root` (the focus test and screens' focus chains).
static func focusables(root: Node) -> Array[Control]:
	var out: Array[Control] = []
	_collect(root, out)
	return out


static func _collect(n: Node, out: Array[Control]) -> void:
	if n is Control:
		var c := n as Control
		if not c.is_visible_in_tree():
			return
		if c.focus_mode == Control.FOCUS_ALL and not (c is BaseButton and (c as BaseButton).disabled):
			out.append(c)
	for ch in n.get_children():
		_collect(ch, out)
