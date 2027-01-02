extends MenuPopup

##Asks for the IP address of a game on the network, with the port after a colon if it isn't the usual one.

signal address_entered(address : String)

@onready var _address : LineEdit = %HostAddress


func open_popup() -> void:
	super()
	_address.grab_focus()


func _on_join_pressed() -> void:
	var address : String = _address.text.strip_edges()
	if address != "":
		close_popup()
		address_entered.emit(address)
