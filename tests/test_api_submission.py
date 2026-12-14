import sys
import tempfile
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python-server"))
import main_reciever
from config import settings


class SubmissionValidationTests(unittest.TestCase):
    def test_rejects_unsupported_files_without_creating_jobs(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            app = main_reciever.create_app(
                database_path=root / "jobs.sqlite3",
                upload_dir=root / "uploads",
                output_dir=root / "outputs",
                sparse_dir=root / "sparse",
                dense_dir=root / "dense",
            )
            with TestClient(app) as client:
                response = client.post(
                    "/jobs",
                    data={
                        "project_name": "Invalid upload",
                        "object_size": "small",
                        "output_format": "obj",
                        "mesh_density": "low",
                    },
                    files=[
                        ("files", (f"source-{index}.txt", b"not-image", "text/plain"))
                        for index in range(settings.min_images)
                    ],
                )
                self.assertEqual(response.status_code, 415, response.text)
                self.assertEqual(client.get("/jobs").json(), [])
                self.assertEqual(client.get("/jobs/not-a-job").status_code, 404)

    def test_rejects_blank_project_name(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            app = main_reciever.create_app(
                database_path=root / "jobs.sqlite3",
                upload_dir=root / "uploads",
                output_dir=root / "outputs",
                sparse_dir=root / "sparse",
                dense_dir=root / "dense",
            )
            with TestClient(app) as client:
                response = client.post(
                    "/jobs",
                    data={
                        "project_name": "   ",
                        "object_size": "small",
                        "output_format": "obj",
                        "mesh_density": "low",
                    },
                    files=[("files", ("source.jpg", b"image", "image/jpeg"))] * 20,
                )
                self.assertEqual(response.status_code, 422, response.text)
                self.assertEqual(client.get("/jobs").json(), [])


if __name__ == "__main__":
    unittest.main()
