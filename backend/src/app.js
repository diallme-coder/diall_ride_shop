import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import pinoHttp from 'pino-http';
import { config } from './config.js';
import { pool } from './db.js';
import { logger } from './lib/logger.js';
import { authenticate } from './middleware/auth.js';
import { errorHandler, notFoundHandler } from './middleware/errors.js';
import authRoutes from './routes/auth.js';
import meRoutes from './routes/me.js';
import catalogRoutes from './routes/catalog.js';
import jobRoutes from './routes/jobs.js';
import driverRoutes from './routes/driver.js';
import merchantRoutes from './routes/merchant.js';
import adminRoutes from './routes/admin.js';
import superAdminRoutes from './routes/superAdmin.js';
import mapsRoutes from './routes/maps.js';

export function createApp() {
  const app = express();
  app.set('trust proxy', 1);
  app.disable('x-powered-by');

  app.use(helmet());
  app.use(cors({ origin: config.corsOrigins.includes('*') ? true : config.corsOrigins }));
  app.use(express.json({ limit: '1mb' }));
  app.use(pinoHttp({ logger, autoLogging: { ignore: (req) => req.url === '/health' } }));

  app.get('/', (_req, res) => res.json({ name: 'SwiftRide API', version: '1.0.0', docs: '/health' }));
  app.get('/health', async (_req, res) => {
    try {
      await pool.query('SELECT 1');
      res.json({ status: 'ok', db: 'up', time: new Date().toISOString() });
    } catch {
      res.status(503).json({ status: 'degraded', db: 'down' });
    }
  });

  const api = express.Router();
  api.use('/auth', authRoutes);
  api.use(authenticate);
  api.use('/me', meRoutes);
  api.use('/maps', mapsRoutes);
  api.use('/', catalogRoutes);
  api.use('/', jobRoutes);
  api.use('/driver', driverRoutes);
  api.use('/merchant', merchantRoutes);
  api.use('/admin', adminRoutes);
  api.use('/super', superAdminRoutes);
  app.use('/api/v1', api);

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}
