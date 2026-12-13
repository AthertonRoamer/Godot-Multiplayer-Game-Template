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

var peer : ENetMultiplayerPeer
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


func initiate_enet_server() -> void:
	close_peer()
	is_server = true
	peer = ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_ip)
	var ok = peer.create_server(port, max_clients)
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
	peer = ENetMultiplayerPeer.new()
	var ok
	if noray:
		ok = peer.create_client(ip, port, 0, 0, 0, Noray.local_port)
	else:
		ok = peer.create_client(ip, port)
	if ok != OK:
		Main.output("Failed to create client. Error " + str(ok))
		client_failed.emit()
		return
	active_ip = ip
	multiplayer.multiplayer_peer = peer
	Main.output("Created client at ip: " + ip + ", port: " + str(port))
	
	
func close_peer() -> void:
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		multiplayer.multiplayer_peer.close()
		if scope == Scope.Global:
			#netfox only stops its clock when the server drops us, not when we close the peer ourselves. Left running, it would keep
			#this connection's time when we connect somewhere else (from the server to a lobby), and refuse to sync to the new host
			NetworkTime.stop()
		peer_closed.emit()
	refuse_new_connections = false
	is_server = false
	client_count = 0
	active_ip = ""
	
	
func _on_connected_to_server() -> void:
	Main.output("Connected to server")
	fallback = Callable()
	failure_reason = ""
	connected_to_server.emit()


func _on_connection_failed() -> void:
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


##Only for a direct ENet link: the server has one to every client, a client only to the server (peer 1; the other clients are reached through it).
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
	Main.output("Disconnected with server")
	server_disconnected.emit()
	
	
