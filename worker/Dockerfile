# syntax=docker/dockerfile:1
# check=error=true

# The night worker. It holds no articles, audio or tokens: they come from the server and the
# environment, and what it makes is uploaded and thrown away.
ARG RUBY_VERSION=4.0.10
FROM docker.io/library/node:24-slim AS claude
WORKDIR /claude
COPY claude/package.json claude/package-lock.json ./
RUN npm ci --no-audit --no-fund

FROM docker.io/library/ruby:$RUBY_VERSION-slim AS base
WORKDIR /worker
RUN apt-get update -qq && \
    apt-get upgrade -y --no-install-recommends && \
    apt-get install --no-install-recommends -y ca-certificates ffmpeg libvips-tools && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives
COPY --from=claude /usr/local/bin/node /usr/local/bin/node
COPY --from=claude /claude/node_modules /claude/node_modules
ENV PATH="/claude/node_modules/.bin:$PATH" \
    BUNDLE_PATH="/usr/local/bundle" \
    DISABLE_AUTOUPDATER=1 \
    TZ=Europe/London
COPY .ruby-version Gemfile Gemfile.lock ./

FROM base AS build
RUN apt-get update -qq && apt-get install --no-install-recommends -y build-essential libyaml-dev
RUN BUNDLE_PATH=/gems BUNDLE_WITHOUT=development:test bundle install && rm -rf /gems/ruby/*/cache

FROM build AS test
RUN bundle install
COPY . .
CMD ["bash", "-c", "bundle exec ruby -Itest -e 'Dir[\"test/*_test.rb\"].each { |f| require \"./#{f}\" }' && bundle exec rubocop"]

FROM base
COPY --from=build /gems /usr/local/bundle
ENV BUNDLE_WITHOUT="development:test"
COPY lib lib
COPY bin bin
RUN useradd --uid 1000 --create-home worker
USER 1000
ARG RSSCAST_VERSION=dev
ENV RSSCAST_VERSION=$RSSCAST_VERSION
CMD ["bundle", "exec", "bin/night"]
