import json
import sys
import zipfile
from pathlib import Path
from xml.sax.saxutils import quoteattr

HERE = Path(__file__).resolve().parent
FILES = ("package.json", "extension.js", "language-rux.json", "language-rul.json")
TYPES = """<?xml version="1.0" encoding="utf-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">%s</Types>
"""
MANIFEST = """<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011">
<Metadata>
<Identity Language="en-US" Id={name} Version={version} Publisher={publisher}/>
<DisplayName>{title}</DisplayName>
<Description xml:space="preserve">{description}</Description>
<Properties><Property Id="Microsoft.VisualStudio.Code.Engine" Value={engine}/></Properties>
</Metadata>
<Installation><InstallationTarget Id="Microsoft.VisualStudio.Code"/></Installation>
<Dependencies/>
<Assets><Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true"/></Assets>
</PackageManifest>
"""


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: pack.py OUT.vsix")
    modules = HERE / "node_modules"
    if not modules.is_dir():
        sys.exit(f"pack.py: run npm ci --ignore-scripts in {HERE} first")
    package = json.loads((HERE / "package.json").read_text())
    files = [HERE / name for name in FILES] + sorted((HERE / "syntaxes").iterdir())
    files += sorted(p for p in modules.rglob("*") if p.is_file())
    kinds = sorted({p.suffix[1:] for p in files if p.suffix} | {"vsixmanifest"})
    bare = sorted({f"/extension/{p.relative_to(HERE).as_posix()}" for p in files if not p.suffix})
    types = "".join(f'<Default Extension={quoteattr("." + k)} ContentType="application/octet-stream"/>' for k in kinds)
    types += "".join(f'<Override PartName={quoteattr(p)} ContentType="application/octet-stream"/>' for p in bare)
    manifest = MANIFEST.format(
        name=quoteattr(package["name"]), version=quoteattr(package["version"]), publisher=quoteattr(package["publisher"]),
        title=package["displayName"], description=package["description"], engine=quoteattr(package["engines"]["vscode"]))
    with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as out:
        out.writestr("[Content_Types].xml", TYPES % types)
        out.writestr("extension.vsixmanifest", manifest)
        out.writestr("extension/server.json", json.dumps({"folder": str(HERE.parent / "lsp")}) + "\n")
        for path in files:
            out.write(path, f"extension/{path.relative_to(HERE).as_posix()}")


if __name__ == "__main__":
    main()
