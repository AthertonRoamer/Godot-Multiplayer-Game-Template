class_name GameLoadSyncroniser
extends Node
#class for keeping track of which peers have loaded the game and alerting lobby when all loading is complete
#The messages are reliable: a lost "loaded" report would leave the lobby waiting for good. Peers are counted by id, so a member who leaves while
#the others load stops being waited for, and a report sent twice counts once.

signal all_loading_complete

var lobby : Lobby
var on_game_loaded : Signal
var loaded_ids : Dictionary = {} #lobby: peer id -> true, every peer (the lobby too) that has loaded the game
var _complete : bool = false


func initiate_loading() -> void:
	reset()
	_watch_members()
	load_game.rpc()


@rpc("authority", "call_local", "reliable")
func load_game() -> void:
	if not on_game_loaded.is_connected(_on_loading_complete):
		on_game_loaded.connect(_on_loading_complete)
	lobby.load_game()


func _on_loading_complete() -> void:
	#on loading complete for this one peer, not all peers
	if lobby.is_master:
		loaded_ids[multiplayer.get_unique_id()] = true
		review_loading_status()
	else:
		submit_game_loaded.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func submit_game_loaded() -> void:
	if lobby.is_master:
		loaded_ids[multiplayer.get_remote_sender_id()] = true
		review_loading_status()


func review_loading_status() -> void:
	if _complete or not loaded_ids.has(multiplayer.get_unique_id()):
		return
	for member in lobby.members:
		if not loaded_ids.has(member.id):
			return
	#loading complete for all peers
	_complete = true
	all_loading_complete.emit()


func reset() -> void:
	loaded_ids.clear()
	_complete = false


## A member who leaves while the others load is no longer waited for.
func _watch_members() -> void:
	if lobby.has_signal("member_left") and not lobby.member_left.is_connected(_on_member_left):
		lobby.member_left.connect(_on_member_left)


func _on_member_left(_member : LobbyMember) -> void:
	if lobby.is_master and not loaded_ids.is_empty():
		review_loading_status()
