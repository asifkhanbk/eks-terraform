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

# =============================================================================
# Cleanup kube-prometheus-stack resources
# =============================================================================
echo ""
echo ">>> Cleaning up kube-prometheus-stack resources..."

# Check if monitoring namespace exists
if kubectl get namespace monitoring &>/dev/null; then
    echo "Found monitoring namespace, cleaning up..."
    
    # Delete Prometheus and Alertmanager CRs first (they have finalizers)
    echo "Removing Prometheus custom resources..."
    kubectl delete prometheuses.monitoring.coreos.com --all -n monitoring --timeout=30s 2>/dev/null || true
    kubectl delete alertmanagers.monitoring.coreos.com --all -n monitoring --timeout=30s 2>/dev/null || true
    kubectl delete servicemonitors.monitoring.coreos.com --all -n monitoring --timeout=30s 2>/dev/null || true
    kubectl delete podmonitors.monitoring.coreos.com --all -n monitoring --timeout=30s 2>/dev/null || true
    kubectl delete prometheusrules.monitoring.coreos.com --all -n monitoring --timeout=30s 2>/dev/null || true
    
    # Remove finalizers from Prometheus CRs if they're stuck
    echo "Removing finalizers from stuck Prometheus resources..."
    for prometheus in $(kubectl get prometheuses.monitoring.coreos.com -n monitoring -o jsonpath='{.items[*].metadata.name}' 2>/dev/null); do
        kubectl patch prometheuses.monitoring.coreos.com "$prometheus" -n monitoring --type=merge -p '{"metadata":{"finalizers":null}}' 2>/dev/null || true
    done
    for alertmanager in $(kubectl get alertmanagers.monitoring.coreos.com -n monitoring -o jsonpath='{.items[*].metadata.name}' 2>/dev/null); do
        kubectl patch alertmanagers.monitoring.coreos.com "$alertmanager" -n monitoring --type=merge -p '{"metadata":{"finalizers":null}}' 2>/dev/null || true
    done
    
    # Delete all pods in monitoring namespace
    echo "Deleting pods in monitoring namespace..."
    kubectl delete pods --all -n monitoring --force --grace-period=0 2>/dev/null || true
    
    # Remove finalizers from PVCs and delete them
    echo "Cleaning up PVCs in monitoring namespace..."
    for pvc in $(kubectl get pvc -n monitoring -o jsonpath='{.items[*].metadata.name}' 2>/dev/null); do
        echo "Removing finalizers from PVC: $pvc"
        kubectl patch pvc "$pvc" -n monitoring --type=merge -p '{"metadata":{"finalizers":null}}' 2>/dev/null || true
        kubectl delete pvc "$pvc" -n monitoring --force --grace-period=0 2>/dev/null || true
    done
    
    # Delete StatefulSets (Prometheus, Alertmanager)
    echo "Deleting StatefulSets..."
    kubectl delete statefulsets --all -n monitoring --timeout=30s 2>/dev/null || true
    
    # Delete Deployments
    echo "Deleting Deployments..."
    kubectl delete deployments --all -n monitoring --timeout=30s 2>/dev/null || true
    
    # Delete Services
    echo "Deleting Services..."
    kubectl delete services --all -n monitoring --timeout=30s 2>/dev/null || true
    
    # Delete ConfigMaps and Secrets
    echo "Deleting ConfigMaps and Secrets..."
    kubectl delete configmaps --all -n monitoring 2>/dev/null || true
    kubectl delete secrets --all -n monitoring 2>/dev/null || true
    
    # Wait a moment for resources to clean up
    sleep 5
    
    # Try to delete the namespace
    echo "Deleting monitoring namespace..."
    kubectl delete namespace monitoring --timeout=60s 2>/dev/null || true
    
    # If namespace is stuck in Terminating, remove finalizers
    if kubectl get namespace monitoring &>/dev/null; then
        echo "Namespace stuck in Terminating, removing finalizers..."
        kubectl get namespace monitoring -o json | \
            jq '.spec.finalizers = []' | \
            kubectl replace --raw "/api/v1/namespaces/monitoring/finalize" -f - 2>/dev/null || true
    fi
    
    echo "Monitoring namespace cleanup complete."
else
    echo "Monitoring namespace not found, skipping..."
fi

# =============================================================================
# Cleanup EBS volumes created by PVCs
# =============================================================================
echo ""
echo ">>> Cleaning up orphaned EBS volumes..."
# Find and delete EBS volumes tagged with the cluster name that are available (not attached)
for VOLUME_ID in $(aws ec2 describe-volumes \
    --filters "Name=tag:kubernetes.io/cluster/$CLUSTER_NAME,Values=owned" "Name=status,Values=available" \
    --query "Volumes[*].VolumeId" --output text --region "$REGION" 2>/dev/null); do
    echo "Deleting orphaned EBS volume: $VOLUME_ID"
    aws ec2 delete-volume --volume-id "$VOLUME_ID" --region "$REGION" 2>/dev/null || true
done

# Also check for CSI driver created volumes
for VOLUME_ID in $(aws ec2 describe-volumes \
    --filters "Name=tag:ebs.csi.aws.com/cluster,Values=true" "Name=tag:kubernetes.io/cluster/$CLUSTER_NAME,Values=owned" "Name=status,Values=available" \
    --query "Volumes[*].VolumeId" --output text --region "$REGION" 2>/dev/null); do
    echo "Deleting orphaned CSI EBS volume: $VOLUME_ID"
    aws ec2 delete-volume --volume-id "$VOLUME_ID" --region "$REGION" 2>/dev/null || true
done

# =============================================================================
# Cleanup Load Balancer resources
# =============================================================================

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

# =============================================================================
# Final cleanup - remove finalizers from any stuck namespaces
# =============================================================================
echo ""
echo ">>> Checking for stuck namespaces..."
for ns in $(kubectl get namespaces --field-selector status.phase=Terminating -o jsonpath='{.items[*].metadata.name}' 2>/dev/null); do
    echo "Removing finalizers from stuck namespace: $ns"
    kubectl get namespace "$ns" -o json | \
        jq '.spec.finalizers = []' | \
        kubectl replace --raw "/api/v1/namespaces/$ns/finalize" -f - 2>/dev/null || true
done

echo ""
echo "=============================================="
echo "Pre-destroy cleanup complete!"
echo "You can now run: terraform destroy"
echo "=============================================="
