#!/usr/bin/env bash
# TLS on the direct Postgres port, and no access of the app roles to pg_net. From the owner's Mac:
#   ./ops/enable_tls.sh
# Safe to run again: it makes a new certificate. No restart: the settings are read on reload, open
# connections stay as they are, and clients that do not ask for TLS go on without it.
# The certificate is self-signed: it encrypts (sslmode=require) and does not prove who the server is.
# Its files live in the db-config volume and ALTER SYSTEM in the data directory: both outlive the container.
set -euo pipefail
ssh "${OUTE_HOST:-oute-server}" 'lxc exec oute-supabase-db -- bash -s' <<'FIM'
q() { docker exec -i supabase-db psql -XAtq -U supabase_admin -d postgres -v ON_ERROR_STOP=1 "$@" </dev/null; }
D=/etc/postgresql-custom
back() { q -c "ALTER SYSTEM RESET ssl" -c "SELECT pg_reload_conf()" >/dev/null; q -c "GRANT USAGE ON SCHEMA net TO PUBLIC"; echo "NOT ENABLED ($1): back to how it was"; exit 1; }
[ "$(q -c 'SELECT 1')" = 1 ] || { echo "STOP: cannot reach the database"; exit 1; }
T=$(mktemp -d); openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -subj "/CN=oute-supabase-db" -keyout $T/server.key -out $T/server.crt 2>/dev/null || { echo "STOP: no certificate"; exit 1; }
docker cp -q $T/server.crt supabase-db:$D/server.crt && docker cp -q $T/server.key supabase-db:$D/server.key; rm -rf $T
docker exec -u 0 supabase-db sh -c "chown postgres:postgres $D/server.*; chmod 600 $D/server.key" </dev/null
q -c "ALTER SYSTEM SET ssl_cert_file = '$D/server.crt'" -c "ALTER SYSTEM SET ssl_key_file = '$D/server.key'" -c "ALTER SYSTEM SET ssl = 'on'" -c "SELECT pg_reload_conf()" >/dev/null || back "the database refused the settings"
sleep 2; [ "$(q -c 'SHOW ssl')" = on ] || back "TLS did not come on"
E1=$(docker exec supabase-db psql -XAtq "host=127.0.0.1 user=supabase_admin dbname=postgres sslmode=require" -c "SELECT version FROM pg_stat_ssl WHERE pid = pg_backend_pid()" </dev/null 2>&1)
E2=$(docker exec supabase-db psql -XAtq "host=127.0.0.1 user=supabase_admin dbname=postgres sslmode=disable" -c "SELECT 'ok'" </dev/null 2>&1)
echo "with TLS: $E1 | without TLS (other apps): $E2"
case "$E1" in TLSv1.[23]) ;; *) back "the encrypted connection failed" ;; esac; [ "$E2" = ok ] || back "the plain connection failed"
q -c "REVOKE USAGE ON SCHEMA net FROM PUBLIC" || back "the grant did not change"
echo "connections now: $(q -c "SELECT count(*) FILTER (WHERE s.ssl) || ' encrypted, ' || count(*) FILTER (WHERE NOT s.ssl) || ' plain' FROM pg_stat_ssl s JOIN pg_stat_activity a USING (pid) WHERE a.client_addr IS NOT NULL")"
echo "TLS ON"
FIM
