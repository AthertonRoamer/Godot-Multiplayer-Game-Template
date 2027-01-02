extends MenuPopup

##Asks for a server's address, or goes back to the default server.

signal address_entered(address : String)
signal default_chosen

@onready var _address : LineEdit = %ServerAddress
@onready var _return : Button = %ReturnToDefault


##custom_address: the custom server the player is on, or "" on the default one.
func open_for(custom_address : String) -> void:
	_address.text = custom_address
	_return.visible = custom_address != ""
	open_popup()
	_address.grab_focus()


func _on_connect_pressed() -> void:
	var address : String = _address.text.strip_edges()
	if address != "":
		close_popup()
		address_entered.emit(address)


func _on_return_pressed() -> void:
	close_popup()
	default_chosen.emit()
