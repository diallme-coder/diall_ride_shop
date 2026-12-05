// Thin emit helpers so services can publish events without knowing about Socket.IO.
// Rooms: user:<id>, job:<id> (live location), merchant:<id>, ops (staff live map).
import { toJobDto } from '../services/jobQueries.js';

let io = null;

export function attachIo(server) {
  io = server;
}

const emit = (room, event, payload) => io?.to(room).emit(event, payload);

export const emitToUser = (userId, event, payload) => userId && emit(`user:${userId}`, event, payload);
export const emitToJob = (jobId, event, payload) => emit(`job:${jobId}`, event, payload);
export const emitToMerchant = (merchantId, event, payload) => merchantId && emit(`merchant:${merchantId}`, event, payload);
export const emitToOps = (event, payload) => emit('ops', event, payload);

/** Fan a job update out to each party, each with the view they are allowed to see. */
export function publishJob(row) {
  if (!row) return;
  emitToUser(row.customer_id, 'job:updated', toJobDto(row, 'customer'));
  emitToUser(row.driver_id, 'job:updated', toJobDto(row, 'driver'));
  emitToMerchant(row.merchant_id, 'merchant:order', toJobDto(row, 'merchant'));
  emitToOps('job:updated', toJobDto(row, 'staff'));
}
