class_name ServerBrowser
extends Node
signal found_server(name : String, ip : String, data : Dictionary)
signal broadcast_failed
signal listener_failed
signal lan_games_changed #a lobby was found, changed or went away

var listen_port : int = 3001
var broadcast_port : int = 3002

var listener : PacketPeerUDP
var broadcasters : Array[PacketPeerUDP] = [] #one for each network this device is on

var broadcast_timer : Timer
var broadcast_data : Dictionary

var listening := false

#form: key: ip (String), value: data (Dictionary)
var found_servers : Dictionary = {}

##The lobbies heard from lately, for a list that stays current. key: the lobby's own id (two lobbies on one computer are two entries, and one heard
##through two network adapters is one), value: {name, ip, port, players, max_players, in_match, last_seen}
var lan_games : Dictionary = {}
var lan_game_timeout : float = 4.0 #seconds without hearing from a lobby before it is taken off

@export var same_device_only : bool = false

func _process(_delta):
	while listening and listener.get_available_packet_count() > 0:
		var bytes = listener.get_packet()
		var server_ip = listener.get_packet_ip()
		var data = JSON.parse_string(bytes.get_string_from_utf8())
		if not data is Dictionary: #not one of ours
			continue
		_update_lan_game(server_ip, data)
		if not found_servers.has(server_ip):
			found_servers[server_ip] = data
			var server_name = ""
			if data.has("server_name"):
				server_name = data.server_name
			found_server.emit(server_name, server_ip, data)
			
			
	_forget_silent_lan_games()


func _update_lan_game(ip : String, data : Dictionary) -> void:
	if not data.get("id") is String or data.get("game") != GameVersion.game_name():
		return
	var game : Dictionary = {"name": str(data.get("server_name", "")), "ip": ip, "in_match": data.get("in_match") == true}
	for key : String in ["port", "players", "max_players"]:
		game[key] = int(data[key]) if data.get(key) is float else 0
	var old : Dictionary = lan_games.get(data["id"], {})
	if not old.is_empty():
		game["ip"] = old["ip"] #(heard through another adapter too: keep the first address)
	var is_news : bool = old.is_empty() or ["name", "in_match", "port", "players", "max_players"].any(func(key : String) -> bool: return game[key] != old[key])
	game["last_seen"] = Time.get_ticks_msec()
	lan_games[data["id"]] = game
	if is_news:
		lan_games_changed.emit()


func _forget_silent_lan_games() -> void:
	for id : String in lan_games.keys():
		if Time.get_ticks_msec() - lan_games[id]["last_seen"] > lan_game_timeout * 1000.0:
			lan_games.erase(id)
			lan_games_changed.emit()


func start_listening():
	listener = PacketPeerUDP.new()
	var ok = listener.bind(listen_port)
	if ok != OK:
		Main.output("Failed to bind listener to listen port")
		listener_failed.emit()
		return
	listening = true
	Main.output("Bound listener to listen port")
	
	
func start_broadcast():
	broadcasters.clear()
	#255.255.255.255 reaches the whole local network whatever its subnet size. It only goes out of one network adapter, the one the socket is
	#bound to, so each adapter gets its own socket
	var broadcast_address : String = "127.0.0.255" if same_device_only else "255.255.255.255"
	if same_device_only:
		Main.output("IMPORTANT: Broadcaster set to only work on one device")
	for local_address in get_local_addresses():
		var broadcaster : PacketPeerUDP = PacketPeerUDP.new()
		broadcaster.set_broadcast_enabled(true)
		if broadcaster.bind(broadcast_port, local_address) != OK and broadcaster.bind(0, local_address) != OK: #(any port will do if another lobby here has it)
			Main.output("Failed to bind broadcaster to broadcast port on " + local_address)
			continue
		broadcaster.set_dest_address(broadcast_address, listen_port)
		broadcasters.append(broadcaster)
		Main.output("Broadcasting from " + local_address + ":" + str(broadcast_port) + " to " + broadcast_address + ":" + str(listen_port))
	
	if broadcasters.is_empty():
		Main.output("Failed to bind broadcaster to broadcast port")
		broadcast_failed.emit()
		return
	$BroadcastTimer.start()
	
	
func stop_listening(): #this function may be called even if not listening
	listening = false
	listener = null
	found_servers = {}
	lan_games = {}
	Main.output("Stopped listening")
	
	
func stop_broadcast(): #this function may be called even if not broadcasting
	$BroadcastTimer.stop()
	broadcasters.clear()
	Main.output("Ended broadcast")
	

func _on_broadcast_timer_timeout():
	var json_data = JSON.stringify(broadcast_data)
	var packet = json_data.to_utf8_buffer()
	for broadcaster in broadcasters:
		broadcaster.put_packet(packet)
	
	
func _exit_tree():
	stop_broadcast()
	stop_listening()
	
	
#the IPv4 address this device has on each network it is on
func get_local_addresses() -> Array[String]:
	var addresses : Array[String] = []
	var link_local : Array[String] = [] #169.254.x.x: an adapter that got no address from a router, which usually means it isn't connected
	if not same_device_only:
		for address in IP.get_local_addresses():
			if address.contains(":") or address.begins_with("127."): #IPv6 has no broadcast, and loopback never leaves this device
				continue
			if address.begins_with("169.254."):
				link_local.append(address)
			else:
				addresses.append(address)
	if addresses.is_empty():
		addresses = link_local
	if addresses.is_empty():
		addresses.append("127.0.0.1")
	return addresses
