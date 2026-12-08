import logging

from redis import Redis

from colmap_pipeline import run_colmap
from config import settings

logger = logging.getLogger(__name__)

redis_client = Redis.from_url(settings.redis_url, decode_responses=True)


def _job_key(job_id: str) -> str:
    return f"photogrammetry:job:{job_id}"


def _update_progress(job_id: str, progress: int, stage: str) -> None:
    redis_client.hset(
        _job_key(job_id),
        mapping={"status": "processing", "progress": progress, "stage": stage},
    )


def process_job(job_id: str) -> None:
    record = redis_client.hgetall(_job_key(job_id))
    if not record:
        raise RuntimeError(f"Job '{job_id}' was not found in Redis.")

    try:
        output_path = run_colmap(
            job_id=job_id,
            output_format=record["output_format"],
            mesh_density=record["mesh_density"],
            update_progress=lambda progress, stage: _update_progress(
                job_id, progress, stage
            ),
        )
    except Exception as error:
        redis_client.hset(
            _job_key(job_id),
            mapping={
                "status": "failed",
                "stage": "Failed",
                "error": str(error),
            },
        )
        logger.exception("Reconstruction failed for job %s", job_id)
        raise

    redis_client.hset(
        _job_key(job_id),
        mapping={
            "status": "completed",
            "progress": 100,
            "stage": "Completed",
            "output_file": output_path,
            "error": "",
        },
    )
    logger.info("Reconstruction completed for job %s", job_id)
