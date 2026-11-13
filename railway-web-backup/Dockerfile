FROM node:22-alpine
WORKDIR /app
COPY package*.json server.js ./
RUN npm ci --omit=dev --no-audit --no-fund
COPY web-bundle.tar.gz ./
RUN mkdir -p public && tar -xzf web-bundle.tar.gz -C public && rm web-bundle.tar.gz
ENV NODE_ENV=production
EXPOSE 3000
CMD ["node", "server.js"]
