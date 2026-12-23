ARG SUITE=bookworm
FROM debian:${SUITE}-slim
ARG SUITE
RUN if [ "$SUITE" = bookworm ]; then compiler=ghc=9.0.2-4; else compiler=ghc; fi \
    && apt-get update && apt-get install -y --no-install-recommends \
    "$compiler" libghc-aeson-dev libghc-megaparsec-dev \
    libghc-prettyprinter-dev libghc-quickcheck2-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /work
ENV LANG=C.UTF-8 HOME=/tmp

RUN apt-get update && apt-get install -y --no-install-recommends graphviz fonts-dejavu-core \
    && rm -rf /var/lib/apt/lists/*
