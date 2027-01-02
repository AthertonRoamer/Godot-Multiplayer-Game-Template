extends MenuPage

##The LAN screen: hosts a game on this computer, or joins one found on the network or by its IP address.

enum Busy {NO, HOSTING, JOINING}

@onready var _message : Label = %Message
@onready var _host : Button = %Host
@onready var _list : VBoxContainer = %GameList
@onready var _empty : Label = %Empty
@onready var _join_by_ip : Button = $VBox/JoinByIP
@onready var _join_popup : MenuPopup = $JoinByIPPopup

var _busy : Busy = Busy.NO
var _rows : Dictionary = {} #game id -> LobbyRow
const LISTEN_RETRY_TIME : float = 2.0 #seconds between tries to look for games, while another copy on this computer is the one looking

var _listen_timer : Timer = Timer.new()
var _wait_timer : Timer = Timer.new() #a game that never starts or answers


func _ready() -> void:
	super()
	_wait_timer.one_shot = true
	_wait_timer.timeout.connect(_on_wait_timeout)
	add_child(_wait_timer)
	_listen_timer.wait_time = LISTEN_RETRY_TIME
	_listen_timer.timeout.connect(_listen)
	add_child(_listen_timer)
	Network.server_browser.lan_games_changed.connect(_update_list)
	Network.server_browser.listener_failed.connect(_on_listener_failed)


func opened() -> void:
	_listen()
	_listen_timer.start()
	_set_busy(Busy.NO)


func closed() -> void:
	_join_popup.close_popup()
	_listen_timer.stop()
	Network.server_browser.stop_listening()


func _listen() -> void:
	if not Network.server_browser.listening:
		_empty.text = "No games found yet"
		Network.server_browser.start_listening() #(listener_failed, if it can't)


func go_back() -> void:
	_show_message("")
	_set_busy(Busy.NO)
	_close_mode()
	super()


func _on_host_pressed() -> void:
	_show_message("")
	_close_mode()
	var mode : P2PHostMode = P2PHostMode.new()
	Main.open_mode(mode)
	if mode.hosting_blocked:
		_close_mode()
		_show_message("Another copy of the game is already hosting on this computer")
		return
	_set_busy(Busy.HOSTING)
	_show_message("Starting your game...")
	_watch_mode()
	mode.lobby_name = Matchmaker.clean_lobby_name(PlayerNameBox.get_player_name() + "'s game")
	mode.my_member_data.name = PlayerNameBox.get_player_name()
	mode.host_through_session(Main.main.configuration.default_max_players)


func _on_join_pressed(game_id : String) -> void:
	var game : Dictionary = Network.server_browser.lan_games.get(game_id, {})
	if not game.is_empty():
		_join(game["ip"], game["port"])


func _on_address_entered(address : String) -> void:
	var port : int = Main.main.configuration.starting_lobby_port
	if address.count(":") == 1 and address.get_slice(":", 1).is_valid_int():
		port = int(address.get_slice(":", 1))
		address = address.get_slice(":", 0)
	_join(address, port)


func _join(ip : String, port : int) -> void:
	if _busy != Busy.NO:
		return
	_close_mode()
	Main.open_mode(ClientMode.new())
	_set_busy(Busy.JOINING)
	_show_message("Joining...")
	_watch_mode()
	Main.mode.my_member_data.name = PlayerNameBox.get_player_name()
	Main.mode.join_through_session(ip, port)


func _watch_mode() -> void:
	Main.mode.lobby.accepted_into_lobby.connect(_on_accepted_into_lobby)
	Main.mode.left_lobby.connect(_on_left_lobby)
	menu().watch_match(Main.mode.lobby)


func _on_accepted_into_lobby() -> void:
	_set_busy(Busy.NO)
	_show_message("")
	menu().open_lobby()


func _on_left_lobby() -> void: #left, dropped or never let in
	_show_message(Main.mode.leave_message)
	_finish.call_deferred() #(the mode is still busy leaving)


func _finish() -> void:
	_close_mode()
	_set_busy(Busy.NO)
	open_page("lan")


func _on_wait_timeout() -> void:
	_close_mode()
	_show_message("Your game didn't start. Try again." if _busy == Busy.HOSTING else "Couldn't connect to that game")
	_set_busy(Busy.NO)


func _close_mode() -> void: #also closes the lobby this player hosts
	if Main.mode is P2PHostMode or Main.mode is ClientMode:
		Main.mode.close()


func _set_busy(busy : Busy) -> void:
	_busy = busy
	_wait_timer.stop()
	if busy == Busy.HOSTING:
		_wait_timer.start(Main.main.configuration.lobby_start_timeout)
	elif busy == Busy.JOINING:
		_wait_timer.start(Main.main.configuration.server_connect_timeout)
	_host.disabled = busy != Busy.NO
	_join_by_ip.disabled = busy != Busy.NO
	_update_list()


func _show_message(text : String) -> void:
	_message.text = text
	_message.visible = text != ""


func _update_list() -> void:
	var games : Dictionary = Network.server_browser.lan_games
	for id : String in _rows.keys():
		if not games.has(id):
			_rows[id].queue_free()
			_rows.erase(id)
	for id : String in games:
		if not _rows.has(id):
			_rows[id] = LobbyRow.new()
			_rows[id].join_pressed.connect(_on_join_pressed.bind(id))
			_list.add_child(_rows[id])
		_rows[id].show_lobby(games[id]["name"], games[id]["players"], games[id]["max_players"], games[id]["in_match"], _busy == Busy.NO)
	_empty.visible = _rows.is_empty()


func _on_listener_failed() -> void:
	_empty.text = "Can't look for games: another copy of the game on this computer is already looking.\nJoin by IP still works."
