extends MenuPage

##The lobby screen every mode shares. So far it runs single player: what needs other players stays hidden or disabled until that is built.

@onready var _lobby_name : Label = %LobbyName
@onready var _players : VBoxContainer = %Players
@onready var _chat_panel : Control = %ChatPanel
@onready var _code_row : Control = %CodeRow
@onready var _ready_button : Button = %Ready
@onready var _start : Button = %Start


func opened() -> void:
	var single_player : bool = Main.mode is SinglePlayerMode
	_lobby_name.text = "Single Player" if single_player else "Lobby"
	_chat_panel.visible = not single_player #(nobody to talk to, or to give a code to)
	_code_row.visible = not single_player
	_ready_button.visible = not single_player
	_start.disabled = not single_player
	_show_players()


func _show_players() -> void:
	for child in _players.get_children():
		_players.remove_child(child)
		child.queue_free()
	if not Main.mode is SinglePlayerMode:
		return
	for member in (Main.mode as SinglePlayerMode).lobby.members:
		var label : Label = Label.new()
		label.text = member.name
		_players.add_child(label)


func _on_start_pressed() -> void:
	if Main.mode is SinglePlayerMode and not (Main.mode as SinglePlayerMode).lobby.game_manager.is_game_loaded: #(a second press before the menu hides)
		(Main.mode as SinglePlayerMode).start_game()


func _on_leave_pressed() -> void:
	menu().close_single_player()
