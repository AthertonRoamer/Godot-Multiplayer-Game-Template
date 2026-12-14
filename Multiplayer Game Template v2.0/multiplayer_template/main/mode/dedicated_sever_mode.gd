class_name DedicatedServerMode
extends Mode

var lobby_manager : LobbyManager
var lobby_database : LobbyDatabase
var matchmaker : Matchmaker
var signaling_coordinator : SignalingCoordinator #while serving over WebRTC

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
	_free_signaling_coordinator() #of a server launched before
	Network.transport = Main.main.configuration.get_online_transport()
	if Network.transport == NetworkManager.Transport.WEBRTC:
		signaling_coordinator = SignalingCoordinator.new()
		signaling_coordinator.name = "SignalingCoordinator"
		signaling_coordinator.port = Network.signaling_port
		signaling_coordinator.bind_ip = Network.bind_ip
		add_node(signaling_coordinator)
	Network.initiate_server()


func launch_local_server() -> void:
	_free_signaling_coordinator()
	Network.transport = NetworkManager.Transport.ENET #LAN servers are always ENet
	Network.server_browser.broadcast_data["type"] = "server"
	Network.initiate_local_server()


func close_server() -> void:
	_free_signaling_coordinator()
	Network.close_peer()
	Network.server_browser.stop_broadcast()


func _free_signaling_coordinator() -> void:
	free_node(signaling_coordinator)
	signaling_coordinator = null


func launch_lobby(extra_args : Array[String] = []) -> int: #returns the new lobby's port
	return lobby_manager.launch_lobby(extra_args)
	
	
func get_additional_lobby_args() -> Array[String]:
	if Network.transport == NetworkManager.Transport.WEBRTC: #lobbies serve the way this server does
		return ["--transport webrtc"]
	return []
