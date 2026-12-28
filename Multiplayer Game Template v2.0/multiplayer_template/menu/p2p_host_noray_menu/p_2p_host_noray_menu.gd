extends Control


##Whether the start menu may show its Back button, when this is its multiplayer menu.
func is_on_first_screen() -> bool:
	var active : SubMenu = ($SubMenuHolder as SubMenuHolder).active_menu
	return visible and active != null and active.menu_name == "default"


func _on_game_starting() -> void:
	visible = false
	
	
func _on_game_ending() -> void:
	visible = true
