# Ghost Vehicles

A Transport Fever 3 remake of APasz's Ghost Train mod with twelve invisible vehicles.

| Vehicle | Load | Power or thrust | Empty weight |
| --- | --- | --- | --- |
| Locomotive | None | 500 kW / 5 kN | 1 tonne |
| Locomotive (High Power) | None | 2,500 kW / 5 kN | 1 tonne |
| Locomotive (High Traction) | None | 500 kW / 250 kN | 1 tonne |
| Wagon | Freight or passengers | Unpowered | 1 tonne |
| Bus | Passengers | 500 kW / 150 kN | 1 tonne |
| Truck | Freight | 500 kW / 150 kN | 1 tonne |
| Tram | Freight or passengers | 500 kW / 50 kN | 1 tonne |
| Tram Locomotive | None | 500 kW / 50 kN | 1 tonne |
| Tram Wagon | Freight or passengers | Unpowered | 1 tonne |
| Ship | Freight or passengers | 500 kW | 0.1 tonnes |
| Plane | Freight or passengers | 30 kN | 5.72 tonnes |
| Helicopter | Freight or passengers | 30 kN | 1.34 tonnes |

All vehicles are available in all years, silent, pollution-free, and have zero simulation length. They use an empty named model node with no meshes, seats, cargo models, lights, or particles. The default speed profile retains the original 999 km/h limit for every mode.

All railway and tram vehicles are reversible and opt out of Swaying Waying with `swaying_waying_none`. The railway locomotive variants are grouped together in the depot and retain the original mod's power and traction values. They support ordinary and electrified railway tracks. All three tram vehicles support tram streets and tram tracks, with or without electrification. The diesel tram locomotive adds power without capacity; the unpowered tram wagon adds capacity without power. Both are available alongside the original powered, carrying tram. Train and tram locomotives share the locomotive artwork, and both wagon types share the wagon artwork.

The ship uses small-ship infrastructure, the plane uses small-aircraft infrastructure, and the helicopter uses helipads with vertical takeoff and landing. The air vehicles retain physical ground-contact positions without visible landing gear. Mass and wing area match the shipped Ju 52 for the plane and Bell 47 for the helicopter. Both have twice their original thrust at 30 kN, with engine response shortened from 3 to 1 second for quicker acceleration. Their thrust-to-weight ratios stay below the shipped Fokker 100 and Bell 206 benchmarks respectively. The plane and helicopter use distinct icons.

Bus, truck and tram braking is 5 m/s², twice the stock baseline, for quicker stops. They already have 500 kW at an empty weight of 1 tonne. The ship has 500 kW at just 100 kg. Train braking remains 2.5 m/s², preserving the baseline for mixed consists; locomotive power and traction variants retain their distinct roles.

The ship uses a small positive hull drag area of 0.0001 m². Its previous 1 m² area required about 2.14 GW at 999 km/h despite the low mass. The reduced area needs about 214 kW at that speed, leaving over twice the required power with the existing 500 kW engine. All speed profiles retain that margin or better.

Every carrying vehicle has one compartment. Buses accept only the `PASSENGERS` cargo class; trucks accept only `UNIVERSAL` freight. The railway wagon, tram, tram wagon, ship, plane, and helicopter accept either. Modded freight needs to join `UNIVERSAL`. Passenger-carrying vehicles have maximum comfort (1.0).

Each carrying vehicle type has its own capacity slider: 1, 5, 10, …, 300, defaulting to 50. The tram wagon has an independent slider; existing tram capacities and settings are preserved. Slider positions map to these capacities. Reload the save after changing settings. Revision 6 uses new capacity parameter keys to avoid misreading saved one-unit slider positions; existing saves reset capacity settings to 50. Other settings are retained. Source model resources use a temporary capacity of one item, which the load modifier replaces with the configured capacity.

The economy dropdown applies to every ghost vehicle, including the locomotive variants:

| Profile | Purchase | Upkeep |
| --- | --- | --- |
| Auto (default) | TpF3 calculation | TpF3 calculation |
| Free | Free | Free |
| Free upkeep | TpF3 calculation | Free |
| Free Purchase | Free | TpF3 calculation |
| Original | Original fixed price | Original fixed upkeep |

Auto uses the game's own cost calculation after applying the chosen capacity. Original restores the previous release's fixed costs, with the same costs for all three railway locomotives. The new tram locomotive and wagon use the original tram's fixed price and upkeep in that profile.

Speed profiles set these limits in km/h:

| Profile | Rail locomotives | Road | Powered trams | Ship | Plane | Helicopter | Rail wagon | Tram wagon |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Original (default) | 999 | 999 | 999 | 999 | 999 | 999 | 999 | 999 |
| Standard | 160 | 80 | 60 | 40 | 800 | 250 | 999 | 999 |
| Slow | 80 | 40 | 30 | 20 | 400 | 125 | 999 | 999 |
| Fast | 320 | 160 | 120 | 80 | 999 | 500 | 999 | 999 |
| Standard + wagon | 160 | 80 | 60 | 40 | 800 | 250 | 160 | 60 |

Standard + wagon also lowers both wagon limits, reducing their automatic costs. Other profiles leave wagons at 999 km/h so they do not restrict real train or tram consists. Actual speeds depend on routing and vehicle physics. Old saves missing this setting use Original. Reload the save after changing it.

Fast loading defaults to off: loading speed 4, matching modern freight wagons. Switching it on sets loading speed to 1,000,000, making vehicle loading and unloading effectively instant. Station limits and waiting rules still apply. Older saves missing these settings use Auto economy and normal loading. Reload the save after changing either setting.

## Development

The `.mdl` files share the typed catalogue and builder in `content/ghost_vehicles/vehicles.tl`, loaded directly through `require`. Resource paths for the original locomotive and wagon are preserved. File types are declared in `ghost_vehicles_def.d.tl`; the game's repository `Model` type does not describe complete `.mdl` files.

After editing shared Lua or Teal modules, fully restart the game or Model Editor before checking the changes. Reloading a save or mod can retain the previous imported module even while updated textures appear.

The approved PNG artwork is exported as RGBA TGA icons: 112 × 112 for store and `icon_small@2x`, and 40 × 40 for `icon20@2x`. The existing 8-bit black colour masks preserve the artwork's colours. Shared locomotive and wagon icons use paths from the mod content root.

`content/ghost_vehicles/settings.tl` defines the economy and speed profiles, parameter controls, defaults, and strict one-based option parsing. The same definitions generate `mod.json.params`.

Imports explicitly name their resource namespace. Base-game helpers use `::/` so they do not resolve inside this mod; the offline loader rejects imports with an implicit namespace.

`src/mod.script.tl` compiles to the registered `content/mod.script.lua` resource. Its `runFn` clears native emission minimums and maintenance penalties only on this mod's models, after the game's score conversion, and applies capacities, speed limits, loading speeds, and economy settings. Its `postRunFn` reapplies and verifies those settings by reading the repository back rather than assuming the setter returns a success flag. Speed verification allows native float rounding. Auto sets `cost.price` and `maintenance.runningCosts` to `-1` and invokes the shipped `model_metadata_util.addCostMetadata` after applying speed and capacity. The base calculation has already run before this mod's modifier, so leaving new `-1` values unresolved would be too late. No pricing formula is duplicated.

`content/ghost_vehicles/logging.lua` and `logging_def.d.tl` symlink to the shared `_logging` module. The local `logger.tl` adds the `[Ghost Vehicles]` prefix. Set `DEBUG_LOGGING_ENABLED` in `content/ghost_vehicles/logging_config.tl` to `true` for verbose settings diagnostics; it defaults to `false`. Normal startup is quiet, and invalid states raise prefixed errors.

Run the offline checks with Python 3 and Lua 5.3:

```sh
python3 tools/check.py --game-dir '/home/apasz/.steam/steam/steamapps/common/Transport Fever 3'
```

After changing the vehicle catalogue, settings definitions, or `src/mod.script.tl`, add `--build`. This regenerates the Lua resource and `mod.json.params` from the shared definitions. Ordinary checks reject stale generated files or missing script resources.

Icon checks cover all store and UI textures, including dimensions, pixel depth, TGA format, uncompressed pixel payloads, and black colour masks.

The checker uses the installed game's bundled Teal compiler and metadata conversion functions. It validates all twelve models, locomotive variants, tram locomotive/wagon roles, aircraft mass and lift against the shipped references, improved aircraft engine response and thrust-to-weight limits against the Fokker 100 and Bell 206, road/tram braking against a shipped tram, normal loading against a shipped wagon, physical gear definitions, passenger/freight roles, both script hooks, emission overrides, all 61 capacity choices, capacity resets on upgrade, all economy/speed/loading combinations, old-save defaults, native automatic pricing, repository float rounding and write verification, invalid settings, shared logging, translations, and icons. It also mirrors the installed native ship validator's comparison of available thrust and hull drag, checked against a shipped hovercraft, and requires twice the necessary thrust at each speed profile's limit. It does not run the native Model Editor validation, simulation or renderer.

All 13 game languages have complete UI and metadata translations. Description translations are generated from `modinfo.json` with the shared `../tools/mod_metadata.py` helpers; the footer uses `../tools/description_footer.html`. Checks enforce matching keys and languages, metadata text limits, supported HTML, and the shared footer.

## In-game check

The existing `staging_area/ghost_vehicles` links expose this working directory to the game. Enable **Ghost Vehicles** and buy the vehicles from their corresponding depots, shipyard, airport, or helipad.

The original locomotive, wagon, plane, and helicopter have been confirmed working in-game. Revision 10 corrects ship drag for the 999 km/h limit. Restart the Model Editor and repeat validation, then check ship acceleration, open-water speed and harbor stops in-game. Check acceleration, takeoff, landing and complete flights with existing aircraft, including small airfields and helipads; check road/tram stopping behavior and save/reload. The offline checks cannot confirm flight stability or simulated handling. Also check the locomotive variants, all speed and economy profiles, normal versus fast loading, the default capacity of 50, independent capacity settings, zero-length behavior, and the allowed cargo for each mode. Revision 11 adds the tram locomotive and tram wagon; their depot icons and shared train artwork have been confirmed in-game. Validate both models in the Model Editor, then check coupling to real trams, power without capacity, capacity without power, tram streets and tracks with and without electrification, independent capacity settings, and save/reload in-game.
