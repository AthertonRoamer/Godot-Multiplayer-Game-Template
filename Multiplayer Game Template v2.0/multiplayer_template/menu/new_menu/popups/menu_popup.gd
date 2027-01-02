class_name MenuPopup
extends Control

##A box over a dimmed screen. Its Cancel button and Esc close it.


func _ready() -> void:
	visible = false


func open_popup() -> void:
	visible = true


func close_popup() -> void:
	visible = false


func cancel() -> void:
	close_popup()


func _input(event : InputEvent) -> void: #(not unhandled input: a text box being typed in keeps Esc for itself)
	if is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		cancel()
