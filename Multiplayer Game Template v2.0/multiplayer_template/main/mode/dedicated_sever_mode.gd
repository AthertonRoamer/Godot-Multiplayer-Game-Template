class_name DedicatedServerMode
extends Mode

var lobby_manager : LobbyManager
var lobby_database : LobbyDatabase
var matchmaker : Matchmaker

func _init() -> void:
	id = "server"


func open() -> void:
	super()
	lobby_manager = Main.main.lobby_manager_scene.instantiate()
	lobby_manager.is_master = true
	add_node(lobby_manager)
	
	lobby_database = Main.main.lobby_database_scene.instantiate()
	add_node(lobby_database)
	
	matchmaker = Main.main.matchmaker_scene.instantiate()
	matchmaker.is_master = true
	add_node(matchmaker)
	
	Main.output("Opening server mode")
	if Main.has_arg_option("--launch-server"): #so a headless server starts serving without menu clicks
		launch_server()

	
func close() -> void:
	close_server()
	free_node(lobby_manager)
	free_node(lobby_database)
	free_node(matchmaker)
	Main.output("Closing server mode")
	super()


func launch_server() -> void:
	Network.initiate_enet_server()
	
	
func launch_local_server() -> void:
	Network.server_browser.broadcast_data["type"] = "server"
	Network.initiate_local_enet_server()
	
	
func close_server() -> void:
	Network.close_peer()
	Network.server_browser.stop_broadcast()
	
	
func launch_lobby(extra_args : Array[String] = []) -> int: #returns the new lobby's port
	return lobby_manager.launch_lobby(extra_args)
	
	
func get_additional_lobby_args() -> Array[String]:
	return []
