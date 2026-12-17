"""The app guard must check decompressed payloads, not just ZIP member names."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'Tools'))
import check_app_zip as guard


class AppZipTest(unittest.TestCase):
    def check(self, executable, extra=False):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            app = root / 'TeaGit.app' / 'Contents'
            for name, data in {'Info.plist': b'plist', 'Resources/notice': b'license',
                               '_CodeSignature/CodeResources': b'sign', 'MacOS/TeaGit': executable}.items():
                path = app / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
            target = root / 'test.zip'
            with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as archive:
                for path in app.rglob('*'):
                    archive.write(path, path.relative_to(root))
                if extra:
                    archive.writestr('unexpected', b'')
            with patch.object(guard, 'ROOT', app), patch.object(guard, 'git', return_value=b'Resources/notice\0'):
                return guard.inspect_zip(target)

    def test_expected(self):
        self.assertFalse(self.check(b'\0./Vendor/file.cpp\0'))

    def test_binary_path_and_extra_entry(self):
        path = b'/Users/' + b'fixture/source/file.cpp'
        findings = self.check(b'\0' + path + b'\0', extra=True)
        self.assertTrue(any('personal home path' in x for x in findings))
        self.assertTrue(any('Unexpected entry' in x for x in findings))
        self.assertNotIn(path.decode(), str(findings))
