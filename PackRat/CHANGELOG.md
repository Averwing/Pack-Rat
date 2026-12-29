# Pack Rat - Changelog

## Pack Rat v1.2.2

### New

- /waypoint: put your own spot on the world map and minimap, and the arrow and map path lead you there, with flights, boats, zeppelins and the tower climb. Type /waypoint 61.4 22.4, add a zone or a name (/waypoint Tirisfal Glades 61.4 22.4 Cage), or a map number (/waypoint #1420 61.4 22.4). /waypoint list, go 2, remove 2 and clear manage them. When you reach one, it's removed and the arrow moves on to the closest one left. Waypoints are saved per character.
- Shared with Long Overdue: with both installed there's one /waypoint, one list and one set of pins. Waypoints you saved in Long Overdue move over to Pack Rat on your next login.

## Pack Rat v1.2.1

### New

- Trinkets, rings, necks and cloaks with no stats, only a Use or Equip effect, are now compared with what you wear: which ones it would replace, its effect next to yours, and a note that the pick is yours. They used to say only "No upgrade that I can see".
- When the pick is yours and there's no auction price, the tooltip also says what a vendor pays if you pass on it.
- Gear that isn't bound now names your other characters on this realm and side who could wear it. It skips anyone 5 or more levels short of it, or 5 levels past it. Turn it off in Options.

## Pack Rat v1.2.0

### New

- When a reputation hand-in is out of reach (your standing is too low, a quest comes first, or you don't have enough items), the tooltip now lists other quests for that faction you can do right now, with who gives them and where. Where none are open, it suggests where to grind that reputation.

### Changed

- Gear with no known auction price now gets a clear next step: check the auction house first, what a vendor pays if it doesn't sell, and how to get its price (an Auctionator scan, or opening the auction house so Stash can check).
- The advice after disenchanting is plainer: "sell it, and buy the materials later" in place of "take the money".

## Pack Rat v1.1.9

### Fixed

- Fixed an error at login and while moving around, caused by the new zeppelin tower guide not finding where the docks are. Tower guidance now works as described in 1.1.8.

## Pack Rat v1.1.8

### New

- Pack Rat's lines on item tooltips now sit on their own tinted panel, so they stand out from the game's text.
- The comparison tooltip for the item you have equipped shows Pack Rat's details too.
- Zeppelin towers: the arrow no longer points into the foot of the tower. Pack Rat learns the way up when you ride a zeppelin, leads you along it, says which side your zeppelin leaves from, and tells you when to wait. The map path walks the way up and down too. Ways up are shared with other Pack Rat and Long Overdue players, and both add-ons read each other's.
- Loot roll bars now say what to do at a glance: Need on an upgrade (with how much stronger it makes you), Your call on a trade-off, Off-spec, Need for later, or Greed with what a vendor pays. Hover the icon for the full reasons.
- Fuller gear advice: which item it would replace, how much stronger or weaker you'd be overall, why each stat helps your spec, what you'd lose, and the special effects of both items written out.
- A warning when you run low on potions, food or other supplies you keep a stock of. It says where to get more: your bank, a character of yours who can make it, or the auction house. Characters' recipes are learned when you open their profession window. Turn it off in Options.
- Gear you don't own yet, like loot in a dungeon guide or another addon's loot list, now says whether it's an upgrade for you and why, or what you'd lose by wearing it.

### Fixed

- No more error when looting in dungeons, where the game hides some target info. Loot is still recorded, using the saved NPC name instead.
- The same kind of error no longer appears when talking to vendors or quest givers in those places.
- Tags like REP and USE now always sit in the bottom-left corner of a slot, even on stacks of 100 or more. The stack number shrinks a little on those so the two don't overlap.

## Pack Rat v1.1.7

### New

- A short chat message when new item data arrives from another player. It gathers several into one, and speaks at most every 10 minutes. Turn it off in Options, under Routes.
- Best gear updates itself with that data, and puts each item under its proper category: quest rewards with Quests, sellers' items with Vendors, and finds inside dungeons or raids with those.

### Fixed

- The arrow no longer sends you back to a flight path for a small gain. A flight is suggested only when it is clearly quicker than walking, and the arrow doesn't flip back and forth.
- A flight master behind you counts the walk back against the flight.
- If you walk on past the suggested flight master towards where you're going, Pack Rat stops suggesting flights there. Opening a flight map resets this.
- The arrow and path no longer drop out for a moment when you cross into another zone.
