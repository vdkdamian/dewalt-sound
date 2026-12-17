"""Run with python3 -B Checks/test_install.py. Never starts a real service."""
import hashlib
import importlib.util
import io
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

root = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("install", root / "Sources/PiInstaller/ServerPayload/install.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class InstallTests(unittest.TestCase):
    def test_incomplete_or_corrupt_payload(self):
        manifest = {"size": "5", "checksum": hashlib.sha256(b"hello").hexdigest()}
        with tempfile.TemporaryDirectory() as work:
            for data in (b"hell", b"world"):
                with self.assertRaises(installer.InstallError):
                    installer.receive(io.BytesIO(data), Path(work) / "blob", manifest)
            installer.receive(io.BytesIO(b"hello"), Path(work) / "blob", manifest)

    def test_bundle_matches_manifest(self):
        folder = Path(installer.__file__).parent
        digest = hashlib.sha256((folder / "server-arm64.gz").read_bytes()).hexdigest()
        self.assertEqual((folder / "server.sha256").read_text().strip(), digest)

    def test_bad_update_restores_files(self):
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            paths = {name: folder / name for name in ("CONFIG", "UNIT", "AVAHI", "BINARY")}
            for path in paths.values():
                path.write_bytes(b"old")
            paths["BINARY"].chmod(0o755)
            paths["CONFIG"].chmod(0o600)
            new = folder / "release"
            new.write_bytes(b"updated")
            with patch.multiple(installer, **paths), patch.object(installer, "run", return_value=0) as run, \
                    patch.object(installer, "healthy", return_value=False):
                with self.assertRaises(installer.InstallError):
                    installer.activate(folder, new, {"avahi": "new", "unit": "new"}, "fake")
                run.assert_called_with("systemctl", "start", installer.SERVICE, check=False)
            for path in paths.values():
                self.assertEqual(path.read_bytes(), b"old")
            self.assertEqual(paths["CONFIG"].stat().st_mode & 0o777, 0o600)
            self.assertEqual(paths["BINARY"].stat().st_mode & 0o777, 0o755)

    def test_existing_config_is_never_public(self):
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / "config"
            path.write_text("HOST=0.0.0.0\nAPI_TOKEN=test\n")
            path.chmod(0o644)
            with self.assertRaises(installer.InstallError):
                installer.config_token(path)


if __name__ == "__main__":
    unittest.main()
