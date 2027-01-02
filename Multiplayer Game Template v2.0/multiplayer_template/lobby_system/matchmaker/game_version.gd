class_name GameVersion
##Which game this is, and in which version, for checking that both ends of a connection run the same. It names no other class, so that Lobby's side
##can use it without a cyclic reference.


static func game_name() -> String:
	return ProjectSettings.get_setting("application/config/name")


static func game_version() -> String:
	return ProjectSettings.get_setting("application/config/version")


static func identity() -> String: #what a client says it is, and what the server compares it to: "<name>\n<version>"
	return game_name() + "\n" + game_version()


##What a player sees when the other side runs another game, or another version of this one.
static func mismatch_text(server_game : String, server_version : String, my_game : String = game_name(), my_version : String = game_version()) -> String:
	if server_game != my_game:
		return "This server is for \"%s\", not \"%s\"" % [server_game.left(80), my_game.left(80)]
	return "You have %s, the server needs %s" % [my_version, server_version]
