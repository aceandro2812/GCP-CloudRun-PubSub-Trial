#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status
set -e

# Configuration variables
PROJECT_ID=$(gcloud config get-value project)
if [ -z "$PROJECT_ID" ]; then
  echo "Error: No Google Cloud Project ID is configured in gcloud CLI."
  echo "Please run: gcloud config set project [PROJECT_ID]"
  exit 1
fi

REGION="us-central1"
BUCKET_NAME="${PROJECT_ID}-document-ingest"
SOURCE_BUCKET_NAME="run-sources-${PROJECT_ID}-${REGION}"
DATASET_NAME="document_processing"
SERVICE_NAME="document-processor"
PUB_SUB_TOPIC="document-uploads"
PUB_SUB_SUB="document-processor-push"
RUN_SA_NAME="document-processor-sa"
PUBSUB_SA_NAME="pubsub-invoker-sa"
AR_REPO_NAME="cloud-run-source-deploy"

echo "============================================================"
echo "Tearing down serverless event-driven pipeline"
echo "Project ID: $PROJECT_ID"
echo "============================================================"

# 1. Delete Pub/Sub Subscription
if gcloud pubsub subscriptions describe "${PUB_SUB_SUB}" >/dev/null 2>&1; then
  echo "Deleting Pub/Sub subscription: ${PUB_SUB_SUB}"
  gcloud pubsub subscriptions delete "${PUB_SUB_SUB}" --quiet
fi

# 2. Delete Pub/Sub Topic
if gcloud pubsub topics describe "${PUB_SUB_TOPIC}" >/dev/null 2>&1; then
  echo "Deleting Pub/Sub topic: ${PUB_SUB_TOPIC}"
  gcloud pubsub topics delete "${PUB_SUB_TOPIC}" --quiet
fi

# 3. Delete Cloud Run Service
if gcloud run services describe "${SERVICE_NAME}" --region "${REGION}" >/dev/null 2>&1; then
  echo "Deleting Cloud Run service: ${SERVICE_NAME}"
  gcloud run services delete "${SERVICE_NAME}" --region "${REGION}" --quiet
fi

# 4. Delete BigQuery Dataset (and all tables inside it recursively)
if bq show "${DATASET_NAME}" >/dev/null 2>&1; then
  echo "Deleting BigQuery dataset (and tables): ${DATASET_NAME}"
  bq rm -r -f -d "${PROJECT_ID}:${DATASET_NAME}"
fi

# 5. Delete GCS Buckets (recursively)
# Ingest Bucket
if gsutil ls -b "gs://${BUCKET_NAME}" >/dev/null 2>&1; then
  echo "Deleting GCS bucket (and all contents): gs://${BUCKET_NAME}"
  gsutil rm -r "gs://${BUCKET_NAME}"
fi

# Cloud Run Source Code Upload Bucket
if gsutil ls -b "gs://${SOURCE_BUCKET_NAME}" >/dev/null 2>&1; then
  echo "Deleting GCS source code bucket (and all contents): gs://${SOURCE_BUCKET_NAME}"
  gsutil rm -r "gs://${SOURCE_BUCKET_NAME}"
fi

# 6. Delete Artifact Registry Repository
if gcloud artifacts repositories describe "${AR_REPO_NAME}" --location="${REGION}" >/dev/null 2>&1; then
  echo "Deleting Artifact Registry Repository: ${AR_REPO_NAME}"
  gcloud artifacts repositories delete "${AR_REPO_NAME}" --location="${REGION}" --quiet
fi

# 7. Delete Service Accounts
RUN_SA_EMAIL="${RUN_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
if gcloud iam service-accounts describe "${RUN_SA_EMAIL}" >/dev/null 2>&1; then
  echo "Deleting Service Account: ${RUN_SA_EMAIL}"
  gcloud iam service-accounts delete "${RUN_SA_EMAIL}" --quiet
fi

PUBSUB_SA_EMAIL="${PUBSUB_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
if gcloud iam service-accounts describe "${PUBSUB_SA_EMAIL}" >/dev/null 2>&1; then
  echo "Deleting Service Account: ${PUBSUB_SA_EMAIL}"
  gcloud iam service-accounts delete "${PUBSUB_SA_EMAIL}" --quiet
fi

echo "============================================================"
echo "Teardown Complete!"
echo "All created resources have been successfully deleted."
echo "============================================================"
