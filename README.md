This a template for a multiplayer lobby system and a LAN server browser in the Godot game engine. <br>
It is still a work in progress.<br><br><br>
General Structure:

Main is main scene <br>
Main opens the initial mode<br>
The mode loads the nodes necessary for that mode<br>
<br>
Menus:<br>
    The game opens the new menu (menu/new_menu), which follows menu-design.md and is being built in stages. Turn use_new_menu off in the configuration to open the old one (menu_scene) <br>
    Menu and lobby limits and timers are in the configuration, under Lobby > Limits and Timers <br>
    Match settings: make a scene whose root extends MatchSettingsPanel and set it as match_settings_scene in the configuration. The game reads lobby.match_settings. demo_games/demo_match_settings is an example (the background color) <br>
    In a match, Main.mode.quit_match() takes out only this player; lobby.trigger_request_end_game() ends it for everyone (host only) <br>
    What the new menu adds to the network is in LobbySession (on the lobby: joining, host, ready, chat) and LobbyService (on the dedicated server: creating, codes, the queue, closing idle lobbies). A lobby recognizes a returning player by PlayerId, saved in user://player_id.cfg. The dedicated server has to run this version for the new menu's online screen to work <br>
<br>
Single Player (old menu; the new menu uses single_player_autoplay in the configuration instead of auto_start):<br>
    The start menu (menu/start_menu) offers Single Player and Multiplayer. Multiplayer opens the configuration's multiplayer_menu_scene; leave it unset to only offer Single Player <br>
    SinglePlayerMode runs the lobby, the game manager and the game in one process, with no server or connection. The local player is the lobby's only member <br>
    auto_start on the SinglePlayerMenu node: on, Single Player starts the game at once; off, it opens a page with Start and Back <br>
    A game can check lobby.single_player, or lobby.has_local_player() (false only on a lobby process, which nobody plays on) <br>
    --mode single_player starts straight into the game <br>
<br>
Connection Sequence:<br>
    Dedicated server opens:<br>
        Has a node in charge of managing all lobbies: LobbyManager<br>
        Has a matchmaker which has access each of the lobbys data <br>
        Dedicated server launches lobbies <br>
    Lobby: (Each lobby is a separate process) <br>
        Each lobby has a LobbyManager node which connects to the master Lobby Manager on the dedicated server <br> 
        Has a Lobby node which controls the actual lobby <br>
    Client: <br>
        Clients connect first to dedicated server <br>
        They have a matchmaker which connects to the matchmaker on the dedicated server <br>
        Through the matchmaker they select a lobby to join <br>
        They disconnect from the dedicated server and connect to the lobby (The lobby may reject them) <br>
        They have a lobby node that communicates with the lobby node on the lobby <br>       
<br>
Then the lobby starts the game, telling every client connected to it to load the game 
        
