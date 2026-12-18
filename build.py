"""Validate the release manifest and build a reproducible, installable SWMG ZIP."""
from pathlib import Path, PurePosixPath
import hashlib
import re
import zipfile

ROOT = Path(__file__).resolve().parent
ADDON_NAME = "SWMG"
DOCUMENTS = {
    "README.md": "SWMG/README.md",
    "LICENSE.txt": "SWMG/LICENSE.txt",
    "CHANGELOG.md": "SWMG/CHANGELOG.md",
    "SWMG/Fonts/OFL.txt": "SWMG/Fonts/OFL.txt",
    "SWMG/COPYING-RECIPES.txt": "SWMG/COPYING-RECIPES.txt",
    "SWMG/THIRD-PARTY-NOTICES.txt": "SWMG/THIRD-PARTY-NOTICES.txt",
}


def release_files(root=ROOT):
    """Return the TOC version and explicit archive members; never glob private files."""
    root = Path(root).resolve()
    addon = root / ADDON_NAME
    toc = addon / "SWMG.toc"
    metadata, modules = {}, []
    for raw in toc.read_text(encoding="utf-8-sig").splitlines():
        line = raw.strip()
        if line.startswith("## ") and ":" in line:
            key, value = line[3:].split(":", 1)
            if key in metadata:
                raise ValueError(f"Duplicate TOC metadata: {key}")
            metadata[key] = value.strip()
        elif line and not line.startswith("#"):
            path = PurePosixPath(line.replace("\\", "/"))
            if path.is_absolute() or ".." in path.parts or ":" in line or path.suffix != ".lua":
                raise ValueError(f"Unsafe or unsupported TOC path: {line}")
            modules.append(path.as_posix())
    version = metadata.get("Version", "")
    if not re.fullmatch(r"\d+\.\d+\.\d+(?:-(?:alpha|beta|rc)\d*)?", version):
        raise ValueError("TOC needs a release version, optionally suffixed -alpha/-beta/-rc")
    for key, expected in (
        ("Title", "Shadow Wizard Money Gang"),
        ("Interface", "16001"),
        ("X-License", "GPL-3.0-or-later"),
        ("SavedVariables", "ForeverDisenchantDB"),
    ):
        if metadata.get(key) != expected:
            raise ValueError(f"Unexpected {key}: {metadata.get(key)}")
    if not metadata.get("Author") or metadata["Author"] == "Custom addon":
        raise ValueError("Set the public addon author")
    if "OneForAll" in metadata.get("OptionalDeps", ""):
        raise ValueError("Bundled catalogues must not require OneForAll")
    if not modules or modules[-1] != "Main.lua":
        raise ValueError("Main.lua must load last")
    if len({name.casefold() for name in modules}) != len(modules):
        raise ValueError("Duplicate TOC module")
    actual = {p.relative_to(addon).as_posix() for p in addon.rglob("*.lua")}
    if actual != set(modules):
        raise ValueError(f"TOC/source mismatch: missing={set(modules)-actual}, unlisted={actual-set(modules)}")
    if ("Persistence.lua" not in modules or "PriceStorage.lua" not in modules
            or modules.index("PriceStorage.lua") < modules.index("Persistence.lua")):
        raise ValueError("Load Persistence.lua before PriceStorage.lua to support existing saves")
    paths = {f"SWMG/{name}": addon / name for name in modules}
    paths["SWMG/SWMG.toc"] = toc
    font = addon / "Fonts/BarlowSemiCondensed-SemiBold.ttf"
    paths[font.relative_to(root).as_posix()] = font
    chest = addon / "Art/FarmChest.tga"
    paths[chest.relative_to(root).as_posix()] = chest
    paths.update({target: root / source for source, target in DOCUMENTS.items()})
    changelog = (root / "CHANGELOG.md").read_text(encoding="utf-8")
    first = re.search(r"^#{1,2}[ \t]+(\d+\.\d+\.\d+\S*)[ \t]*$", changelog, re.MULTILINE)
    if not first or first.group(1) != version:
        raise ValueError("CHANGELOG.md must start with the current TOC version")
    files = {}
    for target, path in sorted(paths.items()):
        if path.is_symlink() or not path.resolve().is_relative_to(root) or not path.is_file():
            raise ValueError(f"Missing or unsafe release file: {path}")
        data = path.read_bytes()
        if path.suffix == ".lua" and (b"Installation-specific, one-time repair" in data
                                     or b"private-save-snapshots" in data):
            raise ValueError(f"Private repair code in release file: {path.name}")
        if path.suffix == ".lua" and data.startswith(b"\xef\xbb\xbf"):
            raise ValueError(f"Lua file has a BOM: {path.name}")
        if path == font:
            if not data.startswith(b"\x00\x01\x00\x00"):
                raise ValueError(f"Invalid TrueType font: {path.name}")
        elif path == chest:
            # The client's uncompressed 64x64 BGRA texture, including eight alpha bits.
            if (data[1:3] != bytes([0, 2]) or data[12:17] != bytes([64, 0, 64, 0, 32])
                    or len(data) < 18 + 64 * 64 * 4 or data[17] & 15 != 8):
                raise ValueError(f"Invalid chest texture: {path.name}")
        else:
            data.decode("utf-8")
        files[target] = data
    return version, files


def build(root=ROOT):
    root = Path(root).resolve()
    version, files = release_files(root)
    output = root / "dist" / f"SWMG-{version}.zip"
    output.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in files.items():
            info = zipfile.ZipInfo(name, date_time=(2020, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data, compresslevel=9)
    with zipfile.ZipFile(output) as archive:
        if archive.testzip() is not None or set(archive.namelist()) != set(files):
            raise ValueError("Release archive failed verification")
        for name, data in files.items():
            if archive.read(name) != data:
                raise ValueError(f"Release content mismatch: {name}")
    digest = hashlib.sha256(output.read_bytes()).hexdigest()
    (output.parent / "SHA256SUMS.txt").write_text(f"{digest}  {output.name}\n", encoding="utf-8")
    print(f"Built and verified: {output} ({output.stat().st_size:,} bytes; {len(files)} files)")
    print(f"SHA256: {digest}")
    return output


if __name__ == "__main__":
    build()
