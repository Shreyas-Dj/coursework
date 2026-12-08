# Photogrammetry pipeline

The app captures photos, uploads them to the FastAPI service, and queues a
COLMAP reconstruction in Redis. The worker stores progress and the finished
mesh in Redis and the shared Docker volumes.

## Run the server

The server stack includes Redis, the API, and a separate COLMAP worker:

```powershell
docker compose up --build
```

The API is available at `http://localhost:8000`; `GET /health` checks that the
API can reach Redis. Redis and reconstruction files persist in Docker volumes.
The API docs are at `http://localhost:8000/docs`.

The image uses COLMAP's official CUDA-enabled Docker image. Dense stereo still
requires an NVIDIA GPU available to Docker; the Compose worker requests all
NVIDIA GPUs. Install the NVIDIA Container Toolkit on the host. CPU-only feature
extraction and matching can be selected with `COLMAP_USE_GPU=false`, but dense
stereo requires CUDA.

## Run the standalone Python receiver without Redis

For local development, the simpler receiver runs the COLMAP pipeline directly
as a FastAPI background task and does not connect to Redis or start a worker.
From the repository root, run:

```powershell
python -m uvicorn receiver:app --app-dir python-server --reload
```

Its API docs are at `http://127.0.0.1:8000/docs`. This receiver keeps job state
in process memory, so jobs are lost when the server restarts; use the Docker
Compose stack above for the Redis-backed server and worker.

## Run the Flutter app

The default API URL targets the Android emulator. From
`mobile_files/flutter_photgrammetry`:

```powershell
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

For an iOS simulator use `http://127.0.0.1:8000`. For a physical phone, use
the server computer's LAN IP and ensure the phone can reach port 8000, for
example:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000
```

The LAN address must be replaced with the server's actual address. Plain HTTP
is intended only for local development; use HTTPS before exposing the API to
the internet. The API has no authentication yet and should not be exposed to
untrusted networks. Android upload sizes are limited by the server's
`MIN_IMAGES`/`MAX_IMAGES` settings (defaults: 20 and 200).

## Job flow and output

`POST /jobs` accepts multipart form fields `project_name`, `object_size`,
`output_format`, and `mesh_density`, plus repeated `files` image fields. It
returns a job ID; the app polls `GET /jobs` for queue and stage progress.
Completed models can be downloaded from `GET /jobs/{job_id}/result` in OBJ,
GLB, PLY, or STL format. Failed jobs include an `error` field in their job
record.
