"""Poll SQLite for queued work and run it on one background thread."""

from collections.abc import Callable
import logging
import threading
from typing import Any

from job_database import JobDatabase

logger = logging.getLogger(__name__)


class JobDispatcher:
    """Single-process Python dispatcher backed by the SQLite jobs table."""

    def __init__(
        self,
        database: JobDatabase,
        processor: Callable[[dict[str, Any]], None],
        poll_interval: float = 0.5,
    ) -> None:
        # Keep the database and work function this dispatcher needs to run jobs.
        self.database = database
        self.processor = processor
        self.poll_interval = poll_interval
        # One event stops the thread; the other wakes it when a new job arrives.
        self._stop_event = threading.Event()
        self._wake_event = threading.Event()
        self._thread: threading.Thread | None = None

    def start(self) -> None:
        """Start the worker thread unless it is already running."""
        if self._thread is not None and self._thread.is_alive():
            return
        # A job left processing after a crash can safely be attempted again.
        self.database.requeue_interrupted_jobs()
        self._stop_event.clear()
        # The daemon thread stops with the API process if normal shutdown fails.
        self._thread = threading.Thread(
            target=self._run,
            name="photogrammetry-job-dispatcher",
            daemon=True,
        )
        self._thread.start()

    def stop(self, timeout: float = 10.0) -> None:
        """Ask the worker to stop and wait briefly for its thread to exit."""
        self._stop_event.set()
        self._wake_event.set()
        if self._thread is not None:
            # Avoid hanging server shutdown if a long COLMAP command is still running.
            self._thread.join(timeout=timeout)
            if not self._thread.is_alive():
                self._thread = None

    def notify(self) -> None:
        """Wake the polling loop after a new job is committed."""
        self._wake_event.set()

    def run_once(self) -> bool:
        """Claim and process one job; exposed for deterministic tests."""
        job = self.database.claim_next_job()
        if job is None:
            return False
        try:
            # The database marks the job as processing before this callback runs.
            self.processor(job)
        except Exception as error:
            # Record unexpected errors so the job does not stay stuck in processing.
            logger.exception("Unhandled dispatcher error for job %s", job["job_id"])
            self.database.fail_job(str(job["job_id"]), str(error))
        return True

    def _run(self) -> None:
        """Keep taking work until the API tells this thread to stop."""
        while not self._stop_event.is_set():
            if self.run_once():
                continue
            # Wait instead of constantly checking the database when the queue is empty.
            self._wake_event.wait(self.poll_interval)
            self._wake_event.clear()
