// The data boundary. Everything the connector stores or shows about a chore
// goes through here: exactly these seven fields, and nothing else.
import { DEFAULT_TIME_ZONE } from './limits.js';

const DAY = /^(\d{4})-(\d{2})-(\d{2})$/;

/** Whether `value` is a real calendar date written as YYYY-MM-DD. */
export function isDay(value) {
  if (typeof value !== 'string') return false;
  const match = DAY.exec(value);
  if (!match) return false;
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  if (month < 1 || month > 12 || day < 1) return false;
  const date = new Date(Date.UTC(year, month - 1, day));
  return date.getUTCFullYear() === year && date.getUTCMonth() === month - 1 && date.getUTCDate() === day;
}

/** Whole days since 1970-01-01 for a YYYY-MM-DD day. */
export function dayNumber(day) {
  const [year, month, date] = day.split('-').map(Number);
  return Math.round(Date.UTC(year, month - 1, date) / 86_400_000);
}

export function diffDays(later, earlier) {
  return dayNumber(later) - dayNumber(earlier);
}

/** Today's date in the connector's TIME_ZONE, or the default when it is unset. */
export function todayIn(timeZone, now = new Date()) {
  const zone = typeof timeZone === 'string' && timeZone ? timeZone : DEFAULT_TIME_ZONE;
  try {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: zone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
    }).formatToParts(now);
    const value = Object.fromEntries(parts.map((part) => [part.type, part.value]));
    return `${value.year}-${value.month}-${value.day}`;
  } catch {
    return todayIn(DEFAULT_TIME_ZONE, now);
  }
}

function textField(value, name) {
  if (typeof value !== 'string') throw new Error(`${name} must be text.`);
  return value.trim();
}

/** The seven fields as the app sends them; anything else in the input is dropped. */
export function publishedChore(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) throw new Error('Every chore must be an object.');
  if (!Number.isInteger(raw.id) || raw.id <= 0) throw new Error('Every chore needs an integer id.');
  const title = textField(raw.title, 'title');
  const room = textField(raw.room, 'room');
  if (!Number.isInteger(raw.every_days) || raw.every_days < 1) {
    throw new Error('every_days must be a positive whole number.');
  }
  if (!isDay(raw.due_on)) throw new Error('due_on must be a date in YYYY-MM-DD.');
  const snoozedUntil = raw.snoozed_until ?? null;
  if (snoozedUntil !== null && !isDay(snoozedUntil)) {
    throw new Error('snoozed_until must be a date in YYYY-MM-DD or null.');
  }
  if (!Array.isArray(raw.done)) throw new Error('done must be a list of dates.');
  for (const day of raw.done) {
    if (!isDay(day)) throw new Error('done must contain dates in YYYY-MM-DD.');
  }
  return {
    id: raw.id,
    title,
    room,
    every_days: raw.every_days,
    due_on: raw.due_on,
    snoozed_until: snoozedUntil,
    done: [...new Set(raw.done)].sort(),
  };
}
