import { DurableObject } from 'cloudflare:workers';
import { open, seal, storageKey } from './crypto.js';

/** One object holds the one published snapshot, encrypted under the sync token. */
export class CleaningStore extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`CREATE TABLE IF NOT EXISTS snapshot (id INTEGER PRIMARY KEY CHECK (id = 1), body BLOB NOT NULL);`);
  }

  key() {
    return (this.keyPromise ??= storageKey(this.env.CLEANING_SYNC_TOKEN));
  }

  /** The published snapshot, or null when there is none this token can open. */
  async snapshot() {
    const [row] = this.sql.exec('SELECT body FROM snapshot').toArray();
    return row ? open(await this.key(), 'snapshot', row.body) : null;
  }

  async publish(chores) {
    const publishedAt = new Date().toISOString();
    const body = await seal(await this.key(), 'snapshot', { chores, publishedAt });
    this.sql.exec('INSERT OR REPLACE INTO snapshot (id, body) VALUES (1, ?)', body);
    return publishedAt;
  }

  erase() {
    this.sql.exec('DELETE FROM snapshot');
  }
}
