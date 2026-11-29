# syntax=docker/dockerfile:1
FROM nginx:stable-alpine
COPY deploy/kubero/nginx-main.conf /etc/nginx/nginx.conf
COPY deploy/kubero/quality-upstreams.nginx.conf /etc/nginx/templates/quality-tls.conf.template
COPY --chmod=755 deploy/kubero/quality-tls-entrypoint.sh /usr/local/bin/apuntesuct-quality-tls
USER nginx
EXPOSE 8443
ENTRYPOINT ["apuntesuct-quality-tls"]
