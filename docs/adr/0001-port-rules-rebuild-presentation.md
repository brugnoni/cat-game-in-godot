# Port the rules, rebuild the presentation

The game starts from `catacomb-cats2`, a finished browser roguelite whose rules engine is pure and tested but whose presentation is flat. The first Godot version keeps its combat rules and numbers unchanged, so the original tests can verify the port. Everything the player sees (scene, camera, animation, interface) is designed anew in a dungeon with real depth.

## Considered Options

- Replicate the browser game in Godot, screens included: rejected because it would look the same and gain nothing from an engine.
- Redesign rules and presentation together: rejected because a wrong result could come from either, with nothing to compare against.

## Consequences

- The layout of the browser screens is not a reference for the new interface.
- Rule changes wait until the port is verified.
- `catacomb-cats2` is read-only from here.
