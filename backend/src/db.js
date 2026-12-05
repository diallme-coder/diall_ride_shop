import pg from 'pg';
import { config } from './config.js';

// COUNT(*) is bigint and NUMERIC is arbitrary precision; both are safe as JS numbers at our scale.
pg.types.setTypeParser(20, (v) => Number(v));
pg.types.setTypeParser(1700, (v) => Number(v));

export const pool = new pg.Pool({
  connectionString: config.databaseUrl,
  ssl: config.databaseSsl ? { rejectUnauthorized: false } : undefined,
  max: Number(process.env.PG_POOL_MAX ?? 10),
});

export const query = (text, params) => pool.query(text, params);

export async function one(text, params, db = pool) {
  const { rows } = await db.query(text, params);
  return rows[0] ?? null;
}

/** Run `fn(client)` inside a transaction. */
export async function tx(fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}

/** SQL for a geography point from two parameter positions. */
export const pointSql = (latParam, lngParam) =>
  `ST_SetSRID(ST_MakePoint($${lngParam}, $${latParam}), 4326)::geography`;

/** SELECT fragment exposing a geography point as <alias>_lat / <alias>_lng. */
export const latLngSql = (column, alias) =>
  `ST_Y(${column}::geometry) AS ${alias}_lat, ST_X(${column}::geometry) AS ${alias}_lng`;
