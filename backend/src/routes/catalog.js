import { Router } from 'express';
import { z } from 'zod';
import { one, pointSql, query } from '../db.js';
import { notFound } from '../lib/errors.js';
import { menuItemDto, merchantDto } from '../lib/dto.js';
import { validate } from '../middleware/validate.js';
import { idParam } from './schemas.js';

const router = Router();

const searchSchema = z.object({
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
  q: z.string().trim().max(60).optional(),
  cuisine: z.string().trim().max(40).optional(),
  radiusM: z.coerce.number().int().min(500).max(30000).default(10000),
  limit: z.coerce.number().int().min(1).max(50).default(30),
});

/** Approved stores near the customer, open ones first, then nearest. */
router.get('/merchants', validate(searchSchema, 'query'), async (req, res) => {
  const { lat, lng, q, cuisine, radiusM, limit } = req.valid.query;
  const { rows } = await query(
    `SELECT m.*, ST_Y(m.location::geometry) AS lat, ST_X(m.location::geometry) AS lng,
            ST_Distance(m.location, ${pointSql(1, 2)})::int AS distance_m
       FROM merchants m
      WHERE m.status = 'approved'
        AND ST_DWithin(m.location, ${pointSql(1, 2)}, $3)
        AND ($4::text IS NULL OR m.name ILIKE '%' || $4 || '%'
             OR EXISTS (SELECT 1 FROM unnest(m.cuisines) c WHERE c ILIKE $4 || '%'))
        AND ($5::text IS NULL OR lower($5) = ANY (SELECT lower(c) FROM unnest(m.cuisines) c))
      ORDER BY m.is_open DESC, distance_m
      LIMIT $6`,
    [lat, lng, radiusM, q || null, cuisine || null, limit],
  );
  res.json({ items: rows.map(merchantDto) });
});

router.get('/merchants/:id', validate(idParam, 'params'), async (req, res) => {
  const m = await one(
    `SELECT m.*, ST_Y(m.location::geometry) AS lat, ST_X(m.location::geometry) AS lng
       FROM merchants m WHERE m.id = $1 AND m.status = 'approved'`,
    [req.valid.params.id],
  );
  if (!m) throw notFound('Store not found');
  const [{ rows: categories }, { rows: items }] = await Promise.all([
    query('SELECT id, name, sort_order FROM menu_categories WHERE merchant_id = $1 ORDER BY sort_order, name', [m.id]),
    query('SELECT * FROM menu_items WHERE merchant_id = $1 ORDER BY sort_order, name', [m.id]),
  ]);
  const byCategory = new Map(categories.map((c) => [c.id, { id: c.id, name: c.name, items: [] }]));
  const other = { id: null, name: 'More', items: [] };
  for (const item of items) (byCategory.get(item.category_id) ?? other).items.push(menuItemDto(item));
  const menu = [...byCategory.values(), ...(other.items.length ? [other] : [])].filter((c) => c.items.length);
  res.json({ ...merchantDto(m), menu });
});

export default router;
