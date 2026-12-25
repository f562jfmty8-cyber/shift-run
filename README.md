# SHIFT // RUN

A sleek neon cyberpunk **Dimension-Shift Obby** built with strict Luau and Rojo — zero external `rbxassetid://` dependencies.

## Play Immediately (No Rojo Needed)
1. Click **[`ShiftRun.rbxlx`](./ShiftRun.rbxlx)** in this repository and press the **Download raw file** button.
2. Double-click **`ShiftRun.rbxlx`** to open the full game directly in **Roblox Studio**.
3. Click **Play**! The lobby, cyber skyline, lighting, and all 10 stages generate automatically.

## Features
- **Phase Shift Mechanic**: Toggle instantly between `CYAN` and `MAGENTA` dimensions (`E`, `Q`, `LeftShift`, `RightShift`, or mobile touch button). Active platforms turn solid (`Transparency = 0.05`, `CanCollide = true`); inactive platforms ghost out (`Transparency = 0.78`, `CanCollide = false`) with holographic wireframe outlines.
- **10 Procedurally Built Stages**: Warmup, First Switch, Split Path (with bonus shard route), Jump Boost, Laser Sweep, Mid-Air Rhythm, Moving Shuttles (with analytical velocity carry), Ascent zigzag tower, Gauntlet, and Final Sprint to the Finish Portal.
- **Server-Authoritative Progression**: Sequential checkpoint anti-skip validation, per-player shard tracking with 30s respawn, kill-height (`Y < -40`) instant checkpoint recovery, speedrun timer (auto-starts leaving the lobby), best time tracking, and +150 finish bonus shards.
- **Cyber Shop**:
  - Trails: `Cyan Pulse` (Free), `Solar Gold` (50), `Neon Violet` (100), `Hyper Prism` (250)
  - Upgrade: `Double Jump` (150) — works with Spacebar, Mobile Jump, or the dedicated `2X JUMP` touch button.
- **Zero-Error DataStore Wrapper**: Uses `pcall`, retries, auto-save, `UpdateAsync`, and `BindToClose`, with graceful in-memory fallback when Studio API Services are disabled.
- **Full PC + Mobile UI**: Code-generated responsive HUD, Shop modal, Run Complete screen, toast notifications, vignette flashes, and 60 FPS client-side shard/portal animations.

## Project Structure
```
shift-run/
├── default.project.json
├── src/
│   ├── shared/      -> ReplicatedStorage/Shared
│   │   ├── Constants.luau
│   │   ├── Types.luau
│   │   └── Net.luau
│   ├── server/      -> ServerScriptService/Server
│   │   ├── init.server.luau
│   │   ├── WorldBuilder.luau
│   │   ├── DataService.luau
│   │   └── GameService.luau
│   └── client/      -> StarterPlayer/StarterPlayerScripts/Client
│       ├── init.client.luau
│       ├── PhaseController.luau
│       ├── MovementController.luau
│       └── UIController.luau
```

## Quick Start (Rojo + Roblox Studio)
1. Install **Rojo** (CLI + Roblox Studio plugin).
2. In this directory, start the sync server:
   ```bash
   rojo serve
   ```
3. Open a fresh **Baseplate** place in **Roblox Studio**.
4. Open the **Rojo** plugin and click **Connect**.
5. Click **Play**! The lobby, cyber skyline, lighting, and all 10 stages generate automatically on startup.

### Optional: Enable Persistent Saves
The game runs smoothly out of the box with an automatic in-memory fallback. To persist Shards, Best Time, Trails, and Double Jump across sessions:
1. Publish the place to Roblox (**File → Publish to Roblox**).
2. Open **Game Settings → Security → Enable Studio Access to API Services** and turn it **ON**.
3. Save & Playtest.

### Optional: Adding Custom Sound Effects
Because this project uses zero external `rbxassetid://` strings, the **SFX ON / MUTED** button gates client feedback state cleanly without risking missing/unowned audio errors. You can wire your own uploaded sound IDs to `isMuted` inside `src/client/UIController.luau` whenever ready.
