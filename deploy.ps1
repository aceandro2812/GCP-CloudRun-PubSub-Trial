# Powershell Script to Deploy GCP serverless event-driven pipeline
$ErrorActionPreference = "Continue" # Do not stop on native commands returning non-zero exit codes

# Configuration variables
$PROJECT_ID = gcloud config get-value project
if ([string]::IsNullOrEmpty($PROJECT_ID)) {
    Write-Error "No Google Cloud Project ID is configured in gcloud CLI. Run 'gcloud config set project [PROJECT_ID]'"
    exit
}

$REGION = "us-central1"
$BUCKET_NAME = "${PROJECT_ID}-document-ingest"
$DATASET_NAME = "document_processing"
$TABLE_NAME = "metadata"
$SERVICE_NAME = "document-processor"
$PUB_SUB_TOPIC = "document-uploads"
$PUB_SUB_SUB = "document-processor-push"
$RUN_SA_NAME = "document-processor-sa"
$PUBSUB_SA_NAME = "pubsub-invoker-sa"

Write-Host "============================================================"
Write-Host "Deploying serverless event-driven pipeline (PowerShell)"
Write-Host "Project ID: $PROJECT_ID"
Write-Host "Region:     $REGION"
Write-Host "============================================================"

# 1. Enable required GCP APIs
Write-Host "Enabling necessary Google Cloud APIs..."
gcloud services enable run.googleapis.com pubsub.googleapis.com storage.googleapis.com bigquery.googleapis.com iam.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com
if ($LASTEXITCODE -ne 0) { throw "Failed to enable Google Cloud APIs." }

# Get Project Number for Service Accounts
$PROJECT_NUMBER = gcloud projects describe "${PROJECT_ID}" --format="value(projectNumber)"
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrEmpty($PROJECT_NUMBER)) {
    throw "Failed to retrieve Google Cloud Project Number."
}

# Initialize Google Cloud Storage service agent (in case it doesn't exist)
Write-Host "Initializing Google Cloud Storage service agent..."
gcloud beta services identity create --service=storage.googleapis.com --project="${PROJECT_ID}" >$null

# 2. Create GCS Bucket
Write-Host "Checking GCS bucket..."
$null = gsutil ls -b "gs://${BUCKET_NAME}" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "GCS bucket gs://${BUCKET_NAME} already exists."
} else {
    Write-Host "Creating GCS bucket: gs://${BUCKET_NAME}"
    gsutil mb -l "${REGION}" "gs://${BUCKET_NAME}"
    if ($LASTEXITCODE -ne 0) { throw "Failed to create GCS bucket." }
}

# 3. Create BigQuery Dataset and Table
Write-Host "Checking BigQuery dataset and table..."
$null = bq show "${DATASET_NAME}" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "BigQuery dataset ${DATASET_NAME} exists."
} else {
    Write-Host "Creating BigQuery dataset: ${DATASET_NAME}"
    bq --location="${REGION}" mk --dataset "${PROJECT_ID}:${DATASET_NAME}"
    if ($LASTEXITCODE -ne 0) { throw "Failed to create BigQuery dataset." }
}

$null = bq show "${DATASET_NAME}.${TABLE_NAME}" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "BigQuery table ${DATASET_NAME}.${TABLE_NAME} already exists."
} else {
    Write-Host "Creating BigQuery table: ${DATASET_NAME}.${TABLE_NAME}"
    bq mk --table --description "Document Processing OCR Metadata" "${PROJECT_ID}:${DATASET_NAME}.${TABLE_NAME}" .\schema.json
    if ($LASTEXITCODE -ne 0) { throw "Failed to create BigQuery table." }
}

# 4. Create Service Account for Cloud Run
$RUN_SA_EMAIL = "${RUN_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
$null = gcloud iam service-accounts describe "${RUN_SA_EMAIL}" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "Service account ${RUN_SA_NAME} already exists."
} else {
    Write-Host "Creating service account for Cloud Run: ${RUN_SA_NAME}"
    gcloud iam service-accounts create "${RUN_SA_NAME}" --description="Service account for the Cloud Run document processor service" --display-name="Cloud Run Document Processor SA"
    if ($LASTEXITCODE -ne 0) { throw "Failed to create Service Account." }
}

# Grant Cloud Run service account permissions
Write-Host "Granting permissions to Cloud Run Service Account..."
gsutil iam ch "serviceAccount:${RUN_SA_EMAIL}:objectViewer" "gs://${BUCKET_NAME}"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${RUN_SA_EMAIL}" --role="roles/bigquery.dataEditor" >$null
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${RUN_SA_EMAIL}" --role="roles/bigquery.jobUser" >$null

# Grant Cloud Build Default Compute Service Account the required roles to build and push container images
Write-Host "Granting IAM permissions to default Compute Service Account for Cloud Build..."
$COMPUTE_SA_EMAIL = "${PROJECT_NUMBER}-compute@developer.gserviceaccount.com"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${COMPUTE_SA_EMAIL}" --role="roles/storage.admin" >$null
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${COMPUTE_SA_EMAIL}" --role="roles/artifactregistry.writer" >$null
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${COMPUTE_SA_EMAIL}" --role="roles/logging.logWriter" >$null

# 5. Build and Deploy Flask app to Cloud Run
Write-Host "Deploying Cloud Run service: ${SERVICE_NAME}..."
gcloud run deploy "${SERVICE_NAME}" --source . --region "${REGION}" --service-account "${RUN_SA_EMAIL}" --set-env-vars "BQ_DATASET=${DATASET_NAME},BQ_TABLE=${TABLE_NAME}" --no-allow-unauthenticated
if ($LASTEXITCODE -ne 0) { throw "Failed to deploy Cloud Run service." }

# Get the URL of the deployed Cloud Run service
$SERVICE_URL = gcloud run services describe "${SERVICE_NAME}" --platform managed --region "${REGION}" --format 'value(status.url)'
Write-Host "Cloud Run Service URL: ${SERVICE_URL}"

# 6. Create Pub/Sub Topic and GCS Notification
$null = gcloud pubsub topics describe "${PUB_SUB_TOPIC}" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "Pub/Sub topic ${PUB_SUB_TOPIC} already exists."
} else {
    Write-Host "Creating Pub/Sub topic: ${PUB_SUB_TOPIC}"
    gcloud pubsub topics create "${PUB_SUB_TOPIC}"
    if ($LASTEXITCODE -ne 0) { throw "Failed to create Pub/Sub topic." }
}

# Grant GCS service agent permission to publish to the Pub/Sub topic
Write-Host "Granting Pub/Sub Publisher role to Storage service agent..."
$GCS_SA_EMAIL = "service-${PROJECT_NUMBER}@gs-project-accounts.iam.gserviceaccount.com"
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:${GCS_SA_EMAIL}" --role="roles/pubsub.publisher" >$null

# Configure GCS bucket to send object finalize notifications to Pub/Sub
Write-Host "Setting up GCS bucket notification to Pub/Sub..."
$notificationList = gsutil notification list "gs://${BUCKET_NAME}" 2>$null
$notificationExists = $false
if ($notificationList) {
    foreach ($line in $notificationList) {
        if ($line -like "*${PUB_SUB_TOPIC}*") {
            $notificationExists = $true
            break
        }
    }
}
if (-not $notificationExists) {
    gsutil notification create -f json -t "${PUB_SUB_TOPIC}" -e OBJECT_FINALIZE "gs://${BUCKET_NAME}"
    if ($LASTEXITCODE -ne 0) { throw "Failed to create GCS notification configuration." }
} else {
    Write-Host "GCS notification trigger to Pub/Sub topic is already configured."
}

# 7. Create Pub/Sub Push Subscription to invoke Cloud Run
$PUBSUB_SA_EMAIL = "${PUBSUB_SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
$null = gcloud iam service-accounts describe "${PUBSUB_SA_EMAIL}" 2>$null
if ($LASTEXITCODE -eq 0) {
    Write-Host "Service account ${PUBSUB_SA_NAME} already exists."
} else {
    Write-Host "Creating Pub/Sub invoker service account: ${PUBSUB_SA_NAME}"
    gcloud iam service-accounts create "${PUBSUB_SA_NAME}" --description="Service account for Pub/Sub to invoke Cloud Run service" --display-name="PubSub Invoker SA"
    if ($LASTEXITCODE -ne 0) { throw "Failed to create Pub/Sub invoker service account." }
}

# Grant Pub/Sub invoker service account permission to call the Cloud Run service
Write-Host "Granting Run Invoker permission to Pub/Sub SA..."
gcloud run services add-iam-policy-binding "${SERVICE_NAME}" --region "${REGION}" --member="serviceAccount:${PUBSUB_SA_EMAIL}" --role="roles/run.invoker" >$null

# Enable Pub/Sub to create authentication tokens using this Service Account
Write-Host "Granting Service Account Token Creator role to Pub/Sub Service Agent..."
gcloud projects add-iam-policy-binding "${PROJECT_ID}" --member="serviceAccount:service-${PROJECT_NUMBER}@gcp-sa-pubsub.iam.gserviceaccount.com" --role="roles/iam.serviceAccountTokenCreator" >$null

# Create the Pub/Sub Push Subscription
$null = gcloud pubsub subscriptions describe "${PUB_SUB_SUB}" 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Creating Pub/Sub push subscription: ${PUB_SUB_SUB}"
    gcloud pubsub subscriptions create "${PUB_SUB_SUB}" --topic "${PUB_SUB_TOPIC}" --push-endpoint "${SERVICE_URL}" --push-auth-service-account "${PUBSUB_SA_EMAIL}"
    if ($LASTEXITCODE -ne 0) { throw "Failed to create Pub/Sub subscription." }
} else {
    Write-Host "Updating existing Pub/Sub push subscription: ${PUB_SUB_SUB}"
    gcloud pubsub subscriptions update "${PUB_SUB_SUB}" --push-endpoint "${SERVICE_URL}" --push-auth-service-account "${PUBSUB_SA_EMAIL}"
    if ($LASTEXITCODE -ne 0) { throw "Failed to update Pub/Sub subscription." }
}

Write-Host "============================================================"
Write-Host "Deployment Complete!"
Write-Host "Ingest Bucket:  gs://${BUCKET_NAME}"
Write-Host "BigQuery Table: ${PROJECT_ID}.${DATASET_NAME}.${TABLE_NAME}"
Write-Host "Cloud Run:      ${SERVICE_URL}"
Write-Host "============================================================"
