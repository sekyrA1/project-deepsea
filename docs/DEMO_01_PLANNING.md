# First Demo Planning (Vertical Slice 0.1) — *"Trench Escape"*

This document defines the closed scope, pacing, and build plan for the **First Playable Demo (Vertical Slice)** of *Project Deepsea*, using **100% of the Modular Addons (`addons/`)** without throwaway code.

---

## 1. Demo Overview (The 6-Minute Hook)

* **Match Objective:** Traverse a hazardous **1,000-meter** underwater canyon aboard the compact submarine *SS Gambiarra* to reach the Extraction Dock.
* **Average Duration:** 5 to 8 minutes of intense chaos and high replayability.
* **Players:** 1 to 4 players (initial balance target: **2 players in full-screen via Local Host/Join or LAN**).
* **Victory Condition:** Cross the `1,000m` mark and dock at the Final Station with the submarine intact.
* **Defeat Conditions (100% Physical, no artificial "Health Bar"):**
  1. **Sinking by Flooding:** `FloodWaterContainer` reaches `100%`, causing the submarine to sink and crush at the bottom of the abyss.
  2. **Boiler Explosion:** Letting `SteamContainer` exceed `100%` (overpressure) when the hull is already structurally compromised.

---

## 2. Exact Mapping: How the Demo Uses the Modular Addons

No demo mechanic is coded monolithically. Everything in `game/submarine_coop/` is assembled by combining nodes from `addons/`:

### A. The 3 Submarine Tanks (`addons/modular_resources_grid`)
1. **`SteamContainer` (`ResourceContainerNode`):**
   * `start_value = 60.0`, `passive_delta_per_sec = -2.0` (cools down naturally).
   * Connected to `CraftThruster3D` (without steam pressure, the submarine loses engine and rudder power).
2. **`ElectricityContainer` (`ResourceContainerNode`):**
   * `start_value = 100.0`.
   * When it drops below `10%`, a `ResourceThresholdListener` shuts off interior lamps and the pilot's **External Spotlight**.
3. **`FloodWaterContainer` (`ResourceContainerNode`):**
   * `start_value = 0.0`.
   * Connected to a `ProceduralPartAnimator3D` (raises the 3D water plane from floor to ceiling) and to `CraftThruster3D.ballast_weight_container` (the more water inside, the faster the submarine sinks involuntarily).

---

### B. Demo Submarine Layout (4 Modular `2.0m` Rings)

```text
[1. BOW: Cockpit]       [2. MID: Airlock]      [3. MID: Corridor]        [4. STERN: Engine Room]
 ┌──────────────┐       ┌──────────────┐       ┌──────────────────┐    ┌────────────────────────┐
 │ 🪟 Windshield │       │ 🚪 Airlock   │       │ 💨 2x Steam Pipes│    │ 🔥 Furnace (Receptor)  │
 │ 🛞 Helm Wheel │◄─────►│ 🔦 Flashlights│◄─────►│ ⚡ Fusebox       │◄──►│ 🪨 Coal Bin            │
 │ 🕹️ Throttle   │       │ 🔧 Workbench │       │ 🌊 Bilge Pump    │    │ ⚙️ External Propeller  │
 └──────────────┘       └──────────────┘       └──────────────────┘    └────────────────────────┘
```

### C. The 6 Demo Stations (Built via Composition)

| Station | Addon Components Used | How It Works in Practice |
| :--- | :--- | :--- |
| **1. Helm Console (Bow)** | `Interactable3D` + `CraftThruster3D` + `ProceduralPartAnimator3D` | The pilot steers and controls depth while looking through the **real cockpit glass** lit by the spotlight. |
| **2. Steam Furnace (Stern)** | `DropReceptorArea3D` (`&"fuel"`) + `ResourceModifierNode` + `ProceduralPartAnimator3D` | Players place (or **throw from across the room!**) coal chunks into the furnace mouth to raise `SteamContainer`. |
| **3. Steam Pipes (Corridor)** | `HealthComponent` + `RepairableNode` (`&"tool_wrench"`) + `PhysicalHazardArea3D` + `ResourceModifierNode` | When the sub hits a rock, the pipe bursts: drains steam and blasts a **physical jet across the corridor** that pushes crew members and knocks items out of their hands. |
| **4. Fusebox (Corridor)** | `HealthComponent` + `RepairableNode` (`&"tool_sealant"`) + `StateVisualSwitcher3D` + `ResourceModifierNode` | Shorts out on impacts, emits sparks, and drains `ElectricityContainer` (killing the pilot's spotlight until patched with **Duct Tape**). |
| **5. Manual Bilge Pump** | `Interactable3D` + `ResourceModifierNode` (`instant_burst_amount = -12.0` on `FloodWater`) + `ProceduralPartAnimator3D` | Pumps floodwater out with each lever pull. |
| **6. Airlock & External Prop** | `Interactable3D` + `ResourceModifierNode` + `PhysicsEnvironmentZone3D` | Opening the hatch lets water in, but allows **swimming out into the ocean** to retrieve fuel crates or clear the external propeller. |

---

## 3. Three-Act Demo Script (1,000 Meters)

Designed to create memorable moments and push players to use every mechanic (including EVA swimming outside the sub):

### Act 1: "Cold Start" (`0m to 300m` — ~1.5 min)
* **Setting:** Wide starting tunnel with spaced rock pillars.
* **What happens:** Pressure begins dropping; the engineer learns to grab coal and feed the furnace while the pilot tests the heavy helm. An early collision bursts the first steam pipe to introduce the **Wrench**.

### Act 2: "Blackout & Ocean EVA" (`300m to 700m` — ~2.5 min)
* **Setting:** Sea Minefield and sunken wreckage lit by red underwater flares.
* **The Signature Moment (Why open the hatch?):**
  1. **Starting coal inside the submarine only lasts until ~`450m`.**
  2. Kelp/steel cables at the wreckage can **jam the External Propeller** (halting propulsion).
  3. The pilot must align the submarine near a flare-lit wreck; the engineer grabs the **Flashlight** and **Wrench**, opens the **Hatch** (water starts rising inside!), swims out in 3D (`&"swim_3d"`), frees the propeller / grabs a coal crate from the wreck, and swims back before the pilot throttles up.

### Act 3: "Everything Breaking to the Dock" (`700m to 1,000m` — ~2 min)
* **Setting:** Narrow gorge with lateral current (a giant `PhysicalHazardArea3D` in the ocean pushing the sub into the canyon walls).
* **Climax:** While the pilot fights the current, one player pumps waist-deep water while the other throws the last coal chunk over a live steam jet until the green lights of the Extraction Dock appear at `1,000m`.

---

## 4. Demo Execution Plan (4 Practical Sprints)

### Sprint 1 — Physics Greybox & Interior/Ocean Transition
* [x] Create `game/submarine_coop/scenes/player_mechanic.tscn` using `ModularFPCharacter` + `RayInteractor3D` + `PhysicsHandHolder3D`.
* [x] Create `game/submarine_coop/scenes/submarine_craft.tscn` with thick colliders, `PhysicsEnvironmentZone3D`, `CraftThruster3D`, and the 3 `ResourceContainerNode` tanks.
* [x] **Test Goal:** Walk inside the moving submarine, open the hatch door, jump out into the ocean (auto-switching to 3D swim), and climb back inside.

### Sprint 2 — Physical Items & the 5 Modular Stations
* [x] Create `.tres` (`ItemDefinition`) and `RigidBody3D` scenes for: **Coal** (`&"fuel"`), **Wrench** (`&"tool_wrench"`), **Duct Tape** (`&"tool_sealant"`), **Flashlight** (`&"tool_light"`), and **Extinguisher** (`&"thruster_improvised"`).
* [x] Build Furnace (`DropReceptorArea3D`), Steam Pipes (`PhysicalHazardArea3D`), Fusebox (cutting the spotlight), and Bilge Pump.
* [x] **Test Goal:** Break parts by ramming a test rock, get knocked back by the impact, and repair everything with tools.

### Sprint 3 — Full-Screen Co-op (Host/Join) & 1,000m Canyon
* [x] Set up `ENetMultiplayerPeer` (Host / Join Localhost buttons) to run 2 full-screen windows in Godot (`Multiple Run Instances`).
* [x] Build the `1,000m` course with Rocks, Sea Mines, the Resupply Wreck (`500m`), and the Final Dock (`1,000m`).

### Sprint 4 — Initial 3D Model Kit & Sensory Feedback
* [x] Replace CSG controllers with the 3 reusable micro-parts (`gauge_analog_round`, `lever_industrial_box`, `wheel_valve_heavy`) animated via `ProceduralPartAnimator3D`.
* [x] Add steam/spark/bubble particles and 3D positional SFX.
