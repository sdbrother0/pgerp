#!/bin/sh
# compose целиком: чистая установка текущим compose.yaml и образом из исходников, перезапуск с сохранением данных,
# перенос базы с PostgreSQL 18 по инструкции из ARCHITECTURE.md.
# Свой проект, порт и том; в конце всё это удаляется. Нужны docker и curl.
# Части независимы: compose_smoke.sh fresh | upgrade, без аргумента — обе; порт — ERP_SMOKE_HTTP_PORT.
set -eu

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TMP=$(mktemp -d)
PROJECT="pgerp-smoke-$$"
export ERP_PORT="${ERP_SMOKE_HTTP_PORT:-18199}" ERP_BIND=127.0.0.1 ERP_DB_PASSWORD=smoke-db-password
URL="http://127.0.0.1:$ERP_PORT"

new() { ERP_VERSION=smoke-local docker compose -p "$PROJECT" -f "$ROOT/compose.yaml" "$@"; }
cleanup() {
	code=$?
	[ "$code" = 0 ] || new logs --tail 60 || true
	new down -v --remove-orphans >/dev/null 2>&1 || true
	rm -rf "$TMP"
	exit "$code"
}
trap cleanup EXIT

wait_app() {
	i=0
	until curl -fsS -o /dev/null "$URL/login.html" 2>/dev/null; do
		i=$((i + 1))
		[ "$i" -lt 90 ] || { echo "FAIL application did not start"; exit 1; }
		sleep 2
	done
}

# psql суперпользователем — только через сокет
su_sql() { new exec -T db psql -X -U postgres -d erp -Atc "$1"; }

login() {
	rm -f "$TMP/cookies"
	curl -fsS -o /dev/null -c "$TMP/cookies" "$URL/login.html"
	token=$(awk '$6 == "XSRF-TOKEN" {print $7}' "$TMP/cookies")
	curl -fsS -o /dev/null -b "$TMP/cookies" -c "$TMP/cookies" -H "X-XSRF-TOKEN: $token" \
		-d 'username=admin&password=admin' "$URL/api/auth/login"
}

new build app

fresh() {
	new up -d --no-build
	wait_app
	login
	echo "ok   fresh installation, sign-in"
	su_sql "CREATE TABLE public.kept AS SELECT 7 AS n"

	[ "$(su_sql "SELECT n FROM public.kept")" = 7 ] || { echo "FAIL data lost"; exit 1; }
	[ "$(su_sql "SELECT rolsuper FROM pg_roles WHERE rolname = 'pgerp'")" = f ] || { echo "FAIL pgerp is a superuser"; exit 1; }
	[ "$(su_sql "SELECT count(*) FROM pg_stat_activity WHERE client_addr IS NOT NULL AND usename <> 'pgerp'")" = 0 ] ||
		{ echo "FAIL application is connected not as pgerp"; exit 1; }
	[ "$(su_sql "SELECT rolpassword IS NULL FROM pg_authid WHERE rolname = 'postgres'")" = t ] ||
		{ echo "FAIL postgres still has a password"; exit 1; }
	echo "ok   application role, data, no postgres password"
	init=$(new ps -aq db-init)
	[ -n "$init" ] || { echo "FAIL no db-init container"; exit 1; }
	volumes=$(docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}{{.Destination}} {{end}}{{end}}' "$init")
	[ "$volumes" = "/var/run/postgresql " ] || { echo "FAIL db-init volumes: $volumes"; exit 1; }
	echo "ok   db-init has no volume of its own"

	new down
	new up -d --no-build
	wait_app
	login
	[ "$(su_sql "SELECT n FROM public.kept")" = 7 ] || { echo "FAIL data lost on restart"; exit 1; }
	echo "ok   restart keeps data"

	# Клиент опубликованного порта — не прокси: выдуманный адрес не даёт новых попыток входа
	guess() {
		rm -f "$TMP/guess"
		curl -fsS -o /dev/null -c "$TMP/guess" "$URL/login.html"
		token=$(awk '$6 == "XSRF-TOKEN" {print $7}' "$TMP/guess")
		curl -sS -b "$TMP/guess" -H "X-XSRF-TOKEN: $token" -H "X-Forwarded-For: $1" \
			-d 'username=forwarded&password=wrong' "$URL/api/auth/login"
	}
	for n in 1 2 3 4 5; do guess "203.0.113.$n" >/dev/null; done
	guess 203.0.113.6 | grep -q "Too many" || { echo "FAIL X-Forwarded-For bypasses the sign-in limit"; exit 1; }
	echo "ok   made-up X-Forwarded-For is ignored"
	new down -v
}

upgrade() {
	printf 'services:\n  db:\n    image: postgres:18\n' >"$TMP/old.yaml"
	old() { ERP_VERSION=smoke-local docker compose -p "$PROJECT" -f "$ROOT/compose.yaml" -f "$TMP/old.yaml" "$@"; }
	old up -d --no-build
	wait_app
	su_sql "CREATE TABLE public.kept AS SELECT 7 AS n"
	old stop app
	old exec -T db pg_dump -U postgres -d erp -Fc >"$TMP/erp.dump"
	path=$(su_sql "SHOW search_path")
	old down

	if new up -d --no-build >/dev/null 2>&1; then echo "FAIL started over a PostgreSQL 18 volume"; exit 1; fi
	new logs db 2>&1 | grep -q "/var/lib/postgresql/18/docker" || { echo "FAIL no message about the old database"; exit 1; }
	new down
	echo "ok   PostgreSQL 18 volume is refused"

	new run --rm --no-deps -T --entrypoint mv db /var/lib/postgresql/18/docker /var/lib/postgresql/18/old
	new up --no-build db-init
	new exec -T db pg_restore -U postgres -d postgres --clean --if-exists --create --exit-on-error <"$TMP/erp.dump"
	new up -d --no-build
	wait_app
	login
	[ "$(su_sql "SELECT current_setting('server_version_num')::int / 10000 || ' ' || n FROM public.kept")" = "19 7" ] ||
		{ echo "FAIL data lost on upgrade"; exit 1; }
	[ "$(su_sql "SHOW search_path")" = "$path" ] || { echo "FAIL search_path lost on upgrade"; exit 1; }
	echo "ok   PostgreSQL 18 data moved"
	new down -v
}

case "${1:-all}" in
	fresh) fresh ;;
	upgrade) upgrade ;;
	all) fresh; upgrade ;;
	*) echo "usage: compose_smoke.sh [fresh|upgrade]"; exit 2 ;;
esac
echo "compose smoke test passed"
