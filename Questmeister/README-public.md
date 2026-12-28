# Questmeister

Questmeister helps you choose what to do next in WoW Forever (Interface 16001) and shows you the way there. It adds a Three Lanes panel with Pick Up, Questing and Turn In, ranks quests by how well they pay for the time they take, and draws a dotted route to the quest you pick.

Questmeister ships its own built-in quest database, road network and flight path data, so no other addon is needed.

## What it does

- **Three Lanes panel:** three columns, Pick Up, Questing and Turn In, grouped by zone. Click a zone header to open or close it. The zone you are in opens first. The Global tab ranks pickups from every zone with the same score. Click a quest to route there.
- **Quest ranking:** quests are scored by XP per minute, travel distance, how well they cluster with other quests nearby, chain follow-ups and leveling guide favor. Quests you cannot take, PvP quests and elite quests are hidden by default. Turn elites on or off with `/questmeister elites on` or `/questmeister elites off`.
- **Hunting goal:** rank for XP with `/questmeister goal xp`, or for reputation with `/questmeister goal rep [faction]`.
- **Lodestar:** a small panel under the minimap with the next few steps, each with a lane color and the distance.
- **Route guidance:** click a quest to see candidate routes on the world map, pick one, and follow the dotted path and the route bar. Routes use Questmeister's own road and flight path data. In the north of Elwynn Forest and the east of the capital, where the terrain has been read, routes do not send you straight over a cliff face.
- **Shift-click the world map:** with the world map open, Shift + left click on any spot routes you there, the same way a quest route does. `/questmeister nav mapclick off` turns this off and `on` turns it back on.
- **Quest details:** right-click a quest row, in any lane, to read its full text. Ctrl + Shift + left click opens the Suppress menu.
- **Guide me:** Shift + left click a quest to pick it. With a chat box open, Shift + left click links the quest in chat and does not pick. Pick several, then press Guide me. The picks go into the Trip Guide in proximity order from where you stand. Clear picks empties the list.
- **Suppress and Rescan:** suppress a quest to take it out of Pick Up and Questing for this character. The Rescan button in the Three Lanes header brings every suppressed quest back.
- **Panel size:** `/questmeister scale 0.75` (or 75) changes the size of Questmeister's panels, from 0.5 to 1.5. `/questmeister scale reset` goes back to normal.
- **Toggle hotkey:** a neon Q button sits next to Lodestar and shows or hides the quest lists. You can give it a hotkey: open the game options, go to the hotkey settings, and look under the Questmeister category for "Toggle Quests (Three Lanes)". No hotkey is set by default.

## What it does not do

- It does not automate play. It never walks, fights or loots for you, and it does not send keystrokes. Routes are dots and a bar for you to follow.
- It does not open the world map for you.
- The route data is Questmeister's own and is still rough in some zones. Where a road is missing, a route can be longer or odder than the way you know. Bug reports help.

## Requirements

- WoW Forever, Interface 16001.

## Install

1. Extract the Questmeister folder into `World of Warcraft\_forever_\Interface\AddOns`, so you have `...\AddOns\Questmeister\Questmeister.toc`.
2. At the character select screen, click AddOns and make sure Questmeister is ticked.
3. Fully exit the game and start it again. A plain `/reload` is not enough the first time, because a new key-assignment file has to be picked up.
4. Open the quest lists with the Q button next to Lodestar, or `/questmeister quests`.

## Using Questmeister with Twinmap

Twinmap does not add the Questmeister panel by itself. In the Twinmap app, open Edit layout, then Add panel, then From your addons, then Questmeister. Add Guide and Next stop as well. Guide shows the Trip Guide. Next stop is Twinmap's own route panel.

The Questmeister panel follows the game. Next step is the same lead step as the in-game tracker. Turn In and Questing list the same quests as the game lanes. The Zones and Global tabs set Pick Up, and the All zones box follows that tab. An active trip shows in the Trip figure. Twinmap's own Next stop plate stays Twinmap's route, and Questmeister does not fill it.

## Commands

- `/questmeister quests` or `/qm quests`: open Three Lanes
- `/qmt`: show or hide Three Lanes
- `/questmeister toggle`: show or hide the quest lists
- `/questmeister elites on|off`: show or hide elite quests
- `/questmeister goal xp` or `/questmeister goal rep [faction]`: choose what Zone Feed ranks for
- `/questmeister scale [0.5 to 1.5]` or `scale reset`: change the panel size
- `/questmeister nav mapclick on|off`: turn shift-click routing on the world map on or off (on by default)
- `/questmeister` on its own (and `/qm` on its own): list every command in chat

## Credits

- Author: Ed Draper
