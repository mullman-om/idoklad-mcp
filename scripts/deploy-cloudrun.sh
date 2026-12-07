#!/usr/bin/env bash
# Nasazení konektoru iDoklad na Google Cloud Run (projekt om-automatizace).
# Spouští se v Google Cloud Shell. Klíče k iDokladu se zadávají ručně a ukládají
# jen do Google Secret Manager – nikam jinam.
set -euo pipefail
PROJECT=om-automatizace
REGION=europe-west1
gcloud config set project "$PROJECT" >/dev/null
echo "== Zapínám služby Google Cloud =="
gcloud services enable run.googleapis.com cloudbuild.googleapis.com secretmanager.googleapis.com artifactregistry.googleapis.com

SRC="$HOME/idoklad-mcp"
[ -d "$SRC" ] || git clone -q -b cloud-run https://github.com/mullman-om/idoklad-mcp "$SRC"
git -C "$SRC" pull -q

PROJNUM=$(gcloud projects describe "$PROJECT" --format='value(projectNumber)')
SA="$PROJNUM-compute@developer.gserviceaccount.com"

put_secret() { # name value
  if gcloud secrets describe "$1" >/dev/null 2>&1; then
    printf '%s' "$2" | gcloud secrets versions add "$1" --data-file=- >/dev/null
  else
    printf '%s' "$2" | gcloud secrets create "$1" --data-file=- --replication-policy=automatic >/dev/null
  fi
  gcloud secrets add-iam-policy-binding "$1" --member="serviceAccount:$SA" --role=roles/secretmanager.secretAccessor >/dev/null
}

deploy() { # service label
  local svc=$1 label=$2
  echo
  echo "== $label =="
  read -rp  "  Client ID: " cid
  read -rsp "  Client Secret (nezobrazuje se): " csec; echo
  read -rp  "  Application ID: " appid
  local path; path=$(openssl rand -hex 24)
  put_secret "$svc-client-id" "$cid"
  put_secret "$svc-client-secret" "$csec"
  put_secret "$svc-application-id" "$appid"
  put_secret "$svc-path" "$path"
  gcloud run deploy "$svc" --source "$SRC" --region "$REGION" --allow-unauthenticated \
    --min-instances 0 --max-instances 1 --memory 256Mi --cpu 1 \
    --set-env-vars IDOKLAD_READ_ONLY=false \
    --set-secrets "IDOKLAD_CLIENT_ID=$svc-client-id:latest,IDOKLAD_CLIENT_SECRET=$svc-client-secret:latest,IDOKLAD_APPLICATION_ID=$svc-application-id:latest,MCP_PATH_SECRET=$svc-path:latest" \
    --quiet
  local url; url=$(gcloud run services describe "$svc" --region "$REGION" --format='value(status.url)')
  echo "  HOTOVO. Adresa konektoru (tajná, nikomu neposílat): $url/mcp/$path"
}

deploy idoklad-online-makers "iDoklad – Online Makers"
deploy idoklad-osvc "iDoklad – OSVČ"
echo
echo "Vše hotovo."
