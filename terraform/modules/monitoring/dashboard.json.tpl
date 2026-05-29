{
  "widgets": [
    {
      "type": "text", "x": 0, "y": 0, "width": 24, "height": 1,
      "properties": { "markdown": "# DR Health Monitor — ${primary_region} (primary) · ${secondary_region} (secondary)" }
    },
    {
      "type": "metric", "x": 0, "y": 1, "width": 12, "height": 6,
      "properties": {
        "title": "Tier 0 — Global Accelerator endpoint health",
        "region": "${primary_region}", "view": "timeSeries", "stat": "Maximum", "period": 60,
        "metrics": [
          [ { "expression": "SEARCH('{AWS/GlobalAccelerator,Accelerator,EndpointGroup} MetricName=\"HealthyHostCount\"', 'Maximum', 60)", "id": "ga_health" } ]
        ],
        "annotations": { "horizontal": [{ "label": "1 endpoint", "value": 1 }] }
      }
    },
    {
      "type": "metric", "x": 12, "y": 1, "width": 12, "height": 6,
      "properties": {
        "title": "Tier 0/1 — Aurora Global DB replication lag",
        "region": "${primary_region}", "view": "timeSeries", "stat": "Average", "period": 60,
        "metrics": [
          [ { "expression": "SEARCH('{AWS/RDS,DBClusterIdentifier} MetricName=\"AuroraGlobalDBReplicationLag\"', 'Average', 60)", "id": "aurora_lag" } ]
        ],
        "annotations": { "horizontal": [
          { "label": "Tier 0 alarm 1s", "value": 1000 },
          { "label": "Tier 1 alarm 5s", "value": 5000 }
        ]}
      }
    },
    {
      "type": "metric", "x": 0, "y": 7, "width": 12, "height": 6,
      "properties": {
        "title": "Tier 0 — DynamoDB Global Tables replication latency",
        "region": "${primary_region}", "view": "timeSeries", "stat": "Average", "period": 60,
        "metrics": [
          [ { "expression": "SEARCH('{AWS/DynamoDB,TableName,ReceivingRegion} MetricName=\"ReplicationLatency\"', 'Average', 60)", "id": "ddb_lag" } ]
        ]
      }
    },
    {
      "type": "metric", "x": 12, "y": 7, "width": 12, "height": 6,
      "properties": {
        "title": "Tier 1 — DRS replication lag",
        "region": "${primary_region}", "view": "timeSeries", "stat": "Average", "period": 60,
        "metrics": [
          [ { "expression": "SEARCH('{AWS/DRS,SourceServerID} MetricName=\"ReplicationLag\"', 'Average', 60)", "id": "drs_lag" } ]
        ],
        "annotations": { "horizontal": [{ "label": "Tier 1 alarm 60s", "value": 60 }] }
      }
    },
    {
      "type": "metric", "x": 0, "y": 13, "width": 12, "height": 6,
      "properties": {
        "title": "Tier 1 / 2 — Route 53 health check status (primary)",
        "region": "us-east-1", "view": "timeSeries", "stat": "Minimum", "period": 60,
        "metrics": [
          [ { "expression": "SEARCH('{AWS/Route53,HealthCheckId} MetricName=\"HealthCheckStatus\"', 'Minimum', 60)", "id": "r53_hc" } ]
        ]
      }
    },
    {
      "type": "metric", "x": 12, "y": 13, "width": 12, "height": 6,
      "properties": {
        "title": "Tier 2 — AWS Backup failures (last 24h)",
        "region": "${primary_region}", "view": "timeSeries", "stat": "Sum", "period": 3600,
        "metrics": [
          [ { "expression": "SEARCH('{AWS/Backup,BackupVaultName} MetricName=\"NumberOfBackupJobsFailed\"', 'Sum', 3600)", "id": "backup_fail" } ]
        ]
      }
    },
    {
      "type": "metric", "x": 0, "y": 19, "width": 24, "height": 6,
      "properties": {
        "title": "Failover duration — all tiers (drill + real)",
        "region": "${primary_region}", "view": "timeSeries", "stat": "Maximum", "period": 60,
        "metrics": [
          [ "DR", "FailoverDuration",   "Tier", "0", { "label": "Tier 0 shift (s)" } ],
          [ ".",  ".",                  ".",    "1", { "label": "Tier 1 failover (s)" } ],
          [ "DR", "ActivationDuration", "Tier", "2", { "label": "Tier 2 activation (s)" } ]
        ],
        "annotations": { "horizontal": [
          { "label": "Tier 0 ≤ 30s",  "value": 30 },
          { "label": "Tier 1 ≤ 15m", "value": 900 },
          { "label": "Tier 2 ≤ 4h",  "value": 14400 }
        ]}
      }
    }
  ]
}
