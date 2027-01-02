class_name Matchmaker
extends Node
##node on client which receives lobby data from server and determines which lobby to join, or requests new lobby etc
##It also makes the server check that a client runs the same game, in the same version. That happens in the multiplayer API's authentication
##step, before any RPC: RPCs are matched by their place in the script, so between two builds (or two games made from this template) they can
##reach the wrong method. A client sends its game's name and version, and the server only lets it connect if both match its own. Any other
##client is told what the server runs, and a client that sends nothing (an older build) is dropped once auth_timeout runs out.

signal lobby_launched(port : int) #on a client: the server started the lobby this client asked for
signal lobby_refused(reason : String) #on a client: the server would not start the lobby this client asked for
signal game_refused(server_game : String, server_version : String) #on a client: the server runs another game, or another version of it

const GAME_CHECK_TIMEOUT : float = 5.0 #seconds a client has to say which game it is before the server drops it
const AUTH_ACCEPTED : String = "accepted"
const AUTH_REFUSED : String = "refused\n" #followed by the server's game identity

var database : LobbyDatabase
var service : LobbyService #what the new menu uses: free lobbies, creating with settings, join checks
var is_master : bool = false
var active : bool = false: #on a client: true while it is (or is getting) connected to the server, false while in a lobby
	set(v):
		active = v
		if is_inside_tree() and not is_master:
			_scene_multiplayer().auth_callback = _on_server_auth if active else Callable() #lobbies don't check versions, a connection to one must not wait for it


func _ready() -> void:
	if is_master:
		database = (Main.main.mode as DedicatedServerMode).lobby_database
		_scene_multiplayer().auth_callback = _check_client_game
		_scene_multiplayer().auth_timeout = GAME_CHECK_TIMEOUT
	else:
		database = Main.main.lobby_database_scene.instantiate()
		add_child(database)
		Network.connected_to_server.connect(_on_connected_to_server)
		Network.server_disconnected.connect(_on_server_disconnected)
		Network.peer_closed.connect(_on_peer_closed)
		_scene_multiplayer().peer_authenticating.connect(_on_peer_authenticating)
		active = active
	service = LobbyService.new()
	service.name = "LobbyService" #(RPCs find it by its name)
	service.matchmaker = self
	add_child(service) #(before _on_data_changed is connected, so it knows a new lobby before the list goes out)
	database.data_changed.connect(_on_data_changed)


func _exit_tree() -> void: #the multiplayer API outlives this node, so it must not keep calling into it
	var scene_multiplayer : SceneMultiplayer = _scene_multiplayer()
	if scene_multiplayer.auth_callback in [_check_client_game, _on_server_auth]:
		scene_multiplayer.auth_callback = Callable()
	if scene_multiplayer.peer_authenticating.is_connected(_on_peer_authenticating):
		scene_multiplayer.peer_authenticating.disconnect(_on_peer_authenticating)


static func game_name() -> String:
	return GameVersion.game_name()


static func game_version() -> String:
	return GameVersion.game_version()


static func game_identity() -> String: #what a client says it is, and what the server compares it to: "<name>\n<version>"
	return GameVersion.identity()


##A lobby name as the server accepts it. Quotes and backslashes go because the name is passed to the lobby's process on its command line.
static func clean_lobby_name(requested : String) -> String:
	var cleaned : String = requested.strip_escapes().replace("\"", "'").replace("\\", "/").strip_edges()
	cleaned = cleaned.left(Main.main.configuration.max_lobby_name_length).strip_edges()
	return cleaned if cleaned != "" else "Lobby"


func _scene_multiplayer() -> SceneMultiplayer:
	return multiplayer as SceneMultiplayer


func _check_client_game(id : int, data : PackedByteArray) -> void: #on the server
	var identity : String = data.get_string_from_utf8()
	if identity == game_identity():
		_scene_multiplayer().send_auth(id, AUTH_ACCEPTED.to_utf8_buffer())
		_scene_multiplayer().complete_auth(id)
	else:
		Main.output("Refusing a client running " + identity.replace("\n", " "))
		_scene_multiplayer().send_auth(id, (AUTH_REFUSED + game_identity()).to_utf8_buffer()) #it leaves by itself, or auth_timeout drops it


func _on_peer_authenticating(id : int) -> void: #on a client, connecting to the server
	if id == 1 and active:
		_scene_multiplayer().send_auth(1, game_identity().to_utf8_buffer())


func _on_server_auth(_id : int, data : PackedByteArray) -> void: #on a client: the server's answer
	var answer : String = data.get_string_from_utf8()
	if answer == AUTH_ACCEPTED:
		_scene_multiplayer().complete_auth(1)
	elif answer.begins_with(AUTH_REFUSED):
		var server : PackedStringArray = answer.trim_prefix(AUTH_REFUSED).split("\n")
		game_refused.emit(server[0], server[1] if server.size() > 1 else "")


@rpc("reliable")
func broadcast_lobby_data(data : Array) -> void:
	if not is_master:
		Main.output("Reiceived a lobby data update")
		database.update_data_from_array(data)


func _listed_data() -> Array[Dictionary]: #the lobbies clients may see
	var listed : Array[Dictionary] = []
	for data : LobbyData in database.data.values():
		if service.is_listed(data):
			listed.append(data.serialize_to_dictionary())
	return listed


@rpc("reliable", "any_peer")
func request_lobby_data() -> void:
	if is_master:
		var id : int = multiplayer.get_remote_sender_id()
		broadcast_lobby_data.rpc_id(id, _listed_data())


@rpc("reliable", "any_peer")
func request_new_lobby(lobby_name : String) -> void:
	if not (is_master and Main.mode is DedicatedServerMode):
		return
	var id : int = multiplayer.get_remote_sender_id()
	var server : DedicatedServerMode = Main.mode
	if service.get_free_lobbies() == 0:
		new_lobby_refused.rpc_id(id, "The server is full, try again later")
		return
	new_lobby_launched.rpc_id(id, server.launch_lobby(["--name " + clean_lobby_name(lobby_name)]))


@rpc("reliable")
func new_lobby_launched(port : int) -> void:
	lobby_launched.emit(port)


@rpc("reliable")
func new_lobby_refused(reason : String) -> void:
	lobby_refused.emit(reason)


func _on_data_changed() -> void:
	if is_master:
		broadcast_lobby_data.rpc(_listed_data())


func _on_connected_to_server() -> void:
	if active:
		request_lobby_data.rpc_id(1)


func _on_server_disconnected() -> void:
	database.clear_data()


func _on_peer_closed() -> void:
	database.clear_data()
