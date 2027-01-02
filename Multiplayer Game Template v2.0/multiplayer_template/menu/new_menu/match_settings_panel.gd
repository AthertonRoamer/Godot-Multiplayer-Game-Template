class_name MatchSettingsPanel
extends Control

##The base for a game's match settings, shown on the lobby screen. Make a scene whose root extends this and set it as match_settings_scene in the
##Configuration. The settings are a Dictionary of your own design. The game reads it from lobby.match_settings once the match loads.
##(demo_games/demo_match_settings is an example.)

signal settings_chosen(settings : Dictionary) ##Emit this with all the settings when the host changes one. Everyone in the lobby then gets show_settings


##Shows these settings. An empty Dictionary means nothing has been chosen yet. editable: this player is the host; everyone else only looks.
func show_settings(_settings : Dictionary, _editable : bool) -> void:
	pass
