# Technical Stack – Alignment with `idhub`

| Layer | Package (as in `idhub/environment.yml`) | Version | Role | Reason for inclusion |
|-------|----------------------------------------|---------|------|----------------------|
| Python runtime | `python` | `3.11` | Core language | Matches the hub’s interpreter, guaranteeing compatibility with existing CI pipelines. |
| Web framework | `fastapi` | `0.104.1` | HTTP API server | Asynchronous, OpenAPI auto‑generation, already used by other IBDGC services. |
| ASGI server | `uvicorn[standard]` | `0.24.0` | Serves FastAPI | Production‑grade server with HTTP/2 and WebSocket support. |
| Data validation | `pydantic` | `2.5.0` | Typed request/response models | Provides runtime type checking and JSON schema generation; FastAPI depends on it. |
| Settings management | `pydantic-settings` | `2.1.0` | Loads `.env` configuration files | Centralised config for DB URL, AWS credentials, etc. |
| PostgreSQL driver | `psycopg2-binary` | `2.9.9` | Low‑level DB connectivity | Direct driver used by Alembic/SQLAlchemy and by the ingestion script. |
| ORM / Migrations (extra) | **SQLAlchemy 2.0** (not listed in the env but compatible) | `2.0.x` | Declarative models & migrations (via Alembic) | Enables version‑controlled schema evolution; used by many FastAPI services. |
| Migration tool | **Alembic** (compatible with SQLAlchemy) | `1.13.x` | Schema versioning | Keeps database changes reproducible and auditable. |
| Data processing | `pandas` | `2.1.4` | CSV / tabular manipulation | Already present in the repo and used for staging imports. |
| AWS integration (optional) | `boto3` | `1.34.0` | S3 access for raw data files | Allows `file_reference.uri` to point at S3 objects. |
| Configuration files | `python-dotenv` | `1.0.0` | Loads environment variables from `.env` | Simplifies local development and CI configuration. |
| Testing stack | `pytest`, `pytest‑cov`, `pytest‑mock`, `pytest‑asyncio`, `httpx`, `moto[s3]` | see `environment.yml` | Unit / integration tests | Mirrors the testing setup of the hub, enabling shared CI pipelines. |

**Optional quality tools** (commented out in the original env): `black`, `ruff`, `isort`, `mypy`.  They can be enabled later without impacting runtime.

---
The stack therefore:
* **Re‑uses** every core dependency already present in `idhub`.
* **Adds** SQLAlchemy/Alembic for schema management (a thin, well‑supported layer on top of `psycopg2`).
* **Keeps** the ingestion pipeline pure‑Python with pandas, allowing the same developers to run quick exploratory notebooks.
* **Supports** future extensions like S3‑backed file storage, audit logging, and CI testing.
