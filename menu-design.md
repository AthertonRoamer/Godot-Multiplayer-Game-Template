# Multiplayer template menu design

Jan 1, 2027 · @Micah

## Screen tree

Play leads to three modes, and all three end in the same lobby screen.

```
Main menu
├── Play
│   ├── Online (connects to the default server)
│   │   ├── On the default server: "Connected to server"
│   │   ├── On a custom server: server address
│   │   ├── If it can't connect: "Failed to connect" + Retry
│   │   ├── If versions differ: version mismatch message
│   │   ├── Player name box
│   │   ├── Create Lobby (shows free lobby slots)
│   │   │   ├── Popup: lobby name, max players, public/private → Lobby (as host)
│   │   │   └── If no slots are free: Queue to Create Lobby → popup opens when it's your turn
│   │   ├── Join by Code → Lobby (as player)
│   │   ├── Lobby List (public lobbies, scrolls, auto-refreshes) + Refresh button
│   │   │   └── Join → Lobby (as player)
│   │   ├── Change Server (always on screen)
│   │   │   └── Popup
│   │   │       ├── Custom IP field + Connect → Online screen, now on that server
│   │   │       └── Return to Default (only if on a custom server) → Online screen, now on the default server
│   │   └── Back → Play
│   ├── LAN
│   │   ├── Player name box
│   │   ├── Host → Lobby (as host)
│   │   ├── Games found on this network
│   │   │   └── Join → Lobby (as player)
│   │   ├── Join by IP → Lobby (as player)
│   │   └── Back → Play
│   ├── Single Player → Lobby (just you)
│   │   └── Autoplay on: skips straight to Match
│   └── Back → Main menu
├── Settings (blank for now)
│   └── Back → Main menu
├── Credits
│   └── Back → Main menu
└── Quit

Lobby
├── Player list (everyone in the lobby, with ready marks)
├── Chat
├── Auto-close warning (online only, last 5 minutes, only if people are queued)
├── Join code + copy button (online only)
├── Ready (players)
├── Leave Lobby → back to the screen you came from
├── Lost connection → Reconnecting screen
│   ├── Reconnected → same Lobby
│   └── Failed or canceled → Online or LAN, with a "Lost connection" message
├── Match settings (host only)
├── Start Game (host only, once everyone is ready) → Match
└── Start Anyway (host only, after a 30-second countdown) → Match, without unready players

Match
├── Match ends → same Lobby, ready marks cleared
├── Quit match → Online or LAN
├── Lost connection → Online or LAN, with a "Lost connection" message
└── Single player, match ends or quit
    ├── Autoplay off → single player setup screen
    └── Autoplay on → Main menu
```

## Screen details

### Main menu

- Four buttons: Play, Settings, Credits, Quit.
- No player name box here, to keep the screen clean.
- Settings opens a blank screen for now.

### Play

- Three buttons: Online, LAN, Single Player.

### Online

- The player name box sits at the top, so the name is set before creating or joining.
- Create Lobby shows how many lobbies the server has free, such as “3 of 10 slots free”. At zero, the button changes to Queue to Create Lobby.
- Create Lobby opens a popup with lobby name, max players and a public/private toggle.
- While you’re in the queue, the button shows your place in line, such as “2nd in line”, and a Leave Queue button appears.
- When a lobby closes, the first person in line gets the slot and the Create Lobby popup opens for them. They have 30 seconds to create it before the slot passes to the next person.
- Join by Code sits above the lobby list. It is how players get into private lobbies.
- Lobby List shows public lobbies only, in a scroll container so the rest of the screen stays put. Each row has a status, Waiting or In Match, and a Join button.
- In the list, Join is greyed out while a lobby is full or in a match. Joinable lobbies sort to the top, and full lobbies go at the bottom.
- The list refreshes by itself every few seconds, and there’s a Refresh button too. Refreshing keeps the player’s scroll position.
- If a join fails, by list or by code, a message says why: “Lobby is full”, “Match already started” or “Lobby no longer exists”.
- A Change Server button sits below the lobby list and is always on screen. It opens a popup with a field to enter a custom IP. If you’re already on a custom server, the popup also has a Return to Default button. The lobby list, free slots and join codes always come from the server you’re on.

### Server connection and version check

- On the default server, the screen just says “Connected to server”.
- On a custom server, the screen shows that server’s address instead.

* Opening the Online screen connects to the default server.
* If the connection fails, the screen says “Failed to connect” and shows a Retry button. Retry only appears after a failed connection.
* If the game’s version doesn’t match the server’s, a message says so and shows both versions, such as “You have 1.2, the server needs 1.3”.
* Create Lobby, Join by Code and the lobby list are unavailable until the game is connected on a matching version. Change Server still works, so players can reach another server.

### LAN

- The player name box sits at the top, set before hosting or joining.
- Host is at the top, with a live list of games found on the network below it. Each game has a Join button.
- Join by IP is the fallback for when LAN discovery doesn’t find a game.
- Joining a LAN game runs the same version check, against the host’s version. A mismatch shows the same message.

### Lobby

One shared screen for every mode. The host sees extra controls on it.

| Element | Host | Other players |
| --- | --- | --- |
| Player list and chat | Yes | Yes |
| Ready button | No | Yes |
| Start Game | Yes | No |
| Change match settings | Yes | No |
| Leave Lobby | Yes | Yes |

- The player list shows everyone in the lobby, with a ready mark next to each player who is ready. The chat is open to everyone in the lobby.
- An online lobby shows its join code with a copy button beside it.
- Start Game stays greyed out until every other player is ready. The lobby chat lets people nudge anyone who isn’t.
- Once more than half of the other players are ready, a 30-second countdown starts. It stops and resets if that’s no longer true.
- Players who aren’t ready see the countdown: “The host can start the game anyway in 30 seconds. If you’re not ready, you will be kicked from the lobby.”
- At zero, the host gets a Start Anyway button. Pressing it removes everyone who isn’t ready and starts the match. Nobody is removed until the host presses it.
- If an online lobby is going to auto-close because people are in the lobby queue, everyone in it sees a live countdown for the last 5 minutes: “Players are waiting for a lobby. This one will close in 5:00 unless a match starts.”
- Leave Lobby is centered at the bottom, underneath the other buttons. It takes you back to the screen you came from: Online, LAN, or the main menu for single player. If the host leaves, the host rules below apply.

### Single Player

- Uses the lobby screen with only you in it, so the match settings panel is built once for all three modes.
- An autoplay setting presses Start automatically. It is on for now, so Single Player goes straight into the game.
- No player name is asked for.

## Rules behind the screens

- **Online host:** online play runs on a server, so the host is just the player who created the lobby.
- **Host leaves online:** hosting passes to another player, and the host controls appear for them. The simplest rule is whoever joined next.
- **Host leaves on LAN:** the lobby closes, because the host’s machine is the server. Everyone goes back to the LAN screen and sees “Host left the game”.
- **Lobby limit:** each server can hold a limited number of lobbies.
- **Lobby queue:** the server keeps the line, first come, first served. A freed slot is held for the person at the front, so nobody can skip ahead. Joining a lobby, changing servers, leaving the Online screen or disconnecting takes you out of the queue.
- **Closing unused lobbies:** the server closes an online lobby as soon as it’s empty. It also closes a lobby that has gone 10 minutes without a match, but only if someone is in the lobby queue. The 10 minutes start when the lobby is created and start over each time a match ends. Players always get the full 5-minute warning first, even if the lobby was already idle for longer when the queue formed. If the queue empties, the warning goes away. Only as many lobbies close as there are people waiting, longest idle first. When time runs out, everyone goes back to the Online screen and sees “This lobby closed because no match was started”.
- **In a match:** nobody can join a lobby while its match is running.
- **Name limits:** player names can be up to 16 characters and lobby names up to 24, checked on the server as well as in the text box.
- **Web single player:** runs without taking up a lobby on the server.
- **Back buttons:** Play, Settings and Credits go back to the main menu. Online and LAN go back to Play. The lobby uses Leave Lobby instead. Back is centered underneath all the other buttons, not in a corner.
- **Browser builds:** the Quit and LAN buttons are hidden.
- **Default name:** the player name box starts as “Player”.
- **Repeated names:** if a name is already taken in the lobby, the new player gets a number added, such as “Player 2”, then “Player 3”.
- **Starting a match:** every player has to be ready before the host can press Start Game, unless the 30-second countdown has run out and the host presses Start Anyway.
- **After a match:** everyone goes back to the same lobby with their ready marks cleared, and the lobby shows as Waiting in the list again. In single player, it depends on autoplay: off goes back to the setup screen, and on goes to the main menu, so the match doesn’t restart itself.
- **Quitting a match:** quitting an online match goes to the Online screen, a LAN match to the LAN screen, and single player to the same place as when a match ends. If the host quits, the host rules above apply: online passes hosting on and the match continues, while LAN ends the match and sends everyone to the LAN screen with a “Host left the game” message.
- **Losing connection in a lobby:** the player sees a “Reconnecting...” screen with a Cancel button, and the game tries for 30 seconds. Their spot is held during that time, including the host role, and the lobby doesn’t count as empty. If it works, they land back in the same lobby. If not, they go to the Online or LAN screen with a “Lost connection” message.
- **Losing connection in a match:** for now there is no reconnecting. The player goes straight to the Online or LAN screen, whichever they came from, with a “Lost connection” message.
- **No kicking:** the host can’t pick a player to remove. The only removal is unready players when the host presses Start Anyway. To get away from someone, players create a new private lobby.

## Needs to be implemented

Implement everything in this doc. Use the existing template where possible, and build whatever is missing. These parts are known to be missing, but there may be others:

- **Lobby chat:** the chat on the lobby screen.
- **Private lobbies with game codes:** the public/private toggle, the code shown in the lobby, and Join by Code.
- **Start Anyway:** the countdown, the button, and removing unready players from the lobby.
- **Lobby queue:** the line on the server, the place-in-line display, and holding a freed slot for the next person.
- **Closing unused lobbies:** closing empty lobbies right away, closing idle ones after 10 minutes only when people are in the queue, and the 5-minute warning.
- **Reconnecting to a lobby:** the Reconnecting screen, holding the player’s spot, and recognizing them when they return. Use an ID saved with the player’s game, because Godot’s network peer ID changes on every reconnect.

## Still to confirm

- [ ] Lobby state: confirm it is synced to every player, since handing over the host depends on it.
