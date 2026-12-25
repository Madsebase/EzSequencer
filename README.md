# EzSequencer

Visual one-button rotation and macro sequencer built from the ground up for **World of Warcraft: Forever (`Interface: 16001`)**.

`EzSequencer` pairs a GSE-grade secure execution engine with a clean, single-window visual builder – no nested AST blocks, no Lua variable scripting, and no broken `/click` stub macros.

## Key Features

- **Visual Row Builder & Categorized Picker**: Pick spells (with optional Classic rank pinning for downranking) and usable equipped/bag items from a single searchable list, or drag directly from your spellbook and bags.
- **Stateless Modifier Overlays**: Tag any row with `Shift`, `Ctrl`, or `Alt`. Modifier abilities fire immediately whenever held without consuming or advancing your underlying rotation step, and bound action buttons dynamically preview the held modifier spell.
- **Spam-Safe Sweep Throttling (`Every N`)**: Throttle periodic DoTs and buffs by rotation sweeps (`Every: 2–99`) instead of `/castsequence reset=X` inactivity timers that starve under continuous button mashing. Resets automatically on combat end and optional target switches.
- **Strict Sub-Sequences (`Chain to Previous`)**: Group setup-payoff combos into cast-confirmed `reset=combat` chains inside an otherwise non-blocking rotation.
- **Sequential & Priority Stepping**: Cycle evenly (`1..N`) or weight top-priority abilities via pyramid stepping (`1, 1–2, 1–3, ...`).
- **Dual Binding Model (Forever `16001` Native)**:
  1. **Existing Action Bar Overrides**: Drag a sequence onto (or Alt+Right-Click) any empty Blizzard, Dominos, Bartender4, or ElvUI action bar button. Taint-free `SecureHandlerBaseTemplate` arming automatically yields to vehicles, possess bars, and real slot actions.
  2. **Dedicated `Bindings.xml` Slots (`EzSeqButton1–12`)**: Optional movable mini bar compatible with WoW's native Key Bindings and Quick Keybind Mode – works even when hidden (`Alpha 0`).
- **Live Combat Visuals**: Updates the next ready spell's icon, cooldown swipe, charge/reagent count, out-of-mana/usability tint, out-of-range hotkey indicator, proc glow, and rank-aware tooltip on every press (`issecretvalue`-safe).
- **Share Strings (`EZS1:...`)**: Checksummed Base64 export/import strings (plus legacy `AS...` import support).

## Commands

- `/ezs` or `/ezseq` – Toggle the `EzSequencer` editor
- `/ezs bar` – Toggle the dedicated `EzSequencer` bar
- `/ezs reset` – Reset all sequence executors out of combat
- Minimap button & WoW Addon Compartment menu entry included

## Development & Validation

```powershell
python tests/test_addon.py
```

## License

MIT
