#!/usr/bin/env bash
#
# Scenario 1.1 - undo inject-region-outage.sh and bring Mumbai back.
#
# Use it to abort the exercise, or later for failback (Scenario 1.4).
# WARNING: if Singapore is already serving traffic, bringing Mumbai back
# creates a second writable database (split brain). Fence Mumbai first.
#
# Run it as the ADMIN identity.

set -euo pipefail

REGION="ap-south-1"
CLUSTER="octabyte-production-ecs-cluster"
SERVICE="octabyte-production-app"
DB_ID="octabyte-production-db-restored"
RESPONDER_ROLE="octabyte-assignment-incident-responder"
POLICY_NAME="SimulateRegionOutage"

# Must match terraform.tfvars in envs/production
DESIRED_COUNT=2
MIN_CAPACITY=2
MAX_CAPACITY=6

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_FILE="$SCRIPT_DIR/injection.log"

log() {
  echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $*" | tee -a "$LOG_FILE"
}

caller=$(aws sts get-caller-identity --query Arn --output text)

if [[ "$caller" == *"$RESPONDER_ROLE"* ]]; then
  echo "ERROR: you are running as the responder ($caller). Run this as admin." >&2
  exit 1
fi

echo "This brings the Mumbai stack back online. Make sure Singapore is not also taking writes."
read -r -p "Type 'restore' to continue: " answer
if [[ "$answer" != "restore" ]]; then
  echo "Aborted."
  exit 1
fi

log "RESTORE START by $caller"

# --- 1. Give the responder access to the region again -------------------------

log "Step 1/3: removing $POLICY_NAME from role $RESPONDER_ROLE"
if aws iam get-role-policy --role-name "$RESPONDER_ROLE" --policy-name "$POLICY_NAME" > /dev/null 2>&1; then
  aws iam delete-role-policy --role-name "$RESPONDER_ROLE" --policy-name "$POLICY_NAME"
else
  log "Policy not attached, skipping"
fi

# --- 2. Database up (takes several minutes) -----------------------------------

db_status=$(aws rds describe-db-instances --region "$REGION" \
  --db-instance-identifier "$DB_ID" --query 'DBInstances[0].DBInstanceStatus' --output text)

if [[ "$db_status" == "stopped" ]]; then
  log "Step 2/3: starting RDS instance $DB_ID"
  aws rds start-db-instance --region "$REGION" --db-instance-identifier "$DB_ID" > /dev/null
else
  log "Step 2/3: RDS status is '$db_status', not starting it"
fi

log "Waiting for RDS to become available..."
aws rds wait db-instance-available --region "$REGION" --db-instance-identifier "$DB_ID"
log "RDS available"

# --- 3. Compute up -----------------------------------------------------------

log "Step 3/3: scaling ECS service $SERVICE to $DESIRED_COUNT"
aws application-autoscaling register-scalable-target --region "$REGION" \
  --service-namespace ecs \
  --scalable-dimension ecs:service:DesiredCount \
  --resource-id "service/$CLUSTER/$SERVICE" \
  --min-capacity "$MIN_CAPACITY" --max-capacity "$MAX_CAPACITY"
aws ecs update-service --region "$REGION" --cluster "$CLUSTER" \
  --service "$SERVICE" --desired-count "$DESIRED_COUNT" > /dev/null

log "Waiting for ECS service to become stable..."
aws ecs wait services-stable --region "$REGION" --cluster "$CLUSTER" --services "$SERVICE"

log "RESTORE COMPLETE"
