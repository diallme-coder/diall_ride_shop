// Ranking of nearby drivers for a job offer. Pure: the SQL that finds candidates lives in services/dispatch.js.

/**
 * Score: 60% proximity, 25% rating, 15% acceptance rate. Candidates outside the radius are dropped.
 * @param {Array<{driverId:string, distanceM:number, rating:number, offersReceived:number, offersAccepted:number}>} candidates
 */
export function rankCandidates(candidates, { radiusM }) {
  return candidates
    .filter((c) => c.distanceM <= radiusM)
    .map((c) => {
      const proximity = 1 - c.distanceM / radiusM;
      const rating = (Math.min(Math.max(Number(c.rating), 1), 5) - 1) / 4;
      const acceptance = c.offersReceived > 0 ? c.offersAccepted / c.offersReceived : 1;
      return { ...c, score: Math.round((0.6 * proximity + 0.25 * rating + 0.15 * acceptance) * 1000) / 1000 };
    })
    .sort((a, b) => b.score - a.score || a.distanceM - b.distanceM);
}

const UP_FROM = { bike: ['bike', 'economy', 'comfort', 'xl', 'van'], economy: ['economy', 'comfort', 'xl', 'van'], van: ['van'] };

/**
 * Which vehicles may take a job. Rides need the class the rider booked (riders pay for it);
 * packages may go in anything at least as big; food goes with any car or bike.
 */
export function eligibleVehicleClasses(jobType, vehicleClass) {
  if (jobType === 'ride') return [vehicleClass];
  if (jobType === 'food') return ['bike', 'economy', 'comfort', 'xl'];
  return UP_FROM[vehicleClass] ?? [vehicleClass];
}

/** Documents an admin must approve before a driver may go online. */
export const REQUIRED_DRIVER_DOCUMENTS = Object.freeze(['drivers_license', 'vehicle_registration', 'insurance', 'profile_photo']);

export function missingDocuments(documents) {
  const approved = new Set(documents.filter((d) => d.status === 'approved').map((d) => d.doc_type));
  return REQUIRED_DRIVER_DOCUMENTS.filter((t) => !approved.has(t));
}

/** Search radius grows with each round so quiet areas still find a driver. */
export function radiusForRound(baseRadiusM, round) {
  return Math.round(baseRadiusM * (1 + 0.5 * Math.max(0, round - 1)));
}
