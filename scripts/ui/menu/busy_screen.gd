class_name BusyScreen
extends Screen
## Shown while a lobby is opening or joining (docs/SPEC.md 2.2): the session's status line and Cancel. A failure comes
## back as a plain reason on the main menu ("No lobbies open right now", "Different build", "Lobby is full").

var status_label: Label
var cancel_button: Button


func build() -> void:
	UiKit.backdrop(self)
	var col := UiKit.centre_column(self, 460, "Busy")
	var t := UiKit.heading("Connecting")
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	status_label = UiKit.label(_status(), UiKit.FONT)
	status_label.name = "Status"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(status_label)
	cancel_button = UiKit.button("Cancel", func() -> void: Session.leave(), "Cancel")
	col.add_child(cancel_button)
	add_child(BuildVersion.make_label())


func _status() -> String:
	return Session.status_text if Session.status_text != "" else "Opening a session..."


func default_focus() -> Control:
	return cancel_button


func back() -> bool:
	Session.leave()
	return true


func refresh() -> void:
	status_label.text = _status()
