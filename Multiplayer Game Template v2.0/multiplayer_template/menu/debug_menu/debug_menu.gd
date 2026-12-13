class_name DebugMenu #this is a menu exposes more than would usually be shown to the user
extends Control

@export var debug_output_label : RichTextLabel

var active_sub_menu : Control

func _ready() -> void:
	var output = LabelOutput.new()
	output.label = debug_output_label
	Main.outputter = output
	if Main.mode:
		if Main.mode.tag_list.has("lobby"):
			$SubMenuHolder.open_menu("lobby")
		elif Main.mode is DedicatedServerMode:
			$SubMenuHolder.open_menu("server")
	
	
func _on_game_started() -> void:
	visible = false
	
	
func _on_game_ended() -> void:
	visible = true
	
	
