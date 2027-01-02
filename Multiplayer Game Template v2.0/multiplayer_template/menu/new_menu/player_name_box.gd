class_name PlayerNameBox
extends LineEdit

##The player name box. Every screen that has one shows the same name, kept until the game closes.

static var player_name : String = ""


##The name to play under: what was typed, or the default name if that is blank.
static func get_player_name() -> String:
	var typed : String = player_name.strip_edges()
	return typed if typed != "" else Main.main.configuration.default_player_name


func _ready() -> void:
	max_length = Main.main.configuration.max_player_name_length
	if player_name == "":
		player_name = Main.main.configuration.default_player_name
	text = player_name
	text_changed.connect(_on_text_changed)
	visibility_changed.connect(_on_visibility_changed)


func _on_text_changed(new_text : String) -> void:
	player_name = new_text


func _on_visibility_changed() -> void: #it may have been changed on another screen
	if is_visible_in_tree() and text != player_name:
		text = player_name
