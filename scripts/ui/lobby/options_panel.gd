class_name MatchOptionsPanel
extends VBoxContainer
## The lobby's match options, generated from a schema (docs/SPEC.md 2.4): the mode choice (when more than one mode is
## registered), the template's own options, then GameMode.options_schema(). A new game gets its options UI for free.
## The host edits (every change goes out in lobby.opts at once); clients see the same rows read-only.
## Schema rows: {key, label, type: bool|int|enum|float, default, min, max, step, choices}.

signal changed(opts: Dictionary)

## Options every mode gets (the template's, not the game's).
const TEMPLATE_SCHEMA := [
	{"key": "results_hold", "label": "Results board (s)", "type": "int", "default": 20, "min": 5, "max": 120},
]

var editable := false
var controls: Dictionary = {}
var _opts: Dictionary = {}
var _building := false


func _ready() -> void:
	add_theme_constant_override("separation", 10)


## The full schema for the options' mode.
static func schema_for(opts: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if ModeRegistry.ids().size() > 1:
		out.append({"key": "mode", "label": "Game", "type": "enum", "default": ModeRegistry.default_id(), "choices": ModeRegistry.ids()})
	for r: Dictionary in TEMPLATE_SCHEMA:
		out.append(r)
	var m := ModeRegistry.create(str(opts.get("mode", ModeRegistry.default_id())))
	if m != null:
		out.append_array(m.options_schema())
	return out


## Every option filled in: the mode, then each schema key's value or default.
static func complete(opts: Dictionary) -> Dictionary:
	var out := opts.duplicate(true)
	if not ModeRegistry.has(str(out.get("mode", ""))):
		out["mode"] = ModeRegistry.default_id()
	for r: Dictionary in schema_for(out):
		if not out.has(r["key"]):
			out[r["key"]] = r["default"]
	return out


func show_opts(opts: Dictionary, can_edit: bool) -> void:
	var same_mode := str(opts.get("mode", "")) == str(_opts.get("mode", ""))
	_opts = complete(opts)
	if can_edit == editable and same_mode and not controls.is_empty():
		_update_values()
		return
	editable = can_edit
	_rebuild()


func _rebuild() -> void:
	_building = true
	for c in get_children():
		remove_child(c)
		c.queue_free()
	controls.clear()
	for r: Dictionary in schema_for(_opts):
		var h := HBoxContainer.new()
		h.name = "Opt_" + str(r["key"])
		h.add_theme_constant_override("separation", 12)
		var l := UiKit.label(str(r.get("label", r["key"])))
		l.custom_minimum_size = Vector2(220, 0)
		h.add_child(l)
		var c := _control(r)
		c.name = "Value"
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(c)
		add_child(h)
		controls[r["key"]] = c
	_update_values()
	_building = false


func _control(r: Dictionary) -> Control:
	var key := str(r["key"])
	match str(r["type"]):
		"bool":
			var b := CheckButton.new()
			b.disabled = not editable
			b.focus_mode = Control.FOCUS_ALL if editable else Control.FOCUS_NONE
			b.toggled.connect(func(on: bool) -> void: _set_opt(key, on))
			return b
		"enum":
			var o := OptionButton.new()
			for ch: Variant in r.get("choices", []):
				o.add_item(str(ch).capitalize())
			o.disabled = not editable
			o.focus_mode = Control.FOCUS_ALL if editable else Control.FOCUS_NONE
			o.item_selected.connect(func(i: int) -> void: _set_opt(key, (r["choices"] as Array)[i]))
			return o
		_:
			var s := SpinBox.new()
			s.min_value = float(r.get("min", 0))
			s.max_value = float(r.get("max", 100))
			s.step = float(r.get("step", 1 if str(r["type"]) == "int" else 0.1))
			s.editable = editable
			s.focus_mode = Control.FOCUS_NONE
			s.get_line_edit().focus_mode = Control.FOCUS_ALL if editable else Control.FOCUS_NONE
			s.value_changed.connect(func(v: float) -> void: _set_opt(key, int(v) if str(r["type"]) == "int" else v))
			return s


func _update_values() -> void:
	_building = true
	for r: Dictionary in schema_for(_opts):
		var c: Control = controls.get(r["key"])
		var v: Variant = _opts.get(r["key"], r["default"])
		if c is CheckButton:
			(c as CheckButton).set_pressed_no_signal(bool(v))
		elif c is OptionButton:
			(c as OptionButton).select(maxi((r.get("choices", []) as Array).find(v), 0))
		elif c is SpinBox:
			(c as SpinBox).set_value_no_signal(float(v))
	_building = false


func _set_opt(key: String, v: Variant) -> void:
	if _building or not editable:
		return
	_opts[key] = v
	if key == "mode":
		_opts = complete({"mode": v, "results_hold": _opts.get("results_hold", 20)})
		_rebuild.call_deferred()
	changed.emit(_opts.duplicate(true))


func first_control() -> Control:
	for k: Variant in controls:
		var c: Control = controls[k]
		if c is SpinBox:
			c = (c as SpinBox).get_line_edit()
		if c.focus_mode == Control.FOCUS_ALL:
			return c
	return null
