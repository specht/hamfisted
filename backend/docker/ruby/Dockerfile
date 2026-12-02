FROM ruby:3.4.13-alpine3.24

RUN apk update && apk upgrade && apk add build-base tzdata && rm -rf /var/cache/apk/*
RUN cp /usr/share/zoneinfo/Europe/Berlin /etc/localtime && echo "Europe/Berlin" > /etc/timezone
RUN gem install bundler -v 2.6.9
ENV BUNDLE_FROZEN=true
COPY Gemfile Gemfile.lock /
RUN bundle install
