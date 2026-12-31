# Ghost Vehicles

Use these 12 invisible vehicles in Transport Fever 3. Add power or capacity without making a train or tram longer. This mod is based on my Ghost ~~Train~~ Vehicles TpF2 mod.

All vehicles are available in every year. They have zero length and produce no noise or pollution. Passengers get maximum comfort.

## Choose a vehicle

| Vehicle | Load | Power and traction, or thrust | Empty mass |
| --- | --- | --- | --- |
| Locomotive | None | 500 kW / 5 kN | 1 t |
| Locomotive (High Power) | None | 2500 kW / 5 kN | 1 t |
| Locomotive (High Traction) | None | 500 kW / 250 kN | 1 t |
| Wagon | Passengers or freight | Unpowered | 1 t |
| Bus | Passengers | 500 kW / 150 kN | 1 t |
| Truck | Freight | 500 kW / 150 kN | 1 t |
| Tram | Passengers or freight | 500 kW / 50 kN | 1 t |
| Tram locomotive | None | 500 kW / 50 kN | 1 t |
| Tram wagon | Passengers or freight | Unpowered | 1 t |
| Ship | Passengers or freight | 500 kW | 0.1 t |
| Plane | Passengers or freight | 30 kN | 5.72 t |
| Helicopter | Passengers or freight | 30 kN | 1.34 t |

- Select a rail locomotive variant in the depot. Trains and trams can reverse. Both run with or without electrification. Trams can use streets with tram rails and separate tram tracks.
- Use small piers for ships, small airfields for planes and helipads for helicopters.
- Each vehicle that carries a load has one compartment. It carries one cargo type at a time. The cargo classes are `PASSENGERS` and `UNIVERSAL`. Add modded freight to `UNIVERSAL`.

## Change the settings

**Reload the save after you change a setting.** Old saves use the defaults for missing settings.

**Capacity** has a separate slider for each of the eight vehicle types that carry a load. Select 1 or a multiple of 5 up to 300. The default is 50. The tram and tram wagon have separate sliders. Saves from before revision 6 reset the old capacity sliders to 50.

**Fast loading** is off by default. Vehicles load at the speed of a modern freight wagon. Turn it on to load and unload almost instantly. Station limits and wait times still apply.

### Economy

| Profile | Purchase | Upkeep |
| --- | --- | --- |
| Auto (default) | Game calculation | Game calculation |
| Free | Free | Free |
| Free upkeep | Game calculation | Free |
| Free purchase | Free | Game calculation |
| Original | Fixed price | Fixed upkeep |

The game applies separate difficulty multipliers to automatic purchase costs and upkeep. With Free purchase or Free upkeep, the other cost still follows the difficulty settings.

Original keeps both costs fixed at every difficulty. All three rail locomotives use the same fixed costs. The tram locomotive and wagon use the original tram costs.

### Speed limits in km/h

| Profile | Rail locomotives | Road | Powered trams | Ship | Plane | Helicopter | Rail wagon | Tram wagon |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Original (default) | 999 | 999 | 999 | 999 | 999 | 999 | 999 | 999 |
| Standard | 160 | 80 | 60 | 40 | 800 | 250 | 999 | 999 |
| Slow | 80 | 40 | 30 | 20 | 400 | 125 | 999 | 999 |
| Fast | 320 | 160 | 120 | 80 | 999 | 500 | 999 | 999 |
| Standard + wagon | 160 | 80 | 60 | 40 | 800 | 250 | 160 | 60 |

Standard + wagon reduces the automatic cost of both wagons. It can also slow a train or tram that includes a ghost wagon. Actual speed depends on the route and vehicle physics.

## Development

Use Python 3, Lua 5.3 and an installed copy of Transport Fever 3. Keep the shared `../tools` and `../_logging` directories beside this project. The checker and Teal configuration use the default Linux Steam library. Set `TF3_GAME_DIR` for another location. The checker also accepts `--game-dir PATH`.

Run the offline checks from the project root.

```sh
python3 tools/check.py
python3 -m unittest discover -s tests
```

After you change the Teal source, run `python3 tools/check.py --build`. This tests the generated script before it updates `content/mod.script.lua` and the parameters in `mod.json`. A normal check rejects stale files.

### Source files

- `content/ghost_vehicles/vehicles.tl` defines the catalogue and builds the 12 models. The `.mdl` files load it directly. Keep the original locomotive and wagon paths for existing saves.
- `ghost_vehicles_def.d.tl` defines the model file types. The game’s repository type omits geometry. Use explicit resource namespaces for imports. Use `::/` for game helpers.
- `content/ghost_vehicles/settings.tl` defines the profiles, controls and defaults. The manifest counts choices from zero. The game passes choices from one. Each displayed passenger or freight unit uses four internal units.
- `src/mod.script.tl` applies settings to this mod’s models. The load modifier clears native emission minimums and wear penalties. It calls `model_metadata_util.addCostMetadata` for automatic costs after setting speed and capacity. The post-load hook checks all models before it writes any changes. It reads back each changed model to verify the update.
- Set `DEBUG_LOGGING_ENABLED` in `content/ghost_vehicles/logging_config.tl` to `true` for an update summary. The default is `false`. The local logger uses the shared logger and adds the `[Ghost Vehicles]` prefix.

### Models and assets

- The empty root node has no meshes, seats, cargo models, lights or particles. Rail and tram models disable sway and cameras in `metadata.swayingWaying`. Keep only `"default"` in `filterTags`. The game uses these tags to filter the Modify and Replace lists for the entire train.
- Road vehicles and trams brake at 5 m/s². Trains retain the standard 2.5 m/s² for use with other vehicles.
- The ship has a drag area of 0.0001 m². At 999 km/h it needs about 214 kW of its 500 kW.
- The plane and helicopter use the mass and wing area of the Ju 52 and Bell 47 respectively. Both reach full thrust in one second. Keep the ground contact points for the invisible landing gear.
- Export RGBA TGA icons at 112 × 112 for the store and `icon_small@2x`. Use 40 × 40 for `icon20@2x`. Keep the 8-bit colour masks black. Tram locomotives and wagons share the corresponding rail icons.
- Keep all 13 languages in `strings.json` and `_metadata/modinfo.json`. Edit the English body in `_metadata/description.html`. The shared `../tools/mod_footer.py` tool generates the other sections and the support footer.

### Verification

The offline suite uses the installed game’s Teal compiler, model modifiers, vehicle filters and cost calculations. It loads 12 ghost vehicles and nine stock vehicles. It checks depot and replacement lists for mixed trains, multiple selections and trams.

The suite also checks all 61 slider positions, 150 settings combinations, save upgrades, icons and translations. It tests all 25 pairs of difficulty multipliers for each economy profile. A simulated model repository tests failed writes and rounding.

Keep `_metadata/description.html` in staging for the in-game and mod.io descriptions. Standalone validation can flag the HTML extension. To check the runtime packages, run these commands from the game directory.

```sh
check_dir=$(mktemp -d)
./run.sh --validate StagingArea,ghost_vehicles "$check_dir/report.json" --and-cook "$check_dir/build"
cat "$check_dir/report.json"
```

The game excludes `_metadata` from both runtime packages. Check the JSON report for PC and console errors. Test rendering and vehicle handling in the game.

1. Restart the game and Model Editor after changing a shared module. A reload can keep the old code.
2. Validate the models in the Model Editor. Enable **Ghost Vehicles** in the game.
3. Check the depot icons, locomotive variants, cargo choices and vehicle lengths. Couple both tram additions to ordinary trams. Test streets and tracks with and without electrification.
4. Check road and tram stops, ship acceleration and docking. Complete a flight with each aircraft.
5. Change capacity, speed, costs and loading speed. Save and reload. Check that each setting applies to the correct vehicles.
