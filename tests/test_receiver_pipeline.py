import sys
import tempfile
import unittest
from pathlib import Path

from fastapi.testclient import TestClient

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python-server"))
import receiver


class ReceiverCompatibilityTests(unittest.TestCase):
    def test_receiver_uses_the_sqlite_api(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            app = receiver.create_app(
                database_path=root / "jobs.sqlite3",
                upload_dir=root / "uploads",
                output_dir=root / "outputs",
                sparse_dir=root / "sparse",
                dense_dir=root / "dense",
            )
            with TestClient(app) as client:
                self.assertEqual(client.get("/health").json(), {"status": "ok"})
                self.assertEqual(client.get("/jobs").json(), [])

    def test_receiver_exports_the_same_api_routes(self) -> None:
        paths = {route.path for route in receiver.app.routes}
        self.assertIn("/jobs", paths)
        self.assertIn("/jobs/{job_id}/result", paths)
        self.assertIn("/health", paths)


if __name__ == "__main__":
    unittest.main()
