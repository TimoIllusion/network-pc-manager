#!/usr/bin/env python3
"""
Build script for the Network PC Manager Shutdown Agent release package.

Creates a standalone zip containing:
  - shutdown_agent.exe  (PyInstaller one-file bundle, no Python needed)
  - install.bat         (thin launcher — calls install.ps1 as Administrator)
  - install.ps1         (interactive installer: passphrase, port, firewall, scheduled task)
  - uninstall.bat       (thin launcher — calls uninstall.ps1 as Administrator)
  - uninstall.ps1       (removes everything cleanly)
  - README.txt          (quick-start instructions)

Usage:
    pip install pyinstaller
    python build_agent.py

Output:
    dist/NetworkPCManager-ShutdownAgent-win-x64.zip
"""

import os
import platform
import shutil
import subprocess
import sys
import zipfile

AGENT_SCRIPT = "shutdown_agent.py"
DIST_DIR = "dist"
BUILD_DIR = "build"
PACKAGE_NAME = "NetworkPCManager-ShutdownAgent"


def run(cmd, **kwargs):
    print(f"  > {' '.join(cmd)}")
    subprocess.check_call(cmd, **kwargs)


def inject_version():
    """Write version.py from the VERSION env var if set, otherwise keep the placeholder."""
    version = os.environ.get("VERSION", "").strip()
    if version:
        with open("version.py", "w") as f:
            f.write(f'__version__ = "{version}"\n')
        print(f"  -> Injected version: {version}")
    else:
        print("  -> No VERSION env var set; using placeholder from version.py")


def build_exe():
    """Use PyInstaller to create a single-file executable."""
    print("[1/3] Building standalone executable with PyInstaller...")
    inject_version()
    run([
        sys.executable, "-m", "PyInstaller",
        "--onefile",
        "--name", "shutdown_agent",
        "--console",
        "--clean",
        "--distpath", os.path.join(DIST_DIR, "exe"),
        "--workpath", os.path.join(BUILD_DIR, "pyinstaller"),
        "--specpath", BUILD_DIR,
        AGENT_SCRIPT,
    ])


def create_zip():
    """Package the exe and helper scripts into a release zip."""
    print("[2/3] Creating release zip...")

    version = os.environ.get("VERSION", "").strip()
    version_suffix = f"-{version}" if version else ""

    system = platform.system().lower()
    if system == "windows":
        arch = "x64" if platform.machine().endswith("64") else "x86"
        zip_name = f"{PACKAGE_NAME}{version_suffix}-win-{arch}.zip"
        exe_name = "shutdown_agent.exe"
    elif system == "linux":
        zip_name = f"{PACKAGE_NAME}{version_suffix}-linux-x64.zip"
        exe_name = "shutdown_agent"
    elif system == "darwin":
        zip_name = f"{PACKAGE_NAME}{version_suffix}-macos-x64.zip"
        exe_name = "shutdown_agent"
    else:
        zip_name = f"{PACKAGE_NAME}{version_suffix}-{system}.zip"
        exe_name = "shutdown_agent"

    # Files inside the zip are placed under a versioned directory
    inner_dir = f"{PACKAGE_NAME}{version_suffix}"

    zip_path = os.path.join(DIST_DIR, zip_name)
    exe_path = os.path.join(DIST_DIR, "exe", exe_name)

    if not os.path.isfile(exe_path):
        print(f"ERROR: Expected executable not found at {exe_path}")
        sys.exit(1)

    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
        zf.write(exe_path, os.path.join(inner_dir, exe_name))
        # Ensure the binary has +x in the archive (matters on Linux/macOS)
        if system != "windows":
            zi = zf.getinfo(os.path.join(inner_dir, exe_name))
            zi.external_attr = (0o755 << 16) | zi.external_attr

        # Include helper scripts for Windows
        if system == "windows":
            scripts_dir = os.path.join("release_scripts", "windows")
            if os.path.isdir(scripts_dir):
                for fname in os.listdir(scripts_dir):
                    fpath = os.path.join(scripts_dir, fname)
                    if os.path.isfile(fpath):
                        arcname = os.path.join(inner_dir, fname)
                        # Ensure .bat and .ps1 files have CRLF line endings (required on Windows)
                        if fname.lower().endswith(( ".bat", ".ps1")):
                            with open(fpath, "rb") as f:
                                content = f.read()
                            # Normalize to LF first, then convert to CRLF
                            content = content.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
                            info = zipfile.ZipInfo(arcname)
                            info.compress_type = zipfile.ZIP_DEFLATED
                            zf.writestr(info, content)
                        else:
                            zf.write(fpath, arcname)

        # Include helper scripts and Python fallback source files for Linux
        linux_scripts_dir = os.path.join("release_scripts", "linux")
        if system != "windows" and os.path.isdir(linux_scripts_dir):
            for fname in os.listdir(linux_scripts_dir):
                fpath = os.path.join(linux_scripts_dir, fname)
                if not os.path.isfile(fpath):
                    continue
                arcname = os.path.join(inner_dir, fname)
                if fname.endswith(".sh"):
                    # Convert to LF (strip any CRLF) and mark executable
                    with open(fpath, "rb") as f:
                        content = f.read()
                    content = content.replace(b"\r\n", b"\n")
                    zi = zipfile.ZipInfo(arcname)
                    zi.compress_type = zipfile.ZIP_DEFLATED
                    zi.external_attr = (0o755 << 16) | zi.external_attr
                    zf.writestr(zi, content)
                else:
                    zf.write(fpath, arcname)

            for py_file in ["shutdown_agent.py", "version.py"]:
                if os.path.isfile(py_file):
                    zf.write(py_file, os.path.join(inner_dir, py_file))

        # Include bootstrap files for automated PC setup (Windows-only feature)
        if system == "windows":
            bootstrap_files = [
                ("bootstrap.bat", True),
                ("bootstrap.ps1", True),
                ("setup_packages.json", False),
            ]
            for fname, needs_crlf in bootstrap_files:
                if os.path.isfile(fname):
                    arcname = os.path.join(inner_dir, fname)
                    if needs_crlf:
                        with open(fname, "rb") as f:
                            content = f.read()
                        content = content.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
                        info = zipfile.ZipInfo(arcname)
                        info.compress_type = zipfile.ZIP_DEFLATED
                        zf.writestr(info, content)
                    else:
                        zf.write(fname, arcname)

    print(f"  -> {zip_path}  ({os.path.getsize(zip_path) / 1024 / 1024:.1f} MB)")
    return zip_path


def cleanup():
    """Remove intermediate build artefacts."""
    print("[3/3] Cleaning up build artefacts...")
    for d in [BUILD_DIR, os.path.join(DIST_DIR, "exe")]:
        if os.path.isdir(d):
            shutil.rmtree(d)


def main():
    os.chdir(os.path.dirname(os.path.abspath(__file__)))

    build_exe()
    zip_path = create_zip()
    cleanup()

    print()
    print(f"Done! Release package: {zip_path}")


if __name__ == "__main__":
    main()
