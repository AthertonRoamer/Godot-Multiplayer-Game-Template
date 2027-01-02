class_name LobbySession
extends Node
##What the new menu adds to a lobby: joining with a reason when it's refused, who the host is, who is ready, the match settings as they change,
##the join code and the chat. It is a node of its own, with just two RPCs that carry typed messages, so Lobby's own RPCs stay as they were: a server or client without this node still works with the old menu, and another
##version of the game can still be told that it is another version.
##
##Messages are dictionaries with a "type":
##  client -> lobby:  join {member, identity, key or code} | ready {ready} | chat {text}
##  lobby -> client:  sent_away {reason} | state {host, in_match, ready, settings, code} | chat {name, text}

signal changed #the host, who is ready, the match settings, or whether a match is running
signal chat_received(player_name : String, text : String)
signal sent_away(reason : String) #on a client: the lobby didn't let it in, never answered, or has closed

var lobby : Lobby
var host_id : int = 0
var in_match : bool = false
var ready_members : Dictionary = {} #peer id -> true. Members from the old menu, which has no Ready button, are always in it

var join_code : String = "" #what the other players type to get in (online only)
var is_private : bool = false #on the lobby: nobody gets in without the code

var creator_key : String = "" #only who has this key may join first, so the player who created the lobby is its host. Empty: anyone may
var close_with_host : bool = false #LAN: the lobby runs on the host's computer, so it closes when the host leaves
var _closing : bool = false
var _creator_arrived : bool = false
var _session_members : Dictionary = {} #lobby: peer id -> true, the members who joined through this node and so understand its messages
var _last_chat : Dictionary = {} #lobby: peer id -> msec of their last message
var _answer_timer : Timer #client: runs while waiting for the lobby's answer


func _ready() -> void:
	lobby.member_joined.connect(_on_member_joined)
	lobby.member_left.connect(_on_member_left)
	if lobby.is_master:
		lobby.game_began.connect(_on_match_running.bind(true))
		lobby.game_ended.connect(_on_match_running.bind(false))
		if not lobby.single_player:
			creator_key = Main.get_arg_option_parameter("--creator-key")
			join_code = Main.get_arg_option_parameter("--join-code")
			is_private = Main.has_arg_option("--private")
			close_with_host = Main.has_arg_option("--close-with-host")
			Network.peer_connected.connect(_on_peer_connected)
	else:
		_answer_timer = Timer.new()
		_answer_timer.one_shot = true
		_answer_timer.timeout.connect(_on_no_answer)
		add_child(_answer_timer)
		lobby.accepted_into_lobby.connect(_answer_timer.stop)
		Network.peer_closed.connect(_reset)


##On a client connected to the lobby: asks to become a member. how is what it needs to show to get in: {"key"} for the lobby's creator, {"code"} for who
##joins by code.
func request_join(member : LobbyMember, how : Dictionary) -> void:
	_answer_timer.start(Main.main.configuration.join_answer_timeout)
	var message : Dictionary = {"type": "join", "member": member.serialize_to_dictionary(), "identity": GameVersion.identity()}
	message.merge(how)
	_to_lobby.rpc_id(1, message)


func is_host() -> bool: #whether the player on this peer is the host
	return host_id != 0 and host_id == multiplayer.get_unique_id()


func is_member_ready(id : int) -> bool:
	return ready_members.has(id)


##Whether Start Game may be pressed: every player but the host is ready, and no match is running.
func can_start() -> bool:
	if in_match:
		return false
	for member in lobby.members:
		if member.id != host_id and not is_member_ready(member.id):
			return false
	return true


func set_ready(ready_to_play : bool) -> void: #on a client: this player's own mark
	_to_lobby.rpc_id(1, {"type": "ready", "ready": ready_to_play})


func send_chat(text : String) -> void:
	_to_lobby.rpc_id(1, {"type": "chat", "text": text})


##Why nobody can join right now, or "" if they can.
func closed_reason() -> String:
	if in_match:
		return "Match already started"
	if lobby.members.size() >= lobby.stats.max_members:
		return "Lobby is full"
	if creator_key != "" and not _creator_arrived:
		return "Lobby no longer exists"
	return ""


#region messages
@rpc("any_peer", "reliable")
func _to_lobby(message : Dictionary) -> void:
	if lobby.is_master:
		_receive_from(multiplayer.get_remote_sender_id(), message)


@rpc("authority", "reliable")
func _to_member(message : Dictionary) -> void:
	if lobby.is_master:
		return
	match str(message.get("type", "")):
		"sent_away":
			_answer_timer.stop()
			sent_away.emit(str(message.get("reason", "")))
		"chat":
			chat_received.emit(str(message.get("name", "")), str(message.get("text", "")))
		"state":
			_apply_state(message)


func _receive_from(id : int, message : Dictionary) -> void: #on the lobby
	match str(message.get("type", "")):
		"join":
			_receive_join(id, message)
		"ready":
			_receive_ready(id, bool(message.get("ready", false)))
		"chat":
			_receive_chat(id, str(message.get("text", "")))


func _send_to_members(message : Dictionary) -> void:
	for id : int in _session_members:
		_to_member.rpc_id(id, message)


func push_state() -> void: #on the lobby: tells every member how things stand
	if not lobby.is_master:
		return
	var state : Dictionary = {"type": "state", "host": host_id, "in_match": in_match, "ready": ready_members.keys(), "settings": lobby.match_settings,
			"code": join_code}
	_send_to_members(state)
	changed.emit()


func _apply_state(state : Dictionary) -> void:
	host_id = int(state.get("host", 0))
	in_match = bool(state.get("in_match", false))
	join_code = str(state.get("code", ""))
	ready_members.clear()
	for id in state.get("ready", []):
		ready_members[id] = true
	lobby.match_settings = state.get("settings", {})
	changed.emit()
#endregion


#region joining
func _receive_join(id : int, message : Dictionary) -> void:
	if lobby.has_member_with_id(id):
		return
	var is_creator : bool = creator_key != "" and not _creator_arrived and str(message.get("key", "")) == creator_key
	var identity : String = str(message.get("identity", ""))
	var reason : String = ""
	if identity != GameVersion.identity():
		reason = GameVersion.mismatch_text(GameVersion.game_name(), GameVersion.game_version(), identity.get_slice("\n", 0), identity.get_slice("\n", 1))
	elif not is_creator:
		reason = closed_reason()
		if is_private and str(message.get("code", "")) != join_code:
			reason = "Lobby no longer exists" #(the same as for no lobby at all, so a private one doesn't show itself)
	if reason != "":
		refuse(id, reason)
		return
	_creator_arrived = _creator_arrived or is_creator
	_session_members[id] = true
	var data = message.get("member")
	var member : LobbyMember = Lobby.lobby_member_class.desirialize_from_dictionary(data if data is Dictionary else {})
	member.id = id
	member.name = lobby.get_unique_member_name(member.name)
	lobby.register_new_member(member)


##Tells a client why it can't come in, then drops it.
func refuse(id : int, reason : String) -> void:
	Main.output("Refusing a player: " + reason)
	_to_member.rpc_id(id, {"type": "sent_away", "reason": reason})
	_drop_unless_member(id, 1.0) #(time for the answer to arrive)


func _on_peer_connected(id : int) -> void: #nobody stays connected without becoming a member
	_drop_unless_member(id, Main.main.configuration.join_answer_timeout)


func _drop_unless_member(id : int, after : float) -> void:
	await get_tree().create_timer(after).timeout
	if is_inside_tree() and not lobby.has_member_with_id(id) and multiplayer.get_peers().has(id):
		multiplayer.multiplayer_peer.disconnect_peer(id)


func _on_no_answer() -> void:
	sent_away.emit("No answer from the lobby. It may be running another version of the game.")
#endregion


func _receive_chat(id : int, text : String) -> void:
	var member : LobbyMember = lobby.get_member_by_id(id) if lobby.has_member_with_id(id) else null
	text = text.strip_escapes().strip_edges().left(Main.main.configuration.max_chat_length)
	var now : int = Time.get_ticks_msec()
	if member == null or text == "" or now - _last_chat.get(id, -100000) < Main.main.configuration.chat_cooldown * 1000.0:
		return
	_last_chat[id] = now
	_send_to_members({"type": "chat", "name": member.name, "text": text})


func _receive_ready(id : int, ready_to_play : bool) -> void:
	if in_match or id == host_id or not _session_members.has(id):
		return
	if ready_to_play:
		ready_members[id] = true
	else:
		ready_members.erase(id)
	push_state()


func _on_member_joined(member : LobbyMember) -> void:
	if lobby.is_master and not _session_members.has(member.id):
		ready_members[member.id] = true #(from the old menu)
	_update_host()
	push_state()


func _on_member_left(member : LobbyMember) -> void:
	_session_members.erase(member.id)
	_last_chat.erase(member.id)
	if close_with_host and member.id == host_id:
		close_for_host()
		return
	ready_members.erase(member.id)
	_update_host()
	push_state()


##LAN: the host has left, or its game has closed or crashed. Tells everyone and closes this lobby's process.
func close_for_host() -> void:
	if _closing:
		return
	_closing = true
	Main.output("The host left, closing")
	_send_to_members({"type": "sent_away", "reason": "Host left the game"})
	await get_tree().create_timer(0.5).timeout #(time for the message to arrive)
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)


func _update_host() -> void: #the lobby gives its first member authority, so when the host leaves it passes to whoever joined next
	if lobby.is_master:
		var new_host : int = lobby.members[0].id if not lobby.members.is_empty() else 0
		if new_host != host_id:
			host_id = new_host
			if _session_members.has(host_id):
				ready_members.erase(host_id) #the host has no ready mark


func _on_match_running(running : bool) -> void:
	in_match = running
	lobby.stats.available_to_join = not running
	if not running: #everyone has to get ready again
		for id : int in _session_members:
			ready_members.erase(id)
	push_state()


func _reset() -> void: #on a client: no longer in a lobby
	_answer_timer.stop()
	host_id = 0
	in_match = false
	join_code = ""
	ready_members.clear()
	lobby.match_settings = {}
