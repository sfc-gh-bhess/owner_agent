FROM nginx:alpine

RUN apk add --no-cache nginx-module-njs

COPY nginx.conf.template /etc/nginx/nginx.conf.template
COPY token.js /etc/nginx/token.js
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 8080

ENTRYPOINT ["/entrypoint.sh"]
