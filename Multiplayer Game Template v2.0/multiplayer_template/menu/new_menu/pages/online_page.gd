extends MenuPage

##The Online screen. Only its layout and popups work so far: what needs a server connection is disabled until that is built.

@onready var _create_popup : MenuPopup = $CreateLobbyPopup
@onready var _server_popup : MenuPopup = $ChangeServerPopup


func closed() -> void:
	_create_popup.close_popup()
	_server_popup.close_popup()
