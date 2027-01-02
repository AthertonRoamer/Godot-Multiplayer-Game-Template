class_name LobbyRow
extends HBoxContainer

##One joinable thing in a list: an online lobby, or a game on the network. Its name, how full it is, whether it is waiting or in a match, and Join.

signal join_pressed

enum Status {WAITING, IN_MATCH, FULL} #in the order the list sorts them

var status : Status = Status.WAITING

var _name : Label = Label.new()
var _players : Label = Label.new()
var _status : Label = Label.new()
var _join : Button = Button.new()


func _init() -> void:
	add_theme_constant_override("separation", 16)
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_status.custom_minimum_size.x = 80
	_join.text = "Join"
	_join.custom_minimum_size.x = 80
	_join.pressed.connect(join_pressed.emit)
	for control : Control in [_name, _players, _status, _join]:
		add_child(control)


##can_join: whether the menu can join anything right now. The row itself rules out full lobbies and running matches.
func show_lobby(lobby_name : String, players : int, max_players : int, in_match : bool, can_join : bool) -> void:
	if players >= max_players:
		status = Status.FULL
	else:
		status = Status.IN_MATCH if in_match else Status.WAITING
	_name.text = lobby_name
	_players.text = "%d/%d" % [players, max_players]
	_status.text = "In Match" if in_match else "Waiting"
	_join.disabled = not can_join or status != Status.WAITING
