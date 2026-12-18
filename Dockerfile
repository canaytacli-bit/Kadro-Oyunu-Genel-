# Google Cloud Run için: sadece sunucu tarafında gereken dosyalar kopyalanır.
FROM node:22-slim
WORKDIR /app
ENV NODE_ENV=production
COPY package.json server.mjs index.html uk.js ./
COPY api ./api
COPY lib ./lib
COPY data/players.json data/ratings.json data/tags.json ./data/
CMD ["node", "--max-old-space-size=900", "server.mjs"]
