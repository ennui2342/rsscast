# syntax=docker/dockerfile:1
# Kokoro, with its model and voices built in, so that it needs no internet when it runs.
FROM docker.io/library/python:3.11-slim

RUN apt-get update -qq && \
    apt-get upgrade -y --no-install-recommends && \
    apt-get install --no-install-recommends -y espeak-ng && \
    rm -rf /var/lib/apt/lists /var/cache/apt/archives

WORKDIR /voice
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt && \
    pip install --no-cache-dir https://github.com/explosion/spacy-models/releases/download/en_core_web_sm-3.8.0/en_core_web_sm-3.8.0-py3-none-any.whl

# The model at a fixed revision (Apache 2.0).
COPY download.py voices.txt ./
RUN python download.py

COPY server.py ./
RUN useradd --system --uid 1000 --create-home speaker
USER 1000
ENV HF_HUB_OFFLINE=1 PYTHONUNBUFFERED=1 PYTHONWARNINGS=ignore MALLOC_ARENA_MAX=2
EXPOSE 8000
CMD ["python", "server.py"]
