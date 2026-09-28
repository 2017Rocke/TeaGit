#!/usr/bin/env python3
"""Review/export public source, or inspect staged bytes without printing secrets.

This is a conservative local guard, not a complete secret or history scanner.
Only the listed source/documentation locations can enter the public export.
"""

import argparse
import fnmatch
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
ROOT_FILES = {
    '.gitignore', '.gitattributes', 'README.md', 'Makefile', 'Info.plist',
    'config.local.mk.example', 'CONTRIBUTING.md', 'SECURITY.md',
    'LICENSE', 'LICENSING.md',
}
PUBLIC_TREES = (
    'Sources/', 'Tests/', 'Tools/', 'Resources/', 'Artwork/', 'Vendor/',
    'docs/open-source/', 'docs/development/', '.github/', '.githooks/',
)
PRIVATE_DIRS = {
    '.git', '.ssh', '.aws', '.config', '.codex', '.agents', '.idea', '.vscode',
    '.venv', 'venv', 'node_modules', '__pycache__', 'private', 'secrets',
}
PRIVATE_NAMES = {
    '.ds_store', '.netrc', '.npmrc', '.pypirc', '.git-credentials', '.gitconfig',
    'credentials.json', 'credentials.yaml', 'credentials.yml',
}
PRIVATE_GLOBS = (
    '*.pem', '*.key', '*.p8', '*.p12', '*.pfx', '*.jks', '*.keystore',
    '*.keychain', '*.keychain-db', '*.mobileprovision', 'id_rsa*', 'id_dsa*',
    'id_ecdsa*', 'id_ed25519*', 'service-account*.json', '*.log', '*.pyc',
    '*.pyo', '*.local', '*.local.*', '._*',
)
CHECKS = (
    ('private key', re.compile(r'-----BEGIN (?:RSA |EC |OPENSSH |DSA |ENCRYPTED )?PRIVATE KEY-----')),
    ('GitHub token', re.compile(r'\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,})\b')),
    ('AWS access ID', re.compile(r'\b(?:AKIA|ASIA)[A-Z0-9]{16}\b')),
    ('service token', re.compile(r'\b(?:sk-(?:proj-)?[A-Za-z0-9_-]{30,}|xox[baprs]-[A-Za-z0-9-]{20,})\b')),
    ('credentials in URL', re.compile(r'https?://[^\s/:@]+:[^\s/@]+@')),
    ('credential assignment', re.compile(
        r'''(?i)\b(?:password|passwd|api[_-]?key|access[_-]?token|client[_-]?secret|secret[_-]?key|github[_-]?token|aws[_-]?secret[_-]?access[_-]?key)\b["']?\s*[:=]\s*["']?([A-Za-z0-9_+/.=@-]{8,})''')),
    ('personal home path', re.compile(r'/(?:Users|home)/[A-Za-z0-9_.-]+/')),
)
UPSTREAM_BINARY = 'Vendor/ogdf/doc/images/insertEdgePathEmbedded.cdr'


def public_path(name):
    path = PurePosixPath(name)
    if path.is_absolute() or '..' in path.parts:
        return False
    if name not in ROOT_FILES and not name.startswith(PUBLIC_TREES):
        return False
    if any(part.lower() in PRIVATE_DIRS or part.lower().endswith(('.app', '.dsym'))
           for part in path.parts):
        return False
    leaf = path.name.lower()
    if leaf == 'config.local.mk.example':
        return True
    return not (
        leaf in PRIVATE_NAMES
        or (leaf.startswith('.env') and leaf != '.env.example')
        or any(fnmatch.fnmatchcase(leaf, pattern) for pattern in PRIVATE_GLOBS)
    )


def worktree_files():
    files = {}
    for path in sorted(ROOT.rglob('*')):
        name = path.relative_to(ROOT).as_posix()
        if not public_path(name):
            continue
        if path.is_symlink():
            raise ValueError('Symlink is not permitted in public source: ' + name)
        if path.is_file():
            files[name] = (path.read_bytes(), path.stat().st_mode & 0o777)
    return files


def git(*args):
    return subprocess.check_output(['git', '-C', str(ROOT), *args], stderr=subprocess.PIPE)


def staged_files():
    if Path(git('rev-parse', '--show-toplevel').decode().strip()).resolve() != ROOT.resolve():
        raise ValueError('Run the staged check in the TeaGit repository, not a parent repository.')
    files = {}
    for record in git('ls-files', '--stage', '-z').split(b'\0'):
        if not record:
            continue
        metadata, raw_name = record.split(b'\t', 1)
        mode, oid, stage = metadata.decode().split()
        name = raw_name.decode('utf-8')
        if stage != '0' or mode not in ('100644', '100755'):
            raise ValueError('Unmerged, symlink or submodule entry is not permitted: ' + name)
        if not public_path(name):
            raise ValueError('Private or unreviewed path is staged: ' + name)
        files[name] = (git('cat-file', 'blob', oid), int(mode[-3:], 8))
    return files


def inspect(files):
    findings = []
    required = {
        '.gitignore', '.gitattributes', 'README.md', 'Makefile', 'Info.plist',
        'Sources/main.m', 'Sources/TGGraphLayout.mm', 'config.local.mk.example',
        'Tools/prepare_public.py', 'Resources/THIRD_PARTY_NOTICES.txt',
        'Vendor/ogdf-source-sha256.json',
    }
    findings.extend((name, 0, 'required source missing') for name in sorted(required - files.keys()))
    for name, (data, _) in files.items():
        if len(data) > 50 * 1024 * 1024:
            findings.append((name, 0, 'file exceeds source size limit'))
            continue
        if name == UPSTREAM_BINARY:
            # Original upstream drawing; the dependency manifest below must
            # still match its exact bytes. New arbitrary binaries are rejected.
            continue
        # Supported binary source assets are retained; arbitrary binary files
        # cannot be silently treated as text that passed inspection.
        if PurePosixPath(name).suffix.lower() in ('.png', '.icns'):
            signature = b'\x89PNG\r\n\x1a\n' if name.lower().endswith('.png') else b'icns'
            if not data.startswith(signature):
                findings.append((name, 0, 'invalid image asset'))
            continue
        if b'\0' in data:
            findings.append((name, 0, 'unexpected binary file'))
            continue
        # Some upstream source/license files use legacy single-byte encodings.
        text = data.decode('utf-8', errors='replace')
        for line_number, line in enumerate(text.splitlines(), 1):
            for label, pattern in CHECKS:
                if pattern.search(line):
                    findings.append((name, line_number, label))
    manifest_entry = files.get('Vendor/ogdf-source-sha256.json')
    if manifest_entry:
        manifest = json.loads(manifest_entry[0])
        for relative, expected in manifest.items():
            name = 'Vendor/ogdf/' + relative
            entry = files.get(name)
            if entry is None or hashlib.sha256(entry[0]).hexdigest() != expected:
                findings.append((name, 0, 'vendored source missing or checksum changed'))
    return findings


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--check', action='store_true', help='check current public source candidates')
    mode.add_argument('--staged', action='store_true', help='check the exact Git index snapshot')
    mode.add_argument('--output', type=Path, help='export reviewed files to a NEW directory')
    args = parser.parse_args()
    try:
        files = staged_files() if args.staged else worktree_files()
        findings = inspect(files)
        if findings:
            for name, line, label in findings:
                # Deliberately never print the matched line or credential value.
                print(f'{name}:{line}: {label}', file=sys.stderr)
            print(f'Public source check failed: {len(findings)} finding(s).', file=sys.stderr)
            return 1
        if args.output:
            output = args.output.resolve()
            if output == ROOT or output in ROOT.parents or output.exists():
                raise ValueError('Output must be a new directory; existing content is never overwritten.')
            if ROOT in output.parents and output.relative_to(ROOT).parts[0] != 'dist':
                raise ValueError('An export inside the project must be under the ignored dist/ directory.')
            output.mkdir(parents=True)
            try:
                for name, (data, mode_bits) in files.items():
                    target = output / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(data)
                    target.chmod(mode_bits)
            except Exception:
                shutil.rmtree(output)
                raise
            print(f'Exported {len(files)} source files to {output}')
        else:
            print(f'Public source check passed: {len(files)} files; dependency manifest verified.')
        print('Scope: listed public files and common credential patterns; no Git history or image-content audit.')
        return 0
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        # Subprocess stderr may contain private remote URLs; do not echo it.
        message = 'Git snapshot could not be read.' if isinstance(error, subprocess.CalledProcessError) else str(error)
        print('Public source check failed: ' + message, file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
