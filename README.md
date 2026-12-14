# Photogrammetry pipeline

The Flutter app captures photos, uploads them to the FastAPI service, and receives a job ID to poll for progress and download the reconstructed mesh.

The backend uses a built-in Python dispatcher thread and a local SQLite database. SQLite stores jobs and acts as the durable queue; no Redis, RQ, or Celery service is needed. A single dispatcher processes jobs in order. Jobs survive API restarts, and jobs interrupted during processing are re-queued at startup.

## Run with Docker

The container uses COLMAP's official CUDA-enabled image. Start the API and its embedded dispatcher with:

```powershell
docker compose up --build
```

The API is available at `http://localhost:8000`; `GET /health` checks SQLite, and the API docs are at `http://localhost:8000/docs`. SQLite data, uploads, intermediate reconstruction files, and output meshes persist in Docker volumes.

The service is intentionally run as one API process because its job dispatcher is embedded in that process. Do not start multiple Uvicorn workers. Dense stereo requires an NVIDIA GPU available to Docker; the Compose service requests all NVIDIA GPUs. Install the NVIDIA Container Toolkit on the host. Set `COLMAP_USE_GPU=true` to use GPU feature extraction and matching as well. Dense stereo still requires CUDA.

## Run locally

Install Python requirements and ensure the `colmap` executable is installed and available on `PATH`. From the repository root:

```powershell
python -m pip install -r requirements.txt
python -m uvicorn main_reciever:app --app-dir python-server --reload
```

By default, the SQLite database is `data/jobs.sqlite3`. Set `DATABASE_PATH` to change it. Uploads, outputs, and COLMAP intermediate files use the `UPLOAD_DIR`, `OUTPUT_DIR`, `SPARSE_DIR`, and `DENSE_DIR` settings. Set `COLMAP_USE_GPU=true` to request GPU feature extraction and matching; dense stereo requires CUDA regardless.

`receiver.py` remains as a compatibility import and uses this same SQLite-backed API; it no longer keeps a separate in-memory job list.

## Run tests

```powershell
python -m unittest discover -s tests -v
```

## Run the Flutter app

The default API URL targets the Android emulator. From `mobile_files/flutter_photgrammetry`:

```powershell
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

For an iOS simulator use `http://127.0.0.1:8000`. For a physical phone, use the server computer's LAN IP and ensure the phone can reach port 8000, for example:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000
```

The LAN address must be replaced with the server's actual address. Plain HTTP is intended only for local development; use HTTPS before exposing the API to the internet. The API has no authentication yet and should not be exposed to untrusted networks.

## Job API

`POST /jobs` accepts multipart fields `project_name`, `object_size`, `output_format`, and `mesh_density`, plus repeated `files` image fields. The server returns a job ID. The app polls `GET /jobs` or `GET /jobs/{job_id}/status` for progress. Completed models are downloaded from `GET /jobs/{job_id}/result` as OBJ, GLB, PLY, or STL. Failed jobs include an `error` field in the job record.

The default upload limit is 20–200 images. Change it with `MIN_IMAGES` and `MAX_IMAGES`.
