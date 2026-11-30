// Builds OneMoreQuest's HiddenQuests.lua: the quests the quest database knows that the game does not offer as it
// says, from Questie's blacklist evaluated for the Forever client, checked against what QuestieDB's traces saw.
//
//   bun tools/data/make-hidden-quests.ts [bundle tag] [addon folder]
//
// Defaults: Questie's latest release (a bundle such as "bundle/v12.16.0+v1.1.7", which names the Questie and the
// QuestieDB versions released together), and addons/OneMoreQuest. Read from GitHub:
// - Questie's Database/Corrections/QuestieQuestBlacklist.lua, evaluated by LuaJIT as Questie does on Forever
//   (Era content, Questie.IsForever; entries false there dropped, as Questie's BlacklistFilter does);
// - QuestieDB's trace corrections (src/corrections/Forever/traces), what QuestieTrace's recordings saw on Forever:
//   foreverQuestTraces.lua (a quest's name, objectives, giver, seen in players' logs and offers) and
//   foreverQuestRelationTraces.lua (how quests were offered, taken and handed in, one note per relation).
//
// Questie marks a quest true (not in the game) or HIDE_ON_MAP (real, but its giver is not marked on the map: the
// fishing tournament's, a chicken's CLUCK!). A quest marked true that the traces saw as a quest of its own is in the
// game after all: it goes with the HIDE_ON_MAP ones, which OneMoreQuest leaves unlisted until their giver offers
// them. Seeing it completed is not enough: the server completes some quests together with a sister version that is
// the one offered ("the server completes it and 6071 together": The Hunter's Path), and quest experience is recorded
// for those too.
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const projectRoot = resolve(import.meta.dir, "..", "..");
const [tagArg, addonArg] = process.argv.slice(2);
const addon = resolve(addonArg ?? join(projectRoot, "addons", "OneMoreQuest"));

// Questie's blacklist module needs only these of Questie: how Forever is told apart, and the expansions' order
const EVALUATE_BLACKLIST = `
local path = ...
local modules = {
  Expansions = { Era = 1, Tbc = 2, Wotlk = 3, Cata = 4, MoP = 5, Current = 1 },
  ContentPhases = { activePhases = {} },
}
QuestieLoader = {
  CreateModule = function(_, name) modules[name] = modules[name] or {} return modules[name] end,
  ImportModule = function(_, name) modules[name] = modules[name] or {} return modules[name] end,
}
Questie = { IsForever = true, DEBUG_DEVELOP = 0, Debug = function() end }
dofile(path)
local blacklist = modules.QuestieQuestBlacklist
for questId, value in pairs(blacklist:Load()) do
  if value ~= false then io.write(questId, "\\t", tostring(value), "\\n") end
end
for questId in pairs(blacklist.AQWarEffortQuests or {}) do
  io.write(questId, "\\taq\\n")
end
`;

async function fetchText(url: string): Promise<string> {
  const response = await fetch(url);
  if (!response.ok) {
    throw new Error(`${url}: ${response.status} ${response.statusText}`);
  }
  return response.text();
}

async function getLatestBundleTag(): Promise<string> {
  const response = await fetch("https://api.github.com/repos/Questie/Questie/releases/latest");
  if (!response.ok) {
    throw new Error(`Questie's latest release: ${response.status} ${response.statusText}`);
  }
  const release = (await response.json()) as { tag_name?: string };
  if (!release.tag_name) {
    throw new Error("Questie's latest release has no tag");
  }
  return release.tag_name;
}

/** Splits "bundle/v12.16.0+v1.1.7" into Questie's tag and QuestieDB's. */
function parseBundleTag(tag: string): { questieTag: string; questieDbTag: string } {
  const match = /^(?:bundle\/)?(v[\d.]+)\+(v[\d.]+)$/.exec(tag);
  if (!match?.[1] || !match[2]) {
    throw new Error(`Not a Questie bundle tag (bundle/v12.16.0+v1.1.7): ${tag}`);
  }
  return { questieTag: match[1], questieDbTag: match[2] };
}

function evaluateBlacklist(source: string): Map<number, string> {
  const folder = mkdtempSync(join(tmpdir(), "omq-hidden-quests-"));
  try {
    const blacklistPath = join(folder, "QuestieQuestBlacklist.lua");
    const scriptPath = join(folder, "evaluate.lua");
    writeFileSync(blacklistPath, source);
    writeFileSync(scriptPath, EVALUATE_BLACKLIST);
    const result = Bun.spawnSync(["luajit", scriptPath, blacklistPath]);
    if (result.exitCode !== 0) {
      throw new Error(`LuaJIT could not evaluate Questie's blacklist: ${result.stderr.toString()}`);
    }
    const values = new Map<number, string>();
    for (const line of result.stdout.toString().split("\n")) {
      const [questId, value] = line.split("\t");
      if (questId && value) {
        values.set(Number(questId), value);
      }
    }
    return values;
  } finally {
    rmSync(folder, { recursive: true, force: true });
  }
}

// The one relation note that says nothing of the quest being offered or taken: the server completing it alongside
// another quest (a sister version's twin)
const COMPLETED_TOGETHER = /^the server completes it and [\d, ]+ together/;

/**
 * The quests the traces saw as quests of their own: an entry in the quest traces (its name, objectives or giver
 * observed), or a relation note other than being completed together with another quest. One the server completes
 * together with another is left out whatever else was seen: Questie's duplicates (The Captain's Cutlass, the
 * Sparklematic's versions) and twins are completed so, and their being seen does not gainsay Questie. A relation
 * block opens with "[questId] = {" (commented out when QuestieDB does not apply it) and each note reads
 * "Assumption: <clause> (<signals>); <clause> (<signals>)".
 */
function readQuestsSeen(questTraces: string, relationTraces: string): Set<number> {
  const seen = new Set([...questTraces.matchAll(/^ {8}\[(\d+)\] = \{/gm)].map((match) => Number(match[1])));
  const completedTogether = new Set<number>();
  let questId = 0;
  for (const line of relationTraces.split("\n")) {
    const opening = /^\s*(?:-- )?\[(\d+)\] = \{/.exec(line);
    if (opening) {
      questId = Number(opening[1]);
      continue;
    }
    // (the signals in brackets are split by "; " too: they go first)
    const note = /Assumption: (.*)$/.exec(line)?.[1]?.replace(/\([^)]*\)/g, "");
    for (const clause of note?.split(";").map((text) => text.trim()) ?? []) {
      if (!questId || clause === "") {
        continue;
      }
      (COMPLETED_TOGETHER.test(clause) ? completedTogether : seen).add(questId);
    }
  }
  return new Set([...seen].filter((seenQuestId) => !completedTogether.has(seenQuestId)));
}

/** The quest IDs as lines of at most 116 characters, for a Lua long string. */
function formatIds(questIds: number[]): string {
  const lines: string[] = [];
  let line = "";
  for (const questId of [...questIds].sort((first, second) => first - second)) {
    const item = `${questId},`;
    if (line.length + item.length > 116) {
      lines.push(line);
      line = "";
    }
    line += item;
  }
  if (line) {
    lines.push(line);
  }
  return lines.join("\n");
}

const bundleTag = tagArg ?? (await getLatestBundleTag());
const { questieTag, questieDbTag } = parseBundleTag(bundleTag);
const blacklist = evaluateBlacklist(
  await fetchText(
    `https://raw.githubusercontent.com/Questie/Questie/${questieTag}/Database/Corrections/QuestieQuestBlacklist.lua`,
  ),
);
const tracesUrl = `https://raw.githubusercontent.com/Questie/QuestieDB/${questieDbTag}/src/corrections/Forever/traces`;
const tracedQuestIds = readQuestsSeen(
  await fetchText(`${tracesUrl}/foreverQuestTraces.lua`),
  await fetchText(`${tracesUrl}/foreverQuestRelationTraces.lua`),
);
// An event's quests stay with the hidden ones whatever the traces saw: Events offers each while its event runs
const eventQuests = await Bun.file(join(addon, "Data", "EventQuests.lua")).text();
const eventQuestIds = new Set([...eventQuests.matchAll(/\[(\d+)\] = "/g)].map((match) => Number(match[1])));

const hidden: number[] = [];
const unlisted: number[] = [];
const seenInTraces: number[] = [];
const aqWarEffort: number[] = [];
for (const [questId, value] of blacklist) {
  if (value === "aq") {
    aqWarEffort.push(questId);
  } else if (value === "HIDE_ON_MAP") {
    unlisted.push(questId);
  } else if (tracedQuestIds.has(questId) && !eventQuestIds.has(questId)) {
    unlisted.push(questId);
    seenInTraces.push(questId);
  } else {
    hidden.push(questId);
  }
}

const file = `local _, ns = ...

-- GENERATED by tools/data/make-hidden-quests.ts from Questie ${questieTag} and QuestieDB ${questieDbTag}. Do not edit by
-- hand: run it again.
--
-- Which quests the quest database knows that the game does not offer as it says. Questie's work
-- (https://github.com/Questie/Questie, GPL-3.0): its Database/Corrections/QuestieQuestBlacklist.lua, evaluated for the
-- Forever client (Classic Era content, Questie.IsForever). QuestieDB does not carry it.

-- Not in the game: duplicates, quests never put in, removed ones, and world-event quests whose event may not be
-- running (Events offers those while it runs).
local IDS = [[
${formatIds(hidden)}
]]

-- In the game, but not to be listed or marked until their giver offers them: Questie's HIDE_ON_MAP (the fishing
-- tournament's, a chicken's CLUCK!), and the quests it marks as not in the game that QuestieDB's traces saw offered or
-- taken on Forever, ${seenInTraces.length} of them:
${formatIds(seenInTraces)
  .replace(/,$/, ".")
  .split("\n")
  .map((line) => `-- ${line}`)
  .join("\n")}
local UNLISTED_IDS = [[
${formatIds(unlisted)}
]]

-- The Ahn'Qiraj War Effort's quests: the realm-wide drive to open the gates, a one-time world event over on every
-- realm (the cities' Commendation Signets among them, whose officers Forever does not have). Questie's
-- QuestieQuestBlacklist.AQWarEffortQuests. As in Questie, hidden unless the player asks for them (settings
-- shouldShowAQWarEffort).
local AQ_WAR_EFFORT_IDS = [[
${formatIds(aqWarEffort)}
]]

---@param ids string Quest IDs, separated by commas
---@return table<number, boolean> quests
local function readIds(ids)
    local quests = {}
    for questId in ids:gmatch("%d+") do
        quests[tonumber(questId)] = true
    end
    return quests
end

---@type table<number, boolean>
ns.HiddenQuests = readIds(IDS)
---@type table<number, boolean>
ns.UnlistedQuests = readIds(UNLISTED_IDS)
---@type table<number, boolean>
ns.AQWarEffortQuests = readIds(AQ_WAR_EFFORT_IDS)
`;

const output = join(addon, "Data", "HiddenQuests.lua");
writeFileSync(output, file);
console.log(
  `${output}: from Questie ${questieTag} and QuestieDB ${questieDbTag}, ${hidden.length} not in the game, ` +
    `${unlisted.length} unlisted (${seenInTraces.length} of them seen in traces), ${aqWarEffort.length} of the War Effort`,
);
