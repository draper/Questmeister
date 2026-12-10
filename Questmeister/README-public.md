# Questmeister 0.2.7.7

Questmeister helps you choose what to do next in WoW Forever (Interface 16001) and shows you the way there. It adds a Three Lanes panel with Pick Up, Questing and Turn In, ranks quests by how well they pay for the time they take, and draws a dotted route to the quest you pick.

**You need Questie to use it.** Questmeister reads Questie's quest data; it does not ship its own.

## New in 0.2.7.7

- **Panel size:** `/questmeister scale 0.75` (or `/qm scale 75`) makes Lodestar, Three Lanes and the other Questmeister panels smaller, or larger with a number above 1. Any value from 0.5 to 1.5 works (50 to 150 also works, as a percent). `/questmeister scale` shows the current size and `/questmeister scale reset` goes back to 1.0. The number is saved on the computer you set it on, so a laptop and a desktop can each keep their own size.

## What it does

- **Three Lanes panel:** three columns, Pick Up, Questing and Turn In, grouped by zone. Click a zone header to open or close it. Click a quest to route there. Shift-click any quest, in any lane, to read its full text.
- **Zone Feed:** a short list of the best quests to take, ranked by XP per minute, travel distance, zone proximity and how well quests cluster together.
- **Lodestar:** a small panel under the minimap with the next few steps, each with a lane colour and the distance.
- **Route guidance:** Questmeister plans and guides its own routes over its own road data, drawn as dots on the world map, with a route bar that counts down the yards. In the north of Elwynn Forest and the east of the capital, where the terrain has been read, routes do not send you straight over a cliff face; elsewhere routes are as before.
- **Shift-click the world map:** with the world map open, Shift + left click on any spot routes you there, the same way a quest route does. `/questmeister nav mapclick off` turns this off and `on` turns it back on.
- **Quest text:** Shift + left click on a quest row anywhere in Questmeister (Three Lanes, the pick list, the quest log panel or Lodestar) shows its full quest text.
- **Suppress and Rescan:** right-click a quest row to suppress it (take it out of Pick Up and Questing for this character). The Rescan button in the Three Lanes header brings every suppressed quest back.
- **About screen:** click the "Questmeister" title at the top of the Three Lanes panel, or type `/questmeister about`. It shows the version, credits and whether Questie is detected. Esc or the X closes it.
- **Toggle hotkey:** a neon Q button sits next to Lodestar and shows or hides the quest lists. You can give it a hotkey: open the game options, go to the hotkey settings, and look under the Questmeister category for "Toggle Quests (Three Lanes)". No hotkey is set by default.

## What it does not do

- It does not replace Questie. It builds on Questie's data.
- It does not automate play. It never walks, fights or loots for you, and it does not send keystrokes. Routes are dots and a bar for you to follow.
- It does not open the world map for you.
- The route data is Questmeister's own and is still rough in some zones. Where a road is missing, a route can be longer or odder than the way you know. Bug reports help.

## Requirements

- WoW Forever, Interface 16001.
- **Questie**, plus its **QuestieDB** data addon. Both are separate addons and both are needed.
- Shortest Path Forever is optional. Questmeister does its own routing.

Questmeister lists Questie as an optional dependency on purpose. If it were a hard dependency, the game would not load Questmeister at all when Questie is missing, and Questmeister could not tell you why. Instead it loads and, once per session, says in chat that Questie is off and what to turn on.

## Install

1. Get Questie and QuestieDB from CurseForge, if you do not have them.
2. Extract the Questmeister folder into `World of Warcraft\_forever_\Interface\AddOns`, so you have `...\AddOns\Questmeister\Questmeister.toc`. Do the same for Questie and QuestieDB.
3. At the character select screen, click AddOns and make sure Questmeister, Questie and QuestieDB are all ticked.
4. Fully exit the game and start it again. A plain `/reload` is not enough the first time, because a new key-assignment file has to be picked up.
5. Open the quest lists with the Q button next to Lodestar, or `/questmeister quests`.

## Commands

- `/questmeister quests` or `/qm quests`: open Three Lanes
- `/questmeister about` or `/qm about`: open the About screen
- `/questmeister toggle`: show or hide the quest lists
- `/questmeister scale 0.75`: make the Questmeister panels smaller or larger (0.5 to 1.5, or 50 to 150 percent); `scale reset` goes back to 1.0
- `/questmeister nav mapclick on|off`: turn shift-click routing on the world map on or off (on by default)
- `/questmeister nav mapclick`: show whether map shift-click is hooked up; add `test` to route to the middle of the open map
- `/questmeister` on its own (and `/qm` on its own): list every command in chat

## Credits

- Author Ed Draper
- Description copy by Thomas
- Upload images by Robin
- Engineering by Dexter and Mallory
