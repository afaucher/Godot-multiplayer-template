class_name FakeSteam
extends Object
## A stand-in for the GodotSteam singleton (docs/SPEC.md 5.8), installed with SteamIdentity.use_for_tests(fake): lobby,
## invite, avatar and fake-lag code runs with no Steam client. Extended from babamech 0d27844 tests/test_steam_lobby.gd.
## Records every call so a test can check what was asked.

signal lobby_created(result: int, id: int)
signal lobby_joined(lobby: int, permissions: int, locked: bool, response: int)
signal lobby_match_list(lobbies: Array)
signal join_requested(lobby: int, friend: int)
signal avatar_image_loaded(avatar_id: int, index: int, w: int, h: int)

var created_calls: Array = []     ## [type, max]
var joins: Array = []
var left: Array = []
var data := {}
var filters: Array = []
var list_requests := 0
var invite_dialogs: Array = []
var config_values := {}           ## id -> value
var avatars := {}                 ## steam id -> Color (an image is made from it)
var friend_names := {}


func run_callbacks() -> void:
	pass


func getPersonaName() -> String:
	return "Fake Player"


func getSteamID() -> int:
	return 1234


func createLobby(type: int, max_members: int) -> void:
	created_calls.append([type, max_members])


func joinLobby(id: int) -> void:
	joins.append(id)


func leaveLobby(id: int) -> void:
	left.append(id)


func setLobbyData(id: int, key: String, value: String) -> void:
	data["%d/%s" % [id, key]] = value


func getLobbyData(id: int, key: String) -> String:
	return str(data.get("%d/%s" % [id, key], ""))


func getLobbyOwner(_id: int) -> int:
	return 1234


func getFriendPersonaName(id: int) -> String:
	return str(friend_names.get(id, ""))


func addRequestLobbyListDistanceFilter(_d: int) -> void:
	pass


func addRequestLobbyListStringFilter(key: String, value: String, cmp: int) -> void:
	filters.append([key, value, cmp])


func addRequestLobbyListFilterSlotsAvailable(n: int) -> void:
	filters.append(["slots", str(n), 0])


func requestLobbyList() -> void:
	list_requests += 1


func activateGameOverlayInviteDialog(id: int) -> void:
	invite_dialogs.append(id)


func setGlobalConfigValueInt32(id: int, value: int) -> bool:
	config_values[id] = value
	return true


func setGlobalConfigValueFloat(id: int, value: float) -> bool:
	config_values[id] = value
	return true


## 0 = no avatar; otherwise a handle (the steam id itself).
func getSmallFriendAvatar(id: int) -> int:
	return id if avatars.has(id) else 0


func getImageSize(_handle: int) -> Dictionary:
	return {"width": 4, "height": 4}


func getImageRGBA(handle: int) -> Dictionary:
	var c: Color = avatars.get(handle, Color.BLACK)
	var buf := PackedByteArray()
	for i in 16:
		buf.append_array(PackedByteArray([c.r8, c.g8, c.b8, 255]))
	return {"success": true, "buffer": buf}
