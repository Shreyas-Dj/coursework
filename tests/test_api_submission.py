import asyncio
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from starlette.datastructures import Headers, UploadFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python-server"))
import main_reciever
from config import settings


class FakeRedis:
    def __init__(self) -> None:
        self.hashes: dict[str, dict[str, str]] = {}
        self.sorted_sets: dict[str, dict[str, float]] = {}

    async def hset(self, key: str, mapping: dict[str, str]) -> None:
        self.hashes.setdefault(key, {}).update(mapping)

    async def zadd(self, key: str, values: dict[str, float]) -> None:
        self.sorted_sets.setdefault(key, {}).update(values)


class FakeQueue:
    def __init__(self) -> None:
        self.job: tuple[object, tuple[object, ...], dict[str, object]] | None = None

    def enqueue(self, function: object, *args: object, **kwargs: object) -> None:
        self.job = (function, args, kwargs)


class JobSubmissionTests(unittest.IsolatedAsyncioTestCase):
    async def test_upload_is_saved_and_job_is_queued(self) -> None:
        fake_redis = FakeRedis()
        fake_queue = FakeQueue()
        file_count = settings.min_images
        files = [
            UploadFile(
                filename=f"capture-{index}.jpg",
                file=io.BytesIO(b"image-data"),
                headers=Headers({"content-type": "image/jpeg"}),
            )
            for index in range(file_count)
        ]

        with tempfile.TemporaryDirectory() as upload_dir:
            with (
                patch.object(settings, "upload_dir", upload_dir),
                patch.object(main_reciever, "redis_client", fake_redis),
                patch.object(main_reciever, "job_queue", fake_queue),
            ):
                response = await main_reciever.create_job(
                    project_name="Test model",
                    object_size="medium",
                    output_format="glb",
                    mesh_density="high",
                    files=files,
                )

                job_id = response["job_id"]
                self.assertEqual(response["status"], "queued")
                self.assertEqual(len(response["files"]), file_count)
                self.assertTrue((Path(upload_dir) / job_id / "0000.jpg").is_file())
                self.assertEqual(
                    fake_redis.hashes[f"photogrammetry:job:{job_id}"]["status"],
                    "queued",
                )
                self.assertEqual(fake_queue.job[1], (job_id,))
                self.assertEqual(fake_queue.job[2]["job_id"], job_id)


if __name__ == "__main__":
    unittest.main()
