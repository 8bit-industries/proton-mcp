"""Tests of src/mcp. Puts src/mcp on the import path before any test module runs.

src/mcp, never src: a folder named mcp on the path would hide the mcp SDK.
"""

import sys
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[2] / "src" / "mcp"
if str(SOURCE) not in sys.path:
    sys.path.insert(0, str(SOURCE))
