"""Read and check settings shared by the API and reconstruction worker."""

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Load project settings from environment variables or the .env file."""

    # The local SQLite database and folders used to save each job's files.
    database_path: str = "data/jobs.sqlite3"
    upload_dir: str = "uploads"
    output_dir: str = "outputs"
    sparse_dir: str = "sparse"
    dense_dir: str = "dense"

    # Name of the COLMAP command-line program and its GPU/camera options.
    colmap_binary: str = "colmap"
    colmap_use_gpu: bool = False
    colmap_single_camera: bool = True

    # Require a reasonable number of images for each reconstruction job.
    min_images: int = Field(default=20, gt=0)
    max_images: int = Field(default=200, gt=0)

    # Only accept these image types when the phone uploads photos.
    allowed_image_types: list[str] = Field(
        default_factory=lambda: [
            "image/jpeg",
            "image/png",
            "image/webp",
            "image/tiff",
        ]
    )

    @model_validator(mode="after")
    def max_must_exceed_min(self) -> "Settings":
        # A maximum equal to or below the minimum would make uploads impossible.
        if self.max_images <= self.min_images:
            raise ValueError(
                f"max_images ({self.max_images}) must be greater than "
                f"min_images ({self.min_images})"
            )
        return self

    # Read values such as DATABASE_PATH and MIN_IMAGES from the environment.
    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
    )


# Create one validated settings object for the rest of the project to use.
settings = Settings()
