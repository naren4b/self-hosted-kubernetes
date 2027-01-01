# AWS EBS gp3 (optional)

For a self-hosted cluster on EC2. This repository provides the StorageClass only, not a driver installer.

1. Configure [AWS workload identity](../aws-workload-identity/) for `kube-system/ebs-csi-controller-sa` and review the [EBS permissions](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonEBSCSIDriverPolicyV2.html).
2. Install a compatible, pinned [EBS CSI driver](https://github.com/kubernetes-sigs/aws-ebs-csi-driver/blob/master/docs/install.md) separately (for example with Argo CD). Set controller region and IRSA; for node IMDSv2 metadata use host networking, not a higher instance hop limit. Review OS-specific mount requirements.
3. After the controller and node pods are healthy, reconcile [gp3.yaml](gp3.yaml) through GitOps or apply it manually:

   ```bash
   kubectl apply -f platform/aws-ebs-csi/gp3.yaml
   kubectl get storageclass gp3
   ```

Test a PVC and Pod: bind, write, remount and delete. `WaitForFirstConsumer` provisions encrypted gp3 in the selected worker's AZ. EBS is not shared cross-AZ storage. The class is not default; `Delete` suits disposable labs. Back up important data and verify CSI-created volumes are removed before cluster destroy. Terraform does not track them.

Driver, IRSA and end-to-end storage validation are pending.
