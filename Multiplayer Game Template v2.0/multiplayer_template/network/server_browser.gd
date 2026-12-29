class_name ServerBrowser
extends Node
signal found_server(name : String, ip : String, data : Dictionary)
signal broadcast_failed
signal listener_failed

var listen_port : int = 3001
var broadcast_port : int = 3002

var listener : PacketPeerUDP
var broadcasters : Array[PacketPeerUDP] = [] #one for each network this device is on

var broadcast_timer : Timer
var broadcast_data : Dictionary

var listening := false

#form: key: ip (String), value: data (Dictionary)
var found_servers : Dictionary = {}

@export var same_device_only : bool = false

func _process(_delta):
	if listening and listener.get_available_packet_count() > 0:
		var bytes = listener.get_packet()
		var server_ip = listener.get_packet_ip()
		if not found_servers.has(server_ip):
			var json_string = bytes.get_string_from_ascii()
			var data = JSON.parse_string(json_string)
			found_servers[server_ip] = data
			var server_name = ""
			if data.has("server_name"):
				server_name = data.server_name
			found_server.emit(server_name, server_ip, data)
			
			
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
		if broadcaster.bind(broadcast_port, local_address) != OK:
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
	Main.output("Stopped listening")
	
	
func stop_broadcast(): #this function may be called even if not broadcasting
	$BroadcastTimer.stop()
	broadcasters.clear()
	Main.output("Ended broadcast")
	

func _on_broadcast_timer_timeout():
	var json_data = JSON.stringify(broadcast_data)
	var packet = json_data.to_ascii_buffer()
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
