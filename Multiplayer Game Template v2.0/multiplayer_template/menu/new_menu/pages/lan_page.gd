extends MenuPage

##The LAN screen. Only its layout and popup work so far: hosting and finding games are disabled until they are built.

@onready var _join_popup : MenuPopup = $JoinByIPPopup


func closed() -> void:
	_join_popup.close_popup()
