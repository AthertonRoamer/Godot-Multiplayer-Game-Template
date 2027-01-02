extends MenuPopup

##Asks for a new lobby's name, size and whether it is public.

@onready var _lobby_name : LineEdit = %LobbyName
@onready var _max_players : SpinBox = %MaxPlayers


func _ready() -> void:
	super()
	var configuration : Configuration = Main.main.configuration
	_lobby_name.max_length = configuration.max_lobby_name_length
	_max_players.max_value = configuration.max_players_limit
	_max_players.value = configuration.default_max_players


func open_popup() -> void:
	super()
	_lobby_name.grab_focus()
