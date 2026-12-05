import { test } from 'node:test';
import assert from 'node:assert/strict';
import { initialStatus, canTransition, assertTransition, nextStatuses, TransitionError, isTerminal } from '../src/domain/jobStateMachine.js';

test('food starts with the merchant; rides and packages start searching', () => {
  assert.equal(initialStatus('food'), 'pending_merchant');
  assert.equal(initialStatus('ride'), 'searching');
  assert.equal(initialStatus('package'), 'searching');
  assert.throws(() => initialStatus('boat'), TransitionError);
});

test('happy path for a driver', () => {
  const path = ['searching', 'assigned', 'arriving', 'arrived', 'in_progress', 'completed'];
  for (let i = 1; i < path.length; i++) {
    const actor = path[i] === 'assigned' ? 'system' : 'driver';
    assert.ok(canTransition(path[i - 1], path[i], actor), `${path[i - 1]} -> ${path[i]}`);
  }
});

test('customers cannot cancel once the trip is in progress', () => {
  assert.equal(canTransition('in_progress', 'cancelled', 'customer'), false);
  assert.equal(canTransition('in_progress', 'cancelled', 'admin'), true);
});

test('only the merchant (or system) releases a food order to dispatch', () => {
  assert.equal(canTransition('pending_merchant', 'searching', 'merchant'), true);
  assert.equal(canTransition('pending_merchant', 'searching', 'customer'), false);
});

test('a driver can release an assigned job back to searching', () => {
  assert.equal(canTransition('assigned', 'searching', 'driver'), true);
  assert.equal(canTransition('arrived', 'searching', 'driver'), false);
});

test('terminal states go nowhere', () => {
  assert.deepEqual(nextStatuses('completed', 'admin'), []);
  assert.ok(isTerminal('cancelled'));
  assert.throws(() => assertTransition('completed', 'searching', 'admin'), (e) => e instanceof TransitionError && e.status === 409);
});

test('nextStatuses lists the buttons a driver sees', () => {
  assert.deepEqual(nextStatuses('arrived', 'driver'), ['in_progress', 'cancelled']);
});
