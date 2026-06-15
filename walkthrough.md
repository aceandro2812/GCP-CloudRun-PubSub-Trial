# Walkthrough: Serverless Event-Driven Document Processing Pipeline

We have successfully designed, built, and tested a serverless event-driven document processing pipeline on Google Cloud. Below is a detailed walkthrough of the files created, our local verification steps, and how you can run the deployment and teardown scripts.

---

## 1. Files Implemented

### Application Code & Configuration
- **[requirements.txt](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/requirements.txt)**: Specifies project dependencies including Flask, Gunicorn, and Google Cloud SDKs.
- **[app.py](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/app.py)**: The main entrypoint for the Cloud Run microservice. It exposes a POST route `/` that listens for Pub/Sub push messages, downloads text files from GCS, extracts word count/tags metadata, and inserts them into BigQuery.
- **[Dockerfile](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/Dockerfile)**: Docker containerization configuration suited for deploying Flask with Gunicorn to Google Cloud Run.

### Deployment, Teardown & Schema
- **[schema.json](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/schema.json)**: The BigQuery schema declaration specifying data types for `filename`, `date`, `tags` (repeated string), and `word_count`.
- **[deploy.sh](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/deploy.sh)** / **[deploy.ps1](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/deploy.ps1)**: Shell/PowerShell scripts to orchestrate all GCP resource provisioning and deployment via `gcloud` CLI.
- **[destroy.sh](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/destroy.sh)** / **[destroy.ps1](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/destroy.ps1)**: Shell/PowerShell scripts to completely delete all deployed pipeline resources and ensure no ongoing costs.

---

## 2. Test Execution & Results

We ran local tests by installing dependencies and running `test_app.py`. All tests executed successfully:

```
Ran 4 tests in 0.022s

OK
```

---

## 3. How to Deploy

To provision the infrastructure and deploy the service, ensure you are authenticated to Google Cloud and have selected the correct target project in `gcloud`.

### Option A: Bash Script (Linux / macOS / Git Bash on Windows)
```bash
chmod +x deploy.sh
./deploy.sh
```

### Option B: PowerShell (Windows)
```powershell
.\deploy.ps1
```

Once deployment is complete, upload any `.txt` file containing content to your newly created Cloud Storage bucket. The pipeline will automatically extract the metadata and stream it directly into your BigQuery table.

---

## 4. How to Clean Up (Tear Down)

To completely remove all resources created for this pipeline and ensure you do not incur any GCP charges:

### Option A: Bash Script (Linux / macOS / Git Bash on Windows)
```bash
chmod +x destroy.sh
./destroy.sh
```

### Option B: PowerShell (Windows)
```powershell
.\destroy.ps1
```
