import base64
import datetime
import json
import logging
import os
import re

from flask import Flask, request, jsonify, render_template
from google.cloud import storage
from google.cloud import bigquery

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = Flask(__name__)

# Read environment variables or use defaults
PROJECT_ID = os.environ.get("GOOGLE_CLOUD_PROJECT")
BQ_DATASET = os.environ.get("BQ_DATASET", "document_processing")
BQ_TABLE = os.environ.get("BQ_TABLE", "metadata")

# Initialize GCP clients
# Note: Clients will use Application Default Credentials (ADC) automatically
storage_client = storage.Client()
bq_client = bigquery.Client()

def extract_metadata(text, filename):
    """
    Simulated OCR metadata extraction.
    Counts words and extracts simple tags based on keywords.
    """
    # Clean and split text into words
    words = re.findall(r'\b\w+\b', text.lower())
    word_count = len(words)
    
    # Simple rule-based tag extraction
    tag_keywords = {
        "invoice": ["invoice", "bill", "payment", "due", "amount", "charge"],
        "receipt": ["receipt", "paid", "transaction", "purchase", "store"],
        "report": ["report", "analysis", "summary", "finding", "annual", "quarterly"],
        "confidential": ["confidential", "private", "secret", "proprietary"],
        "urgent": ["urgent", "asap", "immediate", "important", "deadline"]
    }
    
    tags = []
    text_lower = text.lower()
    for tag, keywords in tag_keywords.items():
        if any(keyword in text_lower for keyword in keywords):
            tags.append(tag)
            
    # Default tag if none match
    if not tags:
        tags.append("general")
        
    return {
        "filename": filename,
        "date": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "tags": tags,
        "word_count": word_count
    }

@app.route("/", methods=["GET"])
def index():
    """
    Renders the web dashboard UI.
    """
    return render_template("index.html")

@app.route("/api/documents", methods=["GET"])
def get_documents():
    """
    API endpoint that queries BigQuery for the list of processed documents.
    """
    try:
        table_ref = f"{PROJECT_ID}.{BQ_DATASET}.{BQ_TABLE}" if PROJECT_ID else f"{BQ_DATASET}.{BQ_TABLE}"
        query = f"SELECT filename, date, tags, word_count FROM `{table_ref}` ORDER BY date DESC LIMIT 100"
        query_job = bq_client.query(query)
        results = query_job.result()
        
        documents = []
        for row in results:
            # Row mapping
            documents.append({
                "filename": row.filename,
                "date": row.date.isoformat() if hasattr(row.date, "isoformat") else str(row.date),
                # BigQuery repeated fields are returned as lists
                "tags": list(row.tags) if row.tags else [],
                "word_count": row.word_count
            })
            
        return jsonify({"documents": documents}), 200
    except Exception as e:
        logger.exception(f"Error querying BigQuery: {e}")
        return jsonify({"error": str(e), "documents": []}), 500

@app.route("/", methods=["POST"])
def process_pubsub_message():
    """
    Endpoint that receives Pub/Sub push messages.
    """
    envelope = request.get_json()
    if not envelope:
        msg = "no Pub/Sub message received"
        logger.error(msg)
        return f"Bad Request: {msg}", 400

    if not isinstance(envelope, dict) or "message" not in envelope:
        msg = "invalid Pub/Sub message format"
        logger.error(msg)
        return f"Bad Request: {msg}", 400

    pubsub_message = envelope["message"]
    
    # Extract attributes from GCS Notification (if present)
    attributes = pubsub_message.get("attributes", {})
    bucket_name = attributes.get("bucketId")
    object_name = attributes.get("objectId")
    event_type = attributes.get("eventType")
    
    # Alternatively, if GCS event payload is in the data field
    if not bucket_name or not object_name:
        if "data" in pubsub_message:
            try:
                data_str = base64.b64decode(pubsub_message["data"]).decode("utf-8")
                data_json = json.loads(data_str)
                bucket_name = data_json.get("bucket")
                object_name = data_json.get("name")
            except Exception as e:
                logger.warning(f"Could not parse data payload: {e}")

    if not bucket_name or not object_name:
        logger.info("Message received but GCS bucket or object information is missing. Skipping processing.")
        return jsonify({"status": "ignored", "reason": "missing bucket or object ID"}), 200

    # We only process object creation events (OBJECT_FINALIZE)
    if event_type and event_type != "OBJECT_FINALIZE":
        logger.info(f"Skipping event type: {event_type}")
        return jsonify({"status": "ignored", "reason": f"unsupported event type: {event_type}"}), 200

    logger.info(f"Processing file gs://{bucket_name}/{object_name}")

    try:
        # 1. Download file from GCS
        bucket = storage_client.bucket(bucket_name)
        blob = bucket.blob(object_name)
        
        # Check if the blob exists
        if not blob.exists():
            logger.error(f"Blob gs://{bucket_name}/{object_name} does not exist.")
            return jsonify({"status": "error", "reason": "file not found"}), 404
            
        file_contents = blob.download_as_text(encoding="utf-8")
        
        # 2. Process / Simulate OCR
        metadata = extract_metadata(file_contents, object_name)
        logger.info(f"Extracted metadata: {metadata}")
        
        # 3. Stream metadata into BigQuery
        table_ref = f"{PROJECT_ID}.{BQ_DATASET}.{BQ_TABLE}" if PROJECT_ID else f"{BQ_DATASET}.{BQ_TABLE}"
        
        # Insert rows expects a list of dictionaries matching table schema
        errors = bq_client.insert_rows_json(table_ref, [metadata])
        
        if errors:
            logger.error(f"Failed to insert rows into BigQuery: {errors}")
            return jsonify({"status": "error", "reason": "BigQuery insertion failed", "details": errors}), 500

        logger.info("Successfully processed and saved metadata to BigQuery.")
        return jsonify({"status": "success", "metadata": metadata}), 200

    except Exception as e:
        logger.exception(f"Error processing document: {e}")
        return jsonify({"status": "error", "reason": str(e)}), 500

if __name__ == "__main__":
    # Get port from environment or default to 8080
    port = int(os.environ.get("PORT", 8080))
    app.run(host="0.0.0.0", port=port)
