#!/bin/bash
# Backend-Tests im isolierten Teststack (eigene Datenbank unter data-test/).
set -e
cd "$(dirname "$0")"
export HAMFISTED_ENV=env.test.rb
./config.rb build ruby neo4j
status=0
./config.rb run --rm -e HAMFISTED_TEST=1 --entrypoint "ruby test/test_api.rb" ruby || status=$?
./config.rb down
exit $status
