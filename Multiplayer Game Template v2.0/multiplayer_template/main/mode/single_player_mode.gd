class_name SinglePlayerMode
extends Mode

##Runs a match in this process alone: no server, no port and no second process. This process holds the master lobby, as a lobby process would, and
##its one member is the local player. Godot's OfflineMultiplayerPeer makes RPCs and is_server() behave as on a server nobody else has joined,
##so a game made for the multiplayer modes runs unchanged. A game can check lobby.single_player to do something different here (add bots, pause...).

var lobby : Lobby
var my_member_data : LobbyMember


func _init() -> void:
	id = "single_player"


func open() -> void:
	super()
	Main.output("Opening single player mode")
	Network.initiate_offline()

	lobby = Main.main.lobby_scene.instantiate()
	lobby.is_master = true
	lobby.single_player = true
	add_node(lobby)

	my_member_data = Lobby.lobby_member_class.new()
	my_member_data.name = Main.main.configuration.default_player_name
	my_member_data.version = ProjectSettings.get_setting("application/config/version")
	lobby.add_local_member(my_member_data)


func close() -> void:
	free_node(lobby) #(takes a match still running with it)
	Network.close_peer()
	Main.output("Closing single player mode")
	super()


func start_game() -> void:
	lobby.trigger_request_begin_game()


func leave_lobby() -> void: #there is nobody to leave behind, so leaving only ends the match
	if lobby.game_manager.in_game or lobby.game_manager.is_game_loaded:
		lobby.trigger_end_game()


func get_game() -> Node:
	if lobby.game_manager.has_method("get_game"):
		return lobby.game_manager.get_game()
	else:
		Main.output("CRITICAL ERROR: Get game returned null")
		return null
