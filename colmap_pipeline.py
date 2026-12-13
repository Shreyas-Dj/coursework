"""Run COLMAP's reconstruction stages and export a finished 3D mesh."""

import logging
import os
import subprocess
from collections.abc import Callable
from pathlib import Path

import trimesh

from config import settings

logger = logging.getLogger(__name__)

_POISSON_DEPTH = {"low": 8, "medium": 10, "high": 12}
_OUTPUT_EXTENSIONS = {"obj": ".obj", "glb": ".glb", "ply": ".ply", "stl": ".stl"}


class ColmapError(Exception):
    """Raised when a COLMAP stage or mesh export fails."""


def _run_command(stage_name: str, command: list[str]) -> None:
    """Run one COLMAP command and turn a non-zero exit into a clear error."""
    logger.info("[COLMAP] Starting stage: %s", stage_name)
    logger.debug("[COLMAP] Command: %s", " ".join(command))

    result = subprocess.run(
        command,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        check=False,
    )

    if result.stdout:
        logger.debug("[COLMAP] stdout:\n%s", result.stdout)
    if result.stderr:
        logger.debug("[COLMAP] stderr:\n%s", result.stderr)

    if result.returncode != 0:
        raise ColmapError(
            f"Stage '{stage_name}' failed with exit code {result.returncode}.\n"
            f"stderr: {result.stderr.strip()}"
        )

    logger.info("[COLMAP] Stage completed: %s", stage_name)


def _find_sparse_model(sparse_output_path: str) -> str:
    """Find the first numbered model folder created by COLMAP's mapper."""
    models = sorted(
        (
            path
            for path in Path(sparse_output_path).iterdir()
            if path.is_dir() and path.name.isdigit()
        ),
        key=lambda path: int(path.name),
    )
    if not models:
        raise ColmapError(
            "Sparse reconstruction completed without producing a registered "
            "camera model. Check the image overlap and camera motion."
        )
    return str(models[0])


def _export_mesh(mesh_path: str, output_path: str) -> None:
    """Load the COLMAP mesh, reject empty results, and save the chosen format."""
    try:
        mesh = trimesh.load(mesh_path, force="mesh")
        if not isinstance(mesh, trimesh.Trimesh) or len(mesh.faces) == 0:
            raise ColmapError("COLMAP produced an empty mesh.")
        mesh.export(output_path)
    except (OSError, ValueError, TypeError) as error:
        raise ColmapError(f"Could not export the reconstructed mesh: {error}") from error


def run_colmap(
    job_id: str,
    output_format: str,
    mesh_density: str,
    update_progress: Callable[[int, str], None],
) -> str:
    """Run sparse and dense reconstruction and export the requested mesh format."""
    if output_format not in _OUTPUT_EXTENSIONS:
        raise ValueError(f"Unsupported output format: {output_format}")
    if mesh_density not in _POISSON_DEPTH:
        raise ValueError(f"Unsupported mesh density: {mesh_density}")

    # Keep each job's inputs, intermediate files, and final model in its own paths.
    image_path = os.path.join(settings.upload_dir, job_id)
    database_path = os.path.join(image_path, "database.db")
    sparse_output_path = os.path.join(settings.sparse_dir, job_id)
    dense_output_path = os.path.join(settings.dense_dir, job_id)
    output_path = os.path.join(
        settings.output_dir,
        f"{job_id}{_OUTPUT_EXTENSIONS[output_format]}",
    )

    # Stop early if the API has not saved the job's uploaded photos.
    if not os.path.isdir(image_path):
        raise FileNotFoundError(f"Image folder not found for job '{job_id}': {image_path}")

    os.makedirs(sparse_output_path, exist_ok=True)
    os.makedirs(dense_output_path, exist_ok=True)
    os.makedirs(settings.output_dir, exist_ok=True)

    update_progress(5, "Feature Extraction")
    _run_command(
        "Feature Extraction",
        [
            settings.colmap_binary,
            "feature_extractor",
            "--database_path",
            database_path,
            "--image_path",
            image_path,
            "--ImageReader.single_camera",
            str(int(settings.colmap_single_camera)),
            "--FeatureExtraction.use_gpu",
            str(int(settings.colmap_use_gpu)),
        ],
    )

    update_progress(15, "Feature Matching")
    _run_command(
        "Feature Matching",
        [
            settings.colmap_binary,
            "exhaustive_matcher",
            "--database_path",
            database_path,
            "--FeatureMatching.use_gpu",
            str(int(settings.colmap_use_gpu)),
        ],
    )

    update_progress(30, "Sparse Reconstruction")
    _run_command(
        "Sparse Reconstruction",
        [
            settings.colmap_binary,
            "mapper",
            "--database_path",
            database_path,
            "--image_path",
            image_path,
            "--output_path",
            sparse_output_path,
        ],
    )
    sparse_model_path = _find_sparse_model(sparse_output_path)

    update_progress(45, "Undistorting Images")
    _run_command(
        "Undistorting Images",
        [
            settings.colmap_binary,
            "image_undistorter",
            "--image_path",
            image_path,
            "--input_path",
            sparse_model_path,
            "--output_path",
            dense_output_path,
            "--output_type",
            "COLMAP",
        ],
    )

    update_progress(60, "Dense Stereo")
    _run_command(
        "Dense Stereo",
        [
            settings.colmap_binary,
            "patch_match_stereo",
            "--workspace_path",
            dense_output_path,
            "--workspace_format",
            "COLMAP",
            "--PatchMatchStereo.geom_consistency",
            "true",
        ],
    )

    fused_path = os.path.join(dense_output_path, "fused.ply")
    update_progress(75, "Fusing Depth Maps")
    _run_command(
        "Fusing Depth Maps",
        [
            settings.colmap_binary,
            "stereo_fusion",
            "--workspace_path",
            dense_output_path,
            "--workspace_format",
            "COLMAP",
            "--input_type",
            "geometric",
            "--output_path",
            fused_path,
        ],
    )

    mesh_path = os.path.join(dense_output_path, "mesh.ply")
    update_progress(88, "Meshing Point Cloud")
    _run_command(
        "Poisson Meshing",
        [
            settings.colmap_binary,
            "poisson_mesher",
            "--input_path",
            fused_path,
            "--output_path",
            mesh_path,
            "--PoissonMeshing.depth",
            str(_POISSON_DEPTH[mesh_density]),
        ],
    )

    update_progress(96, "Exporting Mesh")
    _export_mesh(mesh_path, output_path)
    update_progress(100, "Completed")
    logger.info("[COLMAP] Pipeline finished for job %s", job_id)
    return output_path
