"""Run one queued job and save its progress and result in SQLite."""

import logging
from typing import Any

from colmap_pipeline import run_colmap
from job_database import JobDatabase

logger = logging.getLogger(__name__)


def process_job(job: dict[str, Any], database: JobDatabase) -> None:
    """Run one claimed reconstruction and persist its state in SQLite."""
    # The dispatcher passes the saved job record, including the unique job ID.
    job_id = str(job["job_id"])
    try:
        # COLMAP reports each stage through this callback so the app can show progress.
        output_path = run_colmap(
            job_id=job_id,
            output_format=str(job["output_format"]),
            mesh_density=str(job["mesh_density"]),
            update_progress=lambda progress, stage: database.update_progress(
                job_id, progress, stage
            ),
        )
    except Exception as error:
        # Keep the failure message with the job so the phone can display it.
        database.fail_job(job_id, str(error))
        logger.exception("Reconstruction failed for job %s", job_id)
        return

    # Save the output path and mark the job complete after all stages succeed.
    database.complete_job(job_id, output_path)
    logger.info("Reconstruction completed for job %s", job_id)
