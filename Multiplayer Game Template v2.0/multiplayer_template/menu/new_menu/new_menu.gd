class_name NewMenu
extends Control

##The game's menu, as laid out in menu-design.md. Each screen is a MenuPage in the SubMenuHolder, found by its menu_name. Nothing connects anywhere
##until the player picks Online or LAN. The old menu (Configuration.menu_scene) is still there: turn use_new_menu off in the Configuration to get it.

@onready var _holder : SubMenuHolder = $SubMenuHolder


func _ready() -> void:
	if Main.mode is SinglePlayerMode: #--mode single_player goes straight into the match
		_start_single_player.call_deferred() #(Main is still setting up)
	elif Main.mode is ClientMode: #--mode client
		_holder.open_menu.call_deferred("online")


func quit_game() -> void:
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST) #the same way as closing the window, so Main can tell everyone first


func _on_game_starting() -> void: #the menu hides during a match
	visible = false


func _on_game_ending() -> void:
	visible = true


##Hides the menu while this lobby's match runs.
func watch_match(lobby : Lobby) -> void:
	if not lobby.game_manager.starting_game.is_connected(_on_game_starting):
		lobby.game_manager.starting_game.connect(_on_game_starting)
		lobby.game_manager.ending_game.connect(_on_game_ending)
	if Main.mode is ClientMode and not Main.mode.reconnecting_started.is_connected(_on_reconnecting_started):
		Main.mode.reconnecting_started.connect(_on_reconnecting_started)


func _on_reconnecting_started() -> void: #the page that connected to the lobby hears how it ends, and opens the lobby or itself
	_holder.open_menu("reconnecting")


func cancel_reconnecting() -> void:
	if Main.mode is ClientMode:
		Main.mode.stop_reconnecting()


func open_lobby() -> void:
	if _holder.active_menu.menu_name != "reconnecting": #(back in the same lobby, the chat stays)
		$SubMenuHolder/LobbyPage.clear_chat()
	_holder.open_menu("lobby")


##The Leave Lobby button: back to the screen the player came from.
func leave_lobby() -> void:
	if Main.mode is SinglePlayerMode:
		close_single_player()
	else:
		Main.mode.leave_lobby() #(the Online page hears of it through left_lobby, and opens)


#region single player
##Opens single player: straight into the match with single_player_autoplay on, or else the lobby screen with only this player in it.
func open_single_player() -> void:
	if Main.mode is SinglePlayerMode: #a second press before the menu hides
		return
	Main.open_mode(SinglePlayerMode.new())
	if Main.main.configuration.single_player_autoplay:
		_start_single_player()
	else:
		_watch_single_player()
		_holder.open_menu("lobby")


func close_single_player() -> void:
	if Main.mode is SinglePlayerMode:
		Main.mode.close()
	_holder.open_menu("default")


func _start_single_player() -> void:
	_watch_single_player()
	(Main.mode as SinglePlayerMode).start_game()


func _watch_single_player() -> void:
	var lobby : Lobby = (Main.mode as SinglePlayerMode).lobby
	lobby.game_manager.starting_game.connect(_on_game_starting)
	lobby.game_ended.connect(_on_single_player_ended, CONNECT_DEFERRED) #deferred: closing the mode frees the lobby that is emitting this


func _on_single_player_ended() -> void:
	_on_game_ending()
	if Main.main.configuration.single_player_autoplay: #the lobby screen would only start it again
		close_single_player()
	else:
		_holder.open_menu("lobby")
#endregion
