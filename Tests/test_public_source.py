"""Publication boundary tests use synthetic secrets and temporary repositories."""

import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch


SPEC = importlib.util.spec_from_file_location(
    'prepare_public', Path(__file__).resolve().parents[1] / 'Tools/prepare_public.py')
PUBLIC = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(PUBLIC)


class PublicationTests(unittest.TestCase):
    def test_private_paths_and_templates(self):
        for path in (
            'config.local.mk', 'Sources/.env', 'Sources/.env.production',
            'Resources/signing.p12', 'Tools/secrets/key.txt', 'Sources/.ssh/id_rsa',
            'Resources/credentials.json', 'docs/implementation-guides/history.json',
            'dist/TeaGit.zip', 'build/TeaGit.app/Contents/MacOS/TeaGit',
        ):
            with self.subTest(path=path):
                self.assertFalse(PUBLIC.public_path(path))
        self.assertTrue(PUBLIC.public_path('config.local.mk.example'))
        self.assertTrue(PUBLIC.public_path('Sources/.env.example'))
        self.assertTrue(PUBLIC.public_path('Vendor/ogdf/.github/workflows/release.yml'))

    def test_synthetic_credentials_report_only_location(self):
        samples = [
            'gh' + 'p_' + 'A' * 36,
            '-----BEGIN ' + 'PRIVATE KEY-----',
            'password' + '=\"' + 'Synthetic' + 'Secret123' + '\"',
            'https://' + 'example-user:' + 'example-pass@' + 'example.com',
        ]
        for secret in samples:
            findings = PUBLIC.inspect({'Sources/sample.txt': (secret.encode(), 0o644)})
            relevant = [item for item in findings if item[0] == 'Sources/sample.txt']
            self.assertTrue(relevant)
            self.assertNotIn(secret, repr(findings))

    def test_staged_snapshot_is_not_worktree(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args):
                return subprocess.check_output(['git', '-C', str(root), *args], stderr=subprocess.PIPE)
            git('init', '-q')
            (root / 'Sources').mkdir()
            source = root / 'Sources/example.txt'
            secret = 'gh' + 'p_' + 'B' * 36
            source.write_text(secret)
            git('add', 'Sources/example.txt')
            source.write_text('sanitized worktree')
            with patch.object(PUBLIC, 'ROOT', root):
                files = PUBLIC.staged_files()
                self.assertEqual(files['Sources/example.txt'][0], secret.encode())
                self.assertTrue(any(item[2] == 'GitHub token' for item in PUBLIC.inspect(files)))
                git('add', 'Sources/example.txt')
                self.assertFalse(any(item[2] == 'GitHub token' for item in PUBLIC.inspect(PUBLIC.staged_files())))
                (root / 'config.local.mk').write_text('local setting')
                git('add', 'config.local.mk')
                with self.assertRaisesRegex(ValueError, 'Private or unreviewed path'):
                    PUBLIC.staged_files()

    def test_dependency_cannot_be_omitted_or_changed(self):
        manifest = b'{"file.cpp": "' + b'0' * 64 + b'"}'
        files = {'Vendor/ogdf-source-sha256.json': (manifest, 0o644)}
        self.assertTrue(any(item[0] == 'Vendor/ogdf/file.cpp' for item in PUBLIC.inspect(files)))
        files['Vendor/ogdf/file.cpp'] = (b'changed source', 0o644)
        self.assertTrue(any(item[0] == 'Vendor/ogdf/file.cpp' for item in PUBLIC.inspect(files)))

    def test_symlink_cannot_copy_external_file(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'Sources').mkdir()
            (root / 'private.txt').write_text('outside allowed locations')
            (root / 'Sources/link.txt').symlink_to(root / 'private.txt')
            with patch.object(PUBLIC, 'ROOT', root):
                with self.assertRaisesRegex(ValueError, 'Symlink'):
                    PUBLIC.worktree_files()


if __name__ == '__main__':
    unittest.main()
