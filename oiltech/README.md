# Oil & Tech suite (CC:Tweaked)

Rails of War / NeoForge 1.21.1 — CC:Tweaked 1.119.0, Create Diesel Generators, cccbridge, AE2, Sophisticated Storage, etc. **No Advanced Peripherals** required.

Installer: `github_install.lua` → **O** → Managers / Workers.

Shared library: `lib/oiltech.lua` (DEX5 palette, fluid/inventory discovery, alerts).

## Install command

```
wget run https://raw.githubusercontent.com/TitanBCXR/MinecraftLua/main/github_install.lua
```

Choose **Oil & Tech** → pick a program (or install the whole submenu role).

## Programs

| Program | Path | Config file |
|---------|------|-------------|
| Tank dashboard | `oiltech/managers/tank_dashboard.lua` | `oiltech_tank_dashboard.cfg` |
| Auto-pump | `oiltech/managers/auto_pump.lua` | `oiltech_auto_pump.cfg` |
| Request terminal | `oiltech/managers/request_terminal.lua` | `oiltech_request_terminal.cfg` |
| Oil quarry | `oiltech/workers/oil_quarry.lua` | `oiltech_quarry.cfg` + `oiltech_quarry_job.cfg` |
| Orders ledger | `oiltech/managers/orders_ledger.lua` | `oiltech_orders_ledger.cfg` + `oiltech_orders.cfg` |
| Alert receiver | `oiltech/managers/alert_receiver.lua` | `oiltech_alert_receiver.cfg` |

### 1. Tank dashboard

**Peripherals:** wired `fluid_storage` tank(s), optional `inventory` for item counts, color monitor.

**Config keys:** `title`, `pollSecs`, `tanks[]` (`name`, `label`, `tankKey`, `capacity`, `tankCount`, `capacities[]`, `lowPct`, `highPct`), `items[]` (`inventory`, `match`, `low`, `high`), `alertReceivers[]`.

**Per-tank fluid capacity:** CC:Tweaked `tanks()` can be sparse (empty tanks may be `nil`). Set `capacity` (mB, same for every tank), or `tankCount` plus optional `capacities` (per-index mB array) on each tank entry or pump `rules[]` entry so fill % is correct when `getTankCapacity` is missing.

**Setup:** Run once — auto-discovers tanks. Edit with `tanks add/remove`, `items add`. `receivers add <pocketId>`. `run` draws the board and sends alerts.

### 2. Auto-pump

**Peripherals:** `fluid_storage`, redstone face and/or integrator on wired network.

**Config keys:** `rules[]` (`tank`, `tankKey`, `capacity`, `tankCount`, `capacities[]`, `onBelow`, `offAbove`, `latchedOn`, `invert`, `rsSide`, `integrator`, `integratorSide`), `autoRun`, `alertReceivers[]`.

**Pump/dash capacity:** Each rule may set `capacity` (mB per tank) or `capacities` / `tankCount` for multi-tank peripherals with sparse `tanks()` — required for accurate hysteresis when the API does not report capacity.

**Failsafe:** If the tank peripheral is missing, all pump outputs go **OFF**.

**cccbridge assumption:** Integrators expose `setOutput(face, boolean)` like AP Redstone Integrator — wrapped in `pcall` in `lib/oiltech.lua`.

### 3. Request terminal

**Peripherals:** wired `inventory` network + one output chest (`output <name>`).

**Config keys:** `output`, `sources[]`.

Type `64 plastic` (count + fuzzy name). Reports partial fills.

### 4. Oil quarry (turtle)

**Layout:** fuel chest LEFT (slot 16), storage BEHIND, modem slot 15.

**Commands:** `quarry <W> <L> <D>`, `continue`, `clearjob`. Progress in `oiltech_quarry_job.cfg`.

**Resume / position:** If the turtle is stopped mid-turn (after a crash or fuel hitch), the job records intent but does **not** guess facing from GPS — run `continue` only after you have re-homed the turtle at `(0,0,0)` facing `+z`, or clear the job and start over. Kill mid-move is resumed from fuel burn; kills during a turn stop with `position uncertain - re-home the turtle`.

### 5. Orders ledger

**Config:** `title`, `currency`. Orders in `oiltech_orders.cfg`.

**Commands:** `add`, `paid <id>`, `close <id>`, `list`, `board`.

**Banking hook:** edit `integrateBanking()` at the top of `orders_ledger.lua`.

### 6. Alert receiver

**Peripherals:** wireless modem, optional speaker.

**Config:** `allowedSenders` — **required**; all other sender IDs are ignored.

```
allow add 42   # run once via startup args: alert_receiver allow add 42
```

Protocol: `oiltech_alert`.

## Rednet

| Protocol | Direction | Purpose |
|----------|-----------|---------|
| `oiltech_alert` | base → receiver | tank/stock/pump/turtle alerts |

## Fluid peripheral names (assumptions)

Create Diesel Generators / cccbridge typically expose tanks as **`fluid_storage`** peripherals on wired modems, e.g. `createdieselgenerators:oil_tank_0`, `create:fluid_tank_0`, or side names `left` / `back`. Use `discover` in each program to list actual names on your server.

## DEX5 palette

Programs call `term.setPaletteColour` / `monitor.setPaletteColour` via `lib/oiltech.lua` (`applyDex5` / `restorePalette`): near-black background, sky blue, purple, pink accents.