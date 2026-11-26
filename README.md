# Project Deepsea

A **3D First-Person Co-op Submarine Survival & Endless Expedition** game built with **Godot 4.7 (Forward+)** and a modular, game-agnostic multi-addon architecture.

Crew a compact, creaking submarine through treacherous underwater sectors: manage steam pressure, electricity, and hull flooding, repair ruptured pipes and shorted fuseboxes on the fly, pilot from a panoramic cockpit or scout 360° with the periscope, dive out into the ocean to harvest loot and clear creature nests, battle bosses, and dock at procedural underwater stations to complete quests and upgrade your vessel.

---

## Key Features

- **Walkable Moving Submarine (`moving_craft_physics`):** Grid-based modular hull (`CraftGridBlueprint`, `CraftHullBlock3D`) with panoramic cockpit windows, standing helm pilot seat with hands locked to the rotating wheel and throttle lever, a 360° zoomable periscope (`CraftPeriscope3D`), ladders, and interior/exterior ocean transitions.
- **Tactile Physics & Tag-Driven Interactions (`fp_interaction_physics`):** 3-slot hotbar (`1`, `2`, `3`), physical grab/throw mechanics, drop receptors (e.g., tossing coal into the furnace), and tool-based repairs.
- **Resource & Hazard Simulation (`modular_resources_grid` & `damage_and_hazards_3d`):** Independent `ResourceContainerNode` tanks (`steam`, `electricity`, `flood_water`), hull breaches, steam pipe jets, electrical shorts, and physical hazard pushback.
- **Endless Expedition Loop (`endless_sector_3d`, `sea_creatures_3d`, `sonar_radar_3d`):** Procedural sectors with obstacles, creature nests + loot chests, boss encounters, quest-tracking sonar/radar, and pressurized dry-dock stations with NPCs.
- **Co-op Multiplayer & 3D Proximity Voice (`coop_enet_session`):** ENet Host/Join multiplayer, synchronized IK/hand gestures & emotes, and spatial 3D proximity voice chat (Push-to-Talk `[V]` or Open Mic `[M]`).

---

## Controls

| Action | Input |
| :--- | :--- |
| Move / Strafe | `W` `A` `S` `D` |
| Jump / Swim Up | `Space` |
| Crouch / Swim Down | `C` / `Ctrl` |
| Interact / Pilot Helm / Periscope | `E` |
| Hotbar Slots (3 slots) | `1` `2` `3` |
| Grab / Drop / Throw Item | `G` / `Right Click` |
| Use Held Item / Fire Cannon | `Left Click` |
| Flashlight | `F` |
| Periscope Zoom (while active) | `Mouse Wheel` |
| Push-to-Talk / Toggle Open Mic | `V` / `M` |
| Sonar Filter | `R` |

---

## Project Architecture

The codebase separates **100% game-agnostic reusable addons** (`addons/`) from game-specific content (`game/submarine_coop/`):

```text
├── addons/
│   ├── coop_enet_session/        # ENet multiplayer & 3D proximity voice chat
│   ├── damage_and_hazards_3d/    # Health, tag-based repairs, visual state switchers & hazards
│   ├── endless_sector_3d/        # Procedural sectors, themed stations, quests & boss loops
│   ├── fp_interaction_physics/   # Item definitions, grabbables, hand holder, interactables & receptors
│   ├── modular_character_fp/     # First-person walk / 3D swim / ladder controller & camera juice
│   ├── modular_resources_grid/   # Generic resource containers, modifiers & threshold listeners
│   ├── modular_weapons_3d/       # Modular weapons & submarine cannons
│   ├── moving_craft_physics/     # Walkable moving craft, grid hull, thruster, pilot seat & periscope
│   ├── procedural_audio_3d/      # Spatial procedural sound emitters
│   ├── sea_creatures_3d/         # Sea creature AI, nests & bosses
│   └── sonar_radar_3d/           # 3D sonar & quest-tracking radar
├── assets/                       # Models, animations, materials & audio
├── docs/                         # Architecture & design documentation
└── game/submarine_coop/          # Main game scenes, stations, items & scripts
```

---

## Documentation

- [Modular Architecture](docs/MODULAR_ARCHITECTURE.md) — Decoupled multi-addon framework & composition recipes
- [Demo 01 Planning](docs/DEMO_01_PLANNING.md) — Vertical slice scope, submarine layout & 3-act pacing
- [3D Models Planning](docs/3D_MODELS_PLANNING.md) — Modular 2m grid hull kit, sockets & procedural animation conventions

---

## Getting Started

1. Open the project in **Godot 4.7+** (`project.godot`).
2. The main scene is `res://game/submarine_coop/scenes/endless_expedition.tscn`.
3. Press **F5** to launch, or use Godot's **Multiple Run Instances** to test local co-op via Host / Join.
