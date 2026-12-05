// The lifecycle shared by rides, food orders and packages.
//
//   food only:  pending_merchant ──(merchant accepts)──┐
//   ride/pkg:                                           ▼
//   searching → assigned → arriving → arrived → in_progress → completed
//        ▲          │          │
//        └─(driver releases)───┘            any open state → cancelled (by allowed actors)

export const ACTIVE_DRIVER_STATUSES = Object.freeze(['assigned', 'arriving', 'arrived', 'in_progress']);
export const TERMINAL_STATUSES = Object.freeze(['completed', 'cancelled']);

const TRANSITIONS = {
  pending_merchant: { searching: ['merchant', 'system'], cancelled: ['customer', 'merchant', 'admin', 'system'] },
  searching: { assigned: ['driver', 'system', 'admin'], cancelled: ['customer', 'admin', 'system'] },
  assigned: { arriving: ['driver'], searching: ['driver', 'admin'], cancelled: ['customer', 'admin'] },
  arriving: { arrived: ['driver'], searching: ['driver', 'admin'], cancelled: ['customer', 'admin'] },
  arrived: { in_progress: ['driver'], cancelled: ['customer', 'driver', 'admin'] },
  in_progress: { completed: ['driver', 'admin'], cancelled: ['admin'] },
  completed: {},
  cancelled: {},
};

export class TransitionError extends Error {
  constructor(message) {
    super(message);
    this.name = 'TransitionError';
    this.status = 409;
  }
}

export function initialStatus(type) {
  if (type === 'food') return 'pending_merchant';
  if (type === 'ride' || type === 'package') return 'searching';
  throw new TransitionError(`unknown job type: ${type}`);
}

export function canTransition(from, to, actor) {
  return Boolean(TRANSITIONS[from]?.[to]?.includes(actor));
}

export function assertTransition(from, to, actor) {
  if (!canTransition(from, to, actor)) {
    throw new TransitionError(`${actor} cannot move a job from ${from} to ${to}`);
  }
}

/** Next statuses an actor may choose from a given status (used by the apps to render buttons). */
export function nextStatuses(from, actor) {
  return Object.entries(TRANSITIONS[from] ?? {})
    .filter(([, actors]) => actors.includes(actor))
    .map(([to]) => to);
}

export const isTerminal = (status) => TERMINAL_STATUSES.includes(status);

/** Column to timestamp when entering a status. */
export const STATUS_TIMESTAMP = Object.freeze({
  assigned: 'assigned_at',
  in_progress: 'picked_up_at',
  completed: 'completed_at',
  cancelled: 'cancelled_at',
});
