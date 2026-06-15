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
DATASET_NAME="document_processing"
TABLE_NAME="metadata"
SERVICE_NAME="document-processor"
PUB_SUB_TOPIC="document-uploads"
PUB_SUB_SUB="document-processor-push"
RUN_SA_NAME="document-processor-sa"
PUBSUB_SA_NAME="pubsub-invoker-sa"

echo "============================================================"
echo "Deploying serverless event-driven pipeline"
echo "Project ID: $PROJECT_ID"
echo "Region:     $REGION"
echo "============================================================"

# 1. Enable required GCP APIs
echo "Enabling necessary Google Cloud APIs..."
gcloud services enable \
  run.googleapis.com \
  pubsub.googleapis.com \
  storage.googleapis.com \
  bigquery.googleapis.com \
  iam.googleapis.com \
  cloudbuild.googleapis.com \
  artifactregistry.googleapis.com

PROJECT_NUMBER=$(gcloud projects describe "${PROJECT_ID}" --format="value(projectNumber)")

# Initialize Google Cloud Storage service agent (in case it doesn't exist)
echo "Initializing Google Cloud Storage service agent..."
gcloud beta services identity create --service=storage.googleapis.com --project="${PROJECT_ID}" >/dev/null

# 2. Create GCS Bucket
if gsutil ls -b "gs://${BUCKET_NAME}" >/dev/null 2>&1; then
  echo "GCS bucket gs://${BUCKET_NAME} already exists."
else
  echo "Creating GCS bucket: gs://${BUCKET_NAME}"
  gsutil mb -l "${REGION}" "gs://${BUCKET_NAME}"
fi

# 3. Create BigQuery Dataset and Table
echo "Checking BigQuery dataset and table..."
if ! bq show "${DATASET_NAME}" >/dev/null 2>&1; then
  echo "Creating BigQuery dataset: ${DATASET_NAME}"
  bq --location="${REGION}" mk --dataset "${PROJECT_ID}:${DATASET_NAME}"
fi

if ! bq show "${DATASET_NAME}.${TABLE_NAME}" >/dev/null 2>&1; then
  echo "Creating BigQuery table: ${DATASET_NAME}.${TABLE_NAME}"
  bq mk --table \
    --description "Document Processing OCR Metadata" \
    "${PROJECT_ID}:${DATASET_NAME}.${TABLE_NAME}" \
    ./schema.json
else
  echo "BigQuery table ${DATASET_NAME}.${TABLE_NAME} already exists."
fi

# 4. Create Service Account for Cloud Run
RUN_SA_EMAIL="${RUN_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${RUN_SA_EMAIL}" >/dev/null 2>&1; then
  echo "Creating service account for Cloud Run: ${RUN_SA_NAME}"
  gcloud iam service-accounts create "${RUN_SA_NAME}" \
    --description="Service account for the Cloud Run document processor service" \
    --display-name="Cloud Run Document Processor SA"
else
  echo "Service account ${RUN_SA_NAME} already exists."
fi

# Grant Cloud Run service account permissions
echo "Granting permissions to Cloud Run Service Account..."
gsutil iam ch "serviceAccount:${RUN_SA_EMAIL}:objectViewer" "gs://${BUCKET_NAME}"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${RUN_SA_EMAIL}" \
  --role="roles/bigquery.dataEditor" >/dev/null
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:${RUN_SA_EMAIL}" \
  --role="roles/bigquery.jobUser" >/dev/null

# Grant Cloud Build Default Compute Service Account the required roles to build and push container images
echo "Granting IAM permissions to default Compute Service Account for Cloud Build..."
COMPUTE_SA_EMAIL="${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${COMPUTE_SA_EMAIL}" --role="roles/storage.admin" >/dev/null
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${COMPUTE_SA_EMAIL}" --role="roles/artifactregistry.writer" >/dev/null
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${COMPUTE_SA_EMAIL}" --role="roles/logging.logWriter" >/dev/null

# 5. Build and Deploy Flask app to Cloud Run
echo "Deploying Cloud Run service: ${SERVICE_NAME}..."
gcloud run deploy "${SERVICE_NAME}" \
  --source . \
  --region "${REGION}" \
  --service-account "${RUN_SA_EMAIL}" \
  --set-env-vars "BQ_DATASET=${DATASET_NAME},BQ_TABLE=${TABLE_NAME}" \
  --no-allow-unauthenticated

# Get the URL of the deployed Cloud Run service
SERVICE_URL=$(gcloud run services describe "${SERVICE_NAME}" --platform managed --region "${REGION}" --format 'value(status.url)')
echo "Cloud Run Service URL: ${SERVICE_URL}"

# 6. Create Pub/Sub Topic and GCS Notification
if ! gcloud pubsub topics describe "${PUB_SUB_TOPIC}" >/dev/null 2>&1; then
  echo "Creating Pub/Sub topic: ${PUB_SUB_TOPIC}"
  gcloud pubsub topics create "${PUB_SUB_TOPIC}"
else
  echo "Pub/Sub topic ${PUB_SUB_TOPIC} already exists."
fi

# Grant GCS service agent permission to publish to the Pub/Sub topic
echo "Granting Pub/Sub Publisher role to Storage service agent..."
GCS_SA_EMAIL="service-${PROJECT_NUMBER}@gs-project-accounts.iam.gserviceaccount.com"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${GCS_SA_EMAIL}" --role="roles/pubsub.publisher" >/dev/null

# Configure GCS bucket to send object finalize notifications to Pub/Sub
echo "Setting up GCS bucket notification to Pub/Sub..."
NOTIFICATION_EXISTS=$(gsutil notification list "gs://${BUCKET_NAME}" 2>/dev/null | grep -c "${PUB_SUB_TOPIC}" || true)
if [ "$NOTIFICATION_EXISTS" -eq 0 ]; then
  gsutil notification create -f json -t "${PUB_SUB_TOPIC}" -e OBJECT_FINALIZE "gs://${BUCKET_NAME}"
else
  echo "GCS notification trigger to Pub/Sub topic is already configured."
fi

# 7. Create Pub/Sub Push Subscription to invoke Cloud Run
PUBSUB_SA_EMAIL="${PUBSUB_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${PUBSUB_SA_EMAIL}" >/dev/null 2>&1; then
  echo "Creating Pub/Sub invoker service account: ${PUBSUB_SA_NAME}"
  gcloud iam service-accounts create "${PUBSUB_SA_NAME}" \
    --description="Service account for Pub/Sub to invoke Cloud Run service" \
    --display-name="PubSub Invoker SA"
else
  echo "Service account ${PUBSUB_SA_NAME} already exists."
fi

# Grant Pub/Sub invoker service account permission to call the Cloud Run service
echo "Granting Run Invoker permission to Pub/Sub SA..."
gcloud run services add-iam-policy-binding "${SERVICE_NAME}" \
  --region "${REGION}" \
  --member="serviceAccount:${PUBSUB_SA_EMAIL}" \
  --role="roles/run.invoker" >/dev/null

# Enable Pub/Sub to create authentication tokens using this Service Account
echo "Granting Service Account Token Creator role to Pub/Sub Service Agent..."
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:service-${PROJECT_NUMBER}@gcp-sa-pubsub.iam.gserviceaccount.com" \
  --role="roles/iam.serviceAccountTokenCreator" >/dev/null

# Create the Pub/Sub Push Subscription
if ! gcloud pubsub subscriptions describe "${PUB_SUB_SUB}" >/dev/null 2>&1; then
  echo "Creating Pub/Sub push subscription: ${PUB_SUB_SUB}"
  gcloud pubsub subscriptions create "${PUB_SUB_SUB}" \
    --topic "${PUB_SUB_TOPIC}" \
    --push-endpoint "${SERVICE_URL}" \
    --push-auth-service-account "${PUBSUB_SA_EMAIL}"
else
  echo "Updating existing Pub/Sub push subscription: ${PUB_SUB_SUB}"
  gcloud pubsub subscriptions update "${PUB_SUB_SUB}" \
    --push-endpoint "${SERVICE_URL}" \
    --push-auth-service-account "${PUBSUB_SA_EMAIL}"
fi

echo "============================================================"
echo "Deployment Complete!"
echo "Ingest Bucket:  gs://${BUCKET_NAME}"
echo "BigQuery Table: ${PROJECT_ID}.${DATASET_NAME}.${TABLE_NAME}"
echo "Cloud Run:      ${SERVICE_URL}"
echo "============================================================"
