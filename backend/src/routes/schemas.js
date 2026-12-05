import { z } from 'zod';

export const phone = z.string().trim().regex(/^\+?[0-9 ()-]{7,20}$/, 'Enter a valid phone number');
export const uuid = z.string().uuid();
export const idParam = z.object({ id: uuid });
export const latitude = z.number().min(-90).max(90);
export const longitude = z.number().min(-180).max(180);
export const place = z.object({ lat: latitude, lng: longitude, address: z.string().trim().min(1).max(300) });
export const vehicleClass = z.enum(['bike', 'economy', 'comfort', 'xl', 'van']);
export const jobType = z.enum(['ride', 'food', 'package']);

export const paging = z.object({
  limit: z.coerce.number().int().min(1).max(100).default(20),
  offset: z.coerce.number().int().min(0).default(0),
});

export const foodOrder = z.object({
  merchantId: uuid,
  items: z
    .array(z.object({ menuItemId: uuid, quantity: z.number().int().min(1).max(50), notes: z.string().max(200).optional() }))
    .min(1)
    .max(50),
});

export const packageInfo = z.object({
  recipientName: z.string().trim().min(2).max(100),
  recipientPhone: phone,
  size: z.enum(['small', 'medium', 'large']),
  weightKg: z.number().positive().max(50).optional(),
  description: z.string().max(300).optional(),
});

const bookingExtras = {
  paymentMethod: z.enum(['cash', 'card', 'wallet']).default('cash'),
  promoCode: z.string().trim().min(1).max(40).optional(),
  usePoints: z.number().int().min(0).optional(),
  notes: z.string().max(500).optional(),
};

export const quoteRequest = z.discriminatedUnion('type', [
  z.object({ type: z.literal('ride'), pickup: place, dropoff: place, vehicleClass: vehicleClass.optional() }),
  z.object({ type: z.literal('package'), pickup: place, dropoff: place, vehicleClass: vehicleClass.optional() }),
  z.object({ type: z.literal('food'), dropoff: place, vehicleClass: vehicleClass.optional(), food: foodOrder }),
]);

export const jobRequest = z.discriminatedUnion('type', [
  z.object({ type: z.literal('ride'), pickup: place, dropoff: place, vehicleClass, ...bookingExtras }),
  z.object({ type: z.literal('package'), pickup: place, dropoff: place, vehicleClass, package: packageInfo, ...bookingExtras }),
  z.object({ type: z.literal('food'), dropoff: place, vehicleClass: vehicleClass.optional(), food: foodOrder, ...bookingExtras }),
]);
