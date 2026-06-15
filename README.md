# [Day 1 Assignment] 5-Day AI Agents: Intensive Vibe Coding Course With Google

<div align="center">
  <img src="https://img.shields.io/badge/GCP-Cloud--Native-blue?style=for-the-badge&logo=google-cloud" alt="GCP Cloud Native" />
  <img src="https://img.shields.io/badge/Python-Flask-orange?style=for-the-badge&logo=flask" alt="Flask" />
  <img src="https://img.shields.io/badge/BigQuery-Streaming-violet?style=for-the-badge&logo=google-bigquery" alt="BigQuery" />
</div>

---

## 📖 Overview
This repository contains the complete implementation for the **Day 1 Assignment** of the **5-Day AI Agents: Intensive Vibe Coding Course With Google**. 

We built a serverless, event-driven document processing pipeline on Google Cloud Platform (GCP). When text files are uploaded to Cloud Storage, they trigger a Pub/Sub message which pushes a notification to a Flask-based Cloud Run microservice. The service extracts key metadata (word count, simulated OCR tags) and streams it directly into a BigQuery dataset, while providing a beautiful interactive glassmorphic dashboard to monitor the processed files.

---

## 🏗️ Architecture

```mermaid
graph LR
    User[User Uploads File] --> GCS[Cloud Storage Ingest Bucket]
    GCS -->|Object Finalize Notification| PubSub[Pub/Sub Topic]
    PubSub -->|Authenticated HTTPS Push| CloudRun[Flask on Cloud Run]
    CloudRun -->|Download File| GCS
    CloudRun -->|Extract Metadata| OCR[Simulated OCR & Word Count]
    OCR -->|Stream Record| BQ[(BigQuery Table)]
    User -->|GET / Dashboard| CloudRun
```

---

## 📂 Project Artifacts

We created a fully complete, self-contained suite of scripts and applications:

### 🖥️ Application Core
* **[app.py](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/app.py)**: Handles both GCS Pub/Sub webhook events and queries BigQuery to return JSON data.
* **[templates/index.html](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/templates/index.html)**: Interactive, glassmorphic UI dashboard showing metrics, document list, and clickable tags for live filtering.
* **[requirements.txt](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/requirements.txt)**: Python package requirements.
* **[Dockerfile](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/Dockerfile)**: Docker image specification for Cloud Run deployment.

### ⚙️ Automation Scripts
* **[deploy.ps1](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/deploy.ps1)** / **[deploy.sh](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/deploy.sh)**: Automates project provisioning: GCS buckets, BigQuery dataset/table schemas, Service Accounts, IAM token credentials, and Cloud Run source builds.
* **[destroy.ps1](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/destroy.ps1)** / **[destroy.sh](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/destroy.sh)**: Tenders zero lingering costs by recursively deleting all GCS buckets (including code source containers), BigQuery datasets, Pub/Sub configurations, and Artifact Registry repositories.

### 📊 Schemas & Tests
* **[schema.json](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/schema.json)**: BigQuery schema describing column fields, types, and repeated modes.
* **[test_app.py](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/test_app.py)**: Complete unit tests using mock GCS/BigQuery wrappers to run and pass tests without live GCP calls.
* **[run_results.md](file:///C:/Users/iyer-10/Documents/antigravity/agitated-hopper/run_results.md)**: Proof-of-work documentation showing the verified end-to-end ingestion pipeline execution metrics.

---

## 🚀 Getting Started

### 1. Prerequisites
Configure your local Google Cloud CLI project target:
```powershell
gcloud config set project [YOUR_PROJECT_ID]
```

### 2. Provision and Deploy
Run the deployment script to provision resources and deploy the Cloud Run instance:
```powershell
# PowerShell (Windows)
powershell -ExecutionPolicy Bypass -File .\deploy.ps1

# Bash (Linux/macOS)
./deploy.sh
```

### 3. Verify
Upload the sample document to your bucket to trigger the pipeline:
```powershell
gcloud storage cp sample_doc.txt gs://[PROJECT_ID]-document-ingest/
```
Go to the **Cloud Run URL** in your browser to view the real-time analytics dashboard and filter by the extracted tags!

### 4. Zero-Cost Clean Up
Once done, tear down all resources recursively:
```powershell
powershell -ExecutionPolicy Bypass -File .\destroy.ps1
```
