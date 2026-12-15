"""Process-local neural speech. Framed standard I/O only. No socket, HTTP, or text log."""
import os, sys, struct, json, re
from pathlib import Path
out=sys.stdout.buffer
sys.stdout=sys.stderr
os.environ.update(OMP_NUM_THREADS="3",OPENBLAS_NUM_THREADS="1",HF_HUB_OFFLINE="1")
import numpy as np
import onnxruntime as ort
from kokoro_onnx import Kokoro
from kokoro_onnx.tokenizer import Tokenizer
from phonemizer.backend import EspeakBackend
ROOT=Path.home()/"Library/Application Support/JarvisVoice/Neural-v1"
choices={"kokoro":["bm_george","bm_fable","bm_daniel","bm_lewis","bf_isabella"],
         "paradee":["bm_fable","bf_isabella"]}
# Convert British eSpeak diphthongs and affricates to the token alphabet
# used in Paradee training. See the Paradee web phonemization reference.
def british(ipa):
    mappings={"eə":"ɛː","əʊ":"Q","aʊ":"W","aɪ":"I","ɔɪ":"Y","eɪ":"A","tʃ":"ʧ",
              "dʒ":"ʤ","iə":"ɪə","ɚ":"əɹ","e":"A","r":"ɹ","ɾ":"T","ʔ":"t","x":"k","o":"ɔ","̃":""}
    ipa=re.sub("|".join(map(re.escape,mappings)),lambda m:mappings[m[0]],ipa)
    ipa=re.sub(r"(\S)̩",r"ᵊ\1",ipa)
    ipa=re.sub(r"əl(?=\W|$)","ᵊl",ipa)
    return re.sub(r"ɐ(?!n?\b)","ə",ipa)
class Model:
    def __init__(self,key):
        self.key=key
        root=ROOT/key
        if key=="kokoro":
            self.tts=Kokoro(str(root/"kokoro-v1.0.onnx"),str(root/"voices-v1.0.bin"))
            if not set(choices[key]).issubset(self.tts.voices.files):
                raise ValueError("Unexpected Kokoro voice pack")
        elif key=="paradee":
            meta=json.loads((root/"config.json").read_text())
            tok=json.loads((root/"tokenizer.json").read_text())
            self.vocab=tok.get("model",{}).get("vocab") or meta.get("vocab")
            if not isinstance(self.vocab,dict):
                raise ValueError("Missing phoneme dictionary")
            voices=meta.get("voices") or ["af_heart","bf_isabella","am_puck","bm_fable"]
            if isinstance(voices,dict):
                indices={k:v if isinstance(v,int) else i for i,(k,v) in enumerate(voices.items())}
            else:
                indices={k if isinstance(k,str) else k.get("name",k.get("id")):i for i,k in enumerate(voices)}
            self.idx={"bm_fable":indices.get("bm_fable",3),"bf_isabella":indices.get("bf_isabella",1)}
            # Tokenizer configures the bundled eSpeak library and voice data.
            self.tokenizer=Tokenizer()
            self.g2p=EspeakBackend(language="en-gb",preserve_punctuation=True,with_stress=True,language_switch="remove-flags")
            opt=ort.SessionOptions()
            opt.intra_op_num_threads=2
            opt.inter_op_num_threads=1
            opt.add_session_config_entry("session.intra_op.allow_spinning","0")
            self.session=ort.InferenceSession(str(root/"paradee_int8.onnx"),sess_options=opt,providers=["CPUExecutionProvider"])
            if {i.name for i in self.session.get_inputs()}!={"input_ids","speed","voice"}:
                raise ValueError("Unknown Paradee model format")
        else:
            raise ValueError("Unknown engine")
    def create(self,text,voice,speed):
        if voice not in choices[self.key] or not 0.6<=speed<=1.6 or not text.strip():
            raise ValueError("Invalid settings")
        if self.key=="kokoro":
            return self.tts.create(text,voice=voice,speed=speed,lang="en-gb")
        phones=british(self.g2p.phonemize([text],strip=True)[0])
        ids=[int(self.vocab[c]) for c in phones if c in self.vocab]
        if not ids:
            raise ValueError("No words")
        if len(ids)>510:
            cut=text.rfind(" ",0,len(text)//2+1)
            if cut<1: cut=len(text)//2
            if cut<=0: raise ValueError("Phrase too long")
            return np.concatenate([self.create(piece,voice,speed)[0] for piece in (text[:cut],text[cut:])]),24000
        feeds={"input_ids":np.asarray([[0,*ids,0]],dtype=np.int64),"voice":np.asarray([self.idx[voice]],dtype=np.int64),
               "speed":np.asarray([speed],dtype=np.float32)}
        return self.session.run(None,feeds)[0].reshape(-1),24000
if len(sys.argv)==3 and sys.argv[1]=="--load":
    Model(sys.argv[2])
    raise SystemExit(0)
active=None
for line in sys.stdin.buffer:
    try:
        req=json.loads(line)
        engine,voice=req["voice"].split(":",1)
        if engine not in choices: raise ValueError()
        if active is None or active.key!=engine:
            active=None
            active=Model(engine)
        result,rate=active.create(req["text"],voice,float(req["speed"]))
        a=np.asarray(result,dtype="<f4").reshape(-1)
        if not 200<a.size<=24000*120 or not np.isfinite(a).all() or np.max(np.abs(a))<1e-5:
            raise ValueError()
        payload=a.tobytes()
        out.write(struct.pack("<II",len(payload),int(rate)))
        out.write(payload)
    except Exception:
        out.write(bytes(8))
    out.flush()
