# Test image: a booted iOS simulator in a Lambda MicroVM memory snapshot (docs/implementation-notes.md, "AWS Lambda
# MicroVMs"). Create it with the X86_64 architecture, additionalOsCapabilities ["ALL"], hooks on port 8080 and the
# ready hook enabled. TEST ONLY: agent.py runs any command sent to it.
FROM public.ecr.aws/ubuntu/ubuntu:24.04
RUN apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3 curl ca-certificates zstd iproute2 fuse3 mesa-vulkan-drivers util-linux procps >/dev/null && rm -rf /var/lib/apt/lists/*
COPY agent.py start.sh lockcache.py openapp.sh /
ENV READY_FILE=/booted
CMD ["bash", "/start.sh"]
