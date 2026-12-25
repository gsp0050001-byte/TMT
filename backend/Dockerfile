FROM node:24-bookworm-slim
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts && mkdir /data && chown node:node /data
COPY vault.mjs store-token.mjs stream.mjs server.mjs market.mjs start.mjs ./
USER node
ENV BIND=0.0.0.0 PORT=3001 DB_PATH=/data/tmt.sqlite
EXPOSE 3001
CMD ["node","start.mjs"]
