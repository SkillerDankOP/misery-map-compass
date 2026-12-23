![](media/banner-b2e8fd4710.png)
![](media/badges-en-4a759f35d0.png)

A map you fill in as you explore, a mini-map and a compass bar, so you always know where home, loot and the way out are.

> **Still in active development.** These mods are new, so bugs can slip through. If something breaks, a comment saying what happened (with your UE4SS.log, see the [troubleshooting guide](https://github.com/SkillerDankOP/misery-mod-hub/blob/main/docs/troubleshooting.md)) helps most. Replies can take a little while, thanks for your patience.

## Features
- **Large map**: press M (or your own key). Zoom with the wheel, drag to move, click to set a waypoint and click it again to remove it. A legend explains the marker colours. M or Esc closes it; the game keeps running.
- **Fog of war (experimental, off by default)**: switch it on and the map fills in along your line of sight, so walls and hills hide what lies behind them. Each save remembers what you have seen, even while it is off; areas the game rebuilds on load get their fog back when they change.
- **Floor plans**: under a roof the map shows the floor you are on, so bunkers and houses read as rooms instead of roofs.
- **Mini-map**: the same map in a corner, turning with your view or staying north-up.
- **Compass**: a heading strip in the game's own style, with waypoints, your base, the nearest exit and your last death, with distances. A tick on the strip shows each one's exact direction, and close labels stack instead of overlapping. Optionally it only shows while you hold up the game's compass.
![](media/compass.gif)
- **Loot markers**: containers you opened show whether they still hold items or are empty; unopened containers and bodies show faintly once you have seen the spot. Searched ones can be hidden, either once they are empty or all of them.
- **Places**: traders, wells, workbenches and cars, and the nearest exit of the area you are in.
- **Optional**: people and animals nearby, anomalies and radiation you have seen, and artifacts, either once your detector finds them or all of them. All are off by default.
- **Base**: containers you named or gave a role in [Storage Overhaul: Sort, Deposit, Base Overview](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015855) mark your base automatically.
- Every part can be changed or switched off on the Mods page.

## Requirements
- [MISERY Mod Hub](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015797): subscribe and run its installer once. Settings are under Settings, then Mods.
- [Storage Overhaul: Sort, Deposit, Base Overview](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015855) is optional; without it there is no automatic base marker.

## Notes
- The map is drawn unlit so it stays readable at night.
- Each area is captured once and then reused, so the mini-map costs almost nothing per frame.
- Waypoints, opened containers and explored areas are saved per save slot in files named MiseryMods.MiseryMap.* in %LOCALAPPDATA%\MISERY\Saved
- For modders: other Hub mods can put their own markers on the map and compass; see the [modding guide](https://github.com/SkillerDankOP/misery-mod-hub/blob/main/docs/modding.md).
- Tested in single-player. Co-op is untested.

## More Hub mods
- [Storage Overhaul: Sort, Deposit, Base Overview](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015855)
- [UI Scale and Fonts](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015899)
- [Placement Grid](https://steamcommunity.com/sharedfiles/filedetails/?id=3847015938)
- [Survival Info: Base Board, Alerts, Crops, Fuel](https://steamcommunity.com/sharedfiles/filedetails/?id=3847287835)
- [Chronicle: Run Journal and Survival Stats](https://steamcommunity.com/sharedfiles/filedetails/?id=3847981590)
- [Dev Tools: Inspector, Lua Console and Teleport for Modders](https://steamcommunity.com/sharedfiles/filedetails/?id=3853765158)
- [Quick Use Wheel: Food, Drinks and Meds on a Key](https://steamcommunity.com/sharedfiles/filedetails/?id=3853765178)
- [Survival Tuning: Needs Drain, Stack Size and Weapon Sway Sliders](https://steamcommunity.com/sharedfiles/filedetails/?id=3853765196)
- [Zone Director: Distress Signals, Hunting Packs, Storm Fronts and Guarded Stashes](https://steamcommunity.com/sharedfiles/filedetails/?id=3853765212)
- [Ambience: Horror Sounds for Night, Storms, Bunkers and Emissions](https://steamcommunity.com/sharedfiles/filedetails/?id=3861469394)

## Source and issues
[github.com/SkillerDankOP/misery-map-compass](https://github.com/SkillerDankOP/misery-map-compass)

## Steam Workshop
[Map and Compass: Large Map, Mini-map, Markers](https://steamcommunity.com/sharedfiles/filedetails/?id=3847362725)

## Nexus Mods
[Map and Compass: Large Map, Mini-map, Markers](https://www.nexusmods.com/misery/mods/97)
