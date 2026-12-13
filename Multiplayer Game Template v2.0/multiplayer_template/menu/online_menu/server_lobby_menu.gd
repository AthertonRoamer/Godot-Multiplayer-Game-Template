extends SubMenu

##The server lobby a player is in. Whoever has authority (the lobby's creator, or the next member once they leave) sets up the match and starts it.

@onready var _lobby_name : Label = $VBoxContainer/LobbyName
@onready var _start : Button = $VBoxContainer/Start
@onready var _waiting : Label = $VBoxContainer/Waiting
@onready var _lobby_display : Control = $VBoxContainer/LobbyDisplay


func opened() -> void:
	var mode : ClientMode = Main.mode as ClientMode
	if _lobby_display.lobby != mode.lobby: #its setter connects to the lobby, so only once
		_lobby_display.lobby = mode.lobby
	_connect(mode.left_lobby, _on_left_lobby)
	_connect(mode.lobby.authority_acknowleged, _show_authority)
	_connect(mode.lobby.stats_updated, _show_lobby_name)
	_connect(mode.lobby.game_manager.starting_game, Callable(owner, "_on_game_starting")) #the menu hides during a match
	_connect(mode.lobby.game_manager.ending_game, Callable(owner, "_on_game_ending"))
	_show_authority(mode.lobby.has_authority)
	_show_lobby_name()


func _connect(sig : Signal, callable : Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


func _show_authority(has_authority : bool) -> void:
	_start.visible = has_authority
	_waiting.visible = not has_authority


func _show_lobby_name() -> void:
	_lobby_name.text = (Main.mode as ClientMode).lobby.stats.name


func _on_start_pressed() -> void:
	var lobby : Lobby = (Main.mode as ClientMode).lobby
	#To give the match options, call lobby.trigger_set_match_settings(a Dictionary) here first: the lobby sends them to everyone as the match begins
	lobby.trigger_request_begin_game()


func _on_leave_pressed() -> void:
	(Main.mode as ClientMode).leave_lobby()


func _on_left_lobby() -> void: #the Leave button, Quit in the escape menu, or the lobby going away
	if open:
		holder.open_menu("default")
