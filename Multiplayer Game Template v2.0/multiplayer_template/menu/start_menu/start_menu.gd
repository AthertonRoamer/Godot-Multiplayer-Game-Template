extends Control

##The first menu: Single Player or Multiplayer. The multiplayer menu (multiplayer_menu_scene in the Configuration) runs inside it, and is only
##loaded once it is asked for, because the online menu connects to the server as soon as it opens. A Back button on its first screen returns here.

@onready var _start : Control = $Start
@onready var _holder : SubMenuHolder = $Start/SubMenuHolder
@onready var _single_player_menu : SubMenu = $Start/SubMenuHolder/SinglePlayerMenu
@onready var _multiplayer_button : Button = $Start/SubMenuHolder/ModeSelectMenu/VBoxContainer/Multiplayer
@onready var _back : Button = $Back

var _multiplayer_menu : Control


func _ready() -> void:
	_multiplayer_button.visible = Main.main.configuration.multiplayer_menu_scene != null
	if Main.mode is SinglePlayerMode: #--mode single_player goes straight into the game
		_single_player_menu.start_game.call_deferred() #(Main is still setting up)
	elif Main.mode != null: #any other --mode already chose multiplayer
		_open_multiplayer_menu()


func _process(_delta : float) -> void: #the way back only shows on the multiplayer menu's first screen, never over its lobbies or a match
	_back.visible = is_instance_valid(_multiplayer_menu) and _multiplayer_menu.has_method("is_on_first_screen") \
			and _multiplayer_menu.is_on_first_screen()


func _on_game_starting() -> void:
	visible = false


func _on_game_ending() -> void:
	visible = true


func _on_single_player_pressed() -> void:
	_holder.open_menu("single_player")


func _open_multiplayer_menu() -> void:
	if Main.main.configuration.multiplayer_menu_scene == null:
		push_warning("Cannot open the multiplayer menu because the configuration has no multiplayer_menu_scene")
		return
	_start.visible = false
	_multiplayer_menu = Main.main.configuration.multiplayer_menu_scene.instantiate()
	add_child(_multiplayer_menu)
	move_child(_back, -1) #drawn over the multiplayer menu


func _on_back_pressed() -> void:
	if Main.mode != null:
		Main.mode.close()
	_multiplayer_menu.queue_free()
	_multiplayer_menu = null
	_start.visible = true
