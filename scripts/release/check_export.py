"""Check the local IPA container before extraction; never upload or log private data."""
import argparse
from pathlib import Path
import stat
import zipfile

APP = "Payload/AITrainer.app"
REQUIRED = {f"{APP}/{name}" for name in (
    "Info.plist", "AITrainer", "Assets.car", "embedded.mobileprovision", "_CodeSignature/CodeResources"
)}
MAX_UNPACKED = 512 * 1024 * 1024


def verify_ipa(directory: Path) -> Path:
    ipas = list(directory.glob("*.ipa"))
    if len(ipas) != 1 or not ipas[0].is_file() or ipas[0].is_symlink():
        raise ValueError("Expected exactly one local IPA")
    ipa = ipas[0]
    with zipfile.ZipFile(ipa) as archive:
        names = set()
        files = set()
        total = 0
        for entry in archive.infolist():
            name = entry.filename.rstrip("/")
            parts = name.split("/")
            mode = stat.S_IFMT(entry.external_attr >> 16)
            if (not name or any(part in ("", ".", "..") for part in parts)
                    or "\\" in name or ":" in name or "\x00" in name
                    or mode not in (0, stat.S_IFREG, stat.S_IFDIR)
                    or entry.flag_bits & 1 or name.casefold() in names):
                raise ValueError("Unsafe IPA entry")
            names.add(name.casefold())
            if parts[0] == "Payload" and len(parts) >= 2 and parts[1] != "AITrainer.app":
                raise ValueError("Unexpected payload")
            if not entry.is_dir():
                files.add(name)
                total += entry.file_size
            if total > MAX_UNPACKED or len(names) > 10000:
                raise ValueError("IPA exceeds the validation bounds")
        if not REQUIRED.issubset(files) or archive.testzip() is not None:
            raise ValueError("Missing or corrupt IPA content")
    return ipa


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    try:
        print(verify_ipa(args.directory))
    except (OSError, ValueError, zipfile.BadZipFile, NotImplementedError, RuntimeError):
        parser.exit(1, "Local IPA container validation failed.\n")


if __name__ == "__main__":
    main()
