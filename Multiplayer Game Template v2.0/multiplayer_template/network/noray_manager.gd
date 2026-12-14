class_name NorayManager
extends Node


var game_id : String = ""
var noray_server_ip : String = "159.89.237.170"
var custom_noray_server_ip : String = ""

func initiate_noray_server() -> void:
	Network.noray = true
	setup_host_noray_connection_signals()
	if await register_with_noray() != OK:
		return
	Network.initiate_enet_server() #Noray's NAT punching and relay are ENet only

	
	
##How long a joining client waits for Noray to answer (registering, then telling it where the host is) before it gives up. Noray says nothing at all
##for a game ID it doesn't know, so without this a mistyped ID or a host who has left kept the menu on "Connecting..." for ever.
const ANSWER_TIMEOUT : float = 20.0

var _answer_timer : Timer
var _given_up : bool = false
var _relay_tried : bool = false


func initiate_noray_client(g_id : String = game_id) -> void:
	Network.noray = true
	Network.fallback = Callable()
	Network.failure_reason = ""
	_given_up = false
	_relay_tried = false
	setup_client_noray_connection_signals()
	_wait_for_answer("No game found with that ID. Check it, and that the host is still in their lobby.")
	if await register_with_noray() != OK:
		Main.output("Register with noray failed")
		_fail("Could not reach the matchmaking server. Check your internet connection.")
		return
	if _given_up:
		return

	#get game id
	game_id = g_id.strip_edges() #(a pasted ID often brings a space or a line break with it)
	Noray.connect_nat(game_id)
	#Network.initiate_client()


func _wait_for_answer(reason : String) -> void:
	if _answer_timer == null:
		_answer_timer = Timer.new()
		_answer_timer.one_shot = true
		add_child(_answer_timer)
	for connection in _answer_timer.timeout.get_connections():
		_answer_timer.timeout.disconnect(connection["callable"])
	_answer_timer.timeout.connect(_fail.bind(reason))
	_answer_timer.start(ANSWER_TIMEOUT)


func _answered() -> void:
	if _answer_timer != null:
		_answer_timer.stop()


##Gives up joining, with the reason for the menu.
func _fail(reason : String) -> void:
	if _given_up:
		return
	_given_up = true
	_answered()
	Main.output("Joining failed: " + reason)
	Network.fallback = Callable()
	Network.failure_reason = reason
	Network.connection_failed.emit()


##The direct connection through the NAT failed: ask Noray for its relay instead (once).
func _try_relay() -> bool:
	if _relay_tried or _given_up or not is_inside_tree():
		return false
	_relay_tried = true
	Main.output("NAT connection failed, trying Relay instead...")
	if Network.peer != null:
		Network.peer.close() #frees the local port, which the relay's handshake and connection must come from (a failed peer still holds it)
	Network.failure_reason = "Could not connect to the host. Their game may be full or already in a match."
	_wait_for_answer(Network.failure_reason)
	Noray.connect_relay(game_id)
	return true


func register_with_noray() -> Error:
	Main.output("registering with noray")
	var host = noray_server_ip
	if custom_noray_server_ip != "":
		host = custom_noray_server_ip
	var port = 8890
	var err = OK

	# Connect to noray
	Main.output("about to connect to host at " + host + ":" + str(port))
	err = await Noray.connect_to_host(host, port)
	if err != OK:
		Main.output("Error %s connecting to noray" % err)
		return err
	else:
		Main.output("No error connecting to noray")
	 
	# Register host
	Main.output("Registering host")
	Noray.register_host()
	Main.output("awaiting pid")
	await Noray.on_pid
	Main.output("got pid")
	game_id = Noray.oid
	Main.output("Noray game_id: " + str(game_id))

	# Register remote address
	# This is where noray will direct traffic
	Main.output("about to register remote")
	err = await Noray.register_remote()
	if err != OK:
		Main.output("Error %s registering with noray" % err) # Failed to register
		return err
		
	Main.output("Noray registration successful")
	Main.output("Noray local port: " + str(Noray.local_port))
	Network.port = Noray.local_port
	return OK
	
	
func _handle_noray_client_connect_request(address, port) -> void:
	Main.output("Noray host handle connect: %s:%s" % [address, port])
	var peer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var err = await PacketHandshake.over_enet(peer.host, address, port)
	
	if err != OK:
		Main.output("Noray packet handshake failed %s" % err)


func _handle_nat_connect(address: String, port: int) -> Error:
	if _given_up or _relay_tried:
		return FAILED
	_answered()
	Main.output("Attempting to connect client via NAT: %s:%s" % [address, port])
	var err = await _handle_connect(address, port)
	if err != OK:
		_try_relay()
		return OK
	Main.output("NAT handshake successful, connecting")
	#The handshake passing does not mean the connection will: the host's side of it only pretends to read (see PacketHandshake.over_enet), so a
	#client on an open NAT "succeeds" even when its packets never reach the host. Before, that ENet connection timed out and the join just failed,
	#never trying the relay. Now its failure turns to the relay.
	Network.fallback = _try_relay
	return err


func _handle_relay_connect(address: String, port: int) -> Error:
	if _given_up:
		return FAILED
	_answered()
	Main.output("Attempting to connect client via Relay: %s:%s" % [address, port])
	var err = await _handle_connect(address, port)
	if err != OK:
		_fail("Could not connect to the host, not even through the relay. They may have left.") #relay is the last resort, so the connection has failed
	return err


func _handle_connect(address: String, port: int) -> Error:
	Main.output("Client handle connect to %s:%s, Noray.localport: %s" % [address, port, Noray.local_port])
	
	# Do a handshake
	var udp = PacketPeerUDP.new()
	udp.bind(Noray.local_port)
	udp.set_dest_address(address, port)
	
	var err = await PacketHandshake.over_packet_peer(udp, 8)
	udp.close()
	
	if err != OK:
		Main.output("Client packet handshake failed %s" % err)
		return err
		
	# Connect to host
	Network.port = port
	Network.initiate_enet_client(address) #Noray is ENet only
	return OK
	
	
func setup_host_noray_connection_signals():
	Noray.on_connect_nat.connect(_handle_noray_client_connect_request)
	Noray.on_connect_relay.connect(_handle_noray_client_connect_request)


func setup_client_noray_connection_signals():
	Noray.on_connect_nat.connect(_handle_nat_connect)
	Noray.on_connect_relay.connect(_handle_relay_connect)


#Noray is an autoload, so its handlers have to be removed here or an old manager would answer the next attempt's connect too
func _exit_tree() -> void:
	_given_up = true #an attempt still waiting on Noray must not report anything once this manager is gone
	if Network.fallback.is_valid() and Network.fallback.get_object() == self:
		Network.fallback = Callable()
	for handler in [_handle_noray_client_connect_request, _handle_nat_connect, _handle_relay_connect]:
		if Noray.on_connect_nat.is_connected(handler):
			Noray.on_connect_nat.disconnect(handler)
		if Noray.on_connect_relay.is_connected(handler):
			Noray.on_connect_relay.disconnect(handler)
