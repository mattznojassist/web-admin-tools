import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
export const SCHEDULE = Object.freeze(JSON.parse(readFileSync(resolve(HERE, "..", "schedule.json"), "utf8")));
const SCHEDULE_DAYS = new Set(SCHEDULE.weekdays);

export function nextScheduledRun(now = new Date(), timeZone = SCHEDULE.timeZone) {
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone, weekday: "short", hour: "2-digit", hourCycle: "h23", minute: "2-digit"
  });
  const candidate = new Date(now.getTime());
  candidate.setUTCMinutes(0, 0, 0);
  candidate.setUTCHours(candidate.getUTCHours() + 1);
  for (let hours = 0; hours < 24 * 8; hours += 1) {
    const parts = Object.fromEntries(formatter.formatToParts(candidate).map((part) => [part.type, part.value]));
    if (SCHEDULE_DAYS.has(parts.weekday) && Number(parts.hour) === SCHEDULE.hour && Number(parts.minute) === SCHEDULE.minute) return candidate.toISOString();
    candidate.setUTCHours(candidate.getUTCHours() + 1);
  }
  return null;
}

export function snapshotIsStale(checkedAt, now = new Date(), staleAfterHours = SCHEDULE.staleAfterHours) {
  const timestamp = Date.parse(checkedAt);
  if (!Number.isFinite(timestamp)) return true;
  return now.getTime() - timestamp > staleAfterHours * 60 * 60 * 1000;
}
