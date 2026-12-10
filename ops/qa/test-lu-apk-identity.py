import importlib.util
import unittest
from pathlib import Path


script = Path(__file__).with_name("lu-apk-identity.py")
spec = importlib.util.spec_from_file_location("lu_apk_identity", script)
qa = importlib.util.module_from_spec(spec)
spec.loader.exec_module(qa)


class UpgradeGuard(unittest.TestCase):
    old = dict(application_id=qa.PACKAGE, debuggable=False, certificate_sha256="a" * 64, version_code=1)
    new = dict(old, version_code=2)

    def test_elf_architecture_is_not_just_the_archive_path(self):
        header = bytes.fromhex("7f454c460201") + bytes(12)
        self.assertTrue(qa.is_arm64_elf(header + (183).to_bytes(2, "little")))
        self.assertFalse(qa.is_arm64_elf(header + (62).to_bytes(2, "little")))

    def test_refuses_different_certificate(self):
        self.assertIn("different signing", qa.match_upgrade(dict(self.new, certificate_sha256="b" * 64), self.old))

    def test_refuses_official_id(self):
        self.assertIn("REJECTED", qa.match_upgrade(self.new, dict(self.old, application_id=qa.PACKAGE[:-3])))

    def test_refuses_debuggable(self):
        self.assertIn("REJECTED", qa.match_upgrade(self.new, dict(self.old, debuggable=True)))

    def test_refuses_equal_and_older_version_codes(self):
        for code in (0, 1):
            self.assertIn("versionCode", qa.match_upgrade(dict(self.new, version_code=code), self.old))

    def test_matching_data_is_not_installation_proof(self):
        self.assertIn("prerequisites only", qa.match_upgrade(self.new, self.old))


if __name__ == "__main__":
    unittest.main()
