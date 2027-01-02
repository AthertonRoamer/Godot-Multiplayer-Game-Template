extends MenuPopup

##Asks for a new lobby's name, size and whether it is public. When a slot is held for the player it also shows how long they have.

signal confirmed(lobby_name : String, max_players : int, is_public : bool)
signal slot_declined #canceled while a slot was held for this player

@onready var _lobby_name : LineEdit = %LobbyName
@onready var _max_players : SpinBox = %MaxPlayers
@onready var _time_left : Label = %TimeLeft

var _held_until : int = 0 #msec, or 0 when no slot is held


func _ready() -> void:
	super()
	var configuration : Configuration = Main.main.configuration
	_lobby_name.max_length = configuration.max_lobby_name_length
	_max_players.max_value = configuration.max_players_limit
	_max_players.value = configuration.default_max_players


func open_popup() -> void:
	super()
	_lobby_name.grab_focus()


##Opens for the player whose turn it is in the lobby queue, or corrects the time left if it is open already.
func open_for_held_slot(seconds : float) -> void:
	if not visible:
		open_popup()
	_held_until = Time.get_ticks_msec() + int(seconds * 1000.0)
	_time_left.visible = true
	_process(0.0)


func close_popup() -> void:
	super()
	_held_until = 0
	_time_left.visible = false


func cancel() -> void:
	var was_held : bool = _held_until != 0
	super()
	if was_held:
		slot_declined.emit()


func _process(_delta : float) -> void:
	if _held_until != 0:
		_time_left.text = "It's your turn! Create your lobby within %d seconds" % maxi(0, ceili((_held_until - Time.get_ticks_msec()) / 1000.0))


func _on_create_pressed() -> void:
	_max_players.apply() #(a number still being typed)
	close_popup()
	confirmed.emit(_lobby_name.text.strip_edges(), int(_max_players.value), %Public.button_pressed)
