import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python-server"))
import main_reciever


class SqliteApiTests(unittest.TestCase):
    def test_upload_runs_through_dispatcher_persists_and_downloads_result(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            database_path = root / "data" / "jobs.sqlite3"
            uploads = root / "uploads"
            outputs = root / "outputs"
            sparse = root / "sparse"
            dense = root / "dense"

            def fake_run_colmap(
                job_id: str,
                output_format: str,
                mesh_density: str,
                update_progress,
            ) -> str:
                self.assertEqual(output_format, "glb")
                self.assertEqual(mesh_density, "high")
                update_progress(65, "Dense Stereo")
                result_path = outputs / f"{job_id}.glb"
                result_path.parent.mkdir(parents=True, exist_ok=True)
                result_path.write_bytes(b"fake 3d model")
                return str(result_path)

            with patch("worker.run_colmap", side_effect=fake_run_colmap):
                app = main_reciever.create_app(
                    database_path=database_path,
                    upload_dir=uploads,
                    output_dir=outputs,
                    sparse_dir=sparse,
                    dense_dir=dense,
                )
                with TestClient(app) as client:
                    self.assertEqual(client.get("/health").json(), {"status": "ok"})
                    response = client.post(
                        "/jobs",
                        data={
                            "project_name": "SQLite scan",
                            "object_size": "medium",
                            "output_format": "glb",
                            "mesh_density": "high",
                        },
                        files=[
                            ("files", (f"frame-{index}.jpg", b"image", "image/jpeg"))
                            for index in range(20)
                        ],
                    )
                    self.assertEqual(response.status_code, 201, response.text)
                    job_id = response.json()["job_id"]

                    deadline = time.monotonic() + 5
                    job = client.get(f"/jobs/{job_id}").json()
                    while job["status"] in {"queued", "processing"} and time.monotonic() < deadline:
                        time.sleep(0.02)
                        job = client.get(f"/jobs/{job_id}").json()

                    self.assertEqual(job["status"], "completed", job)
                    self.assertEqual(job["progress"], 100)
                    self.assertEqual(job["file_count"], 20)
                    result = client.get(f"/jobs/{job_id}/result")
                    self.assertEqual(result.status_code, 200, result.text)
                    self.assertEqual(result.content, b"fake 3d model")

                persisted_app = main_reciever.create_app(
                    database_path=database_path,
                    upload_dir=uploads,
                    output_dir=outputs,
                    sparse_dir=sparse,
                    dense_dir=dense,
                )
                with TestClient(persisted_app) as client:
                    persisted = client.get(f"/jobs/{job_id}")
                    self.assertEqual(persisted.status_code, 200)
                    self.assertEqual(persisted.json()["status"], "completed")
                    deleted = client.delete(f"/jobs/{job_id}")
                    self.assertEqual(deleted.status_code, 200, deleted.text)
                    self.assertEqual(client.get(f"/jobs/{job_id}").status_code, 404)
                    self.assertFalse((uploads / job_id).exists())
                    self.assertFalse((outputs / f"{job_id}.glb").exists())


if __name__ == "__main__":
    unittest.main()
