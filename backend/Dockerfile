# Build from the repository root:  docker build -f backend/Dockerfile -t swiftride-api .
FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production

COPY backend/package.json backend/package-lock.json* ./backend/
RUN cd backend && npm install --omit=dev && npm cache clean --force

COPY backend ./backend
COPY database ./database

WORKDIR /app/backend
USER node
EXPOSE 4000
CMD ["sh", "-c", "npm run release && npm start"]
