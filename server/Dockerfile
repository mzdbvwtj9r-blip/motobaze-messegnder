FROM node:22-slim
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev
COPY server.js ./
ENV PORT=8080 DB_PATH=/data/motobaze.db
VOLUME /data
EXPOSE 8080
CMD ["npm", "start"]
