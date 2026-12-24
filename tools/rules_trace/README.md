# Rules traces

`tests/fixtures/rules_traces.json` holds fights played on the original TypeScript engine.
`tests/test_parity.gd` replays them on the GDScript port and compares the state after every action.

To regenerate (Git Bash, with `catacomb-cats2` installed next to this repository):

```bash
tmp=$(mktemp -d)
git -C ../catacomb-cats2 archive origin/main src | tar -x -C "$tmp"
cp tools/rules_trace/trace.test.ts "$tmp/src/"
TRACE_OUT="$PWD/tests/fixtures/rules_traces.json" \
  node ../catacomb-cats2/node_modules/vitest/vitest.mjs run --root "$tmp" --globals --testTimeout=120000 src/trace.test.ts
```

The committed fixture was generated from `catacomb-cats2` commit `be9deaa`.
