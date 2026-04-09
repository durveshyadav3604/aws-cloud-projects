import boto3
import logging
import os
from datetime import datetime, timezone, timedelta

logger = logging.getLogger()
logger.setLevel(logging.INFO)

RETENTION_DAYS      = int(os.environ.get("RETENTION_DAYS", "30"))
DRY_RUN             = os.environ.get("DRY_RUN", "false").lower() == "true"
LOG_GROUP_PREFIX    = os.environ.get("LOG_GROUP_PREFIX", "")   # e.g. "/aws/lambda" — blank = all groups
DELETE_EMPTY_GROUPS = os.environ.get("DELETE_EMPTY_GROUPS", "true").lower() == "true"

logs_client = boto3.client("logs")


def lambda_handler(event, context):
    logger.info(
        "Starting log-cleanup | retention_days=%d dry_run=%s prefix='%s' delete_empty=%s",
        RETENTION_DAYS, DRY_RUN, LOG_GROUP_PREFIX, DELETE_EMPTY_GROUPS,
    )

    stats = {
        "groups_scanned":         0,
        "retention_set":          0,
        "log_streams_deleted":    0,
        "log_groups_deleted":     0,
        "errors":                 0,
    }

    cutoff_ms = int(
        (datetime.now(timezone.utc) - timedelta(days=RETENTION_DAYS)).timestamp() * 1000
    )

    paginator = logs_client.get_paginator("describe_log_groups")
    kwargs = {}
    if LOG_GROUP_PREFIX:
        kwargs["logGroupNamePrefix"] = LOG_GROUP_PREFIX

    for page in paginator.paginate(**kwargs):
        for group in page.get("logGroups", []):
            group_name = group["logGroupName"]
            stats["groups_scanned"] += 1

            # ── 1. Enforce retention policy ──────────────────────────────────
            current_retention = group.get("retentionInDays")
            if current_retention is None or current_retention > RETENTION_DAYS:
                logger.info("Setting retention %d days → %s", RETENTION_DAYS, group_name)
                if not DRY_RUN:
                    try:
                        logs_client.put_retention_policy(
                            logGroupName=group_name,
                            retentionInDays=RETENTION_DAYS,
                        )
                        stats["retention_set"] += 1
                    except Exception as e:
                        logger.error("put_retention_policy failed for %s: %s", group_name, e)
                        stats["errors"] += 1
                else:
                    stats["retention_set"] += 1

            # ── 2. Delete expired log streams ────────────────────────────────
            _delete_old_streams(group_name, cutoff_ms, stats)

            # ── 3. Delete empty log groups ───────────────────────────────────
            if DELETE_EMPTY_GROUPS:
                _maybe_delete_empty_group(group_name, stats)

    logger.info("Cleanup complete: %s", stats)
    return {"statusCode": 200, "body": stats}


def _delete_old_streams(group_name: str, cutoff_ms: int, stats: dict):
    """Delete log streams whose last event is older than cutoff_ms."""
    stream_paginator = logs_client.get_paginator("describe_log_streams")
    try:
        for page in stream_paginator.paginate(
            logGroupName=group_name,
            orderBy="LastEventTime",
            descending=False,
        ):
            for stream in page.get("logStreams", []):
                last_event = stream.get("lastEventTimestamp") or stream.get("creationTime", 0)
                if last_event < cutoff_ms:
                    stream_name = stream["logStreamName"]
                    logger.info("Deleting stream: %s / %s", group_name, stream_name)
                    if not DRY_RUN:
                        try:
                            logs_client.delete_log_stream(
                                logGroupName=group_name,
                                logStreamName=stream_name,
                            )
                            stats["log_streams_deleted"] += 1
                        except Exception as e:
                            logger.error("delete_log_stream failed %s/%s: %s", group_name, stream_name, e)
                            stats["errors"] += 1
                    else:
                        stats["log_streams_deleted"] += 1
                else:
                    # Streams are sorted oldest-first; once we hit a fresh one, stop
                    return
    except Exception as e:
        logger.error("describe_log_streams failed for %s: %s", group_name, e)
        stats["errors"] += 1


def _maybe_delete_empty_group(group_name: str, stats: dict):
    """Delete a log group that has no streams at all."""
    try:
        resp = logs_client.describe_log_streams(logGroupName=group_name, limit=1)
        if not resp.get("logStreams"):
            logger.info("Deleting empty log group: %s", group_name)
            if not DRY_RUN:
                try:
                    logs_client.delete_log_group(logGroupName=group_name)
                    stats["log_groups_deleted"] += 1
                except Exception as e:
                    logger.error("delete_log_group failed for %s: %s", group_name, e)
                    stats["errors"] += 1
            else:
                stats["log_groups_deleted"] += 1
    except Exception as e:
        logger.error("describe_log_streams (empty-check) failed for %s: %s", group_name, e)
        stats["errors"] += 1
