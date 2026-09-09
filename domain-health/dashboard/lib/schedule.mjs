const SCHEDULE_DAYS = new Set(["Mon", "Wed", "Fri"]);

export function nextScheduledRun(now = new Date(), timeZone = "America/New_York") {
  const formatter = new Intl.DateTimeFormat("en-US", {
    timeZone, weekday: "short", hour: "2-digit", hourCycle: "h23", minute: "2-digit"
  });
  const candidate = new Date(now.getTime());
  candidate.setUTCMinutes(0, 0, 0);
  candidate.setUTCHours(candidate.getUTCHours() + 1);
  for (let hours = 0; hours < 24 * 8; hours += 1) {
    const parts = Object.fromEntries(formatter.formatToParts(candidate).map((part) => [part.type, part.value]));
    if (SCHEDULE_DAYS.has(parts.weekday) && parts.hour === "15" && parts.minute === "00") return candidate.toISOString();
    candidate.setUTCHours(candidate.getUTCHours() + 1);
  }
  return null;
}
