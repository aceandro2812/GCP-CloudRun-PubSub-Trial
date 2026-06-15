# PowerShell Script to clean up all deployed GCP pipeline resources
$ErrorActionPreference = "Continue" # Continue on individual resource check failures to clean as much as possible

$PROJECT_ID = gcloud config get-value project
if ([string]::IsNullOrEmpty($PROJECT_ID)) {
    Write-Error "No Google Cloud Project ID is configured in gcloud CLI. Run 'gcloud config set project [PROJECT_ID]'"
    exit
}

$REGION = "us-central1"
$BUCKET_NAME = "${PROJECT_ID}-document-ingest"
$SOURCE_BUCKET_NAME = "run-sources-${PROJECT_ID}-${REGION}"
$DATASET_NAME = "document_processing"
$SERVICE_NAME = "document-processor"
$PUB_SUB_TOPIC = "document-uploads"
$PUB_SUB_SUB = "document-processor-push"
$RUN_SA_NAME = "document-processor-sa"
$PUBSUB_SA_NAME = "pubsub-invoker-sa"
$AR_REPO_NAME = "cloud-run-source-deploy"

Write-Host "============================================================"
Write-Host "Tearing down serverless event-driven pipeline (PowerShell)"
Write-Host "Project ID: $PROJECT_ID"
Write-Host "============================================================"

# 1. Delete Pub/Sub Subscription
$subExists = gcloud pubsub subscriptions describe "${PUB_SUB_SUB}" 2>$null
if ($subExists) {
    Write-Host "Deleting Pub/Sub subscription: ${PUB_SUB_SUB}"
    gcloud pubsub subscriptions delete "${PUB_SUB_SUB}" --quiet
}

# 2. Delete Pub/Sub Topic
$topicExists = gcloud pubsub topics describe "${PUB_SUB_TOPIC}" 2>$null
if ($topicExists) {
    Write-Host "Deleting Pub/Sub topic: ${PUB_SUB_TOPIC}"
    gcloud pubsub topics delete "${PUB_SUB_TOPIC}" --quiet
}

# 3. Delete Cloud Run Service
$serviceExists = gcloud run services describe "${SERVICE_NAME}" --region "${REGION}" 2>$null
if ($serviceExists) {
    Write-Host "Deleting Cloud Run service: ${SERVICE_NAME}"
    gcloud run services delete "${SERVICE_NAME}" --region "${REGION}" --quiet
}

# 4. Delete BigQuery Dataset (recursively)
$datasetExists = bq show "${DATASET_NAME}" 2>$null
if ($datasetExists) {
    Write-Host "Deleting BigQuery dataset (and tables): ${DATASET_NAME}"
    bq rm -r -f -d "${PROJECT_ID}:${DATASET_NAME}"
}

# 5. Delete GCS Buckets (recursively)
# Ingest Bucket
$bucketExists = gsutil ls -b "gs://${BUCKET_NAME}" 2>$null
if ($bucketExists) {
    Write-Host "Deleting GCS bucket (and all contents): gs://${BUCKET_NAME}"
    gsutil rm -r "gs://${BUCKET_NAME}"
}

# Cloud Run Source Code Upload Bucket
$sourceBucketExists = gsutil ls -b "gs://${SOURCE_BUCKET_NAME}" 2>$null
if ($sourceBucketExists) {
    Write-Host "Deleting GCS source code bucket (and all contents): gs://${SOURCE_BUCKET_NAME}"
    gsutil rm -r "gs://${SOURCE_BUCKET_NAME}"
}

# 6. Delete Artifact Registry Repository
$arRepoExists = gcloud artifacts repositories describe "${AR_REPO_NAME}" --location="${REGION}" 2>$null
if ($arRepoExists) {
    Write-Host "Deleting Artifact Registry Repository: ${AR_REPO_NAME}"
    gcloud artifacts repositories delete "${AR_REPO_NAME}" --location="${REGION}" --quiet
}

# 7. Delete Service Accounts
$RUN_SA_EMAIL = "${RUN_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
$runSaExists = gcloud iam service-accounts describe "${RUN_SA_EMAIL}" 2>$null
if ($runSaExists) {
    Write-Host "Deleting Service Account: ${RUN_SA_EMAIL}"
    gcloud iam service-accounts delete "${RUN_SA_EMAIL}" --quiet
}

$PUBSUB_SA_EMAIL = "${PUBSUB_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
$pubsubSaExists = gcloud iam service-accounts describe "${PUBSUB_SA_EMAIL}" 2>$null
if ($pubsubSaExists) {
    Write-Host "Deleting Service Account: ${PUBSUB_SA_EMAIL}"
    gcloud iam service-accounts delete "${PUBSUB_SA_EMAIL}" --quiet
}

Write-Host "============================================================"
Write-Host "Teardown Complete!"
Write-Host "All created resources have been successfully deleted."
Write-Host "============================================================"
