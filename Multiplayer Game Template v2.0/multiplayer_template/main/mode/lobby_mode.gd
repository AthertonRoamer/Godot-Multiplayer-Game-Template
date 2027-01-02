class_name LobbyMode
extends Mode

const SPARE_CONNECTIONS : int = 4 #beyond max_members, so a player a full lobby turns away can be told why

var lobby_manager : LobbyManager
var lobby : Lobby

var lan_broadcast : bool = false

var default_port : int

func _init() -> void:
	id = "lobby"
	tag_list.append("lobby")


func open() -> void:
	super()
	default_port = Network.port #save default port for later
	lobby = Main.main.lobby_scene.instantiate()
	lobby.is_master = true
	add_node(lobby)
	lobby_manager = Main.main.lobby_manager_scene.instantiate()
	add_node(lobby_manager)
	
	Main.output("Opening lobby mode")


func close() -> void:
	Network.port = default_port #restore default port
	lobby_manager.close_peer()
	free_node(lobby_manager)
	free_node(lobby)
	Network.close_peer()
	super()
	Main.output("Closing lobby mode")
	
	
func launch_server() -> void:
	Network.port = lobby.stats.lobby_port
	Network.max_clients = lobby.stats.max_members + SPARE_CONNECTIONS
	#WebRTC only when a WebRTC dedicated server launched this lobby (and said so): P2P and LAN lobbies are ENet, whatever the configuration says
	var webrtc : bool = Main.get_arg_option_parameter("--transport").to_lower() == "webrtc"
	Network.transport = NetworkManager.Transport.WEBRTC if webrtc else NetworkManager.Transport.ENET
	Network.initiate_server()
	if lan_broadcast and not webrtc:
		Network.server_browser.broadcast_data["type"] = "lobby"
		Network.server_browser.broadcast_data["port"] = Network.port
		Network.server_browser.broadcast_data["server_name"] = lobby.stats.name
		#for the new menu's list, which shows how full each game is and keeps it current
		Network.server_browser.broadcast_data["id"] = Crypto.new().generate_random_bytes(8).hex_encode()
		Network.server_browser.broadcast_data["game"] = GameVersion.game_name()
		_describe_lobby()
		lobby.stats.changed.connect(_describe_lobby)
		Network.server_browser.start_broadcast()


func _describe_lobby() -> void:
	Network.server_browser.broadcast_data["players"] = lobby.stats.current_member_count
	Network.server_browser.broadcast_data["max_players"] = lobby.stats.max_members
	Network.server_browser.broadcast_data["in_match"] = not lobby.stats.available_to_join

	
func get_game() -> Node:
	if lobby.game_manager.has_method("get_game"):
		return lobby.game_manager.get_game()
	else:
		Main.output("CRITICAL ERROR: Get game returned null")
		return null
