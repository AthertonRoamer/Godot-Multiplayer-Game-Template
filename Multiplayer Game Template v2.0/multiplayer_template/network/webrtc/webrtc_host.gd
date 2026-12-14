class_name WebRTCHost
extends Node
##The server side of WebRTC connections. Network adds one while it is a WebRTC server. Whatever passes the signaling along (the dedicated server's
##SignalingCoordinator, or later a lobby manager relaying it to a lobby process) asks it to accept a client, then hands it that client's messages.
##It answers through the send callable it was given for that client.
##A handshake: this host sends an offer, the client answers, and both sides send ICE candidates until the connection is up.

const CONNECT_TIMEOUT_MSEC : int = 20000 #a client that hasn't connected this long after being accepted is dropped, so it doesn't hold a place

var network : NetworkManager

var _send : Dictionary = {} #peer id -> Callable(message : Dictionary), for clients still connecting
var _deadline : Dictionary = {} #peer id -> Time.get_ticks_msec() by which the client must have connected


func _rtc() -> WebRTCMultiplayerPeer:
	return network.peer as WebRTCMultiplayerPeer


##Why a new client can't be accepted right now, or "" if it can.
func refusal_reason() -> String:
	if _rtc() == null:
		return "The server isn't running"
	if network.refuse_new_connections:
		return "The server isn't taking players right now"
	if network.client_count + _send.size() >= network.max_clients:
		return "The server is full, try again later"
	return ""


##Starts a connection to the client with this id. Check refusal_reason() first. send is called with each message for this client.
func accept_peer(id : int, send : Callable) -> void:
	var connection : WebRTCPeerConnection = WebRTCPeerConnection.new()
	var ok : Error = connection.initialize({"iceServers": network.ice_servers()})
	if ok != OK:
		Main.output("Could not start a WebRTC connection for peer %d. Error %d" % [id, ok])
		return
	connection.session_description_created.connect(_on_session_description_created.bind(id))
	connection.ice_candidate_created.connect(_on_ice_candidate_created.bind(id))
	ok = _rtc().add_peer(connection, id)
	if ok != OK:
		Main.output("Could not add WebRTC peer %d. Error %d" % [id, ok])
		return
	_send[id] = send
	_deadline[id] = Time.get_ticks_msec() + CONNECT_TIMEOUT_MSEC
	connection.create_offer()


##A message from the client with this id: its answer, or an ICE candidate.
func receive_signal(id : int, message : Dictionary) -> void:
	if not _send.has(id) or not _rtc().has_peer(id):
		return
	var connection : WebRTCPeerConnection = _rtc().get_peer(id)["connection"]
	match message.get("type", ""):
		"answer":
			connection.set_remote_description("answer", str(message.get("sdp", "")))
		"candidate":
			connection.add_ice_candidate(str(message.get("media", "")), int(message.get("index", 0)), str(message.get("name", "")))


##Gives up on a client that hasn't connected. One that has is left alone: the multiplayer API looks after it from then on.
func drop_peer(id : int) -> void:
	if not _send.has(id):
		return
	_send.erase(id)
	_deadline.erase(id)
	if _rtc() != null and _rtc().has_peer(id) and not _rtc().get_peer(id)["connected"]:
		_rtc().remove_peer(id)
		Main.output("Dropped WebRTC peer %d, which never connected" % id)


func _process(_delta : float) -> void:
	if _send.is_empty() or _rtc() == null:
		return
	var now : int = Time.get_ticks_msec()
	for id : int in _send.keys():
		if _rtc().has_peer(id) and _rtc().get_peer(id)["connected"]:
			_send.erase(id) #connected: the handshake is over
			_deadline.erase(id)
		elif not _rtc().has_peer(id) or now > _deadline[id]:
			drop_peer(id)


func _on_session_description_created(type : String, sdp : String, id : int) -> void:
	if not _send.has(id) or not _rtc().has_peer(id):
		return
	_send[id].call({"type": type, "sdp": sdp}) #sent before it's set, so the client has it before any of the candidates that setting it brings
	(_rtc().get_peer(id)["connection"] as WebRTCPeerConnection).set_local_description(type, sdp)


func _on_ice_candidate_created(media : String, index : int, candidate_name : String, id : int) -> void:
	if _send.has(id):
		_send[id].call({"type": "candidate", "media": media, "index": index, "name": candidate_name})
