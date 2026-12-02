FROM nginx:stable

COPY default.conf /etc/nginx/conf.d/
COPY ruby_proxy.conf /etc/nginx/

ENV TZ=Europe/Berlin
RUN ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo $TZ > /etc/timezone
