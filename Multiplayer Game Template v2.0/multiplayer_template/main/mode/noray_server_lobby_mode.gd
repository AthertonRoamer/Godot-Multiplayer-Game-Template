class_name NorayServerLobbyMode
extends NorayLobbyMode

#basically noray lobby mode that can be controlled directly and without a lobby manager

var matchmaker : Matchmaker

func _init() -> void:
	id = "noray_server_lobby"
	tag_list.append("lobby")


func open() -> void:
	default_port = Network.port #save default port for later
	noray_manager = NorayManager.new()
	noray_manager.name = "NorayManager" #(named, so add_node can check it kept the name)
	matchmaker = Main.main.matchmaker_scene.instantiate() #
	add_node(matchmaker)
	if Main.has_arg_option("--custom-noray-ip"):
		noray_manager.custom_noray_server_ip = Main.get_arg_option_parameter("--custom-noray-ip")
	add_node(noray_manager)
	lobby = Main.main.lobby_scene.instantiate()
	lobby.is_master = true
	add_node(lobby)
	
	#lobby_manager = Main.main.lobby_manager_scene.instantiate()
	#Main.main.add_child(lobby_manager, true)
	
	Main.output("Opening noray server lobby mode")


func close() -> void:
	Network.port = default_port #restore default port
	#lobby_manager.close_peer()
	#lobby_manager.queue_free()
	free_node(lobby)
	free_node(matchmaker) #(was left in the tree before, where the next mode's Matchmaker would have been renamed)
	free_node(noray_manager)
	Network.close_peer()
	Main.output("Closing noray server lobby mode")
