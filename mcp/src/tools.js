// Tool catalogue and handlers. Both tools only read the published snapshot.
import { diffDays, isDay, todayIn } from './chores.js';
import { DEFAULT_TIME_ZONE, MAX_HISTORY_DAYS } from './limits.js';

const read = { readOnlyHint: true, openWorldHint: false };

export const TOOLS = [
  {
    name: 'list_chores',
    description:
      'Lists the chores the Cleaning Tracker app published, with each chore’s room, current interval, last day done, due day, and whether it is overdue or snoozed today, plus when the app last published. Chore notes are never sent and are never shown. If the app has not published yet, says so.',
    inputSchema: {
      type: 'object',
      properties: {
        room: { type: 'string', description: 'Only chores in this room, for example BEDROOM.' },
        overdue_only: { type: 'boolean', description: 'Only chores that are overdue today and not snoozed.' },
      },
    },
    annotations: { title: 'Cleaning Tracker chores', ...read },
  },
  {
    name: 'chore_history',
    description:
      'Lists each time a chore was done between from and to (both days included, at most 400 days), with days_since_previous and every_days. every_days is the chore’s interval as it is right now, not as it was when an older completion happened, so days_since_previous is given beside it instead of judging old chores as late. If the app has not published yet, says so.',
    inputSchema: {
      type: 'object',
      properties: {
        from: { type: 'string', description: 'First local day, as YYYY-MM-DD, included.' },
        to: { type: 'string', description: 'Last local day, as YYYY-MM-DD, included.' },
      },
      required: ['from', 'to'],
    },
    annotations: { title: 'Cleaning Tracker chore history', ...read },
  },
];

/** Runs one tool call against `store` (the Durable Object stub). */
export async function callTool(store, name, args = {}, timeZone = DEFAULT_TIME_ZONE) {
  if (name !== 'list_chores' && name !== 'chore_history') throw new Error(`Unknown tool: ${name}`);

  const snapshot = await store.snapshot();
  if (!snapshot) {
    return 'Cleaning Tracker has not published any chores yet. The user can turn the connector on in Cleaning Tracker → Settings → AI connector.';
  }
  const { chores, publishedAt } = snapshot;
  const today = todayIn(timeZone);

  if (name === 'list_chores') {
    const { room, overdue_only: overdueOnly } = args;
    if (room !== undefined && typeof room !== 'string') throw new Error('room must be text.');
    if (overdueOnly !== undefined && typeof overdueOnly !== 'boolean') {
      throw new Error('overdue_only must be true or false.');
    }
    const wantedRoom = typeof room === 'string' ? room.trim().toLowerCase() : null;
    const rows = chores
      .map((chore) => {
        const { done, ...rest } = chore;
        const snoozed_today = chore.snoozed_until !== null && chore.snoozed_until >= today;
        const overdue = chore.due_on < today && !snoozed_today;
        return { ...rest, last_done: done.length ? done[done.length - 1] : null, overdue, snoozed_today };
      })
      .filter(
        (chore) =>
          (wantedRoom === null || chore.room.toLowerCase() === wantedRoom) && (overdueOnly !== true || chore.overdue),
      );
    return JSON.stringify({ published_at: publishedAt, today, chores: rows }, null, 2);
  }

  const { from, to } = args;
  if (!isDay(from) || !isDay(to)) throw new Error('from and to must be dates in YYYY-MM-DD.');
  if (from > to) throw new Error('from must not be after to.');
  if (diffDays(to, from) + 1 > MAX_HISTORY_DAYS) {
    throw new Error(`The history range can cover at most ${MAX_HISTORY_DAYS} days.`);
  }
  const completions = [];
  for (const chore of chores) {
    const { done } = chore;
    for (let i = 0; i < done.length; i++) {
      const date = done[i];
      if (date < from || date > to) continue;
      const previous = i > 0 ? done[i - 1] : null;
      completions.push({
        id: chore.id,
        title: chore.title,
        date,
        days_since_previous: previous === null ? null : diffDays(date, previous),
        every_days: chore.every_days,
      });
    }
  }
  completions.sort((a, b) => a.date.localeCompare(b.date) || a.id - b.id);
  return JSON.stringify({ from, to, published_at: publishedAt, completions }, null, 2);
}
