# Serverless Event-Driven Document Processing Pipeline on Google Cloud

We will build a serverless event-driven pipeline where file uploads to Google Cloud Storage (GCS) trigger a Pub/Sub message, which pushes a notification to a Flask-based Cloud Run service. The service downloads the text file from GCS, performs basic text-based metadata extraction (word count, simple tags, file name, timestamp), and streams that metadata into a BigQuery table.

## Proposed Components and Files

### 1. Cloud Run Service (Flask)
- A Flask app (`app.py`) that accepts POST requests from the Pub/Sub push subscription.
- Downloads the uploaded text file from Google Cloud Storage using `google-cloud-storage`.
- Extracts:
  - `filename`: Name of the uploaded file.
  - `date`: Extraction/processing timestamp.
  - `tags`: Extracted simple tags (e.g. searching for common keywords in the text).
  - `word_count`: Number of words in the text file.
- Streams metadata to a BigQuery table using `google-cloud-bigquery`.

### 2. Infrastructure Deployment Script
- A shell script (`deploy.sh`) using `gcloud` CLI commands to:
  - Create the GCS bucket.
  - Enable Pub/Sub notifications on the GCS bucket to publish events to a Pub/Sub topic.
  - Create the BigQuery dataset and table.
  - Create a Service Account for the Cloud Run service with GCS reader and BigQuery writer permissions.
  - Create a Service Account for the Pub/Sub push subscription to authenticate requests to the Cloud Run service.
  - Deploy the Cloud Run service from the local directory.
  - Create the Pub/Sub push subscription pointing to the Cloud Run service.

### 3. Local Testing Setup
- A test script (`test_app.py`) that uses `unittest.mock` or pytest to mock the GCS and BigQuery APIs.
- Simulates the Pub/Sub message payload and invokes the Flask application's endpoint locally.

---

## File Structure

All files will be placed in the workspace root `C:/Users/iyer-10/Documents/antigravity/agitated-hopper/`:
- [NEW] [app.py](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/app.py)
- [NEW] [requirements.txt](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/requirements.txt)
- [NEW] [Dockerfile](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/Dockerfile)
- [NEW] [deploy.sh](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/deploy.sh)
- [NEW] [test_app.py](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/test_app.py)

---

## Verification Plan

### Automated/Unit Testing
- Run `python test_app.py` to verify that the Flask server processes the simulated Pub/Sub event, fetches/simulates text document processing, and calls the BigQuery stream function with the correct payload structure.

### Manual Verification (GCP Deployment Validation)
- The user can run `./deploy.sh` (or copy individual commands) to provision the resources.
- Upload a sample text file to the GCS bucket.
- Check Cloud Run logs to see the Pub/Sub request payload processing.
- Verify the metadata table in BigQuery to ensure the record has been created.
