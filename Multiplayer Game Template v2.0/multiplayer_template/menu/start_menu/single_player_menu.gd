extends SubMenu

##The single player page. With auto_start on, choosing Single Player starts the game at once and this page is never stopped at.

@export var auto_start : bool = false


func opened() -> void:
	if auto_start:
		start_game.call_deferred() #once the holder has finished opening this page


func start_game() -> void:
	if not Main.mode is SinglePlayerMode:
		Main.open_mode(SinglePlayerMode.new())
	var mode : SinglePlayerMode = Main.mode
	if mode.lobby.game_manager.in_game: #a second press before the menu hides
		return
	mode.lobby.game_manager.starting_game.connect(Callable(owner, "_on_game_starting")) #the menu hides during a match
	mode.lobby.game_ended.connect(_on_game_ended, CONNECT_DEFERRED) #deferred: closing the mode frees the lobby that is emitting this
	mode.start_game()


func _on_game_ended() -> void:
	Main.mode.close()
	owner._on_game_ending()
	if auto_start: #staying here would only start it again
		holder.open_menu("default")


func _on_start_pressed() -> void:
	start_game()


func _on_back_pressed() -> void:
	holder.open_menu("default")
