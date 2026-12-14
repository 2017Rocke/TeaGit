"""Check the exact locally produced macOS app ZIP; never print matched values."""
from pathlib import Path
import stat
import sys
import zipfile

from prepare_public import CHECKS, ROOT, git


def inspect_zip(path):
    prefix = 'TeaGit.app/Contents/'
    resources = git('ls-files', '-z', 'Resources').decode().strip('\0').split('\0')
    expected = {prefix + name: ROOT / name for name in ['Info.plist', *resources]}
    expected.update({prefix + name: None for name in ['MacOS/TeaGit', '_CodeSignature/CodeResources']})
    seen = set()
    findings = []
    with zipfile.ZipFile(path) as archive:
        if archive.comment:
            findings.append('Unexpected ZIP comment')
        for item in archive.infolist():
            name = item.filename
            if item.extra or item.comment:
                findings.append('Unexpected ZIP metadata (use zip -X)')
            if item.is_dir() and any(p.startswith(name) for p in expected):
                continue
            if name not in expected or name in seen or not stat.S_ISREG(item.external_attr >> 16):
                findings.append('Unexpected entry, duplicate, or non-regular file')
                continue
            seen.add(name)
            data = archive.read(item)
            if expected[name] and data != expected[name].read_bytes():
                findings.append(f'{name}: differs from source')
            # Latin-1 preserves ASCII byte strings anywhere inside a Mach-O file.
            text = data.decode('latin1')
            for label, pattern in CHECKS:
                if pattern.search(text):
                    findings.append(f'{name}: {label}')
    return findings + [f'{p}: missing' for p in sorted(expected.keys() - seen)]


if __name__ == '__main__':
    issues = inspect_zip(Path(sys.argv[1]))
    if issues:
        sys.exit('\n'.join(issues))
    print('App ZIP passed: expected files, resource contents and common sensitive strings.')
