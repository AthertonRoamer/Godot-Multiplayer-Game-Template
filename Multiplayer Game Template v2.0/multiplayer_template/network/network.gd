class_name NetworkManager #class for handling godot networking api
extends Node

#emitted when server creation failed
signal server_failed
#emitted when client creation failed
signal client_failed
#emitted when old peer is closed (even if it wasn't open before
signal peer_closed

#The following are shadows of signals emitted by MultiplayerAPI. They are emitted here to allow Netowrk to intercept them if necessary. (For instance Network might not emit peer_connected if a banned peer tried to connect)

#emitted on clients after successfully connecting to server
signal connected_to_server
#emitted on clients if connection to server failed
signal connection_failed
#emited when a new peer connects
signal peer_connected(id : int)
#emitted when peer disconnected
signal peer_disconnected(id : int)
#emitted on clients when disconnection with server occurs
signal server_disconnected


@export var port : int = 3000
@export var max_clients : int = 32
@export var bind_ip : String = "*" #the address a server listens on: "*" for every network, "127.0.0.1" for this machine only

@export var server_browser : ServerBrowser

##How the generic initiate_server() / initiate_local_server() / initiate_client() connect. The online path (dedicated server and its lobbies)
##calls those, so it can move to another transport without the modes changing. Paths that only work over ENet (LAN, Noray, P2P, the lobby
##manager's link between processes) call the initiate_enet_ functions directly.
enum Transport {ENET, WEBRTC}
var transport : Transport = Transport.ENET
var signaling_port : int = 3000 #WebRTC: the TCP port the dedicated server's SignalingCoordinator listens on
var stun_servers : Array[String] = [] #WebRTC: STUN servers each connection uses to find its public address
var webrtc_host : WebRTCHost #while this is a WebRTC server: makes the connections to the clients the signaling coordinator sends it
var webrtc_client : WebRTCClient #while this is a WebRTC client: does the handshake with the server

var _connecting : bool = false #a client connection is under way and hasn't connected or failed yet, so it reports one result only
var _page_hide_callback : JavaScriptObject #web: kept here, because JavaScriptBridge drops a callback nothing holds on to

var peer : MultiplayerPeer
var is_server : bool = false
var client_count : int = 0
var active_ip : String = ""
var refuse_new_connections : bool = false:
	set(b):
		if b != refuse_new_connections:
			if peer != null:
				peer.refuse_new_connections = b
				refuse_new_connections = b
				
var noray : bool = false
##A second way to connect when this one fails (Noray's relay, after a direct connection through the NAT). Called instead of reporting the failure if it
##returns true; used once.
var fallback : Callable = Callable()
##Why the last connection failed, for the menu to show. Cleared on each new attempt.
var failure_reason : String = ""

#global scope means this node changes the multiplayer_peer of the scene tree
#local scope means this node gives itself a new MultiplayerApi
#scope must be set before the node is added to the scen tree to have an effect
enum Scope {Global, Local}
@export var scope : Scope = Scope.Global


#if you extend this class, it is imperative that you include the current _ready() and _exit_tree() functions, calling super() if necessary
func _ready():
	if scope == Scope.Local:
		var multiplayerapi = SceneMultiplayer.new()
		get_tree().set_multiplayer(multiplayerapi, get_path()) #sets multiplayer for this node
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	if OS.has_feature("web") and scope == Scope.Global:
		#A closed tab never tells Godot it is quitting, so its WebRTC connections would only time out (about 30 seconds) and the
		#other players would keep seeing it. Closing them as the page goes away tells the other side at once.
		_page_hide_callback = JavaScriptBridge.create_callback(_on_page_hide)
		JavaScriptBridge.get_interface("window").addEventListener("pagehide", _page_hide_callback)
	
	
func _on_page_hide(_args : Array) -> void:
	Main.main.about_to_quit.emit() #(a lobby would hold this player's spot otherwise)
	close_peer()


func _exit_tree() -> void:
	close_peer()
	
	
func set_scope(new_scope : Scope) -> void:
	if new_scope != scope:
		close_peer()
		match new_scope:
			Scope.Global:
				get_tree().set_multiplayer(get_tree().root.multiplayer, get_path())
			Scope.Local:
				var multiplayerapi = SceneMultiplayer.new()
				get_tree().set_multiplayer(multiplayerapi, get_path()) #sets multiplayer for this node
		multiplayer.connected_to_server.connect(_on_connected_to_server)
		multiplayer.connection_failed.connect(_on_connection_failed)
		multiplayer.peer_connected.connect(_on_peer_connected)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
		multiplayer.server_disconnected.connect(_on_server_disconnected)


func initiate_server() -> void:
	match transport:
		Transport.ENET:
			initiate_enet_server()
		Transport.WEBRTC:
			initiate_webrtc_server()


func initiate_local_server() -> void: #a server that also announces itself on the LAN, which only ENet does
	initiate_local_enet_server()


##target: what a WebRTC client asks the signaling coordinator for, the server or one of its lobbies (WebRTCClient.lobby_target()). ENet reaches a
##lobby through port instead, and ignores it.
func initiate_client(ip : String, target : String = WebRTCClient.TARGET_SERVER) -> void:
	match transport:
		Transport.ENET:
			initiate_enet_client(ip)
		Transport.WEBRTC:
			initiate_webrtc_client(ip, target)


func initiate_enet_server() -> void:
	close_peer()
	is_server = true
	var enet : ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	peer = enet
	enet.set_bind_ip(bind_ip)
	var ok = enet.create_server(port, max_clients)
	if ok != OK:
		Main.output("Failed to create server. Error " + str(ok))
		server_failed.emit()
		return
	multiplayer.multiplayer_peer = peer
	Main.output("Created server on port: " + str(port))
	
	
func initiate_local_enet_server() -> void:
	initiate_enet_server()
	if is_instance_valid(server_browser):
		server_browser.start_broadcast()
	else:
		push_warning("Network Manager is missing server browser node")


func initiate_enet_client(ip : String) -> void:
	close_peer()
	is_server = false
	_connecting = true
	var enet : ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	peer = enet
	var ok
	if noray:
		ok = enet.create_client(ip, port, 0, 0, 0, Noray.local_port)
	else:
		ok = enet.create_client(ip, port)
	if ok != OK:
		Main.output("Failed to create client. Error " + str(ok))
		client_failed.emit()
		return
	active_ip = ip
	multiplayer.multiplayer_peer = peer
	Main.output("Created client at ip: " + ip + ", port: " + str(port))


##Single player: no connection at all. This peer counts as the server (id 1), and RPCs only ever run here.
func initiate_offline() -> void:
	close_peer()
	is_server = true
	peer = OfflineMultiplayerPeer.new()
	multiplayer.multiplayer_peer = peer
	if scope == Scope.Global:
		NetworkTime.start() #netfox starts its clock by itself on a real server only, and rollback games need it
	Main.output("Playing offline")


##A WebRTC server: a SignalingCoordinator (on the dedicated server) sends it the clients that want to connect, and webrtc_host makes the connections.
func initiate_webrtc_server() -> void:
	close_peer()
	is_server = true
	var rtc : WebRTCMultiplayerPeer = WebRTCMultiplayerPeer.new()
	peer = rtc
	var ok = rtc.create_server()
	if ok != OK:
		Main.output("Failed to create WebRTC server. Error " + str(ok))
		server_failed.emit()
		return
	multiplayer.multiplayer_peer = peer
	webrtc_host = WebRTCHost.new()
	webrtc_host.network = self
	add_child(webrtc_host)
	Main.output("Created WebRTC server")


##Connects to a WebRTC server through its signaling coordinator. The address is a ws:// or wss:// URL, or an IP or domain reached on
##signaling_port. The multiplayer peer is only set once the coordinator has given this client its id.
func initiate_webrtc_client(address : String, target : String = WebRTCClient.TARGET_SERVER) -> void:
	close_peer()
	is_server = false
	_connecting = true
	var url : String = address if address.begins_with("ws://") or address.begins_with("wss://") else "ws://%s:%d" % [address, signaling_port]
	webrtc_client = WebRTCClient.new()
	webrtc_client.url = url
	webrtc_client.target = target
	webrtc_client.ice_servers = ice_servers()
	webrtc_client.got_peer.connect(_on_webrtc_client_got_peer.bind(webrtc_client))
	webrtc_client.failed.connect(_on_webrtc_client_failed.bind(webrtc_client))
	add_child(webrtc_client)
	active_ip = address
	Main.output("Created WebRTC client through " + url + ", target: " + target)


##The ICE server list WebRTCPeerConnection.initialize() takes.
func ice_servers() -> Array:
	if stun_servers.is_empty():
		return []
	return [{"urls": Array(stun_servers)}]


func _on_webrtc_client_got_peer(rtc : WebRTCMultiplayerPeer, client : WebRTCClient) -> void:
	if client != webrtc_client: #from an attempt that has been closed since
		return
	peer = rtc
	multiplayer.multiplayer_peer = peer


func _on_webrtc_client_failed(reason : String, client : WebRTCClient) -> void:
	if client != webrtc_client or not _connecting:
		return
	Main.output("WebRTC connection failed: " + reason)
	failure_reason = reason
	if peer is WebRTCMultiplayerPeer and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		peer.close() #stops the half made connection (no peer_closed: a failed ENet client doesn't send one either)
	_on_connection_failed()


##The host part of an address: "ws://example.com:3000/game" gives "example.com". An address that isn't a URL comes back as it is.
static func host_of(address : String) -> String:
	var rest : String = address
	if rest.contains("://"):
		rest = rest.get_slice("://", 1)
	rest = rest.get_slice("/", 0)
	if rest.begins_with("["): #IPv6, as in [::1]:3000
		return rest.get_slice("]", 0).trim_prefix("[")
	if rest.count(":") == 1:
		rest = rest.get_slice(":", 0)
	return rest


func _free_webrtc() -> void:
	for node : Node in [webrtc_host, webrtc_client]:
		if is_instance_valid(node):
			remove_child(node)
			node.queue_free()
	webrtc_host = null
	webrtc_client = null
	
	
func close_peer() -> void:
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		multiplayer.multiplayer_peer.close()
		if scope == Scope.Global:
			#netfox only stops its clock when the server drops us, not when we close the peer ourselves. Left running, it would keep
			#this connection's time when we connect somewhere else (from the server to a lobby), and refuse to sync to the new host
			NetworkTime.stop()
		peer_closed.emit()
	_free_webrtc()
	_connecting = false
	refuse_new_connections = false
	is_server = false
	client_count = 0
	active_ip = ""
	
	
func _on_connected_to_server() -> void:
	Main.output("Connected to server")
	_connecting = false
	if is_instance_valid(webrtc_client):
		webrtc_client.finish() #the signaling connection is no longer needed
	fallback = Callable()
	failure_reason = ""
	connected_to_server.emit()


func _on_connection_failed() -> void:
	if not _connecting: #this attempt already failed (WebRTC can report it twice: its own check, then the multiplayer API)
		return
	_connecting = false
	Main.output("Connection to server failed")
	if fallback.is_valid():
		var second_try : Callable = fallback
		fallback = Callable()
		if second_try.call():
			Main.output("Trying another way to connect")
			return
	connection_failed.emit()
	
	
##How long ENet waits for a silent peer before it drops it. Its own default drops one after as little as 5 s (30 s at most), which a weak connection's
##dropout at the start of a match was enough for: the lobby removed the joining player, who heard nothing more and ended up back at the join screen
##(reproduced with tests/harness/latency_proxy.py --stall 12). Now nobody is dropped before TIMEOUT_MIN_MSEC of silence, and everybody is by TIMEOUT_MAX_MSEC.
const TIMEOUT_LIMIT : int = 64 #ENet's retry factor (its default is 32)
const TIMEOUT_MIN_MSEC : int = 25000
const TIMEOUT_MAX_MSEC : int = 60000


##Only for a direct ENet link (other transports are left alone): the server has one to every client, a client only to the server (peer 1; the other clients are reached through it).
func _be_patient_with(id : int) -> void:
	var enet : ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet == null or not (is_server or id == 1):
		return
	var link : ENetPacketPeer = enet.get_peer(id)
	if link != null:
		link.set_timeout(TIMEOUT_LIMIT, TIMEOUT_MIN_MSEC, TIMEOUT_MAX_MSEC)


func _on_peer_connected(id) -> void:
	Main.output("Peer connected with id: " + str(id))
	_be_patient_with(id)
	if is_server:
		client_count += 1
	peer_connected.emit(id)
	
	
func _on_peer_disconnected(id) -> void:
	Main.output("Peer " + str(id) + " disconnected")
	if is_server:
		client_count -= 1
	peer_disconnected.emit(id)
	
	
func _on_server_disconnected():
	if _connecting:
		#The server we closed ourselves, before connecting somewhere new. A WebRTC client keeps the closed peer until the signaling coordinator
		#gives it an id, and the multiplayer API reports it then. (ENet replaces it at once, so it never does.)
		return
	Main.output("Disconnected with server")
	server_disconnected.emit()
	
	
