// Runs the real Worker in workerd: OAuth, MCP, the sync endpoints and storage.
import assert from 'node:assert/strict';
import { createHash, randomBytes } from 'node:crypto';
import { after, before, beforeEach, test } from 'node:test';
import { createTestHarness } from 'wrangler';
import { open, seal, storageKey } from '../src/crypto.js';
import { publishedChore } from '../src/chores.js';
import { MAX_CHORES } from '../src/limits.js';

let ORIGIN;
const PASSWORD = 'correct horse battery';
const TOKEN = 'test-sync-token-0123456789-0123456789';
const REDIRECT = 'https://claude.ai/api/mcp/auth_callback';
const TIME_ZONE = 'America/Los_Angeles';

const server = createTestHarness({
  root: new URL('..', import.meta.url).pathname,
  workers: [
    { configPath: './wrangler.toml', secrets: { MCP_ACCESS_PASSWORD: PASSWORD, CLEANING_SYNC_TOKEN: TOKEN } },
  ],
});

function today() {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: TIME_ZONE,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(new Date());
  const value = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  return `${value.year}-${value.month}-${value.day}`;
}

function addDays(day, days) {
  const [year, month, date] = day.split('-').map(Number);
  return new Date(Date.UTC(year, month - 1, date + days)).toISOString().slice(0, 10);
}

const chore = (fields = {}) => ({
  id: 1,
  title: 'Vacuum',
  room: 'BEDROOM',
  every_days: 7,
  due_on: today(),
  snoozed_until: null,
  done: [],
  ...fields,
});

const call = (path, init) => server.fetch(`${ORIGIN}${path}`, { redirect: 'manual', ...init });

const app = (method, path, body, token = TOKEN) =>
  call(path, {
    method,
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  });

const publish = (chores = [chore()]) => app('PUT', '/sync', { chores });

async function authorizeUrl() {
  const registered = await call('/register', {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ client_name: 'Claude', redirect_uris: [REDIRECT], token_endpoint_auth_method: 'none' }),
  });
  const { client_id } = await registered.json();
  const verifier = randomBytes(32).toString('base64url');
  const query = new URLSearchParams({
    response_type: 'code',
    client_id,
    redirect_uri: REDIRECT,
    scope: 'chores',
    state: 's',
    resource: `${ORIGIN}/mcp`,
    code_challenge: createHash('sha256').update(verifier).digest('base64url'),
    code_challenge_method: 'S256',
  });
  return { url: `/authorize?${query}`, client_id, verifier };
}

async function submitPassword(url, password, ip = '203.0.113.1') {
  const page = await call(url);
  const handle = /name="handle" value="([^"]+)"/.exec(await page.text())[1];
  return call(url, {
    method: 'POST',
    headers: {
      origin: ORIGIN,
      'content-type': 'application/x-www-form-urlencoded',
      cookie: page.headers.getSetCookie().map((cookie) => cookie.split(';')[0]).join('; '),
      'cf-connecting-ip': ip,
    },
    body: new URLSearchParams({ handle, password }).toString(),
  });
}

async function connect() {
  const { url, client_id, verifier } = await authorizeUrl();
  const approved = await submitPassword(url, PASSWORD);
  assert.equal(approved.status, 302);
  const code = new URL(approved.headers.get('location')).searchParams.get('code');
  const token = await call('/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'authorization_code',
      code,
      client_id,
      redirect_uri: REDIRECT,
      code_verifier: verifier,
    }).toString(),
  });
  return (await token.json()).access_token;
}

const rpc = (access, method, params) =>
  call('/mcp', {
    method: 'POST',
    headers: {
      authorization: `Bearer ${access}`,
      'content-type': 'application/json',
      accept: 'application/json, text/event-stream',
    },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
  });

let access;
async function tool(name, args) {
  const { result } = await (await rpc(access, 'tools/call', { name, arguments: args })).json();
  return { text: result.content[0].text, failed: result.isError === true };
}
async function toolJson(name, args) {
  const answer = await tool(name, args);
  assert.equal(answer.failed, false, answer.text);
  return JSON.parse(answer.text);
}

before(async () => {
  ORIGIN = `http://localhost:${(await server.listen()).url.port}`;
  access = await connect();
});
after(() => server.close());
beforeEach(async () => {
  await publish();
});

test('the whole sign-in works, and MCP answers 401 without a token', async () => {
  const listed = await (await rpc(access, 'tools/list')).json();
  assert.deepEqual(listed.result.tools.map((entry) => entry.name), ['list_chores', 'chore_history']);

  assert.equal((await rpc('nope', 'tools/list')).status, 401);
  const anonymous = await call('/mcp', {
    method: 'POST',
    headers: { 'content-type': 'application/json', accept: 'application/json, text/event-stream' },
    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/list', params: {} }),
  });
  assert.equal(anonymous.status, 401);
});

test('/sync refuses a wrong sync token and an AI app token', async () => {
  for (const [method, body] of [['PUT', { chores: [] }], ['DELETE', undefined]]) {
    assert.equal((await app(method, '/sync', body, 'wrong')).status, 401, `${method} with wrong token`);
    assert.equal((await app(method, '/sync', body, access)).status, 401, `${method} with AI app token`);
  }
});

test('plain http is refused', async () => {
  assert.equal((await server.fetch('http://cleaning-tracker-mcp.example.com/sync')).status, 403);
});

test('a wrong password is refused, and guessing is rate limited', async () => {
  const { url } = await authorizeUrl();
  const statuses = [];
  for (let i = 0; i < 11; i++) statuses.push((await submitPassword(url, 'wrong', '203.0.113.9')).status);
  assert.equal(statuses[0], 401);
  assert.equal(statuses.at(-1), 429);
});

test('the consent page names the app and cannot be framed', async () => {
  const page = await call((await authorizeUrl()).url);
  assert.equal(page.status, 200);
  assert.match(page.headers.get('content-security-policy') ?? '', /frame-ancestors 'none'/);
  assert.equal(page.headers.get('x-frame-options'), 'DENY');
  const html = await page.text();
  assert.match(html, /Connect claude\.ai to Cleaning Tracker/);
  assert.match(html, /cannot see notes/);
});

test('only the seven fields are kept, and notes never appear in any tool answer', async () => {
  await publish([
    chore({
      done: [today()],
      notes: 'secret-note',
      email: 'x@example.com',
      done_count: 99,
    }),
  ]);
  const listed = await toolJson('list_chores', {});
  const history = await toolJson('chore_history', { from: today(), to: today() });
  for (const text of [JSON.stringify(listed), JSON.stringify(history)]) {
    assert.doesNotMatch(text, /secret|notes|x@example|done_count/i);
  }
  assert.deepEqual(Object.keys(listed.chores[0]).sort(), [
    'due_on',
    'every_days',
    'id',
    'last_done',
    'overdue',
    'room',
    'snoozed_today',
    'snoozed_until',
    'title',
  ]);
});

test('list_chores: overdue, due today, snoozed, never done, and filters', async () => {
  const day = today();
  const yesterday = addDays(day, -1);
  const tomorrow = addDays(day, 1);
  await publish([
    chore({ id: 1, title: 'Due Yesterday', room: 'BEDROOM', due_on: yesterday }),
    chore({ id: 2, title: 'Due Today', room: 'BEDROOM', due_on: day, done: [day] }),
    chore({ id: 3, title: 'Snoozed', room: 'BEDROOM', due_on: yesterday, snoozed_until: tomorrow }),
    chore({ id: 4, title: 'Kitchen', room: 'KITCHEN', due_on: yesterday, done: [yesterday] }),
  ]);

  const all = await toolJson('list_chores', {});
  assert.equal(all.today, day);
  assert.equal(typeof all.published_at, 'string');
  const byId = new Map(all.chores.map((entry) => [entry.id, entry]));
  assert.equal(byId.get(1).last_done, null);
  assert.equal(byId.get(1).overdue, true);
  assert.equal(byId.get(1).snoozed_today, false);
  assert.equal(byId.get(2).last_done, day);
  assert.equal(byId.get(2).overdue, false);
  assert.equal(byId.get(3).overdue, false);
  assert.equal(byId.get(3).snoozed_today, true);
  assert.equal(byId.get(4).last_done, yesterday);
  assert.equal(byId.get(4).overdue, true);

  assert.deepEqual((await toolJson('list_chores', { room: 'kitchen' })).chores.map((entry) => entry.id), [4]);
  assert.deepEqual((await toolJson('list_chores', { overdue_only: true })).chores.map((entry) => entry.id), [1, 4]);
  assert.deepEqual(
    (await toolJson('list_chores', { room: 'BEDROOM', overdue_only: true })).chores.map((entry) => entry.id),
    [1],
  );
});

test('chore_history includes both end days and counts days from before from', async () => {
  await publish([
    chore({
      id: 10,
      title: 'Vacuum',
      every_days: 7,
      done: ['2026-01-01', '2026-01-03', '2026-01-03', '2026-01-05'],
    }),
    chore({ id: 11, title: 'Dust', every_days: 3, done: ['2026-01-05'] }),
  ]);

  const history = await toolJson('chore_history', { from: '2026-01-03', to: '2026-01-05' });
  assert.deepEqual(history.completions, [
    { id: 10, title: 'Vacuum', date: '2026-01-03', days_since_previous: 2, every_days: 7 },
    { id: 10, title: 'Vacuum', date: '2026-01-05', days_since_previous: 2, every_days: 7 },
    { id: 11, title: 'Dust', date: '2026-01-05', days_since_previous: null, every_days: 3 },
  ]);

  const oneDay = await toolJson('chore_history', { from: '2026-01-03', to: '2026-01-03' });
  assert.deepEqual(oneDay.completions.map((entry) => entry.date), ['2026-01-03']);

  assert.equal((await tool('chore_history', { from: '2025-01-01', to: '2026-02-04' })).failed, false);
  for (const args of [
    { from: '2025-01-01', to: '2026-02-05' },
    { from: '2026-02-30', to: '2026-03-01' },
    { from: '2026-03-02', to: '2026-03-01' },
    {},
  ]) {
    assert.equal((await tool('chore_history', args)).failed, true, JSON.stringify(args));
  }
});

test('publishing again replaces the old copy, so an undone completion disappears', async () => {
  await publish([chore({ id: 1, done: ['2026-01-01', '2026-01-02'] })]);
  assert.equal((await toolJson('list_chores', {})).chores[0].last_done, '2026-01-02');

  await publish([chore({ id: 1, done: ['2026-01-01'] })]);
  assert.equal((await toolJson('list_chores', {})).chores[0].last_done, '2026-01-01');
  const history = await toolJson('chore_history', { from: '2026-01-01', to: '2026-01-02' });
  assert.deepEqual(history.completions.map((entry) => entry.date), ['2026-01-01']);

  await publish([]);
  assert.deepEqual((await toolJson('list_chores', {})).chores, []);
});

test('sync validates the whole body, and enforces the size limits', async () => {
  const badDates = [
    { due_on: '2026-02-30' },
    { done: ['not-a-date'] },
    { done: ['2026-01-01', '2026-13-01'] },
    { snoozed_until: '2026-02-29' },
  ];
  for (const fields of badDates) {
    assert.equal((await publish([chore(fields)])).status, 400, JSON.stringify(fields));
  }
  assert.equal((await publish([chore({ id: undefined })])).status, 400);
  assert.equal((await publish([chore({ id: 5 }), chore({ id: 5 })])).status, 400);
  assert.equal((await app('PUT', '/sync', { people: [] })).status, 400);
  assert.equal((await app('PUT', '/sync', 'not json')).status, 400);
  assert.equal((await app('PUT', '/sync', {})).status, 400);

  const many = (count, title = 'Chore') =>
    Array.from({ length: count }, (_, i) => chore({ id: i + 1, title: `${title} ${i + 1}` }));
  assert.equal(MAX_CHORES, 500);
  assert.equal((await publish(many(500))).status, 200);
  assert.equal((await toolJson('list_chores', {})).chores.length, 500);
  assert.equal((await publish(many(501))).status, 413);
  assert.equal((await publish(many(500, 'x'.repeat(4000)))).status, 413);
});

test('what is stored is unreadable without the token', async () => {
  const sample = publishedChore(chore({ id: 7, done: ['2026-01-01'] }));
  const sealed = await seal(await storageKey(TOKEN), 'snapshot', { chores: [sample] });
  assert.doesNotMatch(Buffer.from(sealed).toString('latin1'), /Vacuum|BEDROOM/);
  assert.deepEqual(await open(await storageKey(TOKEN), 'snapshot', sealed), { chores: [sample] });
  assert.equal(await open(await storageKey(`${TOKEN}-rotated`), 'snapshot', sealed), null);
  assert.equal(await open(await storageKey(TOKEN), 'other', sealed), null);
});

test('GET /mcp with a valid token answers 405', async () => {
  const answer = await call('/mcp', { method: 'GET', headers: { authorization: `Bearer ${access}` } });
  assert.equal(answer.status, 405);
  assert.equal(answer.headers.get('allow'), 'POST');
});

test('nothing from a snapshot appears in the logs', async () => {
  await publish([chore({ id: 1, title: 'Private Vacuum', room: 'SECRET ROOM' })]);
  await tool('list_chores', { room: 'SECRET ROOM' });
  await tool('chore_history', { from: today(), to: today() });
  await tool('list_chores', { room: 42 });
  await tool('made_up_tool', {});
  assert.doesNotMatch(JSON.stringify(server.getLogs()), /private vacuum|secret room/i);
});

// Last: it disconnects every client.
test('turning the connector off erases the copy and disconnects AI apps', async () => {
  await publish([chore({ id: 1, title: 'Vacuum', done: [today()] })]);
  assert.match((await tool('list_chores', {})).text, /Vacuum/);

  const off = await (await app('DELETE', '/sync')).json();
  assert.equal(off.erased, true);
  assert.ok(off.disconnected >= 1);
  assert.equal((await rpc(access, 'tools/list')).status, 401);

  access = await connect();
  assert.match((await tool('list_chores', {})).text, /has not published any chores/);
  assert.match((await tool('chore_history', { from: today(), to: today() })).text, /has not published any chores/);
});
