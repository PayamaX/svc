#!/bin/sh
set -e

read_secret() {
	path="$1"
	if [ ! -r "$path" ]; then
		echo "Missing secret file: $path" >&2
		exit 1
	fi
	value=$(tr -d '\r' < "$path")
	if [ -z "$value" ]; then
		echo "Secret file is empty: $path" >&2
		exit 1
	fi
	printf '%s' "$value"
}

export KC_DB_PASSWORD="$(read_secret /run/secrets/pg_kc_owner_password)"
export KC_BOOTSTRAP_ADMIN_PASSWORD="$(read_secret /run/secrets/kc_admin_password)"

# Social login. Each provider has its own directory here, and is enabled when all of its files are set:
#   google/     client_id  client_secret
#   facebook/   client_id  client_secret
# The secrets are read from the vault at every start. The ids and the enabled flag are read
# only when the realm is imported, which Keycloak does once. Change them later in the admin console.
idp_dir=/run/idp
vault_dir=/opt/keycloak/data/vault
mkdir -p "$vault_dir"
chmod 700 "$vault_dir"

idp_value() {
	[ -r "$idp_dir/$1" ] || return 0
	tr -d '\r\n' < "$idp_dir/$1"
}

# Usage: configure_idp <alias> <id file>...
configure_idp() {
	alias="$1"
	shift
	enabled=true
	for name in "$@"; do
		value=$(idp_value "$alias/$name")
		if [ -z "$value" ]; then
			enabled=false
			value=not-configured
		fi
		export "PAX_$(echo "${alias}_$name" | tr '[:lower:]' '[:upper:]')=$value"
	done
	secret=$(idp_value "$alias/client_secret")
	# The vault looks for <realm>_<name>.
	secret_file="$vault_dir/pax_$alias-client-secret"
	rm -f "$secret_file"
	if [ -z "$secret" ]; then
		enabled=false
	else
		(umask 077 && printf '%s' "$secret" > "$secret_file")
	fi
	export "PAX_$(echo "$alias" | tr '[:lower:]' '[:upper:]')_ENABLED=$enabled"
	echo "Social login $alias configured: $enabled" >&2
}

configure_idp google client_id
configure_idp facebook client_id

exec /opt/keycloak/bin/kc.sh "$@"
