FROM node:22-slim
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY server.js ./
COPY public ./public
# The database lives in /data. Mount a persistent disk there (a Railway volume,
# or `docker run -v motobaze-data:/data ...`), or every redeploy starts empty.
RUN mkdir -p /data
ENV PORT=8080 DB_PATH=/data/motobaze.db NODE_ENV=production
EXPOSE 8080
# Run node directly (not through npm) so it receives the stop signal on redeploys.
CMD ["node", "--disable-warning=ExperimentalWarning", "server.js"]
