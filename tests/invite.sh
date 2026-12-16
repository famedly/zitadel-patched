#!/bin/sh
# Runs the invitation flow of the login v1 against a Zitadel image, with a real
# database and mailbox: tests/invite.sh <image>. Needs Docker and python3.
# The official image fails it (zitadel/zitadel#12945).
set -eu

image=${1:?usage: $0 <image>}
port=${PORT:-18180}
name=zitadel-invite-test
out=$(mktemp -d)
chmod 777 "$out" # Zitadel writes the access token as its own user

cleanup() {
  docker rm -fv $name-zitadel $name-mail $name-db >/dev/null 2>&1 || true
  docker network rm $name >/dev/null 2>&1 || true
}
trap 'cleanup; rm -rf "$out"' EXIT
cleanup

docker network create $name >/dev/null
docker run -d --name $name-db --network $name -e POSTGRES_PASSWORD=postgres \
  --health-cmd 'pg_isready -h 127.0.0.1 -U postgres' --health-interval 1s postgres:17-alpine >/dev/null
docker run -d --name $name-mail --network $name -p "$((port + 1)):8025" axllent/mailpit:v1.28.0 >/dev/null
until [ "$(docker inspect -f '{{.State.Health.Status}}' $name-db)" = healthy ]; do sleep 1; done

# An invite code lives 20 seconds here, so the test can let one expire.
docker run -d --name $name-zitadel --network $name -p "$port:8080" -v "$out:/out" \
  -e ZITADEL_EXTERNALDOMAIN=localhost -e ZITADEL_EXTERNALPORT="$port" -e ZITADEL_EXTERNALSECURE=false \
  -e ZITADEL_DATABASE_POSTGRES_HOST=$name-db -e ZITADEL_DATABASE_POSTGRES_PORT=5432 \
  -e ZITADEL_DATABASE_POSTGRES_DATABASE=zitadel \
  -e ZITADEL_DATABASE_POSTGRES_USER_USERNAME=zitadel -e ZITADEL_DATABASE_POSTGRES_USER_PASSWORD=zitadel \
  -e ZITADEL_DATABASE_POSTGRES_USER_SSL_MODE=disable \
  -e ZITADEL_DATABASE_POSTGRES_ADMIN_USERNAME=postgres -e ZITADEL_DATABASE_POSTGRES_ADMIN_PASSWORD=postgres \
  -e ZITADEL_DATABASE_POSTGRES_ADMIN_SSL_MODE=disable \
  -e ZITADEL_DEFAULTINSTANCE_FEATURES_LOGINV2_REQUIRED=false \
  -e ZITADEL_DEFAULTINSTANCE_SECRETGENERATORS_INVITECODE_EXPIRY=20s \
  -e ZITADEL_DEFAULTINSTANCE_SMTPCONFIGURATION_SMTP_HOST=$name-mail:1025 \
  -e ZITADEL_DEFAULTINSTANCE_SMTPCONFIGURATION_FROM=zitadel@localhost \
  -e ZITADEL_DEFAULTINSTANCE_DOMAINPOLICY_SMTPSENDERADDRESSMATCHESINSTANCEDOMAIN=false \
  -e ZITADEL_FIRSTINSTANCE_PATPATH=/out/pat \
  -e ZITADEL_FIRSTINSTANCE_ORG_MACHINE_MACHINE_USERNAME=test -e ZITADEL_FIRSTINSTANCE_ORG_MACHINE_MACHINE_NAME=test \
  -e ZITADEL_FIRSTINSTANCE_ORG_MACHINE_PAT_EXPIRATIONDATE=2100-01-01T00:00:00Z \
  "$image" start-from-init --masterkey MasterkeyNeedsToHave32Characters --tlsMode disabled >/dev/null
# /debug/ready answers before the API can be called, so wait for the API itself.
until curl -sf -H "Authorization: Bearer $(cat "$out/pat" 2>/dev/null)" -H 'Content-Type: application/json' \
  -d '{}' "http://localhost:$port/v2/users" >/dev/null; do
  [ "$(docker inspect -f '{{.State.Running}}' $name-zitadel)" = true ] || {
    docker logs --tail 30 $name-zitadel >&2
    exit 1
  }
  sleep 1
done

python3 "$(dirname "$0")/invite.py" "http://localhost:$port" "http://localhost:$((port + 1))" "$out/pat"
