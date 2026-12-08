import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import trimesh

from colmap_pipeline import ColmapError, run_colmap
from config import Settings, settings


class SettingsTests(unittest.TestCase):
    def test_image_limits_must_be_ordered(self) -> None:
        with self.assertRaises(ValueError):
            Settings(min_images=5, max_images=5)


class ColmapPipelineTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        self.job_id = "test-job"
        self.uploads = self.root / "uploads"
        self.outputs = self.root / "outputs"
        self.sparse = self.root / "sparse"
        self.dense = self.root / "dense"
        (self.uploads / self.job_id).mkdir(parents=True)

        self.settings_patches = [
            patch.object(settings, "upload_dir", str(self.uploads)),
            patch.object(settings, "output_dir", str(self.outputs)),
            patch.object(settings, "sparse_dir", str(self.sparse)),
            patch.object(settings, "dense_dir", str(self.dense)),
        ]
        for settings_patch in self.settings_patches:
            settings_patch.start()
        self.addCleanup(self.temporary_directory.cleanup)
        for settings_patch in self.settings_patches:
            self.addCleanup(settings_patch.stop)

    def test_runs_sparse_dense_and_exports_requested_mesh(self) -> None:
        commands: list[tuple[str, list[str]]] = []

        def fake_command(stage: str, command: list[str]) -> None:
            commands.append((stage, command))
            if stage == "Sparse Reconstruction":
                Path(command[command.index("--output_path") + 1], "0").mkdir()
            elif stage == "Poisson Meshing":
                mesh_path = command[command.index("--output_path") + 1]
                trimesh.creation.box().export(mesh_path)

        progress: list[tuple[int, str]] = []
        with patch("colmap_pipeline._run_command", side_effect=fake_command):
            output_path = run_colmap(
                self.job_id,
                "glb",
                "high",
                lambda value, stage: progress.append((value, stage)),
            )

        self.assertTrue(os.path.isfile(output_path))
        self.assertEqual(Path(output_path).suffix, ".glb")
        self.assertEqual(
            [stage for stage, _ in commands],
            [
                "Feature Extraction",
                "Feature Matching",
                "Sparse Reconstruction",
                "Undistorting Images",
                "Dense Stereo",
                "Fusing Depth Maps",
                "Poisson Meshing",
            ],
        )
        self.assertIn("--FeatureExtraction.use_gpu", commands[0][1])
        self.assertIn("--FeatureMatching.use_gpu", commands[1][1])
        poisson_command = commands[-1][1]
        self.assertEqual(
            poisson_command[poisson_command.index("--PoissonMeshing.depth") + 1],
            "12",
        )
        self.assertEqual(progress[-1], (100, "Completed"))
        self.assertEqual(trimesh.load(output_path, force="mesh").faces.shape[0], 12)

    def test_fails_when_mapper_does_not_create_a_model(self) -> None:
        with patch("colmap_pipeline._run_command"):
            with self.assertRaisesRegex(ColmapError, "without producing"):
                run_colmap(self.job_id, "obj", "medium", lambda *_: None)


if __name__ == "__main__":
    unittest.main()
