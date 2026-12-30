"""Text in, sound out: POST /speak {"voice", "text"} returns 16-bit mono samples at 24 kHz.
The model runs in a process of its own; more than one is only worth it with memory to spare."""
import json
import os
from concurrent.futures import ProcessPoolExecutor
from concurrent.futures.process import BrokenProcessPool
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PROCESSES = int(os.environ.get("VOICE_PROCESSES", "1"))
THREADS = int(os.environ.get("VOICE_THREADS", "8"))
MODEL = "/voice/model"
VOICES = open("/voice/voices.txt").read().split()
pipelines = {}


def start():
    import torch
    from kokoro import KModel, KPipeline
    torch.set_num_threads(THREADS)
    model = KModel(repo_id="hexgrad/Kokoro-82M", config=f"{MODEL}/config.json", model=f"{MODEL}/kokoro-v1_0.pth").eval()
    # British and American voices each need their own pronunciation.
    for lang in "ab":
        pipelines[lang] = KPipeline(lang_code=lang, repo_id="hexgrad/Kokoro-82M", model=model)


def speak(voice, text):
    import numpy as np
    parts = [r.audio.numpy() for r in pipelines[voice[0]](text, voice=f"{MODEL}/voices/{voice}.pt") if r.audio is not None]
    if not parts:
        return b""
    return (np.clip(np.concatenate(parts), -1, 1) * 32767).astype("<i2").tobytes()


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        try:
            ask = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            voice, text = ask["voice"], ask["text"]
            if self.path != "/speak" or voice not in VOICES or not isinstance(text, str):
                return self.answer(400, b"unknown path or voice")
        except (ValueError, KeyError, TypeError):
            return self.answer(400, b"not understood")
        try:
            self.answer(200, pool.submit(speak, voice, text).result())
        except BrokenProcessPool:
            os._exit(1)  # out of memory, most likely; the container is restarted
        except Exception as e:
            self.answer(500, type(e).__name__.encode())

    def answer(self, status, body):
        self.send_response(status)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):  # the text is nobody else's business
        pass


if __name__ == "__main__":
    pool = ProcessPoolExecutor(PROCESSES, initializer=start)
    ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
