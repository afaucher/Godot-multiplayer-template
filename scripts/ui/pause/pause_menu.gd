class_name PauseMenu
extends Screen
## The pause menu (docs/SPEC.md 2.5): Resume, Settings, Invite friends, Leave match (with a confirm). Online nothing
## pauses (cast); solo, the router pauses the tree and the shared clock while this is open.

var resume_button: Button
var invite_button: Button


func build() -> void:
	UiKit.backdrop(self, Color(0, 0, 0, 0.55))
	var col := UiKit.centre_column(self, 380, "Pause")
	var t := UiKit.title("Paused" if Session.is_solo() else "Menu")
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)
	if not Session.is_solo():
		var l := UiKit.dim("The match keeps running")
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	resume_button = UiKit.button("Resume", func() -> void: screens.close_pause(), "Resume")
	col.add_child(resume_button)
	col.add_child(UiKit.button("Settings", func() -> void: screens.open_settings(), "Settings"))
	invite_button = UiKit.button("Invite friends", func() -> void: Session.invite_friends(), "Invite")
	invite_button.visible = Session.steam_available() and not Session.is_solo()
	col.add_child(invite_button)
	col.add_child(UiKit.button("Leave match", _leave, "Leave"))
	var v := UiKit.dim(BuildVersion.text())
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(v)


func default_focus() -> Control:
	return resume_button


func back() -> bool:
	screens.close_pause()
	return true


func _leave() -> void:
	var q := "Leave the match? A bot takes your seat." if not Session.is_host() or Session.is_solo() else "Leave? You are hosting: the game ends for everyone."
	screens.ask(q, "Leave", "Stay", func() -> void: Session.leave())
