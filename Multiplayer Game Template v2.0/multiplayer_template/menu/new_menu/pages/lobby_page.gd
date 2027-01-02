extends MenuPage

##The lobby screen every mode shares. It shows Main.mode's lobby, and the lobby's LobbySession says who the host is.

@onready var _lobby_name : Label = %LobbyName
@onready var _players : VBoxContainer = %Players
@onready var _chat_panel : Control = %ChatPanel
@onready var _code_row : Control = %CodeRow
@onready var _ready_button : Button = %Ready
@onready var _start : Button = %Start

var _lobby : Lobby


func opened() -> void:
	_lobby = Main.mode.lobby
	for sig : Signal in [_lobby.session.changed, _lobby.stats_updated, _lobby.member_joined, _lobby.member_left]:
		if not sig.is_connected(_update):
			sig.connect(_update.unbind(1) if sig in [_lobby.member_joined, _lobby.member_left] else _update)
	_chat_panel.visible = false
	_code_row.visible = false
	_ready_button.visible = false
	_update()


func _update() -> void:
	if not open and not visible or not is_instance_valid(_lobby):
		return
	_lobby_name.text = "Single Player" if _lobby.single_player else _lobby.stats.name
	_start.visible = _lobby.session.is_host()
	_start.disabled = _lobby.session.in_match
	_show_players()


func _show_players() -> void:
	for child in _players.get_children():
		_players.remove_child(child)
		child.queue_free()
	for member in _lobby.members:
		var label : Label = Label.new()
		label.text = member.name
		if member.id == _lobby.session.host_id and not _lobby.single_player:
			label.text += "   (host)"
		_players.add_child(label)


func _on_start_pressed() -> void:
	if not _lobby.game_manager.is_game_loaded: #(a second press before the menu hides)
		_lobby.trigger_request_begin_game()


func _on_leave_pressed() -> void:
	menu().leave_lobby()
