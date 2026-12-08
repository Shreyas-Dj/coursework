import logging
import os
import shutil
import threading
import uuid
from typing import Literal, TypedDict

from fastapi import BackgroundTasks, FastAPI, File, Form, HTTPException, UploadFile

from colmap_pipeline import run_colmap
from config import settings

logger = logging.getLogger(__name__)

# Keep the standalone receiver's files in the same configured locations as the
# COLMAP pipeline, without connecting to Redis or starting a separate worker.
UPLOAD_DIR = settings.upload_dir
OUTPUT_DIR = settings.output_dir
SPARSE_DIR = settings.sparse_dir
DENSE_DIR = settings.dense_dir

# Preserve only image formats supported by both the API and the pipeline.
IMAGE_EXTENSIONS = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/tiff": ".tif",
}
OUTPUT_EXTENSIONS = {
    "obj": ".obj",
    "glb": ".glb",
    "ply": ".ply",
    "stl": ".stl",
}
ALLOWED_IMAGE_TYPES = set(settings.allowed_image_types) & set(IMAGE_EXTENSIONS)

for directory in (UPLOAD_DIR, OUTPUT_DIR, SPARSE_DIR, DENSE_DIR):
    os.makedirs(directory, exist_ok=True)


class JobRecord(TypedDict):
    project_name: str
    object_size: Literal["small", "medium", "large"]
    output_format: Literal["obj", "glb", "ply", "stl"]
    mesh_density: Literal["low", "medium", "high"]
    status: Literal["queued", "processing", "completed", "failed"]
    progress: int
    stage: str
    files: list[str]
    output_file: str | None
    error: str


# Job state is intentionally in memory for this Redis-free receiver. It is
# lost when the process restarts and is shared only by this server process.
jobs: dict[str, JobRecord] = {}
_jobs_lock = threading.Lock()

app = FastAPI(title="Photogrammetry Receiver")


def process_mesh_background(job_id: str) -> None:
    """Run the real COLMAP pipeline in FastAPI's background thread pool."""
    # Read the job and mark it as processing atomically so a queued job deleted
    # just before this task starts is not accidentally processed.
    with _jobs_lock:
        job = jobs.get(job_id)
        if job is None or job["status"] != "queued":
            return
        job["status"] = "processing"
        job["stage"] = "Starting reconstruction"
        output_format = job["output_format"]
        mesh_density = job["mesh_density"]

    def update_progress(progress: int, stage: str) -> None:
        with _jobs_lock:
            current_job = jobs.get(job_id)
            if current_job is None:
                raise RuntimeError(f"Job '{job_id}' was removed during reconstruction.")
            current_job["progress"] = progress
            current_job["stage"] = stage

    try:
        output_path = run_colmap(
            job_id=job_id,
            output_format=output_format,
            mesh_density=mesh_density,
            update_progress=update_progress,
        )
    except Exception as error:
        # Record and log pipeline failures so clients can see the failure by
        # polling the job; do not make a completed HTTP response appear to fail.
        logger.exception("Reconstruction failed for job %s", job_id)
        with _jobs_lock:
            current_job = jobs.get(job_id)
            if current_job is not None:
                current_job["status"] = "failed"
                current_job["stage"] = "Failed"
                current_job["error"] = str(error)
        return

    with _jobs_lock:
        current_job = jobs.get(job_id)
        if current_job is not None:
            current_job["status"] = "completed"
            current_job["progress"] = 100
            current_job["stage"] = "Completed"
            current_job["output_file"] = output_path


@app.post("/jobs", status_code=201)
async def create_job(
    background_tasks: BackgroundTasks,
    project_name: str = Form(...),
    object_size: Literal["small", "medium", "large"] = Form(...),
    output_format: Literal["obj", "glb", "ply", "stl"] = Form(...),
    mesh_density: Literal["low", "medium", "high"] = Form(...),
    files: list[UploadFile] = File(...),
) -> dict[str, object]:
    # Ensure the user has actually uploaded at least one file before proceeding.
    if not files:
        raise HTTPException(status_code=422, detail="At least one image file is required.")

    # Validate file types before creating any directories or writing any files.
    validated_files: list[tuple[UploadFile, str]] = []
    for file in files:
        content_type = file.content_type
        if (
            content_type not in ALLOWED_IMAGE_TYPES
            or content_type not in IMAGE_EXTENSIONS
        ):
            raise HTTPException(
                status_code=415,
                detail=(
                    f"Unsupported file type '{content_type}' for '{file.filename}'. "
                    f"Allowed types: {', '.join(sorted(ALLOWED_IMAGE_TYPES))}"
                ),
            )
        validated_files.append((file, IMAGE_EXTENSIONS[content_type]))

    # A UUID isolates uploaded images and makes the ID safe to use in paths.
    job_id = str(uuid.uuid4())
    job_folder = os.path.join(UPLOAD_DIR, job_id)
    try:
        os.makedirs(job_folder, exist_ok=False)
    except OSError as error:
        logger.exception("Could not create upload directory for job %s", job_id)
        raise HTTPException(
            status_code=500,
            detail="Could not prepare the upload directory.",
        ) from error

    saved_files: list[str] = []
    try:
        # Generate filenames from validated types rather than trusting client
        # filenames, which may contain path separators or collide.
        for index, (file, extension) in enumerate(validated_files):
            filename = f"{index:04d}{extension}"
            file_path = os.path.join(job_folder, filename)
            with open(file_path, "wb") as buffer:
                shutil.copyfileobj(file.file, buffer)
            saved_files.append(filename)
    except OSError as error:
        try:
            shutil.rmtree(job_folder)
        except OSError:
            logger.exception("Could not remove incomplete uploads for job %s", job_id)
        logger.exception("Could not save uploaded images for job %s", job_id)
        raise HTTPException(
            status_code=500,
            detail="Could not save the uploaded images.",
        ) from error
    finally:
        for file in files:
            await file.close()

    # Register the job before scheduling work so the background task always
    # has a record to update.
    with _jobs_lock:
        jobs[job_id] = {
            "project_name": project_name,
            "object_size": object_size,
            "output_format": output_format,
            "mesh_density": mesh_density,
            "status": "queued",
            "progress": 0,
            "stage": "Queued",
            "files": saved_files,
            "output_file": None,
            "error": "",
        }

    # The synchronous task runs in FastAPI's thread pool; the request returns
    # without blocking the event loop while COLMAP performs reconstruction.
    background_tasks.add_task(process_mesh_background, job_id)

    return {
        "message": "Job created successfully",
        "job_id": job_id,
        "project_name": project_name,
        "object_size": object_size,
        "output_format": output_format,
        "mesh_density": mesh_density,
        "status": "queued",
        "progress": 0,
        "stage": "Queued",
        "files": saved_files,
        "file_count": len(saved_files),
        "error": "",
    }


@app.get("/jobs")
async def list_jobs() -> list[dict[str, object]]:
    """Return all jobs in the standalone receiver."""
    with _jobs_lock:
        return [
            {"job_id": job_id, **job, "file_count": len(job["files"])}
            for job_id, job in reversed(list(jobs.items()))
        ]


@app.get("/jobs/{job_id}")
async def get_job(job_id: str) -> dict[str, object]:
    """Return all metadata for a job."""
    with _jobs_lock:
        job = jobs.get(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return {"job_id": job_id, **job}


@app.get("/jobs/{job_id}/status")
async def get_job_status(job_id: str) -> dict[str, object]:
    """Return the status, progress, and current COLMAP stage for polling."""
    with _jobs_lock:
        job = jobs.get(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return {
            "status": job["status"],
            "progress": job["progress"],
            "stage": job["stage"],
        }


@app.delete("/jobs/{job_id}", status_code=200)
async def delete_job(job_id: str) -> dict[str, str]:
    """Delete a queued or finished job and its input and generated files."""
    # Hold the lock through cleanup so a queued task cannot start midway
    # through deleting its input images.
    with _jobs_lock:
        job = jobs.get(job_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")

        # Do not remove files while COLMAP is actively reading or writing them.
        if job["status"] == "processing":
            raise HTTPException(
                status_code=409,
                detail="Cannot delete a job that is currently processing.",
            )

        paths_to_remove = [
            os.path.join(UPLOAD_DIR, job_id),
            os.path.join(SPARSE_DIR, job_id),
            os.path.join(DENSE_DIR, job_id),
            os.path.join(
                OUTPUT_DIR,
                f"{job_id}{OUTPUT_EXTENSIONS[job['output_format']]}",
            ),
        ]
        if job["output_file"] is not None:
            paths_to_remove.append(job["output_file"])

        try:
            for path in paths_to_remove:
                if os.path.isdir(path):
                    shutil.rmtree(path)
                elif os.path.isfile(path):
                    os.remove(path)
        except OSError as error:
            logger.exception("Could not clean up files for job %s", job_id)
            raise HTTPException(
                status_code=500,
                detail="Could not clean up the job files.",
            ) from error

        del jobs[job_id]

    return {"message": f"Job {job_id} deleted successfully."}
