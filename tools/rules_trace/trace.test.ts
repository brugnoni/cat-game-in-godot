// Plays random fights on the original TypeScript engine and records an MD5 of the
// state after every action. tests/test_parity.gd replays them on the GDScript port.
// See tools/rules_trace/README.md.
import { createHash } from "node:crypto";
import { writeFileSync } from "node:fs";
import * as g from "./game";
import { mulberry32 } from "./engine/state";

const snake = (v: any): any =>
  Array.isArray(v)
    ? v.map(snake)
    : v && typeof v === "object"
      ? Object.fromEntries(
          Object.keys(v)
            .filter((k) => v[k] !== undefined)
            .sort()
            .map((k) => [k.replace(/[A-Z]/g, (c) => "_" + c.toLowerCase()), snake(v[k])]),
        )
      : v;

const UNIT = ["id", "hp", "maxHp", "guard", "guardTurns", "fury", "furyTurns", "curse", "curseTurns",
  "armor", "reflect", "reflectTurns", "burn", "burnTurns", "wardTurns", "energy", "bonusEnergy",
  "cooldowns", "smoke", "marked", "mark", "phase2", "blowDue", "plan"];

function view(run: g.Run) {
  const unit = (u: any) => Object.fromEntries(UNIT.filter((k) => u[k] !== undefined).map((k) => [k, u[k]]));
  const actor = g.currentUnit(run);
  const all = [...run.party, ...run.enemies];
  return snake({
    boons: run.boons, boonOffer: run.boonOffer, boonRng: run.boonRng, keptFishbones: run.keptFishbones,
    skills: run.party.map((u) => u.abilities),
    status: run.status, rng: run.rng, critRng: run.critRng, round: run.round, turn: run.turn,
    room: run.room, order: run.order, uses: run.uses, roomUses: run.roomUses,
    tauntId: run.tauntId ?? "", roar: run.roar ?? 0, fishbones: run.fishbones,
    log: run.log.filter((l) => !/^(Room gold|Gear found):/.test(l)).slice(-40),
    events: run.events,
    party: run.party.map(unit),
    enemies: run.enemies.map(unit),
    intents: run.enemies.map((e) => g.enemyIntent(run, e) ?? {}),
    // What the interface asks about the current cat.
    options: (actor?.abilities ?? []).map((a) => ({
      why: g.abilityUnavailableReason(run, a) ?? "",
      targets: all.map((t) => g.abilityTargetUnavailableReason(run, a, t.id) ?? ""),
      reach: g.abilityReach(run, a, "e1").map((u) => u.id),
      damage: run.enemies.map((e) => g.damagePreview(run, actor!, a, e).damage),
    })),
  });
}
const hash = (run: g.Run) => createHash("md5").update(JSON.stringify(view(run))).digest("hex");

it("records traces", () => {
  let state = 2024;
  const rand = (n: number) => {
    const [next, value] = mulberry32(state);
    state = next;
    return Math.floor(value * n);
  };
  const pick = <T>(list: readonly T[]) => list[rand(list.length)]!;
  const take = <T>(list: readonly T[], n: number) => {
    const rest = [...list];
    return Array.from({ length: n }, () => rest.splice(rand(rest.length), 1)[0]!);
  };
  const traces = [];
  for (let n = 0; n < 240; n++) {
    const party = take(g.CATS, 3);
    const skills = Object.fromEntries(party.map((c) => [c.id, take(c.abilities.slice(1), 2).map((a) => a.id)]));
    const progress = { ...g.initialProgress(), skills };
    const trace = {
      seed: rand(2 ** 31), party: party.map((c) => c.id), skills,
      crit: n % 2 === 1,
      // Sturdy cats in two traces of three, so fights reach the later rooms and the boss.
      hp: n % 3 === 0 ? 0 : n % 3 === 1 ? 150 : 600,
      steps: [] as string[][],
    };
    let run = g.createRun(progress, trace.party, trace.seed, {
      crit: trace.crit ? "on" : "off", boons: true, map: true,
    });
    // The port only offers an Elite or a Campfire on each step.
    const step0: g.Run["map"][number] = { nodes: [{ kind: "elite" }, { kind: "stop", stop: "campfire" }] };
    run.map = [step0, step0];
    if (trace.hp) for (const c of run.party) c.hp = c.maxHp = trace.hp;
    trace.steps.push(["start", hash(run)]);
    for (let i = 0; i < 400 && run.status !== "victory" && run.status !== "defeat"; i++) {
      let step: string[];
      if (run.status === "map") {
        const index = rand(2);
        step = ["choose_node", String(index)];
        run = g.chooseNode(run, index);
      } else if (run.status === "campfire") {
        const study = rand(2) === 0;
        step = [study ? "study" : "rest"];
        run = study ? g.study(run) : g.rest(run);
      } else if (run.status === "boon") {
        const name = pick(run.boonOffer);
        step = ["pick_boon", name];
        run = g.pickBoon(run, name);
      } else if (run.status === "reward") {
        step = ["next_room"];
        run = g.nextRoom(run);
      } else {
        const actor = g.currentUnit(run)!;
        const moves = actor.abilities
          .filter((a) => !g.abilityUnavailableReason(run, a))
          .flatMap((a) =>
            [...run.party, ...run.enemies]
              .filter((t) => !g.abilityTargetUnavailableReason(run, a, t.id))
              .map((t) => [a.id, t.id]),
          );
        if (!moves.length || rand(12) === 0) {
          step = ["end_turn"];
          run = g.endTurn(run);
        } else {
          const [ability, target] = pick(moves) as [string, string];
          step = ["act", ability, target];
          run = g.act(run, ability, target);
        }
      }
      trace.steps.push([...step, hash(run)]);
    }
    traces.push({ ...trace, end: run.status, room: run.room });
  }
  writeFileSync(process.env.TRACE_OUT!, JSON.stringify(traces));
  const count = (s: string) => traces.filter((t) => t.end === s).length;
  console.log("victory", count("victory"), "defeat", count("defeat"), "steps", traces.reduce((a, t) => a + t.steps.length, 0));
});
