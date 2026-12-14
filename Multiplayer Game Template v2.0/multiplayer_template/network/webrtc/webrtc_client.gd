class_name WebRTCClient
extends Node
##The client side of a WebRTC connection. Network adds one while it connects to a WebRTC server. It opens a WebSocket to the server's
##SignalingCoordinator, asks for a target, and is given a peer id. It then answers the host's offer and swaps ICE candidates with it until the
##connection to peer 1 is up. Network then calls finish(), and the WebSocket closes.
##Messages are JSON objects with a "type": see SignalingCoordinator.

signal got_peer(rtc : WebRTCMultiplayerPeer) #the multiplayer peer to use, connecting to peer 1
signal failed(reason : String) #at most once, and never after finish()

const TARGET_SERVER : String = "server"
const CONNECT_TIMEOUT_MSEC : int = 15000

var url : String = ""
var target : String = TARGET_SERVER
var ice_servers : Array = []

##The target for one of the dedicated server's lobbies, by its port (which is the lobby's id, even when nothing listens on it).
static func lobby_target(lobby_port : int) -> String:
	return "lobby:%d" % lobby_port


var _socket : WebSocketPeer = WebSocketPeer.new()
var _connection : WebRTCPeerConnection
var _joined : bool = false #the join message has been sent
var _done : bool = false #finished or failed: nothing more is reported
var _deadline : int = 0


func _ready() -> void:
	_deadline = Time.get_ticks_msec() + CONNECT_TIMEOUT_MSEC
	var ok : Error = _socket.connect_to_url(url)
	if ok != OK:
		_fail.call_deferred("Could not reach the server") #(deferred: Network is still setting this attempt up)


##The connection is up, so the signaling isn't needed anymore.
func finish() -> void:
	_done = true
	_socket.close()


func _exit_tree() -> void:
	_done = true
	_socket.close()


func _process(_delta : float) -> void:
	_socket.poll()
	if _done:
		return
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _joined:
				_joined = true
				_send({"type": "join", "target": target})
			while _socket.get_available_packet_count() > 0 and not _done:
				_receive(_socket.get_packet().get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			_fail("Lost the connection to the server" if _joined else "Could not reach the server")
			return
	if _connection != null and _connection.get_connection_state() == WebRTCPeerConnection.STATE_FAILED:
		_fail("Could not connect to the server (WebRTC)")
	elif Time.get_ticks_msec() > _deadline:
		_fail("Timed out connecting to the server")


func _receive(text : String) -> void:
	var message = JSON.parse_string(text)
	if not message is Dictionary:
		return
	match message.get("type", ""):
		"id":
			_start(int(message.get("id", 0)))
		"refused":
			_fail(str(message.get("reason", "The server refused the connection")))
		"offer":
			if _connection != null:
				_connection.set_remote_description("offer", str(message.get("sdp", "")))
		"candidate":
			if _connection != null:
				_connection.add_ice_candidate(str(message.get("media", "")), int(message.get("index", 0)), str(message.get("name", "")))


func _start(id : int) -> void: #the coordinator gave this client its id: make the peer, and the one connection it has (to the server, peer 1)
	if id < 2 or _connection != null:
		_fail("The server sent a bad peer id")
		return
	var rtc : WebRTCMultiplayerPeer = WebRTCMultiplayerPeer.new()
	var ok : Error = rtc.create_client(id)
	if ok == OK:
		_connection = WebRTCPeerConnection.new()
		ok = _connection.initialize({"iceServers": ice_servers})
	if ok == OK:
		_connection.session_description_created.connect(_on_session_description_created)
		_connection.ice_candidate_created.connect(_on_ice_candidate_created)
		ok = rtc.add_peer(_connection, 1)
	if ok != OK:
		_fail("Could not start WebRTC (error %d)" % ok)
		return
	Main.output("WebRTC peer id: " + str(id))
	got_peer.emit(rtc)


func _on_session_description_created(type : String, sdp : String) -> void:
	_send({"type": type, "sdp": sdp}) #sent before it's set, so the host has the answer before the candidates that setting it brings
	_connection.set_local_description(type, sdp)


func _on_ice_candidate_created(media : String, index : int, candidate_name : String) -> void:
	_send({"type": "candidate", "media": media, "index": index, "name": candidate_name})


func _send(message : Dictionary) -> void:
	if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify(message))


func _fail(reason : String) -> void:
	if _done:
		return
	_done = true
	_socket.close()
	failed.emit(reason)
