class_name MenuPage
extends SubMenu

##One screen of the new menu. Buttons that only lead to another screen connect to open_page (with the screen's menu_name as a bind) or to go_back,
##so a screen with nothing else on it needs no script of its own.

@export var back_to : String = "default" #the screen the Back button returns to
@export var hidden_in_browser : Array[Control] = [] #things a browser build can't do


func _ready() -> void:
	if OS.has_feature("web"):
		for control in hidden_in_browser:
			control.visible = false


##The menu this screen is in: the root of new_menu.tscn.
func menu() -> NewMenu:
	return owner as NewMenu


func open_page(page_name : String) -> void:
	holder.open_menu(page_name)


func go_back() -> void:
	open_page(back_to)
