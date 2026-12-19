"""Collect matching media sources and Homebrew build recipes for a binary release."""
import concurrent.futures
import hashlib
from pathlib import Path
import re
import shutil
import subprocess as sp
import tarfile

root = Path(".build/media-sources")
root.mkdir(parents=True, exist_ok=True)
parts = Path("dist/Drop.app/Contents/Resources/Media/components.txt").read_text().splitlines()
kegs = sorted({Path(item).parents[1] for item in parts})

def fetch(keg):
    formula = next((keg / ".brew").glob("*.rb"))
    package = formula.stem
    recipe = formula.read_text()
    url = re.search(r'^  url "([^"]+)"', recipe, re.M)[1]
    if not url.startswith("https://"):
        raise ValueError(url)
    destination = root / (package + "-" + keg.name)
    destination.mkdir(exist_ok=True)
    shutil.copy2(formula,destination / formula.name)
    if url.endswith(".git"):
        commit = re.search(r'revision: "([a-f0-9]{40})"',recipe)[1]
        repo = Path(".build") / (package + "-src")
        if not repo.exists():
            sp.run(["git","clone","--no-checkout",url,repo],check=True)
        if sp.run(["git","-C",repo,"cat-file","-e",commit]).returncode:
            sp.run(["git","-C",repo,"fetch","origin",commit],check=True)
        archive = destination / (package+".tar.gz")
        sp.run(["git","-C",repo,"archive","--format=tar.gz","-o",
                archive.resolve(),commit],check=True)
    else:
        digest = re.search(r'^  sha256 "([a-f0-9]{64})"', recipe, re.M)[1]
        archive = destination / url.split("/")[-1]
        if not archive.exists() or hashlib.sha256(archive.read_bytes()).hexdigest() != digest:
            sp.run(["curl","--retry","2","-fsSL","--proto","=https",url,"-o",archive],check=True)
        if hashlib.sha256(archive.read_bytes()).hexdigest()!=digest:
            raise ValueError("Source checksum mismatch for "+package)
    print(package,"ready",flush=True)
    return (archive, destination / formula.name)

with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
    sources=list(pool.map(fetch,kegs))
brew_prefix=sp.check_output(["brew","--repository"],text=True).strip()
def anonymous(info):
    info.uid = info.gid = 0
    info.uname = info.gname = ""
    info.pax_headers.clear()
    return info

with tarfile.open("dist/Media-Sources.tar.gz","w:gz",compresslevel=1) as tar:
    for archive, recipe in sources:
        for file in (archive, recipe):
            tar.add(file, arcname=str(file.relative_to(root)), filter=anonymous)
    tar.add(Path(brew_prefix)/"LICENSE.txt",arcname="Homebrew-LICENSE.txt",filter=anonymous)
    tar.add("Scripts/embed.py",arcname="embed.py",filter=anonymous)
    tar.add("THIRD_PARTY.md",arcname="THIRD_PARTY.md",filter=anonymous)
