// Checks QuestieDB's quests against the game's own tables for a Forever build, and prints what differs as Markdown,
// a list to report to QuestieDB (https://github.com/Questie/QuestieDB/issues):
//
//   bun tools/data/check-questiedb.ts [Forever build] > report.md
//
// Default: the newest Forever build wago.tools has (product wowf). QuestieDB is the one the simulator loads
// (.addons/QuestieDB: keep it the latest release). Two checks:
// - IDs: QuestV2 lists quests the client knows (not all it offers: Another Power Source? is not there, so a quest
//   absent from it proves nothing). The client also carries Classic Era's own (Season of Discovery's among them), so
//   those the newest Classic Era client has are left out: what remains, Forever's additions that QuestieDB lacks, is
//   listed with what the client says of each (its quest line, its map) and whether QuestieTrace saw it turned in.
// - Experience: the game pays one of QuestXP's ten amounts for the quest's level (a row per level, a column per
//   difficulty). An amount QuestieDB gives that is none of its level's ten is wrong, or its level is; the levels
//   whose row has that amount are named.
import { resolve } from "node:path";
import { createSim } from "addonsim";

type ClientQuest = { questLine?: string | undefined; uiMapIds: Set<number> };

type DatabaseQuest = {
  questId: number;
  name: string;
  questLevel: number;
  experienceLevel: number;
  experience: number;
  isHidden: boolean;
  isUnlisted: boolean;
};

// What QuestieDB and OneMoreQuest say of every quest, one line each (a string: the result crosses as JSON)
const READ_QUESTS = `
local addon = require("addons").byName["onemorequest"].private
local Quest = G.LibQuestieDB.Quest
local experienceTable = G.LibQuestieDB.Support.Get("QuestXP").db
local lines = {}
for _, questId in ipairs(Quest.GetAllIds()) do
  local row = experienceTable[questId] or {}
  lines[#lines + 1] = table.concat({
    questId, (tostring(Quest.Get(questId, "name") or ""):gsub("[\\t\\n]", " ")), Quest.Get(questId, "questLevel") or 0,
    row[1] or 0, row[2] or 0, addon.HiddenQuests[questId] and 1 or 0, addon.UnlistedQuests[questId] and 1 or 0,
  }, "\\t")
end
return table.concat(lines, "\\n")
`;

/** The newest build wago.tools has of a product ("wowf": Forever, "wow_classic_era"). */
async function getLatestBuild(product: string): Promise<string> {
  const response = await fetch("https://wago.tools/api/builds");
  if (!response.ok) {
    throw new Error(`wago.tools builds: ${response.status} ${response.statusText}`);
  }
  const builds = (await response.json()) as Record<string, { version: string }[]>;
  const version = builds[product]?.[0]?.version;
  if (!version) {
    throw new Error(`wago.tools lists no ${product} build`);
  }
  return version;
}

/** The quest IDs QuestieTrace saw turned in on Forever: the rows of QuestieDB's xpDB-traces.lua. */
async function getTracedQuestIds(): Promise<Set<number>> {
  const path = resolve(import.meta.dir, "..", "..", ".addons/QuestieDB/support/Forever/QuestXP/xpDB-traces.lua");
  const text = await Bun.file(path).text();
  return new Set([...text.matchAll(/QuestXP\.db\[(\d+)\]/g)].map((match) => Number(match[1])));
}

function parseQuests(text: string): DatabaseQuest[] {
  return text
    .split("\n")
    .filter((line) => line !== "")
    .map((line) => {
      const [questId, name, questLevel, experienceLevel, experience, isHidden, isUnlisted] = line.split("\t");
      return {
        questId: Number(questId),
        name: name ?? "",
        questLevel: Number(questLevel),
        experienceLevel: Number(experienceLevel),
        experience: Number(experience),
        isHidden: isHidden === "1",
        isUnlisted: isUnlisted === "1",
      };
    });
}

/** The levels whose row pays this amount, as "48 (column 5)". */
function findLevelsPaying(experienceByLevel: Map<number, number[]>, experience: number): string[] {
  const levels: string[] = [];
  for (const [level, amounts] of experienceByLevel) {
    const column = amounts.indexOf(experience);
    if (column > 0) {
      levels.push(`${level} (column ${column})`);
    }
  }
  return levels;
}

/** What the client says of its quests beyond their ID: the quest line each is in, the maps its places are on. */
async function readClientQuests(sim: Awaited<ReturnType<typeof createSim>>, build: string) {
  const clientQuests = new Map<number, ClientQuest>();
  for (const row of await sim.db2("QuestV2", { build })) {
    clientQuests.set(Number(row.ID), { uiMapIds: new Set() });
  }
  const questLineNames = new Map(
    (await sim.db2("QuestLine", { build })).map((row) => [row.ID, row.Name_lang ?? ""] as const),
  );
  for (const row of await sim.db2("QuestLineXQuest", { build })) {
    const quest = clientQuests.get(Number(row.QuestID));
    if (quest) {
      quest.questLine = questLineNames.get(row.QuestLineID ?? "");
    }
  }
  for (const row of await sim.db2("QuestPOIBlob", { build })) {
    clientQuests.get(Number(row.QuestID))?.uiMapIds.add(Number(row.UiMapID));
  }
  return clientQuests;
}

const projectRoot = resolve(import.meta.dir, "..", "..");
const sim = await createSim({ project: projectRoot });
try {
  const build = process.argv[2] ?? (await getLatestBuild("wowf"));
  const eraBuild = await getLatestBuild("wow_classic_era");
  const clientQuests = await readClientQuests(sim, build);
  const eraQuestIds = new Set((await sim.db2("QuestV2", { build: eraBuild })).map((row) => Number(row.ID)));
  const tracedQuestIds = await getTracedQuestIds();
  const experienceByLevel = new Map<number, number[]>();
  for (const row of await sim.db2("QuestXP", { build })) {
    experienceByLevel.set(
      Number(row.ID),
      Array.from({ length: 10 }, (_, column) => Number(row[`Difficulty_${column}`])),
    );
  }

  const evaluated = await sim.eval(READ_QUESTS);
  if (!evaluated.ok || typeof evaluated.result !== "string") {
    throw new Error(`Could not read QuestieDB in the simulator: ${evaluated.error ?? "no result"}`);
  }
  const quests = parseQuests(evaluated.result);
  const questById = new Map(quests.map((quest) => [quest.questId, quest]));
  const version = await sim.eval('return G.C_AddOns.GetAddOnMetadata("QuestieDB", "Version")');

  const missingFromDatabase = [...clientQuests.keys()]
    .filter((questId) => !questById.has(questId) && !eraQuestIds.has(questId))
    .sort((first, second) => first - second);
  const describeMissing = (questId: number): string => {
    const quest = clientQuests.get(questId);
    const facts = [
      quest?.questLine ? `quest line "${quest.questLine}"` : "",
      quest?.uiMapIds.size ? `map ${[...quest.uiMapIds].join(", ")}` : "",
      tracedQuestIds.has(questId) ? "turned in by players (QuestieTrace)" : "",
    ].filter((fact) => fact !== "");
    return facts.length > 0 ? `- ${questId}: ${facts.join("; ")}` : `- ${questId}`;
  };
  const describedMissing = missingFromDatabase.filter((questId) => describeMissing(questId) !== `- ${questId}`);
  const bareMissing = missingFromDatabase.filter((questId) => describeMissing(questId) === `- ${questId}`);
  const wrongExperience = quests.filter((quest) => {
    const amounts = experienceByLevel.get(quest.experienceLevel);
    return quest.experience > 0 && amounts !== undefined && !amounts.includes(quest.experience);
  });
  const otherLevel = quests.filter(
    (quest) =>
      quest.experience > 0 &&
      quest.questLevel > 0 &&
      quest.experienceLevel > 0 &&
      quest.questLevel !== quest.experienceLevel,
  );

  const lines: string[] = [
    `# QuestieDB ${version.result ?? "?"} against the Forever client ${build}`,
    "",
    `The client's QuestV2 has ${clientQuests.size} quests, QuestieDB ${quests.length}. Quests the Classic Era client ` +
      `${eraBuild} also has are left out below: Classic's own, Season of Discovery's among them.`,
    "",
    `## Forever's quests in the client, not in QuestieDB (${missingFromDatabase.length})`,
    "",
    "The client has no names for them. Some may be hidden quests the game uses as flags, or not out yet.",
    "",
    ...describedMissing.map(describeMissing),
    "",
    bareMissing.length > 0 ? `Nothing more known of: ${bareMissing.join(", ")}` : "",
    "",
    `## Experience that no difficulty pays at its level (${wrongExperience.length})`,
    "",
    "The amount is not one of QuestXP's ten for the level QuestieDB's QuestXP gives. Levels that pay it are named.",
    "",
    "| Quest | Name | Level | Experience | Levels that pay it |",
    "|---|---|---|---|---|",
    ...wrongExperience.map((quest) => {
      const levels = findLevelsPaying(experienceByLevel, quest.experience).join(", ") || "none";
      return `| ${quest.questId} | ${quest.name} | ${quest.experienceLevel} | ${quest.experience} | ${levels} |`;
    }),
    "",
    `## The quest's level differs from its experience row's level (${otherLevel.length})`,
    "",
    "| Quest | Name | questLevel | QuestXP level | Experience fits questLevel |",
    "|---|---|---|---|---|",
    ...otherLevel.map((quest) => {
      const fits = experienceByLevel.get(quest.questLevel)?.includes(quest.experience) ? "yes" : "no";
      return `| ${quest.questId} | ${quest.name} | ${quest.questLevel} | ${quest.experienceLevel} | ${fits} |`;
    }),
  ];
  console.log(lines.join("\n"));
} finally {
  await sim.close();
}
