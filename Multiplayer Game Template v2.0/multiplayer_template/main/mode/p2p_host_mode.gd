class_name P2PHostMode
extends Mode

signal left_lobby #new menu: this player is no longer in the lobby, with the reason in leave_message if they didn't choose to leave

enum CLIENT_STATE {NOT_CONNECTED, CONNECTING_TO_LOBBY, CONNECTED_TO_LOBBY}

var state : int = CLIENT_STATE.NOT_CONNECTED
var lobby : Lobby
var lobby_manager : LobbyManager 
var lobby_database : LobbyDatabase

var my_member_data : LobbyMember = LobbyMember.new()

var session_join : Dictionary = {} #new menu: what this player shows the lobby to get in as its host. Empty: it joins the old menu's way
var leave_message : String = ""
var hosting_blocked : bool = false #another copy of the game on this computer is already hosting

var has_authority : bool = false

var lobby_name : String = "LobbyName"

var lobby_lan_broadcast : bool = false

var custom_noray_ip : String = ""

var join_retry_count : int = 0
const MAX_JOIN_RETRIES : int = 100
const JOIN_RETRY_DELAY : float = 1.0

func _init() -> void:
	id = "p2p_host"
	Network.connected_to_server.connect(_on_connected_to_server)
	Network.connection_failed.connect(_on_connection_failed)
	Network.server_disconnected.connect(_on_disconnected_to_server)


func open() -> void:
	super()
	
	lobby = Main.main.lobby_scene.instantiate()
	lobby.accepted_into_lobby.connect(_on_accepted_into_lobby)
	lobby.received_external_address.connect(_on_lobby_external_address_received)
	lobby.authority_acknowleged.connect(_on_authority_acknowleged)
	add_node(lobby)
	lobby.session.sent_away.connect(_on_sent_away)
	
	lobby_manager = Main.main.lobby_manager_scene.instantiate()
	lobby_manager.is_master = true
	lobby_manager.server_failed.connect(func() -> void: hosting_blocked = true)
	add_node(lobby_manager)
	
	lobby_database = Main.main.lobby_database_scene.instantiate()
	add_node(lobby_database)
	lobby_database.data_changed.connect(_on_lobby_data_changed)
	
	my_member_data = Lobby.lobby_member_class.new()
	
	Main.output("Opening p2p host mode") 
	
	
func close() -> void:
	lobby.session.say_goodbye()
	Network.close_peer()
	
	free_node(lobby)
	free_node(lobby_manager)
	free_node(lobby_database)
	
	Network.port = Main.main.configuration.server_port #reset Network port to default
	
	Main.output("Closing p2p host mode")
	super()
	
	
func host() -> void:
	Main.output("Hosting p2p game")
	lobby_lan_broadcast = false
	launch_lobby()
	
	
func host_with_lan() -> void:
	Main.output("Hosting p2p game")
	lobby_lan_broadcast = true
	launch_lobby()
	
	
##How the new menu hosts on the LAN: this player is always the host, and the lobby closes when they leave.
func host_through_session(max_players : int) -> void:
	session_join = {"key": Crypto.new().generate_random_bytes(16).hex_encode(), "max_players": max_players}
	host_with_lan()


func _on_sent_away(reason : String) -> void:
	leave_message = reason
	leave_lobby.call_deferred() #not from inside the message that said so


func launch_lobby() -> void:
	if lobby_database.data.size() < 1: #only allow one lobby at a time
		lobby_manager.launch_lobby()
		


func join_lobby(data : LobbyData, member_data : LobbyMember) -> void:
	state = CLIENT_STATE.CONNECTING_TO_LOBBY
	my_member_data = member_data
	my_member_data.version = ProjectSettings.get_setting("application/config/version")
	var ip : String = data.stats.ip
	if ip == "" or ip == "server":
		ip = "127.0.0.1"
	Network.close_peer()
	Network.port = data.stats.lobby_port
	Network.initiate_enet_client(ip) #P2P hosting is ENet only
	
	
func request_membership_in_lobby(member : LobbyMember) -> void:
	if state == CLIENT_STATE.CONNECTED_TO_LOBBY:
		var serialized_member : Dictionary = member.serialize_to_dictionary()
		lobby.initiate_membership_request(serialized_member)
		Main.output("Requesting membership in lobby")
	else:
		push_warning("In p2p host mode tried to request membership in lobby while not connected to lobby")
		
		
func _on_accepted_into_lobby() -> void:
	var me : LobbyMember = lobby.get_member_by_id(Main.main.multiplayer.get_unique_id())
	if me != null:
		my_member_data.name = me.name #the lobby may have numbered it ("Player 2") if the name was taken
	
	
func _on_authority_acknowleged(member_has_authority : bool) -> void:
	has_authority = member_has_authority
	Main.output("Authority: " + str(has_authority))
	
	
func _on_lobby_external_address_received(ip : String, port : int) -> void:
	Main.output("Lobby external ip: " + ip + " external port: " + str(port))
		
		
func _on_lobby_data_changed() -> void:
	if lobby_database.data.values().size() == 0:
		return
	var data : LobbyData = lobby_database.data.values()[0]
	match state:
		CLIENT_STATE.NOT_CONNECTED:
			join_lobby(data, my_member_data)
		CLIENT_STATE.CONNECTING_TO_LOBBY:
			if data.stats.lobby_port != Network.port:
				join_retry_count = 0
				join_lobby(data, my_member_data)
			
			
func shut_down_lobby() -> void:
	lobby_manager.close_all_lobbys()
			
			
func leave_lobby() -> void:
	lobby.leave_lobby()
	if not session_join.is_empty():
		state = CLIENT_STATE.NOT_CONNECTED
		left_lobby.emit()
	
	
func quit_match() -> void: #the lobby runs on this player's computer, so the match ends for everyone
	if not session_join.is_empty():
		leave_lobby()
		return
	lobby.trigger_request_end_game()


func get_additional_lobby_args() -> Array[String]:
	var args : Array[String] = ["--name " + lobby_name]
	if not session_join.is_empty():
		args.append_array(["--creator-key " + session_join["key"], "--lobby-max-members %d" % session_join["max_players"], "--close-with-host"])
	if lobby_lan_broadcast:
		args.append("--lan-broadcast")
	if custom_noray_ip != "":
		args.append("--custom-noray-ip " + custom_noray_ip)
	return args
	
	
func _on_connected_to_server() -> void:
	match state:
		CLIENT_STATE.CONNECTING_TO_LOBBY:
			join_retry_count = 0
			state = CLIENT_STATE.CONNECTED_TO_LOBBY
			if session_join.is_empty():
				request_membership_in_lobby(my_member_data)
			else:
				lobby.session.request_join(my_member_data, {"key": session_join["key"]})


func _on_connection_failed() -> void:
	match state:
		CLIENT_STATE.CONNECTING_TO_LOBBY:
			Network.port = Main.main.configuration.server_port
			state = CLIENT_STATE.NOT_CONNECTED
			if join_retry_count < MAX_JOIN_RETRIES:
				join_retry_count += 1
				Main.output("Lobby join failed, retrying (%d/%d)..." % [join_retry_count, MAX_JOIN_RETRIES])
				await Main.main.get_tree().create_timer(JOIN_RETRY_DELAY).timeout
				if state == CLIENT_STATE.NOT_CONNECTED and lobby_database.data.values().size() > 0:
					join_lobby(lobby_database.data.values()[0], my_member_data)
			else:
				join_retry_count = 0
		_:
			state = CLIENT_STATE.NOT_CONNECTED
			
		
func _on_disconnected_to_server() -> void:
	match state:
		CLIENT_STATE.CONNECTED_TO_LOBBY:
			if lobby.game_manager.is_game_loaded:
				lobby.end_game()
			Network.port = Main.main.configuration.server_port
			if not session_join.is_empty():
				leave_message = "Lost connection" if leave_message == "" else leave_message
				left_lobby.emit.call_deferred()
	state = CLIENT_STATE.NOT_CONNECTED
	
	
func get_game() -> Node:
	if lobby.game_manager.has_method("get_game"):
		return lobby.game_manager.get_game()
	else:
		Main.output("CRITICAL ERROR: Get game returned null")
		return null
