class_name ConfirmPrompt
extends Screen
## A yes/no question over everything (an invite, "Leave this match?"). Esc / B answers No.

var _text := ""
var _yes := "Yes"
var _no := "No"
var _on_yes := Callable()
var yes_button: Button
var no_button: Button


func setup(text: String, yes: String, no: String, on_yes: Callable) -> void:
	_text = text
	_yes = yes
	_no = no
	_on_yes = on_yes


func build() -> void:
	UiKit.backdrop(self, Color(0, 0, 0, 0.6))
	var col := UiKit.centre_column(self, 520)
	var p := UiKit.panel("Box")
	col.add_child(p)
	var v := UiKit.vbox(16)
	p.add_child(v)
	var l := UiKit.label(_text, UiKit.FONT_HEAD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	var row := UiKit.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	yes_button = UiKit.button(_yes, _answer.bind(true), "Yes")
	no_button = UiKit.button(_no, _answer.bind(false), "No")
	yes_button.custom_minimum_size.x = 160
	no_button.custom_minimum_size.x = 160
	row.add_child(yes_button)
	row.add_child(no_button)


func default_focus() -> Control:
	return no_button


func back() -> bool:
	_answer(false)
	return true


func _answer(yes: bool) -> void:
	queue_free()
	if yes and _on_yes.is_valid():
		_on_yes.call()
