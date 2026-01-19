#!/bin/bash
# =============================================================================
# Pre-Destroy Cleanup Script
# =============================================================================
# Run this script BEFORE terraform destroy to clean up resources created by
# Kubernetes controllers (AWS Load Balancer Controller, etc.)
#
# Usage: ./scripts/pre-destroy.sh <cluster-name> <region>
# Example: ./scripts/pre-destroy.sh eks-cluster-dev us-east-1
# =============================================================================

set -e

CLUSTER_NAME=${1:-"eks-cluster-dev"}
REGION=${2:-"us-east-1"}

echo "=============================================="
echo "Pre-Destroy Cleanup for EKS Cluster: $CLUSTER_NAME"
echo "Region: $REGION"
echo "=============================================="

# Update kubeconfig
echo ""
echo ">>> Updating kubeconfig..."
aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$REGION" 2>/dev/null || {
    echo "Could not connect to cluster. It may already be deleted."
    exit 0
}

# Get VPC ID
VPC_ID=$(aws eks describe-cluster --name "$CLUSTER_NAME" --region "$REGION" --query "cluster.resourcesVpcConfig.vpcId" --output text 2>/dev/null)
echo "VPC ID: $VPC_ID"

# Delete all Ingress resources (triggers ALB deletion)
echo ""
echo ">>> Deleting all Ingress resources..."
for ns in $(kubectl get ns -o jsonpath='{.items[*].metadata.name}' 2>/dev/null); do
    kubectl delete ingress --all -n "$ns" --timeout=60s 2>/dev/null || true
done

# Delete all LoadBalancer services (triggers NLB/CLB deletion)
echo ""
echo ">>> Deleting all LoadBalancer services..."
for ns in $(kubectl get ns -o jsonpath='{.items[*].metadata.name}' 2>/dev/null); do
    kubectl delete svc -l '!kubernetes.io/service-name' --field-selector spec.type=LoadBalancer -n "$ns" --timeout=60s 2>/dev/null || true
done

# Wait for Load Balancers to be deleted
echo ""
echo ">>> Waiting for Load Balancers to be deleted (up to 2 minutes)..."
for i in {1..12}; do
    LB_COUNT=$(aws elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='$VPC_ID'] | length(@)" --output text 2>/dev/null || echo "0")
    if [ "$LB_COUNT" == "0" ]; then
        echo "All Load Balancers deleted."
        break
    fi
    echo "Waiting... ($LB_COUNT Load Balancers remaining)"
    sleep 10
done

# Delete any remaining ALBs manually
echo ""
echo ">>> Cleaning up any remaining Load Balancers..."
for LB_ARN in $(aws elbv2 describe-load-balancers --query "LoadBalancers[?VpcId=='$VPC_ID'].LoadBalancerArn" --output text 2>/dev/null); do
    echo "Deleting Load Balancer: $LB_ARN"
    aws elbv2 delete-load-balancer --load-balancer-arn "$LB_ARN" 2>/dev/null || true
done

# Delete target groups
echo ""
echo ">>> Cleaning up Target Groups..."
for TG_ARN in $(aws elbv2 describe-target-groups --query "TargetGroups[?VpcId=='$VPC_ID'].TargetGroupArn" --output text 2>/dev/null); do
    echo "Deleting Target Group: $TG_ARN"
    aws elbv2 delete-target-group --target-group-arn "$TG_ARN" 2>/dev/null || true
done

# Wait for ENIs to be released
echo ""
echo ">>> Waiting for ENIs to be released (30 seconds)..."
sleep 30

# Clean up orphaned security groups created by Load Balancer Controller
echo ""
echo ">>> Cleaning up orphaned Security Groups..."
for SG_ID in $(aws ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" "Name=tag-key,Values=elbv2.k8s.aws/cluster" --query "SecurityGroups[*].GroupId" --output text 2>/dev/null); do
    echo "Deleting Security Group: $SG_ID"
    aws ec2 delete-security-group --group-id "$SG_ID" 2>/dev/null || true
done

# Also clean up k8s-traffic and k8s-* prefixed security groups
for SG_ID in $(aws ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" --query "SecurityGroups[?starts_with(GroupName, 'k8s-')].GroupId" --output text 2>/dev/null); do
    echo "Deleting Security Group: $SG_ID"
    aws ec2 delete-security-group --group-id "$SG_ID" 2>/dev/null || true
done

echo ""
echo "=============================================="
echo "Pre-destroy cleanup complete!"
echo "You can now run: terraform destroy"
echo "=============================================="
