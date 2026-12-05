import jwt from 'jsonwebtoken';
import { randomBytes, createHash } from 'node:crypto';
import { config } from '../config.js';

export const signAccessToken = (user) =>
  jwt.sign({ sub: user.id, role: user.role_key }, config.jwtSecret, {
    expiresIn: config.accessTokenTtl,
    issuer: 'swiftride',
  });

export const verifyAccessToken = (token) => jwt.verify(token, config.jwtSecret, { issuer: 'swiftride' });

export const newRefreshToken = () => randomBytes(48).toString('base64url');

export const hashToken = (token) => createHash('sha256').update(token).digest('hex');
