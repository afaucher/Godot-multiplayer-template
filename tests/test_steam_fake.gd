extends TestCase
## Steam lobby, browse, invite, avatar and fake-lag paths against FakeSteam (docs/SPEC.md 7.3), headless:
## 1. Quick join's pick and the browser rows (NetSession.pick_lobby / describe_lobbies): other builds and protocols are
##    hidden, full lobbies listed but not joinable, in-match lobbies joinable (drop-in).
## 2. Ghost lobby (SteamLobby, babamech): a createLobby / joinLobby answered after leave() is left at once.
## 3. Lobby data: game key, version, protocol, the lobby type from Settings, the list filters.
## 4. Invites: an overlay "Join game" while running becomes Session.pending_invite and invite_received.
## 5. Avatars: SteamAvatar builds a texture from the fake's RGBA.
## 6. The link simulator on Steam: NetSteamLink sets the fake-lag config values for "coast" and clears them for "off".


func setup() -> void:
	_pick()
	var fake := FakeSteam.new()
	SteamIdentity.use_for_tests(fake)
	await frames(2)   # SteamLobby wires itself to the fake in _process
	await _ghost(fake)
	_lobby_data(fake)
	await _invite(fake)
	_avatar(fake)
	_fake_lag(fake)
	SteamIdentity.reset_for_tests()
	SteamAvatar.reset_for_tests()
	await frames(1)
	fake.free()
	finish()


func _pick() -> void:
	var v := "build-1"
	var p := str(NetSession.PROTOCOL)
	var rows := {
		1: {"version": "other", "protocol": p, "seats_free": "3", "state": "lobby"},
		2: {"version": v, "protocol": p, "seats_free": "0", "state": "lobby"},
		3: {"version": v, "protocol": p, "seats_free": "2", "state": "match", "name": "Ava's game"},
		4: {"version": v, "protocol": "999", "seats_free": "2", "state": "lobby"},
		5: {"version": v, "protocol": p, "seats_free": "1", "state": "lobby"},
	}
	var data := func(lid: int, key: String) -> String: return str((rows.get(lid, {}) as Dictionary).get(key, ""))
	eq(NetSession.pick_lobby([1, 2, 3, 4, 5], data, v), 3, "Quick join takes the first joinable lobby, mid-match included")
	eq(NetSession.pick_lobby([1, 2, 4], data, v), 0, "nothing joinable: 0")
	var listed := NetSession.describe_lobbies([1, 2, 3, 4, 5], data, v)
	eq(listed.size(), 3, "the browser hides other builds and protocols")
	eq(bool(listed[0]["joinable"]), false, "a full lobby is listed but not joinable")
	eq(str(listed[1]["name"]), "Ava's game", "rows carry the lobby name")
	eq(str(listed[1]["state"]), "match", "rows carry the state")


func _ghost(fake: FakeSteam) -> void:
	var lob: SteamLobby = Session.lobby
	var created: Array = []
	var on_created := func(id: int) -> void: created.append(id)
	lob.created.connect(on_created)
	check(lob.create(4), "create() asks Steam")
	lob.leave()
	fake.lobby_created.emit(1, 99)
	check(fake.left.has(99), "a lobby created after leave() is left at once (no ghost)")
	eq(lob.lobby_id, 0, "and it never becomes our lobby")
	eq(created.size(), 0, "and `created` is not emitted")
	check(lob.create(4, "public"), "the next create() is allowed")
	fake.lobby_created.emit(1, 77)
	eq(lob.lobby_id, 77, "a normal creation opens the lobby")
	eq(created, [77], "`created` fires for it")
	eq(int(fake.created_calls[1][0]), SteamLobby.TYPES["public"], "the lobby type is passed to Steam")
	eq(int(fake.created_calls[0][0]), SteamLobby.TYPES["friends"], "friends-only is the default lobby type")
	lob.leave()
	check(lob.join(55), "join() asks Steam")
	lob.leave()
	fake.lobby_joined.emit(55, 0, false, SteamLobby.ENTER_SUCCESS)
	check(fake.left.has(55), "a lobby entered after leave() is left at once")
	lob.created.disconnect(on_created)


func _lobby_data(fake: FakeSteam) -> void:
	var lob: SteamLobby = Session.lobby
	lob.create(4)
	fake.lobby_created.emit(1, 42)
	eq(fake.getLobbyData(42, "game"), SteamLobby.LOBBY_GAME_KEY, "lobby data: the game key")
	eq(fake.getLobbyData(42, "version"), Session.build, "lobby data: the build stamp")
	eq(fake.getLobbyData(42, "protocol"), str(NetSession.PROTOCOL), "lobby data: the protocol")
	lob.leave()
	fake.filters.clear()
	check(Session.browse(), "browse() asks Steam for the list")
	var keys := []
	for f: Array in fake.filters:
		keys.append(f[0])
	check(keys.has("game") and keys.has("version"), "the list filters on game key and build (%s)" % [keys])
	check(not keys.has("seats_free"), "the browser also lists full lobbies")
	var rows: Array = []
	Session.lobbies_listed.connect(func(r: Array) -> void: rows.append_array(r), CONNECT_ONE_SHOT)
	fake.setLobbyData(7, "version", Session.build)
	fake.setLobbyData(7, "protocol", str(NetSession.PROTOCOL))
	fake.setLobbyData(7, "seats_free", "2")
	fake.setLobbyData(7, "name", "Test's game")
	fake.lobby_match_list.emit([7])
	eq(rows.size(), 1, "the listed lobby reaches the browser")
	# Quick join with nothing open ends with a plain reason.
	check(Session.join_first(), "Quick join asks for the list")
	fake.lobby_match_list.emit([])
	eq(Session.last_reason, NetSession.NO_LOBBIES, "Quick join with nothing open says so")
	# Hosting gets as far as the transport (this test build has no SteamMultiplayerPeer).
	check(Session.host_steam(), "host_steam() opens a lobby")
	fake.lobby_created.emit(1, 43)
	check(Session.last_reason != "" or Session.online(), "the lobby answer moves the session on (%s)" % Session.last_reason)
	Session.leave()


func _invite(fake: FakeSteam) -> void:
	var got: Array = []
	Session.invite_received.connect(func(lid: int, who: String) -> void: got.append([lid, who]), CONNECT_ONE_SHOT)
	fake.friend_names[555] = "Ava"
	fake.join_requested.emit(88, 555)
	await frames(1)
	eq(got.size(), 1, "an overlay invite reaches the menu")
	eq(str(got[0][1]), "Ava", "with the inviter's name")
	eq(int(Session.pending_invite.get("lobby", 0)), 88, "and waits in pending_invite until answered")
	Session.pending_invite = {}


func _avatar(fake: FakeSteam) -> void:
	fake.avatars[321] = Color.RED
	var tex := SteamAvatar.request(321)
	check(tex != null, "an avatar texture is built from Steam's image")
	if tex != null:
		eq(tex.get_width(), 4, "at Steam's size")
	check(SteamAvatar.request(999) == null, "no avatar: null, no callback")


func _fake_lag(fake: FakeSteam) -> void:
	NetSteamLink.apply(fake, "coast")
	eq(int(fake.config_values.get(NetSteamLink.LAG_RECV, -1)), 30, "coast: Steam lag 45 - 15 ms")
	near(float(fake.config_values.get(NetSteamLink.LOSS_RECV, -1.0)), 1.5, 0.001, "coast: 1.5% loss")
	NetSteamLink.apply(fake, "off")
	eq(int(fake.config_values.get(NetSteamLink.LAG_RECV, -1)), 0, "off: no lag")
