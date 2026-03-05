# Ethos Flight Training

Ethos Flight Training is a FrSky Ethos training-game project focused on real stick discipline for aerobatic maneuvers.

Current games:

- Rolling Harrier
- Rifle Roll
- Rolling No Name

## Project Layout

- `src/ethos-flight-training/main.lua` - system tool entrypoint
- `src/ethos-flight-training/games/rolling-harrier/game.lua` - rolling-harrier game wrapper
- `src/ethos-flight-training/games/rifle-roll/game.lua` - rifle-roll game wrapper
- `src/ethos-flight-training/games/rolling-no-name/game.lua` - rolling-no-name game wrapper
- `src/ethos-flight-training/games/shared/trainer-core.lua` - shared trainer engine
- `.vscode` - deploy scripts/tasks/launch configuration
- `.github/workflows` - PR/snapshot/release ZIP automation
- `deploy.json` - deploy target config (`tgt_name = ethos-flight-training`)

Original reference script is retained under:

- `Jims-Rolling-Harrier-Trainer-main/`

## Runtime Path

Deploy copies:

- `src/ethos-flight-training/*` -> `/scripts/ethos-flight-training/*`

Entry point:

- `/scripts/ethos-flight-training/main.lua`

## VS Code Deploy Tasks

- `Deploy & Launch [SIM]`
- `Deploy Radio`
- `Deploy Radio [Fast]`
- `Deploy Radio + Serial Debug`
- `Deploy Radio + Serial Debug [Fast]`

Language setting key:

- `ethosflighttraining.deploy.language`

## Controls

- Menu: choose game tile to launch
- In game, long `PAGE`: open per-game settings/config page
- In game, short/long `Enter`: reset current run
- `Exit`: close tool

Stick mapping (default Ethos analog members):

- Aileron: roll direction detection
- Elevator + Rudder: sequence training inputs

Settings page options (per game):

- Rudder threshold
- Elevator threshold
- Center deadband
- Roll intent threshold
- Overshoot limit (`0` disables)
- Step timeout (`x0.1s`, `0` disables)
- Step hold (`x0.1s`, `0` disables; used by maneuvers that define a hold step)
- Reset best streak

## Release tags

- Snapshot builds: `snapshot/<version>`
- Release builds: `release/<version>`

-----
Like what you see.  Consider donating..

[![Donate](https://raw.githubusercontent.com/robthomson/ethos-arcade/main/.github/gfx/paypal-donate-button.png)](https://www.paypal.com/donate/?hosted_button_id=SJVE2326X5R7A)
