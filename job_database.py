"""Store job details and queue state in a local SQLite database."""

from __future__ import annotations

from contextlib import closing
import json
from pathlib import Path
import sqlite3
import time
from typing import Any


class JobDatabase:
    """Small SQLite-backed job store and durable work queue."""

    def __init__(self, path: str | Path) -> None:
        # Make sure the parent folder exists before SQLite opens its database file.
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.initialize()

    def _connect(self) -> sqlite3.Connection:
        """Open a connection configured for safe access by the dispatcher thread."""
        connection = sqlite3.connect(self.path, timeout=30)
        connection.row_factory = sqlite3.Row
        # Allow brief waits when another request is writing, and support concurrent reads.
        connection.execute("PRAGMA busy_timeout = 30000")
        connection.execute("PRAGMA journal_mode = WAL")
        return connection

    def initialize(self) -> None:
        """Create the jobs table and its lookup index if they are missing."""
        with closing(self._connect()) as connection:
            # The table stores one row for each scan and limits status to known values.
            connection.execute(
                """
                CREATE TABLE IF NOT EXISTS jobs (
                    job_id TEXT PRIMARY KEY,
                    project_name TEXT NOT NULL,
                    object_size TEXT NOT NULL,
                    output_format TEXT NOT NULL,
                    mesh_density TEXT NOT NULL,
                    status TEXT NOT NULL CHECK (
                        status IN ('queued', 'processing', 'completed', 'failed')
                    ),
                    progress INTEGER NOT NULL DEFAULT 0,
                    stage TEXT NOT NULL,
                    files_json TEXT NOT NULL,
                    output_file TEXT NOT NULL DEFAULT '',
                    error TEXT NOT NULL DEFAULT '',
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                )
                """
            )
            # This index helps the dispatcher find the oldest queued job quickly.
            connection.execute(
                "CREATE INDEX IF NOT EXISTS jobs_status_created "
                "ON jobs(status, created_at, job_id)"
            )
            connection.commit()

    @staticmethod
    def _decode(row: sqlite3.Row | None) -> dict[str, Any] | None:
        """Turn one database row into a normal Python dictionary."""
        if row is None:
            return None
        job = dict(row)
        # Files are saved as JSON text in SQLite and become a list for the API.
        job["files"] = json.loads(job.pop("files_json"))
        job["file_count"] = len(job["files"])
        return job

    def create_job(self, job: dict[str, Any]) -> None:
        """Save a newly uploaded job before it is offered to the dispatcher."""
        with closing(self._connect()) as connection:
            # Parameter placeholders keep the uploaded values separate from SQL code.
            connection.execute(
                """
                INSERT INTO jobs (
                    job_id, project_name, object_size, output_format, mesh_density,
                    status, progress, stage, files_json, output_file, error,
                    created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    job["job_id"],
                    job["project_name"],
                    job["object_size"],
                    job["output_format"],
                    job["mesh_density"],
                    job["status"],
                    job["progress"],
                    job["stage"],
                    json.dumps(job["files"]),
                    job.get("output_file", ""),
                    job.get("error", ""),
                    job["created_at"],
                    job.get("updated_at", job["created_at"]),
                ),
            )
            connection.commit()

    def get_job(self, job_id: str) -> dict[str, Any] | None:
        """Return one saved job, or None if its ID is not in the database."""
        with closing(self._connect()) as connection:
            row = connection.execute(
                "SELECT * FROM jobs WHERE job_id = ?", (job_id,)
            ).fetchone()
        return self._decode(row)

    def list_jobs(self) -> list[dict[str, Any]]:
        """Return every job with the newest submission first."""
        with closing(self._connect()) as connection:
            rows = connection.execute(
                "SELECT * FROM jobs ORDER BY created_at DESC, rowid DESC"
            ).fetchall()
        jobs: list[dict[str, Any]] = []
        for row in rows:
            job = self._decode(row)
            if job is not None:
                jobs.append(job)
        return jobs

    def claim_next_job(self) -> dict[str, Any] | None:
        """Atomically take the oldest queued job for a dispatcher thread."""
        with closing(self._connect()) as connection:
            # Lock writers while selecting and updating so two workers cannot claim the same job.
            connection.execute("BEGIN IMMEDIATE")
            # Pick the oldest waiting job to keep the queue in submission order.
            row = connection.execute(
                """
                SELECT * FROM jobs
                WHERE status = 'queued'
                ORDER BY created_at ASC, rowid ASC
                LIMIT 1
                """
            ).fetchone()
            if row is None:
                # End the transaction cleanly when there is no waiting work.
                connection.commit()
                return None
            # Mark the selected job before releasing the write lock.
            connection.execute(
                """
                UPDATE jobs
                SET status = 'processing', progress = MAX(progress, 1),
                    stage = 'Starting reconstruction', updated_at = ?
                WHERE job_id = ? AND status = 'queued'
                """,
                (time.time(), row["job_id"]),
            )
            claimed = connection.execute(
                "SELECT * FROM jobs WHERE job_id = ?", (row["job_id"],)
            ).fetchone()
            connection.commit()
        return self._decode(claimed)

    def update_progress(self, job_id: str, progress: int, stage: str) -> None:
        """Save the current percent and stage while a job is processing."""
        with closing(self._connect()) as connection:
            cursor = connection.execute(
                """
                UPDATE jobs
                SET status = 'processing', progress = ?, stage = ?, updated_at = ?
                WHERE job_id = ? AND status = 'processing'
                """,
                (progress, stage, time.time(), job_id),
            )
            connection.commit()
        # A missing row means the job was removed or stopped unexpectedly.
        if cursor.rowcount != 1:
            raise RuntimeError(f"Job '{job_id}' is no longer processing.")

    def complete_job(self, job_id: str, output_file: str) -> None:
        """Mark a job complete and remember where its 3D file was saved."""
        with closing(self._connect()) as connection:
            connection.execute(
                """
                UPDATE jobs
                SET status = 'completed', progress = 100, stage = 'Completed',
                    output_file = ?, error = '', updated_at = ?
                WHERE job_id = ?
                """,
                (output_file, time.time(), job_id),
            )
            connection.commit()

    def fail_job(self, job_id: str, error: str) -> None:
        """Mark a job failed and save the message that explains why."""
        with closing(self._connect()) as connection:
            connection.execute(
                """
                UPDATE jobs
                SET status = 'failed', stage = 'Failed', error = ?, updated_at = ?
                WHERE job_id = ?
                """,
                (error, time.time(), job_id),
            )
            connection.commit()

    def requeue_interrupted_jobs(self) -> None:
        """Retry jobs left mid-run after the API process stopped unexpectedly."""
        with closing(self._connect()) as connection:
            connection.execute(
                """
                UPDATE jobs
                SET status = 'queued', stage = 'Queued after restart', updated_at = ?
                WHERE status = 'processing'
                """,
                (time.time(),),
            )
            connection.commit()

    def delete_job(self, job_id: str) -> bool:
        """Remove a job row and return whether a row was found."""
        with closing(self._connect()) as connection:
            cursor = connection.execute(
                "DELETE FROM jobs WHERE job_id = ?", (job_id,)
            )
            connection.commit()
        return cursor.rowcount == 1

    def check(self) -> bool:
        """Run a tiny query to confirm SQLite is responding."""
        with closing(self._connect()) as connection:
            return connection.execute("SELECT 1").fetchone() is not None
