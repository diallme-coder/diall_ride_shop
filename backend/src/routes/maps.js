import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { z } from 'zod';
import { validate } from '../middleware/validate.js';
import { autocomplete, placeDetails, reverseGeocode } from '../services/maps.js';

const router = Router();
// Google bills per request: keep each user to a sensible typing rate.
router.use(rateLimit({ windowMs: 60_000, limit: 120, keyGenerator: (req) => req.user.id, standardHeaders: 'draft-7', legacyHeaders: false }));

const autocompleteQuery = z.object({
  q: z.string().trim().min(2).max(120),
  lat: z.coerce.number().min(-90).max(90).optional(),
  lng: z.coerce.number().min(-180).max(180).optional(),
});

router.get('/autocomplete', validate(autocompleteQuery, 'query'), async (req, res) => {
  const { q, lat, lng } = req.valid.query;
  res.json({ items: await autocomplete(q, lat != null && lng != null ? { lat, lng } : null) });
});

router.get('/place/:placeId', validate(z.object({ placeId: z.string().min(5).max(300) }), 'params'), async (req, res) => {
  res.json(await placeDetails(req.valid.params.placeId));
});

router.get('/reverse', validate(z.object({ lat: z.coerce.number().min(-90).max(90), lng: z.coerce.number().min(-180).max(180) }), 'query'), async (req, res) => {
  res.json(await reverseGeocode(req.valid.query));
});

export default router;
