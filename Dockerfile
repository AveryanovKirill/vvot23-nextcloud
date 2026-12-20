FROM python:3.12-slim-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends openssh-client dnsutils ca-certificates && rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir 'ansible>=11,<12'
WORKDIR /work
CMD ["ansible-playbook","--version"]
