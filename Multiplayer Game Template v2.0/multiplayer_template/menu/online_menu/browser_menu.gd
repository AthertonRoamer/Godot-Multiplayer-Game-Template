extends SubMenu

##Connects to the dedicated server and lists its lobbies. A player joins one, or creates one and is put in it as soon as the server has started it.

signal noray_menu_requested

const LOBBY_BUTTON : PackedScene = preload("res://multiplayer_template/menu/online_menu/server_lobby_display.tscn")
const STARTING_LOBBY : String = "Starting your lobby..."
const SETTINGS_PATH : String = "user://online_menu.cfg" #remembers the server address typed under Advanced, so a private server stays chosen between launches

@onready var _name_input : LineEdit = $VBoxContainer/NameInput
@onready var _status : Label = $VBoxContainer/Status
@onready var _retry : Button = $VBoxContainer/Retry
@onready var _lobby_list : VBoxContainer = $VBoxContainer/LobbyList
@onready var _lobby_name_input : LineEdit = $VBoxContainer/CreateRow/LobbyNameInput
@onready var _create : Button = $VBoxContainer/CreateRow/Create
@onready var _advanced : Control = $VBoxContainer/Advanced
@onready var _server_ip_input : LineEdit = $VBoxContainer/Advanced/ServerRow/ServerIP
@onready var _connect_button : Button = $VBoxContainer/Advanced/ServerRow/Connect
@onready var _advanced_toggle : CheckButton = $VBoxContainer/AdvancedToggleContainer/CheckButton

var _notice : String = "" #shown instead of the usual status while connected (lobby list updates keep it), until the player does something else
var _version_problem : String = "" #why the server turned this client away, shown instead of "Couldn't reach the server"


func _ready() -> void: #(before the holder opens this menu, so the first connection already uses a saved address)
	if OS.has_feature("web"):
		$VBoxContainer/NorayMenu.visible = false #Noray and P2P need ENet, which a browser can't use
	var settings : ConfigFile = ConfigFile.new()
	if settings.load(SETTINGS_PATH) == OK:
		var saved_ip : String = settings.get_value("online", "server_ip", "")
		if saved_ip != "":
			_server_ip_input.text = saved_ip
			_advanced_toggle.button_pressed = true #shows the player they are on their own server, not the usual one


func opened() -> void:
	start.call_deferred() #when the game starts, the menu opens while Main is still setting up


func closed() -> void:
	_watch_network(false)


func start() -> void:
	_notice = ""
	_version_problem = ""
	if Main.mode == null:
		Main.open_mode(ClientMode.new())
		_watch_network(true)
		_mode().join_server(_server_ip())
	elif Main.mode is ClientMode: #back from a lobby: the mode is already on its way back to the server
		_watch_network(true)
	else:
		return #this process is a server or a lobby, not a player
	var mode : ClientMode = _mode()
	_connect(mode.matchmaker.database.data_changed, _update_lobby_list)
	_connect(mode.matchmaker.lobby_refused, _on_lobby_refused)
	_connect(mode.matchmaker.game_refused, _on_game_refused)
	_connect(mode.lobby.accepted_into_lobby, _on_accepted_into_lobby)
	_update_lobby_list()


func _mode() -> ClientMode:
	return Main.mode as ClientMode


func _connect(sig : Signal, callable : Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


func _watch_network(on : bool) -> void: #the status follows the connection. ClientMode connected to these first, so its state is already up to date here
	for sig : Signal in [Network.connected_to_server, Network.connection_failed, Network.server_disconnected, Network.peer_closed]:
		if on:
			_connect(sig, _update_status)
		elif sig.is_connected(_update_status):
			sig.disconnect(_update_status)


func _update_status() -> void:
	var mode : ClientMode = _mode()
	if mode == null:
		return
	match mode.state:
		ClientMode.CLIENT_STATE.CONNECTING_TO_SERVER:
			_status.text = "Connecting to the server..."
		ClientMode.CLIENT_STATE.CONNECTED_TO_SERVER:
			if _notice != "":
				_status.text = _notice
			elif _lobby_list.get_child_count() == 0:
				_status.text = "No lobbies yet. Create one!"
			else:
				_status.text = "Pick a lobby to join"
		ClientMode.CLIENT_STATE.NOT_CONNECTED:
			_status.text = _version_problem if _version_problem != "" else "Couldn't reach the server."
		_:
			_status.text = "Joining..."
	_retry.visible = mode.state == ClientMode.CLIENT_STATE.NOT_CONNECTED
	_create.disabled = mode.state != ClientMode.CLIENT_STATE.CONNECTED_TO_SERVER or _notice == STARTING_LOBBY #one lobby request at a time
	_connect_button.disabled = mode.state in [ClientMode.CLIENT_STATE.CONNECTING_TO_LOBBY, ClientMode.CLIENT_STATE.CONNECTED_TO_LOBBY]


func _update_lobby_list() -> void:
	for child in _lobby_list.get_children():
		_lobby_list.remove_child(child)
		child.queue_free()
	for data : LobbyData in _mode().matchmaker.database.data.values():
		var button : ServerLobbyDisplay = LOBBY_BUTTON.instantiate()
		button.lobby_data = data
		button.selected.connect(_on_lobby_selected)
		_lobby_list.add_child(button)
	_update_status()


func _player_name() -> String:
	var player_name : String = _name_input.text.strip_edges()
	return player_name if player_name != "" else "Player"


func _server_ip() -> String:
	var ip : String = _server_ip_input.text.strip_edges()
	if ip != "":
		return ip
	var configuration : Configuration = Main.main.configuration
	if OS.has_feature("web") and configuration.web_server_address != "":
		return configuration.web_server_address
	return configuration.server_ip


func _on_lobby_selected(data : LobbyData) -> void:
	_notice = ""
	_mode().my_member_data.name = _player_name()
	_mode().join_lobby(data)
	_update_status()


func _on_create_pressed() -> void:
	var lobby_name : String = _lobby_name_input.text.strip_edges()
	if lobby_name == "":
		lobby_name = _player_name() + "'s lobby"
	_mode().my_member_data.name = _player_name()
	_mode().create_lobby(lobby_name)
	_notice = STARTING_LOBBY
	_update_status()


func _on_lobby_refused(reason : String) -> void:
	_notice = reason
	_update_status()


func _on_game_refused(server_game : String, server_version : String) -> void:
	if server_game != Matchmaker.game_name():
		_version_problem = "That server is for a different game (%s), not %s." % [server_game, Matchmaker.game_name()]
	else:
		_version_problem = "The server runs version %s of the game and you have %s. Get the same version as the server to play online." \
				% [server_version, Matchmaker.game_version()]
	_update_status()


func _on_accepted_into_lobby() -> void:
	holder.open_menu("server_lobby")


func _on_retry_pressed() -> void:
	_connect_to_entered_server()


func _on_connect_pressed() -> void:
	_connect_to_entered_server()


func _on_server_ip_submitted(_text : String) -> void:
	_connect_to_entered_server()


##Connects to the address under Advanced (blank: the usual server), leaving the current server if there is one, and remembers the address.
func _connect_to_entered_server() -> void:
	var mode : ClientMode = _mode()
	if mode == null or mode.state in [ClientMode.CLIENT_STATE.CONNECTING_TO_LOBBY, ClientMode.CLIENT_STATE.CONNECTED_TO_LOBBY]:
		return
	_save_server_ip()
	_notice = ""
	_version_problem = ""
	mode.join_server(_server_ip()) #(closes the current connection first)
	_update_status()


func _save_server_ip() -> void:
	var settings : ConfigFile = ConfigFile.new()
	settings.load(SETTINGS_PATH) #(missing the first time, which is fine)
	var ip : String = _server_ip_input.text.strip_edges()
	if ip != "":
		settings.set_value("online", "server_ip", ip)
	elif settings.has_section_key("online", "server_ip"):
		settings.erase_section_key("online", "server_ip")
	settings.save(SETTINGS_PATH)


func _on_advanced_toggled(on : bool) -> void:
	_advanced.visible = on


func _on_noray_menu_pressed() -> void:
	_watch_network(false)
	if Main.mode != null:
		Main.mode.close()
	noray_menu_requested.emit()
