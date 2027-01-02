extends MenuPage

##The lobby screen every mode shares. It shows Main.mode's lobby, and the lobby's LobbySession says who the host is.

@onready var _lobby_name : Label = %LobbyName
@onready var _players : VBoxContainer = %Players
@onready var _chat_panel : Control = %ChatPanel
@onready var _code_row : Control = %CodeRow
@onready var _copy : Button = %CopyCode
@onready var _messages : RichTextLabel = %Messages
@onready var _chat_input : LineEdit = %ChatInput
@onready var _ready_button : Button = %Ready
@onready var _start : Button = %Start
@onready var _start_anyway : Button = %StartAnyway
@onready var _settings_panel : Control = %SettingsPanel
@onready var _hint : Label = %Countdown

const READY_COLOR : Color = Color(0.55, 0.9, 0.55)

var _lobby : Lobby
var _match_settings : MatchSettingsPanel #the game's own settings, if it has any


func _ready() -> void:
	super()
	var scene : PackedScene = Main.main.configuration.match_settings_scene
	_settings_panel.visible = scene != null
	_chat_input.max_length = Main.main.configuration.max_chat_length
	_chat_input.keep_editing_on_text_submit = true
	if scene != null:
		_match_settings = scene.instantiate()
		%MatchSettings.add_child(_match_settings)
		_match_settings.settings_chosen.connect(_on_settings_chosen)


func opened() -> void:
	_lobby = Main.mode.lobby
	for sig : Signal in [_lobby.session.changed, _lobby.stats_updated, _lobby.member_joined, _lobby.member_left]:
		if not sig.is_connected(_update):
			sig.connect(_update.unbind(1) if sig in [_lobby.member_joined, _lobby.member_left] else _update)
	if not _lobby.session.chat_received.is_connected(_on_chat_received):
		_lobby.session.chat_received.connect(_on_chat_received)
	_chat_panel.visible = not _lobby.single_player #(nobody to talk to)
	_copy.text = "Copy"
	_update()


func _update() -> void:
	if not open and not visible or not is_instance_valid(_lobby):
		return
	_lobby_name.text = "Single Player" if _lobby.single_player else _lobby.stats.name
	var session : LobbySession = _lobby.session
	_code_row.visible = session.join_code != ""
	%Code.text = "Join code: " + session.join_code
	_start.visible = session.is_host()
	_start.disabled = not session.can_start()
	_ready_button.visible = not session.is_host()
	_ready_button.disabled = session.in_match
	_ready_button.text = "Not Ready" if session.is_member_ready(multiplayer.get_unique_id()) else "Ready"
	_hint.visible = not _lobby.single_player
	_show_countdown()
	_show_close_warning()
	if _match_settings != null:
		_match_settings.show_settings(_lobby.match_settings, session.is_host() and not session.in_match)
	_show_players()


func _process(_delta : float) -> void: #the countdown runs between the lobby's messages
	if is_visible_in_tree() and is_instance_valid(_lobby):
		_show_countdown()
		_show_close_warning()


func _show_countdown() -> void:
	_hint.text = _hint_text()
	var session : LobbySession = _lobby.session
	_start_anyway.visible = session.is_host() and session.get_countdown() == 0.0 and not session.in_match and not session.can_start()


func _show_close_warning() -> void:
	var seconds : int = ceili(_lobby.session.get_closing_time())
	%CloseWarning.visible = seconds >= 0
	@warning_ignore("integer_division")
	%CloseWarning.text = "Players are waiting for a lobby. This one will close in %d:%02d unless a match starts." % [seconds / 60, seconds % 60]


func _hint_text() -> String:
	if _lobby.session.in_match:
		return "The match is starting..."
	var seconds : int = ceili(_lobby.session.get_countdown())
	var when : String = "now" if seconds == 0 else "in 1 second" if seconds == 1 else "in %d seconds" % seconds
	if not _lobby.session.is_host():
		if seconds >= 0 and not _lobby.session.is_member_ready(multiplayer.get_unique_id()):
			return "The host can start the game anyway %s. If you're not ready, you will be kicked from the lobby." % when
		return "Waiting for the host to start" if _lobby.session.is_member_ready(multiplayer.get_unique_id()) else "Press Ready when you're ready to play"
	if _lobby.session.can_start():
		return ""
	if seconds < 0:
		return "Waiting for everyone to be ready"
	return "You can start anyway %s. Players who aren't ready will be removed from the lobby." % when


func _show_players() -> void:
	for child in _players.get_children():
		_players.remove_child(child)
		child.queue_free()
	for member in _lobby.members:
		var row : HBoxContainer = HBoxContainer.new()
		var name_label : Label = Label.new()
		name_label.text = member.name
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(name_label)
		var mark : Label = Label.new()
		if _lobby.session.away_members.has(member.id):
			mark.text = "Reconnecting..."
		elif member.id == _lobby.session.host_id:
			mark.text = "" if _lobby.single_player else "Host"
		elif _lobby.session.is_member_ready(member.id):
			mark.text = "Ready"
			mark.add_theme_color_override("font_color", READY_COLOR)
		row.add_child(mark)
		_players.add_child(row)


func _on_start_pressed() -> void:
	if not _lobby.game_manager.is_game_loaded: #(a second press before the menu hides)
		_lobby.trigger_request_begin_game()


func _on_start_anyway_pressed() -> void:
	_lobby.session.start_anyway()


func _on_ready_pressed() -> void:
	_lobby.session.set_ready(not _lobby.session.is_member_ready(multiplayer.get_unique_id()))


func clear_chat() -> void: #for a new lobby
	_messages.clear()
	_chat_input.clear()


func _on_chat_submitted(text : String) -> void:
	if text.strip_edges() != "":
		_lobby.session.send_chat(text)
	_chat_input.clear()


func _on_chat_received(player_name : String, text : String) -> void: #added as plain text, so a message can't bring its own formatting
	if _messages.get_parsed_text() != "":
		_messages.newline()
	_messages.push_bold()
	_messages.add_text(player_name + ": ")
	_messages.pop()
	_messages.add_text(text)


func _on_copy_pressed() -> void:
	DisplayServer.clipboard_set(_lobby.session.join_code)
	_copy.text = "Copied"


func _on_settings_chosen(settings : Dictionary) -> void:
	_lobby.trigger_set_match_settings(settings)


func _on_leave_pressed() -> void:
	menu().leave_lobby()
