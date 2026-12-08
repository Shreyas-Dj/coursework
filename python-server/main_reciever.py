from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager
import json
import logging
import os
import shutil
import time
import uuid
from typing import Literal

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse
from redis import Redis
from redis.asyncio import Redis as AsyncRedis
from redis.exceptions import RedisError
from rq import Queue

from config import settings
from worker import process_job

logger = logging.getLogger(__name__)

redis_client = AsyncRedis.from_url(settings.redis_url, decode_responses=True)
queue_connection = Redis.from_url(settings.redis_url, decode_responses=True)
job_queue = Queue(
    "colmap",
    connection=queue_connection,
    default_timeout=24 * 60 * 60,
)

JOB_INDEX_KEY = "photogrammetry:jobs"
IMAGE_EXTENSIONS = {
    "image/jpeg": ".jpg",
    "image/png": ".png",
    "image/webp": ".webp",
    "image/tiff": ".tif",
}
SUPPORTED_IMAGE_TYPES = tuple(IMAGE_EXTENSIONS)

for directory in (
    settings.upload_dir,
    settings.output_dir,
    settings.sparse_dir,
    settings.dense_dir,
):
    os.makedirs(directory, exist_ok=True)


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncGenerator[None, None]:
    await redis_client.ping()
    logger.info("Connected to Redis")
    try:
        yield
    finally:
        await redis_client.aclose()
        queue_connection.close()


app = FastAPI(title="Photogrammetry API", lifespan=lifespan)


def _job_key(job_id: str) -> str:
    return f"photogrammetry:job:{job_id}"


def _decode_job(record: dict[str, str]) -> dict[str, object]:
    decoded: dict[str, object] = dict(record)
    decoded["progress"] = int(record.get("progress", "0"))
    decoded["files"] = json.loads(record.get("files", "[]"))
    return decoded


async def _get_job(job_id: str) -> dict[str, object] | None:
    try:
        uuid.UUID(job_id)
    except ValueError:
        return None

    record = await redis_client.hgetall(_job_key(job_id))
    return _decode_job(record) if record else None


@app.get("/health")
async def health_check() -> dict[str, str]:
    await redis_client.ping()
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

    for file in files:
        if (
            file.content_type not in settings.allowed_image_types
            or file.content_type not in SUPPORTED_IMAGE_TYPES
        ):
            raise HTTPException(
                status_code=415,
                detail=(
                    f"Unsupported file type '{file.content_type}' for "
                    f"'{file.filename}'. Allowed types: "
                    f"{', '.join(SUPPORTED_IMAGE_TYPES)}"
                ),
            )

    job_id = str(uuid.uuid4())
    job_folder = os.path.join(settings.upload_dir, job_id)
    os.makedirs(job_folder, exist_ok=False)

    saved_files: list[str] = []
    try:
        for index, file in enumerate(files):
            extension = IMAGE_EXTENSIONS[file.content_type]
            filename = f"{index:04d}{extension}"
            with open(os.path.join(job_folder, filename), "wb") as buffer:
                shutil.copyfileobj(file.file, buffer)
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

    record = {
        "job_id": job_id,
        "project_name": project_name,
        "object_size": object_size,
        "output_format": output_format,
        "mesh_density": mesh_density,
        "status": "queued",
        "progress": 0,
        "stage": "Queued",
        "files": json.dumps(saved_files),
        "output_file": "",
        "error": "",
        "created_at": str(time.time()),
    }

    try:
        await redis_client.hset(_job_key(job_id), mapping=record)
        await redis_client.zadd(JOB_INDEX_KEY, {job_id: float(record["created_at"])})
        job_queue.enqueue(process_job, job_id, job_id=job_id)
    except RedisError as error:
        logger.exception("Could not queue reconstruction job %s", job_id)
        await redis_client.hset(
            _job_key(job_id),
            mapping={
                "status": "failed",
                "stage": "Failed",
                "error": "The job could not be queued. Check the Redis connection.",
            },
        )
        await redis_client.zadd(JOB_INDEX_KEY, {job_id: float(record["created_at"])})
        return {
            "message": "Job saved but could not be queued.",
            **_decode_job(record),
            "status": "failed",
            "stage": "Failed",
            "error": str(error),
        }

    return {"message": "Job queued successfully.", **_decode_job(record)}


@app.get("/jobs")
async def list_jobs() -> list[dict[str, object]]:
    job_ids = await redis_client.zrevrange(JOB_INDEX_KEY, 0, -1)
    if not job_ids:
        return []

    pipeline = redis_client.pipeline()
    for job_id in job_ids:
        pipeline.hgetall(_job_key(job_id))
    records = await pipeline.execute()
    return [
        {"job_id": job_id, **_decode_job(record)}
        for job_id, record in zip(job_ids, records)
        if record
    ]


@app.get("/jobs/{job_id}")
async def get_job(job_id: str) -> dict[str, object]:
    job = await _get_job(job_id)
    if job is None:
        raise HTTPException(status_code=404, detail="Job not found.")
    return job


@app.get("/jobs/{job_id}/status")
async def get_job_status(job_id: str) -> dict[str, object]:
    job = await _get_job(job_id)
    if job is None:
        raise HTTPException(status_code=404, detail="Job not found.")
    return {
        "status": job["status"],
        "progress": job["progress"],
        "stage": job["stage"],
        "error": job["error"],
    }


@app.get("/jobs/{job_id}/result")
async def get_job_result(job_id: str) -> FileResponse:
    job = await _get_job(job_id)
    if job is None:
        raise HTTPException(status_code=404, detail="Job not found.")
    if job["status"] != "completed" or not job["output_file"]:
        raise HTTPException(status_code=409, detail="The result is not ready yet.")

    output_path = str(job["output_file"])
    if not os.path.isfile(output_path):
        raise HTTPException(status_code=404, detail="The output file is missing.")
    return FileResponse(
        output_path,
        filename=os.path.basename(output_path),
        media_type="application/octet-stream",
    )


@app.delete("/jobs/{job_id}")
async def delete_job(job_id: str) -> dict[str, str]:
    job = await _get_job(job_id)
    if job is None:
        raise HTTPException(status_code=404, detail="Job not found.")
    if job["status"] in {"queued", "processing"}:
        raise HTTPException(
            status_code=409,
            detail="Cannot delete a job that is queued or processing.",
        )

    for directory in (
        settings.upload_dir,
        settings.sparse_dir,
        settings.dense_dir,
    ):
        job_path = os.path.join(directory, job_id)
        if os.path.isdir(job_path):
            shutil.rmtree(job_path)

    output_path = os.path.join(
        settings.output_dir,
        f"{job_id}.{job['output_format']}",
    )
    if os.path.isfile(output_path):
        os.remove(output_path)
    await redis_client.delete(_job_key(job_id))
    await redis_client.zrem(JOB_INDEX_KEY, job_id)
    return {"message": f"Job {job_id} deleted successfully."}
