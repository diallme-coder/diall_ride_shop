// Promo code rules. `promo` uses the promo_codes column names.

export function evaluatePromo(promo, { subtotalCents, jobType, now = new Date(), userUses = 0 }) {
  if (!promo || !promo.is_active) return { ok: false, reason: 'This code is not active' };
  if (promo.valid_from && now < new Date(promo.valid_from)) return { ok: false, reason: 'This code is not active yet' };
  if (promo.valid_to && now > new Date(promo.valid_to)) return { ok: false, reason: 'This code has expired' };
  if (!promo.job_types.includes(jobType)) return { ok: false, reason: `This code does not apply to ${jobType}` };
  if (promo.usage_limit != null && promo.times_used >= promo.usage_limit) return { ok: false, reason: 'This code has been fully used' };
  if (userUses >= promo.per_user_limit) return { ok: false, reason: 'You have already used this code' };
  if (subtotalCents < promo.min_order_cents) {
    return { ok: false, reason: `Minimum order is $${(promo.min_order_cents / 100).toFixed(2)}` };
  }
  let discountCents =
    promo.discount_type === 'percent'
      ? Math.round((subtotalCents * promo.discount_value) / 100)
      : promo.discount_value;
  if (promo.max_discount_cents != null) discountCents = Math.min(discountCents, promo.max_discount_cents);
  discountCents = Math.min(discountCents, subtotalCents);
  return { ok: true, discountCents };
}
