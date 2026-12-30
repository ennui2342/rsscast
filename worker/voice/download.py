from huggingface_hub import hf_hub_download

for name in ["config.json", "kokoro-v1_0.pth", *(f"voices/{v}.pt" for v in open("voices.txt").read().split())]:
    hf_hub_download("hexgrad/Kokoro-82M", name, revision="f3ff3571791e39611d31c381e3a41a3af07b4987", local_dir="/voice/model")
