import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { can, isValidGrant, PERMISSIONS, SYSTEM_ROLES } from '../src/rbac/permissions.js';

test('exact, wildcard and prefix grants', () => {
  assert.ok(can(['*'], 'roles.manage'));
  assert.ok(can(['drivers.*'], 'drivers.verify'));
  assert.ok(!can(['drivers.*'], 'driversx.verify'));
  assert.ok(can(['analytics.read'], 'analytics.read'));
  assert.ok(!can([], 'analytics.read'));
  assert.ok(!can(['analytics.read'], ''));
});

test('role boundaries', () => {
  const p = (role) => SYSTEM_ROLES[role].permissions;
  assert.ok(can(p('manager'), 'drivers.verify'));
  assert.ok(!can(p('manager'), 'users.manage'));
  assert.ok(!can(p('admin'), 'roles.manage'), 'only super admin edits roles');
  assert.ok(!can(p('customer'), 'jobs.fulfil'));
  assert.ok(!can(p('driver'), 'jobs.create'));
  assert.ok(can(p('merchant'), 'merchant.operate'));
});

test('grant validation', () => {
  assert.ok(isValidGrant('*'));
  assert.ok(isValidGrant('drivers.*'));
  assert.ok(!isValidGrant('nope.*'));
  assert.ok(!isValidGrant('drivers.fly'));
});

test('database/seed.sql matches permissions.js', () => {
  const sql = readFileSync(new URL('../../database/seed.sql', import.meta.url), 'utf8');

  const permBlock = sql.slice(sql.indexOf('INSERT INTO permissions'), sql.indexOf('ON CONFLICT (key)'));
  const seededPerms = [...permBlock.matchAll(/\('([\w.]+)',\s*'/g)].map((m) => m[1]).sort();
  assert.deepEqual(seededPerms, Object.keys(PERMISSIONS).sort());

  const grantBlock = sql.slice(sql.indexOf('INSERT INTO role_permissions'), sql.indexOf('AS v(role_key'));
  const seeded = {};
  for (const [, role, perm] of grantBlock.matchAll(/\('(\w+)',\s*'([\w.*]+)'\)/g)) (seeded[role] ??= []).push(perm);
  for (const [role, def] of Object.entries(SYSTEM_ROLES)) {
    assert.deepEqual((seeded[role] ?? []).sort(), [...def.permissions].sort(), role);
  }
});
