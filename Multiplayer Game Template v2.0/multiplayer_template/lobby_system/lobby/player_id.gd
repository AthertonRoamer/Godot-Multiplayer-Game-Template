class_name PlayerId
##An id saved with the player's game, by which a lobby recognizes them when they come back after losing the connection (the network peer id is a new
##one every time). Whoever shows it can take over the player's spot, so it only ever goes to the lobby they are in, never to other players.

const PATH : String = "user://player_id.cfg"

static var _id : String = ""


static func get_id() -> String:
	if _id == "":
		var file : ConfigFile = ConfigFile.new()
		file.load(PATH)
		_id = str(file.get_value("player", "id", ""))
		if _id == "":
			_id = Crypto.new().generate_random_bytes(16).hex_encode()
			file.set_value("player", "id", _id)
			if file.save(PATH) != OK:
				push_warning("Couldn't save the player id, so it only lasts until the game closes")
	return _id
