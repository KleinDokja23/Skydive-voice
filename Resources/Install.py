"""User-initiated local setup. Receives an engine name only, never reply text."""
import sys, os, json, subprocess, shutil, hashlib, tempfile, fcntl
from pathlib import Path
root = Path.home() / "Library/Application Support/JarvisVoice/Neural-v1"
engine = sys.argv[1]
if engine not in ("paradee","kokoro"):
    raise SystemExit("Unknown model")
os.umask(0o077)
root.mkdir(parents=True, exist_ok=True)
lock = open(root / "setup.lock", "a+")
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    raise SystemExit("Setup already in progress. Try again later.")
env = {k:v for k,v in os.environ.items() if k in ("HOME","TMPDIR","USER","LANG","HTTPS_PROXY","HTTP_PROXY","NO_PROXY")}
env.update(PATH="/usr/bin:/bin:/usr/sbin:/sbin",UV_PYTHON_INSTALL_DIR=str(root/"python"),UV_PYTHON_BIN_DIR=str(root/"bin"),
           UV_NO_CONFIG="1",UV_NO_PROGRESS="1",UV_CACHE_DIR=str(root/"cache"),UV_NATIVE_TLS="true",UV_LINK_MODE="copy")
venv = root/"runtime"
py = venv/"bin/python"
uv = root/"tools/bin/uv"
stage = "Starting setup"
def status(s):
    global stage
    stage=s
    print(s,flush=True)
def run(*args, timeout=600):
    subprocess.run([str(x) for x in args],env=env,cwd=root,timeout=timeout,stdout=sys.stderr,check=True)
def download(url,dst,minimum,sha=None):
    tmp=dst.with_suffix(dst.suffix+".part")
    run("/usr/bin/curl","--proto","=https","--proto-redir","=https","-fsSL","--retry","2","--connect-timeout","20","--max-time","840","-o",tmp,url,timeout=2680)
    if tmp.stat().st_size<minimum:
        raise ValueError("Incomplete model file")
    if sha and sha.startswith("sha256:"):
        h=hashlib.sha256()
        with open(tmp,"rb") as f:
            for chunk in iter(lambda:f.read(1024*1024),b""):
                h.update(chunk)
        if h.hexdigest()!=sha[7:]:
            tmp.unlink()
            raise ValueError("Model checksum failure")
    tmp.replace(dst)
try:
    if not py.is_file() or not (root/"runtime-ready").exists():
        if not uv.is_file():
            status("Getting uv from PyPI")
            run(sys.executable,"-I","-m","pip","--isolated","--disable-pip-version-check","install",
                "--target",root/"tools","--upgrade","--no-user","--only-binary=:all:","--no-deps","uv==0.11.6")
        status("Installing private Python 3.12")
        if not py.exists():
            run(uv,"venv","--managed-python","--python","3.12",venv)
        status("Installing the local speech engine")
        run(uv,"pip","install","--python",py,"kokoro-onnx==0.6.1","numpy>=1.26,<3")
        run(py,"-I","-c","import numpy, onnxruntime, kokoro_onnx, espeakng_loader, phonemizer")
        (root/"runtime-ready").write_text("0.6.1")
        shutil.rmtree(root/"cache",ignore_errors=True)
    dest=root/engine
    dest.mkdir(exist_ok=True)
    if engine=="kokoro":
        status("Getting Kokoro model details")
        repo="thewh1teagle/kokoro-onnx"
        release="model-files-v1.1"
        base="https://github.com/"+repo+"/releases/download/"+release+"/"
        hashes={}
        try:
            meta=root/"release.json"
            download("https://api.github.com/repos/"+repo+"/releases/tags/"+release,meta,50)
            hashes={item["name"]:item.get("digest") for item in json.loads(meta.read_text())["assets"]}
        except (OSError,subprocess.SubprocessError,ValueError,KeyError):
            pass
        for name, minimum, label in [("kokoro-v1.0.onnx",300000000,"Kokoro · 326 MB"),("voices-v1.0.bin",24000000,"Kokoro voices · 28 MB")]:
            status("Downloading "+label)
            download(base+name,dest/name,minimum,hashes.get(name))
    else:
        status("Downloading Paradee · 8.5 MB")
        base="https://huggingface.co/sahilmahendrakar/Paradee-8M-v1.3/resolve/main/"
        download(base+"onnx/paradee_int8.onnx",dest/"paradee_int8.onnx",7800000)
        download(base+"config.json",dest/"config.json",128)
        download(base+"tokenizer.json",dest/"tokenizer.json",128)
    status("Loading "+engine.title())
    run(py,"-I",Path(__file__).with_name("Speak.py"),"--load",engine,timeout=150)
    (dest/"installed").write_text("1")
    status("Ready")
except Exception as error:
    print(type(error).__name__,str(error),file=sys.stderr)
    print("Failed · "+stage,flush=True)
    sys.exit(1)
