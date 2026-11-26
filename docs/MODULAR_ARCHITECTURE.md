# Decoupled Architecture (Multi-Addon Framework) — *Project Deepsea*

This project is structured as an **Ecosystem of Independent Micro-Frameworks (`addons/`)** in Godot 4.
**Golden Rule of Decoupling:** No script inside `addons/` knows the words *"Submarine"*, *"Coal"*, *"Furnace"*, or *"Ocean"*. All core systems operate via **Tags (`StringName`)**, **Generic Resource Containers**, and **Node Composition**, allowing any folder in `addons/` to be copied into future projects (Steam Airship, Space Van, Co-op Horror, Train, Simulator) or published to the Godot Asset Library.

---

## 1. Folder Structure (Reusable Framework vs. Game-Specific)

```text
├── addons/                                 # 100% GAME-AGNOSTIC (Copy to any project!)
│   ├── fp_interaction_physics/             # Physics hands, throwable objects & tag-based interaction
│   │   ├── item_definition.gd              # Data-driven Resource with Tags (&"fuel", &"tool_wrench")
│   │   ├── grabbable_3d.gd                 # Turns any RigidBody3D into a grabbable item
│   │   ├── physics_hand_holder_3d.gd       # Autonomous physics hand/claw (Player, Drone, Crane)
│   │   ├── interactable_3d.gd              # Levers/buttons filtered by Tag
│   │   ├── drop_receptor_area_3d.gd        # Hopper/Receptor that accepts thrown items by Tag
│   │   └── ray_interactor_3d.gd            # Aim sensor decoupled from the hand
│   │
│   ├── modular_resources_grid/             # Fluid/energy tanks without hardcoded variables
│   │   ├── resource_container_node.gd      # 1 node = 1 quantity (Steam, Energy, Water, O2, Mana, Shield)
│   │   ├── resource_modifier_node.gd       # Leaks, generators, pumps, or continuous drain
│   │   └── resource_threshold_listener.gd  # Fires events when a tank empties or overflows
│   │
│   ├── damage_and_hazards_3d/              # Damage, tag-based repairs & impact hazard zones
│   │   ├── health_component.gd             # Pure health for parts, doors, or creatures
│   │   ├── repairable_node.gd              # Connects HealthComponent + Interactable3D via Tag
│   │   ├── state_visual_switcher_3d.gd     # Swaps intact/broken meshes, particles & SFX without scripts
│   │   └── physical_hazard_area_3d.gd      # Physical pushback (steam, wind, vacuum, explosion)
│   │
│   ├── moving_craft_physics/               # Walkable moving vehicles & procedural animation
│   │   ├── physics_environment_zone_3d.gd  # Switches gravity/locomotion on vehicle enter/exit
│   │   ├── craft_thruster_3d.gd            # Modular propulsion wired to any ResourceContainerNode
│   │   ├── craft_pilot_seat_3d.gd          # Modular helm/pilot seat with wheel & throttle grips
│   │   ├── craft_periscope_3d.gd           # Modular 360° zoomable periscope station
│   │   ├── craft_impact_propagator_3d.gd   # Propagates external impacts to crew & breaks parts
│   │   └── procedural_part_animator_3d.gd  # Rotates needles, wheels, props & doors without AnimationPlayer
│   │
│   └── modular_character_fp/               # Multi-environment 1st-person character
│       ├── modular_fp_character.gd         # Switches between Walk (&"walk") and 3D Fluid (&"swim_3d"/&"zero_g")
│       └── camera_procedural_juice_3d.gd   # Reusable Trauma/Shake, Headbob & Tilt
│
├── assets/                                 # MODULAR ASSET PACK (Ready for reuse)
│   ├── models/
│   ├── materials/
│   └── audio/
└── game/
    └── submarine_coop/                     # Game assembly combining the Addons
```

---

## 2. How Monoliths Were Eliminated (Practical Reuse Examples)

### Monolithic vs. Decoupled

| Common Monolith Problem | Decoupled Solution in This Project | How to Reuse in Other Games |
| :--- | :--- | :--- |
| **`SubmarineResourceGrid`** with hardcoded `steam_pressure`, `coal`, `flood_water`. | Replaced by multiple [ResourceContainerNode](../addons/modular_resources_grid/resource_container_node.gd) nodes. Each resource is a child node in the scene tree. | **In the Submarine:** 3 nodes (`"steam"`, `"electricity"`, `"flood_water"`).<br>**In a Space Van:** 3 nodes (`"hyperdrive_fuel"`, `"oxygen"`, `"shield"`). **Zero code changes.** |
| **`FurnaceScript`** checking `if item.id == "coal"`. | Replaced by [DropReceptorArea3D](../addons/fp_interaction_physics/drop_receptor_area_3d.gd) (`accepted_tag = &"fuel"`) + [ResourceModifierNode](../addons/modular_resources_grid/resource_modifier_node.gd). | Accepts coal, firewood, broken furniture, or nuclear cells — just add the `&"fuel"` tag to the item `.tres`. |
| **`PipeLeakScript`** exclusive to steam pipes. | Assembled with zero new scripts using [HealthComponent](../addons/damage_and_hazards_3d/health_component.gd) + [RepairableNode](../addons/damage_and_hazards_3d/repairable_node.gd) (`&"tool_wrench"`) + [PhysicalHazardArea3D](../addons/damage_and_hazards_3d/physical_hazard_area_3d.gd) + [ResourceModifierNode](../addons/modular_resources_grid/resource_modifier_node.gd). | The **exact same node setup** creates a steam leak, a broken airship window (wind pulling crew out), or a radiation leak. |
| **Animations locked to each 3D model** (`AnimationPlayer` per gauge, door, or lever). | [ProceduralPartAnimator3D](../addons/moving_craft_physics/procedural_part_animator_3d.gd) reads `ratio (0.0 to 1.0)` from any tank/lever and rotates/moves any `.glb` sub-mesh in the Inspector. | Any 3D prop becomes a working gauge, hatch door, steering wheel, or water level in 10 seconds in the Inspector. |

---

## 3. Composition Recipes ("LEGO Recipes" in the Godot Editor)

To build any station in `game/submarine_coop/` without writing new scripts:

### Recipe 1: The Steam Furnace
1. `Node3D` (`FurnaceStation`) with the `station_furnace.glb` model.
2. Child [DropReceptorArea3D](../addons/fp_interaction_physics/drop_receptor_area_3d.gd) at the furnace mouth (`accepted_tag = &"fuel"`).
3. Child [ResourceModifierNode](../addons/modular_resources_grid/resource_modifier_node.gd) (`instant_burst_amount = 28.0`, targeting `SteamContainer`).
4. Connect the receptor's `item_received` signal to the modifier's `trigger_instant_burst` method.
5. Child [ProceduralPartAnimator3D](../addons/moving_craft_physics/procedural_part_animator_3d.gd) pointing to `Pressure_Gauge_Needle` and connected to `SteamContainer.value_changed`.

### Recipe 2: The Fusebox (Short Circuit)
1. `Node3D` (`FuseBox`) with the `module_fusebox.glb` model.
2. Child [HealthComponent](../addons/damage_and_hazards_3d/health_component.gd).
3. Child [Interactable3D](../addons/fp_interaction_physics/interactable_3d.gd) + [RepairableNode](../addons/damage_and_hazards_3d/repairable_node.gd) (`required_tool_tag = &"tool_sealant"`, `repair_hold_time = 2.0`).
4. Child [StateVisualSwitcher3D](../addons/damage_and_hazards_3d/state_visual_switcher_3d.gd) (enables sparks & shock SFX on `HealthComponent.depleted`, disables on `restored_full`).
5. Child [ResourceModifierNode](../addons/modular_resources_grid/resource_modifier_node.gd) draining `ElectricityContainer` while broken.
6. All submarine lights use [ResourceThresholdListener](../addons/modular_resources_grid/resource_threshold_listener.gd) watching `ElectricityContainer` — when power hits zero, all lights shut off automatically.
