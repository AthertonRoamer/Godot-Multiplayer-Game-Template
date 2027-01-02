class_name Mode #this class handles the initializations and deinitializations of a mode of the project

var id : String = "none"
var is_open : bool = false

var tag_list : Array[String] = [] #analagous to groups

func open() -> void:
	is_open = true #loads necessary resources but does not activate them	
	
	
func close() -> void:
	#unloads mode specific resources
	is_open = false
	if Main.main.mode == self:
		Main.main.mode = null


##The player's Quit button in a match: takes this player out of it. Everyone else plays on (the host ends the match for everyone with
##lobby.trigger_request_end_game() instead).
func quit_match() -> void:
	if has_method("leave_lobby"):
		call("leave_lobby")


##Adds one of this mode's nodes to Main under the name it already has. RPCs find their node by its path, so a mode's networked nodes (Lobby,
##Matchmaker, LobbyManager...) must be called the same on every peer. If the name was taken, Godot would have renamed it ("Matchmaker2") and its
##RPCs would silently go nowhere, so that is warned about.
func add_node(node : Node) -> Node:
	var wanted_name : String = node.name
	Main.main.add_child(node, true)
	if wanted_name != "" and node.name != wanted_name:
		push_warning("%s was added as %s because a node with that name is still in the tree, so its RPCs won't reach it. Free the old one with free_node()." \
				% [wanted_name, node.name])
	return node


##Frees one of this mode's nodes, taking it out of the tree at once (queue_free alone keeps it there until the end of the frame). A mode opened
##straight after this one, in the same frame, can then add its own node under the same name.
func free_node(node : Node) -> void:
	if not is_instance_valid(node):
		return
	if node.get_parent() != null:
		node.get_parent().remove_child(node)
	node.queue_free()
