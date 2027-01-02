class_name Configuration
extends Resource


@export_group("Ports")
@export var server_port : int = 3000 #port that dedicated server hosts game on
@export var server_ip : String = "159.89.237.170" #address of the dedicated server the online menu connects to
@export var lobby_manager_port : int = 4000 #port that lobby manager on server/host uses to connect to sattelite lobby processes
@export var starting_lobby_port : int = 5000 #each lobby hosts a game on a different port, starting here and incrementing per lobby
@export_subgroup("Online Transport")
@export var online_transport : NetworkManager.Transport = NetworkManager.Transport.ENET #how clients reach the dedicated server (LAN, Noray and P2P are always ENet); --transport webrtc|enet overrides it
@export var signaling_port : int = 3000 #WebRTC: TCP port of the dedicated server's signaling coordinator (the ENet server uses UDP, and only one of them runs)
@export var stun_servers : Array[String] = ["stun:stun.l.google.com:19302"] #WebRTC: lets a client behind a NAT learn the address the server can reach it on
@export var web_server_address : String = "" #the server the web build's online menu connects to, if not server_ip. A page served over HTTPS can only open a wss:// URL
@export_subgroup("LAN Server Browser")
@export var listen_port : int = 3001
@export var broadcast_port : int = 3002

@export_group("Menu")
@export var use_debug_menu : bool = false
@export var use_new_menu : bool = true #on: the game opens the new menu, new_menu_scene. Off: it opens the old menu, menu_scene
@export var new_menu_scene : PackedScene #unset: menu/new_menu/new_menu.tscn
@export var single_player_autoplay : bool = true #new menu: Single Player goes straight into the match. Off: it stops at the lobby screen first
@export var menu_scene : PackedScene #the old menu #= preload("res://multiplayer_template/menu/p2p_host_noray_menu/p2p_host_noray_menu.tscn")
@export var multiplayer_menu_scene : PackedScene #what the start menu opens for Multiplayer (when menu_scene is start_menu.tscn). Unset: the start menu only offers Single Player
@export var debug_menu_scene : PackedScene = preload("res://multiplayer_template/menu/debug_menu/debug_menu.tscn")

@export_group("Lobby")
@export var lobby_scene : PackedScene = preload("res://multiplayer_template/lobby_system/lobby/lobby.tscn")
@export var lobby_manager_scene : PackedScene = preload("res://multiplayer_template/lobby_system/lobby_manager/lobby_manager.tscn")
@export var lobby_database_scene : PackedScene = preload("res://multiplayer_template/lobby_system/lobby_database/lobby_database.tscn")
@export var matchmaker_scene : PackedScene = preload("res://multiplayer_template/lobby_system/matchmaker/matchmaker.tscn")

@export_subgroup("Limits and Timers") #every limit and timer of the menus and lobbies belongs here
@export var default_player_name : String = "Player" #what the player name box starts as, and what a blank name becomes
@export var max_player_name_length : int = 16 #the lobby cuts longer names (the number it adds to a repeated name, "Player 2", can go past it)
@export var max_lobby_name_length : int = 24
@export var default_max_players : int = 10 #what a new lobby's max players starts as
@export var max_players_limit : int = 10 #the most players a lobby can be created for
@export var max_server_lobbies : int = 3 #how many lobbies a dedicated server runs at once (about 350 MB of RAM each)
@export var empty_lobby_timeout : float = 60.0 #seconds a new lobby waits for its first member before its process closes. Once it has had one, it closes as soon as it is empty. 0 or less: never
@export var lobby_queue_hold_time : float = 30.0 #seconds the first player in the lobby queue has to create their lobby before the slot passes on
@export var idle_lobby_time : float = 600.0 #seconds an online lobby can go without a match before it closes to make room, when players are waiting in the lobby queue
@export var idle_lobby_warning_time : float = 300.0 #seconds of warning its players always get first
@export var join_code_length : int = 6
@export var join_code_retry_time : float = 1.0 #seconds a player has to wait between tries at Join by Code, so codes can't be guessed quickly
@export var max_chat_length : int = 200
@export var chat_cooldown : float = 0.3 #seconds between two chat messages from one player; faster ones are dropped
@export var start_anyway_time : float = 30.0 #seconds after more than half of the other players are ready until the host may start without the rest
@export var reconnect_time : float = 30.0 #seconds a lobby holds the spot of a player who lost the connection, and their game tries to get back in
@export var reconnect_attempt_time : float = 5.0 #seconds each of those tries takes at most
@export var server_connect_timeout : float = 10.0 #seconds the menu tries to reach a server before it says it failed
@export var join_answer_timeout : float = 8.0 #seconds a lobby or server has to answer a client, and a client has to ask for membership once connected
@export var lobby_start_timeout : float = 30.0 #seconds the menu waits for a lobby it created to start
@export var lobby_list_refresh_time : float = 5.0 #seconds between the lobby list refreshing by itself
@export var lan_game_timeout : float = 4.0 #seconds without hearing from a LAN game before it leaves the list (each one announces itself every second)

@export_subgroup("Serialization Scripts")
@export var lobby_data_script : Script = preload("res://multiplayer_template/lobby_system/lobby_data/lobby_data.gd")
@export var lobby_member_script : Script = preload("res://multiplayer_template/lobby_system/lobby_member/lobby_member.gd")
@export var lobby_stats_script : Script = preload("res://multiplayer_template/lobby_system/lobby_stats/lobby_stats_game.gd")

@export_subgroup("Arguments")
@export var lobby_args : Array[String] = ["--mode lobby"]

@export_group("Game")
@export var game_manager_scene : PackedScene = preload("res://multiplayer_template/game_manager/basic_game_manager/basic_game_manager.tscn")
@export var game_scene : PackedScene
@export var match_settings_scene : PackedScene #what the new menu's lobby screen shows under Match settings: a scene whose root extends MatchSettingsPanel. Unset: no settings

@export_group("Rollback") #only used when game_manager_scene is a RollbackGameManager
@export var rollback_start_delay_ticks : int = 30 #how far in the future the lobby schedules the game start, in network ticks
@export var rollback_sync_timeout : float = 30.0 #after this long waiting for every member's clock to be healthy, the lobby warns who it is waiting for (it keeps waiting: it never starts without them)
@export var rollback_quiet_loading : bool = true #mute netfox's log output between loading and the game start, where it can flood a catching-up client
@export var rollback_diagnostics : bool = false #show the RollbackDiagnostics overlay on players (F3 toggles it)

@export_group("Dynamic")
@export var dynamic_config_script : Script #allows you to run code if necessary during config step


##The transport for the dedicated server and its clients: online_transport, unless a --transport webrtc|enet argument says otherwise.
##A web build is always WebRTC: a browser can't use ENet.
func get_online_transport() -> NetworkManager.Transport:
	if OS.has_feature("web"):
		return NetworkManager.Transport.WEBRTC
	match Main.get_arg_option_parameter("--transport").to_lower():
		"webrtc":
			return NetworkManager.Transport.WEBRTC
		"enet":
			return NetworkManager.Transport.ENET
	return online_transport


##The menu the game opens: the new one or the old one (use_new_menu). The new one is loaded here instead of preloaded, because its scripts use this
##class and preloading them makes a cyclic reference.
func get_menu_scene() -> PackedScene:
	if not use_new_menu:
		return menu_scene
	return new_menu_scene if new_menu_scene != null else load("res://multiplayer_template/menu/new_menu/new_menu.tscn")


func configure(main : Main) -> void:
	#region verify configuration data is valid
	assert(lobby_data_script is Script, "Lobby data script isn't Script")
	assert(lobby_data_script.new() is LobbyData, "Lobby data script doesn't extend LobbyData")
	
	assert(lobby_member_script is Script, "Lobby member script isn't Script")
	assert(lobby_member_script.new() is LobbyMember, "Lobby member script doesn't extend LobbyMember")
	
	assert(lobby_stats_script is Script, "Lobby stats script isn't Script")
	assert(lobby_stats_script.new() is LobbyStats, "Lobby stats script doesn't extend LobbyStats")
	#endregion
	
	if dynamic_config_script != null:
		var dynamic_config = dynamic_config_script.new()
		if dynamic_config != null:
			if dynamic_config is DynamicConfiguration:
				dynamic_config.dynamic_configure(main)
