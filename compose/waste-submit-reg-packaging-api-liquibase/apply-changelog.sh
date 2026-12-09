#!/bin/sh
# Applies waste-submit-reg-packaging-api's Liquibase changelog to its local database, as CDP's "Apply Changelog" does,
# before the API starts. Changesets already applied are skipped, so this is safe to run on every start.
set -eu

# A checkout from before the API had a database (compose/source-build, on an old branch) has no changelog.
if [ ! -f /liquibase/changelog/db.changelog.xml ]; then
    echo "No changelog at /liquibase/changelog/db.changelog.xml: nothing to apply."
    exit 0
fi

# The Liquibase image has no Postgres driver: lpm downloads it, once per container.
ls /liquibase/lib/postgresql-*.jar > /dev/null 2>&1 || liquibase lpm add postgresql --global

exec liquibase \
    --search-path=/liquibase/changelog \
    --changelog-file=db.changelog.xml \
    --url="jdbc:postgresql://${PGHOST}:5432/${PGDATABASE}" \
    --username="${PGUSER}" \
    --password="${PGPASSWORD}" \
    update
