# Modular 3D Models Planning (Reusable Asset Pack Standard)

This document defines the 3D asset pipeline with a **dual purpose**:
1. Power **Project Deepsea** (Co-op Submarine Survival).
2. Function as a **Modular Sci-Fi / Industrial / Steampunk Asset Pack** reusable across future projects (Airship, Space Van, Bunker, Train) and ready for community distribution (Godot AssetLib / Itch.io / Fab).

---

## 1. Golden Rules for 3D Asset Reuse

So any 3D piece snaps cleanly into any future vehicle or game without Blender rework:

### 1.1. Universal Modular Grid (`Multiples of 0.5m / 1.0m / 2.0m`)
Instead of modeling a submarine fused into one uneditable mesh, the structure is split into **Hull Kits** following a **2.0-meter** grid:
* **Bow Section (Cockpit):** `3.0m (L) x 3.0m (W) x 3.0m (H)`
* **Standard Corridor Ring (`Hull Ring`):** `2.0m (L) x 3.0m (W) x 3.0m (H)` — *Allows building compact 2-player subs (2 rings) or large 4–6 player subs (6 rings) simply by duplicating cells.*
* **Airlock Ring:** `2.0m (L) x 3.0m (W) x 3.0m (H)` with side or floor/ceiling cutout for any standard hatch door.
* **Stern Section (Engine Room + Propeller):** `3.0m (L) x 3.0m (W) x 3.0m (H)`

### 1.2. Standardized Socket System (`Marker3D` / Empty Nodes in Blender)
Every corridor or wall provides standardized attachment points:
* **`Socket_Wall_Module` (`1.0m x 1.0m`):** Any wall module (`module_pipe_valve`, `module_fusebox`, `module_extinguisher_rack`, `module_sonar_screen`, `module_oxygen_dispenser`) shares the same footprint and rear pivot `(0,0,0)` to snap into any `Socket_Wall_Module`.
* **`Socket_Floor_Station` (`1.5m x 1.5m`):** Any floor station (`station_helm`, `station_furnace`, `station_bilge_pump`, `station_cannon`, `station_periscope`) snaps onto the same floor grid.
* **`Socket_Door_Frame` (`1.2m x 2.0m`):** Lets you swap `door_submarine_hatch` for `door_airship_wood` or `door_scifi_airlock` while keeping identical logic and collision.

### 1.3. Sub-Mesh Naming Convention for `ProceduralPartAnimator3D`
So 3D models never depend on game-specific `AnimationPlayer` clips, every moving part inside a `.glb` uses universal prefixes with its **Origin (Pivot)** on the exact axis of motion:
* `Rot_Wheel_*` -> Rotates around `Z` (Steering wheels, helm wheels, valve handles, hatch locks).
* `Rot_Lever_*` -> Rotates around `X` from `-45° to +45°` (Throttle levers, manual pumps, breakers).
* `Rot_Needle_*` -> Rotates around `Z` from `0° to -270°` (Gauge needles, clocks, compasses).
* `Rot_Hinge_*` -> Rotates around `Y` from `0° to 110°` (Hatch doors, furnace doors, fusebox covers).
* `Spin_Prop_*` -> Continuous spin (Propellers, turbines, fans, alarm beacons).

---

## 2. Decoupled 3D Model Catalog (Multi-Game Ready)

### Pack 1: `assets/models/stations/` (Game-Agnostic Stations)

| Asset | Standardized Sub-Meshes | Submarine Usage | Reuse in Other Games |
| :--- | :--- | :--- | :--- |
| **`gauge_analog_round`** *(Ultra-reusable standalone part)* | - `Gauge_Casing`<br>- `Rot_Needle_Main`<br>- `Glass_Cover` | Furnace Pressure Gauge, Depth Meter, Water Level. | Car/Airship Speedometer, Radiation Meter, Spacesuit Oxygen. |
| **`lever_industrial_box`** *(Standalone part)* | - `Lever_Base`<br>- `Rot_Lever_Handle`<br>- `Indicator_Lamp` | Submarine Throttle, Depth Lever, Manual Pump. | Train Throttle, Floodgate Lever, Emergency Brake, Horror Generator. |
| **`wheel_valve_heavy`** *(Standalone part)* | - `Valve_Mount`<br>- `Rot_Wheel_Handle` | Helm Wheel, Hatch Lock, Steam Pipe Valve. | Truck/Boat Steering Wheel, Oil Valve, Vault/Bunker Door. |
| **`station_furnace_core`** | - `Furnace_Body`<br>- `Rot_Hinge_Door`<br>- `Emissive_Fuel_Bed`<br>- `Socket_Gauge` (mounts `gauge_analog_round`) | Coal-fired steam boiler. | Locomotive/Airship Furnace, Space Incinerator, Blacksmith Forge. |
| **`module_pipe_breakable`** | - `Pipe_Intact`<br>- `Pipe_Ruptured`<br>- `Socket_Valve` (mounts `wheel_valve_heavy`) | Wall steam pipe that bursts on impact. | Toxic Gas Pipe, Ship Fuel Line, Water Plumbing. |
| **`module_fusebox_panel`** | - `Box_Frame`<br>- `Rot_Hinge_Cover`<br>- `State_Intact_Wires`<br>- `State_Broken_Wires`<br>- `State_Patched_Wires` | Fusebox that kills cabin lights and spotlight. | Sabotage Panel (*Among Us* / *Lethal Company* style), Elevator Breaker Box. |

> **Why separate `gauge_analog_round`, `lever_industrial_box`, and `wheel_valve_heavy`?**
> Because with just **1 gauge model, 1 lever model, and 1 wheel model**, you can assemble the Helm Console, Furnace, Bilge Pump, Airlock Hatch, and Pipe Valves without remodeling needles and wheels 10 times.

---

### Pack 2: `assets/models/items/` (Tag-Driven Physical Items)

All items place `(0,0,0)` at the grip point and use [ItemDefinition](../addons/fp_interaction_physics/item_definition.gd):

| Asset | Recommended Tags (`ItemDefinition`) | Immediate Use & Reuse |
| :--- | :--- | :--- |
| **`item_coal_chunk`** | `[&"fuel", &"throwable", &"solid_ore"]` | Furnace fuel, mining ore, throwable distraction/glass-breaker. |
| **`item_wrench_heavy`** | `[&"tool_wrench", &"tool_mechanical", &"melee_blunt", &"heavy"]` | Repairs pipes/engines, unlocks hatches, or serves as a blunt melee weapon. |
| **`item_duct_tape`** | `[&"tool_sealant", &"tool_electrical", &"consumable"]` | Insulates shorted wires, seals glass/spacesuit cracks, universal crafting item. |
| **`item_extinguisher`** | `[&"tool_fire", &"thruster_improvised", &"heavy"]` | Extinguishes fire and applies physical recoil (`use_recoil_impulse`) for underwater or zero-G propulsion. |
| **`item_flashlight_industrial`** | `[&"tool_light", &"battery_powered"]` | Tactical lighting during blackouts or underwater/horror exploration. |

---

### Pack 3: `assets/models/submarine/` (2m Grid Modular Hull Kit)

1. **`hull_ring_corridor_2m`:** `2.0m` corridor cell with left/right `Socket_Wall_Module` and ceiling `Socket_Light_Ceiling`.
2. **`hull_ring_airlock_2m`:** `2.0m` cell with `Socket_Door_Frame` + exterior ladder.
3. **`hull_cap_bow_cockpit`:** Forward cockpit with panoramic `Cockpit_Glass` + `Socket_Floor_Station` for the helm + `Socket_Exterior_Spotlight`.
4. **`hull_cap_stern_engine`:** Stern section with room for the Furnace + `Spin_Prop_Main` (external propeller) + `Rot_Hinge_Rudder`.
5. **`door_hatch_heavy`:** Watertight hatch fitting any `Socket_Door_Frame` and accepting `wheel_valve_heavy` at its center.
