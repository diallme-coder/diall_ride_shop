// Applies database/migrations/*.sql once each (in name order), then the idempotent seed.
// Run: npm run migrate   (needs DATABASE_URL)
import { readdir, readFile } from 'node:fs/promises';
import pg from 'pg';

const dir = new URL('../../database/', import.meta.url);
const client = new pg.Client({
  connectionString: process.env.DATABASE_URL,
  ssl: process.env.DATABASE_SSL === 'true' ? { rejectUnauthorized: false } : undefined,
});

await client.connect();
try {
  await client.query(`CREATE TABLE IF NOT EXISTS schema_migrations (name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())`);
  const { rows } = await client.query('SELECT name FROM schema_migrations');
  const applied = new Set(rows.map((r) => r.name));
  const files = (await readdir(new URL('migrations/', dir))).filter((f) => f.endsWith('.sql')).sort();
  for (const file of files) {
    if (applied.has(file)) continue;
    console.log(`applying ${file}`);
    await client.query(await readFile(new URL(`migrations/${file}`, dir), 'utf8'));
    await client.query('INSERT INTO schema_migrations (name) VALUES ($1)', [file]);
  }
  await client.query(await readFile(new URL('seed.sql', dir), 'utf8'));
  console.log(`migrations up to date (${files.length} file(s)); seed applied`);
} finally {
  await client.end();
}
