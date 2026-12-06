"""DuckDB connection factory.

DuckDB connections are NOT thread-safe — each thread/process must create its
own connection. This module provides a factory rather than a singleton.

For S3 reads/writes DuckDB uses its httpfs extension, which is configured here
to point at Floci when s3_endpoint_url is set, or real AWS otherwise.
"""

import duckdb

from yagye_data.config import settings


def _duckdb_literal(val: str) -> str:
    """Escape a string for safe interpolation into a DuckDB SET statement.

    DuckDB SET does not support parameterised values, so we escape single-quotes
    (SQL-standard doubling) and strip newlines. Values come from application
    config (env vars), not user input, so the attack surface is minimal.
    """
    return val.replace("'", "''").replace("\n", "").replace("\r", "")


def get_connection() -> duckdb.DuckDBPyConnection:
    """Return a new in-memory DuckDB connection pre-configured for S3/Floci."""
    con = duckdb.connect()
    # Set a writable home dir before installing extensions — avoids
    # "Can't find the home directory" errors in containers without /home/<user>.
    con.execute("SET home_directory='/tmp';")
    con.execute("INSTALL httpfs; LOAD httpfs;")
    con.execute("INSTALL parquet; LOAD parquet;")

    if settings.s3_endpoint_url:
        # Strip http(s):// prefix — DuckDB wants the host:port form
        endpoint = _duckdb_literal(
            settings.s3_endpoint_url.removeprefix("https://").removeprefix("http://")
        )
        key_id = _duckdb_literal(settings.s3_access_key_id)
        secret = _duckdb_literal(settings.s3_secret_access_key)
        region = _duckdb_literal(settings.s3_region)
        con.execute(f"""
            SET s3_endpoint          = '{endpoint}';
            SET s3_access_key_id     = '{key_id}';
            SET s3_secret_access_key = '{secret}';
            SET s3_region            = '{region}';
            SET s3_url_style         = 'path';
            SET s3_use_ssl           = false;
        """)
    else:
        # Real AWS — rely on instance profile or env credentials
        con.execute(f"SET s3_region = '{_duckdb_literal(settings.s3_region)}';")

    return con


def read_parquet(con: duckdb.DuckDBPyConnection, s3_glob: str) -> duckdb.DuckDBPyRelation:
    """Read Parquet file(s) via a glob path, e.g. s3://bucket/prefix/*.parquet."""
    return con.read_parquet(s3_glob)
