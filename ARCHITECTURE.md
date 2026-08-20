# Replaci – GCP Asynchronous ML Architecture

## Problem

The current design sends the full image through a synchronous HTTP chain (API 1 → API 2 → API 3). Each ML stage takes 5–10 seconds, so a single request can remain active for a long time. At 1,000 concurrent uploads, long-lived connections, request payloads and processing resources create back-pressure, resulting in 504 timeouts, dropped connections and memory exhaustion.

## Proposed Architecture

The frontend uploads the high-resolution image directly to a private Google Cloud Storage (GCS) input bucket rather than passing the binary through the API chain. A GCS object-created event publishes a lightweight job message to Google Cloud Pub/Sub. The frontend receives a unique job ID and does not wait for ML processing to complete.

A horizontally scalable worker fleet consumes jobs from the Pub/Sub subscription. For each image, the worker executes the required stages sequentially: Image Pre-processing → Object Detection/Segmentation → Mask Refinement/Post-processing. Different workers can process different images concurrently, while Pub/Sub buffers bursts and decouples ingestion from processing capacity.

Firestore stores job state using the job ID, for example `UPLOADED`, `PROCESSING`, `COMPLETED`, or `FAILED`. The processed image is written to a private GCS output bucket. After completion, the worker updates the job status and stores the output object reference. The frontend can query the job status and, when complete, receive a time-limited signed URL to retrieve the image directly from GCS.

Transient processing failures are retried through Pub/Sub; repeatedly failing messages are routed to a dead-letter topic for investigation.

This design removes long-running synchronous requests, allows the worker tier to scale independently, and provides durable storage, asynchronous buffering and failure isolation without requiring compute infrastructure in this assessment.
