class_name LobbySession
extends Node
##What the new menu adds to a lobby: joining with a reason when it's refused, who the host is, who is ready, the match settings as they change,
##the join code, the chat, and holding the spot of a player who lost the connection. It is a node of its own, with just two RPCs that carry typed messages, so Lobby's own RPCs stay as they were: a server or client without this node still works with the old menu, and another
##version of the game can still be told that it is another version.
##
##Messages are dictionaries with a "type":
##  client -> lobby:  join {member, identity, player_id, key or code or (rejoin, was)} | leave | ready {ready} | chat {text} | start_anyway
##  lobby -> client:  sent_away {reason} | state {host, in_match, ready, settings, code, countdown, closes_in, away} | chat {name, text}

signal changed #the host, who is ready, the match settings, or whether a match is running
signal chat_received(player_name : String, text : String)
signal sent_away(reason : String) #on a client: the lobby didn't let it in, never answered, or has closed

var lobby : Lobby
var host_id : int = 0
var in_match : bool = false
var ready_members : Dictionary = {} #peer id -> true. Members from the old menu, which has no Ready button, are always in it

var join_code : String = "" #what the other players type to get in (online only)
var is_private : bool = false #on the lobby: nobody gets in without the code

var away_members : Dictionary = {} #peer id -> true, the members who lost the connection and whose spot is held
var _player_ids : Dictionary = {} #lobby: peer id -> PlayerId. Never sent to anyone

var _countdown_end : int = 0 #msec when the host may start without the players who aren't ready. 0: no countdown
var _countdown_timer : Timer #lobby
var _starting_anyway : bool = false #lobby: the players who weren't ready are on their way out

var creator_key : String = "" #only who has this key may join first, so the player who created the lobby is its host. Empty: anyone may
var close_with_host : bool = false #LAN: the lobby runs on the host's computer, so it closes when the host leaves
var _closing_at : int = 0 #msec when the server closes this lobby to make room for the lobby queue, unless a match starts. 0: it doesn't
var _closing : bool = false
var _creator_arrived : bool = false
var _session_members : Dictionary = {} #lobby: peer id -> true, the members who joined through this node and so understand its messages
var _last_chat : Dictionary = {} #lobby: peer id -> msec of their last message
var _answer_timer : Timer #client: runs while waiting for the lobby's answer


func _ready() -> void:
	lobby.member_joined.connect(_on_member_joined)
	lobby.member_left.connect(_on_member_left)
	if lobby.is_master:
		_countdown_timer = Timer.new()
		_countdown_timer.one_shot = true
		_countdown_timer.timeout.connect(push_state)
		add_child(_countdown_timer)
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
		Network.peer_closed.connect(reset)
		Main.main.about_to_quit.connect(say_goodbye)


##On a client connected to the lobby: asks to become a member. how is what it needs to show to get in: {"key"} for the lobby's creator, {"code"} for who
##joins by code, or {"rejoin", "was"} for who lost the connection, was being the peer id they had.
func request_join(member : LobbyMember, how : Dictionary) -> void:
	_answer_timer.start(Main.main.configuration.join_answer_timeout)
	var message : Dictionary = {"type": "join", "member": member.serialize_to_dictionary(), "identity": GameVersion.identity(),
			"player_id": PlayerId.get_id()}
	message.merge(how)
	_to_lobby.rpc_id(1, message)


##On a client, right before it leaves on purpose: without this the lobby would hold its spot.
func say_goodbye() -> void:
	if lobby.is_master or host_id == 0 or in_match or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_to_lobby.rpc_id(1, {"type": "leave"})
	for i in 6: #the message has to be gone, and arrive in an earlier frame, before the connection closes
		multiplayer.multiplayer_peer.poll()
		OS.delay_msec(10)
	host_id = 0


func is_host() -> bool: #whether the player on this peer is the host
	return host_id != 0 and host_id == multiplayer.get_unique_id()


func is_member_ready(id : int) -> bool:
	return ready_members.has(id)


##Whether Start Game may be pressed: every player but the host is ready, and no match is running.
func can_start() -> bool:
	if in_match or _starting_anyway or _closing:
		return false
	for member in lobby.members:
		if member.id != host_id and not is_member_ready(member.id):
			return false
	return true


##Seconds until the host may start without the players who aren't ready, 0 once they may, or -1 while too few are ready.
func get_countdown() -> float:
	return -1.0 if _countdown_end == 0 else maxf(0.0, (_countdown_end - Time.get_ticks_msec()) / 1000.0)


##Seconds until the server closes this lobby because players are waiting for one, or -1 if it isn't going to.
func get_closing_time() -> float:
	return -1.0 if _closing_at == 0 or in_match else maxf(0.0, (_closing_at - Time.get_ticks_msec()) / 1000.0)


func start_anyway() -> void: #on the host's client: removes everyone who isn't ready, and starts the match
	_to_lobby.rpc_id(1, {"type": "start_anyway"})


func set_ready(ready_to_play : bool) -> void: #on a client: this player's own mark
	_to_lobby.rpc_id(1, {"type": "ready", "ready": ready_to_play})


func send_chat(text : String) -> void:
	_to_lobby.rpc_id(1, {"type": "chat", "text": text})


##Why nobody can join right now, or "" if they can.
func closed_reason() -> String:
	if in_match or _starting_anyway:
		return "Match already started"
	if _closing:
		return "Lobby no longer exists"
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
		"leave":
			_receive_leave(id)
		"ready":
			_receive_ready(id, bool(message.get("ready", false)))
		"start_anyway":
			_receive_start_anyway(id)
		"chat":
			_receive_chat(id, str(message.get("text", "")))


func _send_to_members(message : Dictionary) -> void:
	for id : int in _session_members:
		if away_members.has(id):
			continue
		_to_member.rpc_id(id, message)


func push_state() -> void: #on the lobby: tells every member how things stand
	if not lobby.is_master:
		return
	_update_countdown()
	var state : Dictionary = {"type": "state", "host": host_id, "in_match": in_match, "ready": ready_members.keys(), "settings": lobby.match_settings,
			"code": join_code, "countdown": get_countdown(), "closes_in": get_closing_time(), "away": away_members.keys()}
	_send_to_members(state)
	changed.emit()


func _apply_state(state : Dictionary) -> void:
	host_id = int(state.get("host", 0))
	in_match = bool(state.get("in_match", false))
	join_code = str(state.get("code", ""))
	var countdown : float = float(state.get("countdown", -1.0))
	_countdown_end = 0 if countdown < 0.0 else Time.get_ticks_msec() + int(countdown * 1000.0)
	var closes_in : float = float(state.get("closes_in", -1.0))
	_closing_at = 0 if closes_in < 0.0 else Time.get_ticks_msec() + int(closes_in * 1000.0)
	away_members.clear()
	for id in state.get("away", []):
		away_members[id] = true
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
	elif _find_spot(message) != 0:
		_give_spot_back(_find_spot(message), id)
		return
	elif message.has("rejoin"):
		reason = "Lost connection"
	elif not is_creator:
		reason = closed_reason()
		if is_private and str(message.get("code", "")) != join_code:
			reason = "Lobby no longer exists" #(the same as for no lobby at all, so a private one doesn't show itself)
	if reason != "":
		refuse(id, reason)
		return
	_creator_arrived = _creator_arrived or is_creator
	_session_members[id] = true
	_player_ids[id] = str(message.get("player_id", "")).left(64)
	var data = message.get("member")
	var member : LobbyMember = Lobby.lobby_member_class.desirialize_from_dictionary(data if data is Dictionary else {})
	member.id = id
	member.name = lobby.get_unique_member_name(member.name)
	lobby.register_new_member(member)


func _receive_leave(id : int) -> void: #they close the connection themselves right after this, and that removes them
	_player_ids.erase(id) #(so their spot isn't held)
	await get_tree().create_timer(1.0).timeout
	if lobby.has_member_with_id(id):
		lobby.remove_member_by_id(id)


##Lobby: a member's connection is gone. Returns whether their spot is held, so they can come back to it; otherwise they are to be removed.
func hold_spot(id : int) -> bool:
	if in_match or _starting_anyway or _closing or _player_ids.get(id, "") == "" or (close_with_host and id == host_id):
		return false
	Main.output("Holding the spot of member " + str(id))
	away_members[id] = true
	ready_members.erase(id)
	get_tree().create_timer(Main.main.configuration.reconnect_time).timeout.connect(_on_hold_ended.bind(id))
	push_state()
	return true


func _on_hold_ended(id : int) -> void:
	if away_members.has(id):
		lobby.remove_member_by_id(id)


##The member whose spot this join message may take back, as the peer id they had, or 0. Somebody who says which one they were gets that one, also
##when this side hasn't noticed yet that the connection is gone.
func _find_spot(message : Dictionary) -> int:
	var player_id : String = str(message.get("player_id", ""))
	if player_id == "" or in_match or _starting_anyway or _closing:
		return 0
	var was : int = int(message.get("was", 0))
	if lobby.has_member_with_id(was) and _player_ids.get(was, "") == player_id:
		return was
	for id : int in away_members:
		if _player_ids[id] == player_id:
			return id
	return 0


func _give_spot_back(old_id : int, new_id : int) -> void:
	Main.output("Member %d is back as %d" % [old_id, new_id])
	_player_ids[new_id] = _player_ids[old_id]
	_session_members[new_id] = true
	for per_member : Dictionary in [_player_ids, _session_members, _last_chat, ready_members, away_members]:
		per_member.erase(old_id)
	if host_id == old_id:
		host_id = new_id
	lobby.change_member_id(old_id, new_id)
	push_state()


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


##Runs while more than half of the players other than the host are ready, and starts over whenever that stops being true.
func _update_countdown() -> void:
	var others : int = 0
	var ready_count : int = 0
	for member in lobby.members:
		if member.id != host_id:
			others += 1
			ready_count += int(is_member_ready(member.id))
	if in_match or ready_count * 2 <= others:
		_countdown_end = 0
		_countdown_timer.stop()
	elif _countdown_end == 0:
		_countdown_end = Time.get_ticks_msec() + int(Main.main.configuration.start_anyway_time * 1000.0)
		_countdown_timer.start(Main.main.configuration.start_anyway_time + 0.05) #(every member is told when it is over)


func _receive_start_anyway(id : int) -> void:
	if id != host_id or in_match or _starting_anyway or _closing or get_countdown() != 0.0:
		return
	_starting_anyway = true #nobody can join or get ready from here on
	var leaving : Array[int] = []
	for member in lobby.members:
		if member.id != host_id and not is_member_ready(member.id):
			leaving.append(member.id)
			if _session_members.has(member.id) and not away_members.has(member.id):
				_to_member.rpc_id(member.id, {"type": "sent_away", "reason": "The host started the match while you weren't ready"})
	for i in 10: #they leave by themselves once they have been told
		if not leaving.any(lobby.has_member_with_id):
			break
		await get_tree().create_timer(0.1).timeout
	for member_id : int in leaving:
		if lobby.has_member_with_id(member_id):
			lobby.remove_member_by_id(member_id)
	_starting_anyway = false
	if host_id == id and not in_match: #(the host may have left meanwhile)
		lobby.trigger_begin_game()
	else:
		push_state()


func _receive_chat(id : int, text : String) -> void:
	var member : LobbyMember = lobby.get_member_by_id(id) if lobby.has_member_with_id(id) else null
	text = text.strip_escapes().strip_edges().left(Main.main.configuration.max_chat_length)
	var now : int = Time.get_ticks_msec()
	if member == null or text == "" or now - _last_chat.get(id, -100000) < Main.main.configuration.chat_cooldown * 1000.0:
		return
	_last_chat[id] = now
	_send_to_members({"type": "chat", "name": member.name, "text": text})


func _receive_ready(id : int, ready_to_play : bool) -> void:
	if in_match or _starting_anyway or id == host_id or not _session_members.has(id):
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
	_player_ids.erase(member.id)
	away_members.erase(member.id)
	if close_with_host and member.id == host_id:
		close_for_host()
		return
	ready_members.erase(member.id)
	_update_host()
	push_state()


##LAN: the host has left, or its game has closed or crashed.
func close_for_host() -> void:
	_close_lobby("Host left the game")


##On the lobby, from the server: see LobbyManager.set_closing.
func set_closing(seconds : float) -> void:
	if seconds == 0.0 and not in_match and not _starting_anyway:
		_close_lobby("This lobby closed because no match was started")
		return
	_closing_at = 0 if seconds <= 0.0 else Time.get_ticks_msec() + int(seconds * 1000.0)
	push_state()


##Tells everyone why, and closes this lobby's process.
func _close_lobby(reason : String) -> void:
	if _closing:
		return
	_closing = true
	Main.output("Closing: " + reason)
	_send_to_members({"type": "sent_away", "reason": reason})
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


func reset() -> void: #on a client: no longer in a lobby
	_answer_timer.stop()
	host_id = 0
	in_match = false
	join_code = ""
	_countdown_end = 0
	_closing_at = 0
	away_members.clear()
	ready_members.clear()
	lobby.match_settings = {}
