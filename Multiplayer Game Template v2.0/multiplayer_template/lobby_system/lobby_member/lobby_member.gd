class_name LobbyMember

#class for holding the data of one member of a lobby and all the data needed for loading that player in the game
#each game will probably need to extend this class to add the custom player data
#this class is not intended to hold data that would change over the course of a game such as health etc 

const MAX_NAME_LENGTH : int = 20 #the name fields allow this many characters, and the master lobby cuts longer names (a numbered duplicate, "Name 2", can go past it)
const DEFAULT_NAME : String = "Player" #what a blank name becomes

var name : String = "Player name"
var id : int = 0
var version : String

func serialize_to_dictionary() -> Dictionary:
	return {"name" : name, "id": id, "version": version}
	
	
static func desirialize_from_dictionary(dict : Dictionary) -> LobbyMember: #effectively a constructor for this class
	var member : LobbyMember = LobbyMember.new()
	if dict.has("name"):
		member.name = dict["name"]
	if dict.has("id"):
		member.id = dict["id"]
	if dict.has("version"):
		member.version = dict["version"]
	return member
