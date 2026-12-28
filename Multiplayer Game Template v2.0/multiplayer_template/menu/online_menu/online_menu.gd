extends Control

##The online menu: browse and create lobbies on the dedicated server. The old Noray menu (p2p_host_noray_menu) still runs inside it, unchanged:
##"Peer to Peer Menu" puts it over this one, and a button on its first screen comes back.

const NORAY_MENU : PackedScene = preload("res://multiplayer_template/menu/p2p_host_noray_menu/p2p_host_noray_menu.tscn")

@onready var _online : Control = $Online
@onready var _browser : SubMenu = $Online/SubMenuHolder/BrowserMenu
@onready var _back_to_online : Button = $BackToOnline

var _noray_menu : Control


func _ready() -> void:
	_browser.noray_menu_requested.connect(_open_noray_menu)


func _process(_delta : float) -> void: #the way back only shows on the Noray menu's first screen, never over its lobbies or a match
	var on_first_screen : bool = false
	if is_instance_valid(_noray_menu) and _noray_menu.visible:
		var active : SubMenu = (_noray_menu.get_node("SubMenuHolder") as SubMenuHolder).active_menu
		on_first_screen = active != null and active.menu_name == "default"
	_back_to_online.visible = on_first_screen


##Whether the start menu may show its Back button: only over the lobby browser, not in a lobby, a match or the Noray menu.
func is_on_first_screen() -> bool:
	return visible and _online.visible and _browser.open


func _on_game_starting() -> void:
	visible = false


func _on_game_ending() -> void:
	visible = true


func _open_noray_menu() -> void:
	_online.visible = false
	_noray_menu = NORAY_MENU.instantiate()
	add_child(_noray_menu)
	move_child(_back_to_online, -1) #drawn over the Noray menu


func _on_back_to_online_pressed() -> void:
	if Main.mode != null:
		Main.mode.close()
	_noray_menu.queue_free()
	_noray_menu = null
	_online.visible = true
	_browser.start()
