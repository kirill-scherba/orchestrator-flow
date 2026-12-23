FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
    ghc=9.0.2-4 libghc-aeson-dev libghc-megaparsec-dev \
    libghc-prettyprinter-dev libghc-quickcheck2-dev \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /work
ENV LANG=C.UTF-8 HOME=/tmp

RUN apt-get update && apt-get install -y --no-install-recommends graphviz fonts-dejavu-core \
    && rm -rf /var/lib/apt/lists/*
