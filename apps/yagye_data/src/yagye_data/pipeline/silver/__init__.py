"""Silver ETL: Bronze Parquet → validated, typed, deduplicated Silver Parquet.

Entry point (called by yagye-silver CLI and scripts/run_silver_etl.py):

    from yagye_data.pipeline.silver import main
    main()
"""

import sys
import time
import uuid
from datetime import UTC, datetime, timedelta

import structlog

from yagye_data.config import settings
from yagye_data.pipeline.silver import merchants, payments, reconciliation, risk_flags, settlements
from yagye_data.shared.logging import configure_logging, get_logger

logger = get_logger(__name__)


def run(lookback_hours: int | None = None) -> None:
    run_id = str(uuid.uuid4())
    structlog.contextvars.bind_contextvars(run_id=run_id, etl="silver")

    hours = lookback_hours or settings.silver_etl_lookback_hours
    window_end = datetime.now(UTC)
    window_start = window_end - timedelta(hours=hours)

    t0 = time.monotonic()
    logger.info(
        "silver_etl.start",
        window_start=window_start.isoformat(),
        window_end=window_end.isoformat(),
        lookback_hours=hours,
    )

    # Determine all distinct calendar dates spanned by [window_start, window_end]
    # and run each Silver module for the full day partition (00:00:00Z to 24:00:00Z)
    # so writing dt=YYYY-MM-DD/part.parquet never wipes earlier hours of that day.
    dates: list[datetime] = []
    cur_date = window_start.replace(hour=0, minute=0, second=0, microsecond=0)
    end_date = window_end.replace(hour=0, minute=0, second=0, microsecond=0)
    while cur_date <= end_date:
        dates.append(cur_date)
        cur_date += timedelta(days=1)

    for day_start in dates:
        day_end = day_start + timedelta(days=1)
        for module in (payments, settlements, merchants, reconciliation, risk_flags):
            t_mod = time.monotonic()
            mod_name = module.__name__.split(".")[-1]
            try:
                module.run(day_start, day_end)
            except Exception as exc:
                if "No files found" in str(exc):
                    logger.info("silver_etl.module_skipped", module=mod_name, date=day_start.strftime("%Y-%m-%d"), reason="no_bronze_data")
                else:
                    logger.warning("silver_etl.module_error", module=mod_name, date=day_start.strftime("%Y-%m-%d"), error=str(exc))
            logger.info(
                "silver_etl.module_done",
                module=mod_name,
                date=day_start.strftime("%Y-%m-%d"),
                duration_s=round(time.monotonic() - t_mod, 2),
            )

    logger.info("silver_etl.done", duration_s=round(time.monotonic() - t0, 2))
    structlog.contextvars.unbind_contextvars("run_id", "etl")


def main() -> None:
    configure_logging(use_json=settings.use_json_logging)
    run()
    sys.exit(0)
