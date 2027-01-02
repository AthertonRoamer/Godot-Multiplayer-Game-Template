class_name Main #entry point for project
extends Node

signal opened_mode(mode : Mode)
signal about_to_quit

#the many components that make up this project structure are stored and can be set by using a configuration resource
@export var configuration : Configuration = load("res://multiplayer_template/main/configuration/configurations/default_configuration.tres")

var menu_scene : PackedScene 
var lobby_manager_scene : PackedScene = preload("res://multiplayer_template/lobby_system/lobby_manager/lobby_manager.tscn")
var lobby_scene : PackedScene = preload("res://multiplayer_template/lobby_system/lobby/lobby.tscn")
var lobby_database_scene : PackedScene = preload("res://multiplayer_template/lobby_system/lobby_database/lobby_database.tscn")
var matchmaker_scene : PackedScene = preload("res://multiplayer_template/lobby_system/matchmaker/matchmaker.tscn")

static var outputter : Output = Output.new() #module for debug output, by default it prints stuff normally

static var main : Main #so any node can access main. It'd be nice if godot let the main scene be globally accessed like an autoload. What happens if an autoload is freed?
static var arg_dictionary : Dictionary = {}

static var instance_launcher : InstanceLauncher = InstanceLauncher.new()
static var mode : Mode
var active_scene : Node


static func output(m) -> void:
	outputter.put(m)
	
	
static func parse_arguments() -> void:
	var args = OS.get_cmdline_args()
	for a in args:
		var arr : Array = a.split(" ", true, 1) #only the first space separates option and parameter, so "--name My Lobby" keeps its spaces
		arg_dictionary[arr[0]] = ""
		if arr.size() > 1:
			arg_dictionary[arr[0]] = arr[1]
	_parse_web_query()

	var modes = {"lobby" : LobbyMode.new(), 
			"upnp_lobby" : UPNPLobbyMode.new(),
			"server" : DedicatedServerMode.new(), 
			"client" : ClientMode.new(), 
			"P2PHostMode" : P2PHostMode.new(),
			"noray_lobby" : NorayLobbyMode.new(),
			"single_player" : SinglePlayerMode.new(),
			}
	
	var mode_parameter : String = get_arg_option_parameter("--mode")
	if modes.has(mode_parameter):
		open_mode(modes[mode_parameter])
	if has_arg_option("--debug-menu") and OS.is_debug_build():
		main.menu_scene = main.configuration.debug_menu_scene
	if mode is DedicatedServerMode and DisplayServer.get_name() != "headless": #a server run in a window gets the debug menu, which has its controls
		main.menu_scene = main.configuration.debug_menu_scene
	if OS.has_feature("web"): #the debug menu's servers, LAN and P2P can't run in a browser
		main.menu_scene = main.configuration.get_menu_scene()


##A browser has no command line, so a debug web build takes its arguments from the page's query string instead:
##index.html?mode=client&join-server=127.0.0.1 is the same as --mode client --join-server 127.0.0.1.
static func _parse_web_query() -> void:
	if not OS.has_feature("web") or not OS.is_debug_build():
		return
	var query = JavaScriptBridge.eval("window.location.search", true)
	if not query is String:
		return
	for pair : String in (query as String).trim_prefix("?").split("&", false):
		var option : String = "--" + pair.get_slice("=", 0).uri_decode()
		arg_dictionary[option] = pair.get_slice("=", 1).uri_decode() if pair.contains("=") else ""


static func has_arg_option(option : String) -> bool:
	return arg_dictionary.has(option)
	
	
static func get_arg_option_parameter(option : String) -> String:
	if has_arg_option(option):
		return arg_dictionary[option]
	else:
		return ""
		
		
static func open_mode(new_mode : Mode) -> void:
		if is_instance_valid(mode):
			if mode.id == new_mode.id:
				return
			mode.close()
		mode = new_mode
		mode.open()
		main.opened_mode.emit(mode)
	

func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	main = self
	
	assert(configuration != null, "Configuration file in main is null")
	configuration.configure(self)
	
	#load components from configuration
	if configuration.use_debug_menu:
		menu_scene = configuration.debug_menu_scene
	else:
		menu_scene = configuration.get_menu_scene()
	lobby_manager_scene = configuration.lobby_manager_scene
	lobby_scene = configuration.lobby_scene
	lobby_database_scene = configuration.lobby_database_scene
	matchmaker_scene = configuration.matchmaker_scene
	
	Network.port = configuration.server_port
	Network.signaling_port = configuration.signaling_port
	Network.stun_servers = configuration.stun_servers
	Network.server_browser.listen_port = configuration.listen_port
	Network.server_browser.broadcast_port = configuration.broadcast_port
	Network.server_browser.lan_game_timeout = configuration.lan_game_timeout
	
	var output_stash : OutputStash = OutputStash.new()
	var stash_outputted : bool = false
	outputter = output_stash #saves output during parse args
	Main.parse_arguments()
	load_menu()
	if outputter != output_stash: #outputs output if menu added new outputter
		output_stash.output_all()
		stash_outputted = true
	
	Main.output("arguments:   " + str(arg_dictionary))
	if Main.mode != null and Main.mode.id != "none" and !Main.mode.is_open:
		Main.mode.open()
		opened_mode.emit(mode)
		
	if outputter == output_stash:
		outputter = Output.new()
	if not stash_outputted:
		output_stash.output_all()
		stash_outputted = true
		
		
		
func load_menu() -> void:
	clear_active_scene()
	var m = menu_scene.instantiate()
	add_child(m)
	active_scene = m


func clear_active_scene() -> void:
	if is_instance_valid(active_scene):
		active_scene.queue_free()
		
		
func _notification(what):
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			about_to_quit.emit()
			get_tree().quit()
			
	
