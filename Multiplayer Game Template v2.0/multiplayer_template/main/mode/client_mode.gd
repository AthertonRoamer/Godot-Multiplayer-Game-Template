class_name ClientMode
extends Mode

signal left_lobby #this client is no longer in its lobby: it left, or the lobby dropped it. From a server's lobby it heads back to the server

enum CLIENT_STATE {NOT_CONNECTED, CONNECTING_TO_SERVER, CONNECTED_TO_SERVER, CONNECTING_TO_LOBBY, CONNECTED_TO_LOBBY}

var state : int = CLIENT_STATE.NOT_CONNECTED
	#set(s):
		#state = s
		#print("State to ", state)
		#print_stack()
var lobby : Lobby
var matchmaker : Matchmaker

var server_ip : String = ""
var server_port : int = 3000
var server_transport : NetworkManager.Transport = NetworkManager.Transport.ENET #how this client reached the server, to go back the same way

var has_authority : bool = false
var my_member_data : LobbyMember = LobbyMember.new()

var noray_manager : NorayManager

var custom_noray_ip : String = ""

var session_join : Dictionary = {} #new menu: what this client shows the lobby to get in (LobbySession.request_join). Empty: it joins the old menu's way
var leave_message : String = "" #new menu: why this client is no longer in its lobby, if it didn't choose to leave

signal reconnecting_started #new menu: the connection to the lobby is lost, and this client tries to get back in. accepted_into_lobby or left_lobby follows
var reconnecting : bool = false
var _reconnect_attempt_failed : bool = false
var _lobby_address : String = "" #the lobby this client is in, or on its way to
var _lobby_port : int = 0
var _id_in_lobby : int = 0 #this client's peer id as a member, or 0 before it is one

var _created_test_lobby : bool = false #--create-lobby has been acted on
var _pending_lobby_port : int = -1 #a lobby the server is starting for this client, which it joins as soon as the lobby shows up

func _init() -> void:
	id = "client"
	Network.connected_to_server.connect(_on_connected_to_server)
	Network.connection_failed.connect(_on_connection_failed)
	Network.server_disconnected.connect(_on_disconnected_to_server)


func open() -> void:
	super()
	
	matchmaker = Main.main.matchmaker_scene.instantiate() #
	add_node(matchmaker)
	matchmaker.lobby_launched.connect(_on_lobby_launched)
	matchmaker.game_refused.connect(_on_game_refused)
	matchmaker.database.data_changed.connect(_join_pending_lobby)

	lobby = Main.main.lobby_scene.instantiate()
	lobby.authority_acknowleged.connect(_on_authority_acknowleged)
	lobby.accepted_into_lobby.connect(_on_accepted_into_lobby)
	add_node(lobby)
	lobby.session.sent_away.connect(_on_sent_away)
	
	Main.output("Opening client mode") 
	server_port = Network.port #save default port so we can put it back when we close the mode
	if Main.has_arg_option("--join-server"): #so a client can join without menu clicks (for testing, like the server's --launch-server)
		join_server(Main.get_arg_option_parameter("--join-server"))

	
func close() -> void:
	reconnecting = false
	lobby.session.say_goodbye()
	Network.close_peer()
	close_local_client()
	_free_noray_manager()
	#a closed mode must stop reacting to the network, or it would answer the next mode's connections too
	Network.connected_to_server.disconnect(_on_connected_to_server)
	Network.connection_failed.disconnect(_on_connection_failed)
	Network.server_disconnected.disconnect(_on_disconnected_to_server)
	state = CLIENT_STATE.NOT_CONNECTED

	free_node(matchmaker)
	free_node(lobby)
	
	Network.port = server_port #reset Network port to default
	
	Main.output("Closing client mode")
	
	super()
	
	
##transport: a NetworkManager.Transport, or -1 for the configured online transport. A LAN server is always ENet.
func join_server(ip : String, transport : int = -1):
	state = CLIENT_STATE.CONNECTING_TO_SERVER
	server_ip = ip #save server ip for later
	server_transport = Main.main.configuration.get_online_transport() if transport == -1 else transport as NetworkManager.Transport
	Network.transport = server_transport
	_pending_lobby_port = -1 #a lobby asked of another server (or before reconnecting) must not be matched by port on this one
	matchmaker.active = true #only the server has the lobby list, a lobby doesn't
	Network.initiate_client(ip)


func stop_connecting() -> void: #gives up on a server that hasn't answered
	if state == CLIENT_STATE.CONNECTING_TO_SERVER:
		state = CLIENT_STATE.NOT_CONNECTED
		Network.close_peer()


func return_to_server() -> void:
	Main.output("Attempting to join server")
	Network.port = server_port
	join_server(server_ip, server_transport)


func create_lobby(lobby_name : String) -> void: #asks the server to start a lobby, and joins it once it is up
	if state == CLIENT_STATE.CONNECTED_TO_SERVER:
		matchmaker.request_new_lobby.rpc_id(1, lobby_name)


func _on_game_refused(_server_game : String, _server_version : String) -> void: #the server runs another game or version, so there is nothing to do on it
	state = CLIENT_STATE.NOT_CONNECTED
	Network.close_peer.call_deferred() #not from inside the multiplayer API's authentication callback


func _on_lobby_launched(port : int) -> void:
	_pending_lobby_port = port
	_join_pending_lobby()


func _join_pending_lobby() -> void:
	if _pending_lobby_port == -1 or state != CLIENT_STATE.CONNECTED_TO_SERVER:
		return
	for data in matchmaker.database.data.values():
		if data.stats.lobby_port == _pending_lobby_port:
			_pending_lobby_port = -1
			join_lobby(data)
			return

	
func launch_local_client() -> void:
	Network.server_browser.start_listening()
	
	
func close_local_client() -> void:
	Network.server_browser.stop_listening()
	
	
func direct_join_lobby(ip : String, port : int, member_data : LobbyMember = my_member_data) -> void:
	state = CLIENT_STATE.CONNECTING_TO_LOBBY
	my_member_data = member_data
	my_member_data.version = ProjectSettings.get_setting("application/config/version")
	_connect_to_lobby(ip, port)

	
func join_noray_lobby(game_id : String, member_data : LobbyMember = my_member_data) -> void:
	Network.close_peer()
	_free_noray_manager() #a previous attempt's manager must not answer this attempt's connect
	noray_manager = NorayManager.new()
	noray_manager.name = "NorayManager" #(named, so add_node can check it kept the name)
	add_node(noray_manager)
	if custom_noray_ip != "":
		noray_manager.custom_noray_server_ip = custom_noray_ip
	my_member_data = member_data
	my_member_data.version = ProjectSettings.get_setting("application/config/version")
	server_port = Network.port
	state = CLIENT_STATE.CONNECTING_TO_LOBBY
	matchmaker.active = false
	noray_manager.initiate_noray_client(game_id)


func _free_noray_manager() -> void:
	free_node(noray_manager) #leaves the tree now (disconnecting from Noray), not at the end of the frame
	noray_manager = null


	
func join_lobby(data : LobbyData, member_data : LobbyMember = my_member_data) -> void:
	state = CLIENT_STATE.CONNECTING_TO_LOBBY
	my_member_data = member_data
	my_member_data.version = ProjectSettings.get_setting("application/config/version")
	_connect_to_lobby(data.stats.ip, data.stats.lobby_port)


##How the new menu joins a lobby: through its LobbySession, which says why when it refuses. how: see LobbySession.request_join. ip "server" is a
##lobby of the server this client is on. However it goes wrong, left_lobby follows, with the reason in leave_message.
func join_through_session(ip : String, port : int, how : Dictionary = {}) -> void:
	session_join = how.duplicate()
	session_join["through_session"] = true
	leave_message = ""
	_id_in_lobby = 0
	direct_join_lobby(ip, port)


func _on_sent_away(reason : String) -> void:
	leave_message = reason
	_leave_if_still_there.call_deferred() #not from inside the message that said so


func _leave_if_still_there() -> void:
	if state == CLIENT_STATE.CONNECTED_TO_LOBBY:
		leave_lobby()


##New menu: keeps trying to get back to this client's spot in the lobby, which holds it for as long.
func _reconnect() -> void:
	reconnecting = true
	lobby.session.reset()
	session_join["rejoin"] = true
	session_join["was"] = _id_in_lobby
	reconnecting_started.emit()
	var give_up_at : int = Time.get_ticks_msec() + int(Main.main.configuration.reconnect_time * 1000.0)
	while reconnecting:
		_reconnect_attempt_failed = false
		state = CLIENT_STATE.CONNECTING_TO_LOBBY
		_open_lobby_connection()
		var attempt_ends_at : int = Time.get_ticks_msec() + int(Main.main.configuration.reconnect_attempt_time * 1000.0)
		while reconnecting and Time.get_ticks_msec() < mini(attempt_ends_at, give_up_at) and not _reconnect_attempt_failed:
			await Main.main.get_tree().create_timer(0.2).timeout
		if reconnecting and Time.get_ticks_msec() >= give_up_at:
			stop_reconnecting()
		elif reconnecting:
			await Main.main.get_tree().create_timer(1.0).timeout


func stop_reconnecting() -> void: #out of time, or canceled
	if reconnecting:
		Network.close_peer()
		leave_message = "Lost connection"
		_left_lobby()


##ip as a lobby gives it: "server" for one of the server's lobbies, which this client reaches the way it reached the server. Over WebRTC that is
##through the server's signaling coordinator, which passes the handshake on to the lobby. Any other lobby is ENet.
func _connect_to_lobby(ip : String, port : int) -> void:
	Network.close_peer()
	server_port = Network.port #save server port for rejoining server later
	matchmaker.active = false
	_lobby_address = ip
	_lobby_port = port
	_open_lobby_connection()


func _open_lobby_connection() -> void:
	var ip : String = _lobby_address
	var port : int = _lobby_port
	var through_server : bool = ip == "server" and server_transport == NetworkManager.Transport.WEBRTC
	if ip == "server":
		ip = server_ip
	if ip == "":
		ip = "127.0.0.1"
	Network.port = port
	if through_server:
		Network.transport = NetworkManager.Transport.WEBRTC
		Network.initiate_client(ip, WebRTCClient.lobby_target(port))
	else:
		Network.transport = NetworkManager.Transport.ENET
		Network.initiate_client(Network.host_of(ip)) #(a server reached over WebRTC may be a ws:// URL)

	
func request_membership_in_lobby(member : LobbyMember) -> void:
	if state == CLIENT_STATE.CONNECTED_TO_LOBBY:
		var serialized_member : Dictionary = member.serialize_to_dictionary()
		lobby.initiate_membership_request(serialized_member)
		Main.output("Requesting membership in lobby")
	else:
		push_warning("In client mode tried to request membership in lobby while not connected to lobby")
		
		
func _on_accepted_into_lobby() -> void:
	reconnecting = false
	_id_in_lobby = Main.main.multiplayer.get_unique_id()
	session_join.erase("rejoin")
	session_join.erase("was")
	var me : LobbyMember = lobby.get_member_by_id(Main.main.multiplayer.get_unique_id())
	if me != null:
		my_member_data.name = me.name #the lobby may have numbered it ("Player 2") if the name was taken
	
	
func _on_authority_acknowleged(member_has_authority : bool) -> void:
	has_authority = member_has_authority
	Main.output("Authority: " + str(has_authority))
	
	
func leave_lobby() -> void:
	lobby.leave_lobby()
	_left_lobby()


func _left_lobby() -> void:
	reconnecting = false
	_id_in_lobby = 0
	lobby.session.reset()
	if server_ip == "": #joined straight to a lobby (noray), so there is no server to go back to
		Network.port = server_port
		state = CLIENT_STATE.NOT_CONNECTED
	else:
		return_to_server()
	left_lobby.emit()

	
func _on_connected_to_server() -> void:
	match state:
		CLIENT_STATE.CONNECTING_TO_SERVER:
			state = CLIENT_STATE.CONNECTED_TO_SERVER
			Main.output("Client mode connecting to server")
			if Main.has_arg_option("--create-lobby") and not _created_test_lobby: #for testing without menu clicks: start a lobby and join it, once
				_created_test_lobby = true
				create_lobby(Main.get_arg_option_parameter("--create-lobby"))
		CLIENT_STATE.CONNECTING_TO_LOBBY:
			state = CLIENT_STATE.CONNECTED_TO_LOBBY
			if session_join.is_empty():
				request_membership_in_lobby(my_member_data)
			else:
				lobby.session.request_join(my_member_data, session_join)
		_:
			Main.output("Connected to server but state is " + str(state))
			
		
func _on_connection_failed() -> void:
	if reconnecting:
		_reconnect_attempt_failed = true
		return
	match state:
		CLIENT_STATE.CONNECTING_TO_SERVER:
			state = CLIENT_STATE.NOT_CONNECTED
		CLIENT_STATE.CONNECTING_TO_LOBBY:
			Network.port = server_port
			if server_ip == "": #joined straight to a lobby (noray), so there is no server to fall back to
				state = CLIENT_STATE.NOT_CONNECTED
			else:
				return_to_server()
			if not session_join.is_empty():
				leave_message = "Couldn't connect to the lobby"
				left_lobby.emit()

		
func _on_disconnected_to_server() -> void:
	Main.output("Client mode disconnected to server " + str(state))
	match state:
		CLIENT_STATE.CONNECTED_TO_SERVER:
			state = CLIENT_STATE.NOT_CONNECTED
		CLIENT_STATE.CONNECTED_TO_LOBBY:
			if reconnecting: #dropped again before it was let in
				_reconnect_attempt_failed = true
				return
			if _id_in_lobby != 0 and not session_join.is_empty() and leave_message == "" and not lobby.session.in_match:
				_reconnect.call_deferred() #(the lobby hears of the lost connection too, and clears its data)
				return
			if lobby.game_manager.is_game_loaded:
				lobby.end_game()
			if leave_message == "":
				leave_message = "Lost connection"
			_left_lobby()
				

func get_game() -> Node:
	if lobby.game_manager.has_method("get_game"):
		return lobby.game_manager.get_game()
	else:
		Main.output("CRITICAL ERROR: Get game returned null")
		return null
