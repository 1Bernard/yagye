"""Structured logging via structlog — mirrors yagye_data and yagye_core conventions."""

import logging
import os
import socket

import structlog


def configure_logging(use_json: bool = False) -> None:
    shared_processors: list[structlog.types.Processor] = [
        structlog.contextvars.merge_contextvars,
        structlog.stdlib.add_logger_name,
        structlog.stdlib.add_log_level,
        structlog.processors.TimeStamper(fmt="iso", utc=True),
        structlog.processors.StackInfoRenderer(),
    ]

    # foreign_pre_chain: applied to stdlib/uvicorn/openlit log records before the
    # final renderer. Must NOT include the final renderer itself.
    foreign_pre_chain: list[structlog.types.Processor] = [
        *shared_processors,
        structlog.processors.format_exc_info,
    ]

    if use_json:
        final_renderer: structlog.types.Processor = structlog.processors.JSONRenderer()
    else:
        final_renderer = structlog.dev.ConsoleRenderer(colors=True)

    # ProcessorFormatter.wrap_for_formatter must be the last step in structlog's
    # own chain so that the final rendering happens exactly once inside
    # ProcessorFormatter — not once in structlog and again in the formatter.
    formatter = structlog.stdlib.ProcessorFormatter(
        processor=final_renderer,
        foreign_pre_chain=foreign_pre_chain,
    )
    handler = logging.StreamHandler()
    handler.setFormatter(formatter)

    root_logger = logging.getLogger()
    root_logger.handlers = [handler]
    root_logger.setLevel(logging.INFO)

    structlog.configure(
        processors=[
            *shared_processors,
            structlog.stdlib.ProcessorFormatter.wrap_for_formatter,
        ],
        wrapper_class=structlog.make_filtering_bound_logger(logging.INFO),
        context_class=dict,
        logger_factory=structlog.stdlib.LoggerFactory(),
        cache_logger_on_first_use=True,
    )

    # Static fields on every log line — Loki queries: {service="yagye_scoring"}
    structlog.contextvars.bind_contextvars(
        service="yagye_scoring",
        environment=os.getenv("APP_ENV", "dev"),
        release=os.getenv("RELEASE_SHA", "local"),
        host=socket.gethostname(),
    )


def get_logger(name: str) -> structlog.stdlib.BoundLogger:
    return structlog.get_logger(name)
