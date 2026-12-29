# Le site, prêt à mettre en ligne. Aucune clé n'est nécessaire.
#   docker build --build-arg SITE_URL=https://exemple.fr -t pli-site .
FROM node:22-alpine AS build
WORKDIR /site
ENV NEXT_TELEMETRY_DISABLED=1 SITE_IMAGE=1
RUN npm install -g pnpm@10.26.2
COPY package.json pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY . .
# L'adresse publique est écrite dans les pages au moment de la construction.
ARG SITE_URL
# Facultatif : qui édite le site, et le nom et l'adresse de son hébergeur, pour les mentions légales.
ARG PUBLISHER
ARG HOST
ENV NEXT_PUBLIC_PUBLISHER=$PUBLISHER NEXT_PUBLIC_HOST=$HOST
RUN test -n "$SITE_URL" && BETTER_AUTH_URL="$SITE_URL" pnpm build

FROM node:22-alpine
WORKDIR /site
ENV NODE_ENV=production NEXT_TELEMETRY_DISABLED=1 PORT=3000 HOSTNAME=0.0.0.0
COPY --from=build /site/.next/standalone ./
COPY --from=build /site/.next/static ./.next/static
COPY --from=build /site/public ./public
RUN mkdir -p .next/cache && chown node:node .next/cache
USER node
EXPOSE 3000
CMD ["node", "server.js"]
