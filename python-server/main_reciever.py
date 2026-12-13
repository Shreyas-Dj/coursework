from collections.abc import Callable
import logging
from pathlib import Path
import shutil
import time
import uuid
from typing import Any, Literal

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse

from config import settings
from job_database import JobDatabase
from job_dispatcher import JobDispatcher
from worker import process_job

logger = logging.getLogger(__name__)

IMAGE_EXTENSIONS = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/tiff": ".tif",
}
SUPPORTED_IMAGE_TYPES = tuple(
    content_type
    for content_type in IMAGE_EXTENSIONS
    if content_type in settings.allowed_image_types
)
OUTPUT_EXTENSIONS = {"obj": ".obj", "glb": ".glb", "ply": ".ply", "stl": ".stl"}


def create_app(
    database_path: str | Path | None = None,
    upload_dir: str | Path | None = None,
    output_dir: str | Path | None = None,
    sparse_dir: str | Path | None = None,
    dense_dir: str | Path | None = None,
) -> FastAPI:
    """Create the API with its own SQLite store and Python dispatcher thread."""
    database = JobDatabase(database_path or settings.database_path)
    directories = {
        "upload": Path(upload_dir or settings.upload_dir),
        "output": Path(output_dir or settings.output_dir),
        "sparse": Path(sparse_dir or settings.sparse_dir),
        "dense": Path(dense_dir or settings.dense_dir),
    }
    for directory in directories.values():
        directory.mkdir(parents=True, exist_ok=True)

    def run_job(job: dict[str, Any]) -> None:
        process_job(job, database)

    dispatcher = JobDispatcher(database, run_job)

    from contextlib import asynccontextmanager

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        dispatcher.start()
        try:
            yield
        finally:
            dispatcher.stop()

    app = FastAPI(title="Photogrammetry API", lifespan=lifespan)
    app.state.job_database = database
    app.state.job_dispatcher = dispatcher

    def get_job_or_404(job_id: str) -> dict[str, object]:
        try:
            normalized_id = str(uuid.UUID(job_id))
        except ValueError as error:
            raise HTTPException(status_code=404, detail="Job not found.") from error
        job = database.get_job(normalized_id)
        if job is None:
            raise HTTPException(status_code=404, detail="Job not found.")
        return job

    @app.get("/health")
    async def health_check() -> dict[str, str]:
        if not database.check():
            raise HTTPException(status_code=503, detail="The job database is unavailable.")
        return {"status": "ok"}

    @app.post("/jobs", status_code=201)
    async def create_job(
        project_name: str = Form(..., min_length=1, max_length=100),
        object_size: Literal["small", "medium", "large"] = Form(...),
        output_format: Literal["obj", "glb", "ply", "stl"] = Form(...),
        mesh_density: Literal["low", "medium", "high"] = Form(...),
        files: list[UploadFile] = File(...),
    ) -> dict[str, object]:
        project_name = project_name.strip()
        if not project_name:
            raise HTTPException(status_code=422, detail="Project name cannot be blank.")
        if not settings.min_images <= len(files) <= settings.max_images:
            raise HTTPException(
                status_code=422,
                detail=(
                    f"Upload between {settings.min_images} and {settings.max_images} "
                    f"images. Got {len(files)}."
                ),
            )

        validated_files: list[tuple[UploadFile, str]] = []
        for file in files:
            content_type = file.content_type
            if (
                content_type is None
                or content_type not in SUPPORTED_IMAGE_TYPES
                or content_type not in IMAGE_EXTENSIONS
            ):
                raise HTTPException(
                    status_code=415,
                    detail=(
                        f"Unsupported file type '{content_type}' for "
                        f"'{file.filename}'. Allowed types: "
                        f"{', '.join(SUPPORTED_IMAGE_TYPES)}"
                    ),
                )
            validated_files.append((file, IMAGE_EXTENSIONS[content_type]))

        job_id = str(uuid.uuid4())
        job_folder = directories["upload"] / job_id
        try:
            job_folder.mkdir(parents=True, exist_ok=False)
            saved_files: list[str] = []
            for index, (file, extension) in enumerate(validated_files):
                filename = f"{index:04d}{extension}"
                with (job_folder / filename).open("wb") as output_file:
                    shutil.copyfileobj(file.file, output_file)
                saved_files.append(filename)
        except OSError as error:
            shutil.rmtree(job_folder, ignore_errors=True)
            logger.exception("Could not save uploaded images for job %s", job_id)
            raise HTTPException(
                status_code=500,
                detail="Could not save the uploaded images.",
            ) from error
        finally:
            for file in files:
                await file.close()

        created_at = time.time()
        job: dict[str, object] = {
            "job_id": job_id,
            "project_name": project_name,
            "object_size": object_size,
            "output_format": output_format,
            "mesh_density": mesh_density,
            "status": "queued",
            "progress": 0,
            "stage": "Queued",
            "files": saved_files,
            "output_file": "",
            "error": "",
            "created_at": created_at,
        }
        try:
            database.create_job(job)
        except Exception as error:
            shutil.rmtree(job_folder, ignore_errors=True)
            logger.exception("Could not persist job %s", job_id)
            raise HTTPException(
                status_code=500,
                detail="Could not save the job to the local database.",
            ) from error

        dispatcher.notify()
        return {
            "message": "Job queued successfully.",
            **job,
            "file_count": len(saved_files),
        }

    @app.get("/jobs")
    async def list_jobs() -> list[dict[str, object]]:
        return database.list_jobs()

    @app.get("/jobs/{job_id}")
    async def get_job(job_id: str) -> dict[str, object]:
        return get_job_or_404(job_id)

    @app.get("/jobs/{job_id}/status")
    async def get_job_status(job_id: str) -> dict[str, object]:
        job = get_job_or_404(job_id)
        return {
            "status": job["status"],
            "progress": job["progress"],
            "stage": job["stage"],
            "error": job["error"],
        }

    @app.get("/jobs/{job_id}/result")
    async def get_job_result(job_id: str) -> FileResponse:
        job = get_job_or_404(job_id)
        if job["status"] != "completed" or not job["output_file"]:
            raise HTTPException(status_code=409, detail="The result is not ready yet.")
        output_path = Path(str(job["output_file"]))
        if not output_path.is_file():
            raise HTTPException(status_code=404, detail="The output file is missing.")
        return FileResponse(
            output_path,
            filename=output_path.name,
            media_type="application/octet-stream",
        )

    @app.delete("/jobs/{job_id}")
    async def delete_job(job_id: str) -> dict[str, str]:
        job = get_job_or_404(job_id)
        if job["status"] in {"queued", "processing"}:
            raise HTTPException(
                status_code=409,
                detail="Cannot delete a job that is queued or processing.",
            )

        paths = (
            directories["upload"] / str(job["job_id"]),
            directories["sparse"] / str(job["job_id"]),
            directories["dense"] / str(job["job_id"]),
            directories["output"]
            / f"{job['job_id']}{OUTPUT_EXTENSIONS[str(job['output_format'])]}",
        )
        try:
            for path in paths:
                if path.is_dir():
                    shutil.rmtree(path)
                elif path.is_file():
                    path.unlink()
        except OSError as error:
            logger.exception("Could not remove files for job %s", job_id)
            raise HTTPException(
                status_code=500,
                detail="Could not clean up the job files.",
            ) from error
        database.delete_job(str(job["job_id"]))
        return {"message": f"Job {job_id} deleted successfully."}

    return app


app = create_app()
