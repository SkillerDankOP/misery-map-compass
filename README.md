# Map and Compass
A live mini-map and a compass bar, so you always know where home is.

## Features
- **Mini-map**: a live top-down view of the area around you. Indoors it drops the ceiling and shows the room's floor plan; outdoors it shows terrain, roofs and trees from above. It rotates with your view, or stays north-up if you prefer.
- **Compass**: a heading strip at the top of the screen in the game's own style, with markers and distances. Markers behind you stick to the nearest end, so you know which way to turn.
- **Base**: containers you named or gave a role in [Storage Overhaul: Sort, Deposit, Base Overview](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015855) mark your base automatically.
- **Your marks**: mark up to 9 spots with a key of your choice or a button on the Mods page, and clear them again.
- **Last death**: where you last died, so you can get your gear back.
- Size, range, refresh rate and every part can be changed or switched off.

## Requirements
- [MISERY Mod Hub](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015797): subscribe and run its installer once. Settings are under Settings, then Mods.
- [Storage Overhaul: Sort, Deposit, Base Overview](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015855) is optional; without it there is no automatic base marker.

## Notes
- The mini-map is drawn unlit so it stays readable at night. It never shows people or creatures.
- Marks are saved per save slot in %LOCALAPPDATA%\MISERY\Saved\MiseryMods.MiseryMap.marks-<slot>.txt
- The mini-map renders the scene a few times a second; lower the refresh rate on slower PCs.
- For modders: other Hub mods can put their own markers on the compass and mini-map; see the [modding guide](https://github.com/SkillerDankOP/misery-mod-hub/blob/main/docs/modding.md).
- Tested in single-player. Co-op is untested.

## Source and issues
[github.com/SkillerDankOP/misery-map-compass](https://github.com/SkillerDankOP/misery-map-compass)

## Steam Workshop
[Map and Compass: Mini-map, Waypoints, Base](https://steamcommunity.com/sharedfiles/filedetails/?id=3847362725)
