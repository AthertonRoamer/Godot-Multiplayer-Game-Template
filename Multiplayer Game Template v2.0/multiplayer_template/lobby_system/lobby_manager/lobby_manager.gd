class_name LobbyManager
extends NetworkManager

var lobby_args : Array[String] = ["--mode lobby"]
var master_ip : String = "127.0.0.1"

var is_master : bool = false
var _launching_ports : Array[int] = [] #ports given to lobby processes that haven't reported to the master yet. Ports of lobbies that have are in the lobby database
var empty_timer : Timer #on a satellite: runs while its lobby has no members, and closes the process when it runs out


func _ready() -> void:
	lobby_args = Main.main.configuration.lobby_args
	Main.output(str(lobby_args))
	port = Main.main.configuration.lobby_manager_port
	bind_ip = master_ip #lobbies run on the same machine as their lobby manager, so nobody else needs to reach this port
	scope = Scope.Local
	super()
	peer_disconnected.connect(_lobby_disconnected)
	connected_to_server.connect(_connected_to_master_lobby_manager)
	server_disconnected.connect(_server_disconected)
	if is_master:
		initiate_enet_server()
	else:
		connection_failed.connect(_on_connection_to_server_failed)
		initiate_enet_client(get_master_ip())
		_close_when_empty()


func launch_lobby(extra_args : Array[String] = []) -> int: #returns the port the new lobby will host on
	Main.output("Launching new lobby")
	var lobby_port : int = _claim_port()
	var full_lobby_args : Array[String] = lobby_args.duplicate()
	full_lobby_args.append("--lobby-port " + str(lobby_port))
	if Main.mode.has_method("get_additional_lobby_args"):
		full_lobby_args.append_array(Main.mode.get_additional_lobby_args())
	full_lobby_args.append_array(extra_args)
	print("Launching lobby with these args: ", full_lobby_args)
	Main.instance_launcher.launch_instance(full_lobby_args)
	return lobby_port


func get_lobby_count() -> int: #lobbies running or still starting up
	return Main.mode.lobby_database.data.size() + _launching_ports.size()
	
	
func _on_connection_to_server_failed() -> void:
	_close_instance() #if satellite lobby fails to reach main lobby manager, kill the instance


func _close_when_empty() -> void: #a satellite lobby's process closes once its lobby has had no members for empty_lobby_timeout seconds (counting from launch too)
	if Main.main.configuration.empty_lobby_timeout <= 0:
		return
	empty_timer = Timer.new()
	empty_timer.one_shot = true
	empty_timer.wait_time = Main.main.configuration.empty_lobby_timeout
	empty_timer.autostart = true
	empty_timer.timeout.connect(_on_lobby_empty_too_long)
	add_child(empty_timer)
	Main.mode.lobby.member_joined.connect(_on_lobby_member_joined)
	Main.mode.lobby.member_left.connect(_on_lobby_member_left)


func _on_lobby_member_joined(_member : LobbyMember) -> void:
	empty_timer.stop()


func _on_lobby_member_left(_member : LobbyMember) -> void:
	if Main.mode.lobby.members.is_empty():
		empty_timer.start()


func _on_lobby_empty_too_long() -> void:
	Main.output("Lobby empty for %ss, closing" % empty_timer.wait_time)
	_close_instance()


func _close_instance() -> void:
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)

	
func _lobby_disconnected(id : int) -> void:
	if is_master:
		Main.mode.lobby_database.remove_data_by_id(id)
		
		
func _connected_to_master_lobby_manager() -> void:
	Main.output("Connected to master lobby manager")
	submit_update()
	
	
func _server_disconected() -> void:
	Main.output("server diconnected")
	_close_instance()
	
	
func submit_update() -> void: #update from satelite lobby to main lobby manager
	Main.output("Submitting update") 
	#var data : Dictionary = (Main.mode as LobbyMode).lobby.serialize_to_lobby_data_dictionary()
	var data : Dictionary = Main.mode.lobby.serialize_to_lobby_data_dictionary()
	submit_updated_lobby_data.rpc_id(1, data)
	
	
@rpc("reliable", "any_peer")
func submit_updated_lobby_data(data : Dictionary) -> void:
	if is_master:
		Main.output("Recieved a lobby data update")
		var sender_id : int = multiplayer.get_remote_sender_id()
		data["lobby_id"] = sender_id
		_launching_ports.erase(data["stats"]["lobby_port"]) #the database accounts for this port now
		Main.main.mode.lobby_database.update_data_from_dictionary(data)
		
		
@rpc("reliable")
func request_lobby_data() -> void: #master requests updated lobby data from sattelite lobbies
	if !is_master:
		submit_update()


func _claim_port() -> int: #the lowest port from starting_lobby_port that no live or launching lobby has, so ports of closed lobbies are reused
	var taken : Array[int] = _launching_ports.duplicate()
	for data in Main.mode.lobby_database.data.values():
		taken.append(data.stats.lobby_port)
	var lobby_port : int = Main.main.configuration.starting_lobby_port
	while lobby_port in taken:
		lobby_port += 1
	_launching_ports.append(lobby_port)
	return lobby_port
	#
	#
func get_master_ip() -> String:
	return master_ip
#
#
func close_all_lobbys() -> void:
	if not is_master:
		push_warning("Subordinate lobby manager tried to close all lobbys")
		return
	force_close.rpc()
	_launching_ports.clear()
	
	
@rpc("reliable")
func force_close() -> void:
	if not is_master:
		get_tree().quit()
