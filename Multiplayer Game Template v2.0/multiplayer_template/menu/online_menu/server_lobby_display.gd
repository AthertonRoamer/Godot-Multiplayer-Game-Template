class_name ServerLobbyDisplay
extends Button

##One lobby in the online menu's list. Full lobbies and lobbies in a match can't be joined.

signal selected(lobby_data : LobbyData)

var lobby_data : LobbyData


func _ready() -> void:
	var stats : LobbyStatsNoray = lobby_data.stats
	var full : bool = stats.current_member_count >= stats.max_members
	text = "%s   %d/%d" % [stats.name, stats.current_member_count, stats.max_members]
	if not stats.available_to_join:
		text += "   (in a match)"
	elif full:
		text += "   (full)"
	disabled = full or not stats.available_to_join


func _on_pressed() -> void:
	selected.emit(lobby_data)
