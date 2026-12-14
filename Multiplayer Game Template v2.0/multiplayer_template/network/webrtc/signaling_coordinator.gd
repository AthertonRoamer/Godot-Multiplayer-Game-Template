class_name SignalingCoordinator
extends Node
##Runs on the dedicated server while it serves over WebRTC. Clients open a WebSocket to it to set up their WebRTC connection. It gives each one a
##peer id and passes messages between the client and the host it wants to reach. It only carries the handshake: once a client is connected,
##the client closes its WebSocket.
##
##A host is this process's own server (target "server"), or one of its lobbies (target "lobby:<lobby port>"). Each lobby runs in its own process
##with its own WebRTCHost, and its messages go through the lobby manager link to that process (LobbyManager.relay_to_lobby / relay_to_client).
##This socket is the only one the outside world needs to reach.
##
##Messages are JSON objects with a "type":
##  client -> coordinator:  join {target}
##  coordinator -> client:  id {id} | refused {reason}       (for a lobby, its process sends these)
##  host -> client:         offer {sdp} | candidate {media, index, name}
##  client -> host:         answer {sdp} | candidate {media, index, name}
##  coordinator -> lobby:   leave                            (the client's socket closed: drop it if it never connected)

const JOIN_TIMEOUT_MSEC : int = 10000 #a socket that hasn't said what it wants by then is closed
const HANDSHAKE_TIMEOUT_MSEC : int = 30000 #a socket still open this long after joining is closed (the host has dropped its peer by then)
const MAX_PEER_ID : int = 2147483647
const ROUTE_SERVER : int = 0 #the route of a client joining this process's own server. Any other route is a lobby manager's peer id

var port : int = 3000
var bind_ip : String = "*"

var _server : TCPServer = TCPServer.new()
var _sockets : Dictionary = {} #peer id -> {"socket": WebSocketPeer, "deadline": int, "joined": bool, "route": int}


func _ready() -> void:
	var ok : Error = _server.listen(port, bind_ip)
	if ok != OK:
		Main.output("Signaling coordinator could not listen on port %d. Error %d" % [port, ok])
		push_error("Signaling coordinator could not listen on port %d" % port)
		return
	Main.output("Signaling coordinator listening on port " + str(port))


func _exit_tree() -> void:
	for entry : Dictionary in _sockets.values():
		(entry["socket"] as WebSocketPeer).close()
	_sockets.clear()
	_server.stop()


func _process(_delta : float) -> void:
	while _server.is_connection_available():
		var socket : WebSocketPeer = WebSocketPeer.new()
		if socket.accept_stream(_server.take_connection()) == OK:
			_sockets[_new_peer_id()] = {"socket": socket, "deadline": Time.get_ticks_msec() + JOIN_TIMEOUT_MSEC, "joined": false,
					"route": ROUTE_SERVER}
	var now : int = Time.get_ticks_msec()
	for id : int in _sockets.keys():
		var entry : Dictionary = _sockets[id]
		var socket : WebSocketPeer = entry["socket"]
		socket.poll()
		match socket.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				while socket.get_available_packet_count() > 0:
					_receive(id, socket.get_packet().get_string_from_utf8())
				if now > entry["deadline"]:
					socket.close()
			WebSocketPeer.STATE_CLOSED:
				_sockets.erase(id)
				if entry["joined"]:
					_to_host(id, entry["route"], {"type": "leave"}) #(the host does nothing if it connected)
			_:
				if now > entry["deadline"]:
					_sockets.erase(id) #never finished opening, or never finished closing


##A message from a lobby's process for one of its clients. Only passed on if that client did ask for that lobby.
func send_from_lobby(lobby_manager_id : int, id : int, message : Dictionary) -> void:
	if _sockets.has(id) and _sockets[id]["route"] == lobby_manager_id:
		_send(message, id)


func _receive(id : int, text : String) -> void:
	var message = JSON.parse_string(text)
	if not message is Dictionary or not _sockets.has(id):
		return
	var entry : Dictionary = _sockets[id]
	if message.get("type", "") == "join":
		if not entry["joined"]:
			_join(id, str(message.get("target", "")))
	elif entry["joined"] and message.get("type", "") in ["answer", "candidate"]:
		_to_host(id, entry["route"], message)


func _join(id : int, target : String) -> void:
	var entry : Dictionary = _sockets[id]
	if target == WebRTCClient.TARGET_SERVER:
		var host : WebRTCHost = Network.webrtc_host
		var reason : String = host.refusal_reason() if is_instance_valid(host) else "The server isn't running"
		if reason != "":
			_send({"type": "refused", "reason": reason}, id)
			return
		_joined(entry, ROUTE_SERVER)
		_send({"type": "id", "id": id}, id) #before accepting, so the client has its id before the offer
		host.accept_peer(id, _send.bind(id))
	elif target.begins_with("lobby:") and target.trim_prefix("lobby:").is_valid_int():
		var route : int = _lobby_manager_id(int(target.trim_prefix("lobby:")))
		if route == ROUTE_SERVER:
			_send({"type": "refused", "reason": "That lobby isn't running"}, id)
			return
		_joined(entry, route)
		_to_host(id, route, {"type": "join"}) #the lobby's process answers with id or refused
	else:
		_send({"type": "refused", "reason": "Unknown target: " + target}, id)


func _joined(entry : Dictionary, route : int) -> void:
	entry["joined"] = true
	entry["route"] = route
	entry["deadline"] = Time.get_ticks_msec() + HANDSHAKE_TIMEOUT_MSEC


func _to_host(id : int, route : int, message : Dictionary) -> void: #a message from a client (or about it) for the host it joined
	if route == ROUTE_SERVER:
		var host : WebRTCHost = Network.webrtc_host
		if not is_instance_valid(host):
			return
		if message["type"] == "leave":
			host.drop_peer(id)
		else:
			host.receive_signal(id, message)
		return
	var lobby_manager = _server_mode_node("lobby_manager")
	if lobby_manager != null and lobby_manager.multiplayer.get_peers().has(route):
		lobby_manager.relay_to_lobby.rpc_id(route, id, message)
	elif message["type"] != "leave": #the lobby has closed
		_send({"type": "refused", "reason": "That lobby isn't running"}, id)


func _lobby_manager_id(lobby_port : int) -> int: #the peer id (on the lobby manager link) of the lobby with this port, or ROUTE_SERVER if none
	var lobby_database = _server_mode_node("lobby_database")
	if lobby_database == null:
		return ROUTE_SERVER
	for data in lobby_database.data.values():
		if data.stats.lobby_port == lobby_port:
			return data.lobby_id
	return ROUTE_SERVER


##One of the dedicated server mode's nodes, or null. (The mode is reached untyped: DedicatedServerMode names this class, so naming it back here
##makes a cyclic reference.)
func _server_mode_node(property : String) -> Node:
	if Main.mode == null or not property in Main.mode:
		return null
	var node = Main.mode.get(property)
	return node if is_instance_valid(node) else null


func _send(message : Dictionary, id : int) -> void: #(message first, so accept_peer can bind the id)
	if _sockets.has(id):
		var socket : WebSocketPeer = _sockets[id]["socket"]
		if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			socket.send_text(JSON.stringify(message))


func _new_peer_id() -> int: #unique among the sockets here and the server's peers (1 is the server itself)
	var id : int = randi_range(2, MAX_PEER_ID)
	while _sockets.has(id) or Network.multiplayer.get_peers().has(id):
		id = randi_range(2, MAX_PEER_ID)
	return id
