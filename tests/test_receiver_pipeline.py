from collections.abc import Callable
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python-server"))
import receiver
from config import settings


class ReceiverPipelineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        paths = {
            "UPLOAD_DIR": self.root / "uploads",
            "OUTPUT_DIR": self.root / "outputs",
            "SPARSE_DIR": self.root / "sparse",
            "DENSE_DIR": self.root / "dense",
        }
        setting_names = {
            "UPLOAD_DIR": "upload_dir",
            "OUTPUT_DIR": "output_dir",
            "SPARSE_DIR": "sparse_dir",
            "DENSE_DIR": "dense_dir",
        }
        for receiver_name, path in paths.items():
            receiver_patch = patch.object(receiver, receiver_name, str(path))
            receiver_patch.start()
            self.addCleanup(receiver_patch.stop)

            settings_patch = patch.object(settings, setting_names[receiver_name], str(path))
            settings_patch.start()
            self.addCleanup(settings_patch.stop)

        with receiver._jobs_lock:
            receiver.jobs.clear()
        self.addCleanup(self.temporary_directory.cleanup)

    def _submit_job(self, client: TestClient) -> dict[str, object]:
        response = client.post(
            "/jobs",
            data={
                "project_name": "Receiver pipeline test",
                "object_size": "medium",
                "output_format": "obj",
                "mesh_density": "medium",
            },
            files=[("files", ("../../source.jpg", b"test-image", "image/jpeg"))],
        )
        self.assertEqual(response.status_code, 201, response.text)
        return response.json()

    def test_runs_pipeline_updates_job_and_deletes_outputs(self) -> None:
        def fake_run_colmap(
            job_id: str,
            output_format: str,
            mesh_density: str,
            update_progress: Callable[[int, str], None],
        ) -> str:
            self.assertEqual(output_format, "obj")
            self.assertEqual(mesh_density, "medium")
            update_progress(60, "Dense Stereo")
            output_path = self.root / "outputs" / f"{job_id}.obj"
            output_path.parent.mkdir(parents=True, exist_ok=True)
            output_path.write_bytes(b"mesh")
            return str(output_path)

        with patch.object(receiver, "run_colmap", side_effect=fake_run_colmap) as pipeline:
            with TestClient(receiver.app) as client:
                created = self._submit_job(client)
                job_id = created["job_id"]
                self.assertEqual(created["status"], "queued")

                details = client.get(f"/jobs/{job_id}")
                self.assertEqual(details.status_code, 200, details.text)
                job = details.json()
                self.assertEqual(job["status"], "completed")
                self.assertEqual(job["progress"], 100)
                self.assertEqual(job["stage"], "Completed")
                self.assertEqual(job["files"], ["0000.jpg"])
                self.assertEqual(Path(job["output_file"]).read_bytes(), b"mesh")
                pipeline.assert_called_once()

                status = client.get(f"/jobs/{job_id}/status")
                self.assertEqual(status.json()["status"], "completed")

                deleted = client.delete(f"/jobs/{job_id}")
                self.assertEqual(deleted.status_code, 200, deleted.text)
                self.assertFalse((self.root / "uploads" / job_id).exists())
                self.assertFalse(Path(job["output_file"]).exists())
                self.assertEqual(client.get(f"/jobs/{job_id}").status_code, 404)

    def test_pipeline_failure_is_visible_on_job(self) -> None:
        with patch.object(
            receiver,
            "run_colmap",
            side_effect=RuntimeError("COLMAP could not reconstruct this image set."),
        ):
            with TestClient(receiver.app) as client:
                created = self._submit_job(client)
                job = client.get(f"/jobs/{created['job_id']}").json()
                self.assertEqual(job["status"], "failed")
                self.assertEqual(job["stage"], "Failed")
                self.assertIn("could not reconstruct", job["error"])

    def test_rejects_unsupported_type_and_unknown_job(self) -> None:
        with TestClient(receiver.app) as client:
            unsupported = client.post(
                "/jobs",
                data={
                    "project_name": "Invalid upload",
                    "object_size": "small",
                    "output_format": "obj",
                    "mesh_density": "low",
                },
                files=[("files", ("source.txt", b"not-an-image", "text/plain"))],
            )
            self.assertEqual(unsupported.status_code, 415, unsupported.text)
            self.assertEqual(client.get("/jobs/not-a-job").status_code, 404)

    def test_lists_created_jobs_with_mobile_client_fields(self) -> None:
        with TestClient(receiver.app) as client:
            created = self._submit_job(client)
            listed = client.get("/jobs")

            self.assertEqual(listed.status_code, 200, listed.text)
            jobs = listed.json()
            self.assertEqual(len(jobs), 1)
            self.assertEqual(jobs[0]["job_id"], created["job_id"])
            self.assertEqual(jobs[0]["project_name"], "Receiver pipeline test")
            self.assertEqual(jobs[0]["object_size"], "medium")
            self.assertEqual(jobs[0]["file_count"], 1)


if __name__ == "__main__":
    unittest.main()
