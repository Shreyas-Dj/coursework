import tempfile
import unittest
import uuid
from pathlib import Path

from job_database import JobDatabase
from job_dispatcher import JobDispatcher


class JobDatabaseTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary_directory.cleanup)
        self.database = JobDatabase(Path(self.temporary_directory.name) / "jobs.sqlite3")

    def _job(self, name: str, created_at: float) -> dict[str, object]:
        return {
            "job_id": str(uuid.uuid4()),
            "project_name": name,
            "object_size": "medium",
            "output_format": "obj",
            "mesh_density": "medium",
            "status": "queued",
            "progress": 0,
            "stage": "Queued",
            "files": ["0000.jpg"],
            "output_file": "",
            "error": "",
            "created_at": created_at,
        }

    def test_job_records_persist_and_keep_mobile_api_fields(self) -> None:
        original = self._job("Vase", 10.0)
        self.database.create_job(original)

        reopened = JobDatabase(self.database.path)
        record = reopened.get_job(str(original["job_id"]))

        self.assertIsNotNone(record)
        assert record is not None
        self.assertEqual(record["project_name"], "Vase")
        self.assertEqual(record["files"], ["0000.jpg"])
        self.assertEqual(record["status"], "queued")
        self.assertEqual(record["file_count"], 1)

    def test_dispatch_claims_oldest_queued_job_once(self) -> None:
        older = self._job("Older", 10.0)
        newer = self._job("Newer", 20.0)
        self.database.create_job(newer)
        self.database.create_job(older)

        claimed = self.database.claim_next_job()

        self.assertIsNotNone(claimed)
        assert claimed is not None
        self.assertEqual(claimed["job_id"], older["job_id"])
        self.assertEqual(claimed["status"], "processing")
        older_record = self.database.get_job(str(older["job_id"]))
        newer_claim = self.database.claim_next_job()
        self.assertIsNotNone(older_record)
        self.assertIsNotNone(newer_claim)
        assert older_record is not None and newer_claim is not None
        self.assertEqual(older_record["status"], "processing")
        self.assertEqual(newer_claim["job_id"], newer["job_id"])
        self.assertIsNone(self.database.claim_next_job())

    def test_python_dispatcher_runs_a_database_job(self) -> None:
        job = self._job("Dispatch me", 30.0)
        self.database.create_job(job)
        processed: list[str] = []

        def finish(claimed: dict[str, object]) -> None:
            job_id = str(claimed["job_id"])
            processed.append(job_id)
            self.database.complete_job(job_id, "outputs/result.obj")

        dispatcher = JobDispatcher(self.database, finish)
        self.assertTrue(dispatcher.run_once())
        self.assertEqual(processed, [str(job["job_id"])])
        self.assertEqual(
            self.database.get_job(str(job["job_id"]))["status"], "completed"
        )
        self.assertFalse(dispatcher.run_once())


if __name__ == "__main__":
    unittest.main()

