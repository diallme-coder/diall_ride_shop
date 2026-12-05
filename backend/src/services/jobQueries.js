import { latLngSql, one, query } from '../db.js';
import { nextStatuses } from '../domain/jobStateMachine.js';

export const JOB_SELECT = `
SELECT j.id, j.code, j.type, j.status, j.vehicle_class, j.currency, j.surge_multiplier,
       j.pickup_address, ${latLngSql('j.pickup_location', 'pickup')},
       j.dropoff_address, ${latLngSql('j.dropoff_location', 'dropoff')},
       j.distance_m, j.duration_s, j.route_polyline,
       j.fare_estimate_cents, j.discount_cents, j.points_redeemed, j.fare_final_cents,
       j.payment_method, j.payment_status, j.notes,
       j.requested_at, j.assigned_at, j.picked_up_at, j.completed_at, j.cancelled_at, j.cancel_reason,
       j.customer_id, cu.full_name AS customer_name, cu.phone AS customer_phone,
       j.driver_id, du.full_name AS driver_name, du.phone AS driver_phone, du.avatar_url AS driver_avatar,
       d.rating_avg AS driver_rating, d.heading AS driver_heading, d.last_seen_at AS driver_seen_at,
       ${latLngSql('d.current_location', 'driver')},
       v.make AS vehicle_make, v.model AS vehicle_model, v.color AS vehicle_color, v.plate_number AS vehicle_plate,
       j.merchant_id, m.name AS merchant_name, m.address AS merchant_address, m.phone AS merchant_phone,
       fo.merchant_status, fo.subtotal_cents, fo.delivery_fee_cents, fo.service_fee_cents, fo.prep_eta_min,
       fo.accepted_at AS merchant_accepted_at, fo.ready_at AS merchant_ready_at,
       pd.recipient_name, pd.recipient_phone, pd.size AS package_size, pd.weight_kg,
       pd.description AS package_description, pd.delivery_pin, pd.proof_photo_url,
       (SELECT coalesce(json_agg(json_build_object('name', i.name_snapshot, 'quantity', i.quantity,
                 'unitPriceCents', i.unit_price_cents, 'notes', i.notes) ORDER BY i.name_snapshot), '[]'::json)
          FROM food_order_items i WHERE i.job_id = j.id) AS items
  FROM jobs j
  JOIN users cu ON cu.id = j.customer_id
  LEFT JOIN users du ON du.id = j.driver_id
  LEFT JOIN drivers d ON d.user_id = j.driver_id
  LEFT JOIN vehicles v ON v.driver_id = j.driver_id AND v.is_active
  LEFT JOIN merchants m ON m.id = j.merchant_id
  LEFT JOIN food_orders fo ON fo.job_id = j.id
  LEFT JOIN package_details pd ON pd.job_id = j.id`;

/**
 * Shape a JOB_SELECT row for the API. `viewer` controls private fields:
 * the delivery PIN is only shown to the customer; driver GPS only while a driver is attached.
 */
export function toJobDto(r, viewer = 'staff') {
  if (!r) return null;
  const actor = viewer === 'staff' ? 'admin' : viewer;
  return {
    id: r.id,
    code: r.code,
    type: r.type,
    status: r.status,
    nextStatuses: nextStatuses(r.status, actor),
    vehicleClass: r.vehicle_class,
    pickup: { address: r.pickup_address, lat: r.pickup_lat, lng: r.pickup_lng },
    dropoff: { address: r.dropoff_address, lat: r.dropoff_lat, lng: r.dropoff_lng },
    route: { distanceM: r.distance_m, durationS: r.duration_s, polyline: r.route_polyline },
    fare: {
      currency: r.currency,
      estimateCents: r.fare_estimate_cents,
      discountCents: r.discount_cents,
      pointsRedeemed: r.points_redeemed,
      finalCents: r.fare_final_cents,
      surgeMultiplier: r.surge_multiplier,
    },
    payment: { method: r.payment_method, status: r.payment_status },
    notes: r.notes,
    timestamps: {
      requestedAt: r.requested_at, assignedAt: r.assigned_at, pickedUpAt: r.picked_up_at,
      completedAt: r.completed_at, cancelledAt: r.cancelled_at,
    },
    cancelReason: r.cancel_reason,
    customer: { id: r.customer_id, name: r.customer_name, phone: viewer === 'merchant' ? null : r.customer_phone },
    driver: r.driver_id
      ? {
          id: r.driver_id, name: r.driver_name, phone: r.driver_phone, avatarUrl: r.driver_avatar,
          rating: r.driver_rating,
          location: r.driver_lat != null ? { lat: r.driver_lat, lng: r.driver_lng, heading: r.driver_heading, at: r.driver_seen_at } : null,
          vehicle: r.vehicle_plate ? { make: r.vehicle_make, model: r.vehicle_model, color: r.vehicle_color, plate: r.vehicle_plate } : null,
        }
      : null,
    merchant: r.merchant_id
      ? {
          id: r.merchant_id, name: r.merchant_name, address: r.merchant_address, phone: r.merchant_phone,
          orderStatus: r.merchant_status, prepEtaMin: r.prep_eta_min,
          acceptedAt: r.merchant_accepted_at, readyAt: r.merchant_ready_at,
        }
      : null,
    food: r.type === 'food'
      ? { items: r.items, subtotalCents: r.subtotal_cents, deliveryFeeCents: r.delivery_fee_cents, serviceFeeCents: r.service_fee_cents }
      : null,
    package: r.type === 'package'
      ? {
          recipientName: r.recipient_name, recipientPhone: r.recipient_phone, size: r.package_size,
          weightKg: r.weight_kg, description: r.package_description, proofPhotoUrl: r.proof_photo_url,
          deliveryPin: viewer === 'customer' ? r.delivery_pin : undefined,
        }
      : null,
  };
}

export async function getJobRow(jobId, db) {
  return one(`${JOB_SELECT} WHERE j.id = $1`, [jobId], db);
}

/** Which "viewer" a user is for a job, or null when they have no business seeing it. */
export async function viewerFor(job, user, canReadAll) {
  if (job.customer_id === user.id) return 'customer';
  if (job.driver_id === user.id) return 'driver';
  if (job.merchant_id) {
    const member = await one(
      `SELECT 1 FROM merchants WHERE id = $1 AND owner_user_id = $2
       UNION SELECT 1 FROM merchant_members WHERE merchant_id = $1 AND user_id = $2`,
      [job.merchant_id, user.id],
    );
    if (member) return 'merchant';
  }
  return canReadAll ? 'staff' : null;
}

export async function listJobs(where, params, { limit = 20, offset = 0 } = {}) {
  const { rows } = await query(
    `${JOB_SELECT} WHERE ${where} ORDER BY j.requested_at DESC LIMIT ${Number(limit)} OFFSET ${Number(offset)}`,
    params,
  );
  return rows;
}
