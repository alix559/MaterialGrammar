"""Build native artifacts (`libtrealla`, Mojo `_trealla` extension, and `_native/` bundle).

Used both by `setup.py` (during `pip install .` / `pip install -e .`) and directly
via `python scripts/build_native.py` for local in-place builds.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import sysconfig
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent

_MOJO_RUNTIME_BASES = (
    "libKGENCompilerRTShared",
    "libAsyncRTRuntimeGlobals",
    "libMSupportGlobals",
)


def shared_lib_ext() -> str:
    return "dylib" if sys.platform == "darwin" else "so"


def find_mojo(repo_root: Path = REPO_ROOT) -> tuple[Path, dict[str, str]]:
    """Locate the `mojo` binary and prepare the environment variables it needs."""
    candidates: list[Path] = []

    env_mojo = os.environ.get("MOJO_BIN")
    if env_mojo:
        candidates.append(Path(env_mojo))

    which_mojo = shutil.which("mojo")
    if which_mojo:
        candidates.append(Path(which_mojo))

    conda_prefix = os.environ.get("CONDA_PREFIX")
    if conda_prefix:
        candidates.append(Path(conda_prefix) / "bin" / "mojo")

    candidates.append(repo_root / ".pixi" / "envs" / "default" / "bin" / "mojo")

    mojo_path: Path | None = None
    for cand in candidates:
        if cand.is_file() and os.access(cand, os.X_OK):
            mojo_path = cand.resolve()
            break

    if mojo_path is None:
        raise RuntimeError(
            "Could not find the `mojo` compiler. Activate your pixi/conda environment "
            "or set `MOJO_BIN=/path/to/mojo` before running `pip install`."
        )

    env = os.environ.copy()
    prefix = mojo_path.parent.parent
    share_max = prefix / "share" / "max"
    if not env.get("MODULAR_HOME") and share_max.is_dir():
        env["MODULAR_HOME"] = str(share_max)
    if not env.get("CONDA_PREFIX") and share_max.is_dir():
        env["CONDA_PREFIX"] = str(prefix)

    return mojo_path, env


def build_libtrealla(repo_root: Path = REPO_ROOT) -> Path:
    """Build `build/libtrealla.{dylib,so}` via `make -C c_shim`."""
    ext = shared_lib_ext()
    target = repo_root / "build" / f"libtrealla.{ext}"
    subprocess.run(
        ["make", "-C", str(repo_root / "c_shim")],
        check=True,
    )
    if not target.is_file():
        raise RuntimeError(f"Expected native library at {target}, but it was not built.")
    return target


def bundle_native_assets(
    native_dir: Path,
    *,
    libtrealla_path: Path,
    mojo_path: Path,
    repo_root: Path = REPO_ROOT,
) -> None:
    """Copy `libtrealla`, `bridge.pl`, and Mojo runtime shared libs into `_native/`."""
    native_dir.mkdir(parents=True, exist_ok=True)
    ext = shared_lib_ext()

    shutil.copy2(libtrealla_path, native_dir / libtrealla_path.name)
    shutil.copy2(repo_root / "prolog" / "bridge.pl", native_dir / "bridge.pl")

    mojo_lib_dir = mojo_path.parent.parent / "lib"
    for base in _MOJO_RUNTIME_BASES:
        src = mojo_lib_dir / f"{base}.{ext}"
        if src.is_file():
            shutil.copy2(src, native_dir / src.name)


def build_extension(
    ext_output_path: Path,
    *,
    repo_root: Path = REPO_ROOT,
) -> Path:
    """Build `libtrealla`, compile Mojo `_trealla` extension, and stage `_native/`."""
    mojo_path, env = find_mojo(repo_root)
    libtrealla_path = build_libtrealla(repo_root)

    ext_output_path = ext_output_path.resolve()
    ext_output_path.parent.mkdir(parents=True, exist_ok=True)

    rpath_val = (
        "@loader_path/_native" if sys.platform == "darwin" else "$ORIGIN/_native"
    )
    cmd = [
        str(mojo_path),
        "build",
        "--Werror",
        "--emit",
        "shared-lib",
        "-I",
        str(repo_root / "src"),
        "-Xlinker",
        "-rpath",
        "-Xlinker",
        rpath_val,
        str(repo_root / "src" / "trealla" / "py_extension.mojo"),
        "-o",
        str(ext_output_path),
    ]
    subprocess.run(cmd, env=env, check=True)

    native_dir = ext_output_path.parent / "_native"
    bundle_native_assets(
        native_dir,
        libtrealla_path=libtrealla_path,
        mojo_path=mojo_path,
        repo_root=repo_root,
    )
    return ext_output_path


def main() -> None:
    ext_suffix = sysconfig.get_config_var("EXT_SUFFIX") or ".so"
    target = (
        REPO_ROOT
        / "python"
        / "material_grammar"
        / f"_trealla{ext_suffix}"
    )
    built = build_extension(target, repo_root=REPO_ROOT)
    print(f"Built Mojo Python extension: {built}")
    print(f"Bundled native assets in:    {built.parent / '_native'}")


if __name__ == "__main__":
    main()
