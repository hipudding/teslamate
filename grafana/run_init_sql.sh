#!/bin/sh

# Wait until PostgreSQL accepts connections.
until pg_isready -h "$DATABASE_HOST" -p "$DATABASE_PORT" -U "$DATABASE_USER"; do
  echo "Waiting for PostgreSQL to start..."
  sleep 2
done

# Install/refresh the WGS84 -> GCJ-02 conversion functions used by the
# AMap-based dashboards. A failure here must not keep Grafana from starting.
if ! PGPASSWORD="$DATABASE_PASS" psql \
  -h "$DATABASE_HOST" \
  -p "$DATABASE_PORT" \
  -U "$DATABASE_USER" \
  -d "${DATABASE_NAME:-teslamate}" \
  -f /proc.sql; then
  echo "WARNING: failed to install AMap WGS84 -> GCJ-02 SQL functions; map panels will not work." >&2
fi

# Run Grafana.
exec /run.sh
