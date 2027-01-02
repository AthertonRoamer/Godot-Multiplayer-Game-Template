class_name LobbyService
extends Node
##What the new menu asks of the dedicated server: how many lobbies are free, creating one with its settings, the line of players waiting for
##one when the server is full, and whether one can be joined (from the list, or by its code, which is how players get into private ones). Like
##LobbySession, it is a node of its own with two RPCs that carry typed messages, so Matchmaker's RPCs stay as they were and the old menu still
##works with a server that doesn't have this node (and the new menu can tell, because hello gets no answer).
##
##Messages are dictionaries with a "type":
##  client -> server:  hello | create {name, max_players, public} | join {port} | join_code {code} | queue | unqueue
##  server -> client:  info {free, total, place, waiting, offer} | created {port, key} | refused {reason} | joinable {port, code}

signal info_changed #on a client: the server answered hello, or its free lobbies or the line for them changed
signal lobby_created(port : int, key : String) #on a client: the lobby it asked for is up. key gets it in as the host
signal joinable(port : int, code : String) #on a client: the lobby it asked to join will have it. code is what it has to show, if it asked by code
signal refused(reason : String) #on a client: what it asked for can't be done

var matchmaker : Matchmaker
var answered : bool = false #client: the server has this node
var free_lobbies : int = 0
var total_lobbies : int = 0
var queue_place : int = 0 #client: its place in line for a lobby (1 is next), or 0 when it isn't in line
var queue_length : int = 0 #client: how many players are in line
var offer_time : float = 0.0 #client: a slot is being held for it, for this many more seconds from when info_changed was emitted. 0: none is

var _clients : Dictionary = {} #server: peer id -> true, the clients that said hello
var _lobbies : Dictionary = {} #server: lobby port -> {key, owner, code, public}
var _queue : Array[int] = [] #server: the peer ids in line for a lobby, first come, first served
var _offers : Dictionary = {} #server: peer id -> msec when it runs out. Each has left the line and has a slot held for it
var _idle_since : Dictionary = {} #server: lobby id -> msec when it started or its last match ended. Not in a match
var _closing_at : Dictionary = {} #server: lobby id -> msec when it closes to make room for the line. Its players have been warned
var _last_code_try : Dictionary = {} #server: peer id -> msec, so codes can't be guessed quickly

const CODE_LETTERS : String = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" #without the ones that look alike


func _ready() -> void:
	if matchmaker.is_master:
		matchmaker.database.data_changed.connect(_on_lobbies_changed)
		var queue_timer : Timer = Timer.new() #(offers run out, and a lobby that failed to launch frees its slot without the list changing)
		queue_timer.timeout.connect(_serve_queue)
		queue_timer.timeout.connect(_close_idle_lobbies)
		add_child(queue_timer)
		queue_timer.start(0.5)
		Network.peer_disconnected.connect(_on_client_left)
	else:
		Network.peer_closed.connect(_reset)
		Network.server_disconnected.connect(_reset)


#region client
func hello() -> void:
	_to_server.rpc_id(1, {"type": "hello"})


func create_lobby(lobby_name : String, max_players : int, is_public : bool) -> void:
	_to_server.rpc_id(1, {"type": "create", "name": lobby_name, "max_players": max_players, "public": is_public})


func join_lobby(port : int) -> void:
	_to_server.rpc_id(1, {"type": "join", "port": port})


func join_by_code(code : String) -> void:
	_to_server.rpc_id(1, {"type": "join_code", "code": code})


func join_queue() -> void:
	_to_server.rpc_id(1, {"type": "queue"})


func leave_queue() -> void: #also gives up the slot being held for this player
	_to_server.rpc_id(1, {"type": "unqueue"})


@rpc("authority", "reliable")
func _to_client(message : Dictionary) -> void:
	if matchmaker.is_master:
		return
	match str(message.get("type", "")):
		"info":
			answered = true
			free_lobbies = int(message.get("free", 0))
			total_lobbies = int(message.get("total", 0))
			queue_place = int(message.get("place", 0))
			queue_length = int(message.get("waiting", 0))
			offer_time = float(message.get("offer", 0.0))
			info_changed.emit()
		"created":
			lobby_created.emit(int(message.get("port", 0)), str(message.get("key", "")))
		"joinable":
			joinable.emit(int(message.get("port", 0)), str(message.get("code", "")))
		"refused":
			refused.emit(str(message.get("reason", "")))


func _reset() -> void:
	answered = false
	queue_place = 0
	queue_length = 0
	offer_time = 0.0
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
		"join_code":
			_join_by_code(id, str(message.get("code", "")))
		"queue":
			_enqueue(id)
		"unqueue":
			_dequeue(id)


func _manager() -> Node: #(untyped modes, as elsewhere: naming DedicatedServerMode here makes a cyclic reference)
	return Main.mode.lobby_manager


##How many more lobbies anyone may create now. Slots held for players from the line don't count.
func get_free_lobbies() -> int:
	return maxi(0, Main.main.configuration.max_server_lobbies - _manager().get_lobby_count() - _offers.size())


func _enqueue(id : int) -> void:
	if not _clients.has(id) or _queue.has(id) or _offers.has(id) or _is_waiting_for_lobby(id):
		return
	_queue.append(id)
	_serve_queue()
	_send_info_to_all()


func _dequeue(id : int) -> void:
	if not _queue.has(id) and not _offers.has(id):
		return
	_queue.erase(id)
	_offers.erase(id)
	_serve_queue()
	_send_info_to_all()


##Takes back the slots that weren't used in time, and holds each free one for whoever is first in line.
func _serve_queue() -> void:
	var has_changed : bool = false
	for id : int in _offers.keys():
		if Time.get_ticks_msec() >= _offers[id]:
			_offers.erase(id)
			has_changed = true
	while not _queue.is_empty() and get_free_lobbies() > 0:
		_offers[_queue.pop_front()] = Time.get_ticks_msec() + int(Main.main.configuration.lobby_queue_hold_time * 1000.0)
		has_changed = true
	if has_changed:
		_send_info_to_all()


##While players are in line, the lobbies that have gone longest without a match close to make room: as many as there are players waiting, each after
##a warning. A lobby that starts a match, or isn't needed any more because the line got shorter, stays.
func _close_idle_lobbies() -> void:
	var now : int = Time.get_ticks_msec()
	var idle_time : int = int(Main.main.configuration.idle_lobby_time * 1000.0)
	var warning_time : int = int(Main.main.configuration.idle_lobby_warning_time * 1000.0)
	var candidates : Array = _idle_since.keys().filter(func(id : int) -> bool: return now - _idle_since[id] >= idle_time - warning_time)
	candidates.sort_custom(func(a : int, b : int) -> bool: return _idle_since[a] < _idle_since[b])
	candidates.resize(mini(candidates.size(), _queue.size()))
	for id : int in _closing_at.keys():
		if not id in candidates:
			_closing_at.erase(id)
			if matchmaker.database.get_data_by_id(id) != null:
				_manager().set_closing.rpc_id(id, -1.0)
	for id : int in candidates:
		if not _closing_at.has(id):
			_closing_at[id] = maxi(_idle_since[id] + idle_time, now + warning_time)
			_manager().set_closing.rpc_id(id, (_closing_at[id] - now) / 1000.0)
		elif now >= _closing_at[id]:
			_manager().set_closing.rpc_id(id, 0.0)


func _update_idle_lobbies() -> void:
	var lobbies : Dictionary = matchmaker.database.data
	for id : int in _idle_since.keys():
		if not lobbies.has(id):
			_idle_since.erase(id)
	for id : int in lobbies:
		if not lobbies[id].stats.available_to_join: #in a match
			_idle_since.erase(id)
		elif not _idle_since.has(id):
			_idle_since[id] = Time.get_ticks_msec()


func _is_waiting_for_lobby(id : int) -> bool: #a lobby it asked for is still starting up
	return _lobbies.values().any(func(lobby : Dictionary) -> bool: return lobby["owner"] == id)


##Whether the lobby list may show this lobby. Private ones aren't shown, nor is one whose creator is still on the way in.
func is_listed(data : LobbyData) -> bool:
	var lobby : Dictionary = _lobbies.get(data.stats.lobby_port, {})
	return lobby.is_empty() or (lobby["public"] and (lobby["key"] == "" or not data.members.is_empty()))


##Starts a lobby's process. owner: the client to tell once it is up, or 0. key: what its creator shows to be let in first, or "" to let anyone in.
func launch(lobby_name : String, max_players : int, is_public : bool, owner_id : int = 0, key : String = "") -> int:
	var code : String = _new_code()
	var args : Array[String] = [
		"--name " + Matchmaker.clean_lobby_name(lobby_name),
		"--lobby-max-members %d" % clampi(max_players, 2, Main.main.configuration.max_players_limit),
		"--join-code " + code,
	]
	if key != "":
		args.append("--creator-key " + key)
	if not is_public:
		args.append("--private")
	var port : int = Main.mode.launch_lobby(args)
	_lobbies[port] = {"key": key, "owner": owner_id, "code": code, "public": is_public}
	_send_info_to_all()
	return port


func _new_code() -> String:
	var code : String = ""
	while code == "" or _lobbies.values().any(func(lobby : Dictionary) -> bool: return lobby["code"] == code):
		code = ""
		for byte in Crypto.new().generate_random_bytes(Main.main.configuration.join_code_length):
			code += CODE_LETTERS[byte % CODE_LETTERS.length()]
	return code


func _create(id : int, message : Dictionary) -> void:
	if _is_waiting_for_lobby(id): #one at a time
		return
	if not _offers.erase(id) and get_free_lobbies() == 0:
		_refuse(id, "The server is full")
		return
	_queue.erase(id)
	launch(str(message.get("name", "")), int(message.get("max_players", 0)), bool(message.get("public", true)), id,
			Crypto.new().generate_random_bytes(16).hex_encode())


func _join_by_code(id : int, code : String) -> void:
	var now : int = Time.get_ticks_msec()
	if now - _last_code_try.get(id, -100000) < Main.main.configuration.join_code_retry_time * 1000.0:
		_refuse(id, "Wait a moment, then try again")
		return
	_last_code_try[id] = now
	code = code.strip_edges().to_upper()
	for port : int in _lobbies:
		if _lobbies[port]["code"] == code:
			_join(id, port, code)
			return
	_refuse(id, "Lobby no longer exists")


##code: empty when joining from the list, which only works for the lobbies on it.
func _join(id : int, port : int, code : String = "") -> void:
	var data : LobbyData = _find_lobby(port)
	if data == null or data.members.is_empty() and _lobbies.get(port, {}).get("key", "") != "" or (code == "" and not is_listed(data)):
		_refuse(id, "Lobby no longer exists")
	elif not data.stats.available_to_join:
		_refuse(id, "Match already started")
	elif data.stats.current_member_count >= data.stats.max_members:
		_refuse(id, "Lobby is full")
	else:
		_to_client.rpc_id(id, {"type": "joinable", "port": port, "code": code})


func _find_lobby(port : int) -> LobbyData:
	for data : LobbyData in matchmaker.database.data.values():
		if data.stats.lobby_port == port:
			return data
	return null


func _on_lobbies_changed() -> void:
	_update_idle_lobbies()
	for port : int in _lobbies.keys():
		var running : bool = _find_lobby(port) != null
		if running and _lobbies[port]["owner"] != 0: #it has just started: its creator can go in
			if _clients.has(_lobbies[port]["owner"]):
				_to_client.rpc_id(_lobbies[port]["owner"], {"type": "created", "port": port, "key": _lobbies[port]["key"]})
			_lobbies[port]["owner"] = 0
		elif not running and not _manager().is_launching(port):
			_lobbies.erase(port)
	_serve_queue()
	_send_info_to_all()


func _on_client_left(id : int) -> void:
	_clients.erase(id)
	_last_code_try.erase(id)
	for lobby : Dictionary in _lobbies.values():
		if lobby["owner"] == id:
			lobby["owner"] = 0
	_dequeue(id)


func _refuse(id : int, reason : String) -> void:
	_to_client.rpc_id(id, {"type": "refused", "reason": reason})


func _send_info(id : int) -> void:
	_to_client.rpc_id(id, {"type": "info", "free": get_free_lobbies(), "total": Main.main.configuration.max_server_lobbies,
			"place": _queue.find(id) + 1, "waiting": _queue.size(),
			"offer": maxf(0.1, (_offers[id] - Time.get_ticks_msec()) / 1000.0) if _offers.has(id) else 0.0})


func _send_info_to_all() -> void:
	for id : int in _clients:
		_send_info(id)
#endregion
