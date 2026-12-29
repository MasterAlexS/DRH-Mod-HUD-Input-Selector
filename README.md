# HUD Input Selector

A mod for [Dungeon Rampage Haxe](https://github.com/Tutez64/Dungeon-Rampage-Haxe) that gives you full control over button prompts, key bindings display, and controller icon styles across the entire HUD and town/dungeon overlays.

<!-- drh:show -->
### Features

Take control of how button prompts are displayed across the entire in-game HUD:

1. **BUTTONS USED**:
   - **Default**: Displays the primary key bindings configured in game controls.
   - **Alt**: Displays your alternate key bindings configured in game controls (falling back cleanly to primary if an alternate key isn't bound).

2. **BUTTON PROMPTS**:
   - **Auto Detect**: Dynamically switches prompts based on your last active input device (keyboard/mouse vs. controller buttons or analog stick movement) while ignoring spoofed controller inputs and Steam On-Screen Keyboard focus.
   - **Keyboard**: Forces keyboard prompts across the HUD, menus, and revive overlays at all times.
   - **Controller**: Forces controller glyphs across the HUD, menus, and revive overlays at all times.

3. **CONTROLLER STYLE**:
   - **Auto Detect**: Uses Steam Input / game-detected controller icons while preserving your live Steam Input remappings.
   - **16 Console Styles**: DualSense, DualShock 4, Xbox Series/One, Xbox 360, Nintendo Switch, Steam Deck, DualShock 3, Xbox One, Steam Controller, Wii U, Wii, PS Vita, PS Move, Google Stadia, Amazon Luna, Ouya.

4. **KEYBOARD STYLE**:
   - **Text**: Clean text labels matching your configured keys.
   - **Dark Keys**: Graphical keycap prompts on a dark background.
   - **Light Keys**: Graphical keycap prompts on a light background.

5. **MOUSE SWITCHES HUD**:
   - Toggle whether mouse cursor movement in Auto Detect mode automatically switches HUD prompts back to Keyboard.

6. **FULL HUD & OVERLAY COVERAGE**:
   - **Action Bar & Potions**: All skill slots and consumables (including dimmed disabled-potion state) display styled keycaps, controller glyphs, or text labels.
   - **Dungeon Buster**: Displays `PRESS [GLYPH]` in Controller or Dark/Light keycap mode, or `PRESS <KEY>` in Text mode.
   - **Top-Right Buttons**: Displays Esc / Options keycaps or Menu / View gamepad glyphs on Close `[X]` and Settings Gear buttons.
   - **Chat Log, Scrollbar & Steam OSK**: Displays styled prompt icons on the Chat `LOG` button, Steam On-Screen Keyboard send button, and chat log scrollbar arrows (`LB` / `RB`).
   - **Revive Ally & Spectate**: Dynamically updates both downed-ally `REVIVE` world prompts and the `SPECTATE` ally button without leaving stale or missing icons.
   - **Town & Inventory Equip Menus**: Applies your prompt mode and style across Hero Weapon Picker, Stacks Picker, and Equip-to-Slot popups.

### Transitions & Persistence
- Prompts stay synced seamlessly across dungeon floors, respawns, town transitions, and resolution/fullscreen changes.
- Configured through **Settings -> MODS** and saved automatically across game restarts.
<!-- /drh:show -->
