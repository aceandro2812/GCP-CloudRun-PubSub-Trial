import base64
import datetime
import json
import unittest
from unittest.mock import patch, MagicMock

# Set environment variables for testing
import os
os.environ["GOOGLE_CLOUD_PROJECT"] = "test-project-123"
os.environ["BQ_DATASET"] = "test_dataset"
os.environ["BQ_TABLE"] = "test_table"

# Start patchers before importing app to avoid DefaultCredentialsError during import
storage_patcher = patch("google.cloud.storage.Client")
bq_patcher = patch("google.cloud.bigquery.Client")

mock_storage_client_class = storage_patcher.start()
mock_bq_client_class = bq_patcher.start()

# Now it is safe to import app
import app

class TestDocumentProcessor(unittest.TestCase):
    def setUp(self):
        self.app = app.app.test_client()
        self.app.testing = True
        
        # Reset mocks before each test
        app.storage_client = MagicMock()
        app.bq_client = MagicMock()

    @classmethod
    def tearDownClass(cls):
        # Stop patchers when all tests are finished
        storage_patcher.stop()
        bq_patcher.stop()

    def test_ui_index(self):
        response = self.app.get("/")
        self.assertEqual(response.status_code, 200)
        self.assertIn(b"Document Processing Pipeline", response.data)

    def test_api_documents(self):
        # Mock BigQuery query results
        mock_row = MagicMock()
        mock_row.filename = "doc1.txt"
        mock_row.date = datetime.datetime(2026, 6, 15, 20, 0, 0, tzinfo=datetime.timezone.utc)
        mock_row.tags = ["invoice"]
        mock_row.word_count = 120
        
        mock_query_job = MagicMock()
        mock_query_job.result.return_value = [mock_row]
        app.bq_client.query.return_value = mock_query_job

        response = self.app.get("/api/documents")
        self.assertEqual(response.status_code, 200)
        data = response.get_json()
        self.assertIn("documents", data)
        self.assertEqual(len(data["documents"]), 1)
        self.assertEqual(data["documents"][0]["filename"], "doc1.txt")
        self.assertEqual(data["documents"][0]["word_count"], 120)

    def test_successful_processing(self):
        # 1. Mock GCS bucket and blob download
        mock_bucket = MagicMock()
        mock_blob = MagicMock()
        app.storage_client.bucket.return_value = mock_bucket
        mock_bucket.blob.return_value = mock_blob
        mock_blob.exists.return_value = True
        
        # Simulated content for the file to read
        sample_text = "Invoice statement. The total payment amount due is 100 USD. This is highly urgent."
        mock_blob.download_as_text.return_value = sample_text

        # 2. Mock BigQuery insert_rows_json response (no errors)
        app.bq_client.insert_rows_json.return_value = []

        # 3. Construct Pub/Sub notification payload
        payload = {
            "message": {
                "attributes": {
                    "bucketId": "test-bucket",
                    "objectId": "invoices/inv_001.txt",
                    "eventType": "OBJECT_FINALIZE"
                },
                "messageId": "1234567890",
                "publishTime": "2026-06-16T00:00:00Z"
            }
        }

        # 4. Send POST request to the Flask server
        response = self.app.post("/", json=payload)
        
        # Assertions
        self.assertEqual(response.status_code, 200)
        data = response.get_json()
        self.assertEqual(data["status"], "success")
        
        # Verify GCS download mock calls
        app.storage_client.bucket.assert_called_once_with("test-bucket")
        mock_bucket.blob.assert_called_once_with("invoices/inv_001.txt")
        mock_blob.download_as_text.assert_called_once_with(encoding="utf-8")
        
        # Verify metadata extraction logic
        metadata = data["metadata"]
        self.assertEqual(metadata["filename"], "invoices/inv_001.txt")
        self.assertEqual(metadata["word_count"], 14)
        self.assertIn("invoice", metadata["tags"])
        self.assertIn("urgent", metadata["tags"])

        # Verify BigQuery insert mock calls
        app.bq_client.insert_rows_json.assert_called_once_with(
            "test-project-123.test_dataset.test_table",
            [metadata]
        )

    def test_missing_message(self):
        # Sending empty payload
        response = self.app.post("/", json={})
        self.assertEqual(response.status_code, 400)
        self.assertIn(b"no Pub/Sub message received", response.data)

    def test_missing_gcs_file(self):
        # Mock GCS bucket and blob download when file does not exist
        mock_bucket = MagicMock()
        mock_blob = MagicMock()
        app.storage_client.bucket.return_value = mock_bucket
        mock_bucket.blob.return_value = mock_blob
        mock_blob.exists.return_value = False

        payload = {
            "message": {
                "attributes": {
                    "bucketId": "test-bucket",
                    "objectId": "missing.txt",
                    "eventType": "OBJECT_FINALIZE"
                }
            }
        }

        response = self.app.post("/", json=payload)
        self.assertEqual(response.status_code, 404)
        data = response.get_json()
        self.assertEqual(data["status"], "error")
        self.assertEqual(data["reason"], "file not found")

    def test_unsupported_event_type(self):
        payload = {
            "message": {
                "attributes": {
                    "bucketId": "test-bucket",
                    "objectId": "temp.txt",
                    "eventType": "OBJECT_METADATA_UPDATE"
                }
            }
        }

        response = self.app.post("/", json=payload)
        self.assertEqual(response.status_code, 200)
        data = response.get_json()
        self.assertEqual(data["status"], "ignored")

if __name__ == "__main__":
    unittest.main()
