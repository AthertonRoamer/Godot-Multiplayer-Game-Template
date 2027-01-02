extends MenuPage

##The Online screen: connects to the default server when it opens, then lists its lobbies, creates one or joins one. What the player does in the
##lobby is the lobby page's business; they come back here when they leave it.

enum Busy {NO, ASKING, JOINING, STARTING} #what this screen is waiting for, if anything

@onready var _status : Label = %Status
@onready var _notice : Label = %Notice
@onready var _retry : Button = %Retry
@onready var _create : Button = %CreateLobby
@onready var _code : LineEdit = %Code
@onready var _join_by_code : Button = %JoinByCode
@onready var _refresh : Button = %Refresh
@onready var _list : VBoxContainer = %LobbyList
@onready var _empty : Label = %Empty
@onready var _create_popup : MenuPopup = $CreateLobbyPopup
@onready var _server_popup : MenuPopup = $ChangeServerPopup

var _custom_address : String = "" #the custom server the player chose, or "" on the default one
var _version_problem : String = "" #why the server turned this client away
var _is_other_game : bool = false #it did so because it is for another game, not another version of this one
var _server_silent : bool = false #connected, but the server doesn't know the new menu's messages
var _busy : Busy = Busy.NO
var _slot_held : bool = false #it is this player's turn in the lobby queue, and the Create Lobby popup is open for them
var _rows : Dictionary = {} #lobby id -> LobbyRow
var _connect_timer : Timer = Timer.new() #a server that can't be reached
var _wait_timer : Timer = Timer.new() #an answer, or a lobby, that never comes
var _refresh_timer : Timer = Timer.new()


func _ready() -> void:
	super()
	var configuration : Configuration = Main.main.configuration
	_connect_timer.wait_time = configuration.server_connect_timeout
	_connect_timer.timeout.connect(_on_connect_timeout)
	_wait_timer.timeout.connect(_on_wait_timeout)
	_refresh_timer.wait_time = configuration.lobby_list_refresh_time
	_refresh_timer.timeout.connect(_request_list)
	for timer : Timer in [_connect_timer, _wait_timer, _refresh_timer]:
		timer.one_shot = timer != _refresh_timer
		add_child(timer)


func opened() -> void:
	_refresh_timer.start()
	if Main.mode is ClientMode: #back from a lobby and already on the way to the server, or started with --mode client
		_watch_mode()
		if _mode().state == ClientMode.CLIENT_STATE.CONNECTED_TO_SERVER:
			_say_hello()
		elif _mode().server_ip == "":
			_connect_to("")
		_update()
		return
	_show_notice("")
	_connect_to("")


func closed() -> void:
	_create_popup.close_popup()
	_server_popup.close_popup()
	_refresh_timer.stop()
	_connect_timer.stop()


func go_back() -> void: #leaving the Online screen disconnects
	_set_busy(Busy.NO)
	if Main.mode is ClientMode:
		Main.mode.close()
	super()


func _mode() -> ClientMode:
	return Main.mode as ClientMode


func _service() -> LobbyService:
	return _mode().matchmaker.service


#region connection
func _default_address() -> String:
	var configuration : Configuration = Main.main.configuration
	if OS.has_feature("web") and configuration.web_server_address != "":
		return configuration.web_server_address
	return configuration.server_ip


##Connects to a custom server, or to the default one with "".
func _connect_to(address : String) -> void:
	_slot_held = false
	_create_popup.close_popup()
	_custom_address = "" if address == _default_address() else address
	_version_problem = ""
	_server_silent = false
	_show_notice("")
	_set_busy(Busy.NO)
	if not Main.mode is ClientMode:
		Main.open_mode(ClientMode.new())
		_watch_mode()
	_mode().join_server(_custom_address if _custom_address != "" else _default_address())
	_connect_timer.start()
	_update()


func _watch_mode() -> void:
	var mode : ClientMode = _mode()
	_connect(mode.matchmaker.database.data_changed, _update_list)
	_connect(mode.matchmaker.game_refused, _on_game_refused)
	_connect(mode.matchmaker.service.info_changed, _on_info_changed)
	_connect(mode.matchmaker.service.lobby_created, _on_lobby_created)
	_connect(mode.matchmaker.service.joinable, _on_joinable)
	_connect(mode.matchmaker.service.refused, _on_refused)
	_connect(mode.lobby.accepted_into_lobby, _on_accepted_into_lobby)
	_connect(mode.left_lobby, _on_left_lobby)
	menu().watch_match(mode.lobby)
	#connected again for each new mode, so that the mode always hears of these first and its state is already up to date here
	var network_signals : Dictionary = {Network.connected_to_server: _on_connected, Network.connection_failed: _update,
			Network.server_disconnected: _on_server_disconnected}
	for sig : Signal in network_signals:
		if sig.is_connected(network_signals[sig]):
			sig.disconnect(network_signals[sig])
		sig.connect(network_signals[sig])


func _connect(sig : Signal, callable : Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


func _on_connected() -> void:
	if _mode() == null or _mode().state != ClientMode.CLIENT_STATE.CONNECTED_TO_SERVER:
		return
	_connect_timer.stop()
	_say_hello()
	_update()


func _say_hello() -> void:
	_service().hello()
	await get_tree().create_timer(Main.main.configuration.join_answer_timeout).timeout
	if _mode() != null and _mode().state == ClientMode.CLIENT_STATE.CONNECTED_TO_SERVER and not _service().answered:
		_server_silent = true
		_update()


func _on_server_disconnected() -> void:
	if _busy in [Busy.ASKING, Busy.STARTING]:
		_set_busy(Busy.NO)
	if _slot_held: #(the server gives the slot to the next player)
		_slot_held = false
		_create_popup.close_popup()
	_update()


func _on_connect_timeout() -> void: #the network layer may take far longer to give up
	if _mode() != null and _mode().state == ClientMode.CLIENT_STATE.CONNECTING_TO_SERVER:
		_mode().stop_connecting()
		_update()


func _on_game_refused(server_game : String, server_version : String) -> void:
	_version_problem = GameVersion.mismatch_text(server_game, server_version)
	_is_other_game = server_game != GameVersion.game_name()
	_update.call_deferred() #(ClientMode hears of it too, and its state has to be up to date)


func _on_info_changed() -> void:
	_server_silent = false
	_update_held_slot()
	_update()


func _on_retry_pressed() -> void:
	_connect_to(_custom_address)


func _on_change_server_pressed() -> void:
	_server_popup.open_for(_custom_address)


func _on_default_chosen() -> void:
	_connect_to("")
#endregion


#region lobbies
##Connected to a server of the same version that knows this menu: lobbies can be created and joined.
func _is_usable() -> bool:
	return _mode() != null and _mode().state == ClientMode.CLIENT_STATE.CONNECTED_TO_SERVER and _service().answered


func _request_list() -> void:
	if _is_usable():
		_mode().matchmaker.request_lobby_data.rpc_id(1)


func _on_refresh_pressed() -> void:
	_request_list()


func _update_list() -> void: #rows are kept and updated, so the list doesn't jump while it is scrolled
	if _mode() == null:
		return
	var lobbies : Dictionary = _mode().matchmaker.database.data
	for id : int in _rows.keys():
		if not lobbies.has(id):
			_rows[id].queue_free()
			_rows.erase(id)
	for id : int in lobbies:
		var stats : LobbyStats = lobbies[id].stats
		if not _rows.has(id):
			_rows[id] = LobbyRow.new()
			_rows[id].join_pressed.connect(_on_join_pressed.bind(id))
			_list.add_child(_rows[id])
		_rows[id].show_lobby(stats.name, stats.current_member_count, stats.max_members, not stats.available_to_join, _is_usable() and _busy == Busy.NO)
	var sorted : Array = _rows.keys()
	sorted.sort_custom(func(a : int, b : int) -> bool: return [_rows[a].status, a] < [_rows[b].status, b])
	for i in sorted.size():
		_list.move_child(_rows[sorted[i]], i)
	_empty.visible = _rows.is_empty()


func _on_join_pressed(lobby_id : int) -> void:
	var data : LobbyData = _mode().matchmaker.database.get_data_by_id(lobby_id)
	if data == null or _busy != Busy.NO:
		return
	_show_notice("")
	_set_busy(Busy.ASKING)
	_service().join_lobby(data.stats.lobby_port)


func _on_join_by_code_pressed() -> void:
	var code : String = _code.text.strip_edges()
	if code == "" or not _is_usable() or _busy != Busy.NO:
		return
	_show_notice("")
	_set_busy(Busy.ASKING)
	_service().join_by_code(code)


func _on_create_pressed() -> void:
	_show_notice("")
	if _service().free_lobbies == 0:
		_service().join_queue()
		return
	_create_popup.open_popup()


func _on_leave_queue_pressed() -> void: #the button, or Cancel in the popup when it's this player's turn
	_slot_held = false
	if _is_usable():
		_service().leave_queue()


func _update_held_slot() -> void:
	var is_held : bool = _service().offer_time > 0.0
	if is_held and _busy in [Busy.NO, Busy.ASKING]:
		_server_popup.close_popup()
		_create_popup.open_for_held_slot(_service().offer_time)
	elif _slot_held and not is_held and _busy != Busy.STARTING: #not created in time
		_create_popup.close_popup()
		_show_notice("Your turn has passed to the next player in line")
	_slot_held = is_held


static func _ordinal(number : int) -> String: #1st, 2nd, 3rd, 4th, 11th, 21st
	var ending : String = "th"
	if number / 10 % 10 != 1:
		ending = {1: "st", 2: "nd", 3: "rd"}.get(number % 10, "th")
	return str(number) + ending


func _on_create_confirmed(lobby_name : String, max_players : int, is_public : bool) -> void:
	if not _is_usable() or _busy != Busy.NO:
		return
	if lobby_name == "":
		lobby_name = PlayerNameBox.get_player_name() + "'s lobby"
	_set_busy(Busy.STARTING)
	_service().create_lobby(lobby_name, max_players, is_public)


func _on_lobby_created(port : int, key : String) -> void:
	if _busy == Busy.STARTING:
		_enter(port, {"key": key})


func _on_joinable(port : int, code : String) -> void:
	if _busy == Busy.ASKING:
		_enter(port, {"code": code} if code != "" else {})


func _enter(port : int, how : Dictionary = {}) -> void:
	_create_popup.close_popup()
	_slot_held = false
	_set_busy(Busy.JOINING)
	_mode().my_member_data.name = PlayerNameBox.get_player_name()
	_mode().join_through_session("server", port, how)
	_update()


func _on_refused(reason : String) -> void:
	_set_busy(Busy.NO)
	_show_notice(reason)


func _on_accepted_into_lobby() -> void:
	_code.text = ""
	_set_busy(Busy.NO)
	menu().open_lobby()


func _on_left_lobby() -> void: #left, dropped or never let in. The mode is on its way back to the server
	_set_busy(Busy.NO)
	_show_notice(_mode().leave_message)
	_connect_timer.start()
	open_page("online")
	_update()


func _set_busy(busy : Busy) -> void:
	_busy = busy
	_wait_timer.stop()
	match busy:
		Busy.ASKING:
			_wait_timer.start(Main.main.configuration.join_answer_timeout)
		Busy.STARTING:
			_wait_timer.start(Main.main.configuration.lobby_start_timeout)
	_update()


func _on_wait_timeout() -> void:
	var message : String = "Your lobby didn't start. Try again." if _busy == Busy.STARTING else "No answer from the server"
	_set_busy(Busy.NO)
	_show_notice(message)
#endregion


func _show_notice(text : String) -> void:
	_notice.text = text
	_notice.visible = text != ""


func _update() -> void:
	var state : int = _mode().state if _mode() != null else ClientMode.CLIENT_STATE.NOT_CONNECTED
	var failed : bool = false
	match state:
		ClientMode.CLIENT_STATE.CONNECTING_TO_SERVER:
			_status.text = "Connecting..."
		ClientMode.CLIENT_STATE.CONNECTED_TO_SERVER:
			if _server_silent:
				_status.text = "This server needs to be updated before this menu can use it"
			elif not _service().answered:
				_status.text = "Connecting..."
			elif _busy == Busy.STARTING:
				_status.text = "Starting your lobby..."
			else:
				_status.text = "Connected to server" if _custom_address == "" else "Server: " + _custom_address
		ClientMode.CLIENT_STATE.NOT_CONNECTED:
			failed = _version_problem == ""
			_status.text = "Failed to connect" if failed else "Not connected"
		_:
			_status.text = "Joining..."
	_retry.visible = failed
	%Warning.visible = _version_problem != ""
	%WarningTitle.text = "Wrong game" if _is_other_game else "Wrong version"
	%WarningText.text = _version_problem
	var ready_to_play : bool = _is_usable() and _busy == Busy.NO
	var place : int = _service().queue_place if _is_usable() else 0
	_create.disabled = not ready_to_play or place > 0
	_create.text = "Create Lobby"
	if place > 0:
		_create.text = _ordinal(place) + " in line"
	elif _is_usable() and _service().free_lobbies == 0 and not _slot_held:
		_create.text = "Queue to Create Lobby   (0 of %d slots free)" % _service().total_lobbies
	elif _is_usable():
		_create.text += "   (%d of %d slots free)" % [_service().free_lobbies, _service().total_lobbies]
	%QueuePanel.visible = place > 0
	%QueuePlace.text = "You're %s in line" % _ordinal(place)
	%QueueDetail.text = "%s waiting. Create Lobby opens by itself when it's your turn." % (
			"1 player" if _service().queue_length == 1 else "%d players" % _service().queue_length) if place > 0 else ""
	_refresh.disabled = not ready_to_play
	_join_by_code.disabled = not ready_to_play
	%ChangeServer.disabled = _busy != Busy.NO
	_update_list()
