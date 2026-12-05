import { isIP } from 'node:net';

/** Append an entry to audit_logs. `db` is the pool or a transaction client. */
export async function audit(db, { actorId, action, entity, entityId = null, before = null, after = null, ip = null }) {
  await db.query(
    `INSERT INTO audit_logs (actor_id, action, entity, entity_id, before, after, ip)
     VALUES ($1, $2, $3, $4, $5, $6, $7)`,
    [actorId, action, entity, entityId == null ? null : String(entityId), before, after, ip && isIP(ip) ? ip : null],
  );
}
