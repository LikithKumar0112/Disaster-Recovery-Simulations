#!/usr/bin/env bash
#
# Scenario 1.1 - simulate a full outage of the Mumbai (ap-south-1) region.
#
# What it does:
#   1. Scales the Mumbai ECS service to 0 tasks (and pins autoscaling at 0/0)
#   2. Stops the Mumbai RDS instance (nothing is deleted)
#   3. Denies the incident-responder role every action in ap-south-1
#
# Run it as the ADMIN identity, never as the responder.
# Undo with ./restore-region.sh
#
# Optional settings (environment variables):
#   STOP_DB=no      skip step 2. Needed once the DB has a read replica: AWS
#                   can't stop an instance that has replicas (Scenario 1.3).
#   LOG_FILE=path   where to write the log (default: injection.log here)

set -euo pipefail

REGION="ap-south-1"
CLUSTER="octabyte-production-ecs-cluster"
SERVICE="octabyte-production-app"
DB_ID="octabyte-production-db-restored"
RESPONDER_ROLE="octabyte-assignment-incident-responder"
POLICY_NAME="SimulateRegionOutage"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_FILE="${LOG_FILE:-$SCRIPT_DIR/injection.log}"
STOP_DB="${STOP_DB:-yes}"

log() {
  echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $*" | tee -a "$LOG_FILE"
}

# --- Safety checks -----------------------------------------------------------

caller=$(aws sts get-caller-identity --query Arn --output text)

if [[ "$caller" == *"$RESPONDER_ROLE"* ]]; then
  echo "ERROR: you are running as the responder ($caller). Run this as admin." >&2
  echo "Hint: unset AWS_PROFILE" >&2
  exit 1
fi

echo "This will take the Mumbai stack down and lock the responder out of $REGION."
read -r -p "Type 'inject' to continue: " answer
if [[ "$answer" != "inject" ]]; then
  echo "Aborted."
  exit 1
fi

# --- Record the state before we break anything --------------------------------

desired=$(aws ecs describe-services --region "$REGION" --cluster "$CLUSTER" \
  --services "$SERVICE" --query 'services[0].desiredCount' --output text)
db_status=$(aws rds describe-db-instances --region "$REGION" \
  --db-instance-identifier "$DB_ID" --query 'DBInstances[0].DBInstanceStatus' --output text)

log "INJECTION START by $caller"
log "Before: ECS desired=$desired, RDS status=$db_status"

# --- 1. Compute down ---------------------------------------------------------
# Autoscaling min is 2, so set the limits first or it scales straight back up.

log "Step 1/3: scaling ECS service $SERVICE to 0"
aws application-autoscaling register-scalable-target --region "$REGION" \
  --service-namespace ecs \
  --scalable-dimension ecs:service:DesiredCount \
  --resource-id "service/$CLUSTER/$SERVICE" \
  --min-capacity 0 --max-capacity 0
aws ecs update-service --region "$REGION" --cluster "$CLUSTER" \
  --service "$SERVICE" --desired-count 0 > /dev/null

# --- 2. Database down --------------------------------------------------------

if [[ "$STOP_DB" == "yes" ]]; then
  log "Step 2/3: stopping RDS instance $DB_ID"
  aws rds stop-db-instance --region "$REGION" --db-instance-identifier "$DB_ID" > /dev/null
else
  log "Step 2/3: SKIPPED (STOP_DB=no). DB keeps running; with no app tasks nothing can write to it"
fi

# --- 3. Lock the responder out of the region ---------------------------------

log "Step 3/3: attaching $POLICY_NAME to role $RESPONDER_ROLE"
aws iam put-role-policy \
  --role-name "$RESPONDER_ROLE" \
  --policy-name "$POLICY_NAME" \
  --policy-document "file://$SCRIPT_DIR/region-deny-policy.json"

log "INJECTION COMPLETE. RTO/RPO clock starts now."
echo
echo "From now on work only as the responder:  export AWS_PROFILE=responder"
