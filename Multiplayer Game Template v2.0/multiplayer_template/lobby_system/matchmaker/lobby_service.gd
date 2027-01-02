class_name LobbyService
extends Node
##What the new menu asks of the dedicated server: how many lobbies are free, creating one with its settings, and whether one can be joined. Like
##LobbySession, it is a node of its own with two RPCs that carry typed messages, so Matchmaker's RPCs stay as they were and the old menu still
##works with a server that doesn't have this node (and the new menu can tell, because hello gets no answer).
##
##Messages are dictionaries with a "type":
##  client -> server:  hello | create {name, max_players} | join {port}
##  server -> client:  info {free, total} | created {port, key} | refused {reason} | joinable {port}

signal info_changed #on a client: the server answered hello, or its free lobbies changed
signal lobby_created(port : int, key : String) #on a client: the lobby it asked for is up. key gets it in as the host
signal joinable(port : int) #on a client: the lobby it asked to join will have it
signal refused(reason : String) #on a client: what it asked for can't be done

var matchmaker : Matchmaker
var answered : bool = false #client: the server has this node
var free_lobbies : int = 0
var total_lobbies : int = 0

var _clients : Dictionary = {} #server: peer id -> true, the clients that said hello
var _lobbies : Dictionary = {} #server: lobby port -> {key, owner}, the lobbies created through this node


func _ready() -> void:
	if matchmaker.is_master:
		matchmaker.database.data_changed.connect(_on_lobbies_changed)
		Network.peer_disconnected.connect(_on_client_left)
	else:
		Network.peer_closed.connect(_reset)
		Network.server_disconnected.connect(_reset)


#region client
func hello() -> void:
	_to_server.rpc_id(1, {"type": "hello"})


func create_lobby(lobby_name : String, max_players : int) -> void:
	_to_server.rpc_id(1, {"type": "create", "name": lobby_name, "max_players": max_players})


func join_lobby(port : int) -> void:
	_to_server.rpc_id(1, {"type": "join", "port": port})


@rpc("authority", "reliable")
func _to_client(message : Dictionary) -> void:
	if matchmaker.is_master:
		return
	match str(message.get("type", "")):
		"info":
			answered = true
			free_lobbies = int(message.get("free", 0))
			total_lobbies = int(message.get("total", 0))
			info_changed.emit()
		"created":
			lobby_created.emit(int(message.get("port", 0)), str(message.get("key", "")))
		"joinable":
			joinable.emit(int(message.get("port", 0)))
		"refused":
			refused.emit(str(message.get("reason", "")))


func _reset() -> void:
	answered = false
#endregion


#region server
@rpc("any_peer", "reliable")
func _to_server(message : Dictionary) -> void:
	if not matchmaker.is_master:
		return
	var id : int = multiplayer.get_remote_sender_id()
	match str(message.get("type", "")):
		"hello":
			_clients[id] = true
			_send_info(id)
		"create":
			_create(id, message)
		"join":
			_join(id, int(message.get("port", 0)))


func _manager() -> Node: #(untyped modes, as elsewhere: naming DedicatedServerMode here makes a cyclic reference)
	return Main.mode.lobby_manager


##How many more lobbies this server can run.
func get_free_lobbies() -> int:
	return maxi(0, Main.main.configuration.max_server_lobbies - _manager().get_lobby_count())


##Whether the lobby list may show this lobby. One whose creator is still on the way in isn't shown.
func is_listed(data : LobbyData) -> bool:
	return not _lobbies.has(data.stats.lobby_port) or not data.members.is_empty()


func _create(id : int, message : Dictionary) -> void:
	for lobby : Dictionary in _lobbies.values():
		if lobby["owner"] == id: #one at a time
			return
	if get_free_lobbies() == 0:
		_refuse(id, "The server is full")
		return
	var configuration : Configuration = Main.main.configuration
	var key : String = Crypto.new().generate_random_bytes(16).hex_encode()
	var args : Array[String] = [
		"--name " + Matchmaker.clean_lobby_name(str(message.get("name", ""))),
		"--lobby-max-members %d" % clampi(int(message.get("max_players", configuration.default_max_players)), 2, configuration.max_players_limit),
		"--creator-key " + key,
	]
	var port : int = Main.mode.launch_lobby(args)
	_lobbies[port] = {"key": key, "owner": id}
	_send_info_to_all()


func _join(id : int, port : int) -> void:
	var data : LobbyData = _find_lobby(port)
	if data == null or not is_listed(data):
		_refuse(id, "Lobby no longer exists")
	elif not data.stats.available_to_join:
		_refuse(id, "Match already started")
	elif data.stats.current_member_count >= data.stats.max_members:
		_refuse(id, "Lobby is full")
	else:
		_to_client.rpc_id(id, {"type": "joinable", "port": port})


func _find_lobby(port : int) -> LobbyData:
	for data : LobbyData in matchmaker.database.data.values():
		if data.stats.lobby_port == port:
			return data
	return null


func _on_lobbies_changed() -> void:
	for port : int in _lobbies.keys():
		var running : bool = _find_lobby(port) != null
		if running and _lobbies[port]["owner"] != 0: #it has just started: its creator can go in
			if _clients.has(_lobbies[port]["owner"]):
				_to_client.rpc_id(_lobbies[port]["owner"], {"type": "created", "port": port, "key": _lobbies[port]["key"]})
			_lobbies[port]["owner"] = 0
		elif not running and not _manager().is_launching(port):
			_lobbies.erase(port)
	_send_info_to_all()


func _on_client_left(id : int) -> void:
	_clients.erase(id)
	for lobby : Dictionary in _lobbies.values():
		if lobby["owner"] == id:
			lobby["owner"] = 0


func _refuse(id : int, reason : String) -> void:
	_to_client.rpc_id(id, {"type": "refused", "reason": reason})


func _send_info(id : int) -> void:
	_to_client.rpc_id(id, {"type": "info", "free": get_free_lobbies(), "total": Main.main.configuration.max_server_lobbies})


func _send_info_to_all() -> void:
	for id : int in _clients:
		_send_info(id)
#endregion
