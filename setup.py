"""Custom setuptools build hook that compiles libtrealla and the Mojo `_trealla` extension."""

from __future__ import annotations

import sys
from pathlib import Path

from setuptools import Extension, setup
from setuptools.command.build_ext import build_ext as _build_ext

REPO_ROOT = Path(__file__).resolve().parent


class MojoBuildExt(_build_ext):
    """Build the Mojo-compiled `material_grammar._trealla` extension and native bundle."""

    def build_extension(self, ext: Extension) -> None:
        if ext.name != "material_grammar._trealla":
            super().build_extension(ext)
            return

        sys.path.insert(0, str(REPO_ROOT / "scripts"))
        try:
            from build_native import build_extension as build_mojo_extension
        finally:
            sys.path.pop(0)

        out_path = Path(self.get_ext_fullpath(ext.name))
        build_mojo_extension(out_path, repo_root=REPO_ROOT)


setup(
    ext_modules=[
        Extension(
            name="material_grammar._trealla",
            sources=[],
        )
    ],
    cmdclass={"build_ext": MojoBuildExt},
)
