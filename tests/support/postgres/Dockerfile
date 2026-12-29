# TEST ONLY. A throwaway Postgres with pgTAP. It has no password, so it must only ever listen on this computer.
FROM postgres:16
RUN apt-get update && apt-get install -y --no-install-recommends postgresql-16-pgtap && rm -rf /var/lib/apt/lists/*
