FROM python:3.11-slim
WORKDIR /app
RUN apt-get update && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -m app
COPY pyproject.toml README.md ./
COPY src ./src
RUN pip install --no-cache-dir .
USER app
ENV DBAGENT_DB=/home/app/data/retail.db
RUN python -m dbagent.cli demo
CMD ["python", "-m", "dbagent.server"]
