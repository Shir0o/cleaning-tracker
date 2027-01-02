// The Cleaning Tracker app's side, behind CLEANING_SYNC_TOKEN. AI apps never reach these.
//   PUT    /sync   replace the published snapshot
//   DELETE /sync   erase the snapshot and disconnect every AI app
import { hasSyncToken } from './auth.js';
import { OWNER } from './consent.js';
import { publishedChore } from './chores.js';
import { MAX_CHORES, MAX_SNAPSHOT_BYTES } from './limits.js';

export async function handleSync(request, env, store) {
  if (!(await hasSyncToken(request, env))) return json({ error: 'The sync token was not accepted.' }, 401);

  const route = `${request.method} ${new URL(request.url).pathname}`;
  switch (route) {
    case 'PUT /sync': {
      const raw = (await body(request))?.chores;
      if (!Array.isArray(raw)) return json({ error: 'Expected { chores: [...] }.' }, 400);
      if (raw.length > MAX_CHORES) {
        return json({ error: `The connector holds at most ${MAX_CHORES} chores.` }, 413);
      }
      let chores;
      try {
        chores = raw.map(publishedChore);
      } catch (error) {
        return json({ error: error.message }, 400);
      }
      const seen = new Set();
      for (const chore of chores) {
        if (seen.has(chore.id)) return json({ error: 'A chore id appears more than once.' }, 400);
        seen.add(chore.id);
      }
      const size = new TextEncoder().encode(JSON.stringify(chores)).length;
      if (size > MAX_SNAPSHOT_BYTES) return json({ error: 'The snapshot is larger than 1.5 MB.' }, 413);
      return json({ chores: chores.length, publishedAt: await store.publish(chores) });
    }
    case 'DELETE /sync':
      await store.erase();
      return json({ erased: true, disconnected: await revokeGrants(env.OAUTH_PROVIDER) });
    default:
      return json({ error: 'Not found.' }, 404);
  }
}

async function revokeGrants(helpers) {
  // Listed in full before revoking: KV can keep listing a grant for a while
  // after it is gone, so listing again until none are left might not end.
  const ids = [];
  let cursor;
  do {
    const page = await helpers.listUserGrants(OWNER, { cursor });
    ids.push(...page.items.map((grant) => grant.id));
    cursor = page.cursor;
  } while (cursor);
  for (const id of ids) await helpers.revokeGrant(id, OWNER);
  return ids.length;
}

async function body(request) {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

const json = (value, status = 200) => Response.json(value, { status, headers: { 'cache-control': 'no-store' } });
