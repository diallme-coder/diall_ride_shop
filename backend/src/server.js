import http from 'node:http';
import { config } from './config.js';
import { pool } from './db.js';
import { logger } from './lib/logger.js';
import { createApp } from './app.js';
import { initRealtime } from './realtime/socket.js';
import { startDispatchSweeper, stopDispatchSweeper } from './services/dispatchService.js';

const server = http.createServer(createApp());
const io = await initRealtime(server);
startDispatchSweeper();

server.listen(config.port, () => logger.info(`SwiftRide API listening on :${config.port} (${config.env})`));

function shutdown(signal) {
  logger.info(`${signal} received, shutting down`);
  stopDispatchSweeper();
  io.close();
  server.close(async () => {
    await pool.end();
    process.exit(0);
  });
  setTimeout(() => process.exit(1), 10_000).unref();
}
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('SIGINT', () => shutdown('SIGINT'));
