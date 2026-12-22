"""Published images must not carry camera metadata (serial numbers, location, owner name).

A camera serial number links every photo ever taken with the same device, so the rule for
this public repository is simple: no EXIF block at all, and none of these fields in XMP.

Fix a failing file without touching the picture:  exiftool -all= --icc_profile:all FILE
A C2PA-signed file must be signed again afterwards (demo/make_demo_ca.py, demo/build_corpus.py).
"""

import re
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
FOLDERS = ["satya/demo", "satya/docs", "satya/web", "satya-agent/demo-video", "satya-agent/public"]
IMAGES = sorted(p for f in FOLDERS for p in (REPO / f).rglob("*") if p.suffix.lower() in {".jpg", ".jpeg", ".png"})
# Raw bytes instead of a decoder: one corpus image is broken on purpose.
CAMERA_METADATA = re.compile(
    rb"Exif\x00\x00|eXIf|Raw profile type exif"            # EXIF block in a JPEG or PNG
    rb"|SerialNumber|GPSLatitude|GPSLongitude|OwnerName"    # the same fields as XMP text
)


def test_images_are_found():
    assert len(IMAGES) >= 15  # otherwise the check below would silently test nothing


@pytest.mark.parametrize("path", IMAGES, ids=lambda p: p.relative_to(REPO).as_posix())
def test_image_has_no_camera_metadata(path):
    found = CAMERA_METADATA.search(path.read_bytes())
    assert found is None, f"camera metadata found: {found[0]!r}"
