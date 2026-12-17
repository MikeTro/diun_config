#!/usr/bin/env bash
# Install or start Diun using the compose.yaml in this repository.
set -Eeuo pipefail

# Always run from the directory containing this script.
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

die() {
    printf 'Fehler: %s\n' "$*" >&2
    exit 1
}

[[ -f compose.yaml ]] || die "compose.yaml wurde nicht gefunden."
command -v docker >/dev/null 2>&1 || die "Docker wurde nicht gefunden."
docker compose version >/dev/null 2>&1 || die "Docker Compose V2 wird benötigt."
docker info >/dev/null 2>&1 || die "Docker-Daemon ist nicht erreichbar. Prüfe Dienst und Berechtigungen."

# Never create or use a secret file that could be committed to Git.
if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if git ls-files --error-unmatch -- .env >/dev/null 2>&1; then
        die ".env wird bereits von Git verfolgt. Entferne sie zuerst aus dem Git-Index und prüfe die Historie."
    fi
    git check-ignore --quiet -- .env || die ".env ist nicht durch .gitignore ausgeschlossen."
fi

[[ ! -L .env ]] || die ".env ist ein symbolischer Link. Bitte verwende eine lokale Datei."
if [[ -e .env ]]; then
    [[ -f .env ]] || die ".env ist keine reguläre Datei."
    chmod 600 .env
    printf 'Vorhandene .env wird unverändert weiterverwendet.\n'
else
    [[ -t 0 ]] || die "Für die Erstinstallation wird ein interaktives Terminal benötigt."

    # Use the actual host name by default. Allow a custom name.
    default_hostname="$(hostname -s 2>/dev/null || hostname)" || die "Hostname konnte nicht ermittelt werden."
    read -r -p "Hostname [${default_hostname}]: " diun_hostname || die "Eingabe abgebrochen."
    diun_hostname="${diun_hostname:-$default_hostname}"
    [[ "$diun_hostname" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || die "Ungültiger Hostname."

    # Keep the topic out of the terminal output and shell history.
    ntfy_topic=''
    while [[ -z "$ntfy_topic" ]]; do
        read -r -s -p "Geheimes ntfy-Topic: " ntfy_topic || {
            printf '\n'
            die "Eingabe abgebrochen."
        }
        printf '\n'
        if [[ ! "$ntfy_topic" =~ ^[a-zA-Z0-9_-]+$ ]]; then
            printf 'Bitte nur das Topic eingeben (Buchstaben, Zahlen, - und _), keine vollständige URL.\n' >&2
            ntfy_topic=''
        fi
    done

    # Restrict access and refuse to overwrite even if .env was created meanwhile.
    (
        umask 077
        set -o noclobber
        printf '# Local Diun configuration (do not commit)\nDIUN_HOSTNAME=%s\nNTFY_TOPIC=%s\n' \
            "$diun_hostname" "$ntfy_topic" > .env
    ) || die ".env konnte nicht sicher erstellt werden."
    unset ntfy_topic
    printf 'Lokale .env wurde erstellt (Berechtigung 600).\n'
fi

# Ensure exported shell variables cannot override the selected .env values.
unset DIUN_HOSTNAME NTFY_TOPIC
compose=(docker compose --env-file .env -f compose.yaml)

# Validate without printing the interpolated configuration or topic.
printf 'Prüfe Docker-Compose-Konfiguration ...\n'
"${compose[@]}" config --quiet || die "Compose-Konfiguration ungültig. Prüfe die lokale .env."

printf 'Starte Diun ...\n'
"${compose[@]}" up -d || die "Diun konnte nicht gestartet werden."

printf '\nDiun wurde gestartet.\n'
printf 'Status: docker compose ps\n'
printf 'Logs:   docker compose logs -f diun\n'
printf 'Test:   docker compose exec diun diun notif test\n'
